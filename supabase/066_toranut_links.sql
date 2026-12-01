-- תורנויות חצר: קישור סודי אישי לכל איש צוות — רואה רק את התורנויות שלו, בלי עריכה
create table if not exists public.toranut_links (
  token text primary key default replace(gen_random_uuid()::text,'-',''),
  staff_id text not null unique,
  created_at timestamptz not null default now(),
  created_by text
);
alter table public.toranut_links enable row level security;

-- מנהלים: יוצר קישור לכל מי שעדיין אין לו, ומחזיר {staff_id: token}
create or replace function public.toranut_links_get(p_phone text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone);
begin
  insert into public.toranut_links(staff_id, created_by)
  select s->>'id', me from public.toranut_state st, jsonb_array_elements(st.data->'staff') s
  where st.id=1 and s->>'id' is not null
  on conflict (staff_id) do nothing;
  return coalesce((select jsonb_object_agg(staff_id, token) from public.toranut_links),'{}'::jsonb);
end $$;

-- מנהלים: קישור חדש לאדם אחד (הקודם מפסיק לעבוד)
create or replace function public.toranut_link_renew(p_phone text, p_staff text)
returns text language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); t text;
begin
  delete from public.toranut_links where staff_id=p_staff;
  insert into public.toranut_links(staff_id, created_by) values (p_staff, me) returning token into t;
  return t;
end $$;

-- איש צוות (בלי כניסה): רק השם והתורנויות שלו
create or replace function public.toranut_my(p_token text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare sid text; d jsonb; u timestamptz;
begin
  select staff_id into sid from public.toranut_links where token=p_token;
  if sid is null then raise exception 'bad_link'; end if;
  select data, updated_at into d, u from public.toranut_state where id=1;
  return jsonb_build_object(
    'name', (select s->>'name' from jsonb_array_elements(d->'staff') s where s->>'id'=sid limit 1),
    'keys', coalesce((select jsonb_agg(k order by k) from jsonb_each_text(d->'plan'->'assign') a(k,v) where v=sid),'[]'::jsonb),
    'yards', coalesce(d->'yards','{}'::jsonb),
    'at', d->'plan'->'at',
    'updated_at', u);
end $$;

revoke all on function public.toranut_links_get(text) from public;
revoke all on function public.toranut_link_renew(text,text) from public;
revoke all on function public.toranut_my(text) from public;
grant execute on function public.toranut_links_get(text) to anon, authenticated;
grant execute on function public.toranut_link_renew(text,text) to anon, authenticated;
grant execute on function public.toranut_my(text) to anon, authenticated;
