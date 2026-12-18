-- 084 · מפת כיתה: היסטוריית גרסאות לשאלון האישי ("השאלון שלי")
-- בעקבות פנייה: מורה מחקה בטעות הערה, והשמירה האוטומטית דרסה אותה.
-- כל שמירה ששונה מהקיים שומרת בצד את הגרסה הקודמת, אם:
--   (א) עברו 10 דקות מהגרסה השמורה האחרונה, או (ב) נמחק טקסט (הגרסה החדשה קצרה ב־20 תווים ומעלה).
-- נשמרות עד 60 גרסאות לכל איש צוות. המשתמש רואה ומשחזר רק גרסאות של עצמו.
-- בנוסף: במצב "בנעליים של" (kr.view_as) החלק האישי מוסתר בקריאה — לכן גם לא נדרס בשמירה.

create table if not exists public.mk_staff_q_hist(
  id bigserial primary key, phone text not null, part_a jsonb, part_b jsonb,
  saved_at timestamptz, archived_at timestamptz not null default now(), reason text);
create index if not exists mk_staff_q_hist_phone on public.mk_staff_q_hist(phone, archived_at desc);
alter table public.mk_staff_q_hist enable row level security;
revoke all on public.mk_staff_q_hist from anon, authenticated;

create or replace function public.mk_save_q(p_phone text, p_pin text, p_part_a jsonb, p_part_b jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare a public.mk_access := public._mk_auth(p_phone, p_pin); t timestamptz := now(); old public.mk_staff_q;
  last_at timestamptz; shrink int;
begin
  if a.phone is null then return jsonb_build_object('error', a.name); end if;
  select * into old from public.mk_staff_q where phone = a.phone;
  if old.phone is not null and coalesce(current_setting('kr.view_as', true), '') = '1' then p_part_b := old.part_b; end if;
  if old.phone is not null and (old.part_a is distinct from p_part_a or old.part_b is distinct from p_part_b) then
    select max(archived_at) into last_at from public.mk_staff_q_hist where phone = a.phone;
    shrink := length(coalesce(old.part_a::text,'') || coalesce(old.part_b::text,''))
            - length(coalesce(p_part_a::text,'') || coalesce(p_part_b::text,''));
    if last_at is null or last_at < t - interval '10 minutes' or shrink >= 20 then
      insert into public.mk_staff_q_hist(phone, part_a, part_b, saved_at, reason)
        values (a.phone, old.part_a, old.part_b, old.updated_at, case when shrink >= 20 then 'deletion' else 'periodic' end);
      delete from public.mk_staff_q_hist where phone = a.phone and id not in
        (select id from public.mk_staff_q_hist where phone = a.phone order by archived_at desc limit 60);
    end if;
  end if;
  insert into public.mk_staff_q(phone, part_a, part_b, updated_at) values (a.phone, p_part_a, p_part_b, t)
  on conflict (phone) do update set part_a = excluded.part_a, part_b = excluded.part_b, updated_at = t;
  return jsonb_build_object('ok', true, 'updated_at', t);
end $$;

create or replace function public.mk_q_versions(p_phone text, p_pin text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare a public.mk_access := public._mk_auth(p_phone, p_pin);
begin
  if a.phone is null then return jsonb_build_object('error', a.name); end if;
  return jsonb_build_object('versions', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', h.id, 'saved_at', coalesce(h.saved_at, h.archived_at), 'reason', h.reason,
      'worries', jsonb_array_length(coalesce(h.part_a->'worries','[]')), 'discuss', jsonb_array_length(coalesce(h.part_a->'discuss','[]')),
      'chars', length(coalesce(h.part_a::text,'') || coalesce(h.part_b::text,''))) order by h.archived_at desc), '[]')
    from public.mk_staff_q_hist h where h.phone = a.phone));
end $$;

create or replace function public.mk_q_version(p_phone text, p_pin text, p_id bigint) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare a public.mk_access := public._mk_auth(p_phone, p_pin); h public.mk_staff_q_hist;
begin
  if a.phone is null then return jsonb_build_object('error', a.name); end if;
  select * into h from public.mk_staff_q_hist where id = p_id and phone = a.phone;
  if h.id is null then return jsonb_build_object('error', 'forbidden'); end if;
  if coalesce(current_setting('kr.view_as', true), '') = '1' then
    return jsonb_build_object('part_a', h.part_a, 'part_b', null, 'part_b_hidden', true, 'saved_at', h.saved_at);
  end if;
  return jsonb_build_object('part_a', h.part_a, 'part_b', h.part_b, 'saved_at', h.saved_at);
end $$;

revoke all on function public.mk_q_versions(text,text), public.mk_q_version(text,text,bigint) from public;
grant execute on function public.mk_q_versions(text,text), public.mk_q_version(text,text,bigint) to anon;
