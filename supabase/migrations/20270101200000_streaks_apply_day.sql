-- streaks_apply_recent(p_days, p_max_rows) looks for unrecorded games in its
-- whole window on every call, to record 60 rows. With the window at 6 days and
-- the World Rapid & Blitz in it that takes 4-7 s, and most calls pass
-- PostgREST's 8 s limit and record nothing. Since 2026-12-29 11:37Z the ledger
-- lacks about 8,500 rows of 2,300 players, nearly all of 29 and 30 December.
--
-- Reading the games is not what is slow (73 ms for all 6 days). The old query
-- decides per game whether its event is online, with three regular expressions,
-- and calls player_streak_fide() up to ten times a game.
--
-- streaks_apply_day() records one day per call. It decides "online" once per
-- event, drops games that are already recorded before the costly part, and reads
-- each FIDE id once. The read, measured on production on 2026-12-31: 373 ms for
-- 29 December with all 5,350 rows missing, 185 ms for 30 December, 12-90 ms for
-- a day with little to do. What it records is the same, see the test.
--
-- player_streak_maintenance.apply_from is the oldest day that may still lack
-- games. It moves on only when a day is complete, so a pause or an outage of any
-- length is caught up by itself. Days are worked oldest first, because a later
-- loss would make the wins before it look irrelevant. For the same reason never
-- call it by hand for a day later than apply_from.
--
-- Additive: streaks_apply_recent stays for the Worker that is live now
-- (chessever_cloudflare, apps/streaks). Apply this before the new Worker.
-- Not at :07, :22 or :37.
-- Undo: supabase/rollbacks/20270101200000_streaks_apply_day_rollback.sql
-- Test: supabase/tests/streaks_apply_day.sql

BEGIN;
SET LOCAL lock_timeout = '2s';

ALTER TABLE public.player_streak_maintenance ADD COLUMN IF NOT EXISTS apply_from date;
COMMENT ON COLUMN public.player_streak_maintenance.apply_from IS
  'Oldest game day that may still lack ledger rows. streaks_apply_day moves it on.';
-- The last days known to be complete are before this one.
UPDATE public.player_streak_maintenance SET apply_from = '2026-12-24' WHERE singleton AND apply_from IS NULL;

CREATE OR REPLACE FUNCTION public.streaks_apply_day(
  p_day date DEFAULT NULL, p_max_rows integer DEFAULT 60, p_days integer DEFAULT 2)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_started   timestamptz := clock_timestamp();
  -- Results of the last p_days days may still come in late: always look again.
  v_recent    date := current_date - GREATEST(1, LEAST(COALESCE(p_days, 2), 30));
  v_max       integer := GREATEST(1, LEAST(COALESCE(p_max_rows, 60), 2000));
  v_day       date;
  v_new       integer := 0;
  v_inserted  integer := 0;
  v_next      date;
