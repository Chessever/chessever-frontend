-- Rollback for manual/20261231123500. Not inside a transaction.
drop index concurrently if exists public.idx_group_broadcasts_no_end;
set lock_timeout = '1s';
drop statistics if exists public.tours_match_schedule_stats;
