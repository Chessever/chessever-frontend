-- Disposable PostgreSQL 15+ database only, never a real project.
--   createdb -E UTF8 --locale=en_US.UTF-8 -T template0 player_trophies_test
--   psql -d player_trophies_test -X -v ON_ERROR_STOP=1 -f supabase/tests/player_trophies_test.sql
-- Fixtures copy the production traps: knockout and playoff names, team events,
-- all-rank-1 standings, a wrong FIDE ID, a qualifier, a stage, and sibling phases.
\set ON_ERROR_STOP on
set client_min_messages = warning;

do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$;
do $$ begin create role service_role nologin; exception when duplicate_object then null; end $$;

create table public.group_broadcasts (
  id text primary key,
  name text,
  time_control text
);
create table public.tours (
  id text primary key,
  name text,
  info jsonb default '{}'::jsonb,
  dates timestamptz[] default '{}'::timestamptz[],
  players jsonb,
  group_broadcast_id text,
  is_mirror boolean not null default false
);
create table public.chess_players (
  fideid bigint primary key,
  name text
);

create schema storage;
create table storage.buckets (
  id text primary key,
  name text,
  public boolean,
  file_size_limit bigint,
  allowed_mime_types text[]
);

\ir ../migrations/20261228200000_player_trophies.sql
\ir ../migrations/20261229030000_player_trophy_art.sql
\ir ../migrations/20261230120000_player_trophies_newest_first.sql

create function pg_temp.expect_error(p_sql text, p_contains text) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if position(p_contains in sqlerrm) = 0 then
      raise exception 'expected error containing %, got: %', p_contains, sqlerrm;
    end if;
    return;
  end;
  raise exception 'expected error containing % for %', p_contains, p_sql;
end $$;

create function pg_temp.setj(p_name text, p_value jsonb) returns jsonb
language sql as $$
  select set_config('test.' || p_name, p_value::text, false)::jsonb
$$;
create function pg_temp.j(p_name text) returns jsonb
language sql stable as $$
  select current_setting('test.' || p_name)::jsonb
$$;

insert into public.group_broadcasts (id, name, time_control) values
  ('gb_good1', 'City Open 2026 Broadcast', 'standard'),
  ('gb_good2', 'Translit Open 2026', 'rapid'),
  ('gb_sections', 'Sections Cup 2026', 'standard'),
  ('gb_semi', 'Jerusalem Masters 2026', 'rapid'),
  ('gb_rr', 'Jerusalem Masters 2026', 'rapid'),
  ('gb_wr', 'WR Women''s Chess Tour 2026 Europe', 'rapid'),
  ('gb_finals', 'Jerusalem Masters 2026', 'rapid'),
  ('gb_qual', 'Esports World Cup 2026', 'blitz'),
  ('gb_stage', '4th China Chess King Tournament 2026', 'blitz'),
  ('gb_team_player', 'League 2026', 'standard'),
  ('gb_team_info', 'Open Festival 2026', 'standard'),
  ('gb_team_table', 'Open Festival 2026 B', 'standard'),
  ('gb_team_es', 'Campeonato por Equipos 2026', 'standard'),
  ('gb_team_cyr', 'Командный турнир 2026', 'standard'),
  ('gb_few', 'Small Round Robin 2026', 'standard'),
  ('gb_few_games', 'Short Games Open 2026', 'standard'),
  ('gb_low_share', 'Low Share Open 2026', 'standard'),
  ('gb_missing_id', 'Missing FIDE Open 2026', 'standard'),
  ('gb_mismatch', 'Mismatch Open 2026', 'standard'),
  ('gb_no_fide', 'No Fide Open 2026', 'standard'),
  ('gb_phase', 'League 2026', 'standard'),
  ('gb_ru_final', 'Финал Кубка России 2026', 'standard'),
  ('gb_terafinal', '2026 UK Chess Challenge Terafinal', 'rapid'),
  ('gb_plural', 'Regional Playoffs 2026', 'standard'),
  ('gb_sunway', 'Sunway Sitges 2026', 'standard'),
  ('gb_overlap', 'Regional Cup 2026', 'standard'),
  ('gb_medellin', 'IRT Medellin TZ 2026', 'rapid'),
  ('gb_tc_pair', 'City Rapid & Blitz 2026', 'standard'),
  ('gb_split_name', 'Split Name Open 2026', 'standard'),
  ('gb_bare', 'National Championship 2026', 'standard'),
  ('gb_bare_phase', 'VII Torneo Paterna', 'standard'),
  ('gb_excluded', 'Excluded Open 2026', 'standard');

insert into public.chess_players (fideid, name)
select g, 'Player ' || g || ', Test' from generate_series(3001, 4000) g;
insert into public.chess_players (fideid, name) values
  (1503014, 'Carlsen, Magnus'),
  (2001, 'Stürmer, Robin'),
  (2002, 'Mote Amasifuen, Izel Alexandra'),
  (2003, 'Seo, Jung Min'),
  (2004, 'Player 2004, Test'),
  (2005, 'Player 2005, Test'),
  (2006, 'Player 2006, Test'),
  (2007, 'Player 2007, Test'),
  (2008, 'Player 2008, Test'),
  (2009, 'Player 2009, Test'),
  (2010, 'Player 2010, Test'),
  (2101, 'Totally, Different'),
  (2201, 'Lina');

-- A clean Swiss event.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'good1',
  'City Open 2026 | Open',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 10)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g,
      'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g,
      'played', 9,
      'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_good1';

-- info64 source, and names that differ only by order, spacing and transliteration.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'good2',
  'Translit Open 2026',
  '{"standingsSource":"info64","fideTC":"rapid","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 20)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', v.fide,
      'name', v.pname,
      'rank', v.rank,
      'played', 9,
      'score', 10 - v.rank
    ) order by v.rank)
    from (values
      (1, 2001, 'Stuermer, Robin'),
      (2, 2002, 'Mote Amasifuen Izel Alexandra'),
      (3, 2003, 'Seo, Jung Min'),
      (4, 3004, 'Player 3004, Test'),
      (5, 3005, 'Player 3005, Test'),
      (6, 3006, 'Player 3006, Test'),
      (7, 3007, 'Player 3007, Test'),
      (8, 3008, 'Player 3008, Test'),
      (9, 3009, 'Player 3009, Test'),
      (10, 3010, 'Player 3010, Test')
    ) as v(rank, fide, pname)
  ),
  'gb_good2';

