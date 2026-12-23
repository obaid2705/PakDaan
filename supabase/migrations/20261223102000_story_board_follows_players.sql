-- The Story board follows the players on a device.
-- The game sends its full list of players. This device's rows are made to match it, so a deleted,
-- renamed or reset player no longer stays on the board. Other devices' rows are never touched.
create or replace function public.sync_story_progress(p_players jsonb) returns void
language plpgsql security definer set search_path = '' as $fn$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  if jsonb_typeof(p_players) is distinct from 'array' then raise exception 'a list of players is needed'; end if;
  if jsonb_array_length(p_players) > 12 then raise exception 'too many players'; end if;

  delete from public.story_progress sp
  where sp.user_id = uid
    and not exists (select 1 from jsonb_array_elements(p_players) e where btrim(e->>'player') = sp.player);

  insert into public.story_progress as sp (user_id, player, levels, stars, exam_best)
  select uid, btrim(x.player), max(x.levels), max(x.stars), max(x.exam_best)
  from jsonb_to_recordset(p_players) as x(player text, levels integer, stars integer, exam_best integer)
  where btrim(coalesce(x.player, '')) <> '' and not private.name_is_bad(x.player)
  group by btrim(x.player)
  on conflict (user_id, player) do update set
    levels = excluded.levels, stars = excluded.stars, exam_best = excluded.exam_best, updated_at = now()
  where (sp.levels, sp.stars, sp.exam_best) is distinct from (excluded.levels, excluded.stars, excluded.exam_best);
end $fn$;

revoke all on function public.sync_story_progress(jsonb) from public, anon;
grant execute on function public.sync_story_progress(jsonb) to authenticated;
