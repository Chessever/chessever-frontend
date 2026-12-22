-- Disposable PostgreSQL 15+ database only; creates cut-down saved-game tables,
-- applies the rollback file (the old functions), the migration, then the
-- rollback and the migration again.
--   createdb saved_event_test
--   psql -d saved_event_test -X -v ON_ERROR_STOP=1 -f supabase/tests/saved_game_pairing_events.sql
\set ON_ERROR_STOP on
set client_min_messages = warning;

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

-- Stand-ins for the header parsers of 20260603171011 (not under test).
create function public.usa_md_int(p text) returns int language sql immutable set search_path = '' as
  $$ select case when p ~ '^[0-9]{1,5}$' then p::int end $$;
create function public.usa_md_result(p text) returns char(1) language sql immutable set search_path = '' as
  $$ select case p when '1-0' then 'W' when '0-1' then 'B' when '1/2-1/2' then 'D' end $$;
create function public.usa_md_date(p text) returns date language sql immutable set search_path = '' as
  $$ select case when p ~ '^\d{4}\.\d{2}\.\d{2}$' then replace(p, '.', '-')::date end $$;
create function public.usa_md_eco(p text) returns text language sql immutable set search_path = '' as $$ select p $$;
create function public.usa_md_tc(p_tc text, p_cat text) returns text language sql immutable set search_path = '' as $$ select p_cat $$;

create table public.user_folders (id uuid primary key, user_id uuid, is_liked_games boolean not null default false);
create table public.user_saved_analyses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null, folder_id uuid not null, title text not null default 't',
  source_game_id text, source_tournament_id text, chess_game jsonb not null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  white_elo int, black_elo int, avg_elo int, result char(1), game_date date, eco text,
  time_control text, white_name text, black_name text, event text);
create table public.user_saved_analysis_live_finishes (
  analysis_id uuid primary key references public.user_saved_analyses(id) on delete cascade,
  game_id text not null, outcome text not null, previous_chess_game jsonb not null,
  game_plies int not null default 0, finished_at timestamptz not null default now(), written_hash text);
create function public.touch() returns trigger language plpgsql as $$ begin new.updated_at := clock_timestamp(); return new; end $$;

\ir ../rollbacks/20261222150000_normalize_saved_game_pairing_events_rollback.sql
create trigger trg_usa_set_filter_columns before insert or update of chess_game
  on public.user_saved_analyses for each row execute function public.usa_set_filter_columns();
create trigger touch before update on public.user_saved_analyses for each row execute function public.touch();
alter table public.user_saved_analyses enable row level security;
create policy own on public.user_saved_analyses for all to authenticated
  using (user_id = nullif(current_setting('request.jwt.claim.sub', true), '')::uuid);
grant select, insert, update on public.user_saved_analyses to authenticated;
revoke all on function public.finish_live_saved_game(uuid, timestamptz, text, text, jsonb, integer) from public;
grant execute on function public.finish_live_saved_game(uuid, timestamptz, text, text, jsonb, integer) to service_role;

create function pg_temp.g(p_event text, p_white text, p_black text, p_more jsonb default '{}', p_result text default '1-0')
returns jsonb language sql as $$
  select jsonb_build_object('id', 'g', 'm', '[{"s":"e4"}]'::jsonb, 'md',
    jsonb_build_object('Event', p_event, 'White', p_white, 'Black', p_black, 'Result', p_result) || p_more) $$;