-- Two sections of one group broadcast on different dates: not later phases of the same section.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'sec_open',
  'Sections Cup 2026 | Open',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 30)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_sections';
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'sec_women',
  'Sections Cup 2026 | Women',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 10)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3100 + g, 'name', 'Player ' || (3100 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_sections';

-- Real traps.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'trap_semi',
  'Jerusalem Masters 2026 | Semifinal',
  '{"standingsSource":"chess-results","fideTC":"rapid","format":"4-player Single-Elimination Knockout"}'::jsonb,
  array[((current_date - 15)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 4, 'score', 3 - g
    ) order by g)
    from generate_series(1, 4) g
  ),
  'gb_semi';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'trap_rr_playoff',
  'Jerusalem Masters 2026 | Round Robin',
  '{"standingsSource":"chess-results","fideTC":"rapid","format":"12-player round robin with playoff"}'::jsonb,
  array[((current_date - 16)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 11, 'score', 12 - g
    ) order by g)
    from generate_series(1, 12) g
  ),
  'gb_rr';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'trap_wr_rank',
  'WR Women''s Chess Tour 2026 Europe | Rapid',
  '{"standingsSource":"chess-results","fideTC":"rapid","format":"8-player round robin"}'::jsonb,
  array[((current_date - 18)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', 1, 'played', 7, 'score', 5
    ) order by g)
    from generate_series(1, 8) g
  ),
  'gb_wr';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'trap_finals_wrong_id',
  'Jerusalem Masters 2026 | Finals and third-place match',
  '{"standingsSource":"chess-results","fideTC":"rapid","format":"4-player Single-Elimination Knockout"}'::jsonb,
  array[((current_date - 17)::timestamp at time zone 'UTC') + interval '8 hours'],
  jsonb_build_array(
    jsonb_build_object('fideId', 520221352, 'name', 'So, Wesley', 'rank', 1, 'played', 10, 'score', 3),
    jsonb_build_object('fideId', 3002, 'name', 'Player 3002, Test', 'rank', 2, 'played', 7, 'score', 2),
    jsonb_build_object('fideId', 3003, 'name', 'Player 3003, Test', 'rank', 3, 'played', 4, 'score', 1.5),
    jsonb_build_object('fideId', 3004, 'name', 'Player 3004, Test', 'rank', 4, 'played', 4, 'score', 1)
  ),
  'gb_finals';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'trap_qualifier',
  'Esports World Cup 2026 | Last Chance Qualifier A',
  '{"standingsSource":"chess-results","fideTC":"blitz","format":null}'::jsonb,
  array[((current_date - 19)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_qual';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'trap_stage',
  '4th China Chess King Tournament 2026 | Stage 1 (Round-Robin)',
  '{"standingsSource":"chess-results","fideTC":"blitz","format":null}'::jsonb,
  array[((current_date - 20)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 8, 'score', 9 - g
    ) order by g)
    from generate_series(1, 9) g
  ),
  'gb_stage';

-- Team events in each of the shapes production carries.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'team_player',
  'League 2026 | Open',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 21)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g,
      'team', case when g = 1 then 'Club A' else null end
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_team_player';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'team_info',
  'Open Festival 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss","officialTeamStandings":{"teams":[]}}'::jsonb,
  array[((current_date - 22)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_team_info';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'team_table',
  'Open Festival 2026 B',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss","teamTable":[]}'::jsonb,
  array[((current_date - 23)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_team_table';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'team_name_es',
  'Campeonato por Equipos 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 24)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_team_es';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'team_name_cyr',
  'Командный турнир 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 25)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_team_cyr';

-- Doubtful size, games, identity and later phase.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'few_players',
  'Small Round Robin 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"7-player round-robin"}'::jsonb,
  array[((current_date - 26)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 6, 'score', 7 - g
    ) order by g)
    from generate_series(1, 7) g
  ),
  'gb_few';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'few_games',
  'Short Games Open 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 27)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', case when g = 1 then 4 else 9 end, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_few_games';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'low_share',
  'Low Share Open 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 28)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', case when g = 1 then 5 else 9 end, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_low_share';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'missing_id',
  'Missing FIDE Open 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 29)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', case when g = 1 then 999999 else 3000 + g end,
      'name', case when g = 1 then 'Ghost, Player' else 'Player ' || (3000 + g) || ', Test' end,
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_missing_id';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'mismatch',
  'Mismatch Open 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 30)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', case when g = 1 then 2101 else 3000 + g end,
      'name', case when g = 1 then 'Name, Wrong' else 'Player ' || (3000 + g) || ', Test' end,
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_mismatch';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'no_fide',
  'No Fide Open 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 31)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', case when g = 1 then 0 else 3000 + g end,
      'name', case when g = 1 then 'No Id, Player' else 'Player ' || (3000 + g) || ', Test' end,
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_no_fide';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'phase1',
  'League 2026 | Open | R1-6',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"10-player round-robin"}'::jsonb,
  array[((current_date - 40)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_phase';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'phase2',
  'League 2026 | Open | R7-11',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"10-player round-robin"}'::jsonb,
  array[((current_date - 30)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_phase';

-- Localized final, compound final and plural forms.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'ru_final',
  'Финал Кубка России 2026 года по шахматам среди мужчин',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 12)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_ru_final';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'terafinal',
  '2026 UK Chess Challenge Terafinal',
  '{"standingsSource":"chess-results","fideTC":"rapid","format":"12-player round-robin"}'::jsonb,
  array[((current_date - 13)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 11, 'score', 12 - g
    ) order by g)
    from generate_series(1, 12) g
  ),
  'gb_terafinal';

insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'plural_playoffs',
  'Regional Playoffs 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 14)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_plural';

-- Same event and later Playoff sibling, as in production Sunway Sitges.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'sunway_a',
  'Sunway Sitges 2026 | Group A',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"10-round Swiss"}'::jsonb,
  array[((current_date - 5)::timestamp at time zone 'UTC') + interval '8 hours 45 minutes'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_sunway';
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'sunway_playoff',
  'Sunway Sitges 2026 | Playoff',
  '{"standingsSource":"chess-results","fideTC":"blitz","format":"Playoff"}'::jsonb,
  array[((current_date - 5)::timestamp at time zone 'UTC') + interval '15 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_sunway';

-- Later sibling with a Tiebreak suffix and the same base event title.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'tiebreak_a',
  'Regional Cup 2026 | Open',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"10-round Swiss"}'::jsonb,
  array[((current_date - 8)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_overlap';
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'tiebreak_b',
  'Regional Cup 2026 | Tiebreak',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"10-round Swiss"}'::jsonb,
  array[((current_date - 8)::timestamp at time zone 'UTC') + interval '18 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', case when g <= 8 then 3000 + g else 3010 + g end,
      'name', 'Player ' || (case when g <= 8 then 3000 + g else 3010 + g end) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_overlap';

-- Evening event in a negative-offset timezone: local last day is one day earlier.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'medellin_tz',
  'IRT Medellin TZ 2026',
  '{"standingsSource":"chess-results","fideTC":"rapid","format":"7-round Swiss","timeZone":"America/Bogota"}'::jsonb,
  array[((current_date - 5)::timestamp at time zone 'UTC') + interval '30 minutes'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 7, 'score', 8 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_medellin';

-- Separate time-control events sharing players must both publish.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'tc_rapid',
  'City Rapid & Blitz 2026 | Rapid',
  '{"standingsSource":"chess-results","fideTC":"rapid","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 7)::timestamp at time zone 'UTC') + interval '10 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_tc_pair';
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'tc_blitz',
  'City Rapid & Blitz 2026 | Blitz',
  '{"standingsSource":"chess-results","fideTC":"blitz","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 7)::timestamp at time zone 'UTC') + interval '16 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test',
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_tc_pair';

-- Name-part split must not collapse into one token: 'Li, Na' differs from 'Lina'.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'split_name',
  'Split Name Open 2026',
  '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 9)::timestamp at time zone 'UTC') + interval '8 hours'],
  (
    select jsonb_agg(jsonb_build_object(
      'fideId', case when g = 1 then 2201 else 3000 + g end,
      'name', case when g = 1 then 'Li, Na' else 'Player ' || (3000 + g) || ', Test' end,
      'rank', g, 'played', 9, 'score', 10 - g
    ) order by g)
    from generate_series(1, 10) g
  ),
  'gb_split_name';

-- Tours named only by section take the group's name, and a later final phase
-- still sends a group's podium to review. teamTable false is not a team event.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  b.id, b.name, b.info::jsonb,
  array[((current_date - b.ago)::timestamp at time zone 'UTC') + interval '8 hours'],
  (select jsonb_agg(jsonb_build_object('fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test', 'rank', g, 'played', 9, 'score', 10 - g) order by g) from generate_series(1, 10) g),
  b.gb
from (values
  ('bare_men', 'Men', '{"standingsSource":"chess-results","section":"Men","format":"9-round Swiss","teamTable":false}', 10, 'gb_bare'),
  ('bare_a', 'Grupo A', '{"standingsSource":"info64","format":"9-round Swiss"}', 10, 'gb_bare_phase'),
  ('bare_final', 'Fase Final', '{"standingsSource":"info64","format":"9-round Swiss"}', 8, 'gb_bare_phase')
) b(id, name, info, ago, gb);

-- Excluded sources.
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'too_new', 'Too New Open', '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 2)::timestamp at time zone 'UTC') + interval '8 hours'],
  (select jsonb_agg(jsonb_build_object('fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test', 'rank', g, 'played', 9, 'score', 10 - g) order by g) from generate_series(1, 10) g),
  'gb_excluded';
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'too_old', 'Too Old Open', '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 121)::timestamp at time zone 'UTC') + interval '8 hours'],
  (select jsonb_agg(jsonb_build_object('fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test', 'rank', g, 'played', 9, 'score', 10 - g) order by g) from generate_series(1, 10) g),
  'gb_excluded';
insert into public.tours (id, name, info, dates, players, group_broadcast_id, is_mirror)
select
  'mirror_tour', 'Mirror Open', '{"standingsSource":"chess-results","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 10)::timestamp at time zone 'UTC') + interval '8 hours'],
  (select jsonb_agg(jsonb_build_object('fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test', 'rank', g, 'played', 9, 'score', 10 - g) order by g) from generate_series(1, 10) g),
  'gb_excluded', true;
insert into public.tours (id, name, info, dates, players, group_broadcast_id)
select
  'other_source', 'Other Source Open', '{"standingsSource":"other","fideTC":"standard","format":"9-round Swiss"}'::jsonb,
  array[((current_date - 10)::timestamp at time zone 'UTC') + interval '8 hours'],
  (select jsonb_agg(jsonb_build_object('fideId', 3000 + g, 'name', 'Player ' || (3000 + g) || ', Test', 'rank', g, 'played', 9, 'score', 10 - g) order by g) from generate_series(1, 10) g),
  'gb_excluded';

-- Permissions and function shape.
do $$
begin
  if not (select relrowsecurity from pg_class where oid = 'public.player_trophies'::regclass) then raise exception 'player_trophies RLS off'; end if;
  if not (select relrowsecurity from pg_class where oid = 'public.player_trophy_changes'::regclass) then raise exception 'player_trophy_changes RLS off'; end if;
  if has_table_privilege('anon', 'public.player_trophies', 'select') then raise exception 'anon can read player_trophies'; end if;
  if has_table_privilege('authenticated', 'public.player_trophies', 'select') then raise exception 'authenticated can read player_trophies'; end if;
  if has_table_privilege('anon', 'public.player_trophy_changes', 'select') then raise exception 'anon can read changes'; end if;
  if has_table_privilege('authenticated', 'public.player_trophy_changes', 'insert') then raise exception 'authenticated can write changes'; end if;
  if has_sequence_privilege('anon', 'public.player_trophy_changes_id_seq', 'usage') then raise exception 'anon can use history sequence'; end if;
  if has_sequence_privilege('anon', 'public.player_trophy_changes_id_seq', 'select') then raise exception 'anon can read history sequence'; end if;
  if has_sequence_privilege('authenticated', 'public.player_trophy_changes_id_seq', 'usage') then raise exception 'authenticated can use history sequence'; end if;
  if has_sequence_privilege('authenticated', 'public.player_trophy_changes_id_seq', 'select') then raise exception 'authenticated can read history sequence'; end if;
  if not has_sequence_privilege('service_role', 'public.player_trophy_changes_id_seq', 'usage') then raise exception 'service_role cannot use history sequence'; end if;
  if not has_table_privilege('service_role', 'public.player_trophies', 'select') then raise exception 'service_role cannot read'; end if;
  if not has_table_privilege('service_role', 'public.player_trophies', 'insert') then raise exception 'service_role cannot insert'; end if;
  if not has_table_privilege('service_role', 'public.player_trophies', 'update') then raise exception 'service_role cannot update'; end if;
  if not has_table_privilege('service_role', 'public.player_trophies', 'delete') then raise exception 'service_role cannot delete'; end if;
  if not has_function_privilege('anon', 'public.player_trophies(bigint)', 'execute') then raise exception 'anon cannot read RPC'; end if;
  if not has_function_privilege('authenticated', 'public.player_trophies(bigint)', 'execute') then raise exception 'authenticated cannot read RPC'; end if;
  if not has_function_privilege('service_role', 'public.player_trophies(bigint)', 'execute') then raise exception 'service_role cannot read RPC'; end if;
  if has_function_privilege('anon', 'public.player_trophy_save(jsonb,text)', 'execute') then raise exception 'anon can save'; end if;
  if has_function_privilege('authenticated', 'public.player_trophy_save(jsonb,text)', 'execute') then raise exception 'authenticated can save'; end if;
  if has_function_privilege('anon', 'public.player_trophies_refresh(date,boolean)', 'execute') then raise exception 'anon can refresh'; end if;
  if not has_function_privilege('service_role', 'public.player_trophy_save(jsonb,text)', 'execute') then raise exception 'service_role cannot save'; end if;
  if (select count(*) from pg_proc
      where proname in ('player_trophies', 'player_trophy_save', 'player_trophy_set_status',
        'player_trophy_delete', 'player_trophies_admin_list', 'player_trophies_refresh')
        and prosecdef and proconfig @> array['search_path=public']) <> 6 then
    raise exception 'definer functions need a fixed search_path';
  end if;
end $$;

-- Dry run changes nothing.
select pg_temp.setj('dry', public.player_trophies_refresh(current_date - 120, false));
do $$
begin
  if (select count(*) from public.player_trophies) <> 0 then raise exception 'dry run inserted rows'; end if;
  if (select count(*) from public.player_trophy_changes) <> 0 then raise exception 'dry run wrote history'; end if;
  if (pg_temp.j('dry') ->> 'apply')::boolean then raise exception 'dry run marked apply'; end if;
  if (pg_temp.j('dry') ->> 'tours')::int <= 0 then raise exception 'no source tours'; end if;
  if (pg_temp.j('dry') ->> 'published')::int <> 42 then raise exception 'published %, expected 42', pg_temp.j('dry') ->> 'published'; end if;
  if (pg_temp.j('dry') ->> 'review')::int <> 73 then raise exception 'review %, expected 73', pg_temp.j('dry') ->> 'review'; end if;
  if (pg_temp.j('dry') ->> 'no_fide_id')::int <> 1 then raise exception 'no_fide_id %, expected 1', pg_temp.j('dry') ->> 'no_fide_id'; end if;
  if (pg_temp.j('dry') ->> 'insert')::int <> 115 then raise exception 'insert %, expected 115', pg_temp.j('dry') ->> 'insert'; end if;
  if (pg_temp.j('dry') -> 'reasons' ->> 'knockout or playoff')::int <> 30 then raise exception 'knockout reason count'; end if;
  if (pg_temp.j('dry') -> 'reasons' ->> 'team event')::int <> 15 then raise exception 'team reason count'; end if;
  if (pg_temp.j('dry') -> 'reasons' ->> 'fewer than 8 players')::int <> 3 then raise exception 'fewer than 8 reason count'; end if;
  if (pg_temp.j('dry') -> 'reasons' ->> 'ranks 1-3 not unique')::int <> 8 then raise exception 'ranks reason count'; end if;
  if (pg_temp.j('dry') -> 'reasons' ->> 'fewer than 5 games')::int <> 1 then raise exception 'few games reason count'; end if;
  if (pg_temp.j('dry') -> 'reasons' ->> 'low share of games')::int <> 1 then raise exception 'low share reason count'; end if;
  if (pg_temp.j('dry') -> 'reasons' ->> 'FIDE ID not in chess_players')::int <> 1 then raise exception 'missing id reason count'; end if;
  if (pg_temp.j('dry') -> 'reasons' ->> 'player name mismatch')::int <> 2 then raise exception 'name mismatch reason count'; end if;
  if (pg_temp.j('dry') -> 'reasons' ->> 'later phase in same group')::int <> 12 then raise exception 'later phase reason count'; end if;
end $$;

select pg_temp.setj('applied', public.player_trophies_refresh(current_date - 120, true));
do $$
begin
  if (pg_temp.j('applied') ->> 'insert')::int <> 115 then raise exception 'apply inserted %', pg_temp.j('applied') ->> 'insert'; end if;
  if (pg_temp.j('applied') ->> 'update')::int <> 0 then raise exception 'apply updated rows'; end if;
  if (pg_temp.j('applied') ->> 'unchanged')::int <> 0 then raise exception 'apply unchanged rows'; end if;
  if (select count(*) from public.player_trophies) <> 115 then raise exception 'row count after apply'; end if;
  if (select count(*) from public.player_trophy_changes where action = 'insert' and actor = 'refresh') <> 115 then raise exception 'insert history count'; end if;

  if (select count(*) from public.player_trophies where tour_id = 'good1' and status = 'published') <> 3 then raise exception 'good1 rows'; end if;
  if not exists (
    select 1 from public.player_trophies
    where source_key = 'tour:good1:3001' and fide_id = 3001 and kind = 'cup' and tier = 'gold'
      and place = 1 and title = 'City Open 2026' and section = 'Open'
      and event_date = current_date - 10 and time_control = 'standard'
      and score = '9/9' and players = 10 and group_broadcast_id = 'gb_good1'
      and tour_id = 'good1' and event_url is null and source = 'auto' and edited = false
      and status = 'published' and review_reason is null
  ) then raise exception 'good1 gold row differs'; end if;
  if not exists (
    select 1 from public.player_trophies
    where source_key = 'tour:good1:3002' and kind = 'medal' and tier = 'silver' and place = 2 and score = '8/9'
  ) then raise exception 'good1 silver row differs'; end if;
  if not exists (
    select 1 from public.player_trophies
    where source_key = 'tour:good1:3003' and kind = 'medal' and tier = 'bronze' and place = 3 and score = '7/9'
  ) then raise exception 'good1 bronze row differs'; end if;

  if (select count(*) from public.player_trophies where tour_id = 'good2' and status = 'published') <> 3 then raise exception 'translit rows'; end if;
  if not exists (
    select 1 from public.player_trophies
    where source_key = 'tour:good2:2001' and title = 'Translit Open 2026' and section is null
      and time_control = 'rapid' and status = 'published'
  ) then raise exception 'translit row differs'; end if;

  if (select count(*) from public.player_trophies where tour_id = 'sec_open' and status = 'published') <> 3 then raise exception 'different section flagged as later phase'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'phase1' and status = 'review' and review_reason = 'later phase in same group') <> 3 then raise exception 'phase1 should review'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'phase2' and status = 'published') <> 3 then raise exception 'phase2 should publish'; end if;

  if (select count(*) from public.player_trophies where tour_id = 'trap_semi' and review_reason = 'knockout or playoff') <> 3 then raise exception 'semifinal trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'trap_rr_playoff' and review_reason = 'knockout or playoff') <> 3 then raise exception 'playoff trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'trap_wr_rank' and review_reason = 'ranks 1-3 not unique') <> 8 then raise exception 'all rank 1 trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'trap_finals_wrong_id' and review_reason = 'knockout or playoff') <> 3 then raise exception 'finals trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'trap_qualifier' and review_reason = 'knockout or playoff') <> 3 then raise exception 'qualifier trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'trap_stage' and review_reason = 'knockout or playoff') <> 3 then raise exception 'stage trap'; end if;

  if (select count(*) from public.player_trophies where tour_id = 'team_player' and review_reason = 'team event') <> 3 then raise exception 'player team trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'team_info' and review_reason = 'team event') <> 3 then raise exception 'officialTeamStandings trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'team_table' and review_reason = 'team event') <> 3 then raise exception 'teamTable trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'team_name_es' and review_reason = 'team event') <> 3 then raise exception 'equipos trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'team_name_cyr' and review_reason = 'team event') <> 3 then raise exception 'cyrillic team trap'; end if;

  if (select count(*) from public.player_trophies where tour_id = 'few_players' and review_reason = 'fewer than 8 players') <> 3 then raise exception 'few players trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'few_games' and status = 'review' and review_reason = 'fewer than 5 games' and fide_id = 3001) <> 1 then raise exception 'few games trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'few_games' and status = 'published') <> 2 then raise exception 'few games should not block others'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'low_share' and status = 'review' and review_reason = 'low share of games' and fide_id = 3001) <> 1 then raise exception 'low share trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'missing_id' and review_reason = 'FIDE ID not in chess_players') <> 1 then raise exception 'missing id trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'mismatch' and review_reason = 'player name mismatch') <> 1 then raise exception 'name mismatch trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'no_fide') <> 2 then raise exception 'no fide row inserted'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'ru_final' and review_reason = 'knockout or playoff') <> 3 then raise exception 'russian final trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'terafinal' and review_reason = 'knockout or playoff') <> 3 then raise exception 'terafinal trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'plural_playoffs' and review_reason = 'knockout or playoff') <> 3 then raise exception 'plural playoffs trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'sunway_a' and review_reason = 'later phase in same group') <> 3 then raise exception 'sunway group A later phase'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'sunway_playoff' and review_reason = 'knockout or playoff') <> 3 then raise exception 'sunway playoff review'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'tiebreak_a' and review_reason = 'later phase in same group') <> 3 then raise exception 'tiebreak later phase'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'tiebreak_b' and status = 'published') <> 3 then raise exception 'tiebreak later sibling should publish'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'tc_rapid' and status = 'published') <> 3 then raise exception 'rapid sibling should publish'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'tc_blitz' and status = 'published') <> 3 then raise exception 'blitz sibling should publish'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'split_name' and review_reason = 'player name mismatch' and fide_id = 2201) <> 1 then raise exception 'split name trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'split_name' and status = 'published') <> 2 then raise exception 'split name others'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'medellin_tz' and status = 'published' and event_date = current_date - 6) <> 3 then raise exception 'timezone event_date trap'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'bare_men' and status = 'published' and title = 'National Championship 2026' and section = 'Men') <> 3 then raise exception 'bare section title'; end if;
  if (select count(*) from public.player_trophies where tour_id = 'bare_a' and title = 'VII Torneo Paterna' and section = 'Grupo A' and review_reason = 'later phase in same group') <> 3 then raise exception 'bare group with later final'; end if;
  if exists (select 1 from public.player_trophies where tour_id in ('too_new', 'too_old', 'mirror_tour', 'other_source')) then raise exception 'excluded tour produced rows'; end if;
