-- NOT APPLIED. Run by hand with psql over a session connection (NOT inside a
-- transaction, NOT via `supabase db push`):
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/manual/20261231123000_positions_fen_prefix_index_concurrently.sql
--
-- The website's server evaluation and the watch app look a position up with
-- fen LIKE '<board side castling> %'. positions_fen_key is sorted by language
-- rules and cannot serve LIKE, so each lookup reads the whole table: 6,761
-- pages, about 310 ms, 2,095 times in 15 hours on 2026-12-31. With this index
-- it is 3-4 pages. No reader changes.
--
-- Cost: about 35 MB, and one more index entry for each new position (about
-- 2,000 a day). A concurrent build blocks no reads or writes.
--
-- An interrupted build leaves an INVALID index that IF NOT EXISTS then skips.
-- The check fails in that case: run the rollback, then this file again.
-- Rollback: supabase/rollbacks/20261231123000_positions_fen_prefix_index_rollback.sql
\set ON_ERROR_STOP on
set statement_timeout = 0;
-- The build only waits for older transactions; nobody waits for it.
set lock_timeout = 0;

create index concurrently if not exists positions_fen_prefix_idx
  on public.positions (fen text_pattern_ops);

do $$ begin
  if not (select indisvalid and indisready from pg_index
          where indexrelid = 'public.positions_fen_prefix_idx'::regclass) then
    raise exception 'positions_fen_prefix_idx is invalid';
  end if;
end $$;
