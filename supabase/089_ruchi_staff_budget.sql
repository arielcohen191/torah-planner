-- 089 · רוחי לכל הצוות בכלי התעודות + מכסה חודשית של שאלות
-- עד כאן רוחי הופיע רק לתפקידים שבטבלה ruchi_roles (מנהל ומנהל המערכת).
-- מכאן: בכלי התעודות הוא פתוח לכל איש צוות מחובר, ועונה שם רק על כלי התעודות.
-- מכסה: ruchi_budget.monthly_q שאלות בחודש לכל בית הספר. כשהיא מתמלאת, הצוות נחסם עד החודש הבא או עד שמגדילים אותה;
-- ההנהלה (ruchi_roles) ממשיכה לקבל תשובות ורואה את המונה בחלון של רוחי.
-- להגדלת המכסה:  update public.ruchi_budget set monthly_q = 3000 where id = 'main';

alter table public.ruchi_log add column if not exists tok_in int, add column if not exists tok_out int;

create table if not exists public.ruchi_budget (id text primary key, monthly_q int not null, warn_pct int not null default 80);
alter table public.ruchi_budget enable row level security;
revoke all on public.ruchi_budget from anon, authenticated;
insert into public.ruchi_budget(id, monthly_q) values ('main', 1500) on conflict do nothing;

create or replace function public._ruchi_budget() returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('cap', b.monthly_q, 'warn', b.warn_pct,
    'used', (select count(*) from public.ruchi_log l
              where l.created_at >= (date_trunc('month', now() at time zone 'Asia/Jerusalem') at time zone 'Asia/Jerusalem')))
  from public.ruchi_budget b where b.id = 'main'
$$;

-- מי מדבר עם רוחי, ובאיזה היקף: 'all' להנהלה (כמו קודם), 'teudot' לכל איש צוות מחובר כשהוא בכלי התעודות.
create or replace function public._ruchi_user2(p_phone text, p_tool text) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare u jsonb := public._ruchi_user(p_phone); s public.hanhala_staff; in_staff boolean;
begin
  if u is not null then return u || jsonb_build_object('scope', 'all'); end if;
  if coalesce(p_tool, '') <> 'תעודות' then return null; end if;
  -- אותה זהות כמו בכלי התעודות: _hanhala_me בודק אסימון, מנרמל עם milui_norm, ומכיר גם מורה שרשום רק במערכת השעות.
  begin s := public._hanhala_me(p_phone); exception when others then return null; end;
  in_staff := exists (select 1 from public.hanhala_staff h where h.phone = s.phone);
  return jsonb_build_object('phone', s.phone, 'name', s.name, 'scope', 'teudot',
    'fem', exists (select 1 from public.milui_teachers t where public.milui_norm(t.phone) = s.phone and t.gender = 'f'),
    -- במערכת השעות השם כתוב "משפחה פרטי", ולכן שם פונים בשם המלא.
    'greet', coalesce((select g.greet from public.ruchi_greet g where g.phone = s.phone), case when in_staff then split_part(s.name, ' ', 1) else s.name end),
    'roles', '[]'::jsonb);
end $$;

revoke all on function public._ruchi_budget() from public, anon, authenticated;
revoke all on function public._ruchi_user2(text, text) from public, anon, authenticated;
grant execute on function public._ruchi_budget() to service_role;
grant execute on function public._ruchi_user2(text, text) to service_role;

-- ruchi_me: אותה פונקציה, עם הכלי שממנו שואלים; להנהלה מוחזר גם מונה השימוש החודשי.
create or replace function public.ruchi_me(p jsonb) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare u jsonb := public._ruchi_user2(p->>'phone', p->>'tool');
begin
  if u is null then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object('ok', true, 'greet', u->>'greet', 'fem', coalesce((u->>'fem')::boolean, false), 'scope', u->>'scope',
    'usage', case when u->>'scope' = 'all' then public._ruchi_budget() end,
    'pending', (select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'title',a.title,'body',a.body,'link',a.link,'link_label',a.link_label) order by a.id), '[]'::jsonb)
      from public.ruchi_ann a where a.active and exists (select 1 from jsonb_array_elements_text(u->'roles') r where r = any(a.roles))
        and not exists (select 1 from public.ruchi_seen x where x.phone = u->>'phone' and x.ann_id = a.id)),
    'news', (select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'title',a.title,'body',a.body,'link',a.link,'link_label',a.link_label,'at',a.created_at) order by a.id desc), '[]'::jsonb)
      from public.ruchi_ann a where a.active and exists (select 1 from jsonb_array_elements_text(u->'roles') r where r = any(a.roles))));
end $$;
