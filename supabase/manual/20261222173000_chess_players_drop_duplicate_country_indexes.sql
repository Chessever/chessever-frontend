-- NOT APPLIED. Approved by the owner on 2026-12-22; run it last.
--
-- Run by hand with psql over a session connection, NOT inside a transaction.
-- Drops two exact duplicates (63 MB and 51 MB). Each has a twin with the same
-- definition that serves the queries:
--   chess_players_country_idx        = idx_chess_players_country
--   idx_chess_players_country_rating = chess_players_country_rating_idx
-- Neither was read between 2026-12-16 and 2026-12-22, December's import
-- included. The check stops the file if that changed or a twin is missing.
-- If only the first index is gone, the check refuses a re-run: confirm that
-- chess_players_country_rating_idx is valid, then run the last line by hand.
-- Undo:
--   create index concurrently chess_players_country_idx on public.chess_players (country);
--   create index concurrently idx_chess_players_country_rating on public.chess_players (country, rating desc);
\set ON_ERROR_STOP on
set statement_timeout = 0;
set lock_timeout = 0;

do $$
declare pair text[];
begin
  foreach pair slice 1 in array array[
    ['chess_players_country_idx', 'idx_chess_players_country'],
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

drop index concurrently public.chess_players_country_idx;
drop index concurrently public.idx_chess_players_country_rating;
