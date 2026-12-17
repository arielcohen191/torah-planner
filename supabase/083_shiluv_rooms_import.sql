-- (מיגרציה 083) כלי השילוב: עדכון חלוקת החדרים מהגיליון "חדרים" בגוגל.
-- הדפדפן של רכזת השילוב קורא את הגיליון (עם החיבור שלה לגוגל), מפרש אותו ומציג לה מה ישתנה;
-- אחרי אישור — נשלחים לכאן החדרים, השימושים הקבועים והחדר/הימים של המטפלים, ונשמרים בפעולה אחת.
-- רק רכזת השילוב (תפקיד shiluv) ומנהל המערכת. מזהה הגיליון שמור במסד ולא בקוד (הריפו ציבורי).

create table if not exists public.sh_settings(
  key text primary key, value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(), updated_by text);
alter table public.sh_settings enable row level security;
revoke all on public.sh_settings from anon, authenticated;

create or replace function public._sh_importer(u jsonb) returns boolean language sql stable security definer set search_path to 'public' as $$
  select not (u ? 'error') and exists (select 1 from public.hanhala_staff_roles r where r.phone = u->>'phone' and r.role_id in ('shiluv','sysadmin')) $$;

create or replace function public.sh_import_info(p_phone text, p_pin text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare u jsonb := public._sh_auth(p_phone, p_pin); s public.sh_settings;
begin
  if u ? 'error' then return u; end if;
  if not public._sh_importer(u) then return jsonb_build_object('imp', false); end if;
  select * into s from public.sh_settings where key = 'rooms_sheet';
  return jsonb_build_object('imp', true, 'sheet', s.value->>'id', 'tab', coalesce(s.value->>'tab','חדרים'),
    'last', s.value->'last');
end $$;

-- p = {rooms:[{id,name,bld,use,sort}], fixed:[{room,days,hours,label}], providers:[{id,room,days}], summary:{...}}
create or replace function public.sh_import_rooms(p_phone text, p_pin text, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare u jsonb := public._sh_auth(p_phone, p_pin); r jsonb; nf int := 0; np int := 0; nr int := 0;
begin
  perform public._sh_w(u);
  if not public._sh_importer(u) then raise exception 'forbidden'; end if;
  if jsonb_typeof(p->'rooms') <> 'array' or jsonb_typeof(p->'fixed') <> 'array' or jsonb_typeof(p->'providers') <> 'array'
     or jsonb_array_length(p->'rooms') = 0 or jsonb_array_length(p->'rooms') > 80 or jsonb_array_length(p->'fixed') > 400 then
    raise exception 'bad_input'; end if;
  for r in select * from jsonb_array_elements(p->'rooms') loop
    if coalesce(r->>'id','') !~ '^[0-9]{1,3}$' or btrim(coalesce(r->>'name','')) = '' then raise exception 'bad_input'; end if;
    insert into public.sh_rooms(id, name, bld, use, sort)
    values (r->>'id', left(btrim(r->>'name'),60), left(coalesce(r->>'bld',''),80), left(coalesce(r->>'use',''),80), coalesce((r->>'sort')::int, 0))
    on conflict (id) do update set name = excluded.name, bld = excluded.bld, use = excluded.use, sort = excluded.sort;
    nr := nr + 1;
  end loop;
  delete from public.sh_fixed where true;
  for r in select * from jsonb_array_elements(p->'fixed') loop
    if not exists (select 1 from public.sh_rooms where id = r->>'room') then raise exception 'bad_input'; end if;
    insert into public.sh_fixed(room, days, hours, label)
    values (r->>'room',
      array(select x::int from jsonb_array_elements_text(r->'days') x where x ~ '^[0-5]$'),
      array(select x::int from jsonb_array_elements_text(r->'hours') x where x ~ '^[1-8]$'),
      left(btrim(coalesce(r->>'label','')),80));
    nf := nf + 1;
  end loop;
  for r in select * from jsonb_array_elements(p->'providers') loop
    update public.sh_providers set
      room = case when r ? 'room' and exists (select 1 from public.sh_rooms where id = r->>'room') then r->>'room' else room end,
      days = case when jsonb_typeof(r->'days') = 'array' and jsonb_array_length(r->'days') > 0
                  then array(select x::int from jsonb_array_elements_text(r->'days') x where x ~ '^[0-5]$') else days end,
      updated_at = now(), updated_by = u->>'name'
    where id = r->>'id';
    if found then np := np + 1; end if;
  end loop;
  insert into public.sh_settings(key, value, updated_by) values ('rooms_sheet', jsonb_build_object('last', jsonb_build_object('at', now(), 'by', u->>'name', 'rooms', nr, 'fixed', nf, 'providers', np)), u->>'name')
  on conflict (key) do update set value = public.sh_settings.value || jsonb_build_object('last', jsonb_build_object('at', now(), 'by', u->>'name', 'rooms', nr, 'fixed', nf, 'providers', np)),
    updated_at = now(), updated_by = excluded.updated_by;
  return jsonb_build_object('ok', true, 'rooms', nr, 'fixed', nf, 'providers', np);
end $$;

revoke all on function public._sh_importer(jsonb) from public, anon, authenticated;
revoke all on function public.sh_import_info(text,text), public.sh_import_rooms(text,text,jsonb) from public;
grant execute on function public.sh_import_info(text,text), public.sh_import_rooms(text,text,jsonb) to anon, authenticated;
-- מזהה הגיליון נטען ישירות למסד (לא בריפו):
-- insert into public.sh_settings(key, value) values ('rooms_sheet', '{"id":"<sheet id>","tab":"חדרים"}') on conflict (key) do update set value = public.sh_settings.value || excluded.value;