end $$;

-- Idempotent second apply.
select pg_temp.setj('again', public.player_trophies_refresh(current_date - 120, true));
do $$
begin
  if (pg_temp.j('again') ->> 'insert')::int <> 0 or (pg_temp.j('again') ->> 'update')::int <> 0
     or (pg_temp.j('again') ->> 'skip_edited')::int <> 0 or (pg_temp.j('again') ->> 'demote_review')::int <> 0
     or (pg_temp.j('again') ->> 'unchanged')::int <> 115 then
    raise exception 'second apply was not idempotent: %', pg_temp.j('again');
  end if;
  if (select count(*) from public.player_trophy_changes) <> 115 then raise exception 'second apply wrote history'; end if;
end $$;

-- Changed standings update the unedited auto row.
update public.tours
set players = (
  select jsonb_agg(
    case when e.p->>'rank' = '2' then jsonb_set(e.p, '{score}', '8.5'::jsonb) else e.p end
    order by e.ord
  )
  from jsonb_array_elements(players) with ordinality as e(p, ord)
)
where id = 'good1';
select pg_temp.setj('changed', public.player_trophies_refresh(current_date - 120, true));
do $$
begin
  if (pg_temp.j('changed') ->> 'update')::int <> 1 or (pg_temp.j('changed') ->> 'insert')::int <> 0 then
    raise exception 'standings change summary: %', pg_temp.j('changed');
  end if;
  if not exists (
    select 1 from public.player_trophies where source_key = 'tour:good1:3002' and score = '8.5/9'
  ) then raise exception 'score was not updated'; end if;
  if (select count(*) from public.player_trophy_changes where action = 'update' and actor = 'refresh') <> 1 then
    raise exception 'update history count';
  end if;
