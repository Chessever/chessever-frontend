-- Fills public.report_search (migration 20261221120000_report_search.sql)
-- with every saved report already in games. Run once, after the migration,
-- on the production database with psql on a direct or session connection in
-- autocommit mode (not inside a transaction, not through `db push`): the
-- loop commits after every batch, so each batch holds its FOR SHARE locks on
-- at most 500 games rows for well under a second.
--
--   psql "$PROD_DB_URL" -X -v ON_ERROR_STOP=1 \
--     -f supabase/manual/20261221120200_report_search_backfill.sql
--
-- Safe to run again: every batch recomputes rows from the games rows as they
-- are when the batch locks them. The trigger keeps rows written by the
-- backfill up to date from then on; the FOR SHARE read in
-- report_search_refresh keeps an older read from overwriting a newer write.
--
-- Cost (prod rehearsal, 2026-12-21, rolled back): ~0.5 ms per report row,
-- ~45 s of row work for ~82k reports, plus one sequential read of the
-- legacy-draw rows ('½-½', no index covers them).
--
-- It writes only public.report_search. No games row is written, but the
-- FOR SHARE read marks ~82k games tuples locked, which dirties their pages:
-- expect a WAL burst of a few hundred MB. Run it off-peak and watch
-- replication lag.

\set ON_ERROR_STOP on
set statement_timeout = 0;
set lock_timeout = '2s';

create temp table report_search_backfill_ids (id text primary key);

-- The old clients' saved-report subset, through games_saved_reports_page_idx.
insert into report_search_backfill_ids
select g.id from public.games g
where g.status in ('1-0', '0-1', '1/2-1/2')
  and g.pgn like '%[\%eval %'
  and (g.pgn like '%$24%' or g.pgn ilike '%chessever_annotation%');

-- Legacy draw spellings, which no client listed before.
insert into report_search_backfill_ids
select g.id from public.games g
where g.status in ('½-½', '1/2')
  and g.pgn like '%[\%eval %'
  and (g.pgn like '%$24%' or g.pgn ilike '%chessever_annotation%')
on conflict do nothing;

-- Rows already in the table (a re-run) are recomputed too, so one that is no
-- longer a report is removed.
insert into report_search_backfill_ids
select s.game_id from public.report_search s
on conflict do nothing;

select count(*) as candidates from report_search_backfill_ids;

do $$
declare
  v_batch text[];
  v_done integer := 0;
  v_retries integer := 0;
begin
  loop
    select array_agg(id order by id) into v_batch
    from (select id from report_search_backfill_ids order by id limit 500) x;
    exit when v_batch is null;
    begin
      perform public.report_search_refresh(v_batch);
      delete from report_search_backfill_ids where id = any(v_batch);
      v_done := v_done + pg_catalog.cardinality(v_batch);
    exception when lock_not_available then
      -- An ingest write held one of these games rows for over 2 s. Leave the
      -- batch queued and come back to it; the trigger keeps any row that
      -- write touches current in the meantime.
      v_retries := v_retries + 1;
      if v_retries > 200 then
        raise exception 'report_search backfill: too many lock timeouts; run the file again later';
      end if;
      perform pg_catalog.pg_sleep(1);
    end;
    commit;
    if v_done % 10000 < 500 then
      raise notice 'report_search backfill: % ids processed', v_done;
    end if;
  end loop;
end;
$$;

-- Must be zero rows before any client calls search_report_games. The check
-- reads in READ COMMITTED (one snapshot over the 264k legacy-draw rows would
-- hold back vacuum on games for minutes), so a report written while it runs
-- can show up once: refresh whatever it reports, then check again.
create temp table report_search_backfill_drift as
select * from public.report_search_drift(true);
select kind, count(*) from report_search_backfill_drift group by kind;
select public.report_search_refresh(array(select game_id from report_search_backfill_drift));
select kind, count(*) from public.report_search_drift(true) group by kind;
select count(*) as report_search_rows from public.report_search;
analyze public.report_search;
