-- יציאת שכבה או כיתה (טיול, פעילות) בכלי מילוי המקום (משוב #79).
-- היציאה עצמה נשמרת ב-milui_trips. לכל מלווה נוצרת היעדרות רגילה (milui_absences) שמקושרת ליציאה, ולכן גם לוח ההנהלה והתורנויות רואים אותו כנעדר.
-- שיעורים של הכיתות שיצאו לא נפתחים לשיבוץ (מסונן בדפדפן לפי trips), ומורים שהכיתה שלהם יצאה מוצעים ראשונים למילוי מקום.
create table if not exists public.milui_trips(
  id serial primary key, date date not null, classes text[] not null, hours smallint[],
  title text, created_by text, created_at timestamptz not null default now());
alter table public.milui_trips enable row level security;
revoke all on public.milui_trips from anon, authenticated;
alter table public.milui_absences add column if not exists trip_id int references public.milui_trips(id) on delete cascade;

create or replace function public.milui_save_trip(p_phone text, p jsonb) returns integer language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); nid int; d date := (p->>'date')::date; hs smallint[]; cl text[];
begin
  cl := array(select jsonb_array_elements_text(p->'classes'));
  if d is null or coalesce(cardinality(cl), 0) = 0 then raise exception 'bad_trip'; end if;
  if jsonb_typeof(p->'hours') = 'array' and jsonb_array_length(p->'hours') > 0 then hs := array(select jsonb_array_elements_text(p->'hours')::smallint); end if;
  insert into public.milui_trips(date, classes, hours, title, created_by) values (d, cl, hs, nullif(left(trim(coalesce(p->>'title','')), 80), ''), me) returning id into nid;
  insert into public.milui_absences(teacher_id, date_from, date_to, hours, permanent, created_by, trip_id)
    select distinct e::int, d, d, hs, false, me, nid from jsonb_array_elements_text(coalesce(p->'escorts', '[]'::jsonb)) e
    where exists (select 1 from public.milui_teachers t where t.id = e::int);
  return nid;
end $$;

create or replace function public.milui_delete_trip(p_phone text, p_id integer) returns void language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); begin delete from public.milui_trips where id = p_id; end $$;
grant execute on function public.milui_save_trip(text, jsonb), public.milui_delete_trip(text, integer) to anon, authenticated;

-- milui_state ו-hanhala_data מחזירות גם את היציאות. טלאי replace על הגרסה שבשרת.
do $$ declare d text; begin
  d := pg_get_functiondef('public.milui_state'::regproc);
  if d !~ 'milui_trips' then
    d := replace(d, '''permanent'', (', '''trips'', (select coalesce(jsonb_agg(to_jsonb(r) order by r.date),''[]'') from public.milui_trips r where r.date between p_from and p_to or r.date >= current_date),' || chr(10) || '   ''permanent'', (');
    if d !~ 'milui_trips' then raise exception 'patch milui_state failed'; end if; execute d; end if;
  d := pg_get_functiondef('public.hanhala_data'::regproc);
  if d !~ 'milui_trips' then
    d := replace(d, '''teachers'', (select coalesce(jsonb_agg(jsonb_build_object(''id'',t.id,''name'',t.name)), ''[]''::jsonb) from public.milui_teachers t),',
      '''teachers'', (select coalesce(jsonb_agg(jsonb_build_object(''id'',t.id,''name'',t.name)), ''[]''::jsonb) from public.milui_teachers t),' || chr(10) ||
      '      ''trips'', (select coalesce(jsonb_agg(jsonb_build_object(''date'',r.date,''classes'',r.classes,''hours'',r.hours,''title'',r.title)), ''[]''::jsonb) from public.milui_trips r where r.date between p_from and p_to),');
    if d !~ 'milui_trips' then raise exception 'patch hanhala_data failed'; end if; execute d; end if;
end $$;
