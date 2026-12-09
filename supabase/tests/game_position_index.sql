-- LOCAL FIXTURE ONLY: run in an empty disposable PostgreSQL database, e.g.
--   psql -v ON_ERROR_STOP=1 -h /tmp -p 54330 -U postgres -d postgres \
--     -f supabase/tests/game_position_index.sql
-- Never run against a Supabase project.
--
-- The first part builds stand-ins for what the migration reads (roles,
-- games, rounds, tours, group_broadcasts, the vault / pg_net / pg_cron
-- entry points) and applies the migrations twice; it is kept, so the same
-- database can be used for timing afterwards. Every test below runs on
-- temporary data inside begin ... rollback and raises on the first failure.
\set ON_ERROR_STOP 1
set client_encoding = 'UTF8';
set client_min_messages = warning;

-- Roles are cluster-wide; tolerate a scratch cluster that already has them.
do $$ begin create role anon; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated; exception when duplicate_object then null; end $$;
do $$ begin create role service_role bypassrls; exception when duplicate_object then null; end $$;

create schema if not exists extensions;
create schema if not exists net;
create schema if not exists cron;
grant usage on schema public, extensions to anon, authenticated, service_role;
-- What Supabase's default privileges do to every new table and function;
-- the migration must undo it where only the service role may act.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;

-- pg_net and pg_cron entry points, recording instead of acting.
create table if not exists net.calls (
  id bigserial primary key,
  url text,
  body jsonb,
  headers jsonb,
  timeout_milliseconds integer
);
create or replace function net.http_post(
  url text,
  body jsonb default '{}'::jsonb,
  params jsonb default '{}'::jsonb,
  headers jsonb default '{}'::jsonb,
  timeout_milliseconds integer default 5000
) returns bigint language sql as $$
  insert into net.calls (url, body, headers, timeout_milliseconds)
  values (url, body, headers, timeout_milliseconds)
  returning id;
$$;
create table if not exists cron.job (
  jobid bigserial primary key,
  jobname text unique,
  schedule text,
  command text,
  active boolean not null default true
);
create or replace function cron.schedule(job_name text, schedule text, command text)
returns bigint language sql as $$
  insert into cron.job as j (jobname, schedule, command)
  values (job_name, schedule, command)
  on conflict (jobname) do update
    set schedule = excluded.schedule, command = excluded.command
  returning j.jobid;
$$;
create table if not exists public.vault_stand_in (name text primary key, secret text);
revoke all on table public.vault_stand_in from anon, authenticated;
create or replace function public.get_vault_secret(secret_name text)
returns text language sql security definer set search_path = '' as $$
  select v.secret from public.vault_stand_in v where v.name = secret_name;
$$;

-- Production's own definitions (pg_get_functiondef, 2026-12-08).
create or replace function public.games_player_max_rating(players jsonb)
returns integer language sql immutable set search_path to 'public', 'pg_temp' as $function$
  SELECT COALESCE(
    MAX((p->>'rating')::int)
      FILTER (WHERE (p->>'rating') ~ '^[0-9]+$'
                AND COALESCE(p->>'mirror', '') <> 'true'),
    0
  )
  FROM jsonb_array_elements(COALESCE(players, '[]'::jsonb)) p;
$function$;
create or replace function public.games_player_fide_ids(players jsonb)
returns bigint[] language sql immutable set search_path to 'public', 'pg_temp' as $function$
  SELECT COALESCE(
    array_agg(DISTINCT (p->>'fideId')::bigint)
      FILTER (WHERE (p->>'fideId') ~ '^[0-9]+$'
                AND COALESCE(p->>'mirror', '') <> 'true'),
    ARRAY[]::bigint[]
  )
  FROM jsonb_array_elements(COALESCE(players, '[]'::jsonb)) p;
$function$;
create or replace function public.games_player_feds(players jsonb)
returns text[] language sql immutable set search_path to 'public', 'pg_temp' as $function$
  SELECT COALESCE(
    array_agg(DISTINCT upper(p->>'fed'))
      FILTER (WHERE p ? 'fed' AND p->>'fed' <> ''
                AND COALESCE(p->>'mirror', '') <> 'true'),
    ARRAY[]::text[]
  )
  FROM jsonb_array_elements(COALESCE(players, '[]'::jsonb)) p;
$function$;
create or replace function public.smart_event_average_rating(players jsonb)
returns integer language sql immutable parallel safe set search_path to '' as $function$
  select case when coalesce(players->0->>'mirror', '') = 'true'
                or coalesce(players->1->>'mirror', '') = 'true'
    then 0
    when jsonb_typeof(players->0->'rating') = 'number'
                   and jsonb_typeof(players->1->'rating') = 'number'
    then case when trunc((players->0->>'rating')::numeric) > 0
                    and trunc((players->1->>'rating')::numeric) > 0
      then floor((trunc((players->0->>'rating')::numeric)
                + trunc((players->1->>'rating')::numeric)) / 2)::integer
      else 0 end
    else 0 end;
$function$;

create table if not exists public.group_broadcasts (
  id text primary key,
  name text,
  max_avg_elo integer,
  time_control text,
  date_start date,
  date_end date
);
create table if not exists public.tours (
  id text primary key,
  name text,
  avg_elo integer,
  info jsonb,
  group_broadcast_id text
    constraint tours_group_broadcast_id_fkey references public.group_broadcasts (id)
);
create table if not exists public.rounds (
  id text primary key,
  tour_id text,
  name text,
  starts_at timestamptz
);
-- public.games with production's column types and order (2026-12-08).
create table if not exists public.games (
  id text primary key,
  round_id text not null
    constraint games_round_id_fkey references public.rounds (id) on delete cascade,
  round_slug text not null,
  tour_id text not null
    constraint games_tour_id_fkey references public.tours (id) on delete cascade,
  tour_slug text not null,
  name text,
  fen text,
  players jsonb,
  last_move text,
  think_time integer,
  status text,
  pgn text,
  search text[],
  lichess_id text unique,
  player_white text,
  player_black text,
  date_start date,
  time_start time,
  board_nr smallint,
  last_move_time timestamptz,
  last_clock_white real,
  last_clock_black real,
  eco text,
  opening_name text,
  player_fide_ids bigint[] generated always as (public.games_player_fide_ids(players)) stored,
  player_feds text[] generated always as (public.games_player_feds(players)) stored,
  player_max_rating integer generated always as (public.games_player_max_rating(players)) stored,
  game_day date,
  live_ply_count integer not null default 0,
  live_observed_at timestamptz,
  report_game_classification jsonb,
  is_mirror boolean not null default false
);
-- The production indexes the new functions lean on.
create index if not exists idx_games_eco_game_day_last_move on public.games
  (eco, game_day desc nulls last, last_move_time desc nulls last,
   player_max_rating desc nulls last, id)
  where eco is not null and game_day is not null;
create index if not exists idx_games_game_day_last_move on public.games
  (game_day desc nulls last, last_move_time desc nulls last)
  where game_day is not null;
create index if not exists idx_games_last_move_time_not_null on public.games
  (last_move_time desc) where last_move_time is not null;

alter table public.games enable row level security;
alter table public.rounds enable row level security;
do $$
begin
  if not exists (select 1 from pg_policies where tablename = 'games' and policyname = 'read') then
    create policy read on public.games for select using (true);
  end if;
  if not exists (select 1 from pg_policies where tablename = 'rounds' and policyname = 'read') then
    create policy read on public.rounds for select using (true);
  end if;
end;
$$;

-- get_current_smart_event_day as production has it (pg_get_functiondef,
-- 2026-12-08): the reference repertoire_newest_day is compared against.
CREATE OR REPLACE FUNCTION public.get_current_smart_event_day(p_before date DEFAULT NULL::date, p_min_rating integer DEFAULT NULL::integer, p_max_rating integer DEFAULT NULL::integer, p_eco_codes text[] DEFAULT NULL::text[], p_time_controls text[] DEFAULT NULL::text[], p_live_only boolean DEFAULT false, p_completed_only boolean DEFAULT false, p_search text DEFAULT NULL::text, p_results text[] DEFAULT NULL::text[], p_min_year integer DEFAULT NULL::integer, p_max_year integer DEFAULT NULL::integer, p_online boolean DEFAULT NULL::boolean)
 RETURNS date
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  predicates text := 'g.game_day is not null
    and g.game_day <= (now() at time zone ''UTC'')::date
    and exists (select 1 from public.rounds r where r.id = g.round_id
      and (r.starts_at is null or r.starts_at <= now()))
    and not g.is_mirror';
  query_text text;
  result_day date;
begin
  -- Build only the selected predicates. EXECUTE prevents a generic prepared
  -- plan for All Games from being reused for a rare ECO+rating+format query.
  -- Every user value is bound through USING, never concatenated into SQL.
  if p_before is not null then
    predicates := predicates || ' and g.game_day < $1';
  end if;
  if p_min_rating is not null then
    predicates := predicates || ' and g.player_max_rating >= $2
      and public.smart_event_average_rating(g.players) >= $2';
  end if;
  if p_max_rating is not null then
    predicates := predicates || ' and public.smart_event_average_rating(g.players) > 0
      and public.smart_event_average_rating(g.players) <= $3';
  end if;
  if coalesce(cardinality(p_time_controls), 0) > 0 then
    predicates := predicates || ' and exists (
      select 1 from public.tours t
      join public.group_broadcasts b on b.id = t.group_broadcast_id
      where t.id = g.tour_id and lower(btrim(b.time_control)) = any($5))';
  end if;
  if p_live_only and not p_completed_only then
    predicates := predicates || ' and g.status in (''*'', ''ongoing'', ''live'')
      and g.last_move is not null and g.last_move_time >= now() - interval ''8 hours''
      and g.last_clock_white > 0 and g.last_clock_black > 0';
  elsif p_completed_only and not p_live_only then
    predicates := predicates || ' and g.status is not null
      and g.status not in (''*'', ''ongoing'', ''live'')';
  end if;
  if nullif(btrim(p_search), '') is not null then
    predicates := predicates || ' and (
      g.name ilike ''%'' || $8 || ''%'' or g.player_white ilike ''%'' || $8 || ''%''
      or g.player_black ilike ''%'' || $8 || ''%'' or g.eco ilike ''%'' || $8 || ''%''
      or g.opening_name ilike ''%'' || $8 || ''%'')';
  end if;
  if p_results is not null then
    predicates := predicates || ' and g.status = any($9)';
  end if;
  if p_min_year is not null then
    predicates := predicates || ' and g.game_day >= make_date($10, 1, 1)';
  end if;
  if p_max_year is not null then
    predicates := predicates || ' and g.game_day < make_date($11 + 1, 1, 1)';
  end if;
  if p_online is true then
    predicates := predicates || ' and g.lichess_id is not null';
  elsif p_online is false then
    predicates := predicates || ' and g.lichess_id is null';
  end if;

  if coalesce(cardinality(p_eco_codes), 0) > 1 then
    -- One ordered LIMIT per exact ECO lets an irregular family use the same
    -- index as a single code, without sorting the entire family's history.
    query_text := 'select max(hit.game_day) from unnest($4) code(eco)
      cross join lateral (
        select g.game_day from public.games g
        where g.eco = code.eco and ' || predicates ||
        ' order by g.game_day desc nulls last limit 1
      ) hit';
  else
    if cardinality(p_eco_codes) = 1 then
      predicates := predicates || ' and g.eco = ($4)[1]';
    end if;
    query_text := 'select g.game_day from public.games g where ' || predicates ||
      ' order by g.game_day desc nulls last limit 1';
  end if;
  execute query_text into result_day using
    p_before, p_min_rating, p_max_rating, p_eco_codes, p_time_controls,
    p_live_only, p_completed_only, btrim(p_search), p_results,
    p_min_year, p_max_year, p_online;
  return result_day;
end;
$function$;


-- Each migration twice: every one must be safe to run again.
\ir ../migrations/20261208120000_game_position_index.sql
\ir ../migrations/20261208120000_game_position_index.sql
\ir ../migrations/20261208120100_game_position_index_cron.sql
\ir ../migrations/20261208120100_game_position_index_cron.sql
\ir ../migrations/20261208120200_repertoire_read_functions.sql
\ir ../migrations/20261208120200_repertoire_read_functions.sql

-- Run again over themselves, the migrations take no lock that would wait on
-- the indexer's writes or on autovacuum: SET STORAGE, ENABLE ROW LEVEL
-- SECURITY and CREATE INDEX IF NOT EXISTS lock even when there is nothing to
-- do, so the file runs them only when needed. A second connection (dblink)
-- holds ROW EXCLUSIVE and SHARE UPDATE EXCLUSIVE on all three tables; the
-- migrations set lock_timeout to 5 s, so a re-run that needed more would
-- fail here instead of queueing every writer behind it.
select exists (select 1 from pg_available_extensions where name = 'dblink') as have_dblink \gset
\if :have_dblink
create extension if not exists dblink with schema extensions;
do $$
begin
  perform extensions.dblink_connect('lock_holder', format(
    'host=%s port=%s dbname=%s user=%s',
    split_part(current_setting('unix_socket_directories'), ',', 1),
    current_setting('port'), current_database(), current_user));
  perform extensions.dblink_exec('lock_holder', 'begin');
  perform extensions.dblink_exec('lock_holder',
    'lock table public.game_position_index, public.game_position_index_days, '
    'public.game_position_index_runs in share update exclusive mode');
  perform extensions.dblink_exec('lock_holder',
    'lock table public.game_position_index, public.game_position_index_days, '
    'public.game_position_index_runs in row exclusive mode');
end;
$$;
\ir ../migrations/20261208120000_game_position_index.sql
\ir ../migrations/20261208120100_game_position_index_cron.sql
\ir ../migrations/20261208120200_repertoire_read_functions.sql
-- The holder is real: what the file used to run unconditionally waits.
do $$
begin
  set local lock_timeout = '200ms';
  begin
    alter table public.game_position_index alter column live_keys set storage main;
    raise exception 'SET STORAGE should have waited for the lock holder';
  exception when lock_not_available then null;
  end;
  begin
    alter table public.game_position_index_days enable row level security;
    raise exception 'ENABLE ROW LEVEL SECURITY should have waited for the lock holder';
  exception when lock_not_available then null;
  end;
end;
$$;
do $$
begin
  perform extensions.dblink_exec('lock_holder', 'rollback');
  perform extensions.dblink_disconnect('lock_holder');
end;
$$;
\else
\echo 'dblink is not available: the lock-free re-run is not checked'
\endif

-- The read functions' off switch (20261208120200's header), and back on.
-- Switched off, both answer 42883 naming themselves, which the app reads as
-- "no such function"; grants and the comment stay; the file switches them
-- back on.
create or replace function public.repertoire_games(
  p_position_keys text[] default null, p_eco_codes text[] default null,
  p_day_from date default null, p_day_to date default null,
  p_unindexed_eco_codes text[] default null)
returns setof public.games language plpgsql stable set search_path = ''
as $off$ begin
  raise exception 'function public.repertoire_games is switched off'
    using errcode = '42883';
end $off$;
create or replace function public.repertoire_newest_day(
  p_before date default null, p_min_rating integer default null,
  p_max_rating integer default null, p_eco_codes text[] default null,
  p_time_controls text[] default null, p_live_only boolean default false,
  p_completed_only boolean default false, p_search text default null,
  p_results text[] default null, p_min_year integer default null,
  p_max_year integer default null, p_online boolean default null,
  p_position_keys text[] default null,
  p_unindexed_eco_codes text[] default null)
returns date language plpgsql stable set search_path = ''
as $off$ begin
  raise exception 'function public.repertoire_newest_day is switched off'
    using errcode = '42883';
end $off$;
notify pgrst, 'reload schema';
begin;
set local role anon;
do $$
declare
  msg text;
