-- Two races in the queued Reports search refresh (Trello #1535 follow-up).
-- Both corrections are to 20261221120000_report_search.sql, whose header says
-- the refresh "never deadlocks with ingest" and that a games write that read
-- the old event name "is corrected by the queued refresh". Neither was always
-- true.
--
-- 1. Deadlock. report_search_refresh locked up to 200 games rows one by one
--    (FOR SHARE, id order) and waited for a busy one while holding the rest.
--    The data hub writes 50 games per statement in its own order, so each side
--    could wait for the other, and Postgres could abort the hub's batch.
--    Now FOR SHARE NOWAIT: a busy row raises lock_not_available at once, the
--    batch lets go of its locks, and process_dirty keeps the tour queued for
--    the next minute (it already handled that error). The refresh never waits
--    for a games row, so it cannot be part of a lock cycle on them. The
--    backfill script already retries on the same error.
--
-- 2. Stale name. A game that becomes a report for the first time in a
--    transaction still open during a rename has no visible report_search row,
--    so the pass could neither rewrite nor wait for it, and then deleted the
--    marker. Now a marker is deleted only by a pass that started more than two
--    minutes after it was queued. By then such a write has committed and is
--    rewritten too: PostgREST, which the data hub writes through, ends a
--    statement after 8 s. A hand-run transaction on games that stays open for
--    over two minutes across a rename is still not covered; run
--    report_search_drift(true) after one.
--
-- Cost: a queued tour is processed about three times instead of once.
-- Unchanged report_search rows are not rewritten (report_search_apply compares
-- first). A renamed event still reaches search within about a minute; with
-- more than 50 tours queued at once, the ones past 50 wait about three
-- minutes per 50 (one event on production has more than 50 tours: 53).
--
-- Signatures, grants, the table, the triggers and the cron job are unchanged.
--
-- Rollback: supabase/rollbacks/20261222140000_report_search_queue_races_rollback.sql
-- Test:     supabase/tests/report_search_queue_races.sql

begin;

set local lock_timeout = '3s';

create or replace function public.report_search_refresh(p_ids text[])
returns integer
language plpgsql
security definer
set search_path = ''
set lock_timeout = '2s'
as $$
declare
  g public.games;
  n integer := 0;
begin
  for g in
    select x.* from public.games x
    where x.id = any(p_ids)
    order by x.id
    for share nowait
  loop
    perform public.report_search_apply(g);
    n := n + 1;
  end loop;
  delete from public.report_search s
  where s.game_id = any(p_ids)
    and not exists (select 1 from public.games x where x.id = s.game_id);
  return n;
end;
$$;

create or replace procedure public.report_search_process_dirty(p_max integer default 50)
language plpgsql
as $$
declare
  d record;
  v_ids text[];
  v_from integer;
  v_ok boolean;
  v_started timestamptz;
begin
  for d in
    select x.tour_id, x.queued_at from public.report_search_dirty_tours x
    order by x.queued_at
    limit greatest(coalesce(p_max, 50), 1)
  loop
    v_started := pg_catalog.clock_timestamp();
    v_ids := array(
      select s.game_id from public.report_search s
      where s.tour_id = d.tour_id
      order by s.game_id);
    v_ok := true;
    v_from := 1;
    while v_from <= coalesce(pg_catalog.cardinality(v_ids), 0) loop
      begin
        perform public.report_search_refresh(v_ids[v_from : v_from + 199]);
      exception when lock_not_available or deadlock_detected then
        v_ok := false;
        raise warning 'report_search: tour % left queued: %', d.tour_id, sqlerrm;
      end;
      commit;
      exit when not v_ok;
      v_from := v_from + 200;
    end loop;
    if v_ok then
      delete from public.report_search_dirty_tours x
      where x.tour_id = d.tour_id and x.queued_at = d.queued_at
        and x.queued_at < v_started - interval '2 minutes';
      commit;
    end if;
  end loop;
end;
$$;

commit;
