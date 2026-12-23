-- NOT APPLIED. Needs the owner's yes before it runs on production.
--
-- Player search timed out for visitors although every name is indexed. The
-- table has row-level security, so PostgreSQL may not use its statistics for
-- these filters and guesses between two plans. A wrong guess walks up to 1.9M
-- rows of the rating index ("nepo", "so we", "li wu yi"). The guess also depends
-- on a random sample: "li wu yi" read 13,000 or 2M pages after different ANALYZEs.
--
-- The function now decides itself, and on a full-size copy no search read more
-- than about 24,000 pages. It stays security invoker: running it as the owner
-- (20261222171000, dropped) fixed some searches and made others slower.
--
-- Same players as before, highest rated first. Only at equal ratings may others
-- appear, mostly among unrated players: the typed name now always wins such a
-- tie, then names that start with the typed words. Before, any of them did.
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
  typed text;
  toks text[];
  anchor text;
  patterns text[];
  short boolean;
  cap integer := greatest(1, least(coalesce(max_results, 25), 100));
  pool_size integer;
  pool bigint[];
  floor_rating integer;
begin
  q := lower(trim(regexp_replace(coalesce(search_query, ''), '[,\.]+', ' ', 'g')));

  select array_agg(distinct tok) into toks
  from regexp_split_to_table(q, '\s+') as tok
  where length(tok) >= 2;

  if toks is null then return; end if;

  -- "Tan, Xi" leaves two spaces in q. The ranking below has always used that
  -- form; ties compare names with commas, dots and extra spaces taken out.
  typed := regexp_replace(q, '\s+', ' ', 'g');

  select tok into anchor
  from unnest(toks) as tok
  order by length(tok) desc
  limit 1;

  pool_size := greatest(cap * 3, 75);
  -- Up to three letters, the name has to start with the longest word.
  short := length(anchor) <= 3;
  patterns := array(select '%' || t.tok || '%' from unnest(toks) as t(tok));

  -- The pool is the pool_size highest rated matches. PostgreSQL has no usable
  -- statistics for these filters and guessed between walking the rating index
  -- (up to 1.9M rows for a rare word) and reading the matches by name, so the
  -- function decides. It looks at the 3,000 players rated 2400 or more, and when
  -- a third of the pool is there, the word is common enough to go on to the
  -- 21,000 rated 2200 or more. If either fills the pool, that is the pool.
  -- "offset 0" keeps the filters out of the inner query, so it reads by rating.
  foreach floor_rating in array array[2400, 2200] loop
    select array_agg(s.fideid) into pool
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
    exit when coalesce(cardinality(pool), 0) >= pool_size
      or coalesce(cardinality(pool), 0) * 3 < pool_size;
  end loop;

  -- Otherwise read every match through a name index and sort. "materialized"
  -- keeps the limit away from the scan, so it cannot turn into a walk again.
  -- Unrated players tie in their thousands: the typed name wins a tie, then
  -- names that start with it, then the lowest FIDE id.
  if coalesce(cardinality(pool), 0) < pool_size then
    if short then
      with hits as materialized (
        select cp.fideid, cp.name, cp.rating
        from chess_players cp
        where lower(cp.name) like anchor || '%'
          and cp.name ilike all (patterns)
          and (cp.rating < 3300 or cp.rating is null)
      )
      select array_agg(s.fideid) into pool
      from (
        select t.fideid
        from (select * from hits h order by h.rating desc nulls last
              fetch first pool_size rows with ties) t,
             lateral (select trim(replace(translate(lower(t.name), ',.', '  '), '  ', ' ')) as plain) n
        order by t.rating desc nulls last,
                 case when n.plain = typed then 0 when n.plain like typed || '%' then 1 else 2 end,
                 t.fideid
        limit pool_size
      ) s;
    else
      with hits as materialized (
        select cp.fideid, cp.name, cp.rating
        from chess_players cp
        where cp.name ilike '%' || anchor || '%'
          and cp.name ilike all (patterns)
          and (cp.rating < 3300 or cp.rating is null)
      )
      select array_agg(s.fideid) into pool
      from (
        select t.fideid
        from (select * from hits h order by h.rating desc nulls last
              fetch first pool_size rows with ties) t,
             lateral (select trim(replace(translate(lower(t.name), ',.', '  '), '  ', ' ')) as plain) n
        order by t.rating desc nulls last,
                 case when n.plain = typed then 0 when n.plain like typed || '%' then 1 else 2 end,
                 t.fideid
        limit pool_size
      ) s;
    end if;
  end if;

  -- The order is the one this function has always had: names spelled exactly
  -- as typed, commas included, then by rating. Unrated names that won a tie
  -- enter at the top that way, so without "keep" they could push the typed name
  -- itself, written with a comma, off the end.
  return query
  with ranked as (
    select p.fideid, p.name, p.title, p.rating, p.country::text as country, f.fit,
           count(*) filter (where o.spelling < 2) over () as spelled,
           row_number() over (
             order by o.spelling, p.rating desc nulls last,
                      case when not short then similarity(lower(p.name), q) end desc,
                      f.fit, p.fideid) as place
    from chess_players p,
         lateral (select case when lower(p.name) = q then 0
                              when lower(p.name) like q || '%' then 1 else 2 end as spelling) o,
         lateral (select trim(replace(translate(lower(p.name), ',.', '  '), '  ', ' ')) as plain) n,
         lateral (select case when n.plain = typed then 0
                              when n.plain like typed || '%' then 1 else 2 end as fit) f
    where p.fideid = any (pool)
  ), shown as (
    select r.* from ranked r
    order by (r.fit = 0 and r.place <= cap + r.spelled) desc, r.place
    limit cap
  )
  select w.fideid, w.name, w.title, w.rating, w.country
  from shown w
  order by w.place;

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
