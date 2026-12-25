-- משוב 96: תיקון תאריכים של היעדרות קיימת. p_dry = רק ספירה, בלי שינוי (לאזהרה לפני שמירה).
-- שיבוצים מחוץ לתקופה החדשה נמחקים; מחליף קבוע ממשיך גם לימים שנוספו.
create or replace function public.milui_edit_absence(p_phone text, p_id integer, p_from date, p_to date, p_dry boolean default false)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); a public.milui_absences; ndel int; nadd int := 0; begin
  select * into a from public.milui_absences where id = p_id for update;
  if a.id is null then raise exception 'not_found'; end if;
  if a.trip_id is not null then raise exception 'trip_absence'; end if;
  if p_from is null or (p_to is not null and p_to < p_from) then raise exception 'bad_range'; end if;
  select count(*) into ndel from public.milui_assignments
   where absence_id = p_id and (date < p_from or (p_to is not null and date > p_to));
  if p_dry then return jsonb_build_object('removed', ndel); end if;

  delete from public.milui_assignments where absence_id = p_id and (date < p_from or (p_to is not null and date > p_to));
  update public.milui_absences set date_from = p_from, date_to = p_to where id = p_id;

  insert into public.milui_assignments(date, slot_id, absence_id, status, substitute_id, from_permanent, updated_by)
  select g::date, p.slot_id, p_id, 'assigned', p.substitute_id, true, me
    from public.milui_permanent p join public.milui_slots s on s.id = p.slot_id
    cross join generate_series(greatest(p_from, current_date), coalesce(p_to, '2027-06-30'::date), interval '1 day') g
   where p.absence_id = p_id and extract(dow from g) = s.day and not public.milui_is_holiday(g::date)
     and (g::date < a.date_from or (a.date_to is not null and g::date > a.date_to))
  on conflict (date, slot_id) do nothing;
  get diagnostics nadd = row_count;
  return jsonb_build_object('removed', ndel, 'added', nadd);
end $$;
revoke all on function public.milui_edit_absence(text,integer,date,date,boolean) from public;
grant execute on function public.milui_edit_absence(text,integer,date,date,boolean) to anon, authenticated;

-- משוב 97: סימון מורה מהצוות כממלא/ת מקום (kind = 'sub'), כדי שיופיע/תופיע בשורת "ממלאי מקום" בבניית מערכת.
create or replace function public.milui_mark_sub(p_phone text, p_id integer, p_on boolean)
returns void language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); begin
  update public.milui_teachers set kind = case when p_on then 'sub' end
   where id = p_id and not is_external and coalesce(kind,'sub') = 'sub';
end $$;
revoke all on function public.milui_mark_sub(text,integer,boolean) from public;
grant execute on function public.milui_mark_sub(text,integer,boolean) to anon, authenticated;

update public.milui_teachers set kind = 'sub' where name = 'הרשקו גלית' and kind is null and not is_external;
