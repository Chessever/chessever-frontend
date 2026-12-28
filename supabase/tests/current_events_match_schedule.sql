-- Current 12 hours / chess.com 6 hours, and the Past handoff.
--
-- Runs in a scratch PostgreSQL with the migrations applied, never against a
-- real project. Every table, the views and both functions are cloned into
-- pg_temp, so no rows or definitions outside this session change.
begin;
create temp table group_broadcasts on commit drop as select * from public.group_broadcasts where false;
create temp table tours on commit drop as select * from public.tours where false;
create temp table rounds on commit drop as select * from public.rounds where false;
create temp table games on commit drop as select * from public.games where false;
create temp table settings on commit drop as select * from public.settings where false;
create temp table broadcast_event_pins on commit drop as select * from admin_portal.broadcast_event_pins where false;

do $clone$
declare
  def text;
begin
  -- Function and view bodies name their tables as public.x; point them here.
  def := pg_get_functiondef('public.live_between_games_group_broadcast_ids()'::regprocedure);
  def := regexp_replace(def, '\mpublic\.(games|tours|rounds|group_broadcasts)\M', 'pg_temp.\1', 'g');
  def := replace(def, 'FUNCTION public.live_between_games', 'FUNCTION pg_temp.live_between_games');
  execute def;

  -- Clone the current view first; For You and Past both read it.
  perform set_config('search_path', '', true);
  def := pg_get_viewdef('public.group_broadcasts_current'::regclass, true);
  perform set_config('search_path', 'public', true);
  def := regexp_replace(def, '\mpublic\.(games|tours|rounds|group_broadcasts)\M', 'pg_temp.\1', 'g');
  def := replace(def, 'admin_portal.broadcast_event_pins', 'pg_temp.broadcast_event_pins');
  execute 'create temp view current_clone as ' || def;

  perform set_config('search_path', '', true);
  def := pg_get_viewdef('public.group_broadcasts_past'::regclass, true);
  perform set_config('search_path', 'public', true);
  def := replace(def, 'public.group_broadcasts_current', 'pg_temp.current_clone');
  def := regexp_replace(def, '\mpublic\.(games|tours|rounds|group_broadcasts)\M', 'pg_temp.\1', 'g');
  def := replace(def, 'admin_portal.broadcast_event_pins', 'pg_temp.broadcast_event_pins');
  execute 'create temp view past_clone as ' || def;

  def := pg_get_functiondef('public.get_for_you_group_broadcasts(integer,integer,text[],integer,integer,text[])'::regprocedure);
  def := replace(def, 'public.group_broadcasts_current', 'pg_temp.current_clone');
  def := regexp_replace(def, '\mpublic\.(games|tours|rounds|group_broadcasts|settings)\M', 'pg_temp.\1', 'g');
  def := replace(def, 'FUNCTION public.get_for_you_group_broadcasts', 'FUNCTION pg_temp.get_for_you_group_broadcasts');
  def := replace(def, 'public.live_between_games_group_broadcast_ids()', 'pg_temp.live_between_games_group_broadcast_ids()');
  execute def;
end;
$clone$;

insert into pg_temp.settings(id, live_group_broadcast_ids) values (1, '{}');