end $$;

-- A person edits an auto row: it becomes edited and refresh must leave it alone.
select pg_temp.setj('edited_row', public.player_trophy_save(
  jsonb_build_object('id', (select id from public.player_trophies where source_key = 'tour:good1:3001'),
                     'title', 'Edited City Open'),
  'admin1'
));
do $$
begin
  if not (pg_temp.j('edited_row') ->> 'edited')::boolean then raise exception 'save did not mark auto row edited'; end if;
  if pg_temp.j('edited_row') ->> 'title' <> 'Edited City Open' then raise exception 'save title'; end if;
  if pg_temp.j('edited_row') ->> 'source' <> 'auto' or pg_temp.j('edited_row') ->> 'source_key' <> 'tour:good1:3001' then
    raise exception 'save changed auto identity';
  end if;
  if not exists (
    select 1 from public.player_trophy_changes
    where trophy_id = (pg_temp.j('edited_row') ->> 'id')::uuid and action = 'update' and actor = 'admin1'
  ) then raise exception 'save history missing'; end if;
end $$;
select pg_temp.setj('after_edit', public.player_trophies_refresh(current_date - 120, true));
do $$
begin
  if (pg_temp.j('after_edit') ->> 'skip_edited')::int <> 1 or (pg_temp.j('after_edit') ->> 'update')::int <> 0
     or (pg_temp.j('after_edit') ->> 'insert')::int <> 0 then
    raise exception 'refresh touched edited row: %', pg_temp.j('after_edit');
  end if;
  if (select title from public.player_trophies where source_key = 'tour:good1:3001') <> 'Edited City Open' then
    raise exception 'refresh reverted edited title'; end if;
