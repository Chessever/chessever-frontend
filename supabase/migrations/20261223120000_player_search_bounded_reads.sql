-- NOT APPLIED. Needs the owner's yes before it runs on production.
--
-- Player search timed out for visitors although every name is indexed. The
-- table has row-level security, so PostgreSQL may not use its statistics for
-- these filters and guesses between two plans. A wrong guess walks up to 1.9M
-- rows of the rating index ("nepo", "so we", "li wu yi"). The guess also depends
-- on a random sample: "li wu yi" read 13,000 or 2M pages after different ANALYZEs.
--
-- The function now decides itself how to reach the matches, and then runs the same
-- query and sorts as before. On a full-size copy 1,007 searches read at most
-- 24,000 pages each, against 2M. Most read up to 4,000 pages more than the best
-- plan did, for a first look at the strongest players; a few common starts ("mu l")
-- up to 16,000 more. A search that finds nobody still goes on to similar names, as
-- before, and a plan made without knowing the words would read 50,000. It stays
-- security invoker: running it as the owner (20261222171000,
-- dropped) fixed some searches and made others slower.
--
-- Answers. With no more matches than the shortlist holds, the same query as ever:
-- only players with equal ratings can trade places. With more, players with equal
-- ratings tie for its last places, mostly unrated ones, and the old answer depended
-- on the plan. Where both plans gave the same list of ratings, it stayed in all
-- 9,902 calls tried. Elsewhere a name written like the search can move up, and
-- then as a rule the last rated player drops off the end.
--
-- Name, arguments, result columns, owner, grants and settings stay the same.
-- Run it inside a transaction or with psql -v ON_ERROR_STOP=1. Otherwise psql
-- carries on after the check below fails and replaces the function anyway.
--
-- Undo: supabase/rollbacks/20261223120000_player_search_bounded_reads_rollback.sql
-- Test: supabase/tests/player_search_bounded_reads.sql

do $check$
begin
  if not exists (
    select 1 from pg_proc
    where oid = 'public.search_chess_players(text, integer)'::regprocedure
      and not prosecdef and md5(prosrc) = '6a81a6495a57ef4a7adb701a69fcd5a2'
  ) then
    raise exception 'search_chess_players is not the version this was written for: compare the bodies first';
  end if;
end $check$;

create or replace function public.search_chess_players(search_query text, max_results integer default 25)
 returns table(fideid bigint, name text, title text, rating integer, country text)
 language plpgsql
 stable
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  q text;
  toks text[];
  anchor text;
  patterns text[];
  short boolean;
  cap integer := greatest(1, least(coalesce(max_results, 25), 100));
  pool_size integer;
  second text;
  typed text;
  filled boolean;
  strong bigint[];
  floor_rating integer;
