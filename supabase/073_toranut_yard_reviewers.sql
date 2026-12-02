-- תורנויות חצר: משובים על חלוקת החצרות — גם לאחראי/ת החצרות (data.yardReviewers, למשל נירית) מתוך הדף האישי, בלי גישה לכלי.
-- ההנהלה ממשיכה לראות הכול בכלי (שקיפות).
create or replace function public._toranut_is_yard_reviewer(sid text)
returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select (data->'yardReviewers') ? sid from public.toranut_state where id=1), false)
$$;

create or replace function public.toranut_yf_list(p_phone text, p_pin text, p_token text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare sid text := public._toranut_auth(p_phone, p_pin, p_token);
begin
  if not public._toranut_is_yard_reviewer(sid) then return jsonb_build_object('reviewer', false); end if;
  return jsonb_build_object('reviewer', true, 'items',
    coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'body',body,'at',created_at,'status',status,'reply',reply,'replied_by',replied_by)
      order by (status='new') desc, created_at desc) from (select * from public.toranut_appeals order by created_at desc limit 200) a),'[]'::jsonb));
end $$;

create or replace function public.toranut_yf_reply(p_phone text, p_pin text, p_token text, p_id bigint, p_reply text, p_done boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare sid text := public._toranut_auth(p_phone, p_pin, p_token); nm text;
begin
  if not public._toranut_is_yard_reviewer(sid) then return jsonb_build_object('error','forbidden'); end if;
  select s->>'name' into nm from public.toranut_state st, jsonb_array_elements(st.data->'staff') s where st.id=1 and s->>'id'=sid limit 1;
  update public.toranut_appeals set
    reply = case when nullif(trim(coalesce(p_reply,'')),'') is null then reply else left(trim(p_reply),2000) end,
    replied_by = case when nullif(trim(coalesce(p_reply,'')),'') is null then replied_by else nm end,
    replied_at = case when nullif(trim(coalesce(p_reply,'')),'') is null then replied_at else now() end,
    status = case when p_done then 'done' else 'new' end
  where id=p_id;
  return public.toranut_yf_list(p_phone, p_pin, p_token);
end $$;

revoke all on function public._toranut_is_yard_reviewer(text) from public, anon, authenticated;
revoke all on function public.toranut_yf_list(text,text,text) from public;
revoke all on function public.toranut_yf_reply(text,text,text,bigint,text,boolean) from public;
grant execute on function public.toranut_yf_list(text,text,text) to anon, authenticated;
grant execute on function public.toranut_yf_reply(text,text,text,bigint,text,boolean) to anon, authenticated;
