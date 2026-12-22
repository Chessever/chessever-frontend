-- NOT APPLIED. Approved by the owner on 2026-12-22; run it last.
--
-- The monthly FIDE import rewrites too few rows of chess_players to start
-- autovacuum, and the website's ranking counts are only fast on pages VACUUM
-- has marked all-visible (chess_players_ranking_counts_idx). The import cannot
-- run VACUUM itself, so the database does.
--
-- 05:25 UTC on the 2nd and 5th follows an import that is on time or a few days
-- late. The 12th, 19th and 26th catch a later one (December's list went live on
-- the 22nd). A run with nothing to clean skips the pages already marked.
--
-- 05:25 is in the quietest hours, after the import timer on the 2nd (04:00, at
-- most an hour long), between six-hourly retries and between the streaks
-- Worker's runs (:07 and :37). A run that does meet an import blocks none of
-- its writes; the next run picks up the rest.
--
-- Scheduled jobs are cancelled after 120 s. That limit cannot be raised here:
-- VACUUM must be the job's only statement. Apply this only if the same command
-- took under 60 s by hand. A cancelled run keeps the pages it had marked, but
-- nothing alerts anyone, so check cron.job_run_details.
--
-- Safe to run twice: cron.schedule() with a name updates the job of that name.
-- Pause: select cron.alter_job(jobid, active := false) from cron.job
--        where jobname = 'vacuum-chess-players';
-- Undo: supabase/rollbacks/20261222174000_chess_players_vacuum_job_rollback.sql
select cron.schedule(
  'vacuum-chess-players',
  '25 5 2,5,12,19,26 * *',
  $$vacuum (analyze, truncate false) public.chess_players$$
);
