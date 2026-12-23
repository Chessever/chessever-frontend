-- NOT APPLIED. Needs the owner's yes before it runs on production.
--
-- Player searches made of two or more very short words ("so we", "li yu") took
-- 2 to 3 seconds, and signed-out visitors are cut off at 3. The new branch
-- took at most 0.3 s on production data. Pairs that share many players get
-- slower within that bound ("ma li" from 0.08 to 0.28 s). Every other search
-- runs the same code as before, and the players found are the same; for these
-- searches, players with equal ratings now come in a fixed order.
--
-- Run after 20261222171000_player_search_uses_name_index.sql. That one made the
-- function security definer, and "create or replace" drops the setting unless
-- it is repeated here. Name, arguments, result columns, owner and grants stay.
--
-- Run it inside a transaction (wrapper M in docs/db_timeouts_migration_journal.md)
-- or with psql -v ON_ERROR_STOP=1. Otherwise psql carries on after the check
-- below fails and replaces the function anyway.
--
-- Undo: supabase/rollbacks/20261223120000_player_search_two_short_words_rollback.sql
-- Test: supabase/tests/player_search_two_short_words.sql

do $check$
begin
  if not exists (
    select 1 from pg_proc
    where oid = 'public.search_chess_players(text, integer)'::regprocedure
      and prosecdef and md5(prosrc) = '6a81a6495a57ef4a7adb701a69fcd5a2'
  ) then
    raise exception 'search_chess_players is not the version this was written for: apply 20261222171000 first, or compare the bodies';
  end if;
end $check$;

create or replace function public.search_chess_players(search_query text, max_results integer default 25)
 returns table(fideid bigint, name text, title text, rating integer, country text)
 language plpgsql
 stable security definer
 set search_path to 'public', 'extensions', 'pg_temp'
as $function$
declare
  q text;
  toks text[];
  anchor text;
  cap integer := greatest(1, least(coalesce(max_results, 25), 100));
  pool_size integer;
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

  -- Two or more words of at most three letters. About 1% of names start with
  -- "so", so with a limit PostgreSQL walks the rating index and expects quick
  -- hits, but few of those also hold "we": it read a million rows. Reading the
  -- names with that start first is bounded, about 72k for "ma", the most common.
  -- Not for words that begin with a pattern sign: "%%" starts every name.
  if length(anchor) <= 3 and cardinality(toks) > 1 and anchor ~ '^[^%_\\]{2}' then
    return query
    with starts as materialized (
      select cp.fideid, cp.name, cp.title, cp.rating, cp.country::text as country
      from chess_players cp
      where lower(cp.name) like anchor || '%'
        and cp.name ilike all (array(select '%' || t.tok || '%' from unnest(toks) as t(tok)))
        and (cp.rating < 3300 or cp.rating is null)
    ),
    pool as (
      select s.fideid, s.name, s.title, s.rating, s.country
      from starts s
      order by s.rating desc nulls last, s.fideid
      limit pool_size
    )
    select p.fideid, p.name, p.title, p.rating, p.country
    from pool p
    order by
      case when lower(p.name) = q then 0
           when lower(p.name) like q || '%' then 1
           else 2 end,
      p.rating desc nulls last,
      p.fideid
    limit cap;
    return;
  end if;

  if length(anchor) <= 3 then
    return query
    with pool as (
      select cp.fideid, cp.name, cp.title, cp.rating, cp.country::text as country
      from chess_players cp
      where lower(cp.name) like anchor || '%'
        and cp.name ilike all (select '%' || t.tok || '%' from unnest(toks) as t(tok))
        and (cp.rating < 3300 or cp.rating is null)
      order by cp.rating desc nulls last
      limit pool_size
    )
    select p.fideid, p.name, p.title, p.rating, p.country
    from pool p
    order by
      case when lower(p.name) = q then 0
           when lower(p.name) like q || '%' then 1
           else 2 end,
      p.rating desc nulls last
    limit cap;
    return;
  end if;

  return query
  with pool as (
    select cp.fideid, cp.name, cp.title, cp.rating, cp.country::text as country
    from chess_players cp
    where cp.name ilike '%' || anchor || '%'
      and cp.name ilike all (select '%' || t.tok || '%' from unnest(toks) as t(tok))
      and (cp.rating < 3300 or cp.rating is null)
    order by cp.rating desc nulls last
    limit pool_size
  )
  select p.fideid, p.name, p.title, p.rating, p.country
  from pool p
  order by
    case when lower(p.name) = q then 0
         when lower(p.name) like q || '%' then 1
         else 2 end,
    p.rating desc nulls last,
    similarity(lower(p.name), q) desc
  limit cap;

  if found then return; end if;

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
