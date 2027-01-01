-- Keep 7 days of pg_cron's run log (cron.job_run_details).
--
-- pg_cron never cleans this table: 3.6M rows, 1.39 GB since 2026-02-07. After
-- every restart pg_cron reads all of it before it starts the first job (42.7 s
-- on 2026-12-30, with no push heartbeat in that time).
--
-- Only log lines go: when a job ran, for how long, and its message. No job, no
-- setting and no app data. Nothing reads them: no function, view or trigger in
-- the database and no code in our repositories. (The Supabase dashboard's Cron
-- page shows them to a person: from now on 7 days.)
--
-- One job for both the first clean-up and every night after it: 20,000 of the
-- oldest rows every two minutes, 01:00-06:59 UTC. The first night takes about
-- 165 of its 180 runs for the 3.25M rows that are too old; later nights need 4
-- and the others find nothing. At production size on a scratch copy: median
-- 28 ms, longest 185 ms, 23 ms for a run that finds nothing. It walks the primary
-- key from the oldest row, never the whole table, and locks only what it
-- deletes; pg_cron only adds and updates new rows, so the two never meet.
--
-- The file does not shrink at once. Freed pages are used again first; when the
-- rows at its end are 7 days old and gone too, autovacuum cuts the file to
-- about 0.2 GB. Do not run VACUUM FULL: it stops every cron job while it runs.
--
-- Rollback: supabase/rollbacks/20270101202000_cron_log_keep_7_days_rollback.sql
set local lock_timeout = '1s';

select cron.schedule('trim-cron-log', '*/2 1-6 * * *', $$
  delete from cron.job_run_details
  where start_time < now() - interval '7 days'
    and runid <= (select max(o.runid) from (
      select runid from cron.job_run_details order by runid limit 20000) o)
$$);
