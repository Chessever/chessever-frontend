-- Current events: a multi-day match round (20261222100000).
--
-- Runs in a scratch PostgreSQL with the migrations applied, never against a
-- real project. Every table, the view and both functions are cloned into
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

  def := pg_get_functiondef('public.get_for_you_group_broadcasts(integer,integer,text[],integer,integer,text[])'::regprocedure);
  def := regexp_replace(def, '\mpublic\.(games|tours|rounds|group_broadcasts|settings)\M', 'pg_temp.\1', 'g');
  def := replace(def, 'FUNCTION public.get_for_you_group_broadcasts', 'FUNCTION pg_temp.get_for_you_group_broadcasts');
  def := replace(def, 'public.live_between_games_group_broadcast_ids()', 'pg_temp.live_between_games_group_broadcast_ids()');
  execute def;

  perform set_config('search_path', '', true);
  def := pg_get_viewdef('public.group_broadcasts_current'::regclass, true);
  perform set_config('search_path', 'public', true);
  def := regexp_replace(def, '\mpublic\.(games|tours|rounds|group_broadcasts)\M', 'pg_temp.\1', 'g');
  def := replace(def, 'admin_portal.broadcast_event_pins', 'pg_temp.broadcast_event_pins');
  execute 'create temp view current_clone as ' || def;
end;
$clone$;

insert into pg_temp.settings(id, live_group_broadcast_ids) values (1, '{}');

insert into pg_temp.group_broadcasts(id, name, search, date_start, date_end) values
  -- One round for the whole stage, last match 20 hours ago.
  ('match-recent', 'Match, played 20h ago', '{}', now() - interval '36 days', now() + interval '47 days'),
  -- Same shape, last match and last move two days ago.
  ('match-old', 'Match, played 2d ago', '{}', now() - interval '36 days', now() + interval '47 days'),
  -- Next match in two days, nothing played lately.
  ('match-upcoming', 'Match in 2d', '{}', now() - interval '36 days', now() + interval '47 days'),
  -- Ended six days ago; the source rewrote a game an hour ago.
  ('stale-rewrite', 'Old event touched again', '{}', now() - interval '9 days', now() - interval '6 days'),
  -- Last round started 25h ago, its last game ended 20h ago.
  ('classical-late', 'Classical, late finish', '{}', now() - interval '3 days', now() - interval '1 day'),
  -- Recent moves only on its Combined (mirror) section.
  ('mirror-only', 'Mirror moves only', '{}', now() - interval '9 days', now() + interval '9 days'),
  -- A round tomorrow: current before this change too.
  ('window', 'Round tomorrow', '{}', now() - interval '3 days', now() + interval '3 days');

insert into pg_temp.tours(id, name, slug, info, created_at, url, tier, dates, players, group_broadcast_id) values
  ('t-match-recent', 'Knockout', 'k', jsonb_build_object('matchSchedule', jsonb_build_array(
      jsonb_build_object('startsAt', to_char((now() - interval '20 hours') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
      'not an object')), now(), 'u', 1, '{}', '[]', 'match-recent'),
  ('t-match-old', 'Knockout', 'k', jsonb_build_object('matchSchedule', jsonb_build_array(
      jsonb_build_object('startsAt', to_char((now() - interval '2 days') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
      jsonb_build_object('startsAt', 'garbage'))), now(), 'u', 1, '{}', '[]', 'match-old'),
  ('t-match-upcoming', 'Knockout', 'k', jsonb_build_object('matchSchedule', jsonb_build_array(
      jsonb_build_object('startsAt', to_char((now() + interval '2 days') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')))),
      now(), 'u', 1, '{}', '[]', 'match-upcoming'),
  ('t-stale', 'Open', 'o', '{}', now(), 'u', 1, '{}', '[]', 'stale-rewrite'),
  ('t-classical', 'Open', 'o', '{}', now(), 'u', 1, '{}', '[]', 'classical-late'),
  ('t-real', 'Group A', 'a', '{}', now(), 'u', 1, '{}', '[]', 'mirror-only'),
  ('t-mirror', 'Combined', 'c', '{}', now(), 'u', 1, '{}', '[]', 'mirror-only'),
  ('t-window', 'Open', 'o', '{}', now(), 'u', 1, '{}', '[]', 'window');
update pg_temp.tours set is_mirror = true where id = 't-mirror';

insert into pg_temp.rounds(id, slug, tour_id, tour_slug, name, created_at, starts_at, url) values
  ('r-match-recent', 'qf', 't-match-recent', 'k', 'QF', now(), now() - interval '6 days', 'u'),
  ('r-match-old', 'qf', 't-match-old', 'k', 'QF', now(), now() - interval '6 days', 'u'),
  ('r-match-upcoming', 'qf', 't-match-upcoming', 'k', 'QF', now(), now() - interval '10 days', 'u'),
  ('r-stale', 'r9', 't-stale', 'o', 'R9', now(), now() - interval '6 days', 'u'),
  ('r-classical', 'r9', 't-classical', 'o', 'R9', now(), now() - interval '25 hours', 'u'),
  ('r-real', 'r1', 't-real', 'a', 'R1', now(), now() - interval '5 days', 'u'),
  ('r-mirror', 'r1', 't-mirror', 'c', 'R1', now(), now() - interval '5 days', 'u'),
  ('r-window', 'r1', 't-window', 'o', 'R1', now(), now() + interval '1 day', 'u');

insert into pg_temp.games(id, round_id, round_slug, tour_id, tour_slug, status, last_move, last_move_time, is_mirror) values
  ('g-match-recent', 'r-match-recent', 'qf', 't-match-recent', 'k', '1-0', 'e4', now() - interval '20 hours', false),
  ('g-match-old', 'r-match-old', 'qf', 't-match-old', 'k', '1-0', 'e4', now() - interval '2 days', false),
  ('g-stale', 'r-stale', 'r9', 't-stale', 'o', '1-0', 'e4', now() - interval '1 hour', false),
  ('g-classical', 'r-classical', 'r9', 't-classical', 'o', '1-0', 'e4', now() - interval '20 hours', false),
  ('g-real', 'r-real', 'r1', 't-real', 'a', '1-0', 'e4', now() - interval '3 days', false),
  ('g-mirror', 'r-mirror', 'r1', 't-mirror', 'c', '1-0', 'e4', now() - interval '1 hour', true),
  ('g-future', 'r-real', 'r1', 't-real', 'a', '*', 'e4', now() + interval '1 hour', false);

do $checks$
declare
  expected constant text[] := array['classical-late', 'match-recent', 'match-upcoming', 'window'];
  got text[];
begin
  select array_agg(id order by id) into got from pg_temp.current_clone;
  if got is distinct from expected then
    raise exception 'group_broadcasts_current ids: expected %, got %', expected, got;
  end if;

  select array_agg(id order by id) into got from pg_temp.get_for_you_group_broadcasts(100, 0, null, null, null, null);
  if got is distinct from expected then
    raise exception 'get_for_you_group_broadcasts ids: expected %, got %', expected, got;
  end if;

  -- Old builds and chessever.com read these columns by name.
  select array_agg(attname::text order by attnum) into got
  from pg_attribute
  where attrelid = 'public.group_broadcasts_current'::regclass and attnum > 0 and not attisdropped;
  if got is distinct from array['id','created_at','name','search','max_avg_elo','date_start','date_end',
      'time_control','date_closest_round','pinned_at'] then
    raise exception 'group_broadcasts_current columns changed: %', got;
  end if;
end;
$checks$;
rollback;