begin
  begin
    perform * from public.repertoire_games(array['k'], array['B00'], current_date, current_date, array['B00']);
    raise exception 'switched off, repertoire_games still answers';
  exception when undefined_function then
    get stacked diagnostics msg = message_text;
    assert msg like '%repertoire_games%', 'the message names the function: ' || msg;
  end;
  begin
    perform public.repertoire_newest_day(p_position_keys => array['k']);
    raise exception 'switched off, repertoire_newest_day still answers';
  exception when undefined_function then
    get stacked diagnostics msg = message_text;
    assert msg like '%repertoire_newest_day%', 'the message names the function: ' || msg;
  end;
end;
$$;
rollback;
do $$
begin
  assert has_function_privilege('anon', 'public.repertoire_games(text[],text[],date,date,text[])', 'execute')
     and has_function_privilege('authenticated', 'public.repertoire_newest_day(date,integer,integer,text[],text[],boolean,boolean,text,text[],integer,integer,boolean,text[],text[])', 'execute'),
    'switched off, the grants stay';
  assert obj_description('public.repertoire_games(text[],text[],date,date,text[])'::regprocedure, 'pg_proc')
    like 'Games of [p_day_from, p_day_to]%', 'and the comment';
end;
$$;
\ir ../migrations/20261208120200_repertoire_read_functions.sql
begin;
set local role anon;
do $$
begin
  assert (select p.prosrc not like '%switched off%' and p.prosrc like '%game_position_index%'
          from pg_proc p
          where p.oid = 'public.repertoire_games(text[],text[],date,date,text[])'::regprocedure),
    'back on: the real body';
  perform * from public.repertoire_games(array['k'], array['B00'], current_date, current_date, array['B00']);
  perform public.repertoire_newest_day(p_position_keys => array['k']);
end;
$$;
rollback;
do $$
begin
  assert has_function_privilege('anon', 'public.repertoire_newest_day(date,integer,integer,text[],text[],boolean,boolean,text,text[],integer,integer,boolean,text[],text[])', 'execute'),
    'back on, the grants stay';
end;
$$;

begin;

-- ---------------------------------------------------------------------------
-- 1. Hash parity. The same pairs as HASH_VECTORS in
--    supabase/functions/index-game-positions/positions.ts. And the helpers.
-- ---------------------------------------------------------------------------
do $$
declare
  v record;
begin
  for v in
    select * from (values
      ('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -', '413566257955888381'),
      ('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -', '2100942381045888902'),
      ('rnbqkbnr/1pp1pppp/p7/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6', '5454139620383097739'),
      ('rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq -', '-4604567292070430030'),
      ('bqrnkrnb/pppppppp/8/8/8/8/PPPPPPPP/BQRNKRNB w KQkq -', '234822417399375098'),
      ('8/8/8/8/8/5k2/8/5K1Q b - -', '8429990074499830657'),
      ('', '-2039914840885289964'),
      ('Größe ♞ key', '-4232330120796947868')
    ) as t(key, expected)
  loop
    if public.repertoire_position_key_hash(v.key)::text is distinct from v.expected then
      raise exception 'hash of "%" is %, expected %',
        v.key, public.repertoire_position_key_hash(v.key), v.expected;
    end if;
  end loop;
  assert public.repertoire_position_key_hash(null) is null, 'hash of null is null';

  -- One version, immutable, the number positions.ts holds (a Deno test
  -- compares the two).
  assert public.game_position_index_version() = 1, 'index version';
  assert (select provolatile from pg_proc where oid = 'public.game_position_index_version()'::regprocedure) = 'i',
    'the version is immutable';

  -- In play: not a result and moved in the last six hours.
  assert public.game_position_index_is_live('*', now() - interval '5 hours 59 minutes'), 'live';
  assert public.game_position_index_is_live(null, now()), 'no status yet';
  assert public.game_position_index_is_live('ongoing', now()), 'ongoing';
  assert not public.game_position_index_is_live('*', now() - interval '6 hours 1 minute'), 'abandoned';
  assert not public.game_position_index_is_live('*', null), 'no move';
  assert not public.game_position_index_is_live('1-0', now()), 'a result';
  assert not public.game_position_index_is_live('½-½', now()), 'a draw written ½-½';

  -- The last move a stamp carries.
  assert public.game_position_index_stamp_micros('2.120.3.1765000000123456.abcdefabcdef.9473.L.B90#0123456789abcdef')
    = 1765000000123456, 'micros';
  assert public.game_position_index_stamp_micros('2.12.0..abc.9473.S.#x') is null, 'no move';
  assert public.game_position_index_stamp_micros('orphan') is null, 'orphan';
  assert public.game_position_index_stamp_micros('test') is null, 'not a stamp';
end;
$$;

-- ---------------------------------------------------------------------------
-- Fixtures. T is today (UTC).
-- ---------------------------------------------------------------------------
create function pg_temp.today() returns date language sql stable as $$
  select (now() at time zone 'UTC')::date;
$$;
-- The stamp a read of the game would carry now.
create function pg_temp.current_stamp(p_game_id text) returns text language sql stable as $$
  select public.game_position_index_stamp(
           octet_length(g.pgn), g.live_ply_count, g.last_move_time, g.fen,
           g.game_day, g.eco, g.status)
         || '#' || coalesce(substr(md5(g.pgn), 1, 16), '')
  from public.games g where g.id = p_game_id;
$$;
-- One index row as the edge function sends it. Without a stamp it is a read
-- of the game as it is now.
create function pg_temp.index_row(
  p_game_id text, p_day date, p_eco text, p_keys text[],
  p_stamp text default null, p_status text default 'ok', p_version integer default 1,
  p_live boolean default false
) returns jsonb language sql stable as $$
  select jsonb_build_object(
    'game_id', p_game_id,
    'game_day', p_day::text,
    'eco', p_eco,
    'ply_count', greatest(coalesce(cardinality(p_keys), 0) - 1, 0),
    'position_keys', coalesce((
      select jsonb_agg(public.repertoire_position_key_hash(k)::text order by o)
      from unnest(p_keys) with ordinality as u(k, o)
    ), '[]'::jsonb),
    'source_stamp', coalesce(p_stamp, pg_temp.current_stamp(p_game_id), 'no game'),
    'parse_status', p_status,
    'index_version', p_version,
    'is_live', p_live
  );
$$;
create function pg_temp.ids(p_rows public.games[]) returns text[] language sql stable as $$
  select coalesce(array_agg(r.id order by r.id), '{}') from unnest(p_rows) r;
$$;

insert into public.group_broadcasts (id, name, time_control) values
  ('gb_std', 'Classical Open', 'standard'),
  ('gb_rapid', 'Rapid Open', 'rapid'),
  ('gb_blitz', 'Blitz Open', '  Blitz ');
insert into public.tours (id, name, group_broadcast_id) values
  ('t_std', 'Classical Open', 'gb_std'),
  ('t_rapid', 'Rapid Open', 'gb_rapid'),
  ('t_blitz', 'Blitz Open', 'gb_blitz'),
  ('t_none', 'No broadcast', null);
insert into public.rounds (id, tour_id, name, starts_at) values
  ('r_open', 't_std', 'Round 1', null),
  ('r_past', 't_std', 'Round 2', now() - interval '1 day'),
  ('r_future', 't_std', 'Round 9', now() + interval '2 days');

-- ---------------------------------------------------------------------------
-- 2. repertoire_games
-- ---------------------------------------------------------------------------
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, eco, game_day, is_mirror, status)
values
  -- The Najdorf by position; games.eco is the stale code from the first moves.
  ('ra_position', 'r_open', 'r', 't_std', 't', 'B20', pg_temp.today(), false, '*'),
  -- Indexed with the PGN's code (A82) while games.eco still says A40.
  ('ra_eco_index', 'r_open', 'r', 't_std', 't', 'A40', pg_temp.today() - 1, false, '0-1'),
  -- Not indexed yet: only games.eco can find it.
  ('ra_unindexed', 'r_open', 'r', 't_std', 't', 'C65', pg_temp.today() - 2, false, '1-0'),
  -- Indexed, but neither the PGN nor games.eco had a code then; games.eco has one now.
  ('ra_index_no_eco', 'r_open', 'r', 't_std', 't', 'D37', pg_temp.today() - 3, false, '1-0'),
  -- A mirror row: returned here, the caller filters is_mirror as it does on the table.
  ('ra_mirror', 'r_open', 'r', 't_std', 't', 'B99', pg_temp.today(), true, '*'),
  -- By position and by code at once: returned once.
  ('ra_both', 'r_open', 'r', 't_std', 't', 'E60', pg_temp.today() - 1, false, '1-0'),
  -- No game day.
  ('ra_no_day', 'r_open', 'r', 't_std', 't', 'A82', null, false, '1-0'),
  -- Long ago: only a window longer than three months reaches it.
  ('ra_old', 'r_open', 'r', 't_std', 't', 'B99', pg_temp.today() - 200, false, '1-0');

set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  start_key constant text := 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -';
  najdorf constant text := 'rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq -';
  result jsonb;
begin
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ra_position', t, 'B99', array[start_key, 'k:e4', najdorf]),
    pg_temp.index_row('ra_eco_index', t - 1, 'A82', array[start_key, 'k:d4', 'k:staunton']),
    pg_temp.index_row('ra_index_no_eco', t - 3, null, array[start_key, 'k:d4']),
    pg_temp.index_row('ra_mirror', t, 'B99', array[start_key, 'k:e4', najdorf]),
    pg_temp.index_row('ra_both', t - 1, 'E60', array[start_key, 'k:d4', 'k:kid']),
    pg_temp.index_row('ra_no_day', null, 'A82', array[start_key, 'k:d4', 'k:staunton']),
    pg_temp.index_row('ra_old', t - 200, 'B99', array[start_key, 'k:e4', najdorf])
  ));
  assert result = '{"received":7,"applied":7,"skipped":0,"declined":[]}'::jsonb, result::text;
end;
$$;
reset role;

do $$
declare
  t constant date := pg_temp.today();
  najdorf constant text := 'rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq -';
  got text[];
begin
  -- A position match, on one day.
  got := pg_temp.ids(array(select g from public.repertoire_games(array[najdorf], null, t, t) g));
  assert got = array['ra_mirror', 'ra_position'], 'position match: ' || got::text;
  -- Keys are trimmed nowhere and matched whole: a different key finds nothing.
  got := pg_temp.ids(array(select g from public.repertoire_games(array[najdorf || ' '], null, t, t) g));
  assert got = '{}', 'a different key: ' || got::text;
  -- Null keys in the list are ignored.
  got := pg_temp.ids(array(select g from public.repertoire_games(array[null, najdorf, 'nothing'], null, t, t) g));
  assert got = array['ra_mirror', 'ra_position'], 'null key in the list: ' || got::text;

  -- ECO from the index: the PGN's code finds the game, the stale games.eco does not.
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['A82'], t - 1, t - 1) g));
  assert got = array['ra_eco_index'], 'eco from the index: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['A40'], t - 1, t - 1) g));
  assert got = '{}', 'stale games.eco of an indexed game: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['B20'], t, t) g));
  assert got = '{}', 'stale games.eco of the Najdorf: ' || got::text;

  -- ECO for a game with no index row: games.eco.
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['C65'], t - 2, t - 2) g));
  assert got = array['ra_unindexed'], 'eco of an unindexed game: ' || got::text;
  -- ...and for an index row without a code.
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['D37'], t - 3, t - 3) g));
  assert got = array['ra_index_no_eco'], 'eco when the index row has none: ' || got::text;

  -- Both arrays empty or null: nothing.
  assert not exists (select 1 from public.repertoire_games(null, null, t - 400, t)), 'null, null';
  assert not exists (select 1 from public.repertoire_games('{}', '{}', t - 400, t)), 'empty, empty';
  assert not exists (select 1 from public.repertoire_games(array[null]::text[], array[null]::text[], t - 400, t)),
    'only nulls';
  assert not exists (select 1 from public.repertoire_games(p_day_from => t - 400, p_day_to => t)),
    'defaults';

  -- Day bounds are inclusive on both ends.
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['A82', 'C65', 'D37'], t - 2, t - 1) g));
  assert got = array['ra_eco_index', 'ra_unindexed'], 'both bounds: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['A82', 'C65', 'D37'], t - 3, t - 2) g));
  assert got = array['ra_index_no_eco', 'ra_unindexed'], 'both bounds, one day back: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:d4'], null, t - 3, t - 1) g));
  assert got = array['ra_both', 'ra_eco_index', 'ra_index_no_eco'], 'position bounds: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:d4'], null, t - 2, t - 2) g));
  assert got = '{}', 'a day between the matches: ' || got::text;
  assert not exists (select 1 from public.repertoire_games(array['k:d4'], array['A82'], t, t - 3)),
    'from after to';
  assert not exists (select 1 from public.repertoire_games(array['k:d4'], array['A82'], null, t)),
    'no first day';
  assert not exists (select 1 from public.repertoire_games(array['k:d4'], array['A82'], t - 3, null)),
    'no last day';

  -- A game matching by position and by code comes once; the two sides add up.
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:kid'], array['E60'], t - 1, t - 1) g));
  assert got = array['ra_both'], 'position and code, once: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(array[najdorf], array['A82', 'C65'], t - 2, t) g));
  assert got = array['ra_eco_index', 'ra_mirror', 'ra_position', 'ra_unindexed'],
    'positions or codes: ' || got::text;

  -- A window longer than three months takes the other branch and agrees.
  got := pg_temp.ids(array(select g from public.repertoire_games(array[najdorf], null, t - 200, t) g));
  assert got = array['ra_mirror', 'ra_old', 'ra_position'], 'long window: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(array[najdorf], null, t - 199, t) g));
  assert got = array['ra_mirror', 'ra_position'], 'long window, first day exclusive of the old game: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(array[najdorf], array['A82'], t - 200, t - 1) g));
  assert got = array['ra_eco_index', 'ra_old'], 'long window, last day: ' || got::text;
  -- 92 days is the last window of the per-day branch, 93 the first of the other.
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:d4'], null, t - 93, t - 1) g));
  assert got = array['ra_both', 'ra_eco_index', 'ra_index_no_eco'], '92-day window: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:d4'], null, t - 94, t - 1) g));
  assert got = array['ra_both', 'ra_eco_index', 'ra_index_no_eco'], '93-day window: ' || got::text;

  -- The rows are games rows: a caller can filter and order them as on the table.
  assert (
    select array_agg(g.id order by g.last_move_time desc nulls last, g.player_max_rating desc nulls last, g.id)
    from public.repertoire_games(array[najdorf], null, t, t) g
    join public.rounds r on r.id = g.round_id
    where g.is_mirror = false and (r.starts_at is null or r.starts_at <= now())
  ) = array['ra_position'], 'filtered like the app';
end;
$$;

-- A replaced PGN leaves no key of the old one.
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  start_key constant text := 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -';
  result jsonb;
begin
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ra_position', t, 'C43', array[start_key, 'k:e4', 'k:petroff'])
  ));
  assert result = '{"received":1,"applied":1,"skipped":0,"declined":[]}'::jsonb, result::text;
end;
$$;
reset role;
do $$
declare
  t constant date := pg_temp.today();
  najdorf constant text := 'rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq -';
  got text[];
  row_now public.game_position_index;
begin
  select * into row_now from public.game_position_index where game_id = 'ra_position';
  assert row_now.position_keys = array[
    public.repertoire_position_key_hash('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -'),
    public.repertoire_position_key_hash('k:e4'),
    public.repertoire_position_key_hash('k:petroff')
  ], 'the row holds the new keys only: ' || row_now.position_keys::text;
  assert row_now.eco = 'C43' and row_now.source_stamp = pg_temp.current_stamp('ra_position')
     and row_now.ply_count = 2, 'the row holds the new code and stamp';
  assert not row_now.is_live and row_now.live_keys is null, 'a settled row';
  got := pg_temp.ids(array(select g from public.repertoire_games(array[najdorf], null, t, t) g));
  assert got = array['ra_mirror'], 'the old position no longer finds it: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:petroff'], null, t, t) g));
  assert got = array['ra_position'], 'the new position finds it: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['B99'], t, t) g));
  assert got = array['ra_mirror'], 'the old code no longer finds it: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['C43'], t, t) g));
  assert got = array['ra_position'], 'the new code finds it: ' || got::text;
  assert (select count(*) from public.game_position_index where game_id = 'ra_position') = 1,
    'still one row';
