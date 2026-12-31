-- NOT APPLIED. Run by hand with psql over a session connection (NOT inside a
-- transaction, NOT via `supabase db push`):
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/manual/20261231123500_current_events_plan_concurrently.sql
--
-- group_broadcasts_current reads all of group_broadcasts (975 pages) twice each
-- time, to find one event with a match schedule and about 30 without an end
-- date. The view itself does not change, so every app gets the same rows.
--
-- 1. The planner guesses that 60 tours have a match schedule; it is one. The
--    statistics tell it, and it looks that one event up by its key.
-- 2. The open-ended branch asks "no end date, or an end date after X". The
--    second half has an index, the first had none. This one has about 30 rows.
--
-- On a scratch copy of the event list the view went from 6.9 to 2.9 ms with the
-- same rows. Production takes about 15 ms today.
--
-- Rollback: supabase/rollbacks/20261231123500_current_events_plan_rollback.sql
\set ON_ERROR_STOP on
set statement_timeout = 0;
-- The build only waits for older transactions; nobody waits for it.
set lock_timeout = 0;

create index concurrently if not exists idx_group_broadcasts_no_end
  on public.group_broadcasts (date_start) where date_end is null;

do $$ begin
  if not (select indisvalid and indisready from pg_index
          where indexrelid = 'public.idx_group_broadcasts_no_end'::regclass) then
    raise exception 'idx_group_broadcasts_no_end is invalid';
  end if;
end $$;

-- Neither statement blocks reads or writes.
set lock_timeout = '1s';
create statistics if not exists public.tours_match_schedule_stats
  on (jsonb_typeof(info->'matchSchedule')) from public.tours;
analyze public.tours;
analyze public.group_broadcasts;
