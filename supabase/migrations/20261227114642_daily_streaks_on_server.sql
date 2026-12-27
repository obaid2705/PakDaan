-- Daily 5 streaks kept on the server, counted by the date in Pakistan.
-- One row per player per signed-in device; the game shows it on the Daily 5 card.

create table if not exists public.daily_streaks (
  user_id    uuid not null references auth.users (id) on delete cascade,
  pid        text not null check (char_length(pid) between 1 and 40),
  last_day   date not null,
  streak     integer not null default 1 check (streak >= 1),
  best       integer not null default 1 check (best >= 1),
  score      smallint check (score between 0 and 5),
  updated_at timestamptz not null default now(),
  primary key (user_id, pid)
);
alter table public.daily_streaks enable row level security;
revoke all on public.daily_streaks from anon, authenticated;

-- Called when a player starts today's 5 (p_score null) and again with the score at the end.
-- p_day is the player's Pakistan date; only today or yesterday is accepted, so a game played
-- offline late at night still counts, but no one can fill in older days.
-- p_seed is the streak the device already counted; it is only used for a player the server hasn't seen,
-- and can't be more than the days since Daily 5 began (27 Dec 2026).
create or replace function public.record_daily(p_pid text, p_day date, p_score integer default null, p_seed integer default null)
returns table (pid text, last_day date, streak integer, best integer, score smallint)
language plpgsql security definer set search_path = '' as $fn$
declare
  uid uuid := auth.uid();
  today date := (now() at time zone 'Asia/Karachi')::date;
  r public.daily_streaks%rowtype;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if char_length(coalesce(p_pid, '')) not between 1 and 40 then raise exception 'bad player id'; end if;
  if p_score is not null and p_score not between 0 and 5 then raise exception 'bad score'; end if;

  select * into r from public.daily_streaks d where d.user_id = uid and d.pid = p_pid for update;

  if p_day is not null and p_day between today - 1 and today then
    if not found then
      -- at most 9 players per device: the one updated longest ago makes room
      delete from public.daily_streaks d
      where d.user_id = uid and d.pid in (
        select d2.pid from public.daily_streaks d2 where d2.user_id = uid
        order by d2.updated_at desc offset 8);
      insert into public.daily_streaks (user_id, pid, last_day, streak, best, score)
      values (uid, p_pid, p_day,
              greatest(1, least(coalesce(p_seed, 1), p_day - date '2026-12-27' + 1)),
              greatest(1, least(coalesce(p_seed, 1), p_day - date '2026-12-27' + 1)),
              p_score::smallint);
    elsif p_day = r.last_day then
      if p_score is not null and r.score is null then
        update public.daily_streaks d set score = p_score::smallint, updated_at = now()
        where d.user_id = uid and d.pid = p_pid;
      end if;
    elsif p_day > r.last_day then
      update public.daily_streaks d
      set last_day = p_day,
          streak = case when p_day = r.last_day + 1 then r.streak + 1 else 1 end,
          best = greatest(r.best, case when p_day = r.last_day + 1 then r.streak + 1 else 1 end),
          score = p_score::smallint,
          updated_at = now()
      where d.user_id = uid and d.pid = p_pid;
    end if;
  end if;

  return query select d.pid, d.last_day, d.streak, d.best, d.score
  from public.daily_streaks d where d.user_id = uid and d.pid = p_pid;
end $fn$;

-- The signed-in device's own streaks, so the game can show what the server counted.
create or replace function public.get_daily_streaks()
returns table (pid text, last_day date, streak integer, best integer, score smallint)
language sql stable security definer set search_path = '' as $fn$
  select d.pid, d.last_day, d.streak, d.best, d.score
  from public.daily_streaks d where d.user_id = auth.uid();
$fn$;

revoke all on function public.record_daily(text, date, integer, integer) from public, anon;
revoke all on function public.get_daily_streaks() from public, anon;
grant execute on function public.record_daily(text, date, integer, integer) to authenticated;
grant execute on function public.get_daily_streaks() to authenticated;