end;
$$;

-- A named line's codes for games the index cannot answer for (D4): no row,
-- an unparsed row, a partial row. An 'ok' row is matched by its keys only.
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, eco, game_day, is_mirror, status)
values
  ('ru_none', 'r_open', 'r', 't_std', 't', 'C11', pg_temp.today() - 1, false, '1-0'),
  ('ru_unparsed', 'r_open', 'r', 't_std', 't', 'C11', pg_temp.today() - 1, false, '1-0'),
  ('ru_partial', 'r_open', 'r', 't_std', 't', 'C11', pg_temp.today() - 1, false, '1-0'),
  ('ru_ok', 'r_open', 'r', 't_std', 't', 'C11', pg_temp.today() - 1, false, '1-0');
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  result jsonb;
begin
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ru_unparsed', t - 1, null, '{}', null, 'unparsed'),
    pg_temp.index_row('ru_partial', t - 1, 'C11', array['k:start', 'k:french'], null, 'partial'),
    pg_temp.index_row('ru_ok', t - 1, 'C11', array['k:start', 'k:french'])
  ));
  assert result ->> 'applied' = '3', result::text;
end;
$$;
reset role;
do $$
declare
  t constant date := pg_temp.today();
  got text[];
begin
  got := pg_temp.ids(array(select g from public.repertoire_games(null, null, t - 1, t - 1, array['C11']) g));
  assert got = array['ru_none', 'ru_partial', 'ru_unparsed'], 'unindexed codes: ' || got::text;
  -- The line by its position and its codes: every game once.
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:french'], null, t - 1, t - 1, array['C11']) g));
  assert got = array['ru_none', 'ru_ok', 'ru_partial', 'ru_unparsed'], 'a named line: ' || got::text;
  -- A code that no game holds, a null and an empty list: nothing more.
  assert not exists (select 1 from public.repertoire_games(null, null, t - 1, t - 1, array['Z99'])), 'Z99';
  assert not exists (select 1 from public.repertoire_games(null, null, t - 1, t - 1, array[null]::text[])), 'null code';
  assert not exists (select 1 from public.repertoire_games(null, null, t - 1, t - 1, '{}')), 'no code';
  -- The same codes as p_eco_codes match the rows' own codes instead.
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['C11'], t - 1, t - 1) g));
  assert got = array['ru_none', 'ru_ok', 'ru_partial', 'ru_unparsed'], 'eco codes: ' || got::text;
  -- Newest day agrees.
  assert public.repertoire_newest_day(p_unindexed_eco_codes => array['C11']) = t - 1, 'newest day, unindexed';
  assert public.repertoire_newest_day(p_unindexed_eco_codes => array['C11'], p_before => t - 1) is null,
    'newest day, unindexed, before';
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. game_position_index_apply: one bad row never fails the batch, the same
--    batch twice leaves the same rows, an older indexer or an older read
--    never undoes a row.
-- ---------------------------------------------------------------------------
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  good jsonb := pg_temp.index_row('ra_unindexed', t - 2, 'C65', array['k:e4', 'k:ruy']);
  result jsonb;
  before_row public.game_position_index;
  after_row public.game_position_index;
begin
  result := public.game_position_index_apply(jsonb_build_array(
    good,
    pg_temp.index_row('game_that_is_gone', t, 'A00', array['k:e4']),
    '"not an object"'::jsonb,
    good - 'position_keys',
    jsonb_set(good, '{position_keys}', '["12", 13]'),
    jsonb_set(good, '{position_keys}', '["9223372036854775808"]'),
    jsonb_set(good, '{position_keys}', '["1e3"]'),
    jsonb_set(good, '{parse_status}', '"fine"'),
    jsonb_set(good, '{game_day}', '"2026-02-30"'),
    jsonb_set(good, '{game_day}', '"tomorrow"'),
    jsonb_set(good, '{ply_count}', '-1'),
    jsonb_set(good, '{index_version}', '"1"'),
    jsonb_set(good, '{source_stamp}', '""'),
    jsonb_set(good, '{is_live}', '"yes"'),
    jsonb_set(good, '{game_id}', 'null')
  ));
  assert result = '{"received":15,"applied":1,"skipped":14,"declined":["game_that_is_gone"]}'::jsonb, result::text;
  select * into before_row from public.game_position_index where game_id = 'ra_unindexed';
  assert before_row.position_keys = array[
    public.repertoire_position_key_hash('k:e4'), public.repertoire_position_key_hash('k:ruy')
  ] and before_row.eco = 'C65' and before_row.game_day = t - 2, 'the good row is written';

  -- The largest and smallest hashes are stored as they are.
  result := public.game_position_index_apply(jsonb_build_array(
    jsonb_set(good, '{position_keys}', '["9223372036854775807", "-9223372036854775808", "0"]')
  ));
  assert result ->> 'applied' = '1', result::text;
  assert (select position_keys from public.game_position_index where game_id = 'ra_unindexed')
    = array[9223372036854775807, -9223372036854775808, 0]::bigint[], 'int64 bounds';

  -- The same batch twice: the same row. Twice in one batch: the last stands.
  result := public.game_position_index_apply(jsonb_build_array(good));
  result := public.game_position_index_apply(jsonb_build_array(good));
  assert result ->> 'applied' = '1', result::text;
  select * into after_row from public.game_position_index where game_id = 'ra_unindexed';
  assert (after_row.game_day, after_row.eco, after_row.ply_count, after_row.position_keys,
          after_row.source_stamp, after_row.parse_status, after_row.index_version)
       = (before_row.game_day, before_row.eco, before_row.ply_count, before_row.position_keys,
          before_row.source_stamp, before_row.parse_status, before_row.index_version),
    'the same batch again changes nothing';
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ra_unindexed', t - 2, 'C65', array['k:first']),
    pg_temp.index_row('ra_unindexed', t - 2, 'C65', array['k:last'])
  ));
  assert result = '{"received":2,"applied":1,"skipped":1,"declined":[]}'::jsonb, result::text;
  assert (select position_keys from public.game_position_index where game_id = 'ra_unindexed')
    = array[public.repertoire_position_key_hash('k:last')], 'the last of two stands';

  -- A newer indexer's row is not undone by an older one still running.
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ra_unindexed', t - 2, 'C65', array['k:v2'], 'v2', 'ok', 2)
  ));
  assert result ->> 'applied' = '1', result::text;
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ra_unindexed', t - 2, 'C65', array['k:v1'], 'v1', 'ok', 1)
  ));
  assert result = '{"received":1,"applied":0,"skipped":1,"declined":["ra_unindexed"]}'::jsonb, result::text;
  assert (select source_stamp from public.game_position_index where game_id = 'ra_unindexed') = 'v2',
    'the newer row stays';

  -- partial and unparsed rows are stored with what they have.
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ra_unindexed', t - 2, null, '{}', 'u', 'unparsed', 2)
  ));
  assert result ->> 'applied' = '1', result::text;
  select * into after_row from public.game_position_index where game_id = 'ra_unindexed';
  assert after_row.parse_status = 'unparsed' and after_row.position_keys = '{}'
     and after_row.eco is null and after_row.ply_count = 0, 'an unparsed row';

  assert public.game_position_index_apply('[]'::jsonb) = '{"received":0,"applied":0,"skipped":0,"declined":[]}'::jsonb,
    'an empty batch';
  begin
    perform public.game_position_index_apply('{"game_id":"x"}'::jsonb);
    raise exception 'an object instead of an array must be refused';
  exception when invalid_parameter_value then null;
  end;
end;
$$;
reset role;
-- An unparsed row holds no code, so games.eco finds the game again.
do $$
declare
  t constant date := pg_temp.today();
  got text[];
begin
  got := pg_temp.ids(array(select g from public.repertoire_games(null, array['C65'], t - 2, t - 2) g));
  assert got = array['ra_unindexed'], 'games.eco for an unparsed row: ' || got::text;
end;
$$;

-- An older read never overwrites a newer one (D3). The game moves on while
-- two calls hold reads of it.
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, fen, status, pgn, last_move_time,
   eco, game_day, live_ply_count)
values
  ('ap_game', 'r_past', 'r', 't_std', 't', 'fen 10', '1-0', '1. e4 e5 1-0',
   now() - interval '2 hours', 'C20', pg_temp.today(), 10);
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  read_10 text := pg_temp.current_stamp('ap_game');
  read_12 text;
  keys_10 text[] := array(select 'k:ap:' || n from generate_series(0, 10) n);
  keys_12 text[] := array(select 'k:ap:' || n from generate_series(0, 12) n);
  keys_8 text[] := array(select 'k:ap:' || n from generate_series(0, 8) n);
  result jsonb;
begin
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ap_game', t, 'C20', keys_10, read_10)));
  assert result ->> 'applied' = '1', result::text;

  -- Two more moves arrive.
  update public.games
     set fen = 'fen 12', pgn = '1. e4 e5 2. Nf3 Nc6 1-0', live_ply_count = 12,
         last_move_time = now() - interval '1 hour'
   where id = 'ap_game';
  read_12 := pg_temp.current_stamp('ap_game');

  -- The newer read is written; the older one, arriving late, is declined.
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ap_game', t, 'C20', keys_12, read_12)));
  assert result ->> 'applied' = '1', result::text;
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ap_game', t, 'C20', keys_10, read_10)));
  assert result = '{"received":1,"applied":0,"skipped":1,"declined":["ap_game"]}'::jsonb,
    'a stale read over a current row: ' || result::text;
  assert (select ply_count from public.game_position_index where game_id = 'ap_game') = 12, 'twelve plies stay';

  -- The game moves on again: now neither is current. A read with fewer
  -- plies and an older last move still loses; a read with more plies wins.
  update public.games
     set fen = 'fen 14', pgn = '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0', live_ply_count = 14,
         last_move_time = now() - interval '30 minutes'
   where id = 'ap_game';
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ap_game', t, 'C20', keys_8,
      '2.5.8.' || ((extract(epoch from now() - interval '3 hours') * 1000000)::bigint)::text || '.x.0.S.C20#x')));
  assert result ->> 'declined' = '["ap_game"]', 'an older read, neither current: ' || result::text;
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ap_game', t, 'C20', keys_8 || array['k:extra', 'k:more', 'k:most', 'k:last', 'k:x', 'k:y'],
      '2.5.14.' || ((extract(epoch from now() - interval '40 minutes') * 1000000)::bigint)::text || '.x.0.S.C20#x')));
  assert result ->> 'applied' = '1', 'a newer read, neither current: ' || result::text;

  -- The relay takes moves back: a current read with fewer plies is written.
  update public.games
     set fen = 'fen 8', pgn = '1. e4 e5 1-0', live_ply_count = 8
   where id = 'ap_game';
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('ap_game', t, 'C20', keys_8)));
  assert result ->> 'applied' = '1', 'a current read always wins: ' || result::text;
  assert (select ply_count from public.game_position_index where game_id = 'ap_game') = 8, 'eight plies';
end;
$$;
reset role;

-- A game in play keeps its keys in live_keys: a move is a HOT update that
-- touches no index; settling moves the keys into the GIN index once (D2).
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, fen, status, pgn, last_move_time,
   eco, game_day, live_ply_count)
values
  ('lv_game', 'r_past', 'r', 't_std', 't', 'fen 2', '*', '1. e4 e5 *',
   now() - interval '50 seconds', 'C20', pg_temp.today(), 2);
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  keys text[] := array['k:start', 'k:e4', 'k:e4e5'];
  result jsonb;
  stored public.game_position_index;
  upd_before bigint;
  hot_before bigint;
  upd_after bigint;
  hot_after bigint;
  got text[];
begin
  assert public.game_position_index_is_live('*', now() - interval '50 seconds');
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('lv_game', t, 'C20', keys, null, 'ok', 1, true)));
  assert result ->> 'applied' = '1', result::text;
  select * into stored from public.game_position_index where game_id = 'lv_game';
  assert stored.is_live and stored.position_keys = '{}' and cardinality(stored.live_keys) = 3,
    'a live row keeps its keys out of the GIN index';

  select n_tup_upd, n_tup_hot_upd into upd_before, hot_before
  from pg_stat_xact_user_tables where relid = 'public.game_position_index'::regclass;
  -- Five moves, each one read and written as the indexer does.
  for n in 3 .. 7 loop
    update public.games
       set pgn = pgn || ' ' || n, fen = 'fen ' || n, live_ply_count = n,
           last_move_time = now() - interval '50 seconds' + n * interval '1 second'
     where id = 'lv_game';
    keys := keys || ('k:' || n);
    result := public.game_position_index_apply(jsonb_build_array(
      pg_temp.index_row('lv_game', t, 'C20', keys, null, 'ok', 1, true)));
    assert result ->> 'applied' = '1', result::text;
  end loop;
  select n_tup_upd, n_tup_hot_upd into upd_after, hot_after
  from pg_stat_xact_user_tables where relid = 'public.game_position_index'::regclass;
  assert upd_after - upd_before = 5, 'five updates: ' || (upd_after - upd_before);
  assert hot_after - hot_before = 5, 'all five HOT: ' || (hot_after - hot_before);

  -- Found by position while in play, on the day and by the newest day.
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:7'], null, t, t) g));
  assert got = array['lv_game'], 'a live game by position: ' || got::text;
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:7'], null, t - 200, t) g));
  assert got = array['lv_game'], 'a live game by position, long window: ' || got::text;
  assert public.repertoire_newest_day(p_position_keys => array['k:7']) = t, 'live newest day';
  assert public.repertoire_newest_day(p_position_keys => array['k:7'], p_live_only => false, p_before => t + 1) = t;
  assert not exists (
    select 1 from public.game_position_index i
    where i.position_keys && array[public.repertoire_position_key_hash('k:7')]
  ), 'not in the GIN index while in play';

  -- The game ends: one more write, not HOT, keys in position_keys.
  update public.games set status = '1-0', pgn = pgn || ' 1-0' where id = 'lv_game';
  assert not public.game_position_index_is_live('1-0', now());
  select n_tup_hot_upd into hot_before
  from pg_stat_xact_user_tables where relid = 'public.game_position_index'::regclass;
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('lv_game', t, 'C20', keys, null, 'ok', 1, false)));
  assert result ->> 'applied' = '1', result::text;
  select * into stored from public.game_position_index where game_id = 'lv_game';
  assert not stored.is_live and stored.live_keys is null and cardinality(stored.position_keys) = 8,
    'settled: keys in position_keys';
  select n_tup_hot_upd into hot_after
  from pg_stat_xact_user_tables where relid = 'public.game_position_index'::regclass;
  assert hot_after = hot_before, 'settling writes the indexes';
  got := pg_temp.ids(array(select g from public.repertoire_games(array['k:7'], null, t, t) g));
  assert got = array['lv_game'], 'a settled game by position: ' || got::text;
  assert public.repertoire_newest_day(p_position_keys => array['k:7']) = t, 'settled newest day';

  -- The table keeps room on each page for those updates.
  assert (select reloptions from pg_class where oid = 'public.game_position_index'::regclass)
    @> array['fillfactor=80'], 'fillfactor';
  -- No index reads live_keys, as a key, an expression or a predicate.
  assert not exists (
    select 1 from pg_indexes
    where tablename = 'game_position_index' and indexdef like '%live_keys%'
  ), 'live_keys is in no index';
end;
$$;
reset role;

-- ---------------------------------------------------------------------------
-- 4. Access: anyone reads, only the service role writes or reads PGNs.
-- ---------------------------------------------------------------------------
do $$
declare
  r text;
  f text;
