-- Disposable PostgreSQL 15+ database only. Compares the player search function
-- before and after its migration, as an anonymous visitor: same players, and no
-- search may read a large part of the table, whatever the statistics say.
--   createdb -E UTF8 --locale=en_US.UTF-8 -T template0 player_search_test
--   psql -d player_search_test -X -v ON_ERROR_STOP=1 -f supabase/tests/player_search_bounded_reads.sql
-- It makes 40k names up. For the real 2M, unpack FIDE's public players_list.zip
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
  from generate_series(1, 40000) g,
    (select string_to_array('Li,Wu,Xu,Yu,Ma,Yi,So,We,An,De,La,Al,Ha,Mo,Le,Wei,Van,Jan,Ana,Kim,Lee,Tan,Lim,Zhu,Ian,Leo,Max,Eva,Ivan,Anna,Maria,Garcia,Jose,King,Giri,Carl,Sen,Nak,Mur,Pol,Gar,Fir,Ouz,Nep,Omn,Kas,Par,Ana,Tro,Fim,Smy,Slo,Bot,Vin,Nik,Pet,Ros,Ian,Cap,Abl', ',') s) x;
\endif
insert into load values (900000001, 'Qw, Engine', null, 3500, 'NOR'), (900000002, 'Qw, Enginer', null, 1500, 'NOR'), (900000003, 'Qw, Yx', null, 0, 'CHN'),
  (900000004, 'Tan, Xi', null, 0, 'SGP'), (900000005, 'So, Wesley', 'GM', 2757, 'USA'), (900000006, 'Van Foreest, Jorden', 'GM', 2700, 'NED'), (900000007, 'Qw ., Yz', null, 0, 'CHN');
-- The live failure: one unrated player with exactly the typed name, behind 200 others.
insert into load select 800000000 + g, 'Qwa' || g || ', Ayx', null, 0, 'CHN' from generate_series(1, 200) g;
insert into load select 800001000 + g, 'Qwa' || g || ', Ayz', null, 0, 'CHN' from generate_series(1, 200) g;
-- Fewer matches than the shortlist holds, half of them written like the search: nothing may change.
insert into load select 800002000 + g, case when g % 2 = 0 then 'Zorin Kamal ' else 'Zorin, Kamal ' end || g, null, 1400 + g * 37 % 600, 'IND' from generate_series(1, 32) g;
-- The same with unrated players: all 40 match, so the shortlist cuts nobody.
insert into load select 800003000 + g, case when g % 2 = 0 then 'Zedar Komil ' else 'Zedar, Komil ' end || g, null, case when g <= 28 then 1400 + g * 37 % 600 else 0 end, 'IND' from generate_series(1, 40) g;
-- "nest" on the real list: a rated player tied at the end of the shortlist and written like
-- the search, whom the walk finds (lowest FIDE id of 60 tied) and reading by name does not.
insert into load select 800004000 + g, case when g = 75 then 'Quzor, Ana' else 'Aquzor' || g || ', Bo' end, null, case when g > 74 then 1700 else 1750 + g end, 'ESP' from generate_series(1, 134) g;
-- "wu yi" on production: rated players fill the answer but for one unrated name written like
-- the search. The typed name with a comma, unrated too, must not take that one's place.
insert into load select 800005000 + g, case g when 1 then 'Wolun Yirab, Ana' when 2 then 'Wolun, Yira' else 'Wolun, Ayira ' || g end, null, case when g > 3 then 1500 + g else 0 end, 'CHN' from generate_series(1, 76) g;
-- "ivan" on the real list: both ways of reading find one tied rated name, but not the same.
-- Only one of them may get in, or the last player drops off for nothing.
insert into load select 800007000 + g, case when g > 74 then 'Pyqor' || g || ', Ana' else 'Apyqor' || g || ', Bo' end, null, case when g > 74 then 1700 else 1750 + g end, 'RUS' from generate_series(1, 94) g;
-- An unrated player with exactly the typed name whom neither reading shows. They come in
-- for the last unrated player, not at the top.
insert into load select 800008000 + g, 'Vimeb, Sarqob ' || g, null, case when g <= 20 then 1600 + g else 0 end, 'NOR' from generate_series(1, 200) g;
insert into load values (800008999, 'Sarqo Vime', null, 0, 'NOR');
-- The walk shows three unrated names written like the search, reading by name finds more:
-- exactly three stay. An exact name, unrated and out of reach, comes in for one of them.
insert into load select 800006000 + g, case when g in (41, 42, 43) or g > 90 then 'Hesta Lomir ' || g else 'Lomir, Hestab ' || g end, null, case when g <= 40 then 1500 + g else 0 end, 'PER' from generate_series(1, 200) g;
insert into load values (800006999, 'Hesta Lomir', null, 0, 'PER');
-- "tran minh" on production: many unrated names written like the search, which the walk does
-- not reach. They must not push the rated players out.
insert into load select 800010000 + g, case when g % 5 = 0 and (g <= 50 or g > 1000) then 'Mhab Aliq ' else 'Aliq, Mhab ' end || g, null, case when g <= 50 then 1500 + g * 7 else 0 end, 'EGY' from generate_series(1, 6000) g;
-- The typed name, written with a comma, is the last of 25 rated players when unrated names enter above it.
insert into load select 800020000 + g, case when g = 25 then 'Vexar, Odani' when g > 25 and g % 60 = 0 then 'Vexar Odani' || g else 'Odanib, Vexara ' || g end, null, case when g <= 25 then 1800 - g end, 'PER' from generate_series(1, 325) g;

