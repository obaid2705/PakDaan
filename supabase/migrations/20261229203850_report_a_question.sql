-- "Report a question": a player can flag a question they think is wrong, from the answer screen or the level review.
-- Every flag lands in public.question_reports; Obaid reads them, one line per question, in private.question_flags.
--
-- Safety:
-- * Players can't read or change the table. The only way in is report_question(), for signed-in (anonymous) devices.
-- * One report per question per device (a second report replaces the first), at most 5 a minute and 30 a day per device.
-- * The note is short (200 characters) and the server removes email addresses, links and phone numbers from it.
-- * "picked" is only kept when it is one of the question's own four options.
-- * Rows belong to the device's account, so Delete my data (delete_my_data) removes them with everything else.

create table private.questions (
  id          text primary key,
  topic       text not null,
  stars       smallint not null,
  question    text not null,
  answer      text not null,
  wrong       text[] not null,
  explanation text not null
);
revoke all on private.questions from public, anon, authenticated;

create table public.question_reports (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users (id) on delete cascade,
  qid        text not null check (qid ~ '^[a-z]{2,8}[0-9]{1,4}$'),
  reason     text not null check (reason in ('wrong', 'also_right', 'unclear', 'typo', 'other')),
  note       text check (char_length(note) <= 200),
  picked     text check (char_length(picked) <= 200),
  mode       text check (mode in ('story', 'daily', 'single', 'multi', 'exam', 'review')),
  level      smallint check (level between 1 and 100),
  created_at timestamptz not null default now(),
  unique (user_id, qid)
);
create index question_reports_user_time on public.question_reports (user_id, created_at);
alter table public.question_reports enable row level security;
revoke all on public.question_reports from public, anon, authenticated;

create function public.report_question(p_qid text, p_reason text, p_note text default null,
  p_picked text default null, p_mode text default null, p_level integer default null)
returns text language plpgsql security definer set search_path = '' as $fn$
declare
  uid uuid := auth.uid();
  v_note text;
  v_picked text;
  q private.questions%rowtype;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if coalesce(p_qid, '') !~ '^[a-z]{2,8}[0-9]{1,4}$' then raise exception 'bad question id'; end if;
  if p_reason is null or p_reason not in ('wrong', 'also_right', 'unclear', 'typo', 'other') then raise exception 'bad reason'; end if;

  if (select count(*) from public.question_reports r where r.user_id = uid and r.created_at > now() - interval '1 minute') >= 5
     or (select count(*) from public.question_reports r where r.user_id = uid and r.created_at > now() - interval '1 day') >= 30
     or (select count(*) from public.question_reports) >= 100000 then
    return 'limit';
  end if;

  -- a short note, one line, without contact details
  v_note := regexp_replace(coalesce(p_note, ''), '[[:cntrl:]]', ' ', 'g');
  v_note := regexp_replace(v_note, '[^[:space:]]+@[^[:space:]]+', '[removed]', 'g');
  v_note := regexp_replace(v_note, '(https?://|www\.)[^[:space:]]+', '[removed]', 'gi');
  v_note := regexp_replace(v_note, '\+?92[ -]?[0-9]{3}[ -]?[0-9]{7}', '[removed]', 'g');
  v_note := regexp_replace(v_note, '0[0-9]{3}[ -]?[0-9]{7}', '[removed]', 'g');
  v_note := regexp_replace(v_note, '[0-9]{9,}', '[removed]', 'g');
  v_note := btrim(left(btrim(regexp_replace(v_note, '\s+', ' ', 'g')), 200));
  if v_note = '' then v_note := null; end if;

  select * into q from private.questions where id = p_qid;
  if found and p_picked is not null and (p_picked = q.answer or p_picked = any (q.wrong)) then v_picked := p_picked; end if;

  insert into public.question_reports (user_id, qid, reason, note, picked, mode, level)
  values (uid, p_qid, p_reason, v_note, v_picked,
          case when p_mode in ('story', 'daily', 'single', 'multi', 'exam', 'review') then p_mode end,
          case when p_level between 1 and 100 then p_level end)
  on conflict (user_id, qid) do update
    set reason = excluded.reason, note = excluded.note, picked = excluded.picked,
        mode = excluded.mode, level = excluded.level, created_at = now();
  return 'ok';
end $fn$;

revoke all on function public.report_question(text, text, text, text, text, integer) from public, anon;
grant execute on function public.report_question(text, text, text, text, text, integer) to authenticated;

-- Obaid's list: one line per reported question, the most reported first.
-- Open it in Supabase: Table Editor, schema "private", question_flags.
create view private.question_flags as
select r.qid                                                  as question_id,
       coalesce(q.question, '(not in the copied bank yet)')   as question,
       q.answer                                               as game_answer,
       count(*)                                               as reports,
       count(*) filter (where r.reason = 'wrong')             as answer_wrong,
       count(*) filter (where r.reason = 'also_right')        as other_option_right,
       count(*) filter (where r.reason = 'unclear')           as unclear,
       count(*) filter (where r.reason = 'typo')              as typo,
       count(*) filter (where r.reason = 'other')             as other,
       array_remove(array_agg(r.note order by r.created_at desc), null)            as notes,
       array_remove(array_agg(distinct r.picked), null)                             as players_picked,
       string_agg(distinct r.mode || coalesce(' level ' || r.level, ''), ', ') as seen_in,
       max(r.created_at)                                      as last_report
from public.question_reports r
left join private.questions q on q.id = r.qid
group by r.qid, q.question, q.answer
order by count(*) desc, max(r.created_at) desc;
revoke all on private.question_flags from public, anon, authenticated;
