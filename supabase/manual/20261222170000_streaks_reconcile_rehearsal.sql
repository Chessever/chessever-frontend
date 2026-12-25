-- Times one real run of the new streaks_reconcile_recent() and rolls it back.
-- Run it with \i from a psql session that has done `set role postgres`, before
-- applying 20261222170000_streaks_reconcile_rotation.sql, in the windows and
-- with the lease check of docs/db_timeouts_migration_journal.md.
-- Apply only if the call takes under 15 s, no error is shown and the counts are
-- not all zero. After an error type `rollback;` and `\timing off`.
\set ON_ERROR_STOP on
begin;
set local lock_timeout = '2s';
set local statement_timeout = '30s';
\ir ../migrations/20261222170000_streaks_reconcile_rotation.sql
\timing on
select public.streaks_reconcile_recent(3) as result \gset
\timing off
\echo :result
-- A run that was skipped because another one held the lock measured nothing.
select :'result'::jsonb ? 'slot' as ran \gset
\if :ran
\else
  do $$ begin raise exception 'the run was skipped: this measured nothing'; end $$;
\endif
-- Rows written by this run, its triggers included.
select (select count(*) from public.player_streak_game where xmin = pg_current_xact_id()::xid) as ledger_rows,
       (select count(*) from public.player_streak where xmin = pg_current_xact_id()::xid) as players,
       (select count(*) from public.player_streak_event where xmin = pg_current_xact_id()::xid) as events;
rollback;
