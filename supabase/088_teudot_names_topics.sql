-- 088 · תעודות: עריכת שמות התלמידים, ומסך נושאים ומיומנויות לרכזים (בקשת אריאל והרב חגי, 26.12.2026)
-- שמות: סוגים חדשים name (השם שיופיע בתעודה) ו-first (שם פרטי לפנייה). עורכים המחנך, מנהלת הבית והמנהל; כל מורה בכיתה רואה.
-- נושאים: נשמרים לפי שכבה ב-class_key = '@' + אות השכבה, סוג topics (הטקסט) ו-tstatus (draft / coord / approved), המפתח הוא המקצוע.
--   מסלול האישור של שלב 1: מורה מקצועי ← רכז המקצוע ← אישור סופי של הרכזת הפדגוגית ← תצוגה מרוכזת למנהל.
-- שלוש הפונקציות הציבוריות מוחלפות על גבי הגרסה של 087 (נבדק מול המסד החי לפני השינוי).

-- רכז מקצוע: אילו מקצועות בתעודה שייכים לכל תפקיד
create or replace function public._teudot_coord(ctx jsonb) returns text[] language sql stable security definer set search_path to '' as $$
  select coalesce(array_agg(distinct s), '{}') from public.hanhala_staff_roles r, unnest(case r.role_id
      when 'lashon' then array['ivrit'] when 'math' then array['math'] when 'english' then array['eng'] when 'science' then array['sci'] when 'zahav' then array['zahav']
      when 'kodesh' then array['torah','navi','mishna','gemara','halacha','parasha'] when 'tanach' then array['torah','navi','parasha']
      when 'tushba' then array['mishna','gemara','halacha'] else array[]::text[] end) s
  where r.phone = ctx->>'phone' $$;

create or replace function public._teudot_ped(ctx jsonb) returns boolean language sql stable security definer set search_path to '' as $$
  select (ctx->>'admin')::boolean or exists (select 1 from public.hanhala_staff_roles r where r.phone = ctx->>'phone' and r.role_id = 'pedagogic') $$;

-- רמת ההרשאה לנושאים של מקצוע בשכבה: ped (רכזת פדגוגית או מנהל) / coord (רכז המקצוע) / teach (מלמד את המקצוע בשכבה, או מחנך בכיתה שאין בה מורה למקצוע) / null
create or replace function public._teudot_topic_lvl(ctx jsonb, p_grade text, p_subj text) returns text language sql stable security definer set search_path to '' as $$
  select case when public._teudot_ped(ctx) then 'ped' when p_subj = any(public._teudot_coord(ctx)) then 'coord'
    when exists (select 1 from public.milui_classes c where left(c.name, 1) = p_grade and (
        exists (select 1 from public._teudot_class_subj(c.name) cs where cs.subj = p_subj and ctx->'tids' @> to_jsonb(cs.tid))
        or (ctx->'tids' @> to_jsonb(c.homeroom_id) and not exists (select 1 from public._teudot_class_subj(c.name) cs where cs.subj = p_subj)))) then 'teach'
    else null end $$;

-- פתיחה: מי אני, השלב בתהליך, והכיתות שלי עם המקצועות והמורים שלהן
create or replace function public.teudot_boot(p_phone text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare ctx jsonb := public._teudot_ctx(p_phone);
begin
  return jsonb_build_object(
    'me', jsonb_build_object('name', ctx->>'name', 'admin', (ctx->>'admin')::boolean, 'layers', ctx->'layers', 'view_only', (ctx->>'view_only')::boolean),
    'stage', public._teudot_stage(),
    'tperm', jsonb_build_object('ped', public._teudot_ped(ctx), 'coord', to_jsonb(public._teudot_coord(ctx))),
    'topics', coalesce((select jsonb_object_agg(g, o) from (select substr(t.class_key, 2) g, jsonb_object_agg(t.k, jsonb_build_object('t', t.txt, 's', t.st)) o from (
        select d.class_key, d.k, max(d.v) filter (where d.kind = 'topics') txt, coalesce(max(d.v) filter (where d.kind = 'tstatus'), 'draft') st
        from public.teudot_data d where d.class_key ~ '^@[א-ו]$' and d.stu = '' and d.kind in ('topics','tstatus') group by d.class_key, d.k) t group by t.class_key) z), '{}'::jsonb),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('key', public._teudot_key(c.name), 'name', c.name, 'grade', left(c.name, 1), 'role', x.role,
        'home', (select jsonb_build_object('name', t.name, 'f', t.gender = 'f') from public.milui_teachers t where t.id = c.homeroom_id),
        'subj', coalesce((select jsonb_object_agg(q.subj, jsonb_build_object('t', q.names, 'mine', q.mine)) from (
            select cs.subj, jsonb_agg(cs.tname order by cs.tname) names, bool_or(ctx->'tids' @> to_jsonb(cs.tid)) mine
            from public._teudot_class_subj(c.name) cs group by cs.subj) q), '{}'::jsonb)) order by c.sort)
      from public.milui_classes c cross join lateral (select public._teudot_role(ctx, c.name) role) x where x.role is not null), '[]'::jsonb));
