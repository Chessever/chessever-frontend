-- Run by hand with psql after 20261222100000_current_events_match_schedule.sql
-- (NOT inside a transaction, NOT via `supabase db push`, which wraps files in
-- a transaction and would reject CONCURRENTLY):
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/manual/20261222100001_tours_match_schedule_index_concurrently.sql
--
-- Applied to production (oelbsuggrzyqwzmvidju) on 2026-12-21 23:31Z: valid, 16 kB;
-- the schedule lookup went from a 17 ms scan to a 0.8 ms index scan.
--
-- group_broadcasts_current and get_for_you_group_broadcasts look for tours
-- whose info.matchSchedule is an array. Without this index that is a scan of
-- every tour's info (11.9k tours, 3,147 buffers, about 17 ms of the view's
-- 30 ms on 2026-12-21). The predicate below is the readers' own WHERE clause
-- verbatim, so the planner reads only the tours that carry a schedule (one
-- tour on 2026-12-21). The readers are correct without it, only slower.
--
-- Check after the build (expect "Index Scan using idx_tours_match_schedule"):
--   explain select id from public.group_broadcasts_current;
--
-- Safe to re-run: IF NOT EXISTS skips a valid index. If a previous concurrent
-- build was interrupted it leaves an INVALID index of the same name; drop that
-- one (DROP INDEX CONCURRENTLY) and re-run.
create index concurrently if not exists idx_tours_match_schedule
  on public.tours (group_broadcast_id)
  where jsonb_typeof(info->'matchSchedule') = 'array';
