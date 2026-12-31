-- Rollback for 20261231121000_cron_log_keep_7_days.sql. Deleted log rows do not
-- come back. Undo 20261231122000 first if its job still runs.
select cron.unschedule('trim-cron-log');
drop function private.trim_cron_log(integer);
