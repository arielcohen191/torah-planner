-- תורנויות חצר: "קיבלתי" — איש צוות מאשר שראה את התורנויות שלו. האישור נשמר עם חתימה של רשימת התורנויות,
-- ואם הלוח שלו משתנה — האישור כבר לא בתוקף (צריך לאשר שוב).
create table if not exists public.toranut_acks (
  staff_id text primary key,
  sig text not null,
  at timestamptz not null default now()
);
alter table public.toranut_acks enable row level security;

create or replace function public._toranut_sig(sid text)
returns text language sql stable security definer set search_path to '' as $$
  select md5(coalesce((select string_agg(k, ',' order by k) from public.toranut_state st, jsonb_each_text(st.data->'plan'->'assign') a(k,v) where st.id=1 and v=sid),''))
$$;

create or replace function public._toranut_my_payload(sid text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare d jsonb; u timestamptz; sg text := public._toranut_sig(sid); ak public.toranut_acks;
begin
  select data, updated_at into d, u from public.toranut_state where id=1;
  select * into ak from public.toranut_acks where staff_id=sid;
  return jsonb_build_object(
    'name', (select s->>'name' from jsonb_array_elements(d->'staff') s where s->>'id'=sid limit 1),
    'keys', coalesce((select jsonb_agg(k order by k) from jsonb_each_text(d->'plan'->'assign') a(k,v) where v=sid),'[]'::jsonb),
    'yards', coalesce(d->'yards','{}'::jsonb),
    'at', d->'plan'->'at',
    'updated_at', u,
    'ack', case when ak.sig = sg then ak.at end,
    'ack_old', ak.sig is not null and ak.sig <> sg);
end $$;

create or replace function public._toranut_ack(sid text)
returns jsonb language plpgsql security definer set search_path to '' as $$
begin
  insert into public.toranut_acks(staff_id, sig, at) values (sid, public._toranut_sig(sid), now())
  on conflict (staff_id) do update set sig=excluded.sig, at=excluded.at;
  return public._toranut_my_payload(sid);
end $$;

-- אישור דרך הכניסה בטלפון + סיסמה
create or replace function public.toranut_me_ack(p_phone text, p_pin text)
returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare r jsonb := public.toranut_me_login(p_phone, p_pin);
begin
  if r ? 'error' then return r; end if;
  return public._toranut_ack(public._toranut_staff_for(p_phone));
end $$;

-- אישור דרך הקישור הסודי האישי
create or replace function public.toranut_my_ack(p_token text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare sid text;
begin
  select staff_id into sid from public.toranut_links where token=p_token;
  if sid is null then raise exception 'bad_link'; end if;
  return public._toranut_ack(sid);
end $$;

-- מנהלים: מי אישר (ובתוקף ללוח הנוכחי)
create or replace function public.toranut_acks_get(p_phone text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone);
begin
  return coalesce((select jsonb_object_agg(staff_id, jsonb_build_object('at', at, 'ok', sig = public._toranut_sig(staff_id))) from public.toranut_acks),'{}'::jsonb);
end $$;

revoke all on function public._toranut_sig(text) from public, anon, authenticated;
revoke all on function public._toranut_ack(text) from public, anon, authenticated;
revoke all on function public.toranut_me_ack(text,text) from public;
revoke all on function public.toranut_my_ack(text) from public;
revoke all on function public.toranut_acks_get(text) from public;
grant execute on function public.toranut_me_ack(text,text) to anon, authenticated;
grant execute on function public.toranut_my_ack(text) to anon, authenticated;
grant execute on function public.toranut_acks_get(text) to anon, authenticated;