begin
  q := lower(trim(regexp_replace(coalesce(search_query, ''), '[,\.]+', ' ', 'g')));

  select array_agg(distinct tok) into toks
  from regexp_split_to_table(q, '\s+') as tok
  where length(tok) >= 2;

  if toks is null then return; end if;

  -- What was typed, with commas, dots and extra spaces taken out.
  typed := trim(regexp_replace(q, '\s+', ' ', 'g'));

  select tok into anchor
  from unnest(toks) as tok
  order by length(tok) desc
  limit 1;

  pool_size := greatest(cap * 3, 75);
  -- Up to three letters, the name has to start with the longest word.
  short := length(anchor) <= 3;
  -- Compared with lower(name): the same as ilike, which would lower the name and
  -- the pattern again for every word. A short anchor is matched by its own filter.
  patterns := array(select '%' || t.tok || '%' from unnest(toks) as t(tok)
                    where not short or t.tok <> anchor);

  -- The name index can also look for a second word of three letters or more.
  select tok into second
  from unnest(toks) as tok
  where length(tok) >= 3 and tok <> anchor
  order by length(tok) desc
  limit 1;
  second := coalesce(second, anchor);

  -- The shortlist is the pool_size highest rated matches. PostgreSQL has no
  -- usable statistics for these filters and guessed between walking the rating
  -- index (up to 1.9M rows for a rare word) and reading the matches by name, so
  -- the function decides. It looks at the 3,000 players rated 2400 or more, and
  -- when a third of the shortlist is there, the word is common enough to go on
  -- to the 21,000 rated 2200 or more. If either fills the list, that is the list.
  -- "offset 0" keeps the filters out of the inner query, so it reads by rating.
  foreach floor_rating in array array[2400, 2200] loop
    select array_agg(s.fideid) into strong
    from (
      select cp.fideid
      from (
        select c.fideid, c.name, c.rating
        from chess_players c
        where c.rating >= floor_rating and c.rating < 3300
        order by c.rating desc
        offset 0
      ) cp
      where lower(cp.name) like all (patterns)
        and (not short or lower(cp.name) like anchor || '%')
      order by cp.rating desc
      fetch first pool_size rows with ties
    ) s;
    filled := coalesce(cardinality(strong), 0) >= pool_size;
    exit when filled or coalesce(cardinality(strong), 0) * 3 < pool_size;
  end loop;

  -- From here on it is the query this function has always run, sorts included,
  -- so that equal ratings, unrated players in their thousands, come out as before.
  -- Only the way to the matches is fixed: through a name index unless the strong
  -- players fill the list. "materialized" keeps the limit away from the scan, so
  -- it cannot turn into a walk over the ratings again.
  return query
  with hits as materialized (
    (select cp.fideid, cp.name, cp.title, cp.rating, cp.country::text as country
     from chess_players cp
     where filled and cp.fideid = any (strong)
     order by cp.rating desc, cp.fideid)
    union all
    select cp.fideid, cp.name, cp.title, cp.rating, cp.country::text
    from chess_players cp
    where not filled and short
      and lower(cp.name) like anchor || '%'
      and lower(cp.name) like all (patterns)
      and (cp.rating < 3300 or cp.rating is null)
    union all
    select cp.fideid, cp.name, cp.title, cp.rating, cp.country::text
    from chess_players cp
    where not filled and not short
      and cp.name ilike '%' || anchor || '%'
      and cp.name ilike '%' || second || '%'
      and lower(cp.name) like all (patterns)
      and (cp.rating < 3300 or cp.rating is null)
  ), pool as (
    select h.* from hits h
    order by h.rating desc nulls last
    limit pool_size
  ), walk as (
    -- The shortlist the walk over the ratings would have made, for comparison.
    select h.fideid, h.name, h.rating from hits h
    order by h.rating desc nulls last, h.fideid
    limit pool_size
  ), edge as (
    -- Rated players tied with the last of the shortlist and written like the search
    -- belong near the top. When the walk had more of them, the missing ones get in.
    select h.fideid, h.name, h.title, h.rating, h.country
    from (select h.*, row_number() over (order by h.fideid) as nth
          from hits h join walk using (fideid)
          where h.rating = (select min(p.rating) from pool p having count(*) = count(nullif(p.rating, 0)))
            and h.rating > 0 and lower(h.name) like q || '%'
            and not exists (select 1 from pool p where p.fideid = h.fideid)) h
    where h.nth <= (select count(*) from walk w where w.rating = h.rating and lower(w.name) like q || '%')
                 - (select count(*) from pool p where p.rating = h.rating and lower(p.name) like q || '%')
  ), ranked as (
    select p.*,
           case when lower(p.name) = q then 0
                when lower(p.name) like q || '%' then 1
                else 2 end as spelled,
           case when not short then similarity(lower(p.name), q) end as alike
    from (select * from pool union all select * from edge) p
  ), answer as (
    select a.*, row_number() over () as place
    from (select r.* from ranked r
          order by r.spelled, r.rating desc nulls last, r.alike desc
          limit cap) a
  ),
  -- With more matches than the shortlist holds, unrated players tie for its last
  -- places, and who got them depended on how the matches were read. Two things
  -- keep players in sight either way. Otherwise the answer stays as it is.
  -- First: unrated names written like the search stand above every rated player,
  -- and reading by name can find more of them than the walk did, 18 of 25 against
  -- none for "tran minh". No more than the walk showed, but always one, may push a
  -- rated player out; the last ones give way first.
  walked as (
    select count(*) as unrated
    from (select v.rating, o.spelled
          from walk v,
               lateral (select case when lower(v.name) = q then 0
                                    when lower(v.name) like q || '%' then 1
                                    else 2 end as spelled) o
          order by o.spelled, v.rating desc nulls last
          limit cap) w
    where coalesce(w.rating, 0) = 0 and w.spelled < 2
  ), crowd as (
    select u.fideid, row_number() over (order by u.place desc) as nth
    from (select a.*, row_number() over (order by a.place) as unrated
          from answer a where a.spelled < 2 and coalesce(a.rating, 0) = 0) u
    where u.unrated > greatest(1, (select w.unrated from walked w))
      and (select count(*) from hits) > pool_size
  ), left_out as (
    select r.*, row_number() over (order by r.spelled, r.rating desc, r.alike desc, r.fideid) as nth
    from ranked r
    where r.rating > 0 and not exists (select 1 from answer a where a.fideid = r.fideid)
  ), balanced as (
    select a.* from answer a
    where not exists (select 1 from crowd c join left_out l using (nth) where c.fideid = a.fideid)
    union all
    select l.fideid, l.name, l.title, l.rating, l.country, l.spelled, l.alike, cap + l.nth
    from left_out l join crowd c using (nth)
  ),
  -- Second: an unrated player with exactly the typed name, commas aside, takes
  -- over the place of the answer's last unrated player when nobody of that name is
  -- in it. But not of one written like the search, unless the name is so exactly.
  namesake as (
    select h.*, case when lower(h.name) = q then 0 else 2 end as spelled
    from hits h
    where coalesce(h.rating, 0) = 0 and length(h.name) <= length(typed) + 6
      and (select count(*) from hits) > pool_size
      and trim(replace(replace(replace(translate(lower(h.name), ',.', '  '), '  ', ' '), '  ', ' '), '  ', ' ')) = typed
      and not exists (select 1 from balanced b where trim(replace(replace(replace(translate(lower(b.name), ',.', '  '), '  ', ' '), '  ', ' '), '  ', ' ')) = typed)
    order by lower(h.name) = q desc, h.fideid
    limit 1
  ), makes_way as (
    select b.fideid, b.spelled, b.alike, b.place
    from balanced b, namesake n
    where coalesce(b.rating, 0) = 0 and (b.spelled = 2 or (b.spelled = 1 and n.spelled = 0))
    order by b.spelled desc, b.rating nulls first, b.place desc
    limit 1
  )
  select x.fideid, x.name, x.title, x.rating, x.country
  from (
    select b.* from balanced b where b.fideid not in (select m.fideid from makes_way m)
    union all
    select n.fideid, n.name, n.title, n.rating, n.country, m.spelled, m.alike, m.place
    from namesake n, makes_way m
  ) x
  order by x.spelled, x.rating desc nulls last, x.alike desc nulls last, x.place;

  if found or short then return; end if;

  if length(q) >= 3 then
    return query
    select cp.fideid, cp.name, cp.title, cp.rating, cp.country::text
    from chess_players cp
    where cp.name % q
      and (cp.rating < 3300 or cp.rating is null)
    order by similarity(cp.name, q) desc, cp.rating desc nulls last
    limit cap;
  end if;
end;
$function$;
