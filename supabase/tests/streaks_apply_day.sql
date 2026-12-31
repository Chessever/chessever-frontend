-- Disposable PostgreSQL 15+ database only, never a real project.
--   createdb streaks_apply_day_test
--   psql -d streaks_apply_day_test -X -v ON_ERROR_STOP=1 -f supabase/tests/streaks_apply_day.sql
-- 29 December 2026: the hourly runs recorded nothing for two days, and the
-- window moved on. Whatever interrupts it, every day must end up complete.
\set ON_ERROR_STOP on
set client_min_messages = error;
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role; end if;
end $$;

create table group_broadcasts (id text primary key, name text, time_control text);
create table tours (id text primary key, name text, info jsonb default '{}', group_broadcast_id text);
create table rounds (id text primary key, name text, starts_at timestamptz);
create table games (id text primary key, is_mirror boolean not null default false, status text, game_day date,
  time_start time, last_move_time timestamptz, live_ply_count integer, players jsonb, player_fide_ids bigint[], round_id text, tour_id text);
create table player_streak (fide_id bigint primary key, seeded_at timestamptz default now(),
  anchor_loss_game_id text, anchor_loss_game_day date, anchor_loss_sort_at timestamptz);
create table player_streak_run (scope text, step text, started_at timestamptz, finished_at timestamptz, summary jsonb);
create table player_streak_maintenance (singleton boolean primary key default true);
insert into player_streak_maintenance values (true);
create table player_streak_game (id bigint generated always as identity primary key, fide_id bigint, game_id text,
  fingerprint text, game_day date, sort_at timestamptz, color text, result text, status text, player_name text,
  player_rating integer, opponent_fide_id bigint, opponent_name text, opponent_title text, opponent_fed text,
  opponent_rating integer, tour_id text, tour_name text, round_id text, round_name text, round_starts_at timestamptz,
  group_broadcast_id text, group_broadcast_name text, time_control text, time_start time, last_move_time timestamptz,
  live_ply_count integer, seeded boolean, unique (fide_id, game_id), unique (fide_id, fingerprint));
