-- Rollback for 20261222140000_report_search_queue_races.sql: both bodies as in
-- 20261221120000_report_search.sql, which are the ones live on production
-- before it (prosrc md5 1ffd0220f78bf5fd5c86c302901c1350 for
-- report_search_refresh, c74d2c076f6e40a313b64e945ae5f620 for
-- report_search_process_dirty, 2026-12-22). Queued tours stay queued.
-- Run with: supabase db query --linked -f supabase/rollbacks/20261222140000_report_search_queue_races_rollback.sql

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
    for share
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
begin
  for d in
    select x.tour_id, x.queued_at from public.report_search_dirty_tours x
    order by x.queued_at
    limit greatest(coalesce(p_max, 50), 1)
  loop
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
      where x.tour_id = d.tour_id and x.queued_at = d.queued_at;
      commit;
    end if;
  end loop;
end;
$$;

commit;
