-- תורנויות חצר: הלוח המלא לצפייה ולהדפסה מהדף האישי (כל איש צוות מחובר). רק שמות ושיבוצים — הלוח ממילא נתלה בבית הספר.
create or replace function public.toranut_board(p_phone text, p_pin text, p_token text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare sid text := public._toranut_auth(p_phone, p_pin, p_token); d jsonb; u timestamptz;
begin
  select data, updated_at into d, u from public.toranut_state where id=1;
  return jsonb_build_object(
    'me', sid,
    'names', coalesce((select jsonb_object_agg(s->>'id', s->>'name') from jsonb_array_elements(d->'staff') s),'{}'::jsonb),
    'assign', coalesce(d->'plan'->'assign','{}'::jsonb),
    'yards', coalesce(d->'yards','{}'::jsonb),
    'stations', coalesce(d->'stations','{}'::jsonb),
    'shifts', coalesce(d->'shifts','{}'::jsonb),
    'merges', coalesce(d->'merges','[]'::jsonb),
    'at', d->'plan'->'at',
    'updated_at', u);
end $$;
revoke all on function public.toranut_board(text,text,text) from public;
grant execute on function public.toranut_board(text,text,text) to anon, authenticated;