end $$;

-- Hiding an auto row also sets edited, and refresh cannot bring it back.
select pg_temp.setj('hidden_row', public.player_trophy_set_status(
  (select id from public.player_trophies where source_key = 'tour:good1:3002'),
  'hidden', 'admin2'
));
do $$
begin
  if pg_temp.j('hidden_row') ->> 'status' <> 'hidden' or not (pg_temp.j('hidden_row') ->> 'edited')::boolean then
    raise exception 'hide auto row failed: %', pg_temp.j('hidden_row');
  end if;
end $$;
select pg_temp.setj('after_hide', public.player_trophies_refresh(current_date - 120, true));
do $$
begin
  if (pg_temp.j('after_hide') ->> 'skip_edited')::int <> 2 then raise exception 'hide not skipped: %', pg_temp.j('after_hide'); end if;
  if (select status from public.player_trophies where source_key = 'tour:good1:3002') <> 'hidden' then
    raise exception 'refresh republished hidden auto row'; end if;
end $$;

-- Deleting an auto row hides it; deleting a manual row removes it and keeps history.
select pg_temp.setj('deleted_auto', public.player_trophy_delete(
  (select id from public.player_trophies where source_key = 'tour:good1:3003'), 'admin3'
));
do $$
begin
  if (pg_temp.j('deleted_auto') ->> 'deleted')::boolean or pg_temp.j('deleted_auto') ->> 'status' <> 'hidden' then
    raise exception 'auto delete should hide: %', pg_temp.j('deleted_auto');
  end if;
  if not exists (select 1 from public.player_trophies where source_key = 'tour:good1:3003' and status = 'hidden' and edited) then
    raise exception 'auto row not hidden and edited';
  end if;
  if not exists (select 1 from public.player_trophy_changes where trophy_id = (pg_temp.j('deleted_auto') ->> 'id')::uuid and action = 'hide') then
    raise exception 'auto delete history missing';
  end if;
end $$;

-- A manual row with an external event URL.
select pg_temp.setj('manual_row', public.player_trophy_save(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000000aa', 'fide_id', 1503014,
    'kind', 'cup', 'tier', 'gold', 'place', 1, 'title', 'External Open 2026',
    'event_date', '2026-12-06', 'time_control', 'rapid', 'score', '9/10', 'players', 786,
    'event_url', 'https://example.com/external-open', 'note', 'internal only'),
  'admin4'
));
do $$
begin
  if pg_temp.j('manual_row') ->> 'status' <> 'published' or pg_temp.j('manual_row') ->> 'source' <> 'manual' then
    raise exception 'manual defaults wrong: %', pg_temp.j('manual_row');
  end if;