end $$;

-- נתוני כיתה: תלמידים (ממפת הכיתה) וכל מה שהוזן. מורה מקצועי מקבל רק את המקצועות שלו, ובלי נתוני מפת הכיתה
create or replace function public.teudot_class(p_phone text, p_class text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare ctx jsonb := public._teudot_ctx(p_phone); cn text; role text; mine text[]; full_view boolean;
begin
  select c.name into cn from public.milui_classes c where public._teudot_key(c.name) = p_class;
  if cn is null then raise exception 'no_class'; end if;
  role := public._teudot_role(ctx, cn);
  if role is null then raise exception 'no_access'; end if;
  full_view := role in ('admin','house','home');
  mine := array(select distinct cs.subj from public._teudot_class_subj(cn) cs where ctx->'tids' @> to_jsonb(cs.tid));
  return jsonb_build_object('role', role, 'stage', public._teudot_stage(),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', regexp_replace(r->>2, '[^א-תa-zA-Z0-9]', '', 'g'), 'name', public._mk_trim(r->>2),
          'mk', case when full_view then (select coalesce(jsonb_object_agg(g::text, (r->>g)::int), '{}'::jsonb) from generate_series(16, 34) g where public._mk_trim(r->>g) ~ '^[1-4]$') else '{}'::jsonb end)
          order by public._mk_trim(r->>2))
        from public.mk_class_data d, jsonb_array_elements(public._mk_canon_rows(d.rows)) r
        where d.class_key = p_class and public._mk_trim(r->>2) <> ''), '[]'::jsonb),
    'data', coalesce((select jsonb_agg(jsonb_build_array(t.stu, t.kind, t.k, t.v) order by t.stu, t.kind, t.k) from public.teudot_data t
        where t.class_key = p_class and (full_view or t.kind in ('name','first') or (t.kind in ('rate','inote','goal','step','word','ach') and split_part(t.k, '|', 1) = any(mine)))), '[]'::jsonb));
end $$;

