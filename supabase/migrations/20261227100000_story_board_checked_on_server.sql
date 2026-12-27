-- Story board checked on the server, a pass/fail log for every story level, and at most 9 names per device.
--
-- 1. The game sends each finished story level to record_level(). The server works out pass, fail and stars
--    from the number of correct answers, and moves a player on by one level at a time, so nobody can post
--    100 levels and 300 stars in one call. At most 20 levels a player count in any 10 minutes.
-- 2. Every finished level is also kept in level_results (no names), so private.level_funnel shows where players fail.
-- 3. sync_story_progress() no longer takes levels or stars from the game. It only follows the players on a device:
--    deleted players leave the board and renamed players keep their row. At most 9 players per device.
-- 4. Players who already had progress in their cloud save keep it: it is copied once, now, into private.story_legacy,
--    and joins the board the first time that device syncs.
-- 5. set_story_progress(), which the first version of the game used, is removed: it took any numbers it was sent.
-- 6. The Story board also shows each player's passport stamps: one for level 1, one for each place on the map
--    once its last level is cleared, and gold when every level of that place has three stars.

-- 1. Pass/fail log
create table public.level_results (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  pid text not null check (char_length(pid) between 1 and 40),
  level int not null check (level between 1 and 100),
  correct int not null check (correct between 0 and 5),
  passed boolean not null,
  credited boolean not null,
  created_at timestamptz not null default now()
);
create index level_results_level_idx on public.level_results (level, created_at);
create index level_results_user_idx on public.level_results (user_id, created_at desc);
alter table public.level_results enable row level security;
-- no policies: only the functions below write it
revoke all on public.level_results from anon, authenticated;

-- Story board rows now know which local player they belong to, and the stars of each level
alter table public.story_progress
  add column pid text check (pid is null or char_length(pid) between 1 and 40),
  add column level_stars jsonb not null default '{}'::jsonb;
create unique index story_progress_pid_key on public.story_progress (user_id, pid) where pid is not null;

-- 4. Progress already in cloud saves, copied once
create table private.story_legacy (
  user_id uuid not null references auth.users(id) on delete cascade,
  pid text not null,
  player text not null,
  levels int not null,
  stars int not null,
  level_stars jsonb not null,
  primary key (user_id, pid)
);
revoke all on private.story_legacy from public, anon, authenticated;

insert into private.story_legacy (user_id, pid, player, levels, stars, level_stars)
select s.user_id, pr->>'id', btrim(coalesce(pr->>'name', '')), x.levels, least(x.levels * 3, coalesce(m.total, 0)), coalesce(m.map, '{}'::jsonb)
from public.saves s
cross join lateral jsonb_array_elements(case when jsonb_typeof(s.data->'profiles') = 'array' then s.data->'profiles' else '[]'::jsonb end) pr
cross join lateral (select greatest(0, least(100, coalesce((pr->'story'->>'lv')::int, 1) - 1)) as levels) x
cross join lateral (
  select jsonb_object_agg(v.key, least(3, (v.value)::int)) as map, sum(least(3, (v.value)::int))::int as total
  from jsonb_each_text(case when jsonb_typeof(pr->'story'->'stars') = 'object' then pr->'story'->'stars' else '{}'::jsonb end) v
  where v.key ~ '^[0-9]+$' and v.value ~ '^[0-9]+$' and v.key::int between 1 and x.levels and v.value::int > 0
) m
where coalesce(pr->>'id', '') <> '' and char_length(pr->>'id') <= 40 and x.levels > 0
on conflict do nothing;

-- rows already on the board take their player id and per-level stars from the same save
update public.story_progress sp set pid = l.pid, level_stars = l.level_stars
from private.story_legacy l
where l.user_id = sp.user_id and l.player = sp.player and sp.pid is null
  and (select count(*) from private.story_legacy l2 where l2.user_id = l.user_id and l2.player = l.player) = 1;
delete from private.story_legacy l
using public.story_progress sp where sp.user_id = l.user_id and sp.pid = l.pid;

-- Boss levels (the last level of each chapter) need 4 right instead of 3
create function private.is_boss(p_level int) returns boolean
language sql immutable set search_path = '' as $$ select p_level in (12, 27, 39, 65, 82, 100) $$;
revoke execute on function private.is_boss(int) from public, anon, authenticated;