insert into pg_temp.group_broadcasts(id, name, search, max_avg_elo, date_start, date_end, time_control) values
  ('round-11h50', 'Open Round', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('round-12h10', 'Open Round', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('move-11h50', 'Open Move', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('move-12h10', 'Open Move', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('web-round-5h50', 'Web Open', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('web-round-6h10', 'Web Open', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('web-move-5h50', 'Web Move', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('web-move-6h10', 'Web Move', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('loc-round-5h50', 'Venue Open', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('loc-round-6h10', 'Venue Open', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('name-round-5h50', 'Titled Tuesday Blitz', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('name-round-6h10', 'Bullet Brawl', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('lookalike-gashimov', 'Gashimov Open', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('lookalike-wr', 'WR Open', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('lookalike-loc', 'Baku Open', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('sched-normal', 'Scheduled Open', '{}', 2500, now() - interval '5 days', now() + interval '1 day', 'standard'),
  ('sched-chess', 'Scheduled Web Open', '{}', 2500, now() - interval '5 days', now() + interval '1 day', 'standard'),
  ('future-round-normal', 'Future Open', '{}', 2500, now() - interval '1 day', now() + interval '10 days', 'standard'),
  ('future-round-chess', 'Future Web Open', '{}', 2500, now() - interval '1 day', now() + interval '10 days', 'standard'),
  ('future-sched-normal', 'Future Scheduled Open', '{}', 2500, now() - interval '1 day', now() + interval '10 days', 'standard'),
  ('future-sched-chess', 'Future Scheduled Web Open', '{}', 2500, now() - interval '1 day', now() + interval '10 days', 'standard'),
  ('mixed-kept', 'Mixed Open', '{}', 2500, now() - interval '3 days', now() + interval '1 day', 'standard'),
  ('mixed-dropped', 'Mixed Old Open', '{}', 2500, now() - interval '3 days', now() + interval '1 day', 'standard'),
  ('mixed-undated-kept', 'Mixed Undated Open', '{}', 2500, now() - interval '5 days', now() - interval '8 hours', 'standard'),
  ('undated-normal-11h50', 'Undated Open', '{}', 2500, now() - interval '5 days', now() - interval '11 hours 50 minutes', 'standard'),
  ('undated-normal-12h10', 'Undated Open', '{}', 2500, now() - interval '5 days', now() - interval '12 hours 10 minutes', 'standard'),
  ('undated-chess-5h50', 'Undated Web Open', '{}', 2500, now() - interval '5 days', now() - interval '5 hours 50 minutes', 'standard'),
  ('undated-chess-6h10', 'Undated Web Open', '{}', 2500, now() - interval '5 days', now() - interval '6 hours 10 minutes', 'standard'),
  ('undated-null-end', 'Undated Open Ended', '{}', 2500, now() - interval '5 days', null, 'standard'),
  ('null-info', 'Null Info Open', '{}', 2500, now() - interval '2 days', now() - interval '1 day', 'standard'),
  ('mirror-only', 'Mirror Only Open', '{}', 2500, now() - interval '9 days', now() + interval '9 days', 'standard'),
  ('stale-rewrite', 'Stale Rewrite Open', '{}', 2500, now() - interval '9 days', now() - interval '6 days', 'standard'),
  ('future-only', 'Future Only Open', '{}', 2500, now() + interval '1 day', now() + interval '10 days', 'standard'),
  ('league', 'League Open', '{}', 2500, now() - interval '10 days', now() + interval '10 days', 'standard');

-- One pinned event with a low elo, to prove the pin wins the ordering.
update pg_temp.group_broadcasts set max_avg_elo = 100 where id = 'round-11h50';
insert into pg_temp.broadcast_event_pins(event_id, pinned_at) values ('round-11h50', now() - interval '1 hour');

insert into pg_temp.tours(id, name, slug, info, created_at, url, tier, dates, players, group_broadcast_id) values
  ('t-round-11h50', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'round-11h50'),
  ('t-round-12h10', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'round-12h10'),
  ('t-move-11h50', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'move-11h50'),
  ('t-move-12h10', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'move-12h10'),
  ('t-web-round-5h50', 'Tour', 't', '{"website":"https://www.chess.com/events/1"}', now(), 'u', 1, '{}', '[]', 'web-round-5h50'),
  ('t-web-round-6h10', 'Tour', 't', '{"website":"https://www.chess.com/events/1"}', now(), 'u', 1, '{}', '[]', 'web-round-6h10'),
  ('t-web-move-5h50', 'Tour', 't', '{"website":"https://www.chess.com/events/1"}', now(), 'u', 1, '{}', '[]', 'web-move-5h50'),
  ('t-web-move-6h10', 'Tour', 't', '{"website":"https://www.chess.com/events/1"}', now(), 'u', 1, '{}', '[]', 'web-move-6h10'),
  ('t-loc-round-5h50', 'Tour', 't', '{"location":"Online on chess.com"}', now(), 'u', 1, '{}', '[]', 'loc-round-5h50'),
  ('t-loc-round-6h10', 'Tour', 't', '{"location":"Online on chess.com"}', now(), 'u', 1, '{}', '[]', 'loc-round-6h10'),
  ('t-name-round-5h50', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'name-round-5h50'),
  ('t-name-round-6h10', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'name-round-6h10'),
  ('t-lookalike-gashimov', 'Tour', 't', '{"website":"https://gashimovchess.com/events"}', now(), 'u', 1, '{}', '[]', 'lookalike-gashimov'),
  ('t-lookalike-wr', 'Tour', 't', '{"website":"https://wr-chess.com/events"}', now(), 'u', 1, '{}', '[]', 'lookalike-wr'),
  ('t-lookalike-loc', 'Tour', 't', '{"location":"Gashimovchess.com, Baku"}', now(), 'u', 1, '{}', '[]', 'lookalike-loc'),
  ('t-sched-normal', 'Tour', 't', jsonb_build_object('matchSchedule', jsonb_build_array(
      jsonb_build_object('startsAt', to_char((now() - interval '8 hours') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')))), now(), 'u', 1, '{}', '[]', 'sched-normal'),
  ('t-sched-chess', 'Tour', 't', jsonb_build_object('website', 'https://chess.com/events/2', 'matchSchedule', jsonb_build_array(
      jsonb_build_object('startsAt', to_char((now() - interval '8 hours') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')))), now(), 'u', 1, '{}', '[]', 'sched-chess'),
  ('t-future-round-normal', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'future-round-normal'),
  ('t-future-round-chess', 'Tour', 't', '{"website":"https://chess.com/events/3"}', now(), 'u', 1, '{}', '[]', 'future-round-chess'),
  ('t-future-sched-normal', 'Tour', 't', jsonb_build_object('matchSchedule', jsonb_build_array(
      jsonb_build_object('startsAt', to_char((now() + interval '2 days') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')))), now(), 'u', 1, '{}', '[]', 'future-sched-normal'),
  ('t-future-sched-chess', 'Tour', 't', jsonb_build_object('website', 'https://chess.com/events/4', 'matchSchedule', jsonb_build_array(
      jsonb_build_object('startsAt', to_char((now() + interval '2 days') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')))), now(), 'u', 1, '{}', '[]', 'future-sched-chess'),
  ('t-mixed-kept-chess', 'Tour', 't', '{"website":"https://www.chess.com/events/5"}', now(), 'u', 1, '{}', '[]', 'mixed-kept'),
  ('t-mixed-kept-normal', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'mixed-kept'),
  ('t-mixed-dropped-chess', 'Tour', 't', '{"website":"https://www.chess.com/events/6"}', now(), 'u', 1, '{}', '[]', 'mixed-dropped'),
  ('t-mixed-dropped-normal', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'mixed-dropped'),
  ('t-mixed-undated-kept-chess', 'Tour', 't', '{"website":"https://www.chess.com/events/7"}', now(), 'u', 1, '{}', '[]', 'mixed-undated-kept'),
  ('t-mixed-undated-kept-normal', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'mixed-undated-kept'),
  ('t-undated-normal-11h50', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'undated-normal-11h50'),
  ('t-undated-normal-12h10', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'undated-normal-12h10'),
  ('t-undated-chess-5h50', 'Tour', 't', '{"website":"https://www.chess.com/events/8"}', now(), 'u', 1, '{}', '[]', 'undated-chess-5h50'),
  ('t-undated-chess-6h10', 'Tour', 't', '{"website":"https://www.chess.com/events/8"}', now(), 'u', 1, '{}', '[]', 'undated-chess-6h10'),
  ('t-undated-null-end', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'undated-null-end'),
  ('t-null-info', 'Tour', 't', null, now(), 'u', 1, '{}', '[]', 'null-info'),
  ('t-mirror-only', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'mirror-only'),
  ('t-stale-rewrite', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'stale-rewrite'),
  ('t-future-only', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'future-only'),
  ('t-league', 'Tour', 't', '{}', now(), 'u', 1, '{}', '[]', 'league');

insert into pg_temp.rounds(id, slug, tour_id, tour_slug, name, created_at, starts_at, url) values
  ('r-round-11h50', 'r', 't-round-11h50', 't', 'R1', now(), now() - interval '11 hours 50 minutes', 'u'),
  ('r-round-12h10', 'r', 't-round-12h10', 't', 'R1', now(), now() - interval '12 hours 10 minutes', 'u'),
  ('r-move-11h50', 'r', 't-move-11h50', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-move-12h10', 'r', 't-move-12h10', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-web-round-5h50', 'r', 't-web-round-5h50', 't', 'R1', now(), now() - interval '5 hours 50 minutes', 'u'),
  ('r-web-round-6h10', 'r', 't-web-round-6h10', 't', 'R1', now(), now() - interval '6 hours 10 minutes', 'u'),
  ('r-web-move-5h50', 'r', 't-web-move-5h50', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-web-move-6h10', 'r', 't-web-move-6h10', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-loc-round-5h50', 'r', 't-loc-round-5h50', 't', 'R1', now(), now() - interval '5 hours 50 minutes', 'u'),
  ('r-loc-round-6h10', 'r', 't-loc-round-6h10', 't', 'R1', now(), now() - interval '6 hours 10 minutes', 'u'),
  ('r-name-round-5h50', 'r', 't-name-round-5h50', 't', 'R1', now(), now() - interval '5 hours 50 minutes', 'u'),
  ('r-name-round-6h10', 'r', 't-name-round-6h10', 't', 'R1', now(), now() - interval '6 hours 10 minutes', 'u'),
  ('r-lookalike-gashimov', 'r', 't-lookalike-gashimov', 't', 'R1', now(), now() - interval '8 hours', 'u'),
  ('r-lookalike-wr', 'r', 't-lookalike-wr', 't', 'R1', now(), now() - interval '8 hours', 'u'),
  ('r-lookalike-loc', 'r', 't-lookalike-loc', 't', 'R1', now(), now() - interval '8 hours', 'u'),
  ('r-sched-normal', 'r', 't-sched-normal', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-sched-chess', 'r', 't-sched-chess', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-future-round-normal', 'r', 't-future-round-normal', 't', 'R1', now(), now() + interval '2 days', 'u'),
  ('r-future-round-chess', 'r', 't-future-round-chess', 't', 'R1', now(), now() + interval '2 days', 'u'),
  ('r-future-sched-normal', 'r', 't-future-sched-normal', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-future-sched-chess', 'r', 't-future-sched-chess', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-mixed-kept-chess', 'r', 't-mixed-kept-chess', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-mixed-kept-normal', 'r', 't-mixed-kept-normal', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-mixed-dropped-chess', 'r', 't-mixed-dropped-chess', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-mixed-dropped-normal', 'r', 't-mixed-dropped-normal', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-undated-normal-11h50', 'r', 't-undated-normal-11h50', 't', 'R1', now(), null, 'u'),
  ('r-null-info', 'r', 't-null-info', 't', 'R1', now(), now() - interval '8 hours', 'u'),
  ('r-mirror-only', 'r', 't-mirror-only', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-stale-rewrite', 'r', 't-stale-rewrite', 't', 'R9', now(), now() - interval '6 days', 'u'),
  ('r-future-only', 'r', 't-future-only', 't', 'R1', now(), now() + interval '5 days', 'u'),
  ('r-league-old', 'r', 't-league', 't', 'R1', now(), now() - interval '2 days', 'u'),
  ('r-league-next', 'r', 't-league', 't', 'R2', now(), now() + interval '5 days', 'u');

insert into pg_temp.games(id, round_id, round_slug, tour_id, tour_slug, status, last_move, last_move_time, is_mirror) values
  ('g-move-11h50', 'r-move-11h50', 'r', 't-move-11h50', 't', '1-0', 'e4', now() - interval '11 hours 50 minutes', false),
  ('g-move-12h10', 'r-move-12h10', 'r', 't-move-12h10', 't', '1-0', 'e4', now() - interval '12 hours 10 minutes', false),
  ('g-web-move-5h50', 'r-web-move-5h50', 'r', 't-web-move-5h50', 't', '1-0', 'e4', now() - interval '5 hours 50 minutes', false),
  ('g-web-move-6h10', 'r-web-move-6h10', 'r', 't-web-move-6h10', 't', '1-0', 'e4', now() - interval '6 hours 10 minutes', false),
  ('g-mixed-kept-chess', 'r-mixed-kept-chess', 'r', 't-mixed-kept-chess', 't', '1-0', 'e4', now() - interval '8 hours', false),
  ('g-mixed-kept-normal', 'r-mixed-kept-normal', 'r', 't-mixed-kept-normal', 't', '1-0', 'e4', now() - interval '8 hours', false),
  ('g-mixed-dropped-chess', 'r-mixed-dropped-chess', 'r', 't-mixed-dropped-chess', 't', '1-0', 'e4', now() - interval '8 hours', false),
  ('g-mixed-dropped-normal', 'r-mixed-dropped-normal', 'r', 't-mixed-dropped-normal', 't', '1-0', 'e4', now() - interval '13 hours', false),
  ('g-mirror-only', 'r-mirror-only', 'r', 't-mirror-only', 't', '1-0', 'e4', now() - interval '1 hour', true),
  ('g-stale-rewrite', 'r-stale-rewrite', 'r', 't-stale-rewrite', 't', '1-0', 'e4', now() - interval '1 hour', false);

do $checks$
declare
  expected_current constant text[] := array[
    'future-round-chess', 'future-round-normal', 'future-sched-chess', 'future-sched-normal',
    'loc-round-5h50', 'lookalike-gashimov', 'lookalike-loc', 'lookalike-wr',
    'mixed-kept', 'mixed-undated-kept', 'move-11h50', 'name-round-5h50',
    'null-info', 'round-11h50', 'sched-normal', 'undated-chess-5h50',
    'undated-normal-11h50', 'undated-null-end', 'web-move-5h50', 'web-round-5h50'];
  expected_past constant text[] := array[
    'league', 'loc-round-6h10', 'mirror-only', 'mixed-dropped',
    'move-12h10', 'name-round-6h10', 'round-12h10', 'sched-chess',
    'stale-rewrite', 'undated-chess-6h10', 'undated-normal-12h10',
    'web-move-6h10', 'web-round-6h10'];
  got text[];
  first_id text;
  props record;
begin
  select array_agg(id order by id) into got from pg_temp.current_clone;
  if got is distinct from expected_current then
    raise exception 'group_broadcasts_current ids: expected %, got %', expected_current, got;
  end if;

  select array_agg(id order by id) into got from pg_temp.past_clone;
  if got is distinct from expected_past then
    raise exception 'group_broadcasts_past ids: expected %, got %', expected_past, got;
  end if;

  select array_agg(id order by id) into got
  from pg_temp.get_for_you_group_broadcasts(100, 0, null, null, null, null);
  if got is distinct from expected_current then
    raise exception 'get_for_you_group_broadcasts ids: expected %, got %', expected_current, got;
  end if;

  select id into first_id
  from pg_temp.get_for_you_group_broadcasts(100, 0, null, null, null, null)
  limit 1;
  if first_id is distinct from 'round-11h50' then
    raise exception 'pinned event should sort first in For You, got %', first_id;
  end if;

  if exists (
    select 1 from pg_temp.current_clone c join pg_temp.past_clone p on p.id = c.id
  ) then
    raise exception 'current and past overlap';
  end if;

  -- Every started event with a tour is in exactly one of the two lists.
  if exists (
    select 1
    from pg_temp.group_broadcasts gb
    where gb.date_start < now()
      and exists (select 1 from pg_temp.tours t where t.group_broadcast_id = gb.id)
      and (select count(*) from (
        select id from pg_temp.current_clone where id = gb.id
        union all
        select id from pg_temp.past_clone where id = gb.id
      ) both_ids) <> 1
  ) then
    raise exception 'a started event is missing from or repeated across current and past';
  end if;

  -- Old builds and chessever.com read these columns by name.
  select array_agg(attname::text order by attnum) into got
  from pg_attribute
  where attrelid = 'public.group_broadcasts_current'::regclass and attnum > 0 and not attisdropped;
  if got is distinct from array['id','created_at','name','search','max_avg_elo','date_start','date_end',
      'time_control','date_closest_round','pinned_at'] then
    raise exception 'group_broadcasts_current columns changed: %', got;
  end if;

  select array_agg(attname::text order by attnum) into got
  from pg_attribute
  where attrelid = 'public.group_broadcasts_past'::regclass and attnum > 0 and not attisdropped;
  if got is distinct from array['id','created_at','name','search','max_avg_elo','date_start','date_end',
      'time_control','pinned_at'] then
    raise exception 'group_broadcasts_past columns changed: %', got;
  end if;

  -- Helper shape: immutable, parallel safe, inlinable (no search_path).
  select provolatile, proparallel, proconfig into props
  from pg_proc
  where oid = 'public.is_chesscom_event(jsonb,text)'::regprocedure;
  if props.provolatile is distinct from 'i'
     or props.proparallel is distinct from 's'
     or props.proconfig is not null then
    raise exception 'is_chesscom_event properties changed: %', props;
  end if;

  if public.is_chesscom_event('{"website":"https://www.chess.com/x"}', 'Open') is not true
     or public.is_chesscom_event('{"website":"http://chess.com"}', 'Open') is not true
     or public.is_chesscom_event('{"location":"Online on chess.com"}', 'Open') is not true
     or public.is_chesscom_event('{}', 'Titled Tuesday') is not true
     or public.is_chesscom_event('{"website":"https://gashimovchess.com/x"}', 'Open') is not false
     or public.is_chesscom_event('{"website":"https://wr-chess.com/x"}', 'Open') is not false
     or public.is_chesscom_event('{"location":"gashimovchess.com"}', 'Open') is not false
     or public.is_chesscom_event(null, 'Open') is not false
     or public.is_chesscom_event('{}', null) is not false then
    raise exception 'is_chesscom_event matched or nulled incorrectly';
  end if;
end;
$checks$;

-- Anon reads both views and executes both functions.
set local role anon;
do $anon$
declare
  n integer;
  b boolean;
begin
  select count(*) into n from public.group_broadcasts_current;
  select count(*) into n from public.group_broadcasts_past;
  select count(*) into n from public.get_for_you_group_broadcasts(1, 0, null, null, null, null);
  b := public.is_chesscom_event('{}'::jsonb, 'Open');
  if b is not false then
    raise exception 'is_chesscom_event wrong under anon';
  end if;
end;
$anon$;
reset role;

-- The broadcasting API reads Current with its own role, granted nothing by name.
do $api$
begin
  if exists (select 1 from pg_roles where rolname = 'broadcast_api')
     and not has_function_privilege('broadcast_api', 'public.is_chesscom_event(jsonb,text)', 'execute') then
    raise exception 'broadcast_api cannot execute is_chesscom_event, so it cannot read Current';
  end if;
end;
$api$;
rollback;
