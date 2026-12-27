-- 091 · תעודות: שיוך מורה למקצוע בכיתה, כשהוא שונה ממערכת השעות (משוב 108)
-- השיוך של מורה למקצוע בכלי התעודות נגזר ממערכת השעות (milui_slots). כשבפועל מלמד מורה אחר,
-- ואי אפשר לתקן את מערכת השעות בלי לשבש את מילוי המקום, רושמים כאן שורה: היא מחליפה את מה שנגזר
-- מהמערכת, רק בכלי התעודות (מי ממלא את המקצוע, ושם המורה שמודפס בתעודה).
create table if not exists public.teudot_subj_override (
  class_name text not null, subj text not null, teacher_id int not null references public.milui_teachers(id),
  note text, created_at timestamptz not null default now(), primary key (class_name, subj, teacher_id));
alter table public.teudot_subj_override enable row level security;
revoke all on public.teudot_subj_override from anon, authenticated;

create or replace function public._teudot_class_subj(p_class_name text)
 returns table(subj text, tid integer, tname text)
 language sql stable security definer set search_path to ''
as $function$
  select distinct public._teudot_subj(sl.subject), t.id, t.name
  from public.milui_slots sl join public.milui_teachers t on t.id = sl.teacher_id
  where sl.kind in ('שיעור','שיעור משותף') and p_class_name = any(sl.classes) and public._teudot_subj(sl.subject) is not null
    and not exists (select 1 from public.teudot_subj_override o where o.class_name = p_class_name and o.subj = public._teudot_subj(sl.subject))
  union
  select o.subj, t.id, t.name from public.teudot_subj_override o join public.milui_teachers t on t.id = o.teacher_id
  where o.class_name = p_class_name $function$;