create function pg_temp.id(n int) returns uuid language sql immutable as
  $$ select ('00000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
insert into public.user_folders values (pg_temp.id(900), pg_temp.id(800), true);

-- Rows saved before the migration.
insert into public.user_saved_analyses (id, user_id, folder_id, source_tournament_id, chess_game)
select pg_temp.id(n), pg_temp.id(800), pg_temp.id(900), sti, g from (values
  (1, 'tour', pg_temp.g('Round 4: Aa, B - Cc, D', 'Aa, B', 'Cc, D', '{"BroadcastName":"Masters | Open"}')),
  (2, null, pg_temp.g('Тур 2: Аа, Б - Вв, Г', 'Аа, Б', 'Вв, Г', '{"ChessEverTourName":"Мемориал"}')),
  (3, 'Round 1: Aa, B - Cc, D', pg_temp.g('Round 1: Aa, B - Cc, D', 'Aa, B', 'Cc, D', '{"BroadcastName":"Cup","ChessEverTourId":"T1"}')),
  (4, 'Round 1: Aa, B - Cc, D', pg_temp.g('Real Open', 'Aa, B', 'Cc, D', '{"BroadcastName":"Real Open 2026"}')),
  -- Left alone: no header names a tournament.
  (5, null, pg_temp.g('King''s Indian: Chapter 2 - Line 5', 'Chapter 2', 'Line 5')),
  (6, 'Round 9: Aa, B - Cc, D', pg_temp.g('Round 9: Aa, B - Cc, D', 'Aa, B', 'Cc, D')),
  (7, null, pg_temp.g('Round 9: Aa, B - Cc, D', 'Aa, B', 'Cc, D', '{"BroadcastName":"Round 9: Aa, B - Cc, D"}')),
  -- Left alone: real names.
  (8, null, pg_temp.g('Speed Chess Championship: Final', 'Aa, B', 'Cc, D', '{"BroadcastName":"Other"}')),
  (9, null, pg_temp.g('Bundesliga: Dresden - Bremen', 'Aa, B', 'Cc, D', '{"BroadcastName":"Other"}')),
  (10, null, pg_temp.g('Game 1: Aa, B - Cc, D', 'Aa, B', 'Cc, D', '{"BroadcastName":"Finished"}'))
) v(n, sti, g);
insert into public.user_saved_analysis_live_finishes (analysis_id, game_id, outcome, previous_chess_game, written_hash)
select id, 'g10', 'extended', jsonb_set(chess_game, '{md,Result}', '"*"'), md5(chess_game::text)
from public.user_saved_analyses where id = pg_temp.id(10);
create temp table before_rows as select * from public.user_saved_analyses;
create temp table before_finishes as select * from public.user_saved_analysis_live_finishes;

\ir ../migrations/20261222150000_normalize_saved_game_pairing_events.sql

do $$ begin
  assert (select bool_and(b = a) from public.user_saved_analyses a join before_rows b using (id)), 'the migration alone changes no row';
  assert not has_function_privilege('authenticated', 'public.saved_event_repair_run(integer,integer)', 'execute');
  assert not has_function_privilege('service_role', 'public.saved_event_repair_revert(integer)', 'execute');
  assert not has_table_privilege('authenticated', 'public.saved_analysis_event_repairs', 'select');
  assert has_function_privilege('authenticated', 'public.usa_normalize_saved_event(jsonb)', 'execute');
  assert (public.saved_event_repair_preview(0) ->> 'rows')::int = 5, public.saved_event_repair_preview(0)::text;
  assert (public.saved_event_repair_preview(0) ->> 'labels_left_unnamed')::int = 3;
end $$;

-- Backfill in two batches, one transaction each; a third finds nothing.
select public.saved_event_repair_run(1, 3);
select public.saved_event_repair_run(2, 200);
do $$ declare v jsonb; begin
  v := public.saved_event_repair_run(3, 200);
  assert (v ->> 'rows')::int = 0, v::text;
end $$;
do $$ declare v text; begin
  select string_agg(coalesce(event, '-') || '/' || coalesce(source_tournament_id, '-'), ';' order by id) into v from public.user_saved_analyses;
  assert v = 'Masters | Open/tour;Мемориал/-;Cup/T1;Real Open/-;King''s Indian: Chapter 2 - Line 5/-;'
    || 'Round 9: Aa, B - Cc, D/Round 9: Aa, B - Cc, D;Round 9: Aa, B - Cc, D/-;Speed Chess Championship: Final/-;'
    || 'Bundesliga: Dresden - Bremen/-;Finished/-', v;
  assert (select bool_and(a.updated_at = b.updated_at and a.event = a.chess_game -> 'md' ->> 'Event'
      and a.chess_game #- '{md,Event}' = b.chess_game #- '{md,Event}'
      and to_jsonb(a) - 'chess_game' - 'event' - 'source_tournament_id' = to_jsonb(b) - 'chess_game' - 'event' - 'source_tournament_id')
    from public.user_saved_analyses a join before_rows b using (id)), 'only the event fields change';
  assert (select written_hash = md5(a.chess_game::text) from public.user_saved_analysis_live_finishes l
    join public.user_saved_analyses a on a.id = l.analysis_id), 'the job still recognises its own write';
end $$;

-- Revert puts every byte back.
select public.saved_event_repair_revert(2);
select public.saved_event_repair_revert(1);
do $$ begin
  assert (select bool_and(b = a) from public.user_saved_analyses a join before_rows b using (id)), 'rows restored';
  assert (select bool_and(b = a) from public.user_saved_analysis_live_finishes a join before_finishes b using (analysis_id)), 'hashes restored';
end $$;

-- A signed-in reader saves, edits, and the job finishes and refinishes.
set request.jwt.claim.sub = '00000000-0000-4000-8000-000000000800';
set role authenticated;
insert into public.user_saved_analyses (id, user_id, folder_id, chess_game) values
  (pg_temp.id(20), pg_temp.id(800), pg_temp.id(900), pg_temp.g('Round 5: Aa, B - Cc, D', 'Aa, B', 'Cc, D', '{"BroadcastName":"Live Open"}', '*')),
  (pg_temp.id(21), pg_temp.id(800), pg_temp.id(900), pg_temp.g('My own title', 'Aa, B', 'Cc, D', '{"BroadcastName":"Live Open"}'));
update public.user_saved_analyses set chess_game = jsonb_set(chess_game, '{md,Event}', '"Renamed by me"') where id = pg_temp.id(21);
reset role;
create function pg_temp.finish(p_moves jsonb, p_outcome text default 'extended') returns boolean language sql as $$
  select public.finish_live_saved_game(pg_temp.id(20), (select updated_at from public.user_saved_analyses where id = pg_temp.id(20)),
    'g20', p_outcome, jsonb_set(pg_temp.g('Round 5: Aa, B - Cc, D', 'Aa, B', 'Cc, D', '{"BroadcastName":"Live Open"}'), '{m}', p_moves), 2) $$;
do $$ declare v_at timestamptz; begin
  assert (select event from public.user_saved_analyses where id = pg_temp.id(20)) = 'Live Open';
  assert (select event from public.user_saved_analyses where id = pg_temp.id(21)) = 'Renamed by me';
  assert pg_temp.finish('[{"s":"e4"},{"s":"e5"}]');
  assert (select event = 'Live Open' and result = 'W' from public.user_saved_analyses where id = pg_temp.id(20));
  assert (select l.written_hash = md5(a.chess_game::text) from public.user_saved_analysis_live_finishes l
    join public.user_saved_analyses a on a.id = l.analysis_id where a.id = pg_temp.id(20)), 'hash is of the stored game';
  select updated_at into v_at from public.user_saved_analyses where id = pg_temp.id(20);
  assert pg_temp.finish('[{"s":"e4"},{"s":"e5"}]'), 'an identical refinish';
  assert v_at = (select updated_at from public.user_saved_analyses where id = pg_temp.id(20)), 'is not written again';
  assert pg_temp.finish('[{"s":"e4"},{"s":"e5"},{"s":"Nf3"}]'), 'a longer refinish';
  assert (select event = 'Live Open' and jsonb_array_length(chess_game -> 'm') = 3 from public.user_saved_analyses where id = pg_temp.id(20));
end $$;

-- The rollback restores the old behaviour and the migration applies again.
\ir ../rollbacks/20261222150000_normalize_saved_game_pairing_events_rollback.sql
insert into public.user_saved_analyses (id, user_id, folder_id, chess_game) values
  (pg_temp.id(30), pg_temp.id(800), pg_temp.id(900), pg_temp.g('Round 5: Aa, B - Cc, D', 'Aa, B', 'Cc, D', '{"BroadcastName":"Live Open"}'));
do $$ begin assert (select event from public.user_saved_analyses where id = pg_temp.id(30)) = 'Round 5: Aa, B - Cc, D'; end $$;
\ir ../migrations/20261222150000_normalize_saved_game_pairing_events.sql
\echo 'saved_game_pairing_events: ok'