create table public.chess_players (fideid bigint primary key, name text, title text, rating integer, country character(3), pad text default repeat('x', 100));
insert into public.chess_players(fideid, name, title, rating, country) select * from load order by hashint8(fideid);
alter table public.chess_players enable row level security;
create policy read_all on public.chess_players for select using (true);
grant select on public.chess_players to anon, authenticated;
create index on public.chess_players using gin (name extensions.gin_trgm_ops);
create index on public.chess_players (lower(name) text_pattern_ops);
create index by_rating on public.chess_players (rating desc);
create index by_rating_fideid on public.chess_players (rating desc nulls last, fideid);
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
insert into picked select unnest(array['pyqor', 'sarqo vime', 'hesta lomir', 'wolun yira', 'zedar komil', 'quzor', 'vexar odani', 'Qw ., Yz', 'zorin kamal', 'mhab aliq', 'maria xqz', 'qw en', 'engine', 'qw yx', 'Qw, Yx', 'wu yi', 'xu yi', 'yu yi', 'so we', 'ma li', 'li yu', 'li wu yi', 'tan xi', 'Tan, Xi', 'li wei', 'van for', 'so% we', 'wei% li wei%', '%% li', '__ ma',
  E'a\\ li', 'li  li', 'So. We', '', 'x', 'zz qq', 'xq', 'nepo', 'garcia jose', 'king', 'anna', 'maria', 'karlsen magnis', 'müller', '1503014', null]);
insert into searches(q, n) select q, 25 from (select distinct q from picked) x;
insert into searches(q, n) values ('zorin kamal', 10), ('mhab aliq', 10);
insert into searches(q, n) select q, l from (select distinct q, md5(q) from picked order by 2 limit 40) x, unnest(array[1, 100, 1000, null]) l;
insert into searches(q, n) select q, l from (select distinct q, md5(q) from picked order by 2 desc limit 120) x, unnest(array[12, 40]) l;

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

-- The old function gave one of two answers, depending on how PostgreSQL chose to
-- read. Ask for both: by name, without the rating indexes, and always walking them.
drop index by_rating; drop index by_rating_fideid;
set role anon; select ask('by name') \g /dev/null
reset role;
create index by_rating on public.chess_players (rating desc);
create index by_rating_fideid on public.chess_players (rating desc nulls last, fideid);
discard plans;
set role anon;
set enable_bitmapscan = off; set enable_sort = off; select ask('walk') \g /dev/null
reset enable_bitmapscan; reset enable_sort; discard plans;
reset role;
begin;
\ir ../migrations/20261223120000_player_search_bounded_reads.sql
commit;
set role anon; select ask('after') \g /dev/null
reset role;

