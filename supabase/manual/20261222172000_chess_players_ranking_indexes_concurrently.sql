-- NOT APPLIED. Needs the owner's yes before it runs on production.
--
-- Run by hand with psql over a direct or session connection (NOT inside a
-- transaction, NOT via `supabase db push`, which wraps files in a transaction
-- and would reject CONCURRENTLY), and only when no FIDE import is running:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/manual/20261222172000_chess_players_ranking_indexes_concurrently.sql
--
-- For the website's ranking pages:
-- 1. The four counts above each world ranking. The index answers them without
--    reading the table, but only for pages VACUUM has marked all-visible (15%
--    of them on 2026-12-22). An import clears the marks on every page it
--    touches, and December's (about 42k rows updated) was too small to start
--    autovacuum, so 20261222174000_chess_players_vacuum_job.sql schedules one.
-- 2. and 3. A country's rapid and blitz rankings, which walked the world list
--    until it had found enough players from that country.
--
-- In a scratch copy with 400k synthetic players the counts went from 65k-110k
-- to 0.3k-1.6k pages and a country list from 14.6k to 124.
--
-- An interrupted build leaves an INVALID index that IF NOT EXISTS then skips.
-- The check below fails in that case: drop the named index (DROP INDEX
-- CONCURRENTLY) and re-run. Undo: the same, for all three.
\set ON_ERROR_STOP on
set statement_timeout = 0;
-- A concurrent build waits for older transactions but blocks no reads or
-- writes meanwhile. Timing out would only leave an invalid index behind.
set lock_timeout = 0;

create index concurrently if not exists chess_players_ranking_counts_idx
  on public.chess_players (sex, birthday)
  include (fideid, rating, rapid_rating, blitz_rating, flag, title, w_title)
  where rating > 0 or rapid_rating > 0 or blitz_rating > 0;

create index concurrently if not exists chess_players_country_rapid_idx
  on public.chess_players (country, rapid_rating desc)
  where rapid_rating > 0;

create index concurrently if not exists chess_players_country_blitz_idx
  on public.chess_players (country, blitz_rating desc)
  where blitz_rating > 0;

do $$
declare bad text;
begin
  select string_agg(indexrelid::regclass::text, ', ') into bad from pg_index
  where indrelid = 'public.chess_players'::regclass and not (indisvalid and indisready);
  if bad is not null then raise exception 'invalid index: %', bad; end if;
end $$;

-- truncate false: never take the exclusive lock that trimming the file needs.
vacuum (analyze, truncate false) public.chess_players;
