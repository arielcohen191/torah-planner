-- תורנויות חצר: "השגה" — איש צוות שולח להנהלה השגה על התורנויות שלו, וההנהלה עונה. התשובה מופיעה לו בדף "התורנויות שלי".
create table if not exists public.toranut_appeals (
  id bigserial primary key,
  staff_id text not null,
  name text,
  keys jsonb not null default '[]',
  body text not null,
  created_at timestamptz not null default now(),
  status text not null default 'new',   -- new | done
  reply text,
  replied_by text,
  replied_at timestamptz
);
alter table public.toranut_appeals enable row level security;

create or replace function public._toranut_appeals_of(sid text)
returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'keys',keys,'body',body,'at',created_at,'status',status,'reply',reply,'reply_at',replied_at) order by created_at desc),'[]'::jsonb)
  from public.toranut_appeals where staff_id=sid
$$;

create or replace function public._toranut_appeal_add(sid text, p_keys jsonb, p_body text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare nm text;
begin
  if length(trim(coalesce(p_body,''))) < 2 then return jsonb_build_object('error','empty'); end if;
  if (select count(*) from public.toranut_appeals where staff_id=sid and created_at > now() - interval '1 day') >= 5 then
    return jsonb_build_object('error','too_many'); end if;
  select s->>'name' into nm from public.toranut_state st, jsonb_array_elements(st.data->'staff') s where st.id=1 and s->>'id'=sid limit 1;
  insert into public.toranut_appeals(staff_id,name,keys,body) values (sid, nm, coalesce(p_keys,'[]'::jsonb), left(trim(p_body),2000));
  return jsonb_build_object('appeals', public._toranut_appeals_of(sid));
end $$;

-- איש צוות: דרך הכניסה בטלפון + סיסמה
create or replace function public.toranut_me_appeals(p_phone text, p_pin text)
returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare r jsonb := public.toranut_me_login(p_phone, p_pin);
begin
  if r ? 'error' then return r; end if;
  return jsonb_build_object('appeals', public._toranut_appeals_of(public._toranut_staff_for(p_phone)));
end $$;
create or replace function public.toranut_me_appeal(p_phone text, p_pin text, p_keys jsonb, p_body text)
returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare r jsonb := public.toranut_me_login(p_phone, p_pin);
begin
  if r ? 'error' then return r; end if;
  return public._toranut_appeal_add(public._toranut_staff_for(p_phone), p_keys, p_body);
end $$;

-- איש צוות: דרך הקישור הסודי
create or replace function public.toranut_my_appeals(p_token text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare sid text;
begin
  select staff_id into sid from public.toranut_links where token=p_token;
  if sid is null then raise exception 'bad_link'; end if;
  return jsonb_build_object('appeals', public._toranut_appeals_of(sid));
end $$;
create or replace function public.toranut_my_appeal(p_token text, p_keys jsonb, p_body text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare sid text;
begin
  select staff_id into sid from public.toranut_links where token=p_token;
  if sid is null then raise exception 'bad_link'; end if;
  return public._toranut_appeal_add(sid, p_keys, p_body);
end $$;

-- מנהלים: רשימה, תשובה וסגירה
create or replace function public.toranut_appeals_list(p_phone text)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone);
begin
  return coalesce((select jsonb_agg(to_jsonb(a) order by (a.status='new') desc, a.created_at desc) from (select * from public.toranut_appeals order by created_at desc limit 200) a),'[]'::jsonb);
end $$;
create or replace function public.toranut_appeal_reply(p_phone text, p_id bigint, p_reply text, p_done boolean)
returns void language plpgsql security definer set search_path to '' as $$
declare me text := public.milui_who(p_phone);
begin
  update public.toranut_appeals set
    reply = case when nullif(trim(coalesce(p_reply,'')),'') is null then reply else left(trim(p_reply),2000) end,
    replied_by = case when nullif(trim(coalesce(p_reply,'')),'') is null then replied_by else me end,
    replied_at = case when nullif(trim(coalesce(p_reply,'')),'') is null then replied_at else now() end,
    status = case when p_done then 'done' else 'new' end
  where id=p_id;
end $$;

revoke all on function public._toranut_appeals_of(text) from public, anon, authenticated;
revoke all on function public._toranut_appeal_add(text,jsonb,text) from public, anon, authenticated;
revoke all on function public.toranut_me_appeals(text,text) from public;
revoke all on function public.toranut_me_appeal(text,text,jsonb,text) from public;
revoke all on function public.toranut_my_appeals(text) from public;
revoke all on function public.toranut_my_appeal(text,jsonb,text) from public;
revoke all on function public.toranut_appeals_list(text) from public;
revoke all on function public.toranut_appeal_reply(text,bigint,text,boolean) from public;
grant execute on function public.toranut_me_appeals(text,text) to anon, authenticated;
grant execute on function public.toranut_me_appeal(text,text,jsonb,text) to anon, authenticated;
grant execute on function public.toranut_my_appeals(text) to anon, authenticated;
grant execute on function public.toranut_my_appeal(text,jsonb,text) to anon, authenticated;
grant execute on function public.toranut_appeals_list(text) to anon, authenticated;
grant execute on function public.toranut_appeal_reply(text,bigint,text,boolean) to anon, authenticated;
