-- (1) אכיפת הכניסה בסיסמה: פונקציות הזיהוי המרכזיות דורשות אסימון כניסה תקף (ראו 074).
--     כל הפונקציות של לוח ההנהלה, המשימות, התקלות, הישיבות הפדגוגיות, מילוי מקום, ניהול התורנויות ויום ההורים לצוות עוברות דרכן.
--     טלאי replace על הגרסה שבשרת, כדי לא לדרוס שינויים של שיחות אחרות.
do $$ declare d text; begin
  d := pg_get_functiondef('public._hanhala_me'::regproc);
  if d !~ '_kr_sess' then
    d := replace(d, 'if n = '''' then raise exception ''no_access''; end if;', 'if n = '''' or public._kr_sess(p_phone) is null then raise exception ''no_access''; end if;');
    if d !~ '_kr_sess' then raise exception 'patch _hanhala_me failed'; end if; execute d; end if;
  d := pg_get_functiondef('public.milui_who'::regproc);
  if d !~ '_kr_sess' then
    d := replace(d, 'declare n text; begin', 'declare n text; begin' || chr(10) || '  if public._kr_sess(p_phone) is null then raise exception ''no_access''; end if;');
    if d !~ '_kr_sess' then raise exception 'patch milui_who failed'; end if; execute d; end if;
  d := pg_get_functiondef('public.milui_login'::regproc);
  if d !~ '_kr_sess' then
    d := replace(d, 'where phone = public.milui_norm(p_phone)', 'where phone = public.milui_norm(p_phone) and public._kr_sess(p_phone) is not null');
    if d !~ '_kr_sess' then raise exception 'patch milui_login failed'; end if; execute d; end if;
  d := pg_get_functiondef('public._ruchi_user'::regproc);
  if d !~ '_kr_sess' then
    d := replace(d, 'on s.phone = public.milui_norm(p_phone)', 'on s.phone = public.milui_norm(p_phone) and public._kr_sess(p_phone) is not null');
    if d !~ '_kr_sess' then raise exception 'patch _ruchi_user failed'; end if; execute d; end if;
end $$;

-- (2) יום ההורים מושבת עד יום ההורים הבא (2.12.2026). הנתונים נשמרים; ההערות מהפגישות ממשיכות להופיע בכרטיס התלמיד (mk_yh_notes).
update public.hanhala_tool_launch set mode = 'pilot', updated_at = now() where tool = 'horim';   -- בלי אנשי פיילוט: מוסתר לכולם בלוח ההנהלה
do $$ declare r record; begin
  for r in select p.oid::regprocedure sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^yh_' loop
    execute format('revoke execute on function %s from public, anon, authenticated', r.sig);
  end loop; end $$;

-- להפעלה מחדש לקראת יום ההורים הבא:
--   update public.hanhala_tool_launch set mode = 'all' where tool = 'horim';
--   do $$ declare r record; begin for r in select p.oid::regprocedure sig from pg_proc p where p.pronamespace='public'::regnamespace and p.proname ~ '^yh_' loop
--     execute format('grant execute on function %s to anon, authenticated', r.sig); end loop; end $$;
--   ובאתר: horim/index.html — YH_CLOSED=false, ולהוסיף לכניסת הצוות את KRAuth.gate (כמו במילוי מקום).
