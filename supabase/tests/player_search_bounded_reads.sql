-- Disposable PostgreSQL 15+ database only. Compares the player search function
-- before and after its migration, as an anonymous visitor: same players, and no
-- search may read a large part of the table, whatever the statistics say.
--   createdb -E UTF8 --locale=en_US.UTF-8 -T template0 player_search_test
--   psql -d player_search_test -X -v ON_ERROR_STOP=1 -f supabase/tests/player_search_bounded_reads.sql
-- It makes 150k names up. For the real 2M, unpack FIDE's public players_list.zip
-- and add -v fide=/path/players_list_foa.txt (a few minutes).
\set ON_ERROR_STOP on
set client_min_messages = warning;
do $$ begin create role anon; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated; exception when duplicate_object then null; end $$;
create schema extensions;
grant usage on schema extensions, public to anon, authenticated;
create extension pg_trgm schema extensions;
set search_path = public, extensions;
select setseed(0.42) \g /dev/null
create table load(fideid bigint, name text, title text, rating integer, country text);
\if :{?fide}
  create temp table raw(l text);
  \set copy '\\copy raw from ' :'fide' ' with (format csv, header, delimiter E''\\x01'', quote E''\\x02'')'
  :copy
  insert into load select left(l, 15)::bigint, trim(substr(l, 16, 61)), nullif(trim(substr(l, 85, 5)), ''),
    case when left(l, 15)::bigint % 97 > 0 or trim(substr(l, 114, 6)) <> '0' then trim(substr(l, 114, 6))::integer end, trim(substr(l, 77, 4)) from raw;
\else
  insert into load select g, s[1 + (random() ^ 2 * 59)::int] || case when random() < .7 then lower(s[1 + (random() * 59)::int]) else '' end
      || case when g % 9 = 0 then ' ' else ', ' end || s[1 + (random() ^ 2 * 59)::int] || case when random() < .6 then lower(s[1 + (random() * 59)::int]) else '' end
      || case when random() < .2 then ' ' || s[1 + (random() * 59)::int] else '' end,
    case when g % 50 = 0 then 'FM' end, case when g % 97 = 0 then null when g % 4 > 0 then 0 else 1400 + (random() ^ 3 * 1400)::int end, 'NOR'
  from generate_series(1, 150000) g,
    (select string_to_array('Li,Wu,Xu,Yu,Ma,Yi,So,We,An,De,La,Al,Ha,Mo,Le,Wei,Van,Jan,Ana,Kim,Lee,Tan,Lim,Zhu,Ian,Leo,Max,Eva,Ivan,Anna,Maria,Garcia,Jose,King,Giri,Carl,Sen,Nak,Mur,Pol,Gar,Fir,Ouz,Nep,Omn,Kas,Par,Ana,Tro,Fim,Smy,Slo,Bot,Vin,Nik,Pet,Ros,Ian,Cap,Abl', ',') s) x;
\endif
insert into load values (900000001, 'Qw, Engine', null, 3500, 'NOR'), (900000002, 'Qw, Enginer', null, 1500, 'NOR'), (900000003, 'Qw, Yx', null, 0, 'CHN'),
  (900000004, 'Tan, Xi', null, 0, 'SGP'), (900000005, 'So, Wesley', 'GM', 2757, 'USA'), (900000006, 'Van Foreest, Jorden', 'GM', 2700, 'NED');
-- The live failure: one unrated player with exactly the typed name, behind 200 others.
insert into load select 800000000 + g, 'Qwa' || g || ', Ayx', null, 0, 'CHN' from generate_series(1, 200) g;

create table public.chess_players (fideid bigint primary key, name text, title text, rating integer, country character(3), pad text default repeat('x', 100));
insert into public.chess_players(fideid, name, title, rating, country) select * from load order by hashint8(fideid);
alter table public.chess_players enable row level security;
create policy read_all on public.chess_players for select using (true);
grant select on public.chess_players to anon, authenticated;
create index on public.chess_players using gin (name extensions.gin_trgm_ops);
create index on public.chess_players (lower(name) text_pattern_ops);
create index on public.chess_players (rating desc);
create index on public.chess_players (rating desc nulls last, fideid);
vacuum analyze public.chess_players;

\ir ../rollbacks/20261223120000_player_search_bounded_reads_rollback.sql
revoke all on function public.search_chess_players(text, integer) from public;
grant execute on function public.search_chess_players(text, integer) to anon, authenticated;

