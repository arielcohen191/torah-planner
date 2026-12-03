-- הערה להנהלה על התורנות האישית (משוב #77): נשלחת באותו מנגנון של המשובים (toranut_appeals), עם התחילית "[התורנות שלי]" ו/או תורנויות מסומנות (keys).
-- אחראי/ת חלוקת החצרות רואה ועונה רק על משובי החצרות, לא על ההערות האישיות. טלאי replace על הגרסה שבשרת.
do $$ declare d text; begin
  d := pg_get_functiondef('public.toranut_yf_list'::regproc);
  if d !~ 'התורנות שלי' then
    d := replace(d, '(select * from public.toranut_appeals order by created_at desc limit 200)', '(select * from public.toranut_appeals where jsonb_array_length(coalesce(keys,''[]''::jsonb)) = 0 and body not like ''[התורנות שלי]%'' order by created_at desc limit 200)');
    if d !~ 'התורנות שלי' then raise exception 'patch yf_list failed'; end if; execute d; end if;
  d := pg_get_functiondef('public.toranut_yf_reply'::regproc);
  if d !~ 'התורנות שלי' then
    d := replace(d, 'where id=p_id;', 'where id=p_id and jsonb_array_length(coalesce(keys,''[]''::jsonb)) = 0 and body not like ''[התורנות שלי]%'';');
    if d !~ 'התורנות שלי' then raise exception 'patch yf_reply failed'; end if; execute d; end if;
end $$;
