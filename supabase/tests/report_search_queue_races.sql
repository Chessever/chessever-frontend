-- Disposable PostgreSQL 15+ database only (UTF8, a UTF-8 locale). Runs
-- report_search.sql first (it creates the tables and the original functions),
-- then the migration. A dblink connection plays the data hub's session.
--   createdb -E UTF8 --locale=en_US.UTF-8 -T template0 report_search_races_test
--   psql -d report_search_races_test -X -v ON_ERROR_STOP=1 -f supabase/tests/report_search_queue_races.sql
-- With -v old=1 the migration is skipped: the test must then fail.
\set ON_ERROR_STOP on
\ir report_search.sql
set client_min_messages = error;
create extension if not exists dblink schema extensions;
create temp table acl as select oid, proacl, prosecdef, proconfig, proowner from pg_proc
  where proname in ('report_search_refresh', 'report_search_process_dirty');

\if :{?old}
\else
\ir ../migrations/20261222140000_report_search_queue_races.sql
\endif

create function pg_temp.pass(p_tour text default 't3') returns void language sql as
  $$ update public.report_search_dirty_tours set queued_at = queued_at - interval '3 minutes' where tour_id = p_tour $$;
create function pg_temp.queued() returns bigint language sql as
  $$ select count(*) from public.report_search_dirty_tours $$;
create function pg_temp.new_report(p_id text) returns text language sql as $$
  select format('insert into public.games (id, tour_id, name, players, status, pgn, last_move_time) values (%L, ''t3'', ''New - Report'', %L, ''1-0'', %L, now())',
    p_id, pg_temp.p('New', 'Report', 2500, 2500, 11, 12), pg_temp.pgn('1-0')) $$;
insert into public.games (id, tour_id, name, players, status, pgn, last_move_time)
select 'z' || g, 't3', 'Row - ' || g, pg_temp.p('Row', 'N' || g, 2400, 2400, 21, 22), '1-0', pg_temp.pgn('1-0'), now() from generate_series(1, 5) g;

select extensions.dblink_connect('hub', format('host=%s port=%s dbname=%s user=%s',
  split_part(current_setting('unix_socket_directories'), ',', 1), current_setting('port'), current_database(), current_user));

-- 1. The hub holds z5. The refresh must not wait for it while holding z1..z4.
update public.tours set name = 'Second Name' where id = 't3';
select extensions.dblink_exec('hub', 'begin');
select extensions.dblink_exec('hub', $$set lock_timeout = '1500ms'$$);
select extensions.dblink_exec('hub', $$update public.games set eco = 'A01' where id = 'z5'$$);
create temp table t0 as select clock_timestamp() as at;
call public.report_search_process_dirty();
do $$ begin
  assert clock_timestamp() - (select at from t0) < interval '1 second', 'the refresh waited for a row the hub holds';
  assert pg_temp.queued() = 1, 'a tour with a busy row stays queued';
end $$;
-- The refresh let go of the other rows: the hub goes on, against id order.
select extensions.dblink_exec('hub', $$update public.games set eco = 'A02' where id = 'z1'$$);
select extensions.dblink_exec('hub', 'commit');
do $$ begin
  begin
    perform extensions.dblink_exec('hub', 'begin');
    perform extensions.dblink_exec('hub', $q$update public.games set eco = 'A03' where id = 'z3'$q$);
    perform public.report_search_refresh(array['z1', 'z2', 'z3']);
    assert false, 'a direct call reports the busy row';
  exception when lock_not_available then null; end;
  perform extensions.dblink_exec('hub', 'commit');
end $$;
call public.report_search_process_dirty();
do $$ begin
  assert (select count(*) from public.report_search where tour_id = 't3' and search_text like '%second name%') = 6, 'renamed on the first free pass';
  assert (select count(*) from public.report_search_drift(true)) = 0, 'no drift after the busy row';
  assert pg_temp.queued() = 1, 'the marker outlives the first pass';
end $$;
select pg_temp.pass();
call public.report_search_process_dirty();
do $$ begin assert pg_temp.queued() = 0, 'a pass two minutes later clears the marker'; end $$;

-- 2. A first-time report in flight during a rename, committed after the pass.
select extensions.dblink_exec('hub', 'begin');
select extensions.dblink_exec('hub', pg_temp.new_report('late'));
update public.tours set name = 'Third Name' where id = 't3';
call public.report_search_process_dirty();
select extensions.dblink_exec('hub', 'commit');
do $$ begin
  assert (select search_text like '%second name%' from public.report_search where game_id = 'late'), 'the race happened: the row has the old name';
  assert pg_temp.queued() = 1, 'the marker survives, so the late row will be corrected';
end $$;
call public.report_search_process_dirty();
do $$ begin
  assert (select search_text like '%third name%' from public.report_search where game_id = 'late'), 'the next pass corrects it';
end $$;

-- 3. Renamed again while waiting: the new marker gets its own two minutes.
select pg_temp.pass();
update public.tours set name = 'Fourth Name' where id = 't3';
call public.report_search_process_dirty();
do $$ begin assert pg_temp.queued() = 1, 'a new rename restarts the wait'; end $$;
select pg_temp.pass();
call public.report_search_process_dirty();
do $$ begin
  assert pg_temp.queued() = 0, 'queue drained';
  assert (select count(*) from public.report_search_drift(true)) = 0, 'no drift';
  assert not exists (select 1 from acl a join pg_proc p using (oid)
    where (a.proacl, a.prosecdef, a.proconfig, a.proowner) is distinct from (p.proacl, p.prosecdef, p.proconfig, p.proowner)), 'grants and settings unchanged';
end $$;
select extensions.dblink_disconnect('hub');

\if :{?old}
\else
\ir ../rollbacks/20261222140000_report_search_queue_races_rollback.sql
do $$ begin
  assert (select md5(prosrc) from pg_proc where proname = 'report_search_refresh') = '1ffd0220f78bf5fd5c86c302901c1350'
     and (select md5(prosrc) from pg_proc where proname = 'report_search_process_dirty') = 'c74d2c076f6e40a313b64e945ae5f620', 'rollback is the production body';
end $$;
\endif

select 'report_search_queue_races tests passed' as result;
