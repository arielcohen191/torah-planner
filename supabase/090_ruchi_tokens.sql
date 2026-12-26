-- 090 · רוחי: מכסת אסימונים במקום מכסת שאלות
-- שתי מכסות חודשיות, שתיהן באסימונים (קלט + פלט, כפי שנרשם ב-ruchi_log.tok_in/tok_out):
--   monthly_tok — לכל בית הספר;  user_tok — לכל איש צוות שאינו בהנהלה.
-- כשאחת מהן מתמלאת הצוות נחסם עד תחילת החודש הבא או עד שמגדילים. ההנהלה (ruchi_roles) אינה נחסמת.
-- להגדלה:  update public.ruchi_budget set monthly_tok = 20000000, user_tok = 800000 where id = 'main';
alter table public.ruchi_budget add column if not exists monthly_tok bigint not null default 10000000,
                                add column if not exists user_tok bigint not null default 500000;

drop function if exists public._ruchi_budget();
create or replace function public._ruchi_budget(p_phone text) returns jsonb
language sql stable security definer set search_path to '' as $$
  with m as (select l.phone, coalesce(l.tok_in, 0) + coalesce(l.tok_out, 0) t from public.ruchi_log l
              where l.created_at >= (date_trunc('month', now() at time zone 'Asia/Jerusalem') at time zone 'Asia/Jerusalem'))
  select jsonb_build_object('warn', b.warn_pct, 'q', (select count(*) from m),
    'tok', (select coalesce(sum(t), 0) from m), 'tok_cap', b.monthly_tok,
    'me', (select coalesce(sum(t), 0) from m where m.phone = p_phone), 'me_cap', b.user_tok)
  from public.ruchi_budget b where b.id = 'main'
$$;
revoke all on function public._ruchi_budget(text) from public, anon, authenticated;
grant execute on function public._ruchi_budget(text) to service_role;

create or replace function public.ruchi_me(p jsonb) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare u jsonb := public._ruchi_user2(p->>'phone', p->>'tool');
begin
  if u is null then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object('ok', true, 'greet', u->>'greet', 'fem', coalesce((u->>'fem')::boolean, false), 'scope', u->>'scope',
    'usage', case when u->>'scope' = 'all' then public._ruchi_budget(u->>'phone') end,
    'pending', (select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'title',a.title,'body',a.body,'link',a.link,'link_label',a.link_label) order by a.id), '[]'::jsonb)
      from public.ruchi_ann a where a.active and exists (select 1 from jsonb_array_elements_text(u->'roles') r where r = any(a.roles))
        and not exists (select 1 from public.ruchi_seen x where x.phone = u->>'phone' and x.ann_id = a.id)),
    'news', (select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'title',a.title,'body',a.body,'link',a.link,'link_label',a.link_label,'at',a.created_at) order by a.id desc), '[]'::jsonb)
      from public.ruchi_ann a where a.active and exists (select 1 from jsonb_array_elements_text(u->'roles') r where r = any(a.roles))));
end $$;
