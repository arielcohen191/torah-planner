-- 087 · תעודות: חיבור לנתונים האמיתיים (החלטת הרב חגי, 26.12.2026)
-- מקורות: תלמידים ממפת הכיתה (mk_class_data), כיתות ומחנכים מ-milui_classes, מי מלמד מה ממערכת השעות (milui_slots).
-- הרשאות (אושרו על ידי הרב חגי): מורה מקצועי רואה רק את הכיתות והמקצועות שלו; מחנך רואה את כל הכיתה שלו;
--   מנהלת בית רואה את השכבות שלה; מנהל בית הספר ומנהל המערכת רואים הכול.
-- נעילה: משלב 4 (סגירת ההזנה) מורה מקצועי לא יכול לשנות; המחנך ומנהלת הבית ממשיכים לתקן בהגהה.
-- כל הנתונים בטבלה אחת של מפתח-ערך, כדי שכמה מורים יוכלו לעבוד על אותה כיתה במקביל בלי לדרוס זה את זה.

create table if not exists public.teudot_data (
  class_key  text not null,              -- 'ו1' לכיתה; '@' לנתון כללי (השלב בתהליך)
  stu        text not null default '',   -- מפתח תלמיד: השם בלי רווחים וסימנים (כמו בתמונות של מפת הכיתה)
  kind       text not null,              -- rate, inote, goal, step, word, ach · sum, sumnote, letter, tefila, mok · ck · stage
  k          text not null default '',   -- מקצוע, מקצוע|מדד, או מדד
  v          text not null,
  updated_at timestamptz not null default now(),
  updated_by text,
  primary key (class_key, stu, kind, k)
);
alter table public.teudot_data enable row level security;
revoke all on public.teudot_data from public, anon, authenticated;

-- שם מקצוע במערכת השעות ← מפתח המקצוע בתעודה
create or replace function public._teudot_subj(s text) returns text language sql immutable set search_path to '' as $$
  select case
    when x ~ '^תורה' then 'torah' when x ~ '^נביא' then 'navi' when x ~ '^משנה' then 'mishna' when x ~ '^גמרא' then 'gemara'
    when x ~ '^הלכה' then 'halacha' when x ~ 'פרשת' then 'parasha' when x ~ '^(עברית|לשון)' then 'ivrit'
    when x ~ '^(מתמטיקה|גיאומטריה|גאומטריה)' then 'math' when x ~ '^אנגלית' then 'eng' when x ~ '^מדעים' then 'sci'
    when x ~ '^(חנג|חנ"ג|חנ״ג|חינוך גופני)' then 'sport' when x ~ '^כישורי חיים' then 'life' when x ~ '^נגינה' then 'music'
    when x ~ '(זה"ב|זה״ב|זהירות)' then 'zahav' else null end
  from (select btrim(coalesce(s,'')) x) t $$;

create or replace function public._teudot_stage() returns int language sql stable security definer set search_path to '' as $$
  select coalesce((select v::int from public.teudot_data where class_key = '@' and stu = '' and kind = 'stage' and k = '' and v ~ '^[1-7]$'), 1) $$;

