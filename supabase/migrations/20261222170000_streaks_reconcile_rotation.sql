-- NOT APPLIED. Needs the owner's yes before it runs on production.
--
-- streaks_reconcile_recent() re-read the whole streak ledger (209k rows, each
-- joined to games) twice per run. It passed PostgREST's 8 s limit on
-- 2026-10-03 and has failed on every half-hourly run since, so streaks have
-- not picked up corrected or deleted games from that day on.
--
-- Now every run checks the last p_days game days plus one 48th of the ledger:
-- about 10k rows instead of 209k, twice. That read took 0.56 s on production
-- on 2026-12-22. The whole ledger is still covered once a day; a slot whose
-- run fails waits for the next day. A game moved to its surviving copy takes
-- that copy's details a day later instead of 30 minutes later, and when two
-- rows turn out to be the same game either one may be kept.
--
-- The first day also clears the backlog since October. In one slot of 4,465
-- rows, 170 pointed at a game that no longer exists and 22 had another result.
-- Before applying, time one slot of the new body in begin; ... rollback; and
-- keep it away from :07 and :37. The 30 s limit is for those runs: PostgREST applies a function's own
-- statement_timeout to the call. The Worker waits 60 s.
--
-- Same signature, owner and grants. The Worker (chessever_cloudflare,
-- apps/streaks) needs no change. Its result gains a "slot" key.
-- Undo: supabase/rollbacks/20261222170000_streaks_reconcile_rotation_rollback.sql
-- Test: supabase/tests/streaks_reconcile_rotation.sql

