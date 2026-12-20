-- בניית מערכת בכלי מילוי המקום: טיוטות של מערכת השעות, והפעלה שמחליפה את המערכת בכלי.
-- שיעור שמשתנה בהפעלה עובר לארכיון (milui_slots_old) ונוצר במקומו שיעור חדש, כדי שההיסטוריה
-- של מילויי המקום וההתחשבנות תמשיך להצביע על המורה המקורי. לכן ה-FK מ-assignments/declines יורד.

create table if not exists public.milui_slots_old (
  id integer primary key, teacher_id integer not null, day smallint not null, hour smallint not null,
  kind text not null, subject text, classes text[] not null default '{}', detail text, room text,
  archived_at timestamptz not null default now(), archived_by text);
alter table public.milui_slots_old enable row level security;
revoke all on public.milui_slots_old from anon, authenticated;

alter table public.milui_assignments drop constraint if exists milui_assignments_slot_id_fkey;
alter table public.milui_declines drop constraint if exists milui_declines_slot_id_fkey;

create table if not exists public.milui_drafts (
  id serial primary key, name text not null, slots jsonb not null default '[]',
  created_by text, created_at timestamptz not null default now(),
  updated_by text, updated_at timestamptz not null default now(),
  applied_by text, applied_at timestamptz);
alter table public.milui_drafts enable row level security;
revoke all on public.milui_drafts from anon, authenticated;

create or replace function public.milui_drafts_list(p_phone text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'name',d.name,'created_by',d.created_by,'updated_by',d.updated_by,
    'updated_at',d.updated_at,'applied_at',d.applied_at,'applied_by',d.applied_by) order by d.updated_at desc),'[]') from public.milui_drafts d);
end $$;

create or replace function public.milui_draft_get(p_phone text, p_id integer) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); begin
  return (select to_jsonb(d) from public.milui_drafts d where d.id = p_id);
end $$;

create or replace function public.milui_draft_save(p_phone text, p_id integer, p_name text, p_slots jsonb) returns integer language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); nid int; begin
  if jsonb_typeof(p_slots) <> 'array' then raise exception 'bad_draft'; end if;
  if p_id is null then
    insert into public.milui_drafts(name, slots, created_by, updated_by) values (left(coalesce(nullif(trim(p_name),''),'טיוטה'),80), p_slots, me, me) returning id into nid;
    return nid;
  end if;
  update public.milui_drafts set name = left(coalesce(nullif(trim(p_name),''),name),80), slots = p_slots, updated_by = me, updated_at = now()
    where id = p_id and applied_at is null;
  if not found then raise exception 'draft_locked'; end if;
  return p_id;
end $$;

create or replace function public.milui_draft_delete(p_phone text, p_id integer) returns void language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); begin delete from public.milui_drafts where id = p_id; end $$;

-- הפעלה: כל שיעור במערכת שלא נשאר בטיוטה בדיוק כמו שהוא -> לארכיון (ומילויי מקום עתידיים שלו נמחקים);
-- כל שיעור בטיוטה שיש לו מורה ואינו זהה לשיעור קיים -> נוסף כשיעור חדש. שיעור בלי מורה (חוסר) לא נשמר.
create or replace function public.milui_draft_apply(p_phone text, p_id integer) returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); dr public.milui_drafts; nrem int := 0; nadd int := 0; nfut int := 0; begin
  select * into dr from public.milui_drafts where id = p_id for update;
  if dr.id is null or dr.applied_at is not null then raise exception 'draft_locked'; end if;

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

  insert into public.milui_slots_old(id, teacher_id, day, hour, kind, subject, classes, detail, room, archived_by)
    select s.id, s.teacher_id, s.day, s.hour, s.kind, s.subject, s.classes, s.detail, s.room, me
      from public.milui_slots s where s.id not in (select id from _keep)
    on conflict (id) do nothing;
  delete from public.milui_assignments where date >= current_date and slot_id in (select id from public.milui_slots where id not in (select id from _keep));
  get diagnostics nfut = row_count;
  delete from public.milui_declines where date >= current_date and slot_id in (select id from public.milui_slots where id not in (select id from _keep));
  delete from public.milui_slots where id not in (select id from _keep);
  get diagnostics nrem = row_count;

  insert into public.milui_slots(teacher_id, day, hour, kind, subject, classes, detail, room)
    select d.tid, d.day, d.hour, d.kind, d.subject, d.classes, d.detail, d.room from _d d
     where d.tid is not null and (d.id is null or d.id not in (select id from _keep))
       and exists (select 1 from public.milui_teachers t where t.id = d.tid);
  get diagnostics nadd = row_count;

  update public.milui_drafts set applied_at = now(), applied_by = me where id = p_id;
  return jsonb_build_object('removed', nrem, 'added', nadd, 'future_cleared', nfut);
end $$;

grant execute on function public.milui_drafts_list(text), public.milui_draft_get(text,integer), public.milui_draft_save(text,integer,text,jsonb),
  public.milui_draft_delete(text,integer), public.milui_draft_apply(text,integer) to anon, authenticated;

-- milui_state מחזירה גם שיעורים מהארכיון שמילויי מקום בטווח מצביעים עליהם (להיסטוריה ולהתחשבנות).
do $$ declare d text; begin
  d := pg_get_functiondef('public.milui_state'::regproc);
  if d !~ 'milui_slots_old' then
    d := replace(d, '''permanent'', (', '''old_slots'', (select coalesce(jsonb_agg(jsonb_build_array(o.id,o.teacher_id,o.day,o.hour,o.kind,o.subject,o.classes,o.detail)),''[]'') from public.milui_slots_old o where o.id in (select x.slot_id from public.milui_assignments x where x.date between p_from and p_to)),' || chr(10) || '   ''permanent'', (');
    if d !~ 'milui_slots_old' then raise exception 'patch milui_state failed'; end if; execute d; end if;
end $$;