-- 1. Record one finished story level
create function public.record_level(p_pid text, p_player text, p_level int, p_correct int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  v_name text := btrim(coalesce(p_player, ''));
  v_pass boolean;
  v_stars int;
  v_ok boolean := false;
  v_have boolean := false;
  r public.story_progress%rowtype;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_pid is null or char_length(p_pid) not between 1 and 40 then raise exception 'unknown player'; end if;
  if p_level is null or p_level not between 1 and 100 then raise exception 'unknown level'; end if;
  if p_correct is null or p_correct not between 0 and 5 then raise exception 'impossible result'; end if;
  if (select count(*) from public.level_results lr where lr.user_id = uid and lr.created_at > now() - interval '10 minutes') >= 60 then
    raise exception 'too many results, try again later';
  end if;

  v_pass := p_correct >= case when private.is_boss(p_level) then 4 else 3 end;
  v_stars := case when not v_pass then 0 when p_correct = 5 then 3 when p_correct = 4 then 2 else 1 end;

  if v_pass
     and char_length(v_name) between 1 and 16 and not private.name_is_bad(v_name)
     and (select count(*) from public.level_results lr
          where lr.user_id = uid and lr.pid = p_pid and lr.credited and lr.created_at > now() - interval '10 minutes') < 20
  then
    select * into r from public.story_progress sp where sp.user_id = uid and sp.pid = p_pid for update;
    v_have := found;
    if not v_have then
      -- an older row of this device under the same name
      select * into r from public.story_progress sp where sp.user_id = uid and sp.pid is null and sp.player = v_name for update;
      v_have := found;
      if v_have then
        update public.story_progress sp set pid = p_pid where sp.user_id = uid and sp.player = r.player;
      end if;
    end if;
    if not v_have
       and (select count(*) from public.story_progress sp where sp.user_id = uid) < 9
       and not exists (select 1 from public.story_progress sp where sp.user_id = uid and sp.player = v_name) then
      -- progress from the cloud save, copied once when this change went live
      insert into public.story_progress (user_id, player, pid, levels, stars, level_stars)
      select uid, v_name, l.pid, l.levels, l.stars, l.level_stars from private.story_legacy l where l.user_id = uid and l.pid = p_pid;
      if found then
        delete from private.story_legacy l where l.user_id = uid and l.pid = p_pid;
        select * into r from public.story_progress sp where sp.user_id = uid and sp.pid = p_pid for update;
        v_have := true;
      end if;
    end if;

    if v_have then
      if p_level <= r.levels + 1 then
        update public.story_progress sp set
          levels = greatest(sp.levels, p_level),
          level_stars = jsonb_set(sp.level_stars, array[p_level::text],
                                  to_jsonb(greatest(coalesce((sp.level_stars->>p_level::text)::int, 0), v_stars))),
          updated_at = now()
        where sp.user_id = uid and sp.pid = p_pid;
        update public.story_progress sp set
          stars = least(sp.levels * 3, greatest(sp.stars,
                    (select coalesce(sum((v.value)::int), 0) from jsonb_each_text(sp.level_stars) v)))
        where sp.user_id = uid and sp.pid = p_pid;
        v_ok := true;
      end if;
    elsif p_level = 1
      and (select count(*) from public.story_progress sp where sp.user_id = uid) < 9
      and not exists (select 1 from public.story_progress sp where sp.user_id = uid and sp.player = v_name) then
      insert into public.story_progress (user_id, player, pid, levels, stars, level_stars)
      values (uid, v_name, p_pid, 1, v_stars, jsonb_build_object('1', v_stars));
      v_ok := true;
    end if;
  end if;

  insert into public.level_results (user_id, pid, level, correct, passed, credited)
  values (uid, p_pid, p_level, p_correct, v_pass, v_ok);
  return jsonb_build_object('passed', v_pass, 'stars', v_stars, 'counted', v_ok);
end $$;

-- Exam score: only for a player the board shows at level 100
create function public.record_exam(p_pid text, p_player text, p_score int)
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_score is null or p_score not between 0 and 50 then raise exception 'impossible score'; end if;
  update public.story_progress sp set exam_best = greatest(coalesce(sp.exam_best, 0), p_score), updated_at = now()
  where sp.user_id = uid and sp.pid = p_pid and sp.levels = 100;
end $$;

-- 3. Follow the players on a device: deletes and renames only, no numbers
create or replace function public.sync_story_progress(p_players jsonb) returns void
language plpgsql security definer set search_path = '' as $fn$
declare
  uid uuid := auth.uid();
  e record;
  lg private.story_legacy%rowtype;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if jsonb_typeof(p_players) is distinct from 'array' then raise exception 'a list of players is needed'; end if;
  if jsonb_array_length(p_players) > 9 then raise exception 'too many players'; end if;

  -- older rows without a player id take the id sent with the same name
  update public.story_progress sp set pid = x.pid
  from jsonb_to_recordset(p_players) as x(pid text, player text)
  where sp.user_id = uid and sp.pid is null and char_length(coalesce(x.pid, '')) between 1 and 40
    and btrim(x.player) = sp.player
    and not exists (select 1 from public.story_progress o where o.user_id = uid and o.pid = x.pid);

  -- players no longer on this device leave the board (matched by id, or by name for older versions of the game)
  delete from public.story_progress sp
  where sp.user_id = uid
    and not exists (select 1 from jsonb_to_recordset(p_players) as x(pid text, player text)
                    where (sp.pid is not null and x.pid = sp.pid) or btrim(x.player) = sp.player);

  for e in select x.pid, btrim(coalesce(x.player, '')) as player
           from jsonb_to_recordset(p_players) as x(pid text, player text)
           where char_length(coalesce(x.pid, '')) between 1 and 40
  loop
    if e.player = '' or char_length(e.player) > 16 or private.name_is_bad(e.player) then
      delete from public.story_progress sp where sp.user_id = uid and sp.pid = e.pid;
      continue;
    end if;
    -- renamed on this device
    update public.story_progress sp set player = e.player, updated_at = now()
    where sp.user_id = uid and sp.pid = e.pid and sp.player <> e.player
      and not exists (select 1 from public.story_progress o where o.user_id = uid and o.player = e.player);
    -- progress from the cloud save, copied once when this change went live
    if not exists (select 1 from public.story_progress sp where sp.user_id = uid and sp.pid = e.pid) then
      select * into lg from private.story_legacy l where l.user_id = uid and l.pid = e.pid;
      if found
         and (select count(*) from public.story_progress sp where sp.user_id = uid) < 9
         and not exists (select 1 from public.story_progress sp where sp.user_id = uid and sp.player = e.player) then
        insert into public.story_progress (user_id, player, pid, levels, stars, level_stars)
        values (uid, e.player, e.pid, lg.levels, lg.stars, lg.level_stars);
        delete from private.story_legacy l where l.user_id = uid and l.pid = e.pid;
      end if;
    end if;
  end loop;
end $fn$;

-- 5. The old way in takes any numbers, so it goes
drop function if exists public.set_story_progress(text, int, int, int);

revoke all on function public.record_level(text, text, int, int) from public, anon;
grant execute on function public.record_level(text, text, int, int) to authenticated;
revoke all on function public.record_exam(text, text, int) from public, anon;
grant execute on function public.record_exam(text, text, int) to authenticated;
revoke all on function public.sync_story_progress(jsonb) from public, anon;
grant execute on function public.sync_story_progress(jsonb) to authenticated;

-- 2. Where players fail: one row per level, for the dashboard's SQL editor
create view private.level_funnel as
select level,
       count(distinct (user_id, pid)) as players,
       count(*) as tries,
       count(*) filter (where passed) as passes,
       round(100.0 * count(*) filter (where not passed) / nullif(count(*), 0)) as fail_pct,
       count(distinct (user_id, pid)) filter (where passed) as players_passed
from public.level_results
group by level
order by level;
revoke all on private.level_funnel from public, anon, authenticated;

-- 6. Story board with passport stamps (the game's places: level 1, then each stop's first and last level)
drop function public.get_story_leaderboard(int);
create function public.get_story_leaderboard(p_limit int default 50)
returns table (rank bigint, player text, levels int, stars int, exam_best int, mine boolean, stamps int, gold int)
language sql stable security definer set search_path = '' as $$
  select rank() over (order by sp.stars desc, sp.levels desc), sp.player, sp.levels, sp.stars, sp.exam_best,
         sp.user_id = auth.uid(), st.stamps, st.gold
  from public.story_progress sp
  cross join lateral (
    select count(*)::int as stamps,
           (count(*) filter (where not exists (
              select 1 from generate_series(pl.f, pl.t) g
              where coalesce((sp.level_stars->>g::text)::int, 0) < 3)))::int as gold
    from (values (1,1),(1,12),(13,20),(21,27),(28,34),(35,39),(40,44),(45,48),(49,60),
                 (61,65),(66,73),(74,77),(78,82),(83,85),(86,90),(91,95),(96,100)) as pl(f, t)
    where sp.levels >= pl.t
  ) st
  order by sp.stars desc, sp.levels desc, sp.updated_at
  limit least(greatest(p_limit, 1), 100);
$$;
revoke execute on function public.get_story_leaderboard(int) from public;
grant execute on function public.get_story_leaderboard(int) to anon, authenticated;