begin
  foreach r in array array['anon', 'authenticated'] loop
    assert has_table_privilege(r, 'public.game_position_index', 'select'), r || ' selects';
    assert not has_table_privilege(r, 'public.game_position_index', 'insert'), r || ' insert';
    assert not has_table_privilege(r, 'public.game_position_index', 'update'), r || ' update';
    assert not has_table_privilege(r, 'public.game_position_index', 'delete'), r || ' delete';
    assert not has_table_privilege(r, 'public.game_position_index', 'truncate'), r || ' truncate';
    assert not has_table_privilege(r, 'public.game_position_index_days', 'select'), r || ' days';
    assert not has_table_privilege(r, 'public.game_position_index_runs', 'select'), r || ' runs';
    assert has_function_privilege(r, 'public.repertoire_position_key_hash(text)', 'execute');
    assert has_function_privilege(r, 'public.repertoire_games(text[], text[], date, date, text[])', 'execute');
    assert has_function_privilege(r, 'public.repertoire_newest_day(date, integer, integer, text[], text[], boolean, boolean, text, text[], integer, integer, boolean, text[], text[])', 'execute');
    foreach f in array array[
      'public.game_position_index_version()',
      'public.game_position_index_is_live(text, timestamptz)',
      'public.game_position_index_stamp(integer, integer, timestamptz, text, date, text, text)',
      'public.game_position_index_stamp_micros(text)',
      'public.game_position_index_pending_live(integer, integer, integer)',
      'public.game_position_index_pending_sweep(integer, integer, integer, integer)',
      'public.game_position_index_pending_backfill(integer, integer, integer, integer)',
      'public.game_position_index_apply(jsonb)',
      'public.game_position_index_claim(text, text, integer)',
      'public.game_position_index_release(text, text)',
      'public.kick_index_game_positions(text)'
    ] loop
      assert not has_function_privilege(r, f, 'execute'), r || ' must not execute ' || f;
      assert has_function_privilege('service_role', f, 'execute'), 'service_role executes ' || f;
    end loop;
  end loop;
  assert not has_function_privilege('public', 'public.game_position_index_apply(jsonb)', 'execute'),
    'nothing left to PUBLIC';
  assert (select relrowsecurity from pg_class where oid = 'public.game_position_index'::regclass),
    'row level security is on';
  assert (select relrowsecurity from pg_class where oid = 'public.game_position_index_days'::regclass),
    'row level security is on for the day list';
  assert (select relrowsecurity from pg_class where oid = 'public.game_position_index_runs'::regclass),
    'row level security is on for the runs';
  -- Applied twice: still one policy, one of each index, one definition of
  -- each read function.
  assert (select count(*) from pg_policies where tablename = 'game_position_index') = 1, 'one policy';
  assert (select count(*) from pg_indexes where tablename = 'game_position_index') = 4, 'four indexes';
  assert (select count(*) from pg_proc where proname = 'repertoire_games') = 1, 'one repertoire_games';
  assert (select count(*) from pg_proc where proname = 'repertoire_newest_day') = 1, 'one repertoire_newest_day';
  -- Nothing on games changed.
  assert (select count(*) from pg_indexes where tablename = 'games') = 5, 'no new index on games';
  assert (select count(*) from pg_trigger where tgrelid = 'public.games'::regclass and not tgisinternal) = 0,
    'no trigger on games';
  assert not exists (
    select 1 from pg_constraint
    where contype = 'f' and (conrelid = 'public.game_position_index'::regclass
                             or confrelid = 'public.game_position_index'::regclass)
  ), 'no foreign key';
end;
$$;

set local role anon;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  n integer;
begin
  select count(*) into n from public.game_position_index;
  assert n >= 7, 'anon reads the index: ' || n;
  assert (select count(*) from public.repertoire_games(array['k:d4'], array['C65'], t - 3, t)) = 4,
    'anon calls repertoire_games';
  assert public.repertoire_newest_day(p_position_keys => array['k:petroff']) = t,
    'anon calls repertoire_newest_day';
  begin
    insert into public.game_position_index
      (game_id, ply_count, position_keys, source_stamp, parse_status, index_version)
    values ('anon_row', 0, '{}', 's', 'ok', 1);
    raise exception 'anon inserted';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.game_position_index set eco = 'A00';
    raise exception 'anon updated';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.game_position_index;
    raise exception 'anon deleted';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.game_position_index_apply('[]'::jsonb);
    raise exception 'anon applied';
  exception when insufficient_privilege then null;
  end;
  begin
    perform * from public.game_position_index_pending_live(1);
    raise exception 'anon read pending games';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.kick_index_game_positions('live');
    raise exception 'anon started the indexer';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.game_position_index_claim('live', 'anon', 30);
    raise exception 'anon claimed a run';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.game_position_index_days;
    raise exception 'anon read the day list';
  exception when insufficient_privilege then null;
  end;
end;
$$;
reset role;
set local role authenticated;
do $$
declare
  n integer;
begin
  select count(*) into n from public.game_position_index;
  assert n >= 7, 'authenticated reads the index: ' || n;
  begin
    insert into public.game_position_index
      (game_id, ply_count, position_keys, source_stamp, parse_status, index_version)
    values ('user_row', 0, '{}', 's', 'ok', 1);
    raise exception 'authenticated inserted';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.game_position_index set eco = 'A00';
    raise exception 'authenticated updated';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.game_position_index_apply('[]'::jsonb);
    raise exception 'authenticated applied';
  exception when insufficient_privilege then null;
  end;
end;
$$;
reset role;

-- ---------------------------------------------------------------------------
-- 5. repertoire_newest_day: get_current_smart_event_day with the Repertoire
--    match in place of its ECO predicate.
-- ---------------------------------------------------------------------------
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, name, players, last_move, status,
   lichess_id, player_white, player_black, last_move_time, last_clock_white,
   last_clock_black, eco, opening_name, game_day, is_mirror)
values
  -- In play now: 2700 and 2650, blitz, an online game.
  ('rn_live', 'r_past', 'r', 't_blitz', 't', 'Carlsen - Nakamura',
   '[{"name":"Carlsen","rating":2700},{"name":"Nakamura","rating":2650}]', 'e2e4', '*',
   'lich1', 'Carlsen, Magnus', 'Nakamura, Hikaru', now() - interval '1 minute', 120, 95,
   'B90', 'Sicilian Najdorf', pg_temp.today(), false),
  -- Today as well, but in a round that has not started, a mirror, and tomorrow.
  ('rn_future_round', 'r_future', 'r', 't_std', 't', 'A - B',
   '[{"name":"A","rating":2800},{"name":"B","rating":2800}]', null, '*',
   null, 'A', 'B', null, null, null, 'B91', null, pg_temp.today(), false),
  ('rn_mirror', 'r_past', 'r', 't_std', 't', 'A - B',
   '[{"name":"A","rating":2800},{"name":"B","rating":2800}]', null, '1-0',
   null, 'A', 'B', null, null, null, 'B92', null, pg_temp.today(), true),
  ('rn_tomorrow', 'r_open', 'r', 't_std', 't', 'A - B',
   '[{"name":"A","rating":2800},{"name":"B","rating":2800}]', null, '1-0',
   null, 'A', 'B', null, null, null, 'B93', null, pg_temp.today() + 1, false),
  -- In play on paper, but a clock is at zero.
  ('rn_flagged', 'r_past', 'r', 't_blitz', 't', 'Flag - Fall',
   '[{"name":"Flag","rating":2400},{"name":"Fall","rating":2400}]', 'h7h8', '*',
   null, 'Flag', 'Fall', now() - interval '2 minutes', 0, 30,
   'C42', 'Petrov', pg_temp.today(), false),
  -- Finished yesterday: 2500 and 2400, classical, over the board.
  ('rn_done', 'r_past', 'r', 't_std', 't', 'Keymer - Rapport',
   '[{"name":"Keymer","rating":2500},{"name":"Rapport","rating":2400}]', 'd1d8', '1-0',
   null, 'Keymer, Vincent', 'Rapport, Richard', now() - interval '26 hours', 300, 10,
   'B90', 'Sicilian Najdorf', pg_temp.today() - 1, false),
  -- A draw two days ago: 2300 and 2200, rapid.
  ('rn_draw', 'r_open', 'r', 't_rapid', 't', 'Short - Long',
   '[{"name":"Short","rating":2300},{"name":"Long","rating":2200}]', 'a1a2', '1/2-1/2',
   null, 'Short, Nigel', 'Long, Way', now() - interval '50 hours', 30, 30,
   'B90', 'Sicilian Defense', pg_temp.today() - 2, false),
  -- Never finished: still '*' three days on.
  ('rn_stale', 'r_open', 'r', 't_std', 't', 'Lost - Feed',
   '[{"name":"Lost","rating":2600},{"name":"Feed","rating":2600}]', 'a1a2', '*',
   null, 'Lost', 'Feed', now() - interval '3 days', 50, 50,
   'B90', null, pg_temp.today() - 3, false),
  -- No ratings, no broadcast, no status.
  ('rn_unrated', 'r_open', 'r', 't_none', 't', 'Club - Night',
   '[{"name":"Club"},{"name":"Night"}]', 'a1a2', null,
   null, 'Club', 'Night', null, null, null,
   'B90', null, pg_temp.today() - 5, false),
  -- One rated player and a mirror entry: the average is 0.
  ('rn_half', 'r_open', 'r', 't_std', 't', 'Half - Mirror',
   '[{"name":"Half","rating":2750},{"name":"Mirror","rating":2750,"mirror":true}]', 'a1a2', '0-1',
   'lich2', 'Half', 'Mirror', null, null, null,
   'B90', null, pg_temp.today() - 6, false),
  -- Long ago, in an earlier year whatever today is.
  ('rn_old', 'r_open', 'r', 't_std', 't', 'Old - Game',
   '[{"name":"Old","rating":2700},{"name":"Game","rating":2700}]', 'a1a2', '0-1',
   null, 'Old', 'Game', null, null, null,
   'B90', 'Najdorf, English Attack', make_date(extract(year from pg_temp.today() - 6)::integer - 2, 6, 1), false),
  -- Other codes, for the code lists.
  ('rn_c42', 'r_open', 'r', 't_std', 't', 'Petrov - Petrov',
   '[{"name":"P","rating":2550},{"name":"Q","rating":2550}]', 'a1a2', '1-0',
   null, 'P', 'Q', null, null, null,
   'C42', 'Petrov', pg_temp.today() - 4, false),
  ('rn_no_eco', 'r_open', 'r', 't_std', 't', 'No - Code',
   '[{"name":"N","rating":2550},{"name":"C","rating":2550}]', 'a1a2', '1-0',
   null, 'N', 'C', null, null, null,
   null, null, pg_temp.today() - 1, false);

-- Every combination below is asked of both functions. p_live_only games are
-- written by a trigger that keeps game_day on the day of the last move, as
-- the fixtures do.
create temporary table rn_filters (
  label text primary key,
  p_before date, p_min_rating integer, p_max_rating integer, p_time_controls text[],
  p_live_only boolean, p_completed_only boolean, p_search text, p_results text[],
  p_min_year integer, p_max_year integer, p_online boolean
) on commit drop;
insert into rn_filters values
  ('none', null, null, null, null, false, false, null, null, null, null, null),
  ('before today', pg_temp.today(), null, null, null, false, false, null, null, null, null, null),
  ('before yesterday', pg_temp.today() - 1, null, null, null, false, false, null, null, null, null, null),
  ('before 4 days ago', pg_temp.today() - 4, null, null, null, false, false, null, null, null, null, null),
  ('before 6 days ago', pg_temp.today() - 6, null, null, null, false, false, null, null, null, null, null),
  ('before the old game', make_date(1990, 1, 1), null, null, null, false, false, null, null, null, null, null),
  ('before tomorrow', pg_temp.today() + 5, null, null, null, false, false, null, null, null, null, null),
  ('min 2450', null, 2450, null, null, false, false, null, null, null, null, null),
  ('min 2680: best player passes, average does not', null, 2680, null, null, false, false, null, null, null, null, null),
  ('min 2900', null, 2900, null, null, false, false, null, null, null, null, null),
  ('max 2500', null, null, 2500, null, false, false, null, null, null, null, null),
  ('max 2250', null, null, 2250, null, false, false, null, null, null, null, null),
  ('max 100: unrated never passes', null, null, 100, null, false, false, null, null, null, null, null),
  ('2300 to 2500', null, 2300, 2500, null, false, false, null, null, null, null, null),
  ('standard', null, null, null, array['standard'], false, false, null, null, null, null, null),
  ('rapid', null, null, null, array['rapid'], false, false, null, null, null, null, null),
  ('blitz, stored with spaces and a capital', null, null, null, array['blitz'], false, false, null, null, null, null, null),
  ('rapid or blitz', null, null, null, array['rapid', 'blitz'], false, false, null, null, null, null, null),
  ('bullet', null, null, null, array['bullet'], false, false, null, null, null, null, null),
  ('no time control chosen', null, null, null, '{}', false, false, null, null, null, null, null),
  ('live', null, null, null, null, true, false, null, null, null, null, null),
  ('completed', null, null, null, null, false, true, null, null, null, null, null),
  ('live and completed: neither', null, null, null, null, true, true, null, null, null, null, null),
  ('live before today', pg_temp.today(), null, null, null, true, false, null, null, null, null, null),
  ('search carlsen', null, null, null, null, false, false, ' carlsen ', null, null, null, null),
  ('search rapport', null, null, null, null, false, false, 'RAPPORT', null, null, null, null),
  ('search event name', null, null, null, null, false, false, 'short - long', null, null, null, null),
  ('search opening', null, null, null, null, false, false, 'english attack', null, null, null, null),
  ('search code', null, null, null, null, false, false, 'c4', null, null, null, null),
  ('search nothing', null, null, null, null, false, false, 'zzzz', null, null, null, null),
  ('search blank', null, null, null, null, false, false, '   ', null, null, null, null),
  ('draws', null, null, null, null, false, false, null, array['1/2-1/2', '½-½'], null, null, null),
  ('black wins', null, null, null, null, false, false, null, array['0-1'], null, null, null),
  ('no result chosen', null, null, null, null, false, false, null, '{}', null, null, null),
  ('this year on', null, null, null, null, false, false, null, null, extract(year from pg_temp.today())::integer, null, null),
  ('next year on', null, null, null, null, false, false, null, null, extract(year from pg_temp.today())::integer + 1, null, null),
  ('up to two years ago', null, null, null, null, false, false, null, null, null, extract(year from pg_temp.today() - 6)::integer - 2, null),
  ('only two years ago', null, null, null, null, false, false, null, null, extract(year from pg_temp.today() - 6)::integer - 2, extract(year from pg_temp.today() - 6)::integer - 2, null),
  ('up to 1990', null, null, null, null, false, false, null, null, null, 1990, null),
  ('online', null, null, null, null, false, false, null, null, null, null, true),
  ('over the board', null, null, null, null, false, false, null, null, null, null, false),
  ('completed, classical, 2400+, over the board', null, 2400, null, array['standard'], false, true, null, null, null, null, false),
  ('completed draws before today, rapid', pg_temp.today(), null, null, array['rapid'], false, true, null, array['1/2-1/2'], null, null, null);

create temporary table rn_codes (codes text[]) on commit drop;
insert into rn_codes values
  (array['B90']), (array['C42']), (array['B91']), (array['B92']), (array['B93']),
  (array['Z99']), (array['B90', 'C42']), (array['C42', 'Z99']),
  (array['B91', 'B92', 'B93']), (array['C42', 'B90', 'B91', 'B92', 'B93', 'Z99', 'D00']);

-- Compares the two functions over every filter and code list. p_by:
--   'codes'      the Repertoire entry is the ECO codes
--   'positions'  the Repertoire entry is one position per code ('eco:' || code)
--   'both'       both at once
--   'unindexed'  the codes, for games the index cannot answer for only
--   'line'       a named line: its positions, and its codes for games the
--                index cannot answer for
create function pg_temp.assert_newest_day_parity(p_by text, p_phase text) returns integer
language plpgsql as $$
declare
  f record;
  c record;
  expected date;
  got date;
  compared integer := 0;
