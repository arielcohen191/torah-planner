-- תורנויות חצר: בקשות החלפה מתואמות.
-- א' מבקש/ת (התורנות שלו ← ב', ולפעמים התורנות של ב' ← א') → ב' מאשר/ת בדף שלו → ההנהלה מאשרת → הלוח מתעדכן ונעול.
-- מועד אחרון להגשה: data.swapDeadline בלוח (ריק = פתוח).
create table if not exists public.toranut_swaps (
  id bigserial primary key,
  a_sid text not null, a_name text, a_key text not null,
  b_sid text not null, b_name text, b_key text,          -- b_key ריק = העברה חד־צדדית (ב' לוקח/ת בלי לתת)
  note text,
  status text not null default 'pending_b',             -- pending_b | pending_admin | approved | rejected | declined | canceled
  created_at timestamptz not null default now(),
  b_at timestamptz, admin_at timestamptz, admin_by text, admin_note text
);
alter table public.toranut_swaps enable row level security;

-- זיהוי איש צוות: קישור סודי, או טלפון + סיסמה
create or replace function public._toranut_auth(p_phone text, p_pin text, p_token text)
returns text language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare sid text; r jsonb;
begin
  if coalesce(p_token,'') <> '' then
    select staff_id into sid from public.toranut_links where token=p_token;
    if sid is null then raise exception 'bad_link'; end if;
    return sid;
  end if;
  r := public.toranut_me_login(p_phone, p_pin);
  if r ? 'error' then raise exception '%', r->>'error'; end if;
  return public._toranut_staff_for(p_phone);
end $$;

create or replace function public._toranut_swaps_of(sid text)
returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(to_jsonb(s) - 'admin_by' order by s.created_at desc),'[]'::jsonb)
  from public.toranut_swaps s where s.a_sid=sid or s.b_sid=sid
$$;

-- איש צוות: הבקשות שלו + רשימת אנשי הצוות ותורנויותיהם (לבחירת עם מי להחליף; הלוח ממילא תלוי בבית הספר) + המועד האחרון
create or replace function public.toranut_sw_list(p_phone text, p_pin text, p_token text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare sid text := public._toranut_auth(p_phone, p_pin, p_token); d jsonb;
begin
  select data into d from public.toranut_state where id=1;
  return jsonb_build_object('me', sid, 'swaps', public._toranut_swaps_of(sid), 'deadline', d->'swapDeadline',
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', s->>'id', 'name', s->>'name',
        'keys', coalesce((select jsonb_agg(k order by k) from jsonb_each_text(d->'plan'->'assign') a(k,v) where v=s->>'id'),'[]'::jsonb)) order by s->>'name')
      from jsonb_array_elements(d->'staff') s where s->>'id'<>sid),'[]'::jsonb));
end $$;

