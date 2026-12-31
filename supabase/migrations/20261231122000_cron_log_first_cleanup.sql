-- NOT APPLIED. The first clean-up of cron.job_run_details, in small batches.
-- Needs 20261231121000_cron_log_keep_7_days.sql.
--
-- Once a minute from 22:00 to 01:59 UTC, 20,000 rows each time: about 3.2M rows
-- in 160 runs, one night. The job removes itself on the first run that does not
-- fill its batch. (Not at zero: every minute a few more rows turn 7 days old.)
--
-- The file does not shrink at once. Freed pages are used again first; when the
-- rows at its end are 7 days old and gone too, autovacuum cuts the file. That
-- needs a short exclusive lock which autovacuum only takes when it is free and
-- gives up as soon as somebody waits. Do not run VACUUM FULL: it would stop
-- every cron job while it runs.
--
-- Stop: supabase/rollbacks/20261231122000_cron_log_first_cleanup_rollback.sql
set local lock_timeout = '1s';

select cron.schedule('trim-cron-log-first', '* 0-1,22-23 * * *',
  $$select cron.unschedule('trim-cron-log-first') where private.trim_cron_log(20000) < 20000$$);
