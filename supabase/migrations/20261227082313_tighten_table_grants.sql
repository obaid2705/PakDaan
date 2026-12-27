-- Tables are only reached through the game's database functions, so the guest roles need no table rights beyond their own save.
revoke all on public.story_progress from anon, authenticated;
revoke all on public.saves from anon;
revoke truncate, trigger, references on public.saves from authenticated;
