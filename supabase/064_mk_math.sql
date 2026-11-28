-- 064: מיפוי מתמטיקה במפת הכיתה (משוב #61)
-- טבלה לכל כיתה, העלאה מקובץ האקסל של השכבה (הנהלה), והחזרה ב־mk_get:
-- מחנך הכיתה וההנהלה — תמיד; מורה מקצועי — רק אם הוא מלמד מתמטיקה/חשבון/הנדסה בכיתה; מורה שילוב — לא.
-- מספרי ת"ז מהקובץ לא נשמרים (הדפדפן קורא רק את עמודת השם).
create table if not exists public.mk_math(class_key text primary key, data jsonb not null, uploaded_at timestamptz not null default now(), uploaded_by text);
alter table public.mk_math enable row level security;
revoke all on table public.mk_math from anon, authenticated;

create or replace function public.mk_set_math(p_phone text, p_pin text, p_classes jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare a public.mk_access := public._mk_auth(p_phone, p_pin); c jsonb; n int := 0; ck text;
begin
  if a.phone is null then return jsonb_build_object('error', a.name); end if;
  if a.role not in ('admin','principal') then return jsonb_build_object('error','forbidden'); end if;
  for c in select * from jsonb_array_elements(p_classes) loop
    ck := public._mk_norm(c->>'title'); if ck = '' then continue; end if;
    insert into public.mk_math(class_key, data, uploaded_at, uploaded_by) values (ck, c, now(), a.name)
    on conflict (class_key) do update set data = excluded.data, uploaded_at = now(), uploaded_by = excluded.uploaded_by;
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'classes', n);
end $$;
revoke all on function public.mk_set_math(text,text,jsonb) from public;
grant execute on function public.mk_set_math(text,text,jsonb) to anon, authenticated;

do $$ declare d text; a text; b text; begin
  d := pg_get_functiondef('public.mk_get(text,text,text)'::regprocedure);
  if d like '%mk_math%' then return; end if;
  a := 'heb boolean := false;'; if position(a in d)=0 then raise exception 'patch 1'; end if;
  d := replace(d, a, 'heb boolean := false; mth boolean := false;');
  a := $q$in ('עברית','לשון'));$q$; if position(a in d)=0 then raise exception 'patch 2'; end if;
  d := replace(d, a, a || E'\n    mth := exists (select 1 from unnest(coalesce(subs, array[]::text[])) s where regexp_replace(s,''[^א-ת]'','''',''g'') in (''מתמטיקה'',''חשבון'',''הנדסה''));');
  a := $q$'reading', case when heb then (select r.data || jsonb_build_object('uploaded_at', r.uploaded_at) from public.mk_reading r where r.class_key = ck) end);$q$;
  if position(a in d)=0 then raise exception 'patch 3'; end if;
  d := replace(d, a, $q$'reading', case when heb then (select r.data || jsonb_build_object('uploaded_at', r.uploaded_at) from public.mk_reading r where r.class_key = ck) end,
      'math', case when mth then (select m.data || jsonb_build_object('uploaded_at', m.uploaded_at) from public.mk_math m where m.class_key = ck) end);$q$);
  a := $q$'reading', (select r.data || jsonb_build_object('uploaded_at', r.uploaded_at) from public.mk_reading r where r.class_key = ck),$q$;
  if position(a in d)=0 then raise exception 'patch 4'; end if;
  d := replace(d, a, a || E'\n    ''math'', (select m.data || jsonb_build_object(''uploaded_at'', m.uploaded_at) from public.mk_math m where m.class_key = ck),');
  execute d;
end $$;

do $$ declare d text; a text; begin
  d := pg_get_functiondef('public.mk_get_settings(text,text)'::regprocedure);
  if d like '%mk_math%' then return; end if;
  a := $q$'last_sync', (select max(synced_at) from public.mk_class_data)$q$;
  if position(a in d)=0 then raise exception 'patch settings'; end if;
  d := replace(d, a, $q$'math', (select coalesce(jsonb_agg(jsonb_build_object('class_key', class_key, 'uploaded_at', uploaded_at, 'by', uploaded_by, 'n', jsonb_array_length(data->'students')) order by class_key), '[]') from public.mk_math),
    $q$ || a);
  execute d;
end $$;