-- שמירה: רשימת פעולות [תלמיד, סוג, מפתח, ערך]. ערך ריק או null מוחק. כל פעולה נבדקת מול ההרשאה; פעולה אסורה מבטלת את כל הקריאה
create or replace function public.teudot_save(p_phone text, p_class text, p_ops jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare ctx jsonb := public._teudot_ctx(p_phone); cn text; role text; stage int := public._teudot_stage(); mine text[]; taught text[];
  op jsonb; o_stu text; o_kind text; o_k text; o_v text; subj text; n int := 0; ok boolean; gr text; lvl text; cur text;
begin
  if (ctx->>'view_only')::boolean then raise exception 'view_only'; end if;
  if jsonb_typeof(p_ops) <> 'array' or jsonb_array_length(p_ops) > 2000 then raise exception 'bad_ops'; end if;
  if p_class = '@' then
    if not (ctx->>'admin')::boolean then raise exception 'forbidden'; end if;
  elsif p_class ~ '^@[א-ו]$' then
    gr := substr(p_class, 2);   -- נושאים ומיומנויות של שכבה
  else
    select c.name into cn from public.milui_classes c where public._teudot_key(c.name) = p_class;
    if cn is null then raise exception 'no_class'; end if;
    role := public._teudot_role(ctx, cn);
    if role is null then raise exception 'no_access'; end if;
    mine := array(select distinct cs.subj from public._teudot_class_subj(cn) cs where ctx->'tids' @> to_jsonb(cs.tid));
    taught := array(select distinct cs.subj from public._teudot_class_subj(cn) cs);
  end if;
  for op in select * from jsonb_array_elements(p_ops) loop
    o_stu := coalesce(op->>0, ''); o_kind := coalesce(op->>1, ''); o_k := coalesce(op->>2, ''); o_v := op->>3;
    if length(o_stu) > 80 or o_stu !~ '^[א-תa-zA-Z0-9]*$' or length(o_k) > 80 or length(coalesce(o_v, '')) > 6000 then raise exception 'bad_op'; end if;
    if p_class = '@' then
      ok := o_kind = 'stage' and o_stu = '' and o_k = '' and o_v ~ '^[1-7]$';
    elsif gr is not null then
      -- נושאים: מורה שמלמד את המקצוע בשכבה כותב טיוטה; רכז המקצוע עורך ומאשר; הרכזת הפדגוגית (והמנהל) מאשרים סופית ופותחים מחדש
      lvl := public._teudot_topic_lvl(ctx, gr, o_k);
      cur := coalesce((select t.v from public.teudot_data t where t.class_key = p_class and t.stu = '' and t.kind = 'tstatus' and t.k = o_k), 'draft');
      if o_stu <> '' or o_k !~ '^[a-z]{2,12}$' or lvl is null then ok := false;
      elsif o_kind = 'topics' then ok := length(coalesce(o_v, '')) <= 2500 and (lvl = 'ped' or (lvl = 'coord' and cur <> 'approved') or (lvl = 'teach' and cur = 'draft'));
      elsif o_kind = 'tstatus' then ok := case coalesce(o_v, '') when 'coord' then lvl in ('ped','coord') and cur <> 'approved' when 'approved' then lvl = 'ped'
          when 'draft' then lvl = 'ped' or (lvl = 'coord' and cur = 'coord') else false end;
      else ok := false; end if;
    elsif o_kind in ('rate','inote','goal','step','word','ach') then
      subj := split_part(o_k, '|', 1);
      ok := o_stu <> '' and subj ~ '^[a-z]{2,12}$' and (role in ('admin','house')
        or (role = 'home' and (stage >= 4 or subj = any(mine) or not (subj = any(taught))))
        or (role = 'teach' and stage < 4 and subj = any(mine)));
      if ok and o_kind in ('rate','ach') and o_v is not null and o_v <> '' and o_v !~ '^[1-4]$' then ok := false; end if;
    elsif o_kind in ('sum','sumnote','letter','tefila','mok','name','first') then
      ok := o_stu <> '' and role in ('admin','house','home');
      if ok and o_kind in ('name','first') and length(coalesce(o_v, '')) > 60 then ok := false; end if;
      if ok and o_kind = 'sum' and o_v is not null and o_v <> '' and o_v !~ '^[1-4]$' then ok := false; end if;
    elsif o_kind = 'ck' then
      ok := o_stu <> '' and o_k = '' and role in ('admin','house');
    else ok := false;
    end if;
    if not ok then raise exception 'forbidden'; end if;
    if o_v is null or o_v = '' then
      delete from public.teudot_data t where t.class_key = p_class and t.stu = o_stu and t.kind = o_kind and t.k = o_k;
    else
      insert into public.teudot_data as t (class_key, stu, kind, k, v, updated_at, updated_by) values (p_class, o_stu, o_kind, o_k, o_v, now(), ctx->>'phone')
      on conflict (class_key, stu, kind, k) do update set v = excluded.v, updated_at = now(), updated_by = excluded.updated_by where t.v is distinct from excluded.v;
    end if;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'n', n, 'stage', public._teudot_stage());
end $$;

revoke all on function public._teudot_coord(jsonb), public._teudot_ped(jsonb), public._teudot_topic_lvl(jsonb, text, text) from public, anon, authenticated;
