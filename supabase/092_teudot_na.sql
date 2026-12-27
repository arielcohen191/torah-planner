-- 092 · תעודות: "לא ניתן להערכה" (משוב 102)
-- אפשרות חריגה, שאינה רמה חמישית: מורה מגיש בקשה מנומקת, ורק המנהל מאשר או דוחה.
-- נשמר ב-teudot_data כסוג na: stu = התלמיד, k = המקצוע (למשל math) או midot / hergelim,
-- v = JSON: {"st":"req|ok|no","why":"הנימוק","by":"שם המבקש","at":"מתי","dby":"מי החליט","dat":"מתי"}.
-- השינוי נעשה על גבי הגרסה החיה של הפונקציות (כמה שיחות עובדות במקביל): כל עוגן חייב להימצא בדיוק פעם אחת.
do $mig$
declare f text;
  procedure_missing constant text := 'anchor not found exactly once: ';
  function_names text[] := array['teudot_save','teudot_class','teudot_boot'];
begin
  -- teudot_save
  f := pg_get_functiondef('public.teudot_save'::regproc);
  if position($$'na'$$ in f) = 0 then
    if (length(f) - length(replace(f, 'lvl text; cur text;', ''))) / length('lvl text; cur text;') <> 1 then raise exception '%save/declare', procedure_missing; end if;
    if (length(f) - length(replace(f, $$    elsif o_kind = 'ck' then$$, ''))) / length($$    elsif o_kind = 'ck' then$$) <> 1 then raise exception '%save/ck', procedure_missing; end if;
    f := replace(f, 'lvl text; cur text;', 'lvl text; cur text; na_st text;');
    f := replace(f, $$    elsif o_kind = 'ck' then$$, $$    elsif o_kind = 'na' then
      -- "לא ניתן להערכה": o_k הוא מקצוע, או midot / hergelim. st: req (בקשת מורה) | ok (אישור המנהל) | no (נדחה). רק המנהל מאשר או דוחה, ובקשה שאושרה נעולה למורה.
      begin na_st := case when o_v is null or o_v = '' then '' else coalesce(o_v::jsonb->>'st', '?') end; exception when others then na_st := '?'; end;
      cur := (select t.v::jsonb->>'st' from public.teudot_data t where t.class_key = p_class and t.stu = o_stu and t.kind = 'na' and t.k = o_k);
      ok := o_stu <> '' and o_k ~ '^[a-z]{2,12}$' and na_st in ('', 'req', 'ok', 'no') and (role = 'admin' or (na_st in ('', 'req') and coalesce(cur, '') <> 'ok' and (
          (o_k in ('midot','hergelim') and role in ('house','home'))
          or (o_k not in ('midot','hergelim') and (role = 'house' or (role = 'home' and (stage >= 4 or o_k = any(mine) or not (o_k = any(taught)))) or (role = 'teach' and stage < 4 and o_k = any(mine)))))));
    elsif o_kind = 'ck' then$$);
    execute f;
  end if;
  -- teudot_class: מורה מקצועי רואה גם את הבקשות במקצועות שלו
  f := pg_get_functiondef('public.teudot_class'::regproc);
  if position($$'ach','na')$$ in f) = 0 then
    if (length(f) - length(replace(f, $$'word','ach') and split_part$$, ''))) / length($$'word','ach') and split_part$$) <> 1 then raise exception '%class', procedure_missing; end if;
    execute replace(f, $$'word','ach') and split_part$$, $$'word','ach','na') and split_part$$);
  end if;
  -- teudot_boot: למנהל, כמה בקשות ממתינות בכל כיתה
  f := pg_get_functiondef('public.teudot_boot'::regproc);
  if position('na_req' in f) = 0 then
    if (length(f) - length(replace(f, $$'stage', public._teudot_stage(),$$, ''))) / length($$'stage', public._teudot_stage(),$$) <> 1 then raise exception '%boot', procedure_missing; end if;
    execute replace(f, $$'stage', public._teudot_stage(),$$, $$'stage', public._teudot_stage(),
    'na_req', case when (ctx->>'admin')::boolean then coalesce((select jsonb_object_agg(z.class_key, z.n) from (select t.class_key, count(*) n from public.teudot_data t where t.kind = 'na' and t.v::jsonb->>'st' = 'req' group by t.class_key) z), '{}'::jsonb) else '{}'::jsonb end,$$);
  end if;
end $mig$;
