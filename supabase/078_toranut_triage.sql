-- תורנויות חצר: מיון המשובים מהצוות ע"י ההנהלה — קטגוריה, החלטה ("מה לעשות בפועל") והערה לאריאל (לא נראית לאיש הצוות),
-- ודוח מסודר שנשמר בשרת (toranut_reports) ונשלח לאריאל. משוב שנכנס לדוח מסומן במספר הדוח.
alter table public.toranut_appeals add column if not exists category text;
alter table public.toranut_appeals add column if not exists decision text;      -- accept | partial | reject | later | info
alter table public.toranut_appeals add column if not exists action_note text;   -- מה לעשות בפועל — לאריאל, לא לאיש הצוות
alter table public.toranut_appeals add column if not exists action_by text;
alter table public.toranut_appeals add column if not exists action_at timestamptz;
alter table public.toranut_appeals add column if not exists report_id bigint;

create table if not exists public.toranut_reports (
  id bigserial primary key,
  created_at timestamptz not null default now(),
  created_by text,
  body text not null,
  items int not null default 0,
  handled_at timestamptz
);
alter table public.toranut_reports enable row level security;

create or replace function public.toranut_appeal_triage(p_phone text, p_id bigint, p_category text, p_decision text, p_action text)
returns void language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone);
begin
  update public.toranut_appeals set
    category = nullif(trim(coalesce(p_category,'')),''),
    decision = nullif(trim(coalesce(p_decision,'')),''),
    action_note = left(nullif(trim(coalesce(p_action,'')),''),2000),
    action_by = me, action_at = now()
  where id=p_id;
end $$;

-- שמירת דוח: הטקסט כפי שנבנה במסך + סימון המשובים שנכללו בו
create or replace function public.toranut_report_make(p_phone text, p_ids bigint[], p_body text)
returns bigint language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone); nid bigint;
begin
  insert into public.toranut_reports(created_by, body, items) values (me, p_body, coalesce(array_length(p_ids,1),0)) returning id into nid;
  update public.toranut_appeals set report_id = nid where id = any(p_ids);
  return nid;
end $$;

create or replace function public.toranut_reports_list(p_phone text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone);
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id',id,'at',created_at,'by',created_by,'items',items,'handled_at',handled_at) order by created_at desc)
    from (select * from public.toranut_reports order by created_at desc limit 50) r),'[]'::jsonb);
end $$;

revoke all on function public.toranut_appeal_triage(text,bigint,text,text,text) from public;
revoke all on function public.toranut_report_make(text,bigint[],text) from public;
revoke all on function public.toranut_reports_list(text) from public;
grant execute on function public.toranut_appeal_triage(text,bigint,text,text,text) to anon, authenticated;
grant execute on function public.toranut_report_make(text,bigint[],text) to anon, authenticated;
grant execute on function public.toranut_reports_list(text) to anon, authenticated;
