-- רב בית הספר: משבצות לפי שעון ונעילה הדדית בין בנים לבנות.
-- המשבצות נשמרות בשרת (rav_slots) עם שעת התחלה וסיום. הזמנה פעילה בבית ספר אחד חוסמת כל משבצת שחופפת לה בזמן, בשני בתי הספר.
-- שעות הצלצול: לפי לוח הבנים (שעה 1 8:00–9:05 ... שעה 6 12:55–13:25). שעות הבנות נלקחו מאותו לוח עד שיתקבל לוח הבנות; לשינוי מעדכנים את rav_slots.
-- נכתב על גבי הגרסה שבמסד (079).

create table if not exists public.rav_slots(
  school text not null check (school in ('banim','banot')),
  dow int not null check (dow between 0 and 6),
  label text not null, t_start time not null, t_end time not null, ord int not null default 0,
  primary key (school, dow, label));
alter table public.rav_slots enable row level security;
revoke all on public.rav_slots from anon, authenticated;

delete from public.rav_slots;
insert into public.rav_slots(school, dow, label, t_start, t_end, ord) values
 ('banim',0,'שיעור ראשון','08:00','09:05',1),('banim',0,'שיעור שני','09:20','10:05',2),
 ('banim',1,'שיעור ראשון','08:00','09:05',1),('banim',1,'שיעור שני','09:20','10:05',2),
 ('banim',2,'שיעור שלישי','10:30','11:15',3),
 ('banim',5,'שיעור ראשון','08:00','09:05',1),('banim',5,'בשעה 10:45','10:45','11:00',2),('banim',5,'11:00–11:25','11:00','11:25',3),
 ('banot',0,'שיעור שלישי','10:30','11:15',3),('banot',0,'שיעור רביעי','11:15','11:55',4),
 ('banot',1,'שיעור שלישי','10:30','11:15',3),('banot',1,'שיעור רביעי','11:15','11:55',4),('banot',1,'שיעור חמישי','12:10','12:55',5),('banot',1,'שיעור שישי','12:55','13:25',6),
 ('banot',2,'שיעור רביעי','11:15','11:55',4),('banot',2,'שיעור חמישי','12:10','12:55',5),('banot',2,'שיעור שישי','12:55','13:25',6),
 ('banot',5,'שיעור שני','09:20','10:05',2);

alter table public.rav_requests add column if not exists t_start time, add column if not exists t_end time;
drop index if exists public.rav_one_per_slot;

-- האם יש הזמנה פעילה אחרת שחופפת בזמן (בכל בית ספר)
create or replace function public._rav_clash(p_date date, p_s time, p_e time, p_skip bigint) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.rav_requests r
    where r.topic = 'inv' and r.status in ('new','ok') and r.req_date = p_date and r.id is distinct from p_skip
      and r.t_start < p_e and p_s < r.t_end)
$$;

-- המשבצות לשני בתי הספר
create or replace function public.rav_slots_get() returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('sc', school, 'w', dow, 'l', label, 's', to_char(t_start,'HH24:MI'), 'e', to_char(t_end,'HH24:MI')) order by school, dow, ord), '[]'::jsonb)
  from public.rav_slots
$$;

-- הזמנות פעילות מהיום והלאה, משני בתי הספר, בלי פרטים (רק תאריך ושעות)
drop function if exists public.rav_taken(text);
create or replace function public.rav_taken() returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('d', req_date, 's', to_char(t_start,'HH24:MI'), 'e', to_char(t_end,'HH24:MI'))), '[]'::jsonb)
  from public.rav_requests
  where topic = 'inv' and status in ('new','ok') and t_start is not null and req_date >= (now() at time zone 'Asia/Jerusalem')::date
$$;

create or replace function public.rav_submit(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare t text := p->>'topic'; d date; nid bigint; sl public.rav_slots;
begin
  if coalesce(trim(p->>'name'),'') = '' or coalesce(trim(p->>'phone'),'') = '' then return jsonb_build_object('error','missing'); end if;
  if length(coalesce(p->>'details','')) > 4000 or length(coalesce(p->>'name','')) > 80 then return jsonb_build_object('error','long'); end if;
  if t = 'inv' then
    d := nullif(p->>'date','')::date;
    if d is null or coalesce(p->>'slot','') = '' then return jsonb_build_object('error','slot'); end if;
    if d < (now() at time zone 'Asia/Jerusalem')::date then return jsonb_build_object('error','slot'); end if;
    select * into sl from public.rav_slots where school = p->>'school' and dow = extract(dow from d)::int and label = p->>'slot';
    if sl.label is null then return jsonb_build_object('error','slot'); end if;
    -- נעילה לפי תאריך, כדי ששתי שליחות באותו רגע לא יעברו שתיהן
    perform pg_advisory_xact_lock(hashtext('rav:' || d::text));
    if public._rav_clash(d, sl.t_start, sl.t_end, null) then return jsonb_build_object('error','taken'); end if;
  end if;
  if (select count(*) from public.rav_requests where phone = public.milui_norm(p->>'phone') and created_at > now() - interval '1 hour') >= 20 then
    return jsonb_build_object('error','many'); end if;
  insert into public.rav_requests(school, name, cls, phone, email, topic, kind, who, req_date, slot, t_start, t_end, subj, details)
  values (p->>'school', trim(p->>'name'), nullif(trim(p->>'cls'),''), public.milui_norm(p->>'phone'), nullif(trim(p->>'email'),''),
          t, nullif(p->>'kind',''), nullif(p->>'who',''), d, case when t = 'inv' then sl.label end, sl.t_start, sl.t_end,
          nullif(trim(p->>'subj'),''), nullif(trim(p->>'details'),''))
  returning id into nid;
  return jsonb_build_object('ok', true, 'id', nid);
exception when check_violation or invalid_datetime_format then return jsonb_build_object('error','bad');
end $$;

create or replace function public.rav_set(p_phone text, p_id bigint, p_status text, p_note text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare ph text := public._rav_me(p_phone); r public.rav_requests;
begin
  if ph is null then return jsonb_build_object('error','forbidden'); end if;
  if current_setting('kr.view_as', true) = '1' then return jsonb_build_object('error','view_only'); end if;
  select * into r from public.rav_requests where id = p_id;
  -- החזרת הזמנה שנדחתה/בוצעה למצב פעיל: רק אם הזמן עדיין פנוי בשני בתי הספר
  if r.topic = 'inv' and p_status in ('new','ok') and r.status not in ('new','ok') and r.t_start is not null then
    perform pg_advisory_xact_lock(hashtext('rav:' || r.req_date::text));
    if public._rav_clash(r.req_date, r.t_start, r.t_end, r.id) then return jsonb_build_object('error','taken'); end if;
  end if;
  update public.rav_requests set status = coalesce(p_status, status), note = coalesce(p_note, note), updated_at = now() where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public._rav_clash(date, time, time, bigint) from public, anon, authenticated;
grant execute on function public.rav_slots_get(), public.rav_taken(), public.rav_submit(jsonb), public.rav_set(text, bigint, text, text) to anon, authenticated;
