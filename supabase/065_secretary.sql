-- תפקיד "מזכירות" ושירן טובול (29.11.2026): לוח הנהלה (משימות — עריכה), מילוי מקום (ניהול), מפת כיתה (צפייה, כמו הנהלה), יום הורים (ניהול)
insert into public.hanhala_roles(id,label,tools,sort,layers,levels)
values ('secretary','מזכירות',array['tasks','milui','mapat'],95,'{}','{"tasks":"edit","milui":"admin","mapat":"view"}'::jsonb)
on conflict (id) do nothing;
insert into public.hanhala_staff(phone,name,can_manage,prefs) values (public.milui_norm('0529502123'),'שירן טובול',false,'{}'::jsonb) on conflict (phone) do nothing;
insert into public.hanhala_staff_roles(phone,role_id) values (public.milui_norm('0529502123'),'secretary') on conflict do nothing;
insert into public.hanhala_tool_pilot(tool,phone) select t, public.milui_norm('0529502123') from unnest(array['tasks','milui','maint']) t on conflict do nothing;
insert into public.milui_admins(phone,name) values (public.milui_norm('0529502123'),'שירן טובול') on conflict do nothing;
insert into public.mk_access(phone,name,role,can_manage) values (public._mk_phone('0529502123'),'שירן טובול','admin',false) on conflict (phone) do nothing;
-- יום הורים: גם תפקיד "מזכירות" הוא מנהל האירוע (קישורי כיתות, תור חי)
do $$ declare d text; a text; begin
  d := pg_get_functiondef('public._yh_is_admin(hanhala_staff)'::regprocedure);
  if d like '%secretary%' then return; end if;
  a := $q$role_id in ('principal','sysadmin')$q$;
  if position(a in d)=0 then raise exception 'patch yh'; end if;
  execute replace(d, a, $q$role_id in ('principal','sysadmin','secretary')$q$);
end $$;