do $$ begin assert not exists (select oid, proowner, proacl, pg_get_function_arguments(oid), pg_get_function_result(oid), provolatile, prosecdef, proconfig, procost, prorows, proparallel
  from pg_proc where proname = 'search_chess_players' except select * from shape), 'the function changed shape'; end $$;

create temp table judged as select s.id, s.q, s.n, a.version, a.ord, a.fideid, a.name, coalesce(a.rating, 0) rating,
  case when lower(a.name) = k.q then 0 when lower(a.name) like k.q || '%' then 1 else 2 end as spelled from searches s join answers a using (id), lateral (select lower(trim(regexp_replace(s.q, '[,.]+', ' ', 'g'))) q) k;
create index on judged(id, version, fideid); analyze judged;
create temp table lists as select s.id, s.q, v.version, array_agg(j.fideid order by j.ord) ids, string_agg(j.rating::text, ',' order by j.ord) ratings, count(j.*) players
  from searches s cross join (values ('by name'), ('walk'), ('after')) v(version) left join judged j on j.id = s.id and j.version = v.version group by 1, 2, 3;
-- Players of an old answer who are gone, and whether another with the same rating stands in.
create temp table gone as select o.*, exists (select 1 from judged n where n.id = o.id and n.version = 'after' and n.rating = o.rating and n.spelled = o.spelled
    and not exists (select 1 from judged x where x.id = o.id and x.version = o.version and x.fideid = n.fideid)) as swapped
  from judged o where o.version <> 'after' and not exists (select 1 from judged n where n.id = o.id and n.version = 'after' and n.fideid = o.fideid);
