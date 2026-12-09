-- The Repertoire's reads of the position index (20261208120000).
--
-- Applied on its own, once the backfill has filled the index: until then
-- the app gets PGRST202 for these two functions and reads games as build
-- 39.34.1 does.
--
-- Both match a Repertoire entry in four ways:
--   - by position, in a settled game: position_keys, through the GIN index;
--   - by position, in a game in play: live_keys of the few hundred rows in
--     play (game_position_index_live_day_idx), compared in the row;
--   - by ECO code (p_eco_codes): the index row's code, else games.eco;
--   - by ECO code for a game the index cannot answer for
--     (p_unindexed_eco_codes): a game with no index row, or whose row is
--     not 'ok' (unparsed, or partial: its keys stop early), matches by
--     games.eco. A named line sends its codes here, so a game the indexer
--     has not reached (down, behind, or older than the backfill floor) is
--     found as build 39.34.1 found it.
--
-- What the fallback does not cover: a game whose 'ok' row is stale, because
-- the game was rewritten (a hydrated shell, a corrected move, code or day)
-- after it was indexed. Until the row is written again the game matches by
-- its old keys and old code, and not by its new ones. How long that lasts:
--   - moving now, or moved in the last half hour: the live job, within a
--     minute;
--   - game_day in the last 7 days: the sweep, within 10 minutes (the last
--     2 days down to a PGN rewrite that keeps length, plies, last move and
--     final position);
--   - game_day 8 to 90 days back: the backfill's re-check, within 6 hours;
--   - game_day further back, with a row written while it was inside 90
--     days: the backfill's weekly re-check of those rows, within 7 days;
--   - a game moved to a day further back than 90 days that never had rows
--     (older than the rollout's backfill): its row keeps the old day, so
--     neither day finds it by position until a manual sweep or backfill
--     with a floor that reaches it.
--
-- Additive and safe to run twice: create or replace, one definition each
-- (neither existed before). Record a psql apply with
--   supabase migration repair --status applied 20261208120200
--
-- Off switch (no DROP, no REVOKE: a revoked function answers 42501, which
-- the app shows as an error): replace each body with one that raises 42883
-- naming the function. The app (repertoireRpcRejected in
-- lib/repository/supabase/game/game_repository.dart) treats a 42883 that
-- names repertoire_games or repertoire_newest_day as "no such function",
-- reads by ECO code as 39.34.1 does, and asks again after ten minutes.
-- Grants and the comment are kept. Running this file again switches them
-- back on. supabase/tests/game_position_index.sql runs both ways.
--   create or replace function public.repertoire_games(
--     p_position_keys text[] default null, p_eco_codes text[] default null,
--     p_day_from date default null, p_day_to date default null,
--     p_unindexed_eco_codes text[] default null)
--   returns setof public.games language plpgsql stable set search_path = ''
--   as $off$ begin
--     raise exception 'function public.repertoire_games is switched off'
--       using errcode = '42883';
--   end $off$;
--   create or replace function public.repertoire_newest_day(
--     p_before date default null, p_min_rating integer default null,
--     p_max_rating integer default null, p_eco_codes text[] default null,
--     p_time_controls text[] default null, p_live_only boolean default false,
--     p_completed_only boolean default false, p_search text default null,
--     p_results text[] default null, p_min_year integer default null,
--     p_max_year integer default null, p_online boolean default null,
--     p_position_keys text[] default null,
--     p_unindexed_eco_codes text[] default null)
--   returns date language plpgsql stable set search_path = ''
--   as $off$ begin
--     raise exception 'function public.repertoire_newest_day is switched off'
--       using errcode = '42883';
--   end $off$;
--   notify pgrst, 'reload schema';

begin;

set local lock_timeout = '5s';

-- The games of [p_day_from, p_day_to] (game_day, inclusive) that a
-- Repertoire entry matches: the mainline passes through one of
-- [p_position_keys] (four-field FEN keys as text), or the ECO code is one of
-- [p_eco_codes] (the index row's, else games.eco), or the game has no 'ok'
-- index row and games.eco is one of [p_unindexed_eco_codes]. A null or empty
-- array matches nothing on its side.
--
-- Returns `games` rows, so PostgREST chains select (with embeds), filters,
-- order and range on the result exactly as on the table, with one rule:
-- PostgREST builds the result from the selected columns only, so every
-- column a request filters or orders on must also be in its select
-- (order=last_move_time.desc needs last_move_time in select=), or the
-- request fails with 42703.
--
-- plpgsql, planned on each call with the values of that call
-- (plan_cache_mode): a `language sql` body is planned without them, and so
-- is anything behind a sub-select. Measured on production (PostgreSQL 15.8,
-- 2026-12-08) the SQL form read every game of a position from the index and
-- only then kept the day asked for: the day list was a filter, not part of
-- the index condition. Here the keys and the days are values the planner
-- sees, and each day meets the index as an equality, which an index
-- condition always takes: one probe per day, whether the position is in ten
-- games or in half of them.
create or replace function public.repertoire_games(
  p_position_keys text[] default null,
  p_eco_codes text[] default null,
  p_day_from date default null,
  p_day_to date default null,
  p_unindexed_eco_codes text[] default null
)
returns setof public.games
language plpgsql
stable
set search_path = ''
set plan_cache_mode = force_custom_plan
as $$
#variable_conflict use_column
declare
  -- The keys as the index stores them. Empty matches nothing.
  v_hashes bigint[] := array(
    select distinct public.repertoire_position_key_hash(k)
    from pg_catalog.unnest(p_position_keys) k
    where k is not null
  );
  -- The days of a window of up to three months; empty for a longer one.
  v_days date[] := '{}';
  v_long boolean := coalesce(p_day_to - p_day_from > 92, false);
  -- Which branches can match at all.
  v_has_keys boolean;
  v_has_codes boolean := coalesce(pg_catalog.cardinality(p_eco_codes), 0) > 0;
  v_has_unindexed boolean :=
    coalesce(pg_catalog.cardinality(p_unindexed_eco_codes), 0) > 0;
begin
  v_has_keys := pg_catalog.cardinality(v_hashes) > 0;
  if p_day_to - p_day_from between 0 and 92 then
    v_days := array(
      select d::date
      from pg_catalog.generate_series(
        p_day_from::timestamp, p_day_to::timestamp, interval '1 day'
      ) d
    );
  end if;

  -- The matching ids are found once (materialized), then their rows are
  -- read by primary key. Written as `games where id in (...)` the planner
  -- may run the whole union again for every game of the day (a nested-loop
  -- semi join), and a branch whose list is empty still runs: measured on
  -- production on 2026-12-09, one key on the live day took 1.3 to 1.9 s
  -- that way, for 244 games. Each branch is guarded by its own list, so an
  -- empty list is a constant false the plan drops.
  return query
  with hit as materialized (
    -- By position, settled, up to three months: one probe per day.
    select h.game_id
    from pg_catalog.unnest(v_days) span(game_day)
    cross join lateral (
      select i.game_id
      from public.game_position_index i
      where i.game_day = span.game_day
        and i.position_keys operator(pg_catalog.&&) v_hashes
    ) h
    where v_has_keys
    union all
    -- By position, settled, a longer window: from the keys alone, each
    -- row's day read from the row. (`+ 0` keeps the day out of the index
    -- condition: a range there would read every day's entries.)
    select i.game_id
    from public.game_position_index i
    where v_long
      and v_has_keys
      and i.position_keys operator(pg_catalog.&&) v_hashes
      and i.game_day + 0 >= p_day_from
      and i.game_day + 0 <= p_day_to
    union all
    -- By position, in play: the rows in play of the window.
    select i.game_id
    from public.game_position_index i
    where v_has_keys
      and i.is_live
      and i.game_day >= p_day_from
      and i.game_day <= p_day_to
      and i.live_keys operator(pg_catalog.&&) v_hashes
    union all
    -- By ECO code, from the index.
    select i.game_id
    from public.game_position_index i
    where v_has_codes
      and i.eco = any (p_eco_codes)
      and i.game_day >= p_day_from
      and i.game_day <= p_day_to
    union all
    -- By ECO code, for a game whose index row has no code or does not
    -- exist yet.
    select u.id
    from public.games u
    where v_has_codes
      and u.eco = any (p_eco_codes)
      and u.game_day >= p_day_from
      and u.game_day <= p_day_to
      and not exists (
        select 1
        from public.game_position_index i
        where i.game_id = u.id
          and i.eco is not null
      )
    union all
    -- By games.eco, for a game the index cannot answer for: no row, or a
    -- row that is not 'ok'.
    select u.id
    from public.games u
    where v_has_unindexed
      and u.eco = any (p_unindexed_eco_codes)
      and u.game_day >= p_day_from
      and u.game_day <= p_day_to
      and not exists (
        select 1
        from public.game_position_index i
        where i.game_id = u.id
          and i.parse_status = 'ok'
      )
  )
  select g.*
  from public.games g
  where g.id in (select hit.game_id from hit)
    and g.game_day >= p_day_from
    and g.game_day <= p_day_to;
end;
$$;

comment on function public.repertoire_games(text[], text[], date, date, text[]) is
  'Games of [p_day_from, p_day_to] matching a Repertoire entry: by position '
  '(settled keys through the GIN index, keys of games in play in the row), by '
  'ECO code, or by games.eco for games without an ''ok'' index row. PostgREST '
  'builds the result from the selected columns only: every column a request '
  'filters or orders on must also be in select=, or it fails with 42703.';

-- The newest game_day, not in the future and strictly older than
-- [p_before] when given, that holds at least one in-scope game matching the
-- Repertoire entry. It is get_current_smart_event_day (20261111200000)
-- with one change: the ECO predicate is the Repertoire match of
-- repertoire_games. Every other parameter and predicate is that function's,
-- in its words. With no keys and no codes it matches nothing and returns
-- null.
--
-- Never a scan of every day. Codes walk their own index newest first, as
-- before. A position is looked up in windows of 1, 3, 9 and 27 days back
-- from the newest day allowed, one index probe per day plus the rows in
-- play, and only then from the key alone: a position in half of all games
-- is found in the first window, a rare one in a few probes. Each source only
-- looks at days newer than the best day already found.
--
-- Measured on 1,000,000 games and index rows (PostgreSQL 16, warm, 2026-12-08):
--   - a rare or a common key, or a key only games in play reach: under 1.5 ms;
--   - a common key with min rating 2700: 0.6 ms;
--   - p_unindexed_eco_codes alone, with every game of the code indexed: 95 ms
--     (it passes the code's 43,000 indexed games once); with index rows for
--     the last 90 days only, as after the default backfill: 24 ms;
--   - worst case: a key in half of all games with a search no game passes:
--     1.4 s. It reads every one of that key's 500,000 games once in the tail
--     join. get_current_smart_event_day takes 0.8 s for the same search,
--     with no key, on the same data. The answer stays exact; a statement
--     timeout there is an honest error, never a wrong "no newer day".
create or replace function public.repertoire_newest_day(
  p_before date default null,
  p_min_rating integer default null,
  p_max_rating integer default null,
  p_eco_codes text[] default null,
  p_time_controls text[] default null,
  p_live_only boolean default false,
  p_completed_only boolean default false,
  p_search text default null,
  p_results text[] default null,
  p_min_year integer default null,
  p_max_year integer default null,
  p_online boolean default null,
  p_position_keys text[] default null,
  p_unindexed_eco_codes text[] default null
)
returns date
language plpgsql
stable
set search_path = ''
as $function$
declare
  predicates text := 'g.game_day is not null
    and g.game_day <= (now() at time zone ''UTC'')::date
    and exists (select 1 from public.rounds r where r.id = g.round_id
      and (r.starts_at is null or r.starts_at <= now()))
    and not g.is_mirror';
  v_today date := (pg_catalog.now() at time zone 'UTC')::date;
  v_codes text[];
  v_hashes bigint[];
  v_unindexed text[];
  -- The newest day that may be returned, and the day every candidate must
  -- be newer than (null: no such day).
  v_hi date;
  v_lo date;
  v_best date;
  v_day date;
  v_days date[];
  v_window integer;
  v_top date;
  v_bottom date;
begin
  -- Build only the selected predicates. EXECUTE prevents a generic prepared
  -- plan for one filter from being reused for another. Every user value is
  -- bound through USING, never concatenated into SQL.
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

  select pg_catalog.array_agg(distinct c)
    into v_codes
  from pg_catalog.unnest(p_eco_codes) c
  where c is not null;
  select pg_catalog.array_agg(distinct public.repertoire_position_key_hash(k))
    into v_hashes
  from pg_catalog.unnest(p_position_keys) k
  where k is not null;
  select pg_catalog.array_agg(distinct c)
    into v_unindexed
  from pg_catalog.unnest(p_unindexed_eco_codes) c
  where c is not null;
  if v_codes is null and v_hashes is null and v_unindexed is null then
    return null;
  end if;

  -- Bounds the predicates above already imply, stated as days so the index
  -- walks start and stop in the right place. They exclude nothing the
  -- predicates would keep.
  v_hi := v_today;
  if p_before is not null then
    v_hi := least(v_hi, p_before - 1);
  end if;
  if p_max_year is not null then
    v_hi := least(v_hi, pg_catalog.make_date(p_max_year + 1, 1, 1) - 1);
  end if;
  if p_min_year is not null then
    v_lo := pg_catalog.make_date(p_min_year, 1, 1) - 1;
  end if;
  if p_live_only and not p_completed_only then
    -- A live game moved in the last eight hours, so its day is today or
    -- yesterday; one more day of room for a day written in another zone.
    v_lo := greatest(
      v_lo,
      ((pg_catalog.now() - interval '8 hours') at time zone 'UTC')::date - 2
    );
  end if;

  -- 1. ECO codes, from the index: each code newest day first.
  if v_codes is not null and (v_lo is null or v_hi > v_lo) then
    execute
      'select max(hit.game_day) from unnest($4) code(eco)
       cross join lateral (
         select g.game_day
         from public.game_position_index i
         join public.games g on g.id = i.game_id
         where i.eco = code.eco
           and i.game_day <= $16
           and ($15::date is null or i.game_day > $15)
           and g.game_day = i.game_day
           and ' || predicates || '
         order by i.game_day desc
         limit 1
       ) hit'
      into v_day
      using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
        p_live_only, p_completed_only, btrim(p_search), p_results,
        p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_hi,
        v_unindexed;
    if v_day is not null then
      v_best := v_day;
      v_lo := greatest(v_lo, v_day);
    end if;
  end if;

  -- 2. Positions: settled rows through the GIN index, rows in play through
  -- their partial index.
  if v_hashes is not null then
    v_top := v_hi;
    v_window := 1;
    v_day := null;
    while v_window <= 27 and (v_lo is null or v_top > v_lo) loop
      v_bottom := v_top - v_window + 1;
      if v_lo is not null then
        v_bottom := greatest(v_bottom, v_lo + 1);
      end if;
      select pg_catalog.array_agg(d::date)
        into v_days
      from pg_catalog.generate_series(
        v_bottom::timestamp, v_top::timestamp, interval '1 day'
      ) d;
      execute
        'select c.game_day
         from (
           select i.game_id, i.game_day
           from public.game_position_index i
           where i.game_day = any($14)
             and i.position_keys operator(pg_catalog.&&) $13
           union all
           select i.game_id, i.game_day
           from public.game_position_index i
           where i.is_live
             and i.game_day = any($14)
             and i.live_keys operator(pg_catalog.&&) $13
           order by 2 desc
           offset 0
         ) c
         where exists (
           select 1 from public.games g
           where g.id = c.game_id
             and g.game_day = c.game_day
             and ' || predicates || '
         )
         order by c.game_day desc
         limit 1'
        into v_day
        using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
          p_live_only, p_completed_only, btrim(p_search), p_results,
          p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_top,
          v_unindexed;
      exit when v_day is not null;
      v_top := v_bottom - 1;
      v_window := v_window * 3;
    end loop;

    if v_day is null and (v_lo is null or v_top > v_lo) then
      -- Not in the last 40 days: from the keys alone. (`+ 0` keeps the day
      -- out of the index condition, where a range would read every day.)
      -- One join over everything older, not a game at a time: a filter that
      -- almost nothing passes (a search with no match) is then applied once
      -- to `games`, not tried on each of a common position's games in turn.
      execute
        'select max(g.game_day)
         from (
           select i.game_id, i.game_day
           from public.game_position_index i
           where i.position_keys operator(pg_catalog.&&) $13
             and i.game_day + 0 <= $16
             and ($15::date is null or i.game_day + 0 > $15)
           union all
           select i.game_id, i.game_day
           from public.game_position_index i
           where i.is_live
             and i.game_day <= $16
             and ($15::date is null or i.game_day > $15)
             and i.live_keys operator(pg_catalog.&&) $13
         ) i
         join public.games g
           on g.id = i.game_id
          and g.game_day = i.game_day
         where ' || predicates
        into v_day
        using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
          p_live_only, p_completed_only, btrim(p_search), p_results,
          p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_top,
          v_unindexed;
    end if;

    if v_day is not null then
      v_best := greatest(v_best, v_day);
      v_lo := greatest(v_lo, v_day);
    end if;
  end if;

  -- 3. ECO codes, for games whose index row has no code or does not exist
  -- yet: games.eco, as get_current_smart_event_day reads it.
  if v_codes is not null and (v_lo is null or v_hi > v_lo) then
    execute
      'select max(hit.game_day) from unnest($4) code(eco)
       cross join lateral (
         select g.game_day from public.games g
         where g.eco = code.eco
           and g.game_day <= $16
           and ($15::date is null or g.game_day > $15)
           and ' || predicates || '
           and not exists (
             select 1 from public.game_position_index i
             where i.game_id = g.id and i.eco is not null
           )
         order by g.game_day desc nulls last
         limit 1
       ) hit'
      into v_day
      using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
        p_live_only, p_completed_only, btrim(p_search), p_results,
        p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_hi,
        v_unindexed;
    if v_day is not null then
      v_best := greatest(v_best, v_day);
      v_lo := greatest(v_lo, v_day);
    end if;
  end if;

  -- 4. Codes of a named line, for games the index cannot answer for (no
  -- row, or a row that is not 'ok'): games.eco, newest day first. Below the
  -- backfill floor no game has a row, so the walk stops at its first game
  -- there; above it, it passes the indexed games of the code once, and
  -- only down to the best day already found.
  if v_unindexed is not null and (v_lo is null or v_hi > v_lo) then
    execute
      'select max(hit.game_day) from unnest($17) code(eco)
       cross join lateral (
         select g.game_day from public.games g
         where g.eco = code.eco
           and g.game_day <= $16
           and ($15::date is null or g.game_day > $15)
           and ' || predicates || '
           and not exists (
             select 1 from public.game_position_index i
             where i.game_id = g.id and i.parse_status = ''ok''
           )
         order by g.game_day desc nulls last
         limit 1
       ) hit'
      into v_day
      using p_before, p_min_rating, p_max_rating, v_codes, p_time_controls,
        p_live_only, p_completed_only, btrim(p_search), p_results,
        p_min_year, p_max_year, p_online, v_hashes, v_days, v_lo, v_hi,
        v_unindexed;
    v_best := greatest(v_best, v_day);
  end if;

  return v_best;
end;
$function$;

-- The app reads.
revoke all on function public.repertoire_games(text[], text[], date, date, text[]) from public;
revoke all on function public.repertoire_newest_day(date, integer, integer, text[], text[], boolean, boolean, text, text[], integer, integer, boolean, text[], text[]) from public;
grant execute on function public.repertoire_games(text[], text[], date, date, text[]) to anon, authenticated, service_role;
grant execute on function public.repertoire_newest_day(date, integer, integer, text[], text[], boolean, boolean, text, text[], integer, integer, boolean, text[], text[]) to anon, authenticated, service_role;

commit;

notify pgrst, 'reload schema';