-- מי המשתמש: כניסה תקפה + איש צוות. מחזיר טלפון, שם, האם מנהל, שכבות של מנהלת בית, ומזהי המורה במערכת השעות
create or replace function public._teudot_ctx(p_phone text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare s public.hanhala_staff;
begin
  s := public._hanhala_me(p_phone);   -- בודק _kr_sess ומנרמל עם milui_norm; זורק no_access למי שאינו מחובר או אינו בצוות
  return jsonb_build_object('phone', s.phone, 'name', s.name,
    'admin', exists (select 1 from public.hanhala_staff_roles r where r.phone = s.phone and r.role_id in ('principal','sysadmin')),
    'layers', coalesce((select jsonb_agg(distinct l) from public.hanhala_staff_roles x join public.hanhala_roles r on r.id = x.role_id, unnest(r.layers) l
        where x.phone = s.phone and r.id like 'house\_%'), '[]'::jsonb),
    'tids', coalesce((select jsonb_agg(t.id) from public.milui_teachers t where t.active and public.milui_norm(t.phone) = s.phone), '[]'::jsonb),
    'view_only', coalesce(current_setting('kr.view_as', true), '') = '1');
end $$;

-- מורי המקצועות של כיתה, לפי מערכת השעות
create or replace function public._teudot_class_subj(p_class_name text) returns table(subj text, tid int, tname text)
language sql stable security definer set search_path to '' as $$
  select distinct public._teudot_subj(sl.subject), t.id, t.name
  from public.milui_slots sl join public.milui_teachers t on t.id = sl.teacher_id
  where sl.kind in ('שיעור','שיעור משותף') and p_class_name = any(sl.classes) and public._teudot_subj(sl.subject) is not null $$;

-- התפקיד של המשתמש בכיתה: admin / house / home / teach, או null כשאין לו גישה
create or replace function public._teudot_role(ctx jsonb, p_class_name text) returns text language sql stable security definer set search_path to '' as $$
  select case
    when (ctx->>'admin')::boolean then 'admin'
    when ctx->'layers' ? left(c.name, 1) then 'house'
    when ctx->'tids' @> to_jsonb(c.homeroom_id) then 'home'
    when exists (select 1 from public._teudot_class_subj(c.name) cs where ctx->'tids' @> to_jsonb(cs.tid)) then 'teach'
    else null end
  from public.milui_classes c where c.name = p_class_name $$;

create or replace function public._teudot_key(p_class_name text) returns text language sql immutable set search_path to '' as $$
  select regexp_replace(coalesce(p_class_name,''), '[^א-ת0-9]', '', 'g') $$;

-- פתיחה: מי אני, השלב בתהליך, והכיתות שלי עם המקצועות והמורים שלהן
create or replace function public.teudot_boot(p_phone text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare ctx jsonb := public._teudot_ctx(p_phone);
begin
  return jsonb_build_object(
    'me', jsonb_build_object('name', ctx->>'name', 'admin', (ctx->>'admin')::boolean, 'layers', ctx->'layers', 'view_only', (ctx->>'view_only')::boolean),
    'stage', public._teudot_stage(),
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
        where t.class_key = p_class and (full_view or (t.kind in ('rate','inote','goal','step','word','ach') and split_part(t.k, '|', 1) = any(mine)))), '[]'::jsonb));
end $$;

-- שמירה: רשימת פעולות [תלמיד, סוג, מפתח, ערך]. ערך ריק או null מוחק. כל פעולה נבדקת מול ההרשאה; פעולה אסורה מבטלת את כל הקריאה
create or replace function public.teudot_save(p_phone text, p_class text, p_ops jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare ctx jsonb := public._teudot_ctx(p_phone); cn text; role text; stage int := public._teudot_stage(); mine text[]; taught text[];
  op jsonb; o_stu text; o_kind text; o_k text; o_v text; subj text; n int := 0; ok boolean;
begin
  if (ctx->>'view_only')::boolean then raise exception 'view_only'; end if;
  if jsonb_typeof(p_ops) <> 'array' or jsonb_array_length(p_ops) > 2000 then raise exception 'bad_ops'; end if;
  if p_class = '@' then
    if not (ctx->>'admin')::boolean then raise exception 'forbidden'; end if;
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
    elsif o_kind in ('rate','inote','goal','step','word','ach') then
      subj := split_part(o_k, '|', 1);
      ok := o_stu <> '' and subj ~ '^[a-z]{2,12}$' and (role in ('admin','house')
        or (role = 'home' and (stage >= 4 or subj = any(mine) or not (subj = any(taught))))
        or (role = 'teach' and stage < 4 and subj = any(mine)));
      if ok and o_kind in ('rate','ach') and o_v is not null and o_v <> '' and o_v !~ '^[1-4]$' then ok := false; end if;
    elsif o_kind in ('sum','sumnote','letter','tefila','mok') then
      ok := o_stu <> '' and role in ('admin','house','home');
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

revoke all on function public._teudot_subj(text), public._teudot_stage(), public._teudot_ctx(text), public._teudot_class_subj(text),
  public._teudot_role(jsonb, text), public._teudot_key(text) from public, anon, authenticated;
revoke all on function public.teudot_boot(text), public.teudot_class(text, text), public.teudot_save(text, text, jsonb) from public;
grant execute on function public.teudot_boot(text), public.teudot_class(text, text), public.teudot_save(text, text, jsonb) to anon, authenticated, service_role;
