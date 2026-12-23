-- Disposable PostgreSQL 15+ database only. Old and new function must find the
-- same players, and only the new one may avoid the walk over the rating index.
--   createdb -E UTF8 --locale=en_US.UTF-8 -T template0 player_search_test
--   psql -d player_search_test -X -v ON_ERROR_STOP=1 -f supabase/tests/player_search_two_short_words.sql
\set ON_ERROR_STOP on
set client_min_messages = warning;
do $$ begin
  create role anon; exception when duplicate_object then null; end $$;
do $$ begin
  create role authenticated; exception when duplicate_object then null; end $$;
create schema extensions;
grant usage on schema extensions, public to anon, authenticated;
create extension pg_trgm schema extensions;
create table public.chess_players (
  fideid bigint primary key, name text, title text, rating integer, country character(3));
alter table public.chess_players enable row level security;
create policy read_all on public.chess_players for select using (true);
grant select on public.chess_players to anon, authenticated;

-- 300k names. One in 40 starts with "So", and few of those hold "we".
insert into public.chess_players
select g,
  case when g % 40 = 0 then 'So' || substr(md5(g::text), 1, 4) else initcap(translate(substr(md5(g::text), 1, 7), '0123456789', 'aeioulmnrt')) end
  || ', ' || initcap(translate(substr(md5('x' || g), 1, 6), '0123456789', 'aeioulmnrt'))
  || case when g % 10000 = 0 then ' We' else '' end,
  case when g % 5 = 0 then 'FM' end, case when g % 7 = 0 then null else 1000 + (g::bigint * 7919) % 1500 end, (array['NOR', 'USA', 'CHN'])[1 + g % 3]
from generate_series(1, 300000) g;
insert into public.chess_players values
  (900001, 'So, Wesley', 'GM', 2757, 'USA'), (900002, 'Li, Wei', null, 1900, 'CHN'),
  (900003, 'Wei, Li', null, 2100, 'CHN'), (900004, 'Wei, Yi', 'GM', 2758, 'CHN'),
  (900005, 'So We', null, 1200, 'NOR'), (900006, 'So, Wendy', null, null, 'NOR'),
  (900007, 'Li, Yu', null, 1500, 'CHN'), (900008, 'Engine, So We', null, 3500, 'NOR'),
  (900009, 'So, Wex', null, 3400, 'NOR');
-- More matches than the function keeps, half of them unrated: those go last.
insert into public.chess_players
select 900100 + g, 'Ko, Ta' || g, null, case when g % 2 = 0 then 1000 + g end, 'NOR' from generate_series(1, 700) g;
insert into public.chess_players
select 901100 - g, 'Ko, Tie' || g, null, 1100, 'NOR' from generate_series(1, 20) g;
create index on public.chess_players using gin (name extensions.gin_trgm_ops);
create index on public.chess_players (lower(name) text_pattern_ops);
create index on public.chess_players (rating desc nulls last, fideid);
-- Statistics from every row, so the old function takes the same slow plan each run.
set default_statistics_target = 1100;
vacuum analyze public.chess_players;
reset default_statistics_target;

\ir ../rollbacks/20261223120000_player_search_two_short_words_rollback.sql
revoke all on function public.search_chess_players(text, integer) from public;
grant execute on function public.search_chess_players(text, integer) to anon, authenticated;

create temp table searches(q text, n integer);
insert into searches select q, n from unnest(array[
  'so we', 'we so', 'So, We', 'so. we', 'li wei', 'wei li', 'wei yi', 'li yu', 'ko ta', 'so so', 'a we', 'so we li',
  'so', 'li', 'wei', 'x', '', '%% we', 'so_ we', 'so% we', 'we% so', E'\\\\s we', 'zz qq', 'wesley so', 'wesley', 'so wesl', 'wesly', null]) q,
  unnest(array[1, 25, 100, 1000, null]) n;
create function pg_temp.answers() returns table(q text, n integer, rows bigint, ratings integer[], top text[]) language sql as $$
  select s.q, s.n, count(r.fideid), array_agg(r.rating order by r.ord),
         array_agg(r.name order by r.name) filter (where r.fideid > 900000)
  from searches s
  left join lateral public.search_chess_players(s.q, s.n) with ordinality r(fideid, name, title, rating, country, ord) on true
  group by 1, 2 $$;
