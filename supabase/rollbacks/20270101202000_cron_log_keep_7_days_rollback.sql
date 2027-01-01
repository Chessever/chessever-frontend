-- Rollback for 20270101202000_cron_log_keep_7_days.sql, also in the middle of the
-- first clean-up. Deleted log rows do not come back.
select cron.unschedule(jobid) from cron.job where jobname = 'trim-cron-log';
