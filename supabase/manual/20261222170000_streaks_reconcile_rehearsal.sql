-- Times one real run of the new streaks_reconcile_recent() and rolls it back.
-- Run with psql over a session connection, away from :07 and :37 (the Worker's
-- runs), before applying 20261222170000_streaks_reconcile_rotation.sql:
--   psql "$DATABASE_URL" -X -f supabase/manual/20261222170000_streaks_reconcile_rehearsal.sql
-- Apply only if the call takes under 15 s and no error is shown.
\set ON_ERROR_STOP on
begin;
set local lock_timeout = '2s';
set local statement_timeout = '30s';
\ir ../migrations/20261222170000_streaks_reconcile_rotation.sql
\timing on
select public.streaks_reconcile_recent(3);
\timing off
-- What the next mirror to gamebase would carry because of this run.
select (select count(*) from public.player_streak_game where xmin = pg_current_xact_id()::xid) as ledger_rows,
       (select count(*) from public.player_streak where xmin = pg_current_xact_id()::xid) as players,
       (select count(*) from public.player_streak_event where xmin = pg_current_xact_id()::xid) as events;
rollback;
