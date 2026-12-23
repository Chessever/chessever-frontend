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
  (900000004, 'Tan, Xi', null, 0, 'SGP'), (900000005, 'So, Wesley', 'GM', 2757, 'USA'), (900000006, 'Van Foreest, Jorden', 'GM', 2700, 'NED'), (900000007, 'Qw ., Yz', null, 0, 'CHN');
-- The live failure: one unrated player with exactly the typed name, behind 200 others.
insert into load select 800000000 + g, 'Qwa' || g || ', Ayx', null, 0, 'CHN' from generate_series(1, 200) g;
insert into load select 800001000 + g, 'Qwa' || g || ', Ayz', null, 0, 'CHN' from generate_series(1, 200) g;
-- Fewer matches than the shortlist holds, half of them written like the search: nothing may change.
insert into load select 800002000 + g, case when g % 2 = 0 then 'Zor Kam ' else 'Zor, Kam ' end || g, null, 1400 + g * 37 % 600, 'IND' from generate_series(1, 32) g;
-- Many unrated names written like the search. They must not push the rated players out.
insert into load select 800010000 + g, case when g % 5 = 0 then 'Mhab Aliq ' else 'Aliq, Mhab ' end || g, null, case when g <= 50 then 1500 + g * 7 else 0 end, 'EGY' from generate_series(1, 6000) g;
-- The typed name, written with a comma, is the last of 25 rated players when unrated names enter above it.
insert into load select 800020000 + g, case when g = 25 then 'Vex, Oda' when g > 25 and g % 60 = 0 then 'Vex Oda' || g else 'Odab, Vexa ' || g end, null, case when g <= 25 then 1800 - g end, 'PER' from generate_series(1, 325) g;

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
insert into picked select unnest(array['vex oda', 'Qw ., Yz', 'zor kam', 'mhab aliq', 'maria xqz', 'qw en', 'engine', 'qw yx', 'Qw, Yx', 'wu yi', 'xu yi', 'yu yi', 'so we', 'ma li', 'li yu', 'li wu yi', 'tan xi', 'Tan, Xi', 'li wei', 'van for', 'so% we', 'wei% li wei%', '%% li', '__ ma',
  E'a\\ li', 'li  li', 'So. We', '', 'x', 'zz qq', 'xq', 'nepo', 'garcia jose', 'king', 'anna', 'maria', 'karlsen magnis', 'müller', '1503014', null]);
insert into searches(q, n) select q, 25 from (select distinct q from picked) x;
insert into searches(q, n) values ('zor kam', 10), ('mhab aliq', 10);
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
  case when p.plain = k.typed then 0 when starts_with(p.plain, k.typed) then 1 else 2 end as fit,
  case when lower(a.name) like lower(trim(regexp_replace(s.q, '[,.]+', ' ', 'g'))) || '%' then 0 else 1 end as spelling
from searches s join answers a using (id),
  lateral (select trim(regexp_replace(lower(s.q), '[,.\s]+', ' ', 'g')) typed) k, lateral (select trim(regexp_replace(lower(a.name), '[,.\s]+', ' ', 'g')) plain) p;
create index on judged(id, version); analyze judged;
create temp table lost as select b.* from judged b where version = 'before' and not exists (select 1 from judged a where a.version = 'after' and a.id = b.id and a.fideid = b.fideid);
create temp table gained as select a.* from judged a where version = 'after' and not exists (select 1 from judged b where b.version = 'before' and a.id = b.id and a.fideid = b.fideid);
create temp table changed as select s.id, s.q, greatest(least(greatest(coalesce(s.n, 25), 1), 100) * 3, 75) size from searches s where
  (select array_agg((spelling, coalesce(rating, -1)) order by ord) from judged where id = s.id and version = 'before') is distinct from
  (select array_agg((spelling, coalesce(rating, -1)) order by ord) from judged where id = s.id and version = 'after');
create temp table matches as select c.id, p.rating from changed c, public.chess_players p,
  lateral (select array_agg(t) w, (array_agg(t order by length(t) desc))[1] longest from regexp_split_to_table(lower(regexp_replace(c.q, '[,.]+', ' ', 'g')), '\s+') t where length(t) >= 2) k
  where p.name ilike '%' || k.longest || '%' and p.name ilike all (select '%' || t || '%' from unnest(k.w) t) and coalesce(p.rating, 0) < 3300 and (length(k.longest) > 3 or lower(p.name) like k.longest || '%');