-- What people type: whole names, half-typed names, short pairs, common pairs.
create table searches(id serial, q text, n integer);
create temp table names as select name, coalesce(rating, 0) = 0 as unrated, regexp_split_to_array(lower(regexp_replace(name, '[,.]', ' ', 'g')), '\s+') w from load;
create temp table picked(q text);
insert into picked select name from (select name, row_number() over (partition by unrated, length(name) < 10 order by random()) r from names) x where r <= 60;
insert into picked select array_to_string(w, ' ') from (select w, row_number() over (partition by unrated, length(name) < 10 order by random()) r from names) x where r <= 40;
insert into picked select w[2] || ' ' || w[1] from (select w from names where w[2] <> '' order by random() limit 60) x;
insert into picked select left(w[1], a) || case when b > 0 then ' ' || left(w[2], b) else '' end
  from (select w, row_number() over (order by random()) r from names) x
  join (values (8, 1), (8, 6), (6, 1), (8, 5), (7, 1), (5, 1), (4, 1), (4, 4), (3, 3), (3, 2), (2, 3), (2, 2), (8, 0), (6, 0), (5, 0), (4, 0), (3, 0), (2, 0), (1, 0)) t(a, b) on true where r <= 14;
insert into picked select a || ' ' || b from (select left(lower(name), 2) a from names group by 1 order by count(*) desc limit 8) x,
  unnest(array['li', 'an', 'ha', 'yi', 'mo', 'xu', 'we']) b;
insert into picked select unnest(array['qw en', 'engine', 'qw yx', 'Qw, Yx', 'wu yi', 'xu yi', 'yu yi', 'so we', 'ma li', 'li yu', 'li wu yi', 'tan xi', 'Tan, Xi', 'li wei', 'van for', 'so% we', 'wei% li wei%', '%% li', '__ ma',
  E'a\\ li', 'li  li', 'So. We', '', 'x', 'zz qq', 'xq', 'nepo', 'garcia jose', 'king', 'anna', 'maria', 'karlsen magnis', 'müller', '1503014', null]);
insert into searches(q, n) select q, 25 from (select distinct q from picked) x;
insert into searches(q, n) select q, l from (select distinct q, md5(q) from picked order by 2 limit 90) x, unnest(array[1, 10, 100, 1000, null]) l;

create table answers(version text, id integer, ord bigint, fideid bigint, name text, title text, rating integer, country text);
grant select on searches to anon; grant insert on answers to anon;
create function ask(v text) returns void language plpgsql as $$ begin
  insert into answers select v, s.id, r.* from searches s, lateral (select x.ord, x.fideid, x.name, x.title, x.rating, x.country
    from public.search_chess_players(s.q, s.n) with ordinality x(fideid, name, title, rating, country, ord)) r; end $$;
create function pages(p text) returns bigint language plpgsql as $$ declare j json; begin
  execute format('explain (analyze, buffers, timing off, format json) select * from public.search_chess_players(%L)', p) into j;
  return (j -> 0 -> 'Plan' ->> 'Shared Hit Blocks')::bigint + (j -> 0 -> 'Plan' ->> 'Shared Read Blocks')::bigint; end $$;
create temp table shape as select oid, proowner, proacl, pg_get_function_arguments(oid) args, pg_get_function_result(oid) res, provolatile, prosecdef, proconfig, procost, prorows, proparallel
  from pg_proc where proname = 'search_chess_players';

set role anon; select ask('before') \g /dev/null
reset role;
begin;
\ir ../migrations/20261223120000_player_search_bounded_reads.sql
commit;
set role anon; select ask('after') \g /dev/null
reset role;

do $$ begin assert not exists (select oid, proowner, proacl, pg_get_function_arguments(oid), pg_get_function_result(oid), provolatile, prosecdef, proconfig, procost, prorows, proparallel
  from pg_proc where proname = 'search_chess_players' except select * from shape), 'the function changed shape'; end $$;

-- The rules, written out over the whole table for every search with a pool.
create temp table judged as
select s.id, s.q, s.n, k.typed, a.version, a.ord, a.fideid, a.name, a.rating,
  case when p.plain = k.typed then 0 when starts_with(p.plain, k.typed) then 1 else 2 end as fit
