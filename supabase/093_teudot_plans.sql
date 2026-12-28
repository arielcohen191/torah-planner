-- 093 · תעודות: משיכת "נושאים ומיומנויות שנלמדו" ממתכנן ההספק (משוב 105)
-- מחזיר לכלי התעודות את התוכניות ממתכנן ההספק, רק במקצוע ובשכבה שבהם מותר לקורא לכתוב נושאים
-- (מורה של המקצוע בשכבה, רכז המקצוע, הרכזת הפדגוגית או המנהל). החישוב של "מה נלמד עד היום" נעשה בדפדפן,
-- במנוע של המתכנן עצמו, ולכן מוחזרת התוכנית כפי שנשמרה (בלי יומן הביצוע השבועי), יחד עם חופשות בית הספר.
create or replace function public.teudot_plans(p_phone text) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare ctx jsonb := public._teudot_ctx(p_phone);   -- בודק אסימון כניסה ומנרמל את הטלפון
begin
  return jsonb_build_object(
    'holidays', coalesce((select s.holidays from public.school_settings s where s.id = 1), '[]'::jsonb),
    'plans', coalesce((select jsonb_agg(jsonb_build_object('owner', coalesce(e.v->>'teacher', p.data->>'teacher'), 'at', p.updated_at, 'k', x.subj, 'p', e.v - 'progress') order by e.v->>'cls', p.updated_at desc)
       from public.plans p cross join lateral jsonb_each(coalesce(p.data->'plans', '{}'::jsonb)) e(k, v)
       cross join lateral (select case e.v->>'subject' when 'torah' then 'torah' when 'navi' then 'navi' when 'mishna' then 'mishna' when 'gemara' then 'gemara'
           when 'halacha' then 'halacha' when 'science' then 'sci' when 'english' then 'eng' end subj) x
       where x.subj is not null and coalesce(e.v->>'grade', '') ~ '^[א-ו]$' and public._teudot_topic_lvl(ctx, e.v->>'grade', x.subj) is not null), '[]'::jsonb));
end $$;
