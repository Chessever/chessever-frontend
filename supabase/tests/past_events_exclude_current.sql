-- Disposable PostgreSQL 15+ database only; creates the tables from scratch.
--   createdb past_events_test
--   psql -d past_events_test -X -v ON_ERROR_STOP=1 -f supabase/tests/past_events_exclude_current.sql
\set ON_ERROR_STOP on
set client_min_messages = warning;

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema admin_portal;

create table public.group_broadcasts (
  id text primary key, created_at timestamptz default now(), name text, search text[],
  max_avg_elo smallint, date_start timestamptz, date_end timestamptz,
  time_control text, date_closest_round timestamptz);
create table public.tours (
  id text primary key, name text, slug text, info jsonb, created_at timestamptz default now(),
  url text, tier integer, dates timestamptz[], image text, players jsonb, search text[],
  group_broadcast_id text references public.group_broadcasts(id), avg_elo smallint,
  is_mirror boolean not null default false);
create table public.rounds (
  id text primary key, slug text, tour_id text references public.tours(id), tour_slug text,
  name text, created_at timestamptz default now(), starts_at timestamptz, url text, pairings jsonb);
create table public.games (
  id text primary key, round_id text, round_slug text, tour_id text, tour_slug text, name text,
  fen text, players jsonb, last_move text, think_time integer, status text, pgn text, search text[],
  lichess_id text, player_white text, player_black text, date_start date, time_start time,
  board_nr smallint, last_move_time timestamptz, last_clock_white real, last_clock_black real,
  eco text, opening_name text, player_fide_ids bigint[], player_feds text[], player_max_rating integer,
  game_day date, live_ply_count integer, live_observed_at timestamptz, report_game_classification jsonb,
  is_mirror boolean not null default false);
create table public.settings (
  id bigint primary key, created_at timestamptz default now(), live_group_broadcast_ids text[],
  live_tour_ids text[], live_round_ids text[]);
create table admin_portal.broadcast_event_pins (event_id text primary key, pinned_at timestamptz);
insert into public.settings(id, live_group_broadcast_ids) values (1, '{}');

\ir ../migrations/20261216180000_for_you_live_round_selection.sql
\ir ../migrations/20261217160000_live_between_match_games.sql
\ir ../migrations/20261222100000_current_events_match_schedule.sql
\ir ../rollbacks/20261222130000_past_events_exclude_current_rollback.sql
-- As on production: anon may read the pins table through the view, but has no
-- USAGE on its schema.
grant usage on schema public to anon, authenticated;
grant select on all tables in schema public, admin_portal to anon, authenticated;

create temp table shape as
select c.relowner, c.relacl, c.reloptions,
  (select array_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod) order by a.attnum)
   from pg_attribute a where a.attrelid = c.oid and a.attnum > 0) as cols
from pg_class c where c.oid = 'public.group_broadcasts_past'::regclass;

