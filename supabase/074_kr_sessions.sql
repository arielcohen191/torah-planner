-- כניסה בסיסמה לכל כלי הצוות (לוח הנהלה, מילוי מקום, תורנויות, יום הורים לצוות).
-- עד עכשיו הכלים האלה זיהו לפי מספר טלפון בלבד. מעכשיו: מזדהים פעם אחת בטלפון + סיסמה (אותה סיסמה של מפת כיתה),
-- השרת מנפיק אסימון כניסה, והדפדפן מצרף אותו לכל קריאה כסיומת של הטלפון: "0501234567~<אסימון>".
-- האסימון באותיות בלבד, ולכן milui_norm/_mk_phone (שמשאירות ספרות) ממשיכות לעבוד בלי שינוי בכל הפונקציות הקיימות.
-- האכיפה עצמה: בקובץ הבא (_hanhala_me, milui_who, _ruchi_user דורשות אסימון תקף).

create table if not exists public.kr_sessions(
  token text primary key, phone text not null, as_by text,
  created_at timestamptz not null default now(), expires_at timestamptz not null);
create index if not exists kr_sessions_phone on public.kr_sessions(phone);
alter table public.kr_sessions enable row level security;
revoke all on public.kr_sessions from anon, authenticated;

-- סיסמאות למי שאין לו (ולא אמורה להיות לו) שורה במפת כיתה: למשל אב הבית, רב בית הספר, ממלאי מקום חיצוניים
create table if not exists public.kr_pins(
  phone text primary key, pin_hash text, fails int not null default 0, locked_until timestamptz,
  updated_at timestamptz not null default now());
alter table public.kr_pins enable row level security;
revoke all on public.kr_pins from anon, authenticated;

create or replace function public._kr_kind(ph text) returns text language sql stable security definer set search_path to '' as $$
  select case
    when exists (select 1 from public.mk_access where phone = ph) then 'mk'
    when ph ~ '^0[0-9]{8,9}$' and exists (select 1 from public.milui_teachers t where t.active and not coalesce(t.is_external,false) and public._mk_phone(t.phone) = ph) then 'mk'
    when exists (select 1 from public.hanhala_staff where phone = ph)
      or exists (select 1 from public.milui_admins a where public.milui_norm(a.phone) = ph)
      or exists (select 1 from public.milui_teachers t where t.active and public.milui_norm(t.phone) = ph) then 'kr'
  end $$;

create or replace function public._kr_new_session(ph text, p_as_by text, p_days int) returns text language plpgsql security definer set search_path to '' as $$
declare tok text := translate(encode(extensions.gen_random_bytes(24), 'hex'), '0123456789', 'ghijklmnop');
begin
  delete from public.kr_sessions where expires_at < now();
  insert into public.kr_sessions(token, phone, as_by, expires_at) values (tok, ph, p_as_by, now() + make_interval(days => p_days));
  return tok;
end $$;

-- מחזיר את הטלפון אם הסיומת היא אסימון תקף של אותו טלפון; אחרת null
create or replace function public._kr_sess(p text) returns text language plpgsql stable security definer set search_path to '' as $$
declare tok text := split_part(coalesce(p,''), '~', 2); ph text := public.milui_norm(split_part(coalesce(p,''), '~', 1)); ab text; ok boolean;
begin
  if tok = '' or ph = '' then return null; end if;
  select true, s.as_by into ok, ab from public.kr_sessions s where s.token = tok and s.phone = ph and s.expires_at > now();
  if not coalesce(ok, false) then return null; end if;
  if ab is not null then perform set_config('kr.view_as', '1', true); end if;
  return ph;
end $$;