end $$;
select pg_temp.setj('deleted_manual', public.player_trophy_delete('00000000-0000-0000-0000-0000000000aa', 'admin4'));
do $$
begin
  if not (pg_temp.j('deleted_manual') ->> 'deleted')::boolean then raise exception 'manual delete result'; end if;
  if exists (select 1 from public.player_trophies where id = '00000000-0000-0000-0000-0000000000aa') then
    raise exception 'manual row still exists';
  end if;
  if not exists (select 1 from public.player_trophy_changes where trophy_id = '00000000-0000-0000-0000-0000000000aa'
                 and action = 'delete' and before is not null and after is null) then
    raise exception 'manual delete history missing';
  end if;
end $$;

-- A player who leaves the top three is moved to review, and stays there.
update public.tours
set players = (
  select jsonb_agg(
    case e.p->>'rank'
      when '1' then jsonb_set(e.p, '{rank}', '4'::jsonb)
      when '4' then jsonb_set(e.p, '{rank}', '1'::jsonb)
      else e.p
    end
    order by e.ord
  )
  from jsonb_array_elements(players) with ordinality as e(p, ord)
)
where id = 'good2';
select pg_temp.setj('dropped', public.player_trophies_refresh(current_date - 120, true));
do $$
begin
  if (pg_temp.j('dropped') ->> 'demote_review')::int <> 1 then raise exception 'drop summary: %', pg_temp.j('dropped'); end if;
  if not exists (
    select 1 from public.player_trophies
    where source_key = 'tour:good2:2001' and status = 'review' and review_reason = 'no longer in top 3'
  ) then raise exception 'dropped player not reviewed'; end if;
  if not exists (
    select 1 from public.player_trophies where source_key = 'tour:good2:3004' and status = 'published' and kind = 'cup' and tier = 'gold'
  ) then raise exception 'new leader not inserted'; end if;
end $$;
select pg_temp.setj('dropped_again', public.player_trophies_refresh(current_date - 120, true));
do $$
begin
  if (pg_temp.j('dropped_again') ->> 'demote_review')::int <> 0 or (pg_temp.j('dropped_again') ->> 'insert')::int <> 0
     or (pg_temp.j('dropped_again') ->> 'update')::int <> 0 then
    raise exception 'drop was not idempotent: %', pg_temp.j('dropped_again');
  end if;
end $$;

-- A published auto row whose event becomes doubtful moves to review.
update public.tours set name = 'Sections Cup 2026 | Team Open' where id = 'sec_women';
select pg_temp.setj('doubtful', public.player_trophies_refresh(current_date - 120, true));
do $$
begin
  if (pg_temp.j('doubtful') ->> 'update')::int <> 3 then raise exception 'doubtful summary: %', pg_temp.j('doubtful'); end if;
  if (select count(*) from public.player_trophies where tour_id = 'sec_women' and status = 'review' and review_reason = 'team event') <> 3 then
    raise exception 'doubtful event did not move to review';
  end if;
end $$;

-- Bad input and missing references.
select pg_temp.expect_error($q$select public.player_trophy_save('{}'::jsonb, 'x')$q$, 'fide_id is required');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":0,"kind":"cup","tier":"gold","title":"T","event_url":"https://e.com"}'::jsonb, 'x')$q$, 'invalid fide_id');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"plate","tier":"gold","title":"T","event_url":"https://e.com"}'::jsonb, 'x')$q$, 'invalid kind');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"iron","title":"T","event_url":"https://e.com"}'::jsonb, 'x')$q$, 'invalid tier');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"  ","event_url":"https://e.com"}'::jsonb, 'x')$q$, 'title is required');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T"}'::jsonb, 'x')$q$, 'event reference is required');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","event_url":"http://e.com"}'::jsonb, 'x')$q$, 'event_url must be https');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","event_url":"https://e.com","art_url":"http://a.com/x.json"}'::jsonb, 'x')$q$, 'art_url must be https');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","event_url":"https://e.com","time_control":"bullet"}'::jsonb, 'x')$q$, 'invalid time_control');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","event_url":"https://e.com","place":0}'::jsonb, 'x')$q$, 'invalid place');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","event_url":"https://e.com","status":"draft"}'::jsonb, 'x')$q$, 'invalid status');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","event_url":"https://e.com","event_date":"2026-13-99"}'::jsonb, 'x')$q$, 'invalid event_date');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","event_url":"https://e.com","players":-1}'::jsonb, 'x')$q$, 'invalid players');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","group_broadcast_id":"no_such_gb"}'::jsonb, 'x')$q$, 'group_broadcast not found');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","tour_id":"no_such_tour"}'::jsonb, 'x')$q$, 'tour not found');
select pg_temp.expect_error($q$select public.player_trophy_save('{"fide_id":1,"kind":"cup","tier":"gold","title":"T","event_url":"https://e.com","source":"auto"}'::jsonb, 'x')$q$, 'source_key is required');
select pg_temp.expect_error($q$select public.player_trophy_set_status(gen_random_uuid(), 'published', 'x')$q$, 'trophy not found');
select pg_temp.expect_error($q$select public.player_trophy_set_status((select id from public.player_trophies limit 1), 'nope', 'x')$q$, 'invalid status');
select pg_temp.expect_error($q$select public.player_trophy_delete(gen_random_uuid(), 'x')$q$, 'trophy not found');
select pg_temp.expect_error($q$update public.player_trophy_changes set actor = 'x' where id = (select min(id) from public.player_trophy_changes)$q$, 'append-only');
select pg_temp.expect_error($q$delete from public.player_trophy_changes where id = (select min(id) from public.player_trophy_changes)$q$, 'append-only');

-- Saving a review row without a reason fills a short reason.
select pg_temp.setj('review_saved', public.player_trophy_save(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000000bb', 'fide_id', 888888,
    'kind', 'medal', 'tier', 'bronze', 'title', 'Review No Reason',
    'event_url', 'https://example.com/review-no-reason', 'status', 'review'),
  'admin_r'
));
do $$
begin
  if pg_temp.j('review_saved') ->> 'review_reason' is distinct from 'manual review' then
    raise exception 'review save did not fill manual review: %', pg_temp.j('review_saved');
  end if;
end $$;
select public.player_trophy_delete('00000000-0000-0000-0000-0000000000bb', 'admin_r') is not null as review_deleted ;

-- Admin list columns, filters and pagination.
insert into public.player_trophies (id, fide_id, kind, tier, place, title, section, event_date, time_control, score, players,
  group_broadcast_id, tour_id, event_url, art_url, featured, sort_order, status, review_reason, source, edited, note, updated_by)
