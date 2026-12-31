-- NOT APPLIED. One heartbeat every 15 seconds instead of four a minute that sleep.
--
-- Today jobs dispatch-pending-heartbeat (:00), -15s, -30s and -45s start every
-- minute and three of them wait in pg_sleep. They keep up to three connections
-- busy and, because a sleeping statement holds its snapshot, they keep VACUUM
-- up to 45 seconds behind on every table. pg_cron can run a job every 15
-- seconds by itself since 1.5; production has 1.6 and already runs two jobs
-- every 5 seconds that way.
--
-- What a push notices: nothing. New rows are still sent by the insert trigger
-- at once; the heartbeat only picks up rows whose not_before has passed. The
-- longest wait stays 15 seconds.
--
-- Overlap: pg_cron never starts a job that is still running. It remembers one
-- missed run and starts it right after. Two dispatcher calls at once are as
-- safe as today: claim_notification_outbox_batch locks its rows with
-- FOR UPDATE SKIP LOCKED and marks them 'processing'.
--
-- No table is locked: only rows of cron.job change. The function
-- dispatch_pending_heartbeat_delayed stays, unused, for the rollback.
--
-- Rollback: supabase/rollbacks/20261231120000_one_dispatch_heartbeat_rollback.sql
set local lock_timeout = '1s';

do $$
declare
  v_main bigint;
  v_job bigint;
begin
  select jobid into v_main from cron.job
  where jobname = 'dispatch-pending-heartbeat'
    and command = 'SELECT public.dispatch_pending_heartbeat()' and active;
  if v_main is null then
    raise exception 'dispatch-pending-heartbeat is not the job this file expects';
  end if;

  perform cron.alter_job(v_main, schedule := '15 seconds');
  for v_job in
    select jobid from cron.job
    where jobname in ('dispatch-pending-heartbeat-15s',
      'dispatch-pending-heartbeat-30s', 'dispatch-pending-heartbeat-45s')
  loop
    perform cron.unschedule(v_job);
  end loop;
end $$;
