-- Rollback for 20270101201000_one_dispatch_heartbeat.sql: the four jobs as before.
-- Run it in the last ten seconds of a minute: the old jobs start at the next full
-- minute, so there is one gap without a heartbeat until then (54 s in the rehearsal).
set local lock_timeout = '1s';
select cron.schedule('dispatch-pending-heartbeat', '* * * * *',
  $$SELECT public.dispatch_pending_heartbeat()$$);
select cron.schedule('dispatch-pending-heartbeat-15s', '* * * * *',
  $$SELECT public.dispatch_pending_heartbeat_delayed(15)$$);
select cron.schedule('dispatch-pending-heartbeat-30s', '* * * * *',
  $$SELECT public.dispatch_pending_heartbeat_delayed(30)$$);
select cron.schedule('dispatch-pending-heartbeat-45s', '* * * * *',
  $$SELECT public.dispatch_pending_heartbeat_delayed(45)$$);