values
  ('00000000-0000-0000-0000-000000000001', 1503014, 'medal', 'silver', 2, 'Featured Silver', null, '2026-12-01', 'blitz', '8/9', 100, 'gb_good1', null, null, null, true, 0, 'published', null, 'manual', false, 'note one', 'seed'),
  ('00000000-0000-0000-0000-000000000002', 1503014, 'medal', 'gold', 1, 'Sort Five Gold', null, '2026-12-05', 'rapid', '9/9', 100, 'gb_good1', null, null, null, false, 5, 'published', null, 'manual', false, null, 'seed'),
  ('00000000-0000-0000-0000-000000000003', 1503014, 'cup', 'bronze', 3, 'Sort Five Cup', null, '2026-12-04', 'standard', '7/9', 100, 'gb_good1', null, null, null, false, 5, 'published', null, 'manual', false, null, 'seed'),
  ('00000000-0000-0000-0000-000000000004', 1503014, 'medal', 'gold', 1, 'Gold Date', null, '2026-12-06', 'rapid', '9/10', 200, 'gb_good1', null, null, null, false, 0, 'published', null, 'manual', false, null, 'seed'),
  ('00000000-0000-0000-0000-000000000005', 1503014, 'medal', 'silver', 2, 'Silver Date', null, '2026-12-07', 'rapid', '8/10', 200, 'gb_good1', null, null, null, false, 0, 'published', null, 'manual', false, null, 'seed'),
  ('00000000-0000-0000-0000-000000000006', 1503014, 'medal', 'silver', 2, 'Silver Null Date', null, null, 'rapid', '7/10', 200, 'gb_good1', null, null, null, false, 0, 'published', null, 'manual', false, null, 'seed'),
  ('00000000-0000-0000-0000-000000000007', 1503014, 'medal', 'bronze', 3, 'Bronze Date', null, '2026-12-08', 'rapid', '6/10', 200, 'gb_good1', null, null, null, false, 0, 'published', null, 'manual', false, null, 'seed'),
  ('00000000-0000-0000-0000-000000000008', 1503014, 'cup', 'gold', 1, 'Review Row', null, '2026-12-09', 'rapid', '5/10', 200, 'gb_good1', null, null, null, false, 0, 'review', 'check', 'manual', false, null, 'seed'),
  ('00000000-0000-0000-0000-000000000009', 1503014, 'cup', 'gold', 1, 'Hidden Row', null, '2026-12-09', 'rapid', '5/10', 200, 'gb_good1', null, null, null, false, 0, 'hidden', null, 'manual', false, null, 'seed'),
  ('00000000-0000-0000-0000-00000000000a', 1503014, 'cup', 'gold', 1, 'External Url Cup', null, '2026-12-03', 'standard', '9/9', 50, null, null, 'https://example.com/event', 'https://cdn.example.com/art.json', false, -5, 'published', null, 'manual', false, null, 'seed');

select pg_temp.setj('admin_all', public.player_trophies_admin_list(null, 1503014, null, 50, 0));
do $$
declare
  r jsonb := pg_temp.j('admin_all');
  item jsonb := (pg_temp.j('admin_all') -> 'items' -> 0);
begin
  if (r ->> 'total')::int <> 10 then raise exception 'admin total %, expected 10', r ->> 'total'; end if;
  if jsonb_array_length(r -> 'items') <> 10 then raise exception 'admin items count'; end if;
  if item ->> 'playerName' <> 'Carlsen, Magnus' then raise exception 'admin playerName'; end if;
  if not (item ? 'eventName' and item ? 'note' and item ? 'updated_by' and item ? 'created_at' and item ? 'source_key') then
    raise exception 'admin item missing columns: %', item;
  end if;
  if not (item ? 'fide_id' and item ? 'group_broadcast_id' and item ? 'event_url' and item ? 'edited') then
    raise exception 'admin item missing snake_case columns';
  end if;
end $$;

select pg_temp.setj('admin_pub', public.player_trophies_admin_list(null, 1503014, 'published', 50, 0));
do $$ begin
  if (pg_temp.j('admin_pub') ->> 'total')::int <> 8 then raise exception 'admin published total'; end if;
end $$;
select pg_temp.setj('admin_q', public.player_trophies_admin_list('External Url', null, null, 50, 0));
do $$ begin
  if (pg_temp.j('admin_q') ->> 'total')::int <> 1 then raise exception 'admin query total'; end if;
  if pg_temp.j('admin_q') -> 'items' -> 0 ->> 'eventName' <> 'External Url Cup' then raise exception 'admin eventName fallback'; end if;
end $$;
select pg_temp.setj('admin_page', public.player_trophies_admin_list(null, 1503014, null, 3, 2));
do $$ begin
  if (pg_temp.j('admin_page') ->> 'total')::int <> 10 or jsonb_array_length(pg_temp.j('admin_page') -> 'items') <> 3 then
    raise exception 'admin pagination';
  end if;
end $$;

-- Public RPC: published only, shape, counts, ordering and note hidden.
select pg_temp.setj('pub', public.player_trophies(1503014));
do $$
declare
  r jsonb := pg_temp.j('pub');
  ids text[];
begin
  if (r ->> 'version')::int <> 1 then raise exception 'version'; end if;
  if (r ->> 'fideId')::bigint <> 1503014 then raise exception 'fideId'; end if;
  if (r -> 'counts' ->> 'cups')::int <> 2 then raise exception 'cups count %', r -> 'counts'; end if;
  if (r -> 'counts' ->> 'gold')::int <> 3 then raise exception 'gold count %', r -> 'counts'; end if;
  if (r -> 'counts' ->> 'silver')::int <> 3 then raise exception 'silver count %', r -> 'counts'; end if;
  if (r -> 'counts' ->> 'bronze')::int <> 2 then raise exception 'bronze count %', r -> 'counts'; end if;
  if jsonb_array_length(r -> 'trophies') <> 8 then raise exception 'published trophy count %', jsonb_array_length(r -> 'trophies'); end if;
  select array_agg(x ->> 'id' order by ord) into ids
  from jsonb_array_elements(r -> 'trophies') with ordinality as t(x, ord);
  if ids is distinct from array[
    '00000000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000002',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000007',
    '00000000-0000-0000-0000-000000000005',
    '00000000-0000-0000-0000-000000000004',
    '00000000-0000-0000-0000-000000000006',
    '00000000-0000-0000-0000-00000000000a'
  ] then raise exception 'public order wrong: %', ids; end if;
  if r::text like '%internal only%' or (r -> 'trophies' -> 0 ? 'note') or (r -> 'trophies' -> 0 ? 'review_reason') then
    raise exception 'private fields leaked';
  end if;
  if (r -> 'trophies' -> 7 ->> 'eventDate') <> '2026-12-03' or (r -> 'trophies' -> 7 ->> 'artUrl') <> 'https://cdn.example.com/art.json' then
    raise exception 'eventDate or artUrl';
  end if;
  if (r -> 'trophies' -> 7 -> 'event' ->> 'url') <> 'https://example.com/event'
     or (r -> 'trophies' -> 7 -> 'event' ->> 'broadcastId') is not null
     or (r -> 'trophies' -> 7 -> 'event' ->> 'tourId') is not null then
    raise exception 'event object wrong';
  end if;
  if (r -> 'trophies' -> 5 ->> 'eventDate') <> '2026-12-06'
     or (r -> 'trophies' -> 5 -> 'event' ->> 'broadcastId') <> 'gb_good1' then
    raise exception 'eventDate or broadcastId wrong';
  end if;
  if (r -> 'trophies' -> 5 ->> 'place')::int <> 1 or (r -> 'trophies' -> 5 ->> 'players')::int <> 200 then
    raise exception 'number fields wrong';
  end if;
end $$;

