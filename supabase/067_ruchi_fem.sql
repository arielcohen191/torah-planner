-- רוחי בלשון נקבה מול מורות: _ruchi_user ו-ruchi_me מחזירים fem (לפי milui_teachers.gender='f').
-- הוחל ישירות כטלאי replace על הגרסה הקיימת בשרת.
do $$ declare d text; begin
d:=pg_get_functiondef('public._ruchi_user'::regproc);
if d !~ '''fem''' then d:=replace(d, '''name'', s.name,', '''name'', s.name, ''fem'', exists (select 1 from public.milui_teachers t where public.milui_norm(t.phone) = s.phone and t.gender = ''f''),'); execute d; end if;
d:=pg_get_functiondef('public.ruchi_me'::regproc);
if d !~ '''fem''' then d:=replace(d, '''greet'', u->>''greet'',', '''greet'', u->>''greet'', ''fem'', coalesce((u->>''fem'')::boolean, false),'); execute d; end if;
end $$;