begin
  for f in select * from rn_filters loop
    for c in select * from rn_codes loop
      expected := public.get_current_smart_event_day(
        p_before => f.p_before, p_min_rating => f.p_min_rating,
        p_max_rating => f.p_max_rating, p_eco_codes => c.codes,
        p_time_controls => f.p_time_controls, p_live_only => f.p_live_only,
        p_completed_only => f.p_completed_only, p_search => f.p_search,
        p_results => f.p_results, p_min_year => f.p_min_year,
        p_max_year => f.p_max_year, p_online => f.p_online);
      got := public.repertoire_newest_day(
        p_before => f.p_before, p_min_rating => f.p_min_rating,
        p_max_rating => f.p_max_rating,
        p_eco_codes => case when p_by in ('codes', 'both') then c.codes end,
        p_time_controls => f.p_time_controls, p_live_only => f.p_live_only,
        p_completed_only => f.p_completed_only, p_search => f.p_search,
        p_results => f.p_results, p_min_year => f.p_min_year,
        p_max_year => f.p_max_year, p_online => f.p_online,
        p_position_keys => case when p_by in ('positions', 'both', 'line')
          then array(select 'eco:' || k from unnest(c.codes) k) end,
        p_unindexed_eco_codes => case when p_by in ('unindexed', 'line') then c.codes end);
      if got is distinct from expected then
        raise exception '% / by % / filter "%" / codes %: repertoire_newest_day % but get_current_smart_event_day %',
          p_phase, p_by, f.label, c.codes, got, expected;
      end if;
      compared := compared + 1;
    end loop;
  end loop;
  return compared;
end;
$$;

-- The filters are not idle: each one moves the reference's answer.
do $$
declare
  t constant date := pg_temp.today();
  old constant date := make_date(extract(year from pg_temp.today() - 6)::integer - 2, 6, 1);
begin
  assert public.get_current_smart_event_day(p_eco_codes => array['B90']) = t;
  assert public.get_current_smart_event_day(p_eco_codes => array['B91']) is null, 'round not started';
  assert public.get_current_smart_event_day(p_eco_codes => array['B92']) is null, 'mirror';
  assert public.get_current_smart_event_day(p_eco_codes => array['B93']) is null, 'tomorrow';
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_before => t) = t - 1;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_min_rating => 2680) = old;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_max_rating => 2250) = t - 2;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_time_controls => array['rapid']) = t - 2;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_time_controls => array['blitz']) = t;
  assert public.get_current_smart_event_day(p_eco_codes => array['C42'], p_live_only => true) is null, 'a flagged clock is not live';
  assert public.get_current_smart_event_day(p_eco_codes => array['C42']) = t;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_completed_only => true) = t - 1;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_search => 'english attack') = old;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_results => array['0-1']) = t - 6;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_max_year => extract(year from old)::integer) = old;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_online => false) = t - 1;
  assert public.get_current_smart_event_day(p_eco_codes => array['B90'], p_online => true, p_before => t) = t - 6;
end;
$$;

-- (a) No game of this fixture is indexed: every answer comes from games.eco,
--     asked as codes, as a named line's unindexed codes, or as a named line.
do $$
begin
  assert not exists (select 1 from public.game_position_index where game_id like 'rn\_%'), 'nothing indexed';
  assert pg_temp.assert_newest_day_parity('codes', 'unindexed') = 430, 'every combination compared';
  assert pg_temp.assert_newest_day_parity('unindexed', 'unindexed') = 430;
  assert pg_temp.assert_newest_day_parity('line', 'unindexed') = 430;
end;
$$;

-- (b) Half of them indexed (every second game), with their own code and one
--     position per code; the games in play keep their keys in live_keys.
set local role service_role;
do $$
declare
  result jsonb;
begin
  select public.game_position_index_apply(jsonb_agg(
    pg_temp.index_row(g.id, g.game_day, g.eco,
      array['rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -', 'eco:' || coalesce(g.eco, '-')],
      p_live => public.game_position_index_is_live(g.status, g.last_move_time))
  )) into result
  from (
    select g.*, row_number() over (order by g.id) as n
    from public.games g where g.id like 'rn\_%'
  ) g
  where g.n % 2 = 0;
  assert (result ->> 'applied')::integer = 6, result::text;
end;
$$;
reset role;
do $$
begin
  assert (select array_agg(game_id order by game_id) from public.game_position_index
          where game_id like 'rn\_%' and is_live) = array['rn_flagged'], 'one game in play indexed';
  assert pg_temp.assert_newest_day_parity('codes', 'half indexed') = 430;
  assert pg_temp.assert_newest_day_parity('both', 'half indexed') = 430;
  assert pg_temp.assert_newest_day_parity('line', 'half indexed') = 430;
end;
$$;

-- (c) All of them indexed: by code, by position, by both, and as a named
--     line. Unindexed codes alone now find nothing: every game has an 'ok' row.
set local role service_role;
do $$
declare
  result jsonb;
begin
  select public.game_position_index_apply(jsonb_agg(
    pg_temp.index_row(g.id, g.game_day, g.eco,
      array['rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -', 'eco:' || coalesce(g.eco, '-')],
      p_live => public.game_position_index_is_live(g.status, g.last_move_time))
  )) into result
  from public.games g where g.id like 'rn\_%';
  assert (result ->> 'applied')::integer = 13, result::text;
end;
$$;
reset role;
do $$
declare
  f record;
  c record;
begin
  assert (select array_agg(game_id order by game_id) from public.game_position_index
          where game_id like 'rn\_%' and is_live) = array['rn_flagged', 'rn_live'], 'two games in play';
  assert pg_temp.assert_newest_day_parity('codes', 'indexed') = 430;
  assert pg_temp.assert_newest_day_parity('positions', 'indexed') = 430;
  assert pg_temp.assert_newest_day_parity('both', 'indexed') = 430;
  assert pg_temp.assert_newest_day_parity('line', 'indexed') = 430;
  for f in select * from rn_filters loop
    for c in select * from rn_codes loop
      if public.repertoire_newest_day(
           p_before => f.p_before, p_min_rating => f.p_min_rating,
           p_max_rating => f.p_max_rating, p_time_controls => f.p_time_controls,
           p_live_only => f.p_live_only, p_completed_only => f.p_completed_only,
           p_search => f.p_search, p_results => f.p_results, p_min_year => f.p_min_year,
           p_max_year => f.p_max_year, p_online => f.p_online,
           p_unindexed_eco_codes => c.codes) is not null then
        raise exception 'unindexed codes of indexed games / filter "%" / codes %', f.label, c.codes;
      end if;
    end loop;
  end loop;
end;
$$;

-- Where the two differ, by design.
do $$
declare
  t constant date := pg_temp.today();
begin
  -- Neither keys nor codes: nothing, where the reference means "all games".
  assert public.repertoire_newest_day() is null, 'no entry';
  assert public.repertoire_newest_day(p_eco_codes => '{}', p_position_keys => '{}', p_unindexed_eco_codes => '{}') is null,
    'empty entry';
  assert public.repertoire_newest_day(p_eco_codes => array[null]::text[], p_position_keys => array[null]::text[],
           p_unindexed_eco_codes => array[null]::text[]) is null,
    'an entry of nulls';
  assert public.get_current_smart_event_day() = t, 'the reference without codes is every game';

  -- The index row's code stands in front of games.eco (repertoire_games above).
  assert public.repertoire_newest_day(p_eco_codes => array['A82']) = t - 1, 'the code from the PGN';
  assert public.repertoire_newest_day(p_eco_codes => array['A40']) is null, 'the stale code of an indexed game';
  assert public.repertoire_newest_day(p_eco_codes => array['D37']) = t - 3, 'games.eco when the row has no code';
  assert public.repertoire_newest_day(p_eco_codes => array['E60']) = t - 1;
  assert public.repertoire_newest_day(p_eco_codes => array['E60'], p_before => t - 1) is null;

  -- Positions and codes together: the newer of the two.
  assert public.repertoire_newest_day(p_position_keys => array['k:staunton']) = t - 1;
  assert public.repertoire_newest_day(p_position_keys => array['k:staunton'], p_eco_codes => array['C42']) = t;
  assert public.repertoire_newest_day(p_position_keys => array['k:staunton'], p_eco_codes => array['C42'], p_before => t) = t - 1;
  assert public.repertoire_newest_day(p_position_keys => array['k:staunton'], p_eco_codes => array['C42'], p_before => t - 1) = t - 4;
  assert public.repertoire_newest_day(p_position_keys => array['k:staunton'], p_eco_codes => array['D37'], p_before => t - 1) = t - 3;
  -- A position only a mirror row or a game with no day holds.
  assert public.repertoire_newest_day(p_position_keys => array['rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq -'], p_before => t - 100)
    = t - 200, 'the old Najdorf';
  assert public.repertoire_newest_day(p_position_keys => array['rnbqkb1r/1p2pppp/p2p1n2/8/3NP3/2N5/PPP2PPP/R1BQKB1R w KQkq -'], p_before => t - 200)
    is null, 'nothing older';
end;
$$;

-- A position walked back day by day: today's window, the 3, 9 and 27 day
-- windows, and the days before them.
insert into public.games (id, round_id, round_slug, tour_id, tour_slug, eco, game_day, status)
select 'rw_' || d, 'r_open', 'r', 't_std', 't', 'A00', pg_temp.today() - d, '1-0'
from unnest(array[0, 1, 3, 4, 12, 13, 39, 40, 41, 100, 500]) d;
set local role service_role;
do $$
declare
  result jsonb;
begin
  select public.game_position_index_apply(jsonb_agg(
    pg_temp.index_row(g.id, g.game_day, 'A00', array['k:walk', 'k:walk:' || g.id])
  )) into result
  from public.games g where g.id like 'rw\_%';
  assert (result ->> 'applied')::integer = 11, result::text;
end;
$$;
reset role;
do $$
declare
  t constant date := pg_temp.today();
  d integer;
  seen integer[] := '{}';
  day date;
  before date;
begin
  loop
    day := public.repertoire_newest_day(p_before => before, p_position_keys => array['k:walk']);
    exit when day is null;
    seen := seen || (t - day);
    before := day;
  end loop;
  assert seen = array[0, 1, 3, 4, 12, 13, 39, 40, 41, 100, 500], 'walked days: ' || seen::text;
  -- Each game by its own position, from every starting day.
  foreach d in array array[0, 1, 3, 4, 12, 13, 39, 40, 41, 100, 500] loop
    assert public.repertoire_newest_day(p_position_keys => array['k:walk:rw_' || d]) = t - d, 'own key ' || d;
    assert public.repertoire_newest_day(p_position_keys => array['k:walk:rw_' || d], p_before => t - d + 1) = t - d,
      'own key, before the next day ' || d;
    assert public.repertoire_newest_day(p_position_keys => array['k:walk:rw_' || d], p_before => t - d) is null,
      'own key, before its own day ' || d;
  end loop;
  -- Filters apply to games found by position as well.
  assert public.repertoire_newest_day(p_position_keys => array['k:walk'], p_min_year => 1900,
           p_max_year => extract(year from t - 500)::integer) = t - 500, 'year bound on a position';
  assert public.repertoire_newest_day(p_position_keys => array['k:walk'], p_completed_only => true, p_before => t - 41) = t - 100;
  assert public.repertoire_newest_day(p_position_keys => array['k:walk'], p_live_only => true) is null,
    'none of them is in play';
end;
$$;

-- An unindexed walk: a named line's codes over games with no row, below the
-- backfill floor as well.
insert into public.games (id, round_id, round_slug, tour_id, tour_slug, eco, game_day, status)
select 'uw_' || d, 'r_open', 'r', 't_std', 't', 'A03', pg_temp.today() - d, '1-0'
from unnest(array[0, 2, 9, 30, 200, 700]) d;
do $$
declare
  t constant date := pg_temp.today();
  seen integer[] := '{}';
  day date;
  before date;
begin
  loop
    day := public.repertoire_newest_day(p_before => before, p_position_keys => array['k:nothing'],
                                        p_unindexed_eco_codes => array['A03']);
    exit when day is null;
    seen := seen || (t - day);
    before := day;
  end loop;
  assert seen = array[0, 2, 9, 30, 200, 700], 'unindexed walk: ' || seen::text;
  assert (select array_agg(g.id order by g.id) from public.repertoire_games(array['k:nothing'], null, t - 700, t, array['A03']) g)
    = array['uw_0', 'uw_2', 'uw_200', 'uw_30', 'uw_700', 'uw_9'], 'unindexed games over a long window';
end;
$$;

-- A game whose day changed after it was indexed is found on neither day
-- until it is indexed again: the newest day never names a day that
-- repertoire_games returns nothing for. One game inside the day windows,
-- one in the days before them.
insert into public.games (id, round_id, round_slug, tour_id, tour_slug, eco, game_day, status) values
  ('rm_near', 'r_open', 'r', 't_std', 't', 'A00', pg_temp.today() - 2, '1-0'),
  ('rm_far', 'r_open', 'r', 't_std', 't', 'A00', pg_temp.today() - 60, '1-0');
set local role service_role;
do $$
declare
  t constant date := pg_temp.today();
  result jsonb;
begin
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('rm_near', t - 6, 'A00', array['k:moved:near']),
    pg_temp.index_row('rm_far', t - 90, 'A00', array['k:moved:far'])
  ));
  assert (result ->> 'applied')::integer = 2, result::text;
end;
$$;
reset role;
do $$
declare
  t constant date := pg_temp.today();
begin
  assert public.repertoire_newest_day(p_position_keys => array['k:moved:near']) is null, 'moved game, near';
  assert public.repertoire_newest_day(p_position_keys => array['k:moved:far']) is null, 'moved game, far';
  -- The app reads one day at a time: the game is on neither its old day
  -- nor its new one.
  assert not exists (
    select 1
    from unnest(array[2, 6, 60, 90]) d
    cross join lateral public.repertoire_games(
      array['k:moved:near', 'k:moved:far'], null, t - d, t - d
    ) g
  ), 'moved games on no single day';
end;
$$;
set local role service_role;
do $$
declare
  t constant date := pg_temp.today();
  result jsonb;
begin
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('rm_near', t - 2, 'A00', array['k:moved:near']),
    pg_temp.index_row('rm_far', t - 60, 'A00', array['k:moved:far'])
  ));
  assert (result ->> 'applied')::integer = 2, result::text;
end;
$$;
reset role;
do $$
declare
  t constant date := pg_temp.today();
begin
  assert public.repertoire_newest_day(p_position_keys => array['k:moved:near']) = t - 2, 'indexed again, near';
  assert public.repertoire_newest_day(p_position_keys => array['k:moved:far']) = t - 60, 'indexed again, far';
  assert (select array_agg(id order by id)
          from public.repertoire_games(array['k:moved:near', 'k:moved:far'], null, t - 60, t))
         = array['rm_far', 'rm_near'], 'indexed again, day read';
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. What the indexer is given: live, sweep, backfill.
-- ---------------------------------------------------------------------------
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, fen, last_move, status, pgn,
   last_move_time, eco, game_day, live_ply_count)
values
  ('pd_live', 'r_past', 'r', 't_std', 't', 'fen after e4 e5', 'e7e5', '*',
   '[Event "x"]' || E'\n\n' || '1. e4 e5 *', now() - interval '5 seconds', 'C20',
   pg_temp.today(), 2),
  ('pd_shell', 'r_past', 'r', 't_std', 't', null, null, '*',
   '[Event "x"]' || E'\n\n' || '*', now() - interval '20 seconds', null,
   pg_temp.today(), 0),
  ('pd_null_pgn', 'r_past', 'r', 't_std', 't', null, null, '*',
   null, now() - interval '25 seconds', null, pg_temp.today(), 0),
  ('pd_idle', 'r_past', 'r', 't_std', 't', 'fen', 'e7e5', '1-0',
   '[Event "x"]' || E'\n\n' || '1. e4 e5 1-0', now() - interval '3 hours', 'C20',
   pg_temp.today(), 2);

set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  pending text[];
  row_live record;
  result jsonb;
