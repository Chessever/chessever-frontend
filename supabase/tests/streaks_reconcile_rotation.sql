-- Disposable PostgreSQL 15+ database only, never a real project.
--   createdb streaks_rotation_test
--   psql -d streaks_rotation_test -X -v ON_ERROR_STOP=1 -f supabase/tests/streaks_reconcile_rotation.sql
-- Two passes of the old function and two days of the new one must leave the
-- same ledger. Two, because a game moved to its surviving copy gets that copy's
-- details on the next pass. Small stand-ins replace the helpers and the recompute trigger.
\set ON_ERROR_STOP on
set client_min_messages = error;

create table group_broadcasts (id text primary key, name text, time_control text);
create table tours (id text primary key, name text, info jsonb default '{}', group_broadcast_id text);
create table rounds (id text primary key, name text, starts_at timestamptz);
create table games (id text primary key, is_mirror boolean not null default false, status text, game_day date,
  time_start time, last_move_time timestamptz, live_ply_count integer, players jsonb, round_id text, tour_id text);
create table player_streak (fide_id bigint primary key, coverage_checked_at timestamptz);
create table player_streak_run (scope text, step text, started_at timestamptz, finished_at timestamptz, summary jsonb);
create table player_streak_game (id bigint generated always as identity primary key, fide_id bigint, game_id text,
  fingerprint text, game_day date, sort_at timestamptz, color text, result text, status text, player_name text,
  player_rating integer, opponent_fide_id bigint, opponent_name text, opponent_title text, opponent_fed text,
  opponent_rating integer, tour_id text, tour_name text, round_id text, round_name text, round_starts_at timestamptz,
  group_broadcast_id text, group_broadcast_name text, time_control text, live_ply_count integer,
  updated_at timestamptz default now(), unique (fide_id, game_id), unique (fide_id, fingerprint));

