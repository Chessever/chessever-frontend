-- Rollback for manual/20261231123000. Not inside a transaction.
drop index concurrently if exists public.positions_fen_prefix_idx;
