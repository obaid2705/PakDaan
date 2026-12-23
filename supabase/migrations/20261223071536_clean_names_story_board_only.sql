-- Story board only, with clean names.
-- 1. A name check inside the database, the same rules as the game's name box, so nobody can skip it.
-- 2. Story progress under an offensive name is ignored.
-- 3. Existing offensive names are removed from the Story board.
-- 4. The Easy / Medium / Hard online boards are retired. Those scores stay on each player's device.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- The word lists are stored encoded so they are not readable at a glance.
create function private.words(b64 text) returns text[]
language sql immutable set search_path = '' as $$
  select string_to_array(convert_from(decode(b64, 'base64'), 'UTF8'), '|')
$$;

create function private.name_is_bad(raw text) returns boolean
language plpgsql immutable set search_path = '' as $fn$
declare
  whole text[] := private.words('bmlnYXxuaWdhc3xuaWdnYXxhc3N8YXJzZXxhc3Nlc3xkaWNrfGRpY2tzfGNvY2t8Y29ja3N8Y3VudHxjdW18dGl0fHRpdHN8Ym9vYnxib29ic3xhbmFsfGFudXN8c2V4fHNleHl8cG9ybnxmYWd8ZmFnc3xyYXBlfHJhcGlzdHxuYXppfG5hemlzfGtra3xob2V8aG9lc3xzbHV0fHdob3JlfGJpdGNofHBpbXB8ZHlrZXxraWtlfHNwaWN8Y2hpbmt8Z29va3xjb29ufGNvb25zfG5lZ3JvfG5lZ3JvaWR8d29nfHRyYW5ueXxyZXRhcmR8cGVkb3xwYWVkb3xreXN8aXNpc3xtaWxmfHRob3R8cHJpY2t8cGlzc3xwaXNzb2ZmfHB1c3N5fHBlbmlzfHZhZ2luYXxkaWxkb3xqaXp6fGhvbW98bGVzYm98aGl0bGVyfGdhbmR8Z2FhbmR8Z2FhbmR1fGdhbmR1fGdhbmRvfGdhbmR1dXxsdW5kfGx1bnxsdW5ufGNob290fGNodXR8Y2h1dHR8Y2hvZHxjaG9kdXxjaG9kb3xsYXVkYXxsb3JyYXxsYXdkYXxsYXdyYXxsb2RhfGxvZHV8bG9yYXxyYW5kaXxyYWFuZHx0YXR0aXxzdWFyfHN1d2FyfHNvb3J8a3V0dGF8a3V0dGV8a3V0dGl8a3V0aXlhfGt1dHRpeWF8a3V0dHlhfGt1dHlhfGt1dGF8a3V0aXxrYW5qYXJ8a2FuanJpfGthbmphcml8Z2FzaHRpfGd1c2h0aXxkYWxsYXxiaGFyd2F8YmhhcndpfGJoYWR3YXxiaGFkdmF8YmhhcnZhfGhhcmFtaXxoYXJhbWVlfGhyYW1pfGthbWVlbmF8a2FtaW5hfGthbWluZXxraHVzcmF8Y2hvb3JhfGNodWhyYXxrYWZpcnxxYWRpYW5pfHBodWRpfHBodWRkaXxmdWRpfGZ1ZGRpfHBodWR1fGJ1bmRkfG1rY3xia2x8bWtsfGxrYnx0bWtjfGJzZGt8bWZlcnxzdGZ1fHd0ZnxmY2t8ZnVrfGZ1cXxmdWN8cGh1Y2t8cGh1aw==');
  parts text[] := private.words('bmlnZ3xuaWdnZXJ8bmlxcWF8ZnVja3xmdXhrfGZ1Y2N8ZnZja3xtb3RoZXJmfGJ1bGxzaGl0fHNoaXRoZWFkfHNoaXRmYWNlfGFzc2hvbGV8YXJzZWhvbGV8YXNzaGF0fGR1bWJhc3N8amFja2Fzc3xiaXRjaHxidGNofGJpYXRjaHx3aG9yZXxzbHV0fGN1bnR8ZmFnZ290fGZhZ290fHJldGFyZHxyYXBpc3R8Y2hpbGRwb3JufHBvcm5vfHBvcm5odWJ8cG9ybnN0YXJ8cHVzc3l8d2V0YmFja3xwZWRvcGhpbHxwYWVkb3BoaWx8bWFzdHVyYnxibG93am9ifGhhbmRqb2J8Y3Vtc2hvdHxkaWxkb3xoaXRsZXJ8aGVpbGh8d2hpdGVwb3dlcnxteWRpY2t8YmlnZGlja3xkaWNraGVhZHx3YW5rZXJ8YmFzdGFyZHxib2xsb2NrfG1hZGFyY2h8bWFkZXJjaHxtYWRyY2h8bWFkYXJqfG1hYWNob2R8bWFhY2h1ZHxiZWhlbmN8YmhlbmN8YmVobmN8YmFuY2hvZHxiaGFuY2hvZHxiYWluY2hvZHxwZW5jaG9kfHBlbmNob3xiZW5jaG98Y2h1dGl5fGNodXR5YXxjaG9vdGl5fGNodXR0aXl8Ymhvc3JpfGJob3NkaXxiaG9zZGF8Ymhvc2FkfGJob25zZHxoYXJhbXp8aGFyYW1raG9yfGhhcmFta2hyfGdhbmRtYXJ8Z2FhbmRtYXJ8Z2FuZGZhdHxsYXVkYWx8bHVuZGxlbGV8cmFuZGlraGFufHJhbmRpYmF6fGt1dHRla3xrdXR0ZWthfGt1dHRpeWF8a3V0aXlhfGthbmphcnxnYXNodGl8cGh1ZGRpfHBodWRpfGJoYXJ3YXxiaGFkd2F8amhhYW50fGpoYW50fHNvb2Fya3xzdXdhcmt8c3VhcmthfHRlcmltYWE=');
  urdu  text[] := private.words('2qnYqtinfNqp2Krbknzaqdiq24x82qnYqtuM2Kd82K3Ysdin2YXbjHzYrdix2KfZhdiy2KfYr3zYrdix2KfZhSDYstin2K982K3Ysdin2YXYrtmI2LF82q/Yp9mG2oh82q/Yp9mG2ojZiHzahtmI2Kp82obZiNiq24zYp3zahtmI2KrbjNuSfNmE2YbaiHzZhNmI2pHYp3zZhNmI2pHbknzYsdmG2ojbjHzYqNuB2YYg2obZiNivfNio24HZhtqG2YjYr3zYqNq+24zZhiDahtmI2K982KjavtuM2YbahtmI2K982YXYp9iv2LEg2obZiNivfNmF2KfYr9ix2obZiNivfNio2r7akdmI2Kd82KjavtqR2YjbknzaqdmG2KzYsXzaqdmG2KzYsduMfNm+2r7Yr9uMfNm+2r7Yr9mIfNqv2LTYqtuMfNqp2YXbjNmG24F82qnZhduM2YbbknzYs9mI2LF82qnYp9mB2LF82YLYp9iv24zYp9mG24x82obZiNqR2Kc=');
  s text; m text; tok text[]; words text[]; whole1 text[]; parts1 text[]; joined text; one text; w text; t text; d boolean;
