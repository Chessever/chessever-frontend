-- Rollback of supabase/migrations/20261221120000_report_search.sql
-- (Trello #1535). Applied to production 2026-12-21; see
-- docs/reports_search_migration_journal.md.
--
-- Run with: supabase db query --linked -f supabase/manual/20261221120000_report_search_rollback.sql
--
-- Removes only what the migration added. games, tours and group_broadcasts
-- keep every column, index, row and other trigger; old app builds keep their
-- direct games read. Clients that already call the RPCs treat the missing
-- functions (PGRST202 / 42883) as "search unavailable" and fall back to the
-- legacy read (docs/reports_search_contract.md §2.1).
begin;

set local lock_timeout = '3s';

drop trigger if exists report_search_sync_ins on public.games;
drop trigger if exists report_search_sync_upd on public.games;
drop trigger if exists report_search_sync_del on public.games;
drop trigger if exists report_search_sync_tour on public.tours;
drop trigger if exists report_search_sync_event on public.group_broadcasts;

do $cron$
begin
  if exists (select 1 from pg_catalog.pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('report-search-dirty-tours')
    where exists (select 1 from cron.job where jobname = 'report-search-dirty-tours');
  end if;
end;
$cron$;

drop procedure if exists public.report_search_process_dirty(integer);
drop function if exists public.report_search_drift(boolean);
drop function if exists public.report_search_refresh(text[]);
drop function if exists public.search_report_games(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], text[], date, date, timestamptz, text, integer);
drop function if exists public.count_report_games(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], text[], date, date);
drop function if exists public.report_search_where(text, text[], bigint, text, text[], text[], text[], text[], integer, integer, text, text[], text[], date, date, text[]);
drop function if exists public.report_search_sync();
drop function if exists public.report_search_queue_tour();
drop function if exists public.report_search_queue_event();
drop function if exists public.report_search_apply(public.games);
drop function if exists public.report_search_row(public.games);
drop function if exists public.report_search_fold(text);
drop function if exists public.report_search_fold_de(text);
drop function if exists public.report_search_time_control(text);
drop function if exists public.report_search_sort_key(timestamptz);
drop function if exists public.report_search_trim(text);

drop table if exists public.report_search_dirty_tours;
drop table if exists public.report_search;

commit;

notify pgrst, 'reload schema';