create function player_streak_fide(p jsonb) returns bigint language sql immutable as $$ select (p #>> '{}')::bigint $$;
create function player_streak_sort_at(d date, t time, r timestamptz, l timestamptz) returns timestamptz
  language sql immutable as $$ select coalesce((d + t) at time zone 'UTC', r, l, d::timestamp at time zone 'UTC') $$;
create function player_streak_is_online(t text, g text, l text, w text) returns boolean
  language sql immutable as $$ select coalesce(t, '') ~* 'online' $$;
create function test_fingerprint(g games) returns text language sql stable as $$
  select concat_ws('|', g.players->0->>'fideId', g.players->1->>'fideId', g.game_day::text, g.status, coalesce(g.live_ply_count::text, '')) $$;
create function player_streak_candidate_games(p_fide_id bigint, p_since date default null)
returns table (game_id text, fingerprint text, tour_id text, tour_name text, round_id text, round_name text,
  round_starts_at timestamptz, group_broadcast_id text, group_broadcast_name text, time_control text)
language sql stable as $$
  select distinct on (test_fingerprint(g)) g.id, test_fingerprint(g), g.tour_id, t.name, g.round_id, null::text,
    null::timestamptz, null::text, null::text, null::text
  from games g left join tours t on t.id = g.tour_id
  where not g.is_mirror and g.status in ('1-0', '0-1') and g.game_day >= p_since
    and p_fide_id in ((g.players->0->>'fideId')::bigint, (g.players->1->>'fideId')::bigint)
  order by test_fingerprint(g), g.id $$;

insert into tours (id, name) values ('otb', 'City Open'), ('web', 'Online Cup');
insert into games (id, status, game_day, last_move_time, live_ply_count, players, tour_id)
select 'g' || n, case when n % 2 = 0 then '1-0' else '0-1' end, current_date - n % 300, now() - interval '1 day', n,
  jsonb_build_array(jsonb_build_object('fideId', 1000 + n % 40, 'name', 'W' || n % 40, 'rating', 2400),
                    jsonb_build_object('fideId', 2000 + n % 37, 'name', 'B' || n % 37, 'rating', 2300)), 'otb'
from generate_series(1, 6000) n;
insert into player_streak select 1000 + n, now() from generate_series(0, 39) n union all select 2000 + n, now() from generate_series(0, 36) n;
insert into player_streak_game (fide_id, game_id, fingerprint, game_day, sort_at, color, result, status, live_ply_count)
select (g.players->s->>'fideId')::bigint, g.id, test_fingerprint(g), g.game_day, g.game_day, case s when 0 then 'white' else 'black' end,
  case when (s = 0) = (g.status = '1-0') then 'win' else 'loss' end, g.status, g.live_ply_count
from games g, generate_series(0, 1) s order by g.id, s;

-- What production sees: flipped results, moved days, corrected players, draws,
-- online events, future dates, unfinished games, deleted games with and
-- without a surviving copy, and two copies corrected into the same game.
update games set status = case status when '1-0' then '0-1' else '1-0' end where substr(id, 2)::int % 11 = 0;
update games set game_day = game_day - 1 where substr(id, 2)::int % 13 = 0;
update games set players = jsonb_set(players, '{0,fideId}', '9999') where substr(id, 2)::int % 17 = 0;
update games set status = '1/2-1/2' where substr(id, 2)::int % 19 = 0;
update games set tour_id = 'web' where substr(id, 2)::int % 23 = 0;
update games set game_day = current_date + 2 where substr(id, 2)::int % 29 = 0;
update games set last_move_time = now(), status = '1/2-1/2' where substr(id, 2)::int % 31 = 0;
insert into games select 'copy' || id, is_mirror, status, game_day, time_start, last_move_time, live_ply_count, players, round_id, tour_id
  from games where substr(id, 2)::int % 14 = 0;
delete from games where id ~ '^g' and substr(id, 2)::int % 7 = 0;
update games a set players = b.players, status = b.status, game_day = b.game_day, live_ply_count = b.live_ply_count, tour_id = b.tour_id
  from games b where a.id ~ '^g' and substr(a.id, 2)::int % 41 = 0 and b.id = 'g' || (substr(a.id, 2)::int + 1480);

create table ledger_before as select * from player_streak_game;
create view ledger as select fide_id, fingerprint, game_day, sort_at, color, result, status, player_name, player_rating,
  opponent_fide_id, opponent_name, opponent_rating, live_ply_count from player_streak_game;

\ir ../rollbacks/20261222170000_streaks_reconcile_rotation_rollback.sql
select streaks_reconcile_recent(3) as old_pass \gset
select streaks_reconcile_recent(3) as old_pass \gset
create table old_ledger as select * from ledger;
create table old_dirty as select fide_id from player_streak where coverage_checked_at is null;

truncate player_streak_game;
insert into player_streak_game overriding system value select * from ledger_before;
update player_streak set coverage_checked_at = now();
\ir ../migrations/20261222170000_streaks_reconcile_rotation.sql

-- The Worker's two runs an hour must reach all 48 slots, and the function must
-- keep its owner's rights and its own limit.
do $$
begin
  if (select count(distinct floor(extract(epoch from t) / 1800)::bigint % 48)
      from generate_series(timestamptz '2026-12-22 00:07Z', '2026-12-22 23:37Z', '30 minutes') t) <> 48 then
    raise exception 'the half-hourly runs must reach all 48 slots'; end if;
  if not exists (select 1 from pg_proc where proname = 'streaks_reconcile_recent' and prosecdef
      and proconfig @> array['search_path=public', 'statement_timeout=30s']) then
    raise exception 'security definer, search_path and statement_timeout must be set'; end if;
end $$;

-- Swap the clock for a setting so the test can visit all 48 slots.
do $$
declare
  clock constant text := '(floor(extract(epoch FROM now()) / 1800)::bigint % 48)::integer';
  def text := pg_get_functiondef('streaks_reconcile_recent(integer)'::regprocedure);
begin
  if position(clock in def) = 0 then raise exception 'slot expression not found'; end if;
  execute replace(def, clock, 'current_setting(''test.slot'')::integer');
end $$;
create procedure run_slots() language plpgsql as $$
begin
  for s in 0..47 loop
    perform set_config('test.slot', s::text, false);
    perform streaks_reconcile_recent(3);
    commit;
  end loop;
end $$;
call run_slots();
call run_slots();

do $$
declare n bigint;
begin
  select count(*) into n from ((table ledger except all table old_ledger) union all (table old_ledger except all table ledger)) d;
  if n <> 0 then raise exception '% ledger rows differ between the old and the new function', n; end if;
  if not exists (select 1 from old_ledger) or (select count(*) from old_ledger) = (select count(*) from ledger_before) then
    raise exception 'the fixture corrected nothing'; end if;
  if exists (select fide_id from old_dirty except select fide_id from player_streak where coverage_checked_at is null) then
    raise exception 'a corrected player was not queued for coverage'; end if;
end $$;

-- One more day changes nothing.
create table settled as select * from ledger;
call run_slots();
do $$ begin
  if exists ((table ledger except all table settled) union all (table settled except all table ledger)) then
    raise exception 'one more day must change nothing'; end if;
end $$;

-- A recent game is corrected on any run, whatever its slot.
select id as rid, id % 48 as rslot from player_streak_game l
  where game_day = current_date - 1 and exists (select 1 from games g where g.id = l.game_id) order by id limit 1 \gset
update games set status = case status when '1-0' then '0-1' else '1-0' end where id = (select game_id from player_streak_game where id = :rid);
select set_config('test.slot', ((:rslot + 5) % 48)::text, false) \gset
select streaks_reconcile_recent(3) \gset
select (select status from player_streak_game where id = :rid) = (select g.status from games g join player_streak_game l on l.game_id = g.id where l.id = :rid) as recent_ok \gset
\if :recent_ok
\else
  do $$ begin raise exception 'a recent correction must not wait for its slot'; end $$;
\endif
-- Two rows of one slot corrected into the same game keep one row. A game that
-- became a mirror moves to the original.
insert into player_streak values (7001, now()), (7002, now());
insert into games (id, status, game_day, last_move_time, live_ply_count, players, tour_id)
select id, '1-0', current_date - 200, now() - interval '1 day', 40, '[{"fideId": 7001}, {"fideId": 7002}]', 'otb'
from unnest(array['twin1', 'twin2', 'original', 'mirror']) id;
update games set live_ply_count = 50 where id in ('original', 'mirror');
update games set is_mirror = true where id = 'mirror';
insert into player_streak_game (id, fide_id, game_id, fingerprint, game_day, color, result, status) overriding system value values
  (480007, 7001, 'twin1', 'old-1', current_date - 199, 'white', 'win', '1-0'),
  (480055, 7001, 'twin2', 'old-2', current_date - 198, 'white', 'win', '1-0'),
  (480103, 7001, 'mirror', '7001|7002|' || current_date - 200 || '|1-0|50', current_date - 200, 'white', 'win', '1-0');
select set_config('test.slot', '7', false) \gset
select streaks_reconcile_recent(3) \gset
do $$ begin
  if (select array_agg(game_id order by game_id) from player_streak_game where fide_id = 7001) is distinct from array['original', 'twin1'] then
    raise exception 'expected one twin and the original, got %', (select array_agg(game_id order by game_id) from player_streak_game where fide_id = 7001); end if;
end $$;
\echo streaks_reconcile_rotation: ok
