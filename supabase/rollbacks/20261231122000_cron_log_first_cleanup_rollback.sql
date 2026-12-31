-- Stops 20261231122000_cron_log_first_cleanup.sql. Does nothing when the job
-- has already removed itself. Deleted log rows do not come back.
select cron.unschedule(jobid) from cron.job where jobname = 'trim-cron-log-first';