do $$ declare bad text; begin
  assert (select count(distinct id) from judged where version = 'before') > 500, 'too few searches found anyone';
  select string_agg(distinct q, ', ') into bad from searches s where (select count(*) from judged where id = s.id and version = 'before') <> (select count(*) from judged where id = s.id and version = 'after');
  assert bad is null, 'another number of players: ' || bad;
  -- The answer is a list of (written like the search, rating). It may only differ
  -- where equal ratings tie for the last places of the shortlist.
  select string_agg(q, ', ') into bad from changed c where not exists (
    select 1 from (select count(*) filter (where place < 0) above, count(*) filter (where place <= 0) upto from
      (select sign(coalesce(r.cut, -1) - coalesce(m.rating, -1)) place from matches m, (select rating cut from matches x where x.id = c.id order by rating desc nulls last offset c.size - 1 limit 1) r where m.id = c.id) y) z
    where above < c.size and upto > c.size);
  assert bad is null, 'changed without a tie: ' || bad;
  -- With the same list of ratings, other players only at equal ratings.
  select string_agg(distinct l.q, ', ') into bad from lost l where l.id not in (select id from changed)
    and not exists (select 1 from gained g where g.id = l.id and g.rating is not distinct from l.rating and g.spelling = l.spelling);
  assert bad is null, 'another player without a tie: ' || bad;
  assert (select count(*) from searches s where (select array_agg(fideid order by ord) from judged where id = s.id and version = 'before') is not distinct from (select array_agg(fideid order by ord) from judged where id = s.id and version = 'after'))
    > 0.85 * (select count(*) from searches), 'too few answers are identical';
  assert not exists (select 1 from answers a left join public.chess_players c using (fideid) where (c.name, c.title, c.rating, c.country::text) is distinct from (a.name, a.title, a.rating, a.country)), 'a returned row differs from the table';
  assert not exists (select 1 from judged where rating >= 3300), 'an engine rating got through';
end $$;
select (select count(*) from searches) searches, (select count(*) from changed) other_ratings, (select count(distinct id) from lost) other_players;

-- Pages read as a visitor, after two fresh samples and with either kind of cached plan.
create temp table reads(q text, v text, p bigint); grant all on reads to anon;
create temp table slowest as select q from (values ('so we'), ('wu yi'), ('xu yi'), ('yu yi'), ('ma li'), ('li yu'), ('li wu yi'), ('nepo'), ('xq'), ('zz qq'), ('king'), ('garcia jose'), ('anna'), ('van% for'), ('wu'), ('ma'), ('carl s'), ('mhab aliq'), ('maria xqz')) t(q);
grant select on slowest to anon;
analyze public.chess_players;
-- The limit also catches work that grows with the number of ties, which pages do not show.
set statement_timeout = '60s';
set role anon; insert into reads select q, 'after', pages(q) from slowest, generate_series(1, 7); reset role;
set statement_timeout = 0;
analyze public.chess_players;
set role anon; set plan_cache_mode = force_custom_plan; insert into reads select q, 'after', pages(q) from slowest; reset plan_cache_mode; reset role;
\ir ../rollbacks/20261223120000_player_search_bounded_reads_rollback.sql
do $$ begin assert (select md5(prosrc) = '6a81a6495a57ef4a7adb701a69fcd5a2' and not prosecdef from pg_proc where proname = 'search_chess_players'), 'the rollback differs'; end $$;
set role anon; insert into reads select q, 'before', pages(q) from slowest; reset role;
-- Another list of ratings is only possible where the old function walked them.
create temp table walked(q text, p bigint); grant all on walked to anon; grant select on changed to anon;
set role anon; insert into walked select q, pages(q) from (select distinct q from changed) x; reset role;
do $$ declare bad text; begin
  select string_agg(q || ' ' || p, ', ') into bad from walked where p < 20000;
  assert bad is null, 'changed although the old function read by name: ' || bad;
end $$;
select v, max(p) most_pages, (array_agg(q order by p desc))[1] search from reads group by v order by v desc;
do $$ declare bad text; begin
  -- A name nobody has goes on to similar names, as before, whatever that costs.
  select string_agg(q, ', ') into bad from (select q, max(p) filter (where v = 'after') a, max(p) filter (where v = 'before') b from reads group by q) x where a > 30000 and a > b + 4000;
  assert bad is null, 'read too much: ' || bad;
  assert (select max(p) from reads where v = 'before') > 5 * (select max(p) from reads where v = 'after'), 'the old function is not slow here, so this proves nothing';
end $$;

-- On another version of the function the migration must refuse. Its error, printed here, is expected.
do $$ declare d text := pg_get_functiondef('public.search_chess_players(text, integer)'::regprocedure); begin
  execute replace(d, 'pool_size integer;', 'pool_size integer; -- another version'); end $$;
\set ON_ERROR_STOP off
begin;
\ir ../migrations/20261223120000_player_search_bounded_reads.sql
\set refused_body :ERROR
rollback;
\ir ../rollbacks/20261223120000_player_search_bounded_reads_rollback.sql
alter function public.search_chess_players(text, integer) security definer;
begin;
\ir ../migrations/20261223120000_player_search_bounded_reads.sql
\set refused :ERROR
rollback;
\set ON_ERROR_STOP on
do $$ begin assert (select prosecdef from pg_proc where proname = 'search_chess_players'); end $$;
select :'refused'::boolean and :'refused_body'::boolean as both_refused \gset
\if :both_refused
  \echo PASS
\else
  \echo 'the migration ran on a version it was not written for'
  select 1/0;
\endif