create function pg_temp.z(t timestamptz) returns text language sql stable as
  $$ select to_char(t at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') $$;

-- One tour and one round per event.
create function pg_temp.event(p_id text, p_end interval, p_round interval, p_schedule jsonb default null, p_moved interval default null, p_next interval default null)
returns void language plpgsql as $$
begin
  insert into public.group_broadcasts(id, name, date_start, date_end) values (p_id, p_id, now() - interval '40 days', now() + p_end);
  insert into public.tours(id, name, slug, info, group_broadcast_id)
    values ('t-' || p_id, p_id, 's', case when p_schedule is null then '{}'::jsonb else jsonb_build_object('matchSchedule', p_schedule) end, p_id);
  if p_round is not null then
    insert into public.rounds(id, slug, tour_id, starts_at) values ('r-' || p_id, 'r', 't-' || p_id, now() + p_round);
  end if;
  if p_next is not null then
    insert into public.rounds(id, slug, tour_id, starts_at) values ('n-' || p_id, 'n', 't-' || p_id, now() + p_next);
  end if;
  insert into public.games(id, round_id, tour_id, status, last_move, last_move_time, player_white, player_black, players)
    values ('g-' || p_id, 'r-' || p_id, 't-' || p_id, '1-0', 'e4', now() + p_moved, 'White', 'Black',
      '[{"name":"White","rating":2700},{"name":"Black","rating":2700}]');
end $$;

select pg_temp.event('scc', '47 days', '-6 days',
  jsonb_build_array(jsonb_build_object('startsAt', pg_temp.z(now() - interval '20 hours'), 'roundId', 'r-scc')), '-20 hours', '45 days');
select pg_temp.event('late-finish', '-1 day', '-25 hours', null, '-20 hours');
select pg_temp.event('match-soon', '47 days', '-10 days',
  jsonb_build_array(jsonb_build_object('startsAt', pg_temp.z(now() + interval '2 days'))), '-9 days');
select pg_temp.event('round-tomorrow', '3 days', '1 day');
select pg_temp.event('finished', '-6 days', '-6 days', null, '-6 days');
select pg_temp.event('touched-again', '-6 days', '-6 days', null, '-1 hour');
select pg_temp.event('between-stages', '40 days', '-6 days', null, '-5 days', '30 days');
select pg_temp.event('undated-ended', '-2 days', null, null, '-9 days');
select pg_temp.event('undated-long-ago', '-9 days', null, null, '-9 days');

-- Bad matchSchedule values of every kind, one event each, all long finished
-- and in reach of every reader (dates around now for the Home functions).
create temp table bad(n serial, v jsonb);
insert into bad(v) values
  ('null'), ('"text"'), ('""'), ('5'), ('true'), ('{}'), ('{"startsAt":"2026-12-22T00:00:00Z"}'),
  ('[]'), ('[null]'), ('["text"]'), ('[1, true, [], [[]], {}]'),
  ('[{"startsAt":null}]'), ('[{"startsAt":""}]'), ('[{"startsAt":12345678901234567890}]'),
  ('[{"startsAt":{"a":1}}]'), ('[{"startsAt":["x"]}]'), ('[{"startsAt":false}]'),
  ('[{"startsAt":"garbage"}]'), ('[{"startsAt":"2026-13-45T99:99:99Z"}]'), ('[{"startsAt":"2026-02-30T10:00:00Z"}]'),
  ('[{"startsAt":"0000-00-00T00:00:00Z"}]'), ('[{"startsAt":"9999-12-31T23:59:59Z"}]'), ('[{"startsAt":"2026-12-22T10:00:00+99:99"}]'),
  ('[{"startsAt":"infinity"}]'), ('[{"startsAt":"now"}]'), ('[{"startsAt":"2026-12-22T10:00:00Z; drop table games"}]'),
  ('[{"roundId":{"x":1},"startsAt":"24:00"}]'), ('[{"other":1}]');
insert into bad(v) select jsonb_build_array(jsonb_build_object('startsAt', repeat('9', 100000)));
select count(pg_temp.event('bad-' || n, '-6 days', '-6 days', v, '-6 days')) from bad;
-- info itself of the wrong type, or missing.
select pg_temp.event('info-' || k, '-6 days', '-6 days', null, '-6 days') from generate_series(1, 4) k;
update public.tours set info = null where id = 't-info-1';
update public.tours set info = '[]' where id = 't-info-2';
update public.tours set info = '"x"' where id = 't-info-3';
update public.tours set info = 'null' where id = 't-info-4';
-- The Home functions only parse schedules of events running now.
update public.group_broadcasts set date_end = now() + interval '1 day' where id ~ '^(bad|info)-';

create function pg_temp.ids(p_view text) returns text[] language plpgsql as $$
declare v text[]; begin
  execute format('select coalesce(array_agg(id order by id), ''{}'') from public.%I where id !~ ''^(bad|info)-'' ', p_view) into v;
  return v;
end $$;

create temp table past_before as select id from public.group_broadcasts_past;
do $$ begin
  assert (select array_agg(id order by id) from past_before join public.group_broadcasts_current using (id))
    = array['late-finish', 'match-soon', 'scc', 'undated-ended'], 'the old view shows the reported overlap';
end $$;

\ir ../migrations/20261222130000_past_events_exclude_current.sql

create function pg_temp.check_all() returns void language plpgsql as $$
declare n integer;
begin
  assert not exists (select 1 from public.group_broadcasts_past join public.group_broadcasts_current using (id)), 'no event is in both views';
  assert pg_temp.ids('group_broadcasts_current') = array['late-finish', 'match-soon', 'round-tomorrow', 'scc', 'undated-ended'],
    'current: ' || pg_temp.ids('group_broadcasts_current')::text;
  assert pg_temp.ids('group_broadcasts_past') = array['between-stages', 'finished', 'touched-again', 'undated-long-ago'],
    'past: ' || pg_temp.ids('group_broadcasts_past')::text;
  assert not exists (select 1 from past_before b where not exists (select 1 from public.group_broadcasts_past p where p.id = b.id)
    and not exists (select 1 from public.group_broadcasts_current c where c.id = b.id)), 'nothing falls out of both lists';
  -- A malformed schedule breaks nothing and makes nothing current.
  select count(*) into n from public.group_broadcasts_past where id ~ '^(bad|info)-';
  assert n = (select count(*) + 4 from bad), 'bad schedules stay past: ' || n;
  assert exists (select 1 from public.get_for_you_group_broadcasts(100) where id = 'scc'), 'Home still lists the match event';
  assert not exists (select 1 from public.get_for_you_group_broadcasts(100) where id ~ '^(bad|info)-'), 'Home ignores bad schedules';
  perform * from public.live_between_games_group_broadcast_ids();
  perform * from public.get_for_you_top_games(array(select id from public.group_broadcasts), 4);
end $$;
select pg_temp.check_all();
-- The same with other plans: no sequential scans, then no index scans.
set enable_seqscan = off;
select pg_temp.check_all();
reset enable_seqscan;
create index idx_tours_match_schedule on public.tours (group_broadcast_id)
  where jsonb_typeof(info->'matchSchedule') = 'array';
set enable_seqscan = off;
select pg_temp.check_all();
reset enable_seqscan;
set enable_indexscan = off; set enable_bitmapscan = off; set enable_hashjoin = off;
select pg_temp.check_all();
reset enable_indexscan; reset enable_bitmapscan; reset enable_hashjoin;

do $$ begin
  assert (select (c.relowner, c.relacl, c.reloptions) is not distinct from (s.relowner, s.relacl, s.reloptions)
            and s.cols = (select array_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod) order by a.attnum)
                          from pg_attribute a where a.attrelid = c.oid and a.attnum > 0)
          from pg_class c, shape s where c.oid = 'public.group_broadcasts_past'::regclass),
    'columns, owner, grants and security_invoker unchanged';
end $$;
set role anon;
do $$ begin
  assert (select count(*) from public.group_broadcasts_past where id = 'scc') = 0, 'anon reads the new answer';
  assert (select count(*) from public.group_broadcasts_past where id = 'finished') = 1, 'anon still reads Past';
end $$;
reset role;

\ir ../rollbacks/20261222130000_past_events_exclude_current_rollback.sql
do $$ begin
  assert not exists (select 1 from past_before b full join public.group_broadcasts_past p using (id) where b.id is null or p.id is null), 'rollback is exact';
end $$;

select 'past_events_exclude_current tests passed' as result;
