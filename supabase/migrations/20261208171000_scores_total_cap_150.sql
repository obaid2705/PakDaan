alter table public.scores drop constraint scores_total_check;
alter table public.scores add constraint scores_total_check check (total between 1 and 150);
