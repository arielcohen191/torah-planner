-- בניית מערכת: ביטול הפעלה. ההפעלה שומרת אילו שיעורים הוצאו, אילו נוספו, ואילו שיבוצים עתידיים נמחקו,
-- וביטול ההפעלה מחזיר בדיוק את המערכת שהייתה לפניה. אפשר לבטל רק את ההפעלה האחרונה שעוד בתוקף.
alter table public.milui_drafts add column if not exists removed_ids int[], add column if not exists added_ids int[],
  add column if not exists removed_asg jsonb, add column if not exists reverted_at timestamptz, add column if not exists reverted_by text;

-- שתי הטיוטות של 20-21.12 כבר בוטלו ידנית (שחזור למערכת הקבועה ב-22.12)
update public.milui_drafts set reverted_at = coalesce(reverted_at, now()), reverted_by = coalesce(reverted_by, 'שחזור ידני')
 where applied_at is not null and removed_ids is null;

create or replace function public.milui_drafts_list(p_phone text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'name',d.name,'created_by',d.created_by,'updated_by',d.updated_by,
    'updated_at',d.updated_at,'applied_at',d.applied_at,'applied_by',d.applied_by,'reverted_at',d.reverted_at,'reverted_by',d.reverted_by,
    'can_revert', d.applied_at is not null and d.reverted_at is null and d.removed_ids is not null
       and not exists (select 1 from public.milui_drafts x where x.applied_at > d.applied_at and x.reverted_at is null))
    order by d.updated_at desc),'[]') from public.milui_drafts d);
end $$;

create or replace function public.milui_draft_get(p_phone text, p_id integer) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); begin
  return (select to_jsonb(d) - 'removed_asg' - 'removed_ids' - 'added_ids' || jsonb_build_object('can_revert',
      d.applied_at is not null and d.reverted_at is null and d.removed_ids is not null
      and not exists (select 1 from public.milui_drafts x where x.applied_at > d.applied_at and x.reverted_at is null))
    from public.milui_drafts d where d.id = p_id);
end $$;

create or replace function public.milui_draft_save(p_phone text, p_id integer, p_name text, p_slots jsonb) returns integer language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); nid int; begin
  if jsonb_typeof(p_slots) <> 'array' then raise exception 'bad_draft'; end if;
  if p_id is null then
    insert into public.milui_drafts(name, slots, created_by, updated_by) values (left(coalesce(nullif(trim(p_name),''),'טיוטה'),80), p_slots, me, me) returning id into nid;
    return nid;
  end if;
  update public.milui_drafts set name = left(coalesce(nullif(trim(p_name),''),name),80), slots = p_slots, updated_by = me, updated_at = now()
    where id = p_id and (applied_at is null or reverted_at is not null);
  if not found then raise exception 'draft_locked'; end if;
  return p_id;
end $$;

create or replace function public.milui_draft_apply(p_phone text, p_id integer) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); dr public.milui_drafts; nrem int := 0; nadd int := 0; nfut int := 0;
  rem int[]; addd int[]; asg jsonb; begin
  select * into dr from public.milui_drafts where id = p_id for update;
  if dr.id is null or (dr.applied_at is not null and dr.reverted_at is null) then raise exception 'draft_locked'; end if;

  create temp table _d on commit drop as
    select (e->>'id')::int as id, (e->>'tid')::int as tid, (e->>'day')::smallint as day, (e->>'hour')::smallint as hour,
           coalesce(e->>'kind','שיעור') as kind, nullif(e->>'subject','') as subject,
           coalesce(array(select jsonb_array_elements_text(e->'classes')), '{}') as classes,
           nullif(e->>'detail','') as detail, nullif(e->>'room','') as room
    from jsonb_array_elements(dr.slots) e;

  create temp table _keep on commit drop as
    select s.id from public.milui_slots s join _d d on d.id = s.id
     where d.tid = s.teacher_id and d.day = s.day and d.hour = s.hour and d.kind = s.kind
       and coalesce(d.subject,'') = coalesce(s.subject,'') and d.classes = s.classes and coalesce(d.detail,'') = coalesce(s.detail,'');

  select coalesce(array_agg(id),'{}') into rem from public.milui_slots where id not in (select id from _keep);
  select coalesce(jsonb_agg(to_jsonb(x)),'[]') into asg from public.milui_assignments x where x.date >= current_date and x.slot_id = any(rem);

  insert into public.milui_slots_old(id, teacher_id, day, hour, kind, subject, classes, detail, room, archived_by)
    select s.id, s.teacher_id, s.day, s.hour, s.kind, s.subject, s.classes, s.detail, s.room, me
      from public.milui_slots s where s.id = any(rem)
    on conflict (id) do update set archived_at = now(), archived_by = excluded.archived_by;
  delete from public.milui_assignments where date >= current_date and slot_id = any(rem);
  get diagnostics nfut = row_count;
  delete from public.milui_declines where date >= current_date and slot_id = any(rem);
  delete from public.milui_slots where id = any(rem);
  get diagnostics nrem = row_count;

  with ins as (
    insert into public.milui_slots(teacher_id, day, hour, kind, subject, classes, detail, room)
    select d.tid, d.day, d.hour, d.kind, d.subject, d.classes, d.detail, d.room from _d d
     where d.tid is not null and (d.id is null or d.id not in (select id from _keep))
       and exists (select 1 from public.milui_teachers t where t.id = d.tid)
    returning id)
  select coalesce(array_agg(id),'{}') into addd from ins;
  nadd := coalesce(array_length(addd,1),0);

  update public.milui_drafts set applied_at = now(), applied_by = me, reverted_at = null, reverted_by = null,
    removed_ids = rem, added_ids = addd, removed_asg = asg where id = p_id;
  return jsonb_build_object('removed', nrem, 'added', nadd, 'future_cleared', nfut);
