-- Disposable PostgreSQL 15+ database only (UTF8, a UTF-8 locale); creates
-- public.games, public.tours and public.group_broadcasts from scratch and
-- applies supabase/migrations/20261221120000_report_search.sql.
--   createdb -E UTF8 --locale=en_US.UTF-8 -T template0 report_search_test
--   psql -d report_search_test -X -v ON_ERROR_STOP=1 -f supabase/tests/report_search.sql
-- Contract: docs/reports_search_contract.md. The production verification
-- matrix (every filter, pairs, sampled higher orders, with and without a
-- query, against independent ground-truth SQL) is run separately, read-only.
\set ON_ERROR_STOP on
set client_min_messages = warning;

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema if not exists extensions;
create extension if not exists pg_trgm schema extensions;

create table public.group_broadcasts (
  id text primary key,
  name text,
  time_control text
);
create table public.tours (
  id text primary key,
  name text not null,
  group_broadcast_id text references public.group_broadcasts(id) on delete cascade
);
create table public.games (
  id text primary key,
  round_id text not null default 'r',
  round_slug text not null default 'round-1',
  tour_id text not null references public.tours(id) on delete cascade,
  tour_slug text not null default 'tour',
  name text,
  players jsonb,
  status text,
  pgn text,
  last_move_time timestamptz,
  game_day date,
  date_start date,
  eco text,
  opening_name text,
  report_game_classification jsonb,
  is_mirror boolean not null default false
);
grant select on public.games, public.tours, public.group_broadcasts to anon, authenticated, service_role;

\ir ../migrations/20261221120000_report_search.sql

insert into public.group_broadcasts values
  ('gb1', 'Türkiye Şampiyonası 2026', 'standard'),
  ('gb2', 'Titled Tuesday', 'blitz'),
  ('gb3', 'Rapid Cup', 'rapid');
insert into public.tours values
  ('t1', 'Türkiye Şampiyonası 2026 | Open', 'gb1'),
  ('t2', 'Titled Tuesday December', 'gb2'),
  ('t3', 'Rapid Cup | A', 'gb3'),
  ('t4', 'Orphan Event', null);

-- p(white, black, wr, br, wfide, bfide, wfed, bfed, wtitle, btitle)
create function pg_temp.p(w text, b text, wr int, br int, wf bigint, bf bigint,
  wfed text default 'NOR', bfed text default 'USA', wt text default 'GM', bt text default 'GM')
returns jsonb language sql as $$
  select jsonb_build_array(
    jsonb_strip_nulls(jsonb_build_object('name', w, 'rating', wr, 'fideId', wf, 'fed', wfed, 'title', wt)),
    jsonb_strip_nulls(jsonb_build_object('name', b, 'rating', br, 'fideId', bf, 'fed', bfed, 'title', bt)));
$$;

create function pg_temp.pgn(result text, extra text default '') returns text language sql as $$
  select '[Event "x"]' || extra || E'\n\n1. e4 $247 {[%eval 0.2]} e5 ' || result;
$$;

create function pg_temp.cls(tags text[], result text, pgn text) returns jsonb language sql as $$
  select jsonb_build_object('version', 1, 'tags', to_jsonb(tags), 'result', result, 'pgnHash', md5(pgn));
$$;

