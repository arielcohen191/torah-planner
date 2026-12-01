-- תורנויות חצר: קישור אחד לכל הצוות — כניסה בטלפון + סיסמה, ורואים רק את התורנויות האישיות.
-- מורים (במילוי מקום / במפת כיתה): אותה סיסמה של מפת כיתה (mk_access).
-- מי שאין לו חשבון שם (סייעות): טלפון ב-toranut_contacts וסיסמה משלו שם — בלי גישה למפת כיתה.

create table if not exists public.toranut_contacts (
  phone text primary key,
  name text not null,
  pin_hash text,
  fails int not null default 0,
  locked_until timestamptz,
  created_at timestamptz not null default now()
);
alter table public.toranut_contacts enable row level security;

create or replace function public._toranut_words(p text)
returns text language sql immutable set search_path to '' as $$
  select coalesce(string_agg(w, ' ' order by w), '')
  from unnest(regexp_split_to_array(regexp_replace(replace(coalesce(p,''),'הרב ',''),'[^א-תa-zA-Z ]','','g'), '\s+')) w where w <> ''
$$;

-- מזהה איש צוות בלוח לפי טלפון: מערכת שעות (מילוי מקום) → אנשי קשר של התורנויות → מפת כיתה → לוח הנהלה
create or replace function public._toranut_staff_for(p_phone text)
returns text language plpgsql stable security definer set search_path to '' as $$
declare ph text := public._mk_phone(p_phone); d jsonb; n text; sid text;
begin
  if ph !~ '^0[0-9]{8,9}$' then return null; end if;
  select data into d from public.toranut_state where id=1;
  select t.name into n from public.milui_teachers t where t.active and public._mk_phone(t.phone)=ph limit 1;
  if n is not null then
    select s->>'id' into sid from jsonb_array_elements(d->'staff') s where s->>'tt'=n limit 1;
    if sid is not null then return sid; end if;
  end if;
  for n in select x from (
      select name x, 1 o from public.toranut_contacts where phone=ph
      union all select t.name, 2 from public.milui_teachers t where t.active and public._mk_phone(t.phone)=ph
      union all select name, 3 from public.mk_access where phone=ph
      union all select name, 4 from public.hanhala_staff where public._mk_phone(phone)=ph) q order by o loop
    select s->>'id' into sid from jsonb_array_elements(d->'staff') s
      where public._toranut_words(s->>'name') = public._toranut_words(n) limit 1;
    if sid is not null then return sid; end if;
  end loop;
  return null;
end $$;

