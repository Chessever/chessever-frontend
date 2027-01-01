-- Rollback for manual/20270101203000. Not inside a transaction.
drop index concurrently if exists public.positions_fen_prefix_idx;