begin
  s := lower(regexp_replace(normalize(coalesce(raw, ''), NFKD),
       '[\u0300-\u036f\u200b-\u200f\u202a-\u202e\u2060\ufeff\u064b-\u0652\u0640]', '', 'g'));
  -- Urdu script
  if s ~ '[\u0600-\u06ff]' then
    t := regexp_replace(translate(s, 'يك', 'یک'), '[^\u0600-\u06ff ]', '', 'g');
    if exists (select 1 from unnest(urdu) u where u = any (regexp_split_to_array(t, ' +'))
               or (length(u) > 4 and strpos(replace(t, ' ', ''), replace(u, ' ', '')) > 0)) then return true; end if;
  end if;
  select array_agg(q) into whole1 from (select regexp_replace(x, '(.)\1+', '\1', 'g') q from unnest(whole) x) a where length(q) > 3;
  select array_agg(q) into parts1 from (select regexp_replace(x, '(.)\1+', '\1', 'g') q from unnest(parts) x) a where length(q) > 4 and q <> 'niger';
  -- once with digits read as look-alike letters, once with digits ignored
  foreach d in array array[false, true] loop
    m := case when d then translate(regexp_replace(s, '[0-9]', ' ', 'g'), $l$!|(@$+€аеорсухікмтнвαοεινκυ$l$, $l$iicasteaeopcyxikmthbaoeivku$l$)
              else translate(s, $l$01!|(34@5$697+82€аеорсухікмтнвαοεινκυ$l$, $l$oiiiceaassggttbzeaeopcyxikmthbaoeivku$l$) end;
    select coalesce(array_agg(x), '{}') into tok from regexp_split_to_table(m, '[^a-z]+') x where x <> '';
    joined := array_to_string(tok, '');
    words := case when cardinality(tok) > 1 and not exists (select 1 from unnest(tok) x where length(x) >= 3)
                  then array[joined] else tok || joined end;
    foreach w in array words loop
      if w = any (whole) or regexp_replace(w, '(.)\1+', '\1', 'g') = any (whole1)
         or regexp_replace(w, '(.)\1+$', '\1') = any (whole) then return true; end if;
    end loop;
    one := regexp_replace(joined, '(.)\1+', '\1', 'g');
    if exists (select 1 from unnest(parts) q where strpos(joined, q) > 0)
       or exists (select 1 from unnest(parts1) q where strpos(one, q) > 0) then return true; end if;
  end loop;
  return false;
end $fn$;
revoke execute on all functions in schema private from public, anon, authenticated;

create or replace function public.set_story_progress(p_player text, p_levels int, p_stars int, p_exam_best int default null)
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  if private.name_is_bad(p_player) then return; end if;
  insert into public.story_progress as sp (user_id, player, levels, stars, exam_best)
  values (uid, btrim(p_player), p_levels, p_stars, p_exam_best)
  on conflict (user_id, player) do update set
    levels = greatest(sp.levels, excluded.levels),
    stars = greatest(sp.stars, excluded.stars),
    exam_best = greatest(sp.exam_best, excluded.exam_best),
    updated_at = now();
end $$;

delete from public.story_progress where private.name_is_bad(player);

drop function public.submit_score(text, text, text, int, int, int);
drop function public.get_leaderboard(text, text, int);
do $$ begin
  if exists (select 1 from public.scores) then raise exception 'public.scores is not empty, look at it before dropping it'; end if;
end $$;
drop table public.scores;
