-- NOT APPLIED. Keep 7 days of pg_cron's run log (cron.job_run_details).
--
-- pg_cron never cleans this table: 3.56M rows, 1.38 GB since 2026-02-07. After
-- every restart pg_cron reads all of it before it starts the first job (42.7 s
-- on 2026-12-30, with no push heartbeat in that time).
--
-- Only log lines go: when a job ran, for how long, and its message. No job, no
-- setting and no app data. Nothing reads them: no function, view, trigger or
-- foreign key in the database and no code in our repositories. (The
-- Supabase dashboard's Cron page shows it to a person: from now on 7 days.)
--
-- The function walks the primary key from the oldest row, so it never scans
-- the table, and it locks only the rows it deletes. pg_cron only adds and
-- updates new rows, so the two never meet.
--
-- About 67,000 rows a day are written; 100,000 a day leaves room. 23:40 UTC is
-- in the quietest hour of the last 14 days.
--
-- Rollback: supabase/rollbacks/20261231121000_cron_log_keep_7_days_rollback.sql
set local lock_timeout = '1s';

create or replace function private.trim_cron_log(p_max_rows integer)
returns integer
language plpgsql
set search_path to ''
set lock_timeout to '1s'
as $function$
declare
  v_edge bigint;
  v_deleted integer;
begin
  select max(o.runid) into v_edge
  from (
    select d.runid, d.start_time
    from cron.job_run_details d
    order by d.runid
    limit greatest(0, least(p_max_rows, 100000))
  ) o
  where o.start_time < now() - interval '7 days';

  delete from cron.job_run_details d where d.runid <= v_edge;
  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$function$;

revoke all on function private.trim_cron_log(integer) from public, anon, authenticated, service_role;

select cron.schedule('trim-cron-log', '40 23 * * *',
  $$select private.trim_cron_log(100000)$$);
