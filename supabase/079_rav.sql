-- רב בית הספר (/rav/): פניות של הצוות לרב דב קיראון, בכנפי רוח בנים ובנות.
-- הטופס פתוח לצוות בלי כניסה (גם לצוות הבנות, שאין לו כניסה לכלים). השרת מחזיר לציבור רק אילו שיעורים תפוסים, בלי פרטים.
-- מסך הרב: כניסה בטלפון וסיסמה (KRAuth), ורק מי שרשום ב־rav_admins רואה את הפניות.
-- הרב צריך להיות מוכר לכניסה (hanhala_staff או milui_admins) כדי שיוכל ליצור סיסמה.

create table if not exists public.rav_requests(
  id bigserial primary key,
  school text not null check (school in ('banim','banot')),
  name text not null, cls text, phone text not null, email text,
  topic text not null check (topic in ('inv','hal','con','oth','req')),
  kind text, who text, req_date date, slot text, subj text, details text,
  status text not null default 'new' check (status in ('new','ok','done','no')),
  note text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
alter table public.rav_requests enable row level security;
revoke all on public.rav_requests from anon, authenticated;
-- שיעור אחד = הזמנה פעילה אחת לכל בית ספר
create unique index if not exists rav_one_per_slot on public.rav_requests(school, req_date, slot)
  where topic = 'inv' and status in ('new','ok') and req_date is not null;

create table if not exists public.rav_admins(phone text primary key, name text);
alter table public.rav_admins enable row level security;
revoke all on public.rav_admins from anon, authenticated;
insert into public.rav_admins(phone, name) values ('0507482006', 'אריאל כהן') on conflict do nothing;
-- להוספת הרב: insert into public.rav_admins(phone, name) values ('05XXXXXXXX', 'הרב דב קיראון');

create or replace function public._rav_me(p_phone text) returns text language plpgsql stable security definer set search_path to '' as $$
declare ph text := public._kr_sess(p_phone);
begin
  if ph is null then return null; end if;
  if not exists (select 1 from public.rav_admins a where public.milui_norm(a.phone) = ph) then return null; end if;
  return ph;
end $$;

-- לבדיקת מסך הכניסה: האם הטלפון מורשה למסך הרב (בלי אסימון, רק כן/לא)
create or replace function public.rav_login(p_phone text) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.rav_admins a where public.milui_norm(a.phone) = public.milui_norm(split_part(coalesce(p_phone,''),'~',1)))
$$;

create or replace function public.rav_taken(p_school text) returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('d', req_date, 's', slot)), '[]'::jsonb)
  from public.rav_requests
  where school = p_school and topic = 'inv' and status in ('new','ok') and req_date >= (now() at time zone 'Asia/Jerusalem')::date
$$;

create or replace function public.rav_submit(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare t text := p->>'topic'; d date; nid bigint;
begin
  if coalesce(trim(p->>'name'),'') = '' or coalesce(trim(p->>'phone'),'') = '' then return jsonb_build_object('error','missing'); end if;
  if length(coalesce(p->>'details','')) > 4000 or length(coalesce(p->>'name','')) > 80 then return jsonb_build_object('error','long'); end if;
  if t = 'inv' then
    d := nullif(p->>'date','')::date;
    if d is null or coalesce(p->>'slot','') = '' then return jsonb_build_object('error','slot'); end if;
    if d < (now() at time zone 'Asia/Jerusalem')::date then return jsonb_build_object('error','slot'); end if;
  end if;
  -- הגנה בסיסית מהצפה: עד 20 פניות בשעה מאותו טלפון
  if (select count(*) from public.rav_requests where phone = public.milui_norm(p->>'phone') and created_at > now() - interval '1 hour') >= 20 then
    return jsonb_build_object('error','many'); end if;
  insert into public.rav_requests(school, name, cls, phone, email, topic, kind, who, req_date, slot, subj, details)
  values (p->>'school', trim(p->>'name'), nullif(trim(p->>'cls'),''), public.milui_norm(p->>'phone'), nullif(trim(p->>'email'),''),
          t, nullif(p->>'kind',''), nullif(p->>'who',''), d, nullif(p->>'slot',''), nullif(trim(p->>'subj'),''), nullif(trim(p->>'details'),''))
  returning id into nid;
  return jsonb_build_object('ok', true, 'id', nid);
exception when unique_violation then return jsonb_build_object('error','taken');
  when check_violation or invalid_datetime_format then return jsonb_build_object('error','bad');
end $$;

create or replace function public.rav_get(p_phone text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare ph text := public._rav_me(p_phone);
begin
  if ph is null then return jsonb_build_object('error','forbidden'); end if;
  return jsonb_build_object(
    'me', coalesce((select name from public.rav_admins a where public.milui_norm(a.phone) = ph), ''),
    'rows', coalesce((select jsonb_agg(to_jsonb(r) order by r.created_at desc) from public.rav_requests r
                      where r.created_at > now() - interval '400 days'), '[]'::jsonb));
end $$;

create or replace function public.rav_set(p_phone text, p_id bigint, p_status text, p_note text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare ph text := public._rav_me(p_phone);
begin
  if ph is null then return jsonb_build_object('error','forbidden'); end if;
  if current_setting('kr.view_as', true) = '1' then return jsonb_build_object('error','view_only'); end if;
  update public.rav_requests set status = coalesce(p_status, status), note = coalesce(p_note, note), updated_at = now() where id = p_id;
  return jsonb_build_object('ok', true);
exception when unique_violation then return jsonb_build_object('error','taken');
end $$;

revoke all on function public._rav_me(text) from public, anon, authenticated;
grant execute on function public.rav_login(text), public.rav_taken(text), public.rav_submit(jsonb),
  public.rav_get(text), public.rav_set(text, bigint, text, text) to anon, authenticated;