-- Reports.
insert into public.games (id, tour_id, name, players, status, pgn, last_move_time, game_day, date_start, eco, opening_name, report_game_classification) values
  ('a1', 't1', 'Carlsen, Magnus - Caruana, Fabiano', pg_temp.p('Carlsen, Magnus', 'Caruana, Fabiano', 2830, 2790, 1503014, 2020009), '1-0', pg_temp.pgn('1-0'), '2026-12-19 10:00:00+00', '2026-12-19', '2026-12-19', 'B90', 'Sicilian Defense: Najdorf', pg_temp.cls(array['one_blunder','domination'], '1-0', pg_temp.pgn('1-0'))),
  ('a2', 't2', 'Keßler, Ulrich - Müller, Hans', pg_temp.p('Keßler, Ulrich', 'Müller, Hans', 2100, null, null, 4600001, 'GER', 'GER', null, 'FM'), '0-1', pg_temp.pgn('0-1'), '2026-12-19 10:00:00+00', '2026-12-19', '2026-12-19', null, null, pg_temp.cls(array['comeback'], '0-1', 'stale pgn')),
  ('a3', 't2', 'Карлсен, Магнус - İstanbul, Ali', pg_temp.p('Карлсен, Магнус', 'İstanbul, Ali', null, null, null, null, 'RUS', 'TUR', null, null), '½-½', pg_temp.pgn('1/2-1/2', E'\n[ECO "C42"]'), '2026-12-19 10:00:00+00', '2026-12-19', '2026-12-19', null, null, null),
  ('A4', 't3', 'Hellebø, Arthur - Carlsen, Magnus', pg_temp.p('Hellebø, Arthur', 'Carlsen, Magnus', 2400, 2830, 1500001, 1503014), '1/2-1/2', pg_temp.pgn('1/2-1/2'), '2026-12-18 08:00:00+00', '2026-12-18', '2026-12-18', 'A05', 'Reti opening', pg_temp.cls(array['great_escape'], '1/2-1/2', pg_temp.pgn('1/2-1/2'))),
  ('a5', 't4', 'Dau Khuong Duy - Erigaisi Arjun', pg_temp.p('Dau Khuong Duy', 'Erigaisi Arjun', 2600, 2780, 12401137, 35009192, 'VIE', 'IND'), '0-1', pg_temp.pgn('0-1'), null, '2026-12-17', '2026-12-16', 'E60', null, null),
  ('a6', 't1', 'Legacy - Marker', pg_temp.p('Legacy', 'Marker', 1500, 1600, null, null), '1-0', E'1. e4 {[%chessever_annotation book_move] [%eval 0.2]} e5 1-0', '2026-12-19 10:00:00+00', '2026-12-19', '2026-12-19', null, null, null);

-- Not reports.
insert into public.games (id, tour_id, name, players, status, pgn, last_move_time, game_day, date_start, is_mirror) values
  ('n_live', 't1', 'Live - Game', pg_temp.p('Live', 'Game', 2500, 2500, 1, 2), '*', pg_temp.pgn('*'), '2026-12-20', '2026-12-20', '2026-12-20', false),
  ('n_mirror', 't1', 'Mirror - Copy', pg_temp.p('Mirror', 'Copy', 2500, 2500, 3, 4), '1-0', pg_temp.pgn('1-0'), '2026-12-20', '2026-12-20', '2026-12-20', true),
  ('n_evalonly', 't1', 'Eval - Only', pg_temp.p('Eval', 'Only', 2500, 2500, 5, 6), '1-0', E'1. e4 {[%eval 0.2]} e5 1-0', '2026-12-20', '2026-12-20', '2026-12-20', false),
  ('n_nagonly', 't1', 'Nag - Only', pg_temp.p('Nag', 'Only', 2500, 2500, 7, 8), '1-0', E'1. e4 $247 e5 1-0', '2026-12-20', '2026-12-20', '2026-12-20', false);