create or replace function public._toranut_my_payload(sid text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare d jsonb; u timestamptz;
begin
  select data, updated_at into d, u from public.toranut_state where id=1;
  return jsonb_build_object(
    'name', (select s->>'name' from jsonb_array_elements(d->'staff') s where s->>'id'=sid limit 1),
    'keys', coalesce((select jsonb_agg(k order by k) from jsonb_each_text(d->'plan'->'assign') a(k,v) where v=sid),'[]'::jsonb),
    'yards', coalesce(d->'yards','{}'::jsonb),
    'at', d->'plan'->'at',
    'updated_at', u);
end $$;

-- האם הסיסמה מנוהלת במפת כיתה (מורה) או כאן (סייעת וכו')
create or replace function public._toranut_uses_mk(ph text)
returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.mk_access where phone=ph)
      or exists (select 1 from public.milui_teachers t where t.active and not coalesce(t.is_external,false) and public._mk_phone(t.phone)=ph)
$$;

create or replace function public.toranut_me_check(p_phone text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare ph text := public._mk_phone(p_phone); sid text := public._toranut_staff_for(p_phone); has boolean;
begin
  if sid is null then return jsonb_build_object('status','none'); end if;
  if public._toranut_uses_mk(ph) then
    select pin_hash is not null into has from public.mk_access where phone=ph;
  else
    select pin_hash is not null into has from public.toranut_contacts where phone=ph;
  end if;
  return jsonb_build_object('status', case when coalesce(has,false) then 'pin' else 'new' end, 'mk', public._toranut_uses_mk(ph));
end $$;

create or replace function public.toranut_me_login(p_phone text, p_pin text)
returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare ph text := public._mk_phone(p_phone); sid text := public._toranut_staff_for(p_phone); a public.mk_access; c public.toranut_contacts;
begin
  if sid is null then return jsonb_build_object('error','none'); end if;
  if public._toranut_uses_mk(ph) then
    a := public._mk_auth(ph, p_pin);
    if a.phone is null then return jsonb_build_object('error', coalesce(a.name,'bad')); end if;
  else
    select * into c from public.toranut_contacts where phone=ph;
    if c.phone is null or c.pin_hash is null then return jsonb_build_object('error','bad'); end if;
    if c.locked_until is not null and c.locked_until > now() then return jsonb_build_object('error','locked'); end if;
    if c.pin_hash <> extensions.crypt(coalesce(p_pin,''), c.pin_hash) then
      update public.toranut_contacts set fails=fails+1, locked_until=case when fails+1>=5 then now()+interval '15 minutes' end where phone=ph;
      return jsonb_build_object('error','bad');
    end if;
    if c.fails>0 then update public.toranut_contacts set fails=0, locked_until=null where phone=ph; end if;
  end if;
  return public._toranut_my_payload(sid);
end $$;

create or replace function public.toranut_me_create(p_phone text, p_new_pin text)
returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare ph text := public._mk_phone(p_phone); sid text := public._toranut_staff_for(p_phone); r jsonb;
begin
  if sid is null then return jsonb_build_object('error','none'); end if;
  if length(coalesce(p_new_pin,'')) not between 4 and 30 then return jsonb_build_object('error','pin_format'); end if;
  if public._toranut_uses_mk(ph) then
    r := public.mk_create_pin(ph, p_new_pin);
    if r ? 'error' then return r; end if;
  else
    update public.toranut_contacts set pin_hash=extensions.crypt(p_new_pin, extensions.gen_salt('bf')), fails=0, locked_until=null
      where phone=ph and pin_hash is null;
    if not found then return jsonb_build_object('error','bad'); end if;
  end if;
  return public._toranut_my_payload(sid);
end $$;

-- מנהלים: אנשי קשר (טלפון + שם) למי שאין לו חשבון במערכת
create or replace function public.toranut_contacts_set(p_phone text, p jsonb)
returns int language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); x jsonb; k int := 0;
begin
  for x in select * from jsonb_array_elements(coalesce(p,'[]')) loop
    insert into public.toranut_contacts(phone,name) values (public._mk_phone(x->>'phone'), x->>'name')
    on conflict (phone) do update set name=excluded.name;
    k := k+1;
  end loop;
  return k;
end $$;

-- הקישור הסודי הקיים — עכשיו דרך אותו payload
create or replace function public.toranut_my(p_token text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare sid text;
begin
  select staff_id into sid from public.toranut_links where token=p_token;
  if sid is null then raise exception 'bad_link'; end if;
  return public._toranut_my_payload(sid);
end $$;

revoke all on function public._toranut_staff_for(text) from public, anon, authenticated;
revoke all on function public._toranut_my_payload(text) from public, anon, authenticated;
revoke all on function public._toranut_uses_mk(text) from public, anon, authenticated;
revoke all on function public.toranut_me_check(text) from public;
revoke all on function public.toranut_me_login(text,text) from public;
revoke all on function public.toranut_me_create(text,text) from public;
revoke all on function public.toranut_contacts_set(text,jsonb) from public;
grant execute on function public.toranut_me_check(text) to anon, authenticated;
grant execute on function public.toranut_me_login(text,text) to anon, authenticated;
grant execute on function public.toranut_me_create(text,text) to anon, authenticated;
grant execute on function public.toranut_contacts_set(text,jsonb) to anon, authenticated;