create function pg_temp.pages(p text) returns bigint language plpgsql as $$
declare j json;
begin
  execute format('explain (analyze, buffers, format json) select * from public.search_chess_players(%L)', p) into j;
  return (j -> 0 -> 'Plan' ->> 'Shared Hit Blocks')::bigint + (j -> 0 -> 'Plan' ->> 'Shared Read Blocks')::bigint;
end $$;
create temp table before as select * from pg_temp.answers();
create temp table shape as select oid, proowner, proacl, proargnames, proallargtypes, pg_get_function_arguments(oid) args, pg_get_function_result(oid) res,
  provolatile, prosecdef, proconfig from pg_proc where proname = 'search_chess_players';
select pg_temp.pages('so we') as pages_before, pg_temp.pages('%% ae') as signs_before \gset

\ir ../migrations/20261223120000_player_search_two_short_words.sql

do $$ declare bad text; begin
  select string_agg(coalesce(q, 'null') || '/' || coalesce(n::text, 'null'), ', ') into bad from
    (select * from (select * from pg_temp.answers() except all select * from before) a
     union all select * from (select * from before except all select * from pg_temp.answers()) b) d;
  assert bad is null, 'other players or order: ' || bad;
  assert not exists (select oid, proowner, proacl, proargnames, proallargtypes, pg_get_function_arguments(oid), pg_get_function_result(oid),
    provolatile, prosecdef, proconfig from pg_proc where proname = 'search_chess_players' except select * from shape), 'the function changed shape';
  assert (select count(*) from before where rows > 0) > 40, 'the searches found too little to compare';
  -- Whole rows as stored, and equal ratings in order of FIDE id.
  assert not exists (select 1 from searches s, lateral public.search_chess_players(s.q, s.n) r
    left join public.chess_players c using (fideid)
    where (c.name, c.title, c.rating, c.country::text) is distinct from (r.name, r.title, r.rating, r.country)), 'a returned row differs from the table';
  assert (select array_agg(fideid order by ord) = array_agg(fideid order by fideid) and count(*) > 5
    from public.search_chess_players('ko ti', 100) with ordinality r(fideid, name, title, rating, country, ord)
    where name like 'Ko, Tie%'), 'equal ratings out of order';
end $$;
select pg_temp.pages('so% we') * 5 < :pages_before and pg_temp.pages('%% ae') <= :signs_before as patterns_ok \gset
\if :patterns_ok
\else
  \echo 'a padded word is slow, or a word of pattern signs reads every name'
  select 1/0;
\endif
select pg_temp.pages('so we') as pages_after \gset
\echo pages read for "so we": :pages_before before, :pages_after after
select :pages_after * 5 < :pages_before as fewer \gset
\if :fewer
\else
  \echo 'the new branch did not avoid the walk'
  select 1/0;
\endif

-- As a visitor, more than five times in one session (plan caching).
set role anon;
set statement_timeout = '500ms';
select count(*) as visitor_rows from generate_series(1, 12) i, lateral public.search_chess_players('so we' || repeat(' ', i)) \gset
reset statement_timeout;
reset role;
select :visitor_rows > 0 as ok \gset
\if :ok
\else
  select 1/0;
\endif

-- It refuses to run twice, or on another version of the function. The error
-- printed here is the expected one.
\set ON_ERROR_STOP off
begin;
\ir ../migrations/20261223120000_player_search_two_short_words.sql
\set refused :ERROR
rollback;
\set ON_ERROR_STOP on
\if :refused
\else
  \echo 'the migration ran on a version it was not written for'
  select 1/0;
\endif
\ir ../rollbacks/20261223120000_player_search_two_short_words_rollback.sql
do $$ begin
  assert (select md5(prosrc) = '6a81a6495a57ef4a7adb701a69fcd5a2' and prosecdef from pg_proc where proname = 'search_chess_players'), 'rollback differs';
end $$;
\echo PASS
