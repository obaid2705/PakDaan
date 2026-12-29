-- "Delete my data" in the game (How to play > Privacy and your data).
-- Each device signs in with its own anonymous account. Deleting that account removes everything the
-- server holds for the device, because every table that keeps player data points at auth.users with
-- "on delete cascade": saves, story_progress (the Story board), level_results, daily_streaks and
-- private.story_legacy. A device can only ever delete its own account.
create function public.delete_my_data()
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  delete from auth.users where id = uid;
end $$;

revoke all on function public.delete_my_data() from public, anon;
grant execute on function public.delete_my_data() to authenticated;