begin
  -- Not indexed, moved in the last half hour: pending, newest move first.
  select array_agg(p.game_id) into pending
  from public.game_position_index_pending_live(50) p where p.game_id like 'pd\_%';
  assert pending = array['pd_live', 'pd_shell', 'pd_null_pgn'], 'live pending: ' || pending::text;
  select * into row_live from public.game_position_index_pending_live(50) p where p.game_id = 'pd_live';
  assert row_live.pgn like '%1. e4 e5 *' and row_live.eco = 'C20' and row_live.game_day = t,
    'the row carries what the indexer needs';
  assert row_live.is_live and not row_live.gone, 'in play, not gone';
  assert row_live.source_stamp ~ '^2\.\d+\.2\.\d+\.[0-9a-f]{12}\.\d+\.L\.C20#[0-9a-f]{16}$',
    'stamp shape: ' || row_live.source_stamp;
  assert row_live.source_stamp = pg_temp.current_stamp('pd_live'), 'the stamp of the game now';
  assert (select p.source_stamp from public.game_position_index_pending_live(50) p where p.game_id = 'pd_null_pgn')
    ~ '^2\.-1\.0\.\d+\.\.\d+\.L\.#$', 'the stamp of a game with no PGN';
  -- The limit is honoured, and a longer look back reaches the idle game.
  assert (select count(*) from public.game_position_index_pending_live(1)) = 1, 'limit';
  assert exists (select 1 from public.game_position_index_pending_live(50, 1, 600) p
                 where p.game_id = 'pd_idle' and not p.is_live),
    'a ten hour look back';

  -- Indexed with that stamp: no longer pending.
  select public.game_position_index_apply(jsonb_agg(
    pg_temp.index_row(p.game_id, p.game_day, p.eco,
      case p.game_id when 'pd_live' then array['k:start', 'k:e4', 'k:e4e5']
                     when 'pd_shell' then array['k:start'] else '{}' end,
      p.source_stamp, case when p.pgn is null then 'unparsed' else 'ok' end, 1, p.is_live)))
  into result
  from public.game_position_index_pending_live(50) p where p.game_id like 'pd\_%';
  assert result ->> 'applied' = '3', result::text;
  assert (select count(*) from public.game_position_index where game_id like 'pd\_%' and is_live) = 3,
    'three rows in play';
  assert not exists (select 1 from public.game_position_index_pending_live(50) p where p.game_id like 'pd\_%'),
    'nothing pending once indexed';
  assert not exists (select 1 from public.game_position_index_pending_sweep(1000) p where p.game_id like 'pd\_%' and p.game_id <> 'pd_idle'),
    'the sweep leaves games moving now to the live read';
  -- A newer indexer version makes every row pending again.
  assert (select count(*) from public.game_position_index_pending_live(50, 2) p where p.game_id like 'pd\_%') = 3,
    'a newer indexer re-reads';
end;
$$;
reset role;

-- A move arrives.
update public.games
set pgn = '[Event "x"]' || E'\n\n' || '1. e4 e5 2. Nf3 *', fen = 'fen after Nf3',
    last_move = 'g1f3', last_move_time = now() - interval '1 second', live_ply_count = 3
where id = 'pd_live';
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  p record;
  result jsonb;
begin
  select * into p from public.game_position_index_pending_live(50) x where x.game_id = 'pd_live';
  assert p.source_stamp is not null and p.is_live, 'a move makes the game pending';
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('pd_live', t, 'C20', array['k:start', 'k:e4', 'k:e4e5', 'k:nf3'], p.source_stamp, 'ok', 1, p.is_live)));
  assert result ->> 'applied' = '1', result::text;
  assert not exists (select 1 from public.game_position_index_pending_live(50) x where x.game_id = 'pd_live');
  assert (select g.id from public.repertoire_games(array['k:nf3'], null, t, t) g) = 'pd_live', 'found while in play';
end;
$$;
reset role;

-- The relay takes the last move back: a shorter PGN, the same last move time.
update public.games
set pgn = '[Event "x"]' || E'\n\n' || '1. e4 e5 *', fen = 'fen after e4 e5', live_ply_count = 2
where id = 'pd_live';
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  p record;
  result jsonb;
begin
  select * into p from public.game_position_index_pending_live(50) x where x.game_id = 'pd_live';
  assert p.source_stamp is not null, 'a shortened PGN with the same last move time is pending';
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('pd_live', t, 'C20', array['k:start', 'k:e4', 'k:e4e5'], p.source_stamp, 'ok', 1, p.is_live)));
  assert result ->> 'applied' = '1', 'a current read with fewer plies is written: ' || result::text;
  assert (select live_keys from public.game_position_index where game_id = 'pd_live')
    = array[public.repertoire_position_key_hash('k:start'), public.repertoire_position_key_hash('k:e4'),
            public.repertoire_position_key_hash('k:e4e5')], 'the taken back move left no key';
  assert (select position_keys from public.game_position_index where game_id = 'pd_live') = '{}',
    'nothing in the GIN index while in play';
  assert not exists (select 1 from public.repertoire_games(array['k:nf3'], null, t, t)), 'nor a match';
end;
$$;
reset role;

-- A corrected move: the same length, the same last move time, the same ply
-- count, another position.
update public.games
set pgn = '[Event "x"]' || E'\n\n' || '1. e4 e6 *', fen = 'fen after e4 e6'
where id = 'pd_live';
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  p record;
  result jsonb;
begin
  select * into p from public.game_position_index_pending_live(50) x where x.game_id = 'pd_live';
  assert p.source_stamp is not null, 'a corrected move of the same length is pending';
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('pd_live', t, 'C00', array['k:start', 'k:e4', 'k:e4e6'], p.source_stamp, 'ok', 1, p.is_live)));
  assert not exists (select 1 from public.game_position_index_pending_live(50) x where x.game_id = 'pd_live');
end;
$$;
reset role;

-- The game pauses for 40 minutes: still in play (under six hours), and read
-- by the live loop through its row in play although it left the half hour.
update public.games set last_move_time = now() - interval '40 minutes' where id = 'pd_live';
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  p record;
  result jsonb;
begin
  select * into p from public.game_position_index_pending_live(50) x where x.game_id = 'pd_live';
  assert p.source_stamp is not null and p.is_live, 'a paused game in play is still read';
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('pd_live', t, 'C00', array['k:start', 'k:e4', 'k:e4e6'], p.source_stamp, 'ok', 1, p.is_live)));
  assert result ->> 'applied' = '1', result::text;
end;
$$;
reset role;

-- A corrected earlier move that leaves length, last move, ply count and
-- final position alone (a transposition): only the PGN's hash differs. The
-- live read does not see it; the sweep does.
update public.games
set pgn = '[Event "y"]' || E'\n\n' || '1. e4 e6 *'
where id = 'pd_live';
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  p record;
  result jsonb;
begin
  assert not exists (select 1 from public.game_position_index_pending_live(50) x where x.game_id = 'pd_live'),
    'the cheap stamp does not open the PGN';
  select * into p from public.game_position_index_pending_sweep(1000) x where x.game_id = 'pd_live';
  assert p.source_stamp is not null and p.is_live, 'the sweep finds a PGN that changed under the same stamp';
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('pd_live', t, 'C00', array['k:start', 'k:e4', 'k:e4e6'], p.source_stamp, 'ok', 1, p.is_live)));
  assert not exists (select 1 from public.game_position_index_pending_sweep(1000) x where x.game_id = 'pd_live'),
    'and is satisfied by the new stamp';
  -- The sweep also takes games nobody indexed, however long they have been still.
  assert exists (select 1 from public.game_position_index_pending_sweep(1000) x where x.game_id = 'pd_idle'),
    'the sweep takes an unindexed game';
  assert not exists (select 1 from public.game_position_index_pending_live(50) x where x.game_id = 'pd_idle'),
    'which the live read leaves alone';
end;
$$;
reset role;

-- The day and games.eco are part of the stamp: the row copies both.
update public.games set game_day = pg_temp.today() - 1 where id = 'pd_shell';
update public.games set eco = 'A00' where id = 'pd_null_pgn';
set local role service_role;
do $$
begin
  assert exists (select 1 from public.game_position_index_pending_live(50) p where p.game_id = 'pd_shell'),
    'a game that changed day is pending';
  assert exists (select 1 from public.game_position_index_pending_live(50) p where p.game_id = 'pd_null_pgn'),
    'a game whose code arrived is pending';
end;
$$;
reset role;

-- A game that stops for six hours without a result settles: the live read
-- returns it once more, as settled, and the row leaves the live set.
update public.games set last_move_time = now() - interval '6 hours 5 minutes' where id = 'pd_live';
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  p record;
  result jsonb;
  stored public.game_position_index;
begin
  select * into p from public.game_position_index_pending_live(50) x where x.game_id = 'pd_live';
  assert p.source_stamp is not null and not p.is_live, 'an abandoned game is read as settled';
  assert p.source_stamp ~ '\.S\.C20#', 'settled stamp: ' || p.source_stamp;
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('pd_live', t, 'C20', array['k:start', 'k:e4', 'k:e4e6'], p.source_stamp, 'ok', 1, p.is_live)));
  assert result ->> 'applied' = '1', result::text;
  select * into stored from public.game_position_index where game_id = 'pd_live';
  assert not stored.is_live and stored.live_keys is null and cardinality(stored.position_keys) = 3, 'settled';
  assert not exists (select 1 from public.game_position_index_pending_live(50) x where x.game_id = 'pd_live'),
    'and not read again';
  assert (select g.id from public.repertoire_games(array['k:e4e6'], null, t, t) g) = 'pd_live', 'through the GIN index';
end;
$$;
reset role;

-- Backfill: games with no row, newest day first, down to the floor.
insert into public.games (id, round_id, round_slug, tour_id, tour_slug, pgn, eco, game_day, status)
select 'bf_' || d || '_' || n, 'r_open', 'r', 't_std', 't', '1. d4 *', 'A40', pg_temp.today() - d, '1-0'
from unnest(array[4, 5, 30, 95]) d, generate_series(1, 3) n;
-- Everything else of the last 100 days is indexed with its current stamp,
-- so only bf_ games remain.
insert into public.game_position_index
  (game_id, game_day, eco, ply_count, position_keys, source_stamp, parse_status, index_version)
select g.id, g.game_day, g.eco, 0, '{}', pg_temp.current_stamp(g.id), 'ok', 1
from public.games g
where g.id not like 'bf\_%' and g.game_day >= pg_temp.today() - 100
on conflict (game_id) do update set source_stamp = excluded.source_stamp, index_version = 1;

set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  got text[];
  result jsonb;
begin
  -- Newest day first, and no more than asked.
  select array_agg(p.game_id order by p.game_id) into got from public.game_position_index_pending_backfill(4) p;
  assert got = array['bf_4_1', 'bf_4_2', 'bf_4_3'] || (
    select array_agg(x.id order by x.id) from (
      select id from unnest(got) id where id like 'bf\_5\_%'
    ) x
  ) and cardinality(got) = 4, 'four games, day 4 before day 5: ' || got::text;
  -- Empty days in front of the first unindexed game are remembered; days at
  -- or behind it are not.
  assert (select array_agg(t - d.game_day order by d.game_day desc) from public.game_position_index_days d)
    = array[2, 3], 'days found complete: ' || (select array_agg(t - d.game_day order by d.game_day desc) from public.game_position_index_days d)::text;
  -- The row has the stamp the live read would give.
  assert (select p.source_stamp from public.game_position_index_pending_backfill(1) p)
    ~ '^2\.7\.0\.\.\.\d+\.S\.A40#[0-9a-f]{16}$', 'backfill stamp';

  -- Index days 4 and 5; day 30 is next, and the floor keeps day 95 out.
  select public.game_position_index_apply(jsonb_agg(
    pg_temp.index_row(p.game_id, p.game_day, p.eco, array['k:start', 'k:d4'], p.source_stamp, 'ok', 1, p.is_live)))
  into result from public.game_position_index_pending_backfill(6) p;
  assert result ->> 'applied' = '6', result::text;
  select array_agg(p.game_id order by p.game_id) into got from public.game_position_index_pending_backfill(50) p;
  assert got = array['bf_30_1', 'bf_30_2', 'bf_30_3'], 'day 30 next, day 95 is past the floor: ' || got::text;
  select array_agg(p.game_id order by p.game_id) into got from public.game_position_index_pending_backfill(50, 1, 20) p;
  assert got is null, 'a floor of 20 days: ' || got::text;
  select array_agg(p.game_id order by p.game_id) into got from public.game_position_index_pending_backfill(50, 1, 100) p;
  assert got = array['bf_30_1', 'bf_30_2', 'bf_30_3', 'bf_95_1', 'bf_95_2', 'bf_95_3'], 'a floor of 100 days: ' || got::text;

  -- All indexed: nothing is pending, whatever the days table says.
  select public.game_position_index_apply(jsonb_agg(
    pg_temp.index_row(p.game_id, p.game_day, p.eco, array['k:start', 'k:d4'], p.source_stamp, 'ok', 1, p.is_live)))
  into result from public.game_position_index_pending_backfill(50, 1, 100) p;
  assert result ->> 'applied' = '6', result::text;
  for i in 1 .. 20 loop
    assert not exists (select 1 from public.game_position_index_pending_backfill(50, 1, 100)), 'nothing left';
  end loop;
  -- Every day from the day before yesterday down to the floor is now
  -- remembered.
  assert (select count(*) from public.game_position_index_days) = 99,
    'days remembered: ' || (select count(*) from public.game_position_index_days);
  -- A day found complete has its rows current too.
  assert not exists (select 1 from public.game_position_index_days d
                     where d.rows_checked_at is distinct from d.checked_at),
    'rows_checked_at follows checked_at';
  -- A newer indexer starts over: every row is older than it.
  assert (select count(*) from public.game_position_index_pending_backfill(1000, 2, 100) p where p.game_id like 'bf\_%') = 12,
    'a newer indexer re-reads history';
end;
$$;
reset role;

-- A game that appears on a day already found complete is picked up once the
-- day is read again (after six hours), and at once by the sweep when it is
-- recent.
insert into public.games (id, round_id, round_slug, tour_id, tour_slug, pgn, eco, game_day, status)
values ('bf_late', 'r_open', 'r', 't_std', 't', '1. c4 *', 'A10', pg_temp.today() - 10, '1-0');
set local role service_role;
do $$
begin
  assert not exists (select 1 from public.game_position_index_pending_backfill(50) p where p.game_id = 'bf_late'),
    'the day was read moments ago';
  assert exists (select 1 from public.game_position_index_pending_sweep(1000, 1, 10) p where p.game_id = 'bf_late'),
    'a ten day sweep finds it';
end;
$$;
reset role;
update public.game_position_index_days set checked_at = now() - interval '5 hours';
set local role service_role;
do $$
begin
  assert not exists (select 1 from public.game_position_index_pending_backfill(50) p where p.game_id = 'bf_late'),
    'five hours later the day is not read yet';
end;
$$;
reset role;
update public.game_position_index_days set checked_at = now() - interval '7 hours';
set local role service_role;
do $$
begin
  assert exists (select 1 from public.game_position_index_pending_backfill(50) p where p.game_id = 'bf_late'),
    'seven hours later the day is read again';
end;
$$;
reset role;

-- The reviewers' reproductions (D3): the hub rewrites old games without
-- touching last_move_time near now. A pairing shell of five days ago is
-- hydrated with the PGN's own old clock time; a finished game of four days
-- ago has a move corrected, its last move time kept. Neither moves in the
-- live read's half hour.
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, status, pgn, fen, last_move_time, eco, game_day, live_ply_count)
values
  ('x_shell', 'r_past', 'r', 't_std', 't', '*', E'[Event "x"]\n[Result "*"]\n\n*', null, null, null,
   pg_temp.today() - 5, 0),
  ('x_done', 'r_past', 'r', 't_std', 't', '1-0', E'[Event "x"]\n[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 1-0', 'f1',
   now() - interval '4 days', 'C60', pg_temp.today() - 4, 5),
  -- Review 2: a game of ten days ago whose PGN, code and day are corrected.
  ('x_moved', 'r_past', 'r', 't_std', 't', '1-0', E'[Event "x"]\n[Result "1-0"]\n\n1. c4 e5 1-0', 'f4',
   now() - interval '10 days', 'A20', pg_temp.today() - 10, 2);
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  result jsonb;
begin
  select public.game_position_index_apply(jsonb_agg(
    pg_temp.index_row(p.game_id, p.game_day, p.eco, array['k:old:' || p.game_id], p.source_stamp, 'ok', 1, p.is_live)))
  into result
  from public.game_position_index_pending_sweep(1000, 1, 10) p where p.game_id like 'x\_%';
  assert result = '{"received":3,"applied":3,"skipped":0,"declined":[]}'::jsonb, result::text;
