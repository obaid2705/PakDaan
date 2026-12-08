-- Cloud save: one row per account, holding that device's whole save (all local players)
create table public.saves (
  user_id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  constraint saves_size check (pg_column_size(data) < 250000)
);
alter table public.saves enable row level security;
create policy "saves: owner can read" on public.saves for select to authenticated using ((select auth.uid()) = user_id);
create policy "saves: owner can insert" on public.saves for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "saves: owner can update" on public.saves for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "saves: owner can delete" on public.saves for delete to authenticated using ((select auth.uid()) = user_id);

-- Quick-game, multiplayer and exam scores. Never read or written directly by clients:
-- writes go through submit_score(), reads through get_leaderboard(), so user ids stay private.
create table public.scores (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  player text not null check (char_length(player) between 1 and 16),
  mode text not null check (mode in ('quick','multi','exam')),
  difficulty text not null check (difficulty in ('easy','medium','hard')),
  score int not null check (score >= 0),
  correct int not null check (correct >= 0),
  total int not null check (total between 1 and 60),
  created_at timestamptz not null default now(),
  constraint scores_correct_le_total check (correct <= total),
  constraint scores_max_points check (score <= total * 900)
);
create index scores_board_idx on public.scores (difficulty, score desc);
create index scores_user_recent_idx on public.scores (user_id, created_at desc);
alter table public.scores enable row level security;
-- no policies: direct table access is denied; the functions below are the only way in

-- Story progress per local player, for the story leaderboard
create table public.story_progress (
  user_id uuid not null references auth.users(id) on delete cascade,
  player text not null check (char_length(player) between 1 and 16),
  levels int not null check (levels between 0 and 100),
  stars int not null check (stars between 0 and 300),
  exam_best int check (exam_best between 0 and 50),
  updated_at timestamptz not null default now(),
  primary key (user_id, player),
  constraint story_stars_le_levels check (stars <= levels * 3)
);
alter table public.story_progress enable row level security;

-- Submit one score (rate limited, validated)
create function public.submit_score(p_player text, p_mode text, p_difficulty text, p_score int, p_correct int, p_total int)
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  if (select count(*) from public.scores where user_id = uid and created_at > now() - interval '10 minutes') >= 20 then
    raise exception 'too many scores, try again later';
  end if;
  insert into public.scores (user_id, player, mode, difficulty, score, correct, total)
  values (uid, btrim(p_player), p_mode, p_difficulty, p_score, p_correct, p_total);
end $$;

-- Save story progress (keeps the best values seen)
create function public.set_story_progress(p_player text, p_levels int, p_stars int, p_exam_best int default null)
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  insert into public.story_progress as sp (user_id, player, levels, stars, exam_best)
  values (uid, btrim(p_player), p_levels, p_stars, p_exam_best)
  on conflict (user_id, player) do update set
    levels = greatest(sp.levels, excluded.levels),
    stars = greatest(sp.stars, excluded.stars),
    exam_best = greatest(sp.exam_best, excluded.exam_best),
    updated_at = now();
end $$;

-- Leaderboard: each player's best score per difficulty; period 'week' or 'all'
create function public.get_leaderboard(p_difficulty text, p_period text default 'all', p_limit int default 50)
returns table (rank bigint, player text, score int, correct int, total int, mode text, created_at timestamptz, mine boolean)
language sql stable security definer set search_path = '' as $$
  with best as (
    select distinct on (s.user_id, s.player) s.user_id, s.player, s.score, s.correct, s.total, s.mode, s.created_at
    from public.scores s
    where s.difficulty = p_difficulty
      and (p_period = 'all' or s.created_at > now() - interval '7 days')
    order by s.user_id, s.player, s.score desc, s.created_at
  )
  select rank() over (order by b.score desc), b.player, b.score, b.correct, b.total, b.mode, b.created_at,
         b.user_id = auth.uid()
  from best b
  order by b.score desc, b.created_at
  limit least(greatest(p_limit, 1), 100);
$$;

create function public.get_story_leaderboard(p_limit int default 50)
returns table (rank bigint, player text, levels int, stars int, exam_best int, mine boolean)
language sql stable security definer set search_path = '' as $$
  select rank() over (order by sp.stars desc, sp.levels desc), sp.player, sp.levels, sp.stars, sp.exam_best,
         sp.user_id = auth.uid()
  from public.story_progress sp
  order by sp.stars desc, sp.levels desc, sp.updated_at
  limit least(greatest(p_limit, 1), 100);
$$;

revoke execute on function public.submit_score(text,text,text,int,int,int) from public, anon;
revoke execute on function public.set_story_progress(text,int,int,int) from public, anon;
grant execute on function public.submit_score(text,text,text,int,int,int) to authenticated;
grant execute on function public.set_story_progress(text,int,int,int) to authenticated;
revoke execute on function public.get_leaderboard(text,text,int) from public;
revoke execute on function public.get_story_leaderboard(int) from public;
grant execute on function public.get_leaderboard(text,text,int) to anon, authenticated;
grant execute on function public.get_story_leaderboard(int) to anon, authenticated;
