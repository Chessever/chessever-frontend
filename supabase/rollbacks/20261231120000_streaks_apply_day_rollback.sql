-- Rollback for 20261231120000_streaks_apply_day.sql. First put the previous
-- Worker back (it calls streaks_apply_recent, which was never changed).
-- Recorded games stay: they are right, and the old function would add the same.
BEGIN;
SET LOCAL lock_timeout = '2s';
DROP FUNCTION IF EXISTS public.streaks_apply_day(date, integer, integer);
ALTER TABLE public.player_streak_maintenance DROP COLUMN IF EXISTS apply_from;
COMMIT;