BEGIN
  -- The lock of streaks_apply_recent: the two never run together.
  IF NOT pg_try_advisory_xact_lock(hashtext('player_streak_apply')) THEN
    RETURN jsonb_build_object('skipped', 'locked');
  END IF;

  -- No day given: the oldest one that may lack games. LEAST ignores NULL.
  v_day := COALESCE(p_day, LEAST((SELECT apply_from FROM player_streak_maintenance WHERE singleton), v_recent));
  IF v_day > current_date THEN RAISE EXCEPTION 'streaks_apply_day: % is in the future', v_day; END IF;

  WITH source AS MATERIALIZED (
    SELECT g.id, g.tour_id, g.player_fide_ids
    FROM games g
    WHERE NOT g.is_mirror
      AND g.game_day = v_day
      AND g.status IN ('1-0', '0-1')
      AND (g.last_move_time IS NULL OR g.last_move_time < now() - interval '15 minutes')
      AND jsonb_typeof(g.players) = 'array'
      AND jsonb_array_length(g.players) >= 2
  ), online AS MATERIALIZED (
    SELECT t.id
    FROM (SELECT DISTINCT tour_id FROM source) s
    JOIN tours t ON t.id = s.tour_id
    LEFT JOIN group_broadcasts gb ON gb.id = t.group_broadcast_id
    WHERE player_streak_is_online(t.name, gb.name, t.info ->> 'location', t.info ->> 'website')
  ), fresh AS MATERIALIZED (
    -- Cheap, on ids alone: games with a tracked player who does not have them.
    SELECT s.id
    FROM source s
    WHERE NOT EXISTS (SELECT 1 FROM online o WHERE o.id = s.tour_id)
      AND EXISTS (
        SELECT 1
        FROM unnest(s.player_fide_ids) AS x(fide_id)
        JOIN player_streak ps ON ps.fide_id = x.fide_id
        WHERE ps.seeded_at IS NOT NULL
          AND (ps.anchor_loss_game_id IS NULL OR ps.anchor_loss_game_day <= v_day)
          AND NOT EXISTS (SELECT 1 FROM player_streak_game l WHERE l.fide_id = x.fide_id AND l.game_id = s.id)
      )
  ), played AS (
    SELECT g.id, g.game_day, g.status, g.time_start, g.last_move_time, g.live_ply_count,
           g.tour_id, g.round_id, r.name AS round_name, r.starts_at AS round_starts_at,
           g.players -> 0 AS white_p, g.players -> 1 AS black_p,
           once.white_fide, once.black_fide, once.sort_at
    FROM fresh
    JOIN games g ON g.id = fresh.id
    LEFT JOIN rounds r ON r.id = g.round_id
    -- OFFSET 0 keeps these to one call a game.
    CROSS JOIN LATERAL (
      SELECT player_streak_fide(g.players -> 0 -> 'fideId') AS white_fide,
             player_streak_fide(g.players -> 1 -> 'fideId') AS black_fide,
             player_streak_sort_at(g.game_day, g.time_start, r.starts_at, g.last_move_time) AS sort_at
      OFFSET 0
    ) once
  ), sided AS (
    SELECT p.*, side.fide_id, side.color,
           CASE WHEN (side.color = 'white') = (p.status = '1-0') THEN 'win' ELSE 'loss' END AS result,
           CASE WHEN side.color = 'white' THEN p.white_p ELSE p.black_p END AS me_p,
           CASE WHEN side.color = 'white' THEN p.black_p ELSE p.white_p END AS opp_p,
           CASE WHEN side.color = 'white' THEN p.black_fide ELSE p.white_fide END AS opp_fide,
           ps.anchor_loss_game_id, ps.anchor_loss_game_day, ps.anchor_loss_sort_at,
           concat_ws('|',
             COALESCE(p.white_fide::text, lower(COALESCE(p.white_p ->> 'name', ''))),
             COALESCE(p.black_fide::text, lower(COALESCE(p.black_p ->> 'name', ''))),
             p.game_day::text,
             p.status,
             COALESCE(p.live_ply_count::text, '')
           ) AS fingerprint
    FROM played p
    CROSS JOIN LATERAL (VALUES ('white', p.white_fide), ('black', p.black_fide)) AS side(color, fide_id)
    JOIN player_streak ps ON ps.fide_id = side.fide_id
    WHERE p.white_fide IS DISTINCT FROM p.black_fide
      AND ps.seeded_at IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM player_streak_game l WHERE l.fide_id = side.fide_id AND l.game_id = p.id)
  ), deduped AS (
    SELECT DISTINCT ON (s.fide_id, s.fingerprint) s.*
    FROM sided s
    ORDER BY s.fide_id, s.fingerprint, s.last_move_time NULLS LAST, s.id
  ), missing AS MATERIALIZED (
    SELECT d.*
    FROM deduped d
    -- A game older than the anchor loss can never change the streak. A player
    -- with no anchor yet takes everything, so their first loss anchors.
    WHERE (d.anchor_loss_game_id IS NULL
           OR (d.game_day, d.sort_at, d.id) >= (d.anchor_loss_game_day, d.anchor_loss_sort_at, d.anchor_loss_game_id))
      -- A rebroadcast copy of a game already recorded under another id is not new.
      AND NOT EXISTS (SELECT 1 FROM player_streak_game l WHERE l.fide_id = d.fide_id AND l.fingerprint = d.fingerprint)
  ), ins AS (
    INSERT INTO player_streak_game (
      fide_id, game_id, fingerprint, game_day, sort_at, color, result, status,
      player_name, player_rating, opponent_fide_id, opponent_name, opponent_title,
      opponent_fed, opponent_rating, tour_id, tour_name, round_id, round_name,
      round_starts_at, group_broadcast_id, group_broadcast_name, time_control,
      time_start, last_move_time, live_ply_count, seeded
    )
    SELECT
      m.fide_id, m.id, m.fingerprint, m.game_day, m.sort_at, m.color, m.result, m.status,
      m.me_p ->> 'name', NULLIF(m.me_p ->> 'rating', '')::integer,
      m.opp_fide, m.opp_p ->> 'name', m.opp_p ->> 'title', m.opp_p ->> 'fed',
      NULLIF(m.opp_p ->> 'rating', '')::integer,
      m.tour_id, t.name, m.round_id, m.round_name, m.round_starts_at,
      t.group_broadcast_id, gb.name, gb.time_control,
      m.time_start, m.last_move_time, m.live_ply_count, false
    FROM (SELECT * FROM missing ORDER BY fide_id, sort_at, id LIMIT v_max) m
    LEFT JOIN tours t ON t.id = m.tour_id
    LEFT JOIN group_broadcasts gb ON gb.id = t.group_broadcast_id
    ORDER BY m.fide_id, m.sort_at, m.id
    ON CONFLICT DO NOTHING
    RETURNING 1
  )
  SELECT (SELECT count(*) FROM missing), (SELECT count(*) FROM ins) INTO v_new, v_inserted;

  IF v_new = v_inserted THEN
    IF v_day < current_date THEN v_next := v_day + 1; END IF;
    UPDATE player_streak_maintenance SET apply_from = v_day + 1
    WHERE singleton AND apply_from = v_day AND v_day < v_recent;
  END IF;

  INSERT INTO player_streak_run (scope, step, started_at, finished_at, summary)
  VALUES ('apply', 'apply_day', v_started, clock_timestamp(),
          jsonb_build_object('day', v_day, 'candidates', v_new, 'inserted', v_inserted, 'remaining', v_new - v_inserted));

  -- `remaining` is about this day, `next` is the day to go on with.
  RETURN jsonb_build_object(
    'day', v_day,
    'next', v_next,
    'candidates', v_new,
    'inserted', v_inserted,
    'remaining', v_new - v_inserted,
    'ms', round(extract(epoch FROM clock_timestamp() - v_started) * 1000)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.streaks_apply_day(date, integer, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.streaks_apply_day(date, integer, integer) TO service_role;

COMMIT;