end;
$$;
reset role;
update public.games set pgn = E'[Event "x"]\n[Result "0-1"]\n\n1. d4 d5 2. c4 e6 0-1', status = '0-1', fen = 'f2',
  last_move_time = now() - interval '5 days', live_ply_count = 4, live_observed_at = now() where id = 'x_shell';
update public.games set pgn = E'[Event "x"]\n[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bc4 1-0', fen = 'f3',
  live_observed_at = now() where id = 'x_done';
update public.games set pgn = E'[Event "x"]\n[Result "1-0"]\n\n1. d4 Nf6 1-0', fen = 'f5', eco = 'E00',
  game_day = pg_temp.today() - 12, live_observed_at = now() where id = 'x_moved';
-- The backfill read those days moments ago.
insert into public.game_position_index_days (game_day, index_version, checked_at)
select pg_temp.today() - d, 1, now() from unnest(array[4, 5, 12]) d
on conflict (game_day) do update set checked_at = excluded.checked_at;
set local role service_role;
do $$
declare
  got text[];
begin
  assert not exists (select 1 from public.game_position_index_pending_live(500, 1, 30) p where p.game_id like 'x\_%'),
    'the live read does not see them';
  assert not exists (select 1 from public.game_position_index_pending_sweep(500, 1, 2) p where p.game_id like 'x\_%'),
    'nor a two day sweep';
  select array_agg(p.game_id order by p.game_id) into got
  from public.game_position_index_pending_sweep(500) p where p.game_id like 'x\_%';
  assert got = array['x_done', 'x_shell'], 'the seven day sweep finds both: ' || got::text;
  assert not exists (select 1 from public.game_position_index_pending_backfill(1000) p where p.game_id like 'x\_%'),
    'the backfill waits for the recheck';
end;
$$;
reset role;
update public.game_position_index_days set checked_at = now() - interval '7 hours'
where game_day in (pg_temp.today() - 4, pg_temp.today() - 5, pg_temp.today() - 12);
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  got text[];
  result jsonb;
begin
  select array_agg(p.game_id order by p.game_id) into got
  from public.game_position_index_pending_backfill(1000) p where p.game_id like 'x\_%';
  assert got = array['x_done', 'x_moved', 'x_shell'], 'the recheck compares stamps: ' || got::text;
  -- Before it is indexed again, the moved game is found by neither code on
  -- its new day nor its old one: the stale row holds the old code.
  select public.game_position_index_apply(jsonb_agg(
    pg_temp.index_row(p.game_id, p.game_day, p.eco, array['k:new:' || p.game_id], p.source_stamp, 'ok', 1, p.is_live)))
  into result
  from public.game_position_index_pending_backfill(1000) p where p.game_id like 'x\_%';
  assert result = '{"received":3,"applied":3,"skipped":0,"declined":[]}'::jsonb, result::text;
  assert not exists (select 1 from public.game_position_index_pending_sweep(500, 1, 30) p where p.game_id like 'x\_%'),
    'nothing left for the sweep';
  assert not exists (select 1 from public.game_position_index_pending_backfill(1000) p where p.game_id like 'x\_%'),
    'nor for the backfill';
end;
$$;
reset role;
do $$
declare
  t constant date := pg_temp.today();
  got text[];
begin
  got := pg_temp.ids(array(select g from public.repertoire_games(
    array['k:new:x_shell', 'k:new:x_done', 'k:new:x_moved'], null, t - 12, t) g));
  assert got = array['x_done', 'x_moved', 'x_shell'], 'the new positions: ' || got::text;
  assert not exists (select 1 from public.repertoire_games(
    array['k:old:x_shell', 'k:old:x_done', 'k:old:x_moved'], null, t - 12, t)), 'no old position';
  assert pg_temp.ids(array(select g from public.repertoire_games(null, array['E00'], t - 12, t - 12) g))
    = array['x_moved'], 'the new code on the new day';
  assert not exists (select 1 from public.repertoire_games(null, array['A20'], t - 12, t)), 'not the old code';
  assert (select game_day from public.game_position_index where game_id = 'x_moved') = t - 12, 'the new day';
  assert (select ply_count from public.game_position_index where game_id = 'x_shell') = 0
     and (select source_stamp from public.game_position_index where game_id = 'x_shell') = pg_temp.current_stamp('x_shell'),
    'the hydrated shell has its current stamp';
end;
$$;

-- Days past the floor. A row written while its day was inside the 90 days
-- was never read again once the day left them, so a game rewritten after
-- that matched by its old keys for good. The backfill now re-checks the
-- rows of each such day once a week: a rewritten row is read again, a row
-- whose game is gone is blanked, and a game with no row there is left
-- without one (the reads find it by games.eco). That re-check only says the
-- day's rows are current, so a backfill whose floor reaches the day still
-- looks for its games with no row.
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, status, pgn, fen, last_move_time, eco, game_day, live_ply_count)
values
  ('past_rw', 'r_past', 'r', 't_std', 't', '1-0', E'[Event "p"]\n[Result "1-0"]\n\n1. e4 c5 1-0', 'p1',
   now() - interval '120 days', 'B20', pg_temp.today() - 120, 2),
  ('past_none', 'r_past', 'r', 't_std', 't', '1-0', E'[Event "p"]\n[Result "1-0"]\n\n1. d4 d5 1-0', 'p2',
   now() - interval '120 days', 'D00', pg_temp.today() - 120, 2),
  ('past_gone', 'r_past', 'r', 't_std', 't', '1-0', E'[Event "p"]\n[Result "1-0"]\n\n1. c4 c5 1-0', 'p3',
   now() - interval '120 days', 'A30', pg_temp.today() - 120, 2);
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  result jsonb;
begin
  -- Written while the day was inside the window.
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('past_rw', t - 120, 'B20', array['k:start', 'k:past:sicilian']),
    pg_temp.index_row('past_gone', t - 120, 'A30', array['k:start', 'k:past:english'])));
  assert result ->> 'applied' = '2', result::text;
end;
$$;
reset role;
-- The day was last found complete six days ago, then left the window; the
-- hub rewrites one game (a corrected move and code) and deletes another.
insert into public.game_position_index_days (game_day, index_version, checked_at, rows_checked_at)
values (pg_temp.today() - 120, 1, now() - interval '6 days', now() - interval '6 days');
update public.games set pgn = E'[Event "p"]\n[Result "1-0"]\n\n1. e4 c6 1-0', fen = 'p1b', eco = 'B10',
  live_observed_at = now() where id = 'past_rw';
delete from public.games where id = 'past_gone';
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
begin
  assert not exists (select 1 from public.game_position_index_pending_backfill(1000) p where p.game_id like 'past\_%'),
    'six days after its last check the day is not read';
  assert not exists (select 1 from public.game_position_index_pending_sweep(1000, 1, 30) p where p.game_id like 'past\_%'),
    'nor by the longest sweep';
  assert pg_temp.ids(array(select g from public.repertoire_games(array['k:past:sicilian'], null, t - 120, t - 120) g))
    = array['past_rw'], 'until then the stale row answers for its old keys';
end;
$$;
reset role;
update public.game_position_index_days
   set checked_at = now() - interval '7 days 1 minute', rows_checked_at = now() - interval '7 days 1 minute'
 where game_day = pg_temp.today() - 120;
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  got text[];
  result jsonb;
begin
  select array_agg(p.game_id || case when p.gone then ':gone' else '' end order by p.game_id) into got
  from public.game_position_index_pending_backfill(1000) p where p.game_id like 'past\_%';
  assert got = array['past_gone:gone', 'past_rw'],
    'a week later: the rewritten row and the orphan, not the game with no row: ' || got::text;

  select public.game_position_index_apply(jsonb_agg(
    case
      when p.gone then jsonb_build_object(
        'game_id', p.game_id, 'game_day', null, 'eco', null, 'ply_count', 0,
        'position_keys', '[]'::jsonb, 'source_stamp', 'orphan', 'parse_status', 'orphan',
        'index_version', 1, 'is_live', false)
      else pg_temp.index_row(p.game_id, p.game_day, p.eco, array['k:start', 'k:past:caro'],
        p.source_stamp, 'ok', 1, p.is_live)
    end))
  into result
  from public.game_position_index_pending_backfill(1000) p where p.game_id like 'past\_%';
  assert result ->> 'applied' = '2', result::text;
  assert not exists (select 1 from public.game_position_index_pending_backfill(1000) p where p.game_id like 'past\_%'),
    'done';
  assert (select d.rows_checked_at = now() and d.checked_at = now() - interval '7 days 1 minute'
          from public.game_position_index_days d where d.game_day = t - 120),
    'only the rows were found current';

  assert pg_temp.ids(array(select g from public.repertoire_games(array['k:past:caro'], null, t - 120, t - 120) g))
    = array['past_rw'], 'the new position';
  assert not exists (select 1 from public.repertoire_games(array['k:past:sicilian'], null, t - 120, t - 120)),
    'not the old one';
  assert pg_temp.ids(array(select g from public.repertoire_games(null, array['B10'], t - 120, t - 120) g))
    = array['past_rw'], 'the new code';
  assert (select parse_status from public.game_position_index where game_id = 'past_gone') = 'orphan', 'blanked';
  assert not exists (select 1 from public.game_position_index where game_id = 'past_none'), 'no row made';
  assert pg_temp.ids(array(select g from public.repertoire_games(null, null, t - 120, t - 120, array['D00']) g))
    = array['past_none'], 'the game with no row, by games.eco';
  assert exists (select 1 from public.game_position_index_pending_backfill(1000, 1, 130) p where p.game_id = 'past_none'),
    'a floor that reaches the day still fills it';
end;
$$;
reset role;

-- A deleted game (D5): its row is blanked as an 'orphan', never deleted.
-- One settled row, one in play.
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, status, pgn, fen, last_move_time, eco, game_day, live_ply_count)
values
  ('or_gone', 'r_past', 'r', 't_std', 't', '1-0', '1. e4 c6 1-0', 'o1', now() - interval '1 day', 'B12', pg_temp.today() - 1, 2),
  ('or_live', 'r_past', 'r', 't_std', 't', '*', '1. e4 c6 *', 'o2', now() - interval '1 minute', 'B12', pg_temp.today(), 2);
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  result jsonb;
begin
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('or_gone', t - 1, 'B12', array['k:start', 'k:caro']),
    pg_temp.index_row('or_live', t, 'B12', array['k:start', 'k:caro'], p_live => true)));
  assert result ->> 'applied' = '2', result::text;
end;
$$;
reset role;
delete from public.games where id in ('or_gone', 'or_live');
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  p record;
  result jsonb;
  orphan jsonb;
  stored public.game_position_index;
begin
  assert not exists (select 1 from public.repertoire_games(array['k:caro'], array['B12'], t - 1, t)),
    'reads never return a deleted game';
  select * into p from public.game_position_index_pending_sweep(1000) x where x.game_id = 'or_gone';
  assert p.gone and p.source_stamp = 'orphan' and p.pgn is null and not p.is_live, 'the sweep finds the orphan';
  assert exists (select 1 from public.game_position_index_pending_sweep(1000) x where x.game_id = 'or_live' and x.gone),
    'and the one in play';
  assert (select count(*) from public.game_position_index_pending_backfill(1000) x
          where x.game_id in ('or_gone', 'or_live') and x.gone) = 2, 'the backfill finds both';
  assert (select array_agg(x.game_id) from public.game_position_index_pending_live(1000) x where x.gone)
    = array['or_live'], 'the live read finds the row in play';

  -- The row the edge function builds for a gone game.
  select jsonb_agg(jsonb_build_object(
    'game_id', id, 'game_day', null, 'eco', null, 'ply_count', 0, 'position_keys', '[]'::jsonb,
    'source_stamp', 'orphan', 'parse_status', 'orphan', 'index_version', 1, 'is_live', false))
  into orphan from unnest(array['or_gone', 'or_live', 'ra_mirror', 'never_was']) id;
  result := public.game_position_index_apply(orphan);
  assert result = '{"received":4,"applied":2,"skipped":2,"declined":["never_was","ra_mirror"]}'::jsonb,
    'an orphan row only for a gone game with a row: ' || result::text;
  select * into stored from public.game_position_index where game_id = 'or_live';
  assert stored.parse_status = 'orphan' and stored.game_day is null and stored.eco is null
     and stored.ply_count = 0 and stored.position_keys = '{}' and stored.live_keys is null
     and not stored.is_live and stored.source_stamp = 'orphan', 'blanked';
  assert (select parse_status from public.game_position_index where game_id = 'ra_mirror') = 'ok', 'a live game keeps its row';
  assert not exists (select 1 from public.game_position_index where game_id = 'never_was'), 'no row made';
  assert not exists (select 1 from public.game_position_index_pending_sweep(1000) x where x.gone), 'sweep: done';
  assert not exists (select 1 from public.game_position_index_pending_backfill(1000) x where x.gone), 'backfill: done';
  assert not exists (select 1 from public.game_position_index_pending_live(1000) x where x.gone), 'live: done';
  assert public.game_position_index_apply(orphan) ->> 'applied' = '2', 'the same orphans again';
end;
$$;
reset role;
-- The id comes back: the orphan row is replaced like any stale row.
insert into public.games
  (id, round_id, round_slug, tour_id, tour_slug, status, pgn, fen, last_move_time, eco, game_day, live_ply_count)
values ('or_gone', 'r_past', 'r', 't_std', 't', '1-0', '1. e4 c6 1-0', 'o1', now() - interval '1 day', 'B12', pg_temp.today() - 1, 2);
set local role service_role;
do $$
declare
  t constant date := (now() at time zone 'UTC')::date;
  p record;
  result jsonb;
begin
  select * into p from public.game_position_index_pending_sweep(1000) x where x.game_id = 'or_gone';
  assert not p.gone and p.source_stamp = pg_temp.current_stamp('or_gone'), 'the game again';
  result := public.game_position_index_apply(jsonb_build_array(
    pg_temp.index_row('or_gone', t - 1, 'B12', array['k:start', 'k:caro'], p.source_stamp)));
  assert result ->> 'applied' = '1', result::text;
  assert pg_temp.ids(array(select g from public.repertoire_games(array['k:caro'], null, t - 1, t) g)) = array['or_gone'],
    'found again';
end;
$$;
reset role;

-- ---------------------------------------------------------------------------
-- 7. The cron entry point starts the function only when there is work and no
--    loop of that mode runs, with the stream token and a short timeout, and
--    never raises on a failed request.
-- ---------------------------------------------------------------------------
-- A run claimed by one call is not taken by another until it is released or
-- its time runs out.
set local role service_role;
do $$
declare
  expires timestamptz;