do $$ declare bad text; begin
  assert (select count(*) from lists where version = 'walk' and players > 0) > 500, 'too few searches found anyone';
  select string_agg(distinct q, ', ') into bad from lists group by id having count(distinct players) > 1 limit 1;
  assert bad is null, 'another number of players: ' || bad;
  select string_agg(distinct w.q, ', ') into bad from lists w join lists b on b.id = w.id and b.version = 'by name' join lists a on a.id = w.id and a.version = 'after'
    where w.version = 'walk' and w.ratings is not distinct from b.ratings and a.ratings is distinct from w.ratings;
  assert bad is null, 'changed an answer that did not depend on the reading: ' || bad;
  select string_agg(distinct q, ', ') into bad from (select q from gone where rating > 0 and not swapped group by id, q, version having count(*) > 1) x;
  assert bad is null, 'lost more than one rated player: ' || bad;
  select string_agg(distinct g.q, ', ') into bad from gone g where g.rating > 0 and not g.swapped
    and exists (select 1 from judged o where o.id = g.id and o.version = g.version and o.rating > 0 and o.ord > g.ord and (o.spelled, o.rating) <> (g.spelled, g.rating) and not exists (select 1 from gone x where x.id = o.id and x.version = o.version and x.fideid = o.fideid));
  assert bad is null, 'lost a rated player other than the last: ' || bad;
  select string_agg(distinct q, ', ') into bad from (select q, spelled, rating, lag(spelled) over w ps, lag(rating) over w pr from judged where version = 'after' and q <> '' and exists (select 1 from judged k where k.id = judged.id and k.spelled < 2) window w as (partition by id order by ord)) x
    where (spelled < ps and not (spelled = 0 and rating = 0)) or (spelled = ps and rating > pr); -- the typed name may stand in for an unrated player
  assert bad is null, 'not in order: ' || bad;
  assert not exists (select 1 from answers a left join public.chess_players c using (fideid) where (c.name, c.title, c.rating, c.country::text) is distinct from (a.name, a.title, a.rating, a.country)), 'a returned row differs from the table';
  assert not exists (select 1 from judged where rating >= 3300), 'an engine rating got through';
  assert (select count(*) from judged where version = 'after' and q = 'mhab aliq' and n = 25 and rating > 0) = 24, 'unrated names crowd the answer';
  -- All 40 fit the shortlist, so every way of reading gives the same list of ratings.
  assert (select count(distinct ratings) = 1 and count(*) = 3 from lists where id = (select id from searches where q = 'zedar komil' and n = 25)), 'changed an answer that cut nobody';
  assert (select count(*) from judged where version <> 'after' and q = 'wolun yira' and n = 25 and fideid = 800005001) = 2, 'this case tests nothing: the old answers must show Wolun Yirab';
  assert (select count(*) from judged where version = 'by name' and q = 'hesta lomir' and n = 25 and rating = 0 and spelled < 2) > 3, 'this case tests nothing: reading by name must find more';
  assert (select count(*) from judged where version = 'after' and q = 'hesta lomir' and n = 25 and rating = 0) = 3, 'not as many unrated names on top as the walk showed';
  assert exists (select 1 from judged where version = 'after' and q = 'hesta lomir' and n = 25 and fideid = 800006999), 'the exactly typed name is missing';
  assert (select count(distinct fideid) = 2 and count(*) = 2 from judged where version <> 'after' and q = 'pyqor' and n = 25 and spelled < 2), 'this case tests nothing: the readings must find different names';
  assert not exists (select 1 from judged where version <> 'after' and q = 'sarqo vime' and n = 25 and fideid = 800008999), 'this case tests nothing: the old answers must not show the typed name';
  assert (select ord from judged where version = 'after' and q = 'sarqo vime' and n = 25 and fideid = 800008999) > 20, 'the typed name is missing or above rated players';
  assert exists (select 1 from judged where version = 'after' and q = 'wolun yira' and n = 25 and fideid = 800005001), 'the typed name pushed out an unrated name written like the search';
  assert exists (select 1 from judged where version = 'walk' and q = 'quzor' and n = 25 and fideid = 800004075)
    and not exists (select 1 from judged where version = 'by name' and q = 'quzor' and n = 25 and fideid = 800004075), 'this case tests nothing: only the walk may show Quzor, Ana';
  assert exists (select 1 from judged where version = 'after' and q = 'quzor' and n = 25 and fideid = 800004075), 'a rated player tied at the end of the shortlist is missing';
  assert exists (select 1 from judged where version = 'after' and q = 'Qw ., Yz' and n = 25 and fideid = 900000007), 'the oddly spaced typed name is missing';
  assert exists (select 1 from judged where version = 'after' and q = 'Qw, Yx' and n = 25 and fideid = 900000003), 'the typed name is missing';
  assert (select count(*) from lists b join lists a on a.id = b.id and a.version = 'after' where b.version = 'by name' and a.ids is not distinct from b.ids) > 0.8 * (select count(*) from searches), 'too few answers are identical';
end $$;
select version, count(*) filter (where gone > 0) searches_with_other_players, max(rated) most_rated_gone from (select l.version, l.id, count(g.*) gone, count(g.*) filter (where g.rating > 0 and not g.swapped) rated
  from lists l left join gone g on g.id = l.id and g.version = l.version where l.version <> 'after' group by 1, 2) x group by 1;

-- Pages read as a visitor, after two fresh samples and with every kind of cached plan.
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
set role anon; set plan_cache_mode = force_generic_plan; insert into reads select q, 'after', pages(q) from slowest; reset plan_cache_mode; discard plans; reset role;
\ir ../rollbacks/20261223120000_player_search_bounded_reads_rollback.sql
do $$ begin assert (select md5(prosrc) = '6a81a6495a57ef4a7adb701a69fcd5a2' and not prosecdef from pg_proc where proname = 'search_chess_players'), 'the rollback differs'; end $$;
set role anon; insert into reads select q, 'before', pages(q) from slowest; reset role;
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