create function player_streak_fide(p jsonb) returns bigint language sql immutable as $$ select (p #>> '{}')::bigint $$;
create function player_streak_sort_at(d date, t time, r timestamptz, l timestamptz) returns timestamptz
  language sql immutable as $$ select coalesce((d + t) at time zone 'UTC', r, l, d::timestamp at time zone 'UTC') $$;
create function player_streak_is_online(t text, g text, l text, w text) returns boolean
  language sql immutable as $$ select coalesce(t, '') ~* 'online' $$;
-- As the real trigger: the newest loss becomes the anchor.
create function anchor() returns trigger language plpgsql as $$ begin
  update player_streak p set (anchor_loss_game_id, anchor_loss_game_day, anchor_loss_sort_at) =
    (select game_id, game_day, sort_at from player_streak_game l where l.fide_id = new.fide_id and result = 'loss'
     order by game_day desc, sort_at desc, game_id desc limit 1)
  where p.fide_id = new.fide_id;
  return new; end $$;
create trigger anchor after insert on player_streak_game for each row execute function anchor();

insert into tours (id, name) values ('otb', 'City Open'), ('web', 'Online Cup');
insert into player_streak (fide_id) select n from generate_series(1, 20) n;
-- Seven days, 40 games a day over eight hours. Player 21 is not tracked.
insert into games (id, status, game_day, time_start, last_move_time, live_ply_count, players, player_fide_ids, tour_id)
select 'g' || lpad(n::text, 4, '0'), case when n % 3 = 0 then '0-1' else '1-0' end, current_date - 7 + n / 40, make_time(8 + n % 8, n % 60, 0),
  now() - interval '1 day', n, jsonb_build_array(jsonb_build_object('fideId', w, 'name', 'W', 'rating', '2400'), jsonb_build_object('fideId', b, 'name', 'B')),
  array[w, b], case when n % 11 = 0 then 'web' else 'otb' end
from generate_series(0, 279) n, lateral (select 1 + n % 10 as w, 11 + n % 11 as b) p;
-- What is not to be recorded: a draw, a game still going on, a mirror, a rebroadcast copy.
insert into games select 'draw', false, '1/2-1/2', game_day, time_start, last_move_time, 900, players, player_fide_ids, round_id, tour_id from games where id = 'g0041';
insert into games select 'live', false, '1-0', game_day, time_start, now(), 901, players, player_fide_ids, round_id, tour_id from games where id = 'g0041';
insert into games select 'mirror', true, '1-0', game_day, time_start, last_move_time, 902, players, player_fide_ids, round_id, tour_id from games where id = 'g0041';
insert into games select 'zcopy', false, status, game_day, time_start, last_move_time, live_ply_count, players, player_fide_ids, round_id, tour_id from games where id = 'g0041';

create view expected as select p.fide_id, g.id game_id, case when (p.n = 1) = (g.status = '1-0') then 'win' else 'loss' end result
  from games g cross join lateral unnest(g.player_fide_ids) with ordinality p(fide_id, n)
  where g.tour_id = 'otb' and g.id ~ '^g' and p.fide_id <= 20;

\ir ../migrations/20261231120000_streaks_apply_day.sql
update player_streak_maintenance set apply_from = current_date - 7;

do $$
declare r jsonb; calls int := 0; n bigint;
begin
  -- Interrupted within the first day: the position stays, the next run goes on there.
  r := streaks_apply_day(null, 10, 2);
  if (r->>'day')::date <> current_date - 7 or (r->>'inserted')::int <> 10 or r->>'next' is not null then raise exception 'first call: %', r; end if;
  if (select apply_from from player_streak_maintenance) <> current_date - 7 then raise exception 'an unfinished day must stay'; end if;
  r := streaks_apply_day(null, 10, 2);
  if (r->>'day')::date <> current_date - 7 or (r->>'inserted')::int <> 10 then raise exception 'second call: %', r; end if;

  loop
    calls := calls + 1;
    r := streaks_apply_day(coalesce((r->>'next')::date, (r->>'day')::date), 10, 2);
    exit when (r->>'remaining')::int = 0 and r->>'next' is null;
    if calls > 100 then raise exception 'never done: %', r; end if;
  end loop;
  if (r->>'day')::date <> current_date then raise exception 'must end today: %', r; end if;

  select count(*) into n from ((select * from expected except select fide_id, game_id, result from player_streak_game)
    union all (select fide_id, game_id, result from player_streak_game except select * from expected)) d;
  if n <> 0 or not exists (select 1 from player_streak_game) then raise exception '% rows differ from the games', n; end if;

  -- The last two days are always looked at again: a late result still gets in.
  if (select apply_from from player_streak_maintenance) <> current_date - 2 then raise exception 'position: %', (select apply_from from player_streak_maintenance); end if;
  insert into player_streak (fide_id) values (22);
  insert into games select 'late', false, '1-0', current_date - 2, '23:00', now() - interval '1 hour', 30,
    jsonb_set(players, '{0,fideId}', '22'), array[22, 21], round_id, tour_id from games where id = 'g0041';
  r := streaks_apply_day(null, 10, 2);
  if (r->>'day')::date <> current_date - 2 or (r->>'inserted')::int <> 1 or (r->>'next')::date <> current_date - 1 then raise exception 'late result: %', r; end if;

  if has_function_privilege('anon', 'streaks_apply_day(date,integer,integer)', 'execute')
    or not has_function_privilege('service_role', 'streaks_apply_day(date,integer,integer)', 'execute') then raise exception 'only the service role may call it'; end if;
end $$;

\ir ../rollbacks/20261231120000_streaks_apply_day_rollback.sql
select 'streaks_apply_day: ok' as result;
