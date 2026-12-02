-- תורנויות חצר: רק החלפה הדדית — חובה לבחור תורנות של העמית/ה במקום (בלי העברה חד־צדדית)
create or replace function public.toranut_sw_request(p_phone text, p_pin text, p_token text, p_a_key text, p_b_sid text, p_b_key text, p_note text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare sid text := public._toranut_auth(p_phone, p_pin, p_token); d jsonb; dl timestamptz;
begin
  select data into d from public.toranut_state where id=1;
  dl := nullif(d->>'swapDeadline','')::timestamptz;
  if dl is not null and now() > dl then return jsonb_build_object('error','closed'); end if;
  if d->'plan'->'assign'->>p_a_key is distinct from sid then return jsonb_build_object('error','not_yours'); end if;
  if p_b_sid = sid or not exists (select 1 from jsonb_array_elements(d->'staff') s where s->>'id'=p_b_sid) then return jsonb_build_object('error','bad_partner'); end if;
  if coalesce(p_b_key,'') = '' then return jsonb_build_object('error','need_swap'); end if;
  if d->'plan'->'assign'->>p_b_key is distinct from p_b_sid then return jsonb_build_object('error','bad_partner_key'); end if;
  if exists (select 1 from public.toranut_swaps where status in ('pending_b','pending_admin') and (a_key=p_a_key or b_key=p_a_key or (coalesce(p_b_key,'')<>'' and (a_key=p_b_key or b_key=p_b_key)))) then
    return jsonb_build_object('error','already'); end if;
  if (select count(*) from public.toranut_swaps where a_sid=sid and created_at > now() - interval '1 day') >= 6 then return jsonb_build_object('error','too_many'); end if;
  insert into public.toranut_swaps(a_sid,a_name,a_key,b_sid,b_name,b_key,note)
  values (sid, (select s->>'name' from jsonb_array_elements(d->'staff') s where s->>'id'=sid limit 1), p_a_key,
          p_b_sid, (select s->>'name' from jsonb_array_elements(d->'staff') s where s->>'id'=p_b_sid limit 1), nullif(p_b_key,''), left(coalesce(p_note,''),500));
  return jsonb_build_object('swaps', public._toranut_swaps_of(sid));
end $$;