from searches s join answers a using (id),
  lateral (select trim(regexp_replace(lower(s.q), '[,.\s]+', ' ', 'g')) typed) k, lateral (select trim(regexp_replace(lower(a.name), '[,.\s]+', ' ', 'g')) plain) p;
create index on judged(id, version); analyze judged;
create temp table lost as select b.* from judged b where version = 'before' and not exists (select 1 from judged a where a.version = 'after' and a.id = b.id and a.fideid = b.fideid);
create temp table gained as select a.* from judged a where version = 'after' and not exists (select 1 from judged b where b.version = 'before' and a.id = b.id and a.fideid = b.fideid);
do $$ declare bad text; begin
  assert (select count(distinct id) from judged where version = 'before') > 500, 'too few searches found anyone';
  select string_agg(distinct q, ', ') into bad from searches s where (select count(*) from judged where id = s.id and version = 'before') <> (select count(*) from judged where id = s.id and version = 'after');
  assert bad is null, 'another number of players: ' || bad;
  -- fit: 0 is the typed name, 1 starts with it, 2 only holds the words.
  select string_agg(distinct l.q, ', ') into bad from lost l where exists (select 1 from gained g where g.id = l.id having max(g.fit) > l.fit);
  assert bad is null, 'lost a player to one that fits the typed words less: ' || bad;
  -- Other players only where equal ratings tie, or where a fitting name won such a tie.
  select string_agg(distinct l.q, ', ') into bad from lost l where not exists (select 1 from gained g where g.id = l.id and (coalesce(g.rating, 0) = coalesce(l.rating, 0) or g.fit < 2));
  assert bad is null, 'lost a player without a tie: ' || bad;
  assert not exists (select 1 from answers a left join public.chess_players c using (fideid) where (c.name, c.title, c.rating, c.country::text) is distinct from (a.name, a.title, a.rating, a.country)), 'a returned row differs from the table';
  assert not exists (select 1 from judged where rating >= 3300), 'an engine rating got through';
  assert (select count(*) from judged where version = 'after' and fideid = 900000003 and ord = 1 and n = 25) = 2, 'the unrated player with the typed name is missing';
end $$;
select (select count(*) from searches) searches, (select count(distinct id) from lost) with_other_players, (select count(*) from lost) players_changed;

-- Pages read as a visitor, after three fresh samples and with either kind of cached plan.
create temp table reads(q text, v text, p bigint); grant all on reads to anon;
create temp table slowest as select q from (values ('so we'), ('wu yi'), ('xu yi'), ('yu yi'), ('ma li'), ('li yu'), ('li wu yi'), ('nepo'), ('xq'), ('zz qq'), ('king'), ('garcia jose'), ('anna'), ('van% for'), ('wu'), ('ma'), ('carl s')) t(q);
grant select on slowest to anon;
analyze public.chess_players;
set role anon; insert into reads select q, 'after', pages(q) from slowest, generate_series(1, 7); reset role;
analyze public.chess_players;
set role anon; set plan_cache_mode = force_custom_plan; insert into reads select q, 'after', pages(q) from slowest; reset plan_cache_mode; reset role;
\ir ../rollbacks/20261223120000_player_search_bounded_reads_rollback.sql
do $$ begin assert (select md5(prosrc) = '6a81a6495a57ef4a7adb701a69fcd5a2' and not prosecdef from pg_proc where proname = 'search_chess_players'), 'the rollback differs'; end $$;
set role anon; insert into reads select q, 'before', pages(q) from slowest; reset role;
select v, max(p) most_pages, (array_agg(q order by p desc))[1] search from reads group by v order by v desc;
do $$ begin
  assert (select max(p) from reads where v = 'after') < 30000, 'a search read too much';
  assert (select max(p) from reads where v = 'before') > 5 * (select max(p) from reads where v = 'after'), 'the old function is not slow here, so this proves nothing';
end $$;

-- On another version of the function the migration must refuse. Its error, printed here, is expected.
alter function public.search_chess_players(text, integer) security definer;
\set ON_ERROR_STOP off
begin;
\ir ../migrations/20261223120000_player_search_bounded_reads.sql
\set refused :ERROR
rollback;
\set ON_ERROR_STOP on
do $$ begin assert (select prosecdef from pg_proc where proname = 'search_chess_players'); end $$;
\if :refused
  \echo PASS
\else
  \echo 'the migration ran on a version it was not written for'
  select 1/0;
\endif
