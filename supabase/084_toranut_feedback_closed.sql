-- סגירת המשובים מהדף האישי (משוב על החצרות + הערה להנהלה). הדגל נשמר ב־toranut_state.data.feedbackClosed
create or replace function public._toranut_appeal_add(sid text, p_keys jsonb, p_body text)
 returns jsonb language plpgsql security definer set search_path to '' as $function$
declare nm text;
begin
  if coalesce((select (data->>'feedbackClosed')::boolean from public.toranut_state where id=1), false) then
    return jsonb_build_object('error','closed'); end if;
  if length(trim(coalesce(p_body,''))) < 2 then return jsonb_build_object('error','empty'); end if;
  if (select count(*) from public.toranut_appeals where staff_id=sid and created_at > now() - interval '1 day') >= 5 then
    return jsonb_build_object('error','too_many'); end if;
  select s->>'name' into nm from public.toranut_state st, jsonb_array_elements(st.data->'staff') s where st.id=1 and s->>'id'=sid limit 1;
  insert into public.toranut_appeals(staff_id,name,keys,body) values (sid, nm, coalesce(p_keys,'[]'::jsonb), left(trim(p_body),2000));
  return jsonb_build_object('appeals', public._toranut_appeals_of(sid));
end $function$;

create or replace function public._toranut_my_payload(sid text)
 returns jsonb language plpgsql stable security definer set search_path to '' as $function$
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
    'ack_old', ak.sig is not null and ak.sig <> sg,
    'fb_closed', coalesce((d->>'feedbackClosed')::boolean, false));
end $function$;
