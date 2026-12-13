-- רב בית הספר: ביקור קצר (10/15/20 דקות) בשעה מדויקת בתוך שיעור.
-- dur = משך הביקור בדקות; null = שיעור שלם.
-- מרווח מעבר של 5 דקות בין ביקור קצר לכל הזמנה אחרת (בשני בתי הספר). בין שני שיעורים שלמים אין מרווח, כי הם צמודים לצלצול.
-- נכתב על גבי הגרסה שבמסד (080).

alter table public.rav_requests add column if not exists dur int check (dur in (10,15,20));

drop function if exists public._rav_clash(date, time, time, bigint);
create or replace function public._rav_clash(p_date date, p_s time, p_e time, p_skip bigint, p_short boolean) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.rav_requests r
    where r.topic = 'inv' and r.status in ('new','ok') and r.req_date = p_date and r.id is distinct from p_skip and r.t_start is not null
      and case when p_short or r.dur is not null
               then r.t_start < p_e + interval '5 minutes' and p_s < r.t_end + interval '5 minutes'
               else r.t_start < p_e and p_s < r.t_end end)
$$;

create or replace function public.rav_taken() returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('d', req_date, 's', to_char(t_start,'HH24:MI'), 'e', to_char(t_end,'HH24:MI'), 'sh', dur is not null)), '[]'::jsonb)
  from public.rav_requests
  where topic = 'inv' and status in ('new','ok') and t_start is not null and req_date >= (now() at time zone 'Asia/Jerusalem')::date
$$;

create or replace function public.rav_submit(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare t text := p->>'topic'; d date; nid bigint; sl public.rav_slots; du int; vs time; ve time;
begin
  if coalesce(trim(p->>'name'),'') = '' or coalesce(trim(p->>'phone'),'') = '' then return jsonb_build_object('error','missing'); end if;
  if length(coalesce(p->>'details','')) > 4000 or length(coalesce(p->>'name','')) > 80 then return jsonb_build_object('error','long'); end if;
  if t = 'inv' then
    d := nullif(p->>'date','')::date;
    if d is null or coalesce(p->>'slot','') = '' then return jsonb_build_object('error','slot'); end if;
    if d < (now() at time zone 'Asia/Jerusalem')::date then return jsonb_build_object('error','slot'); end if;
    select * into sl from public.rav_slots where school = p->>'school' and dow = extract(dow from d)::int and label = p->>'slot';
    if sl.label is null then return jsonb_build_object('error','slot'); end if;
    du := nullif(p->>'dur','')::int;
    if du is null then vs := sl.t_start; ve := sl.t_end;
    else
      if du not in (10,15,20) then return jsonb_build_object('error','slot'); end if;
      vs := nullif(p->>'start','')::time;
      if vs is null or extract(minute from vs)::int % 5 <> 0 then return jsonb_build_object('error','slot'); end if;
      ve := vs + make_interval(mins => du);
      if vs < sl.t_start or ve > sl.t_end then return jsonb_build_object('error','slot'); end if;
    end if;
    perform pg_advisory_xact_lock(hashtext('rav:' || d::text));
    if public._rav_clash(d, vs, ve, null, du is not null) then return jsonb_build_object('error','taken'); end if;
  end if;
  if (select count(*) from public.rav_requests where phone = public.milui_norm(p->>'phone') and created_at > now() - interval '1 hour') >= 20 then
    return jsonb_build_object('error','many'); end if;
  insert into public.rav_requests(school, name, cls, phone, email, topic, kind, who, req_date, slot, t_start, t_end, dur, subj, details)
  values (p->>'school', trim(p->>'name'), nullif(trim(p->>'cls'),''), public.milui_norm(p->>'phone'), nullif(trim(p->>'email'),''),
          t, nullif(p->>'kind',''), nullif(p->>'who',''), d, case when t = 'inv' then sl.label end, vs, ve, du,
          nullif(trim(p->>'subj'),''), nullif(trim(p->>'details'),''))
  returning id into nid;
  return jsonb_build_object('ok', true, 'id', nid);
exception when check_violation or invalid_datetime_format or invalid_text_representation then return jsonb_build_object('error','bad');
end $$;

create or replace function public.rav_set(p_phone text, p_id bigint, p_status text, p_note text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare ph text := public._rav_me(p_phone); r public.rav_requests;
begin
  if ph is null then return jsonb_build_object('error','forbidden'); end if;
  if current_setting('kr.view_as', true) = '1' then return jsonb_build_object('error','view_only'); end if;
  select * into r from public.rav_requests where id = p_id;
  if r.topic = 'inv' and p_status in ('new','ok') and r.status not in ('new','ok') and r.t_start is not null then
    perform pg_advisory_xact_lock(hashtext('rav:' || r.req_date::text));
    if public._rav_clash(r.req_date, r.t_start, r.t_end, r.id, r.dur is not null) then return jsonb_build_object('error','taken'); end if;
  end if;
  update public.rav_requests set status = coalesce(p_status, status), note = coalesce(p_note, note), updated_at = now() where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public._rav_clash(date, time, time, bigint, boolean) from public, anon, authenticated;
grant execute on function public.rav_taken(), public.rav_submit(jsonb), public.rav_set(text, bigint, text, text) to anon, authenticated;