select pg_temp.setj('unknown_pub', public.player_trophies(555555));
do $$ begin
  if (pg_temp.j('unknown_pub') ->> 'version')::int <> 1 or (pg_temp.j('unknown_pub') ->> 'fideId')::bigint <> 555555
     or jsonb_array_length(pg_temp.j('unknown_pub') -> 'trophies') <> 0
     or (pg_temp.j('unknown_pub') -> 'counts' ->> 'cups')::int <> 0 then
    raise exception 'unknown player shape: %', pg_temp.j('unknown_pub');
  end if;
end $$;

-- At most 200 trophies, while counts still cover all published rows.
select public.player_trophy_save(
  jsonb_build_object('fide_id', 777777, 'kind', 'cup', 'tier', 'gold', 'place', 1,
    'title', 'Bulk Cup ' || g, 'event_url', 'https://example.com/bulk/' || g),
  'bulk'
)
from generate_series(1, 205) g;
select pg_temp.setj('bulk_pub', public.player_trophies(777777));
do $$ begin
  if jsonb_array_length(pg_temp.j('bulk_pub') -> 'trophies') <> 200 then raise exception 'public cap 200'; end if;
  if (pg_temp.j('bulk_pub') -> 'counts' ->> 'cups')::int <> 205 or (pg_temp.j('bulk_pub') -> 'counts' ->> 'gold')::int <> 205 then
    raise exception 'counts must include rows beyond the 200 cap';
  end if;
end $$;

-- Roles at the database edge.
set role anon;
do $$
declare r jsonb;
begin
  begin
    perform 1 from public.player_trophies limit 1;
    raise exception 'anon read table';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.player_trophy_changes limit 1;
    raise exception 'anon read changes';
  exception when insufficient_privilege then null;
  end;
  begin
    perform nextval('public.player_trophy_changes_id_seq');
    raise exception 'anon nextval';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.player_trophy_save('{}'::jsonb, 'x');
    raise exception 'anon save';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.player_trophies_refresh(current_date - 120, false);
    raise exception 'anon refresh';
  exception when insufficient_privilege then null;
  end;
  r := public.player_trophies(1503014);
  if jsonb_array_length(r -> 'trophies') <> 8 then raise exception 'anon public read wrong'; end if;
end $$;
reset role;

set role authenticated;
do $$
declare r jsonb;
begin
  begin
    perform 1 from public.player_trophies limit 1;
    raise exception 'authenticated read table';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.player_trophy_set_status(gen_random_uuid(), 'hidden', 'x');
    raise exception 'authenticated set status';
  exception when insufficient_privilege then null;
  end;
  r := public.player_trophies(1503014);
  if jsonb_array_length(r -> 'trophies') <> 8 then raise exception 'authenticated public read wrong'; end if;
end $$;
reset role;

set role service_role;
do $$
begin
  if (select count(*) from public.player_trophies) = 0 then raise exception 'service_role cannot read'; end if;
  perform public.player_trophies_admin_list(null, null, null, 1, 0);
end $$;
reset role;

-- Artwork rules: words, place, the excluded word, the shown kind, priority, and
-- a trophy's own artwork above them all.
do $$
declare r jsonb; v_id uuid;
begin
  insert into public.player_trophies (fide_id, kind, tier, place, title, event_date, status, source, tour_id)
  values
    (777001, 'cup', 'gold', 1, 'Lava Open 2026: Masters', '2026-05-01', 'published', 'manual', 'lava'),
    (777001, 'medal', 'silver', 2, 'LAVA OPEN 2026: Blitz', '2026-05-02', 'published', 'manual', 'lava'),
    (777001, 'medal', 'bronze', 3, 'Other Open 2026', '2026-05-03', 'published', 'manual', 'lava');
  insert into public.player_trophy_art (key, label, art_url, kind, basis) values
    ('lava-1', 'Lava', 'https://art.test/lava.json', 'medal', 'photo'),
    ('plain', 'Plain', 'https://art.test/plain.json', null, 'theme');
  insert into public.player_trophy_art_rules (art_key, title_words, not_words, place, priority) values
    ('plain', array['open'], array['other'], null, 0),
    ('lava-1', array['lava open'], array['blitz'], 1, 5);
  r := public.player_trophies(777001);
  if (select array_agg((t ->> 'title') || '=' || coalesce(t ->> 'artUrl', '-') || '=' || (t ->> 'kind') order by t ->> 'eventDate')
      from jsonb_array_elements(r -> 'trophies') t) is distinct from array[
        'Lava Open 2026: Masters=https://art.test/lava.json=medal',
        'LAVA OPEN 2026: Blitz=https://art.test/plain.json=medal',
        'Other Open 2026=-=medal'] then
    raise exception 'artwork rules wrong: %', r;
  end if;
  if (r #>> '{counts,cups}')::int <> 0 then raise exception 'shown kind not counted: %', r; end if;
  update public.player_trophies set art_url = 'https://art.test/own.json' where fide_id = 777001 and place = 1 returning id into v_id;
  r := public.player_trophies(777001);
  if r #>> '{trophies,2,artUrl}' <> 'https://art.test/own.json' or r #>> '{trophies,2,kind}' <> 'cup' then
    raise exception 'own artwork must win: %', r;
  end if;
end $$;

-- Same-date tie-breakers: gold -> silver -> bronze, cup -> medal, then id.
do $$
declare
  r jsonb;
  ids text[];
begin
  insert into public.player_trophies (id, fide_id, kind, tier, place, title, event_date, status, source, tour_id)
  values
    ('00000000-0000-0000-0000-000000000024', 777002, 'medal', 'bronze', 3, 'Tie Bronze Medal', '2026-06-01', 'published', 'manual', 'tie'),
    ('00000000-0000-0000-0000-000000000023', 777002, 'medal', 'silver', 2, 'Tie Silver Medal', '2026-06-01', 'published', 'manual', 'tie'),
    ('00000000-0000-0000-0000-000000000022', 777002, 'medal', 'gold', 1, 'Tie Gold Medal', '2026-06-01', 'published', 'manual', 'tie'),
    ('00000000-0000-0000-0000-000000000021', 777002, 'cup', 'gold', 1, 'Tie Gold Cup B', '2026-06-01', 'published', 'manual', 'tie'),
    ('00000000-0000-0000-0000-000000000020', 777002, 'cup', 'gold', 1, 'Tie Gold Cup A', '2026-06-01', 'published', 'manual', 'tie');
  r := public.player_trophies(777002);
  select array_agg(x ->> 'id' order by ord) into ids
  from jsonb_array_elements(r -> 'trophies') with ordinality as t(x, ord);
  if ids is distinct from array[
    '00000000-0000-0000-0000-000000000020',
    '00000000-0000-0000-0000-000000000021',
    '00000000-0000-0000-0000-000000000022',
    '00000000-0000-0000-0000-000000000023',
    '00000000-0000-0000-0000-000000000024'
  ] then raise exception 'same-date tie-breaker order wrong: %', ids; end if;
end $$;

set role anon;
do $$
begin
  perform 1 from public.player_trophy_art_rules limit 1;
  raise exception 'anon read artwork rules';
exception when insufficient_privilege then null;
end $$;
reset role;

\echo player_trophies: ok
