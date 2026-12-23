-- NOT APPLIED. Needs the owner's yes before it runs on production.
--
-- Player search timed out for visitors although every name is indexed. The
-- table has row-level security, so PostgreSQL may not use its statistics for
-- these filters and guesses between two plans. A wrong guess walks up to 1.9M
-- rows of the rating index ("nepo", "so we", "li wu yi"). The guess also depends
-- on a random sample: "li wu yi" read 13,000 or 2M pages after different ANALYZEs.
--
-- The function now decides itself how to reach the matches, and then runs the same
-- query and sorts as before. On a full-size copy 1,000 different searches read at
-- most 23,000 pages each, against 2M. Most read up to 4,000 pages more than the
-- best plan did, for a first look at the strongest players; a few common starts
-- ("mu l") up to 16,000 more. A search that finds nobody still goes on to similar names,
-- as before. It stays security invoker: running it as the owner (20261222171000,
-- dropped) fixed some searches and made others slower.
--
-- Answers: the same players in the same order, except where equal ratings tie for
-- the last places. There, others with that rating can appear, mostly unrated ones,
-- and mostly in searches where the old function walked the ratings.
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
  filled boolean;
  strong bigint[];
  floor_rating integer;
begin
  q := lower(trim(regexp_replace(coalesce(search_query, ''), '[,\.]+', ' ', 'g')));

  select array_agg(distinct tok) into toks
  from regexp_split_to_table(q, '\s+') as tok
  where length(tok) >= 2;

  if toks is null then return; end if;

  select tok into anchor
  from unnest(toks) as tok
  order by length(tok) desc
  limit 1;

  pool_size := greatest(cap * 3, 75);
  -- Up to three letters, the name has to start with the longest word.
  short := length(anchor) <= 3;
  patterns := array(select '%' || t.tok || '%' from unnest(toks) as t(tok));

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
      where cp.name ilike all (patterns)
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
      and cp.name ilike all (patterns)
      and (cp.rating < 3300 or cp.rating is null)
    union all
    select cp.fideid, cp.name, cp.title, cp.rating, cp.country::text
    from chess_players cp
    where not filled and not short
      and cp.name ilike '%' || anchor || '%'
      and cp.name ilike '%' || second || '%'
      and cp.name ilike all (patterns)
      and (cp.rating < 3300 or cp.rating is null)
  ), pool as (
    select h.* from hits h
    order by h.rating desc nulls last
    limit pool_size
  )
  select p.fideid, p.name, p.title, p.rating, p.country
  from pool p
  order by
    case when lower(p.name) = q then 0
         when lower(p.name) like q || '%' then 1
         else 2 end,
    p.rating desc nulls last,
    case when not short then similarity(lower(p.name), q) end desc
  limit cap;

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