begin
  assert public.game_position_index_claim('live', 'run-a', 30), 'first claim';
  assert not public.game_position_index_claim('live', 'run-b', 30), 'a second run is refused';
  assert public.game_position_index_claim(' LIVE ', 'run-a', 30), 'the holder renews';
  assert public.game_position_index_claim('sweep', 'run-b', 30), 'modes are separate';
  perform public.game_position_index_release('live', 'run-b');
  assert not public.game_position_index_claim('live', 'run-b', 30), 'only the holder releases';
  perform public.game_position_index_release('live', 'run-a');
  assert public.game_position_index_claim('live', 'run-b', 30), 'released';
  update public.game_position_index_runs set expires_at = now() - interval '1 second' where mode = 'live';
  assert public.game_position_index_claim('live', 'run-c', 30), 'expired';
  assert (select run_id from public.game_position_index_runs where mode = 'live') = 'run-c';
  -- The time is clamped to 5..600 seconds.
  assert public.game_position_index_claim('backfill', 'run-d', 1);
  select expires_at into expires from public.game_position_index_runs where mode = 'backfill';
  assert expires = now() + interval '5 seconds', 'at least five seconds';
  assert public.game_position_index_claim('backfill', 'run-d', 100000);
  select expires_at into expires from public.game_position_index_runs where mode = 'backfill';
  assert expires = now() + interval '600 seconds', 'at most ten minutes';
  begin
    perform public.game_position_index_claim('everything', 'run-e', 30);
    raise exception 'an unknown mode must be refused';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.game_position_index_claim('live', '  ', 30);
    raise exception 'a blank run id must be refused';
  exception when invalid_parameter_value then null;
  end;
  perform public.game_position_index_release('live', 'run-c');
  perform public.game_position_index_release('sweep', 'run-b');
  perform public.game_position_index_release('backfill', 'run-d');
  assert not exists (select 1 from public.game_position_index_runs where expires_at > now()), 'all released';
end;
$$;
reset role;

do $$
declare
  call record;
begin
  assert (select count(*) from cron.job where jobname like 'index-game-positions-%') = 3, 'three jobs, scheduled twice';
  assert (select count(*) from cron.job where jobname = 'index-game-positions-live'
            and schedule = '* * * * *'
            and command = $c$select public.kick_index_game_positions('live')$c$) = 1, 'the live job';
  assert (select count(*) from cron.job where jobname = 'index-game-positions-backfill'
            and schedule = '*/2 * * * *'
            and command = $c$select public.kick_index_game_positions('backfill')$c$) = 1, 'the backfill job';
  assert (select count(*) from cron.job where jobname = 'index-game-positions-sweep'
            and schedule = '3-59/10 * * * *'
            and command = $c$select public.kick_index_game_positions('sweep')$c$) = 1, 'the sweep job';

  delete from net.calls;
  insert into public.vault_stand_in values ('live_dispatch_token', 'token-for-the-test')
    on conflict (name) do update set secret = excluded.secret;
  -- Work for every mode: a game moving now, a game of yesterday nobody indexed.
  insert into public.games (id, round_id, round_slug, tour_id, tour_slug, pgn, status, last_move_time, eco, game_day)
  values ('kick_live', 'r_past', 'r', 't_std', 't', '1. e4 *', '*', now() - interval '10 seconds', 'B00', pg_temp.today()),
         ('kick_old', 'r_open', 'r', 't_std', 't', '1. d4 1-0', '1-0', null, 'A40', pg_temp.today() - 1);

  perform public.kick_index_game_positions('live');
  select * into call from net.calls order by id desc limit 1;
  assert (select count(*) from net.calls) = 1, 'one request';
  assert call.url = 'https://oelbsuggrzyqwzmvidju.supabase.co/functions/v1/index-game-positions', call.url;
  assert call.body = '{"mode":"live"}'::jsonb, call.body::text;
  assert call.headers ->> 'x-stream-token' = 'token-for-the-test', 'the stream token';
  assert call.headers ->> 'Content-Type' = 'application/json';
  assert call.timeout_milliseconds = 5000, 'live timeout: ' || call.timeout_milliseconds;

  -- The URL can be moved without a migration.
  insert into public.vault_stand_in values ('index_game_positions_url', 'https://example.test/fn');
  perform public.kick_index_game_positions(' Backfill ');
  select * into call from net.calls order by id desc limit 1;
  assert call.url = 'https://example.test/fn' and call.body = '{"mode":"backfill"}'::jsonb, 'backfill: ' || call.body::text;
  assert call.timeout_milliseconds = 5000, 'backfill timeout';
  perform public.kick_index_game_positions('sweep');
  select * into call from net.calls order by id desc limit 1;
  assert call.body = '{"mode":"sweep"}'::jsonb, 'sweep: ' || call.body::text;
  assert call.timeout_milliseconds = 5000, 'sweep timeout';
  assert (select count(*) from net.calls) = 3;

  -- A loop of the mode running: no request, though there is work.
  delete from net.calls;
  perform public.game_position_index_claim('live', 'running', 30);
  perform public.kick_index_game_positions('live');
  assert (select count(*) from net.calls) = 0, 'a live loop is running';
  perform public.kick_index_game_positions('sweep');
  assert (select count(*) from net.calls) = 1, 'another mode is not held up';
  perform public.game_position_index_release('live', 'running');
  perform public.kick_index_game_positions('live');
  assert (select count(*) from net.calls) = 2, 'released: the live request goes';

  -- No work: no request.
  delete from net.calls;
  update public.games set last_move_time = now() - interval '2 hours'
    where last_move_time >= now() - interval '31 minutes';
  insert into public.game_position_index
    (game_id, game_day, eco, ply_count, position_keys, source_stamp, parse_status, index_version)
  select g.id, g.game_day, g.eco, 0, '{}', pg_temp.current_stamp(g.id), 'ok', 1
  from public.games g
  on conflict (game_id) do update set source_stamp = excluded.source_stamp, index_version = 1;
  perform public.kick_index_game_positions('live');
  assert (select count(*) from net.calls) = 0, 'nothing moved: no live request';
  perform public.kick_index_game_positions('backfill');
  perform public.kick_index_game_positions('sweep');
  assert (select count(*) from net.calls) = 0, 'everything indexed: no backfill or sweep request';

  begin
    perform public.kick_index_game_positions('everything');
    raise exception 'an unknown mode must be refused';
  exception when invalid_parameter_value then null;
  end;
end;
$$;

-- A request that fails must not fail the cron job.
create or replace function net.http_post(
  url text, body jsonb default '{}'::jsonb, params jsonb default '{}'::jsonb,
  headers jsonb default '{}'::jsonb, timeout_milliseconds integer default 5000
) returns bigint language plpgsql as $$
begin
  raise exception 'pg_net is down';
end;
$$;
do $$
begin
  update public.games set last_move_time = now() where id = 'pd_live';
  perform public.kick_index_game_positions('live');
end;
$$;

rollback;

\echo game_position_index.sql: all checks passed

-- =====================================================================
-- Repertoire alerts (20261209130000 + 20261209210000): subscriptions
-- merge across sessions, the support probe writes nothing, and the
-- queue counts the standout game's own entry. Stand-ins for auth, the
-- device registry and the outbox (the fixture above has the games and
-- index machinery), then the migrations, then checks in
-- begin...rollback.
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key);
create or replace function auth.uid() returns uuid
language sql stable as $$
  select nullif(current_setting('test.uid', true), '')::uuid;
$$;
create schema if not exists admin_portal;
create table if not exists admin_portal.devices (
  user_id uuid, app_version text, timezone text, last_seen_at timestamptz
);
create table if not exists public.user_timezones (
  user_id uuid primary key, timezone text, checked_at timestamptz
);
create table if not exists public.prep_profile_watches (
  user_id uuid, utc_offset_minutes smallint
);
create table if not exists public.notification_outbox (
  id uuid primary key default gen_random_uuid(),
  event_type text not null,
  payload jsonb not null default '{}'::jsonb,
  dedupe_key text not null unique,
  status text not null default 'pending',
  created_at timestamptz not null default now()
);
create table if not exists public.user_notification_preferences (
  user_id uuid primary key
);
create or replace function public.reader_timezones(
    p_user_ids uuid[] default null)
returns table (user_id uuid, timezone text)
language sql stable set search_path = '' as $$
  select distinct on (d.user_id) d.user_id, d.timezone
  from admin_portal.devices d
  where d.timezone is not null
    and (p_user_ids is null or d.user_id = any (p_user_ids))
  order by d.user_id, d.last_seen_at desc nulls last;
$$;

\ir ../migrations/20261209130000_repertoire_alerts.sql
\ir ../migrations/20261209210000_repertoire_alerts_finalize.sql
\ir ../migrations/20261209220000_repertoire_entry_counts.sql

begin;

do $$
declare
  v_user constant uuid := '11111111-1111-1111-1111-111111111111';
  v_king constant text :=
    'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -';
  v_queen constant text :=
    'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq -';
  r record;
begin
  insert into auth.users values (v_user);
  perform set_config('test.uid', v_user::text, true);

  -- Two sessions, two criteria sets: the second write must not wipe the
  -- first session's keys or codes.
  perform public.set_repertoire_alerts(true, array['C50'], 'all', 0, 3500,
    array[v_king], '{}');
  perform public.set_repertoire_alerts(true, array['B90'], 'rapid', 2500, 3500,
    array[v_queen], '{}');
  select * into r from public.repertoire_alerts where user_id = v_user;
  assert r.enabled, 'first subscription must be on';
  assert cardinality(r.eco_codes) = 2
    and 'B90' = any (r.eco_codes) and 'C50' = any (r.eco_codes),
    'eco codes from both sessions must merge: ' || r.eco_codes::text;
  assert cardinality(r.position_keys) = 2
    and v_king = any (r.position_keys) and v_queen = any (r.position_keys),
    'position keys from both sessions must merge';
  assert r.pace = 'rapid' and r.min_rating = 2500,
    'scalar preferences come from the latest write';

  -- An alerts-off write (the shape the old probe sent) stops the pushes
  -- but keeps the criteria for the next Notify me anywhere.
  perform public.set_repertoire_alerts(false, '{}', 'all', 0, 3500, '{}', '{}');
  select * into r from public.repertoire_alerts where user_id = v_user;
  assert not r.enabled, 'alerts off must store off';
  assert cardinality(r.position_keys) = 2,
    'alerts off must not erase stored criteria';

  -- The support probe answers true and writes nothing.
  assert public.repertoire_alerts_supported(), 'supported probe must answer';
  select * into r from public.repertoire_alerts where user_id = v_user;
  assert not r.enabled and cardinality(r.position_keys) = 2,
    'the probe must not change the row';

  -- Turning back on with one key re-enables with the union kept.
  perform public.set_repertoire_alerts(true, '{}', 'all', 0, 3500,
    array[v_king], '{}');
  select * into r from public.repertoire_alerts where user_id = v_user;
  assert r.enabled and cardinality(r.position_keys) = 2,
    're-enabling must keep the merged criteria';

  -- A subscription with no criteria at all is stored off.
  perform set_config('test.uid', '22222222-2222-2222-2222-222222222222', true);
  insert into auth.users values ('22222222-2222-2222-2222-222222222222');
  perform public.set_repertoire_alerts(true, '{}', 'all', 0, 3500, '{}', '{}');
  select * into r from public.repertoire_alerts
    where user_id = '22222222-2222-2222-2222-222222222222';
  assert not r.enabled, 'no criteria must store off';
end;
$$;

do $$
declare
  v_user constant uuid := '33333333-3333-3333-3333-333333333333';
  v_sozin constant text :=
    'rnbqkbnr/pp1ppppp/8/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq -';
  v_zone text;
  v_today date := (now() at time zone 'utc')::date;
  v_queued integer;
  p jsonb;
  g record;
begin
  -- A zone where it is evening right now, whatever the test clock says.
  select name into v_zone from pg_catalog.pg_timezone_names
  where extract(hour from now() at time zone name) between 19 and 22
  order by name limit 1;
  assert v_zone is not null, 'an evening zone must exist';

  insert into auth.users values (v_user);
  insert into admin_portal.devices values
    (v_user, '40.1.0+4131', v_zone, now());
  insert into public.group_broadcasts (id, name, time_control)
    values ('gb-alerts', 'Alerts Open', 'rapid');
  insert into public.tours (id, name, group_broadcast_id)
    values ('tour-alerts', 'Alerts Open', 'gb-alerts');
  insert into public.rounds (id, tour_id, name, starts_at)
    values ('round-alerts', 'tour-alerts', 'Round 1', now() - interval '2 hours');

  perform set_config('test.uid', v_user::text, true);
  perform public.set_repertoire_alerts(true, array['C50'], 'all', 0, 3500,
    array[v_sozin], '{}');

  -- Three games reach the Sozin position (the top-rated and the upset
  -- among them); five weaker Italian games reach the subscription by
  -- ECO only. The repertoire total is 8; the standout's entry is 3.
  for g in
    select * from (values
      ('soz-win', '1-0', 'B87', 'Sozin Attack', 2400, 2600, 30),
      ('soz-draw', '1/2-1/2', 'B87', 'Sozin Attack', 2500, 2500, 20),
      ('soz-loss', '0-1', 'B87', 'Sozin Attack', 2300, 2350, 10),
      ('ita-1', '1-0', 'C50', 'Italian Game', 2400, 2500, 40),
      ('ita-2', '1/2-1/2', 'C50', 'Italian Game', 2400, 2500, 35),
      ('ita-3', '0-1', 'C50', 'Italian Game', 2400, 2500, 25),
      ('ita-4', '1/2-1/2', 'C50', 'Italian Game', 2400, 2500, 15),
      ('ita-5', '1-0', 'C50', 'Italian Game', 2400, 2500, 5)
    ) v(id, status, eco, opening, wr, br, minutes_ago)
  loop
    insert into public.games (
      id, round_id, round_slug, tour_id, tour_slug, name, players,
      player_white, player_black, last_move, status, eco, opening_name,
      game_day, last_move_time, live_ply_count)
    values (
      g.id, 'round-alerts', 'round-alerts', 'tour-alerts', 'tour-alerts',
      g.id,
      jsonb_build_array(
        jsonb_build_object('title', 'GM', 'rating', g.wr),
        jsonb_build_object('title', 'GM', 'rating', g.br)),
      'White ' || g.id, 'Black ' || g.id, 'e4', g.status, g.eco, g.opening,
      v_today, now() - make_interval(mins => g.minutes_ago), 80);
    insert into public.game_position_index (
      game_id, game_day, eco, ply_count, position_keys, live_keys,
      is_live, source_stamp, parse_status, index_version, indexed_at)
    values (
      g.id, v_today, g.eco, 40,
      case when g.eco = 'B87'
        then array[public.repertoire_position_key_hash(
             'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -'),
           public.repertoire_position_key_hash(v_sozin)]
        else '{}'::bigint[] end,
      null, false, 'test', 'ok',
      public.game_position_index_version(), now());
  end loop;

  v_queued := public.queue_repertoire_pushes();
  assert v_queued = 1, 'the evening run must queue one digest, got ' || v_queued;
  select payload into p from public.notification_outbox
    where event_type = 'repertoire_digest'
      and payload->>'user_id' = v_user::text;
  assert p is not null, 'a repertoire_digest row must exist';
  assert (p->>'games')::int = 8,
    'the repertoire total counts every entry: ' || (p->>'games');
  assert (p->>'top_games')::int = 3,
    'the standout entry count must be 3, got ' || coalesce(p->>'top_games', 'null');
  assert p->>'top_opening' = 'Sozin Attack',
    'the standout opening must be the Sozin game''s: ' || coalesce(p->>'top_opening', 'null');
  assert p->>'upset_game_id' = 'soz-win',
    'the upset must be the 2400-over-2600 Sozin game';
  assert p->>'upset_opening' = 'Sozin Attack',
    'the upset scope must be its own game''s opening';
  assert (p->>'upset_games')::int = 3,
    'the upset entry count must be 3, got ' || coalesce(p->>'upset_games', 'null');
  assert p->>'top_position_key' = v_sozin or p->>'upset_position_key' = v_sozin,
    'the featured tap key must be the Sozin position';

  -- A second run in the same evening queues nothing more.
  v_queued := public.queue_repertoire_pushes();
  assert v_queued = 0, 'the four-hour guard must hold, got ' || v_queued;
  assert (select count(*) from public.notification_outbox
    where event_type = 'repertoire_digest'
      and payload->>'user_id' = v_user::text) = 1,
    'exactly one digest may be queued';
end;
$$;

rollback;

\echo repertoire alerts checks passed