create or replace function public.toranut_sw_request(p_phone text, p_pin text, p_token text, p_a_key text, p_b_sid text, p_b_key text, p_note text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare sid text := public._toranut_auth(p_phone, p_pin, p_token); d jsonb; dl timestamptz;
begin
  select data into d from public.toranut_state where id=1;
  dl := nullif(d->>'swapDeadline','')::timestamptz;
  if dl is not null and now() > dl then return jsonb_build_object('error','closed'); end if;
  if d->'plan'->'assign'->>p_a_key is distinct from sid then return jsonb_build_object('error','not_yours'); end if;
  if p_b_sid = sid or not exists (select 1 from jsonb_array_elements(d->'staff') s where s->>'id'=p_b_sid) then return jsonb_build_object('error','bad_partner'); end if;
  if coalesce(p_b_key,'') <> '' and d->'plan'->'assign'->>p_b_key is distinct from p_b_sid then return jsonb_build_object('error','bad_partner_key'); end if;
  if exists (select 1 from public.toranut_swaps where status in ('pending_b','pending_admin') and (a_key=p_a_key or b_key=p_a_key or (coalesce(p_b_key,'')<>'' and (a_key=p_b_key or b_key=p_b_key)))) then
    return jsonb_build_object('error','already'); end if;
  if (select count(*) from public.toranut_swaps where a_sid=sid and created_at > now() - interval '1 day') >= 6 then return jsonb_build_object('error','too_many'); end if;
  insert into public.toranut_swaps(a_sid,a_name,a_key,b_sid,b_name,b_key,note)
  values (sid, (select s->>'name' from jsonb_array_elements(d->'staff') s where s->>'id'=sid limit 1), p_a_key,
          p_b_sid, (select s->>'name' from jsonb_array_elements(d->'staff') s where s->>'id'=p_b_sid limit 1), nullif(p_b_key,''), left(coalesce(p_note,''),500));
  return jsonb_build_object('swaps', public._toranut_swaps_of(sid));
end $$;

-- ב': מאשר/ת או דוחה. א': מבטל/ת בקשה שעוד לא הוכרעה
create or replace function public.toranut_sw_answer(p_phone text, p_pin text, p_token text, p_id bigint, p_action text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare sid text := public._toranut_auth(p_phone, p_pin, p_token); w public.toranut_swaps;
begin
  select * into w from public.toranut_swaps where id=p_id;
  if w.id is null then return jsonb_build_object('error','bad'); end if;
  if p_action='accept' and w.b_sid=sid and w.status='pending_b' then
    update public.toranut_swaps set status='pending_admin', b_at=now() where id=p_id;
  elsif p_action='decline' and w.b_sid=sid and w.status='pending_b' then
    update public.toranut_swaps set status='declined', b_at=now() where id=p_id;
  elsif p_action='cancel' and w.a_sid=sid and w.status in ('pending_b','pending_admin') then
    update public.toranut_swaps set status='canceled' where id=p_id;
  else return jsonb_build_object('error','bad'); end if;
  return jsonb_build_object('swaps', public._toranut_swaps_of(sid));
end $$;

-- מנהלים
create or replace function public.toranut_sw_admin_list(p_phone text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone);
begin
  return coalesce((select jsonb_agg(to_jsonb(s) order by (s.status='pending_admin') desc, s.created_at desc)
    from (select * from public.toranut_swaps where status not in ('canceled') order by created_at desc limit 300) s),'[]'::jsonb);
end $$;

-- אישור: מעדכן את הלוח (ונועל), אם התורנויות עדיין אצל אותם אנשים. דחייה: עם הערה.
create or replace function public.toranut_sw_decide(p_phone text, p_id bigint, p_approve boolean, p_note text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); w public.toranut_swaps; d jsonb; nt timestamptz := now();
begin
  select * into w from public.toranut_swaps where id=p_id for update;
  if w.id is null or w.status <> 'pending_admin' then return jsonb_build_object('error','bad'); end if;
  if not p_approve then
    update public.toranut_swaps set status='rejected', admin_at=nt, admin_by=me, admin_note=left(coalesce(p_note,''),500) where id=p_id;
    return jsonb_build_object('ok',true);
  end if;
  select data into d from public.toranut_state where id=1 for update;
  if d->'plan'->'assign'->>w.a_key is distinct from w.a_sid or (w.b_key is not null and d->'plan'->'assign'->>w.b_key is distinct from w.b_sid) then
    return jsonb_build_object('error','changed'); end if;
  d := jsonb_set(d, array['plan','assign',w.a_key], to_jsonb(w.b_sid));
  d := jsonb_set(d, array['plan','locked',w.a_key], to_jsonb(w.b_sid), true);
  if w.b_key is not null then
    d := jsonb_set(d, array['plan','assign',w.b_key], to_jsonb(w.a_sid));
    d := jsonb_set(d, array['plan','locked',w.b_key], to_jsonb(w.a_sid), true);
  end if;
  update public.toranut_state set data=d, updated_at=nt, updated_by=me||' (אישור החלפה #'||p_id||')' where id=1;
  update public.toranut_swaps set status='approved', admin_at=nt, admin_by=me, admin_note=left(coalesce(p_note,''),500) where id=p_id;
  return jsonb_build_object('ok',true,'updated_at',nt);
end $$;

revoke all on function public._toranut_auth(text,text,text) from public, anon, authenticated;
revoke all on function public._toranut_swaps_of(text) from public, anon, authenticated;
revoke all on function public.toranut_sw_list(text,text,text) from public;
revoke all on function public.toranut_sw_request(text,text,text,text,text,text,text) from public;
revoke all on function public.toranut_sw_answer(text,text,text,bigint,text) from public;
revoke all on function public.toranut_sw_admin_list(text) from public;
revoke all on function public.toranut_sw_decide(text,bigint,boolean,text) from public;
grant execute on function public.toranut_sw_list(text,text,text) to anon, authenticated;
grant execute on function public.toranut_sw_request(text,text,text,text,text,text,text) to anon, authenticated;
grant execute on function public.toranut_sw_answer(text,text,text,bigint,text) to anon, authenticated;
grant execute on function public.toranut_sw_admin_list(text) to anon, authenticated;
grant execute on function public.toranut_sw_decide(text,bigint,boolean,text) to anon, authenticated;