CREATE OR REPLACE FUNCTION public.streaks_reconcile_recent(p_days integer DEFAULT 3)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET statement_timeout TO '30s'
AS $function$
DECLARE
  v_started   timestamptz := clock_timestamp();
  v_since     date := current_date - GREATEST(1, LEAST(COALESCE(p_days, 3), 30));
  v_flipped   integer := 0;
  v_repointed integer := 0;
  v_removed   integer := 0;
  -- Half-hour of the UTC day, 0-47. The Worker runs at :07 and :37.
  v_slot      integer := (floor(extract(epoch FROM now()) / 1800)::bigint % 48)::integer;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('player_streak_reconcile')) THEN
    RETURN jsonb_build_object('skipped', 'locked');
  END IF;

  -- Every run checks the last p_days game days plus one 48th of the whole
  -- ledger, so a late correction to an old game is found within a day.
  -- Checking all of it each run passed the 8 s limit on 2026-10-03.
  DROP TABLE IF EXISTS pg_temp._streak_sources;
  CREATE TEMP TABLE _streak_sources ON COMMIT DROP AS
  SELECT l.id, l.fide_id, g.id AS game_id, g.status, g.game_day,
         g.time_start, g.last_move_time, g.live_ply_count,
         player_streak_sort_at(g.game_day, g.time_start, r.starts_at, g.last_move_time) AS sort_at,
         player_streak_fide(g.players -> 0 -> 'fideId') AS white_fide,
         player_streak_fide(g.players -> 1 -> 'fideId') AS black_fide,
         g.players -> 0 AS white_p, g.players -> 1 AS black_p,
         player_streak_is_online(t.name, gb.name, t.info ->> 'location', t.info ->> 'website') AS online
  FROM player_streak_game l
  LEFT JOIN games g ON g.id = l.game_id AND NOT g.is_mirror
  LEFT JOIN rounds r ON r.id = g.round_id
  LEFT JOIN tours t ON t.id = g.tour_id
  LEFT JOIN group_broadcasts gb ON gb.id = t.group_broadcast_id
  WHERE (g.last_move_time IS NULL OR g.last_move_time < now() - interval '15 minutes')
    AND (l.game_day >= v_since OR l.id % 48 = v_slot);
  ANALYZE _streak_sources;

  -- Identity corrections must also revisit the actual participant's coverage.
  UPDATE player_streak SET coverage_checked_at = NULL
  WHERE fide_id IN (
    SELECT unnest(ARRAY[s.fide_id,s.white_fide,s.black_fide])
    FROM _streak_sources s
    WHERE NOT COALESCE(s.fide_id IN (s.white_fide,s.black_fide), false)
  );

  DROP TABLE IF EXISTS pg_temp._streak_corrections;
  CREATE TEMP TABLE _streak_corrections ON COMMIT DROP AS
  SELECT s.id, s.fide_id, s.game_id, s.status, s.game_day, s.sort_at, s.live_ply_count,
         CASE WHEN s.white_fide = s.fide_id THEN 'white' ELSE 'black' END AS color,
         CASE WHEN (s.white_fide = s.fide_id AND s.status = '1-0')
                OR (s.black_fide = s.fide_id AND s.status = '0-1') THEN 'win' ELSE 'loss' END AS result,
         CASE WHEN s.white_fide = s.fide_id THEN s.white_p ELSE s.black_p END AS me_p,
         CASE WHEN s.white_fide = s.fide_id THEN s.black_p ELSE s.white_p END AS opp_p,
         CASE WHEN s.white_fide = s.fide_id THEN s.black_fide ELSE s.white_fide END AS opponent_fide_id,
         concat_ws('|', COALESCE(s.white_fide::text, lower(COALESCE(s.white_p ->> 'name', ''))),
           COALESCE(s.black_fide::text, lower(COALESCE(s.black_p ->> 'name', ''))),
           s.game_day::text, s.status, COALESCE(s.live_ply_count::text, '')) AS fingerprint
  FROM _streak_sources s
  WHERE s.status IN ('1-0', '0-1') AND s.game_day IS NOT NULL AND s.game_day <= current_date
    AND s.fide_id IN (s.white_fide,s.black_fide)
    AND s.white_fide IS DISTINCT FROM s.black_fide AND NOT s.online;

  -- Two corrected copies may converge on the same fingerprint.
  DELETE FROM player_streak_game l USING _streak_corrections c
  WHERE l.id = c.id AND EXISTS (
    SELECT 1 FROM _streak_corrections other
    WHERE other.fide_id = c.fide_id AND other.fingerprint = c.fingerprint AND other.id < c.id
  );

  -- A corrected copy may now match a game already retained. Keep one row.
  DELETE FROM player_streak_game l USING _streak_corrections c
  WHERE l.id = c.id AND EXISTS (
    SELECT 1 FROM player_streak_game other
    WHERE other.fide_id = l.fide_id AND other.fingerprint = c.fingerprint AND other.id <> l.id
  );

  WITH upd AS (
    UPDATE player_streak_game l
    SET status = c.status, color = c.color,
        result = c.result,
        game_day = c.game_day, sort_at = c.sort_at, fingerprint = c.fingerprint,
        live_ply_count = c.live_ply_count,
        player_name = c.me_p ->> 'name', player_rating = NULLIF(c.me_p ->> 'rating', '')::integer,
        opponent_rating = NULLIF(c.opp_p ->> 'rating', '')::integer, opponent_fide_id = c.opponent_fide_id,
        opponent_name = c.opp_p ->> 'name', opponent_title = c.opp_p ->> 'title',
        opponent_fed = c.opp_p ->> 'fed', updated_at = now()
    FROM _streak_corrections c
    WHERE l.id = c.id AND (l.status,l.color,l.result,l.game_day,l.sort_at,l.fingerprint,l.live_ply_count,l.player_name,l.opponent_fide_id,l.opponent_name,l.opponent_title,l.opponent_fed,l.player_rating,l.opponent_rating)
      IS DISTINCT FROM (c.status,c.color,c.result,c.game_day,c.sort_at,c.fingerprint,c.live_ply_count,c.me_p ->> 'name',c.opponent_fide_id,c.opp_p ->> 'name',c.opp_p ->> 'title',c.opp_p ->> 'fed',NULLIF(c.me_p ->> 'rating', '')::integer,NULLIF(c.opp_p ->> 'rating', '')::integer)
    RETURNING l.fide_id
  ), dirty AS (
    UPDATE player_streak SET coverage_checked_at = NULL
    WHERE fide_id IN (SELECT fide_id FROM upd)
  ) SELECT count(*) INTO v_flipped FROM upd;

  -- Vanished games: prefer re-pointing the row at an equivalent copy (the
  -- same OTB game carried by another tour) so a deleted duplicate broadcast
  -- is a no-op instead of a removal followed by a re-add.
  WITH gone AS (
    SELECT l.id, l.fide_id, l.game_day, l.fingerprint
    FROM _streak_sources s
    JOIN player_streak_game l ON l.id = s.id
    WHERE s.game_id IS NULL
  ), repl AS (
    SELECT gone.id, c.game_id, c.tour_id, c.tour_name, c.round_id, c.round_name,
           c.round_starts_at, c.group_broadcast_id, c.group_broadcast_name, c.time_control
    FROM gone
    CROSS JOIN LATERAL player_streak_candidate_games(gone.fide_id, gone.game_day) c
    WHERE c.fingerprint = gone.fingerprint
  ), upd AS (
    UPDATE player_streak_game l
    SET game_id = repl.game_id, tour_id = repl.tour_id, tour_name = repl.tour_name,
        round_id = repl.round_id, round_name = repl.round_name,
        round_starts_at = repl.round_starts_at, group_broadcast_id = repl.group_broadcast_id,
        group_broadcast_name = repl.group_broadcast_name, time_control = repl.time_control,
        updated_at = now()
    FROM repl
    WHERE l.id = repl.id
      AND NOT EXISTS (SELECT 1 FROM player_streak_game x WHERE x.fide_id = l.fide_id AND x.game_id = repl.game_id)
    RETURNING 1
  )
  SELECT count(*) INTO v_repointed FROM upd;

  -- A corrected FIDE ID must not leave a win/loss on the former player.
  -- Eligibility changes (online event, invalid date, non-decisive result) also
  -- withdraw the row, after the same finality delay used for new games.
  WITH gone AS (
    SELECT s.id
    FROM _streak_sources s
    WHERE s.game_id IS NULL OR s.status IS NULL OR s.status NOT IN ('1-0', '0-1')
      OR s.game_day IS NULL OR s.game_day > current_date
      OR NOT COALESCE(s.fide_id IN (s.white_fide,s.black_fide), false)
      OR s.white_fide IS NOT DISTINCT FROM s.black_fide OR s.online
  ), del AS (
    DELETE FROM player_streak_game l
    USING gone
    WHERE l.id = gone.id
      AND NOT EXISTS (SELECT 1 FROM _streak_sources s WHERE s.id = l.id AND s.game_id IS NULL
        AND EXISTS (SELECT 1 FROM games g WHERE g.id = l.game_id AND NOT g.is_mirror))
    RETURNING l.fide_id
  ), dirty AS (
    UPDATE player_streak SET coverage_checked_at = NULL
    WHERE fide_id IN (SELECT fide_id FROM del)
  )
  SELECT count(*) INTO v_removed FROM del;

  INSERT INTO player_streak_run (scope, step, started_at, finished_at, summary)
  VALUES ('reconcile', 'reconcile_recent', v_started, clock_timestamp(),
          jsonb_build_object('since', v_since, 'slot', v_slot, 'flipped', v_flipped, 'repointed', v_repointed, 'removed', v_removed));

  RETURN jsonb_build_object(
    'since', v_since,
    'slot', v_slot,
    'flipped', v_flipped,
    'repointed', v_repointed,
    'removed', v_removed,
    'ms', round(extract(epoch FROM clock_timestamp() - v_started) * 1000)
  );
END;
$function$;
