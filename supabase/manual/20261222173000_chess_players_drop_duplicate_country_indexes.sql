-- Applied to production on 2026-12-24.
--
-- Run by hand with psql over a session connection, NOT inside a transaction.
-- Drops one exact duplicate (51 MB): idx_chess_players_country_rating has the
-- same definition as chess_players_country_rating_idx, which serves the queries,
-- and was not read between 2026-12-16 and the drop.
--
-- A second duplicate stays: chess_players_country_idx = idx_chess_players_country.
-- It was unread on 2026-12-22 but had 10 reads by 2026-12-24 06:08Z, probably
-- because it is 55 pages smaller than its twin, so PostgreSQL may pick either.
-- The check stops the file if the index has been used or its twin is missing.
-- Undo:
--   create index concurrently idx_chess_players_country_rating on public.chess_players (country, rating desc);
\set ON_ERROR_STOP on
set statement_timeout = 0;
set lock_timeout = 0;

do $$
declare pair text[];
begin
  foreach pair slice 1 in array array[
    ['idx_chess_players_country_rating', 'chess_players_country_rating_idx']]
  loop
    if (select idx_scan from pg_stat_user_indexes where schemaname = 'public' and indexrelname = pair[1]) is distinct from 0 then
      raise exception '% is missing or has been used', pair[1]; end if;
    if not exists (
      select 1 from pg_index d join pg_index t on t.indrelid = d.indrelid
        and (t.indkey::text, t.indoption::text, t.indclass::text, t.indcollation::text) = (d.indkey::text, d.indoption::text, d.indclass::text, d.indcollation::text)
      where d.indexrelid = to_regclass('public.' || pair[1]) and t.indexrelid = to_regclass('public.' || pair[2])
        and t.indisvalid and t.indisready and t.indisunique = d.indisunique and t.indpred is null and d.indpred is null and t.indexprs is null and d.indexprs is null
        and not exists (select 1 from pg_constraint c where c.conindid = d.indexrelid)) then
      raise exception '% has no valid twin %', pair[1], pair[2]; end if;
  end loop;
end $$;

drop index concurrently public.idx_chess_players_country_rating;