create function pg_temp.ids(p jsonb default '{}') returns text language plpgsql as $$
declare v text; begin
  execute 'select coalesce(string_agg(id, '','' order by ord), '''') from (select g.id, row_number() over () ord from public.search_report_games('
    || coalesce((select string_agg(format('%I := %L', k, case jsonb_typeof(val) when 'array' then (select array_agg(x)::text from jsonb_array_elements_text(val) x) else val #>> '{}' end) || case when jsonb_typeof(val) = 'array' then '::text[]' else '' end, ', ') from jsonb_each(p) e(k, val)), '')
    || ') g) x' into v;
  return v;
end $$;

do $$
declare v text;
begin
  -- Membership and order: last_move_time desc nulls last, id in byte order
  -- ('A4' < 'a1' in "C"). The three 10:00 games tie and sort by id.
  v := pg_temp.ids();
  assert v = 'a1,a2,a3,a6,A4,a5', 'order/membership: ' || v;
  assert (select count(*) from public.report_search) = 6, 'six rows';
  assert public.count_report_games() = 6;

  -- Paging by 2 and by 1 gives the same list, no duplicates, no gaps.
  declare
    acc text[] := '{}'; t timestamptz; i text; page record; n int;
  begin
    for n in 1 .. 2 loop
      acc := '{}'; t := null; i := null;
      loop
        declare got int := 0; begin
          for page in select g.id, g.last_move_time from public.search_report_games(p_after_time := t, p_after_id := i, p_limit := n) g loop
            acc := acc || page.id; t := page.last_move_time; i := page.id; got := got + 1;
          end loop;
          exit when got < n;
        end;
      end loop;
      assert array_to_string(acc, ',') = 'a1,a2,a3,a6,A4,a5', 'paging by ' || n || ': ' || array_to_string(acc, ',');
    end loop;
  end;

  -- Search: folded, any order, any field.
  assert pg_temp.ids('{"p_query":"magnus carlsen"}') = 'a1,A4';
  assert pg_temp.ids('{"p_query":"CARLSEN caruana"}') = 'a1';
  assert pg_temp.ids('{"p_query":"kessler"}') = 'a2';
  assert pg_temp.ids('{"p_query":"Keßler"}') = 'a2';
  assert pg_temp.ids('{"p_query":"muller"}') = 'a2';
  assert pg_temp.ids('{"p_query":"mueller"}') = 'a2';
  assert pg_temp.ids('{"p_query":"hellebo"}') = 'A4';
  assert pg_temp.ids('{"p_query":"istanbul"}') = 'a3';
  assert pg_temp.ids('{"p_query":"КАРЛСЕН"}') = 'a3';
  assert pg_temp.ids('{"p_query":"turkiye"}') = 'a1,a6', 'event name: ' || pg_temp.ids('{"p_query":"turkiye"}');
  assert pg_temp.ids('{"p_query":"najdorf"}') = 'a1';
  assert pg_temp.ids('{"p_query":"c42"}') = 'a3', 'PGN ECO tag is searchable';
  assert pg_temp.ids('{"p_query":"zzqqxx"}') = '';
  assert pg_temp.ids('{"p_query":"  ,, "}') = 'a1,a2,a3,a6,A4,a5', 'blank query is no filter';

  -- Types: only bound classifications (a2 is stale).
  assert pg_temp.ids('{"p_types":["comeback"]}') = '';
  assert pg_temp.ids('{"p_types":["one_blunder","great_escape"]}') = 'a1,A4';

  -- Player, colour, player-relative result.
  assert pg_temp.ids('{"p_fide_id":"1503014"}') = 'a1,A4';
  assert pg_temp.ids('{"p_fide_id":"1503014","p_color":"black"}') = 'A4';
  assert pg_temp.ids('{"p_fide_id":"1503014","p_player_results":["win"]}') = 'a1';
  assert pg_temp.ids('{"p_fide_id":"1503014","p_player_results":["draw","loss"]}') = 'A4';

  -- Result (all draw spellings), time control (event label; no event = unknown).
  assert pg_temp.ids('{"p_results":["draw"]}') = 'a3,A4';
  assert pg_temp.ids('{"p_results":["1-0","0-1"]}') = 'a1,a2,a6,a5';
  assert pg_temp.ids('{"p_time_controls":["blitz"]}') = 'a2,a3';
  assert pg_temp.ids('{"p_time_controls":["classical","unknown"]}') = 'a1,a6,a5';

  -- ECO: code, family, range, unknown; the PGN tag stands in for a null column.
  assert pg_temp.ids('{"p_eco":["B90"]}') = 'a1';
  assert pg_temp.ids('{"p_eco":["C"]}') = 'a3';
  assert pg_temp.ids('{"p_eco":["A0-B9"]}') = 'a1,A4';
  assert pg_temp.ids('{"p_eco":["?"]}') = 'a2,a6';
  assert pg_temp.ids('{"p_eco":["E6","?"]}') = 'a2,a6,a5';

  -- Rating: average counts an unrated side as 1800; max ignores unrated
  -- sides and a game with none fails any bound.
  assert pg_temp.ids('{"p_rating_min":"2800"}') = 'a1', 'avg >= 2800';
  assert pg_temp.ids('{"p_rating_max":"1800"}') = 'a3,a6', 'avg <= 1800 (a3 has no rating: 1800)';
  assert pg_temp.ids('{"p_rating_max":"1800","p_rating_basis":"max"}') = 'a6';
  assert pg_temp.ids('{"p_rating_min":"2100","p_rating_max":"2100","p_rating_basis":"max"}') = 'a2';

  -- Federation, title (either side).
  assert pg_temp.ids('{"p_feds":["tur","vie"]}') = 'a3,a5';
  assert pg_temp.ids('{"p_titles":["FM"]}') = 'a2';

  -- Dates: inclusive UTC days on the listed day (a5 has no last move: game_day).
  assert pg_temp.ids('{"p_date_from":"2026-12-17","p_date_to":"2026-12-18"}') = 'A4,a5';

  -- Combination.
  assert pg_temp.ids('{"p_query":"carlsen","p_results":["draw"],"p_time_controls":["rapid"]}') = 'A4';
  assert public.count_report_games(p_query := 'carlsen', p_results := array['draw']) = 1;

  -- Errors are 22023.
  begin perform pg_temp.ids('{"p_color":"white"}'); assert false, 'color without fide';
  exception when sqlstate '22023' then null; end;
  begin perform pg_temp.ids('{"p_eco":["Z99"]}'); assert false, 'bad eco';
  exception when sqlstate '22023' then null; end;
  begin perform pg_temp.ids('{"p_date_from":"2026-12-19","p_date_to":"2026-12-18"}'); assert false, 'dates backwards';
  exception when sqlstate '22023' then null; end;
end $$;

-- Review fixes (2026-12-21).
insert into public.games (id, tour_id, name, players, status, pgn, last_move_time, game_day, date_start) values
  ('m1', 't4', 'Mueller, Hans - Schroeder, Ina', pg_temp.p('Mueller, Hans', 'Schroeder, Ina', 2000, 2000, 7000001, 7000002), '1-0', pg_temp.pgn('1-0'), '2026-11-01 00:00:00+00', '2026-11-01', '2026-11-01'),
  ('inf', 't4', 'Ages - Away', pg_temp.p('Ages', 'Away', 2000, 2000, null, null), '1-0', pg_temp.pgn('1-0'), 'infinity', '2026-11-02', '2026-11-02');
update public.games set players = jsonb_set(players, '{0,fideId}', '1503014.0'::jsonb) where id = 'a5';

do $$
declare v text;
begin
  -- Umlauts match both ways.
  assert pg_temp.ids('{"p_query":"Müller"}') = 'a2,m1', 'Müller: ' || pg_temp.ids('{"p_query":"Müller"}');
  assert pg_temp.ids('{"p_query":"schröder"}') = 'm1';
  -- Titles, federations and FIDE ids are searchable words.
  assert pg_temp.ids('{"p_query":"GM Carlsen"}') = 'a1,A4';
  assert pg_temp.ids('{"p_query":"1503014"}') = 'a1,A4,a5', 'fide id word: ' || pg_temp.ids('{"p_query":"1503014"}');
  -- A float FIDE id is the integer.
  assert pg_temp.ids('{"p_fide_id":"1503014"}') = 'a1,A4,a5';
  -- infinity sorts first and never breaks the trigger or the cursor.
  v := pg_temp.ids();
  assert v = 'inf,a1,a2,a3,a6,A4,m1,a5', 'with infinity: ' || v;
  assert pg_temp.ids('{"p_after_time":"infinity","p_after_id":"inf","p_limit":"2"}') = 'a1,a2';
  -- Events by tour id.
  assert pg_temp.ids('{"p_tour_ids":["t3","t4"]}') = 'inf,A4,m1,a5';
  -- Fold: ǣ is decomposed before æ is spelled out.
  assert public.report_search_fold('Ǣsir') = 'aesir';
  -- Limit outside 1..100 and retired types are refused, never clamped.
  begin perform pg_temp.ids('{"p_limit":"150"}'); assert false, 'limit 150';
  exception when sqlstate '22023' then null; end;
  begin perform pg_temp.ids('{"p_types":["deadlock"]}'); assert false, 'deadlock';
  exception when sqlstate '22023' then null; end;
end $$;

-- Odd feed values never fail the games write.
insert into public.games (id, tour_id, name, players, status, pgn, last_move_time, game_day, date_start, report_game_classification) values
  ('odd', 't4', 'Odd - Feed', jsonb_build_array(jsonb_build_object('name','Odd','fideId',repeat('9', 4000)), jsonb_build_object('name','Feed','fideId','  123 ')), '1-0', pg_temp.pgn('1-0'), '2026-11-03', '2026-11-03', '2026-11-03',
   jsonb_build_object('version',1,'tags',jsonb_build_array(repeat('x',4000),'comeback'),'result','1-0','pgnHash',md5(pg_temp.pgn('1-0'))));
do $$ begin
  assert (select white_fide is null and black_fide = '123' and tags = '{comeback}' from public.report_search where game_id = 'odd'), 'odd values';
  begin perform public.count_report_games(p_feds := array(select 'X' || g from generate_series(1, 101) g)); assert false, 'array cap';
  exception when sqlstate '22023' then null; end;
end $$;
delete from public.games where id = 'odd';

-- A row whose game is gone (maintenance off) does not end paging early.
alter table public.games disable trigger report_search_sync_del;
delete from public.games where id in ('a2', 'a3');
alter table public.games enable trigger report_search_sync_del;
do $$
declare acc text[] := '{}'; t timestamptz; i text; page record; got int;
begin
  loop
    got := 0;
    for page in select g.id, g.last_move_time from public.search_report_games(p_after_time := t, p_after_id := i, p_limit := 2) g loop
      acc := acc || page.id; t := page.last_move_time; i := page.id; got := got + 1;
    end loop;
    exit when got < 2;
  end loop;
  assert array_to_string(acc, ',') = 'inf,a1,a6,A4,m1,a5', 'orphans skipped: ' || array_to_string(acc, ',');
  assert (select count(*) from public.report_search_drift(false) where kind = 'extra') = 2;
  perform public.report_search_refresh(array['a2', 'a3']);
  assert (select count(*) from public.report_search_drift(true)) = 0, 'refresh repairs';
end $$;
delete from public.games where id in ('m1', 'inf');
update public.games set players = jsonb_set(players, '{0,fideId}', '12401137'::jsonb) where id = 'a5';
insert into public.games (id, tour_id, name, players, status, pgn, last_move_time, game_day, date_start, eco, opening_name, report_game_classification) values
  ('a2', 't2', 'Keßler, Ulrich - Müller, Hans', pg_temp.p('Keßler, Ulrich', 'Müller, Hans', 2100, null, null, 4600001, 'GER', 'GER', null, 'FM'), '0-1', pg_temp.pgn('0-1'), '2026-12-19 10:00:00+00', '2026-12-19', '2026-12-19', null, null, pg_temp.cls(array['comeback'], '0-1', 'stale pgn')),
  ('a3', 't2', 'Карлсен, Магнус - İstanbul, Ali', pg_temp.p('Карлсен, Магнус', 'İstanbul, Ali', null, null, null, null, 'RUS', 'TUR', null, null), '½-½', pg_temp.pgn('1/2-1/2', E'\n[ECO "C42"]'), '2026-12-19 10:00:00+00', '2026-12-19', '2026-12-19', null, null, null);

-- The trigger keeps the table exact.
update public.games set report_game_classification = pg_temp.cls(array['comeback'], '0-1', pgn) where id = 'a2';
update public.games set pgn = pgn || ' ' where id = 'a1';                 -- a1's classification goes stale
update public.games set status = '*' where id = 'a6';                     -- reopened: no longer finished
update public.games set is_mirror = true where id = 'a5';                 -- became a mirror copy
update public.games set status = '1-0', pgn = pg_temp.pgn('1-0') where id = 'n_live';  -- finished
delete from public.games where id = 'a3';
update public.tours set name = 'Renamed Masters' where id = 't3';
update public.group_broadcasts set time_control = 'blitz' where id = 'gb1';
-- Renames are queued, not applied in the writer's transaction.
do $$ begin
  assert (select count(*) from public.report_search_dirty_tours) = 2, 'queued t3 and t1';
  assert pg_temp.ids('{"p_query":"renamed masters"}') = '', 'not yet applied';
end $$;
update public.group_broadcasts set time_control = 'BLITZ ' where id = 'gb1';  -- same list: not queued again
select public.report_search_process_dirty();
do $$ begin
  assert (select count(*) from public.report_search_dirty_tours) = 0, 'queue drained';
end $$;

do $$
begin
  assert pg_temp.ids() = 'n_live,a1,a2,A4', 'after writes: ' || pg_temp.ids();
  assert pg_temp.ids('{"p_types":["comeback"]}') = 'a2';
  assert pg_temp.ids('{"p_types":["one_blunder"]}') = '';
  assert pg_temp.ids('{"p_query":"renamed masters"}') = 'A4';
  assert pg_temp.ids('{"p_query":"rapid cup"}') = 'A4', 'group broadcast name still matches';
  assert pg_temp.ids('{"p_time_controls":["blitz"]}') = 'n_live,a1,a2';
  assert (select count(*) from public.report_search_drift(true)) = 0, 'no drift';
end $$;

select 'report_search tests passed' as result;