create or replace function public.kr_check(p_phone text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare ph text := public.milui_norm(p_phone); k text := public._kr_kind(ph);
begin
  if k is null then return jsonb_build_object('status', 'none'); end if;
  if k = 'mk' then return public.mk_check_phone(ph); end if;
  return jsonb_build_object('status', case when exists (select 1 from public.kr_pins where phone = ph and pin_hash is not null) then 'pin' else 'new' end);
end $$;

create or replace function public.kr_login(p_phone text, p_pin text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare ph text := public.milui_norm(p_phone); k text := public._kr_kind(ph); a public.mk_access; r public.kr_pins;
begin
  if k is null then return jsonb_build_object('error', 'none'); end if;
  if left(coalesce(p_pin, ''), 6) = 'kr-as:' then return jsonb_build_object('error', 'bad'); end if;
  if k = 'mk' then
    a := public._mk_auth(ph, p_pin);
    if a.phone is null then return jsonb_build_object('error', coalesce(a.name, 'bad')); end if;
  else
    select * into r from public.kr_pins where phone = ph;
    if r.phone is null or r.pin_hash is null then return jsonb_build_object('error', 'bad'); end if;
    if r.locked_until is not null and r.locked_until > now() then return jsonb_build_object('error', 'locked'); end if;
    if r.pin_hash <> extensions.crypt(coalesce(p_pin, ''), r.pin_hash) then
      update public.kr_pins set fails = fails + 1, locked_until = case when fails + 1 >= 5 then now() + interval '15 minutes' else null end where phone = ph;
      return jsonb_build_object('error', 'bad');
    end if;
    if r.fails > 0 then update public.kr_pins set fails = 0, locked_until = null where phone = ph; end if;
  end if;
  return jsonb_build_object('token', public._kr_new_session(ph, null, 180), 'phone', ph);
end $$;

create or replace function public.kr_create(p_phone text, p_new_pin text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare ph text := public.milui_norm(p_phone); k text := public._kr_kind(ph); res jsonb;
begin
  if k is null then return jsonb_build_object('error', 'none'); end if;
  if length(coalesce(p_new_pin, '')) not between 4 and 30 then return jsonb_build_object('error', 'pin_format'); end if;
  if k = 'mk' then
    res := public.mk_create_pin(ph, p_new_pin);
    if res ? 'error' then return res; end if;
  else
    insert into public.kr_pins(phone, pin_hash) values (ph, extensions.crypt(p_new_pin, extensions.gen_salt('bf')))
      on conflict (phone) do update set pin_hash = excluded.pin_hash, fails = 0, locked_until = null, updated_at = now()
      where public.kr_pins.pin_hash is null;
    if not found then return jsonb_build_object('error', 'bad'); end if;
  end if;
  return jsonb_build_object('token', public._kr_new_session(ph, null, 180), 'phone', ph);
end $$;

-- "בנעליים של": אסימון צפייה בשם איש צוות אחר. רק למנהל בית הספר ולמנהל המערכת, ורק מכניסה רגילה (לא מתוך צפייה).
create or replace function public.kr_as_start(p_phone text, p_target text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public._kr_sess(p_phone); tg text := public.milui_norm(p_target);
begin
  if me is null or coalesce(current_setting('kr.view_as', true), '') = '1' then raise exception 'no_access'; end if;
  if not exists (select 1 from public.hanhala_staff_roles where phone = me and role_id in ('sysadmin', 'principal')) then
    return jsonb_build_object('error', 'forbidden'); end if;
  if tg = '' or public._kr_kind(tg) is null then return jsonb_build_object('error', 'no_target'); end if;
  delete from public.kr_sessions where as_by = me;
  return jsonb_build_object('token', public._kr_new_session(tg, me, 30));
end $$;

create or replace function public.kr_logout(p_phone text) returns void language plpgsql security definer set search_path to '' as $$
declare tok text := split_part(coalesce(p_phone,''), '~', 2); ph text := public.milui_norm(split_part(coalesce(p_phone,''), '~', 1)); s public.kr_sessions;
begin
  select * into s from public.kr_sessions where token = tok and phone = ph;
  if s.token is null then return; end if;
  delete from public.kr_sessions where token = tok;
  if s.as_by is null then delete from public.kr_sessions where as_by = ph; end if;
end $$;

-- שינוי או איפוס סיסמה במפת כיתה מנתק את הכניסות הקיימות של אותו אדם
create or replace function public._kr_pin_changed() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  delete from public.kr_sessions where phone = public.milui_norm(new.phone) and as_by is null;
  return new;
end $$;
create or replace trigger kr_pin_changed after update of pin_hash on public.mk_access
  for each row when (old.pin_hash is distinct from new.pin_hash) execute function public._kr_pin_changed();

revoke execute on function public._kr_kind(text), public._kr_new_session(text, text, int), public._kr_sess(text), public._kr_pin_changed() from public, anon, authenticated;
grant execute on function public.kr_check(text), public.kr_login(text, text), public.kr_create(text, text), public.kr_as_start(text, text), public.kr_logout(text) to anon, authenticated;