end $$;

create or replace function public.milui_draft_revert(p_phone text, p_id integer) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); dr public.milui_drafts; nback int := 0; nout int := 0; nasg int := 0; begin
  select * into dr from public.milui_drafts where id = p_id for update;
  if dr.id is null or dr.applied_at is null or dr.reverted_at is not null or dr.removed_ids is null then raise exception 'not_revertable'; end if;
  if exists (select 1 from public.milui_drafts x where x.applied_at > dr.applied_at and x.reverted_at is null) then raise exception 'not_latest'; end if;
  if exists (select 1 from unnest(dr.removed_ids) r(id) where r.id not in (select id from public.milui_slots_old) and r.id not in (select id from public.milui_slots)) then raise exception 'revert_missing'; end if;

  -- השיעורים שההפעלה הוסיפה יוצאים (לארכיון, כדי שמילויי מקום שכבר נעשו עליהם יישארו בהיסטוריה)
  insert into public.milui_slots_old(id, teacher_id, day, hour, kind, subject, classes, detail, room, archived_by)
    select s.id, s.teacher_id, s.day, s.hour, s.kind, s.subject, s.classes, s.detail, s.room, me||' (ביטול הפעלה)'
      from public.milui_slots s where s.id = any(dr.added_ids)
    on conflict (id) do update set archived_at = now(), archived_by = excluded.archived_by;
  delete from public.milui_assignments where date > current_date and slot_id = any(dr.added_ids);
  delete from public.milui_declines where date > current_date and slot_id = any(dr.added_ids);
  delete from public.milui_slots where id = any(dr.added_ids);
  get diagnostics nout = row_count;

  -- השיעורים שההפעלה הוציאה חוזרים, עם אותו מזהה
  insert into public.milui_slots(id, teacher_id, day, hour, kind, subject, classes, detail, room)
    select o.id, o.teacher_id, o.day, o.hour, o.kind, o.subject, o.classes, o.detail, o.room
      from public.milui_slots_old o where o.id = any(dr.removed_ids) and o.id not in (select id from public.milui_slots);
  get diagnostics nback = row_count;
  delete from public.milui_slots_old where id = any(dr.removed_ids);

  -- שיבוצים עתידיים שנמחקו בהפעלה חוזרים (אם עוד לא נוצר שיבוץ אחר לאותה שעה)
  insert into public.milui_assignments
    select (jsonb_populate_record(null::public.milui_assignments, e)).* from jsonb_array_elements(coalesce(dr.removed_asg,'[]')) e
     where (e->>'date')::date >= current_date
    on conflict do nothing;
  get diagnostics nasg = row_count;

  update public.milui_drafts set reverted_at = now(), reverted_by = me where id = p_id;
  return jsonb_build_object('restored', nback, 'removed', nout, 'assignments', nasg);
end $$;

grant execute on function public.milui_draft_revert(text,integer) to anon, authenticated;
