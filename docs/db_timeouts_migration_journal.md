# Database timeout fixes: run order and journal

Files: PR #472. The owner approved every step on 2026-12-22, for a quiet hour
after Titled Tuesday. Applied on 2026-12-24;
the log at the bottom has the results.

## Setup

- **Run session:** psql from the repo root over the session pooler (port 5432),
  then `set role postgres;`. One step at a time. Never `supabase db push`.
- **Watch session:** a second, read-only connection, because the first is busy
  during a build. Run query W every 10 s or so during a step, and once between
  steps.
- **Worker lease:** steps 6 and 7 only at :22-:32 or :52-:02, and only when
  `select token from public.player_streak_maintenance;` is null right before.
  The Worker starts at :07 and :37, usually takes about a minute and may take 13.
- **FIDE import:** none is running if `n_tup_upd` in W stays the same for 30 s.

```sql
-- W
select now(),
  (select count(*) from pg_stat_activity where state = 'active' and backend_type = 'client backend'
     and pid <> pg_backend_pid() and query !~ 'heartbeat') as active,
  (select count(*) from pg_stat_activity where wait_event_type = 'Lock') as lock_waits,
  (select max(now() - query_start) from pg_stat_activity
     where wait_event_type = 'Lock' and cardinality(pg_blocking_pids(pid)) > 0) as longest_lock_wait,
  (select max(now() - xact_start) from pg_stat_activity
     where backend_type = 'client backend' and query !~ 'heartbeat') as oldest_transaction,
  (select n_tup_upd from pg_stat_user_tables where relid = 'public.chess_players'::regclass) as n_tup_upd,
  (select string_agg(phase || ' ' || blocks_done || '/' || blocks_total, ', ') from pg_stat_progress_create_index) as build,
  (select string_agg(phase || ' ' || heap_blks_scanned || '/' || heap_blks_total, ', ') from pg_stat_progress_vacuum) as vacuum;
```

**Start a step only if** W shows no lock waits, no transaction older than 60 s
and at most 20 active queries (2-8 on 2026-12-22 at 12:53Z).

**Stop if** a query waits on our lock for more than 5 s, active queries stay
above 25 for a minute, more than 5 user statements time out within 5 minutes, or
a check fails. Timeouts are counted in the Postgres logs: message `canceling
statement due to statement timeout`, user `authenticator`. The logs lag, so look
between steps. Finished steps stay; each one stands alone.

## Steps

Times are estimates.

| # | Step | Expected | Check | Stop if | Undo |
|---|---|---|---|---|---|
| 0 | Compare the function md5s below; `select count(*) from pg_index where not indisvalid;`; W three times | 1 min | md5s match, 0 invalid | anything differs | - |
| 1 | Moved out: player search is #476 alone, with its own rehearsal and go. Skip this row | - | - | - | - |
| 2 | Counts index | 1-3 min | query I | over 10 min | `drop index concurrently` |
| 3 | Country rapid index | about 1 min | query I | over 5 min | same |
| 4 | Country blitz index | about 1 min | query I | over 5 min | same |
| 5 | `vacuum (analyze, truncate false)` | 1-3 min | query V: over 95% all-visible, and an index-only scan; searches as before (below) | over 10 min; cancelling is safe | - |
| 6 | `\i supabase/manual/20261222170000_streaks_reconcile_rehearsal.sql` (rolls back) | 3-6 s | under 15 s, a result with a `slot`, counts not all zero | 15 s or more, any error or a skipped run | `rollback;` if an error left the transaction open |
| 7 | Streaks, with wrapper M (`20261222170000`, `streaks_reconcile_rotation`) | under 1 s | query S after the Worker's next run | two runs in a row without a `slot` | wrapper U |
| 8 | `\i supabase/manual/20261222173000_chess_players_drop_duplicate_country_indexes.sql` | seconds each | both twins valid; `explain` of a country list uses an index | the file's own check refuses | the two `create index concurrently` lines in the file |
| 9 | Repeated vacuum, with wrapper M (`20261222174000`, `chess_players_vacuum_job`), only if step 5 took under 60 s | under 1 s | query J, then the proof run below | step 5 took 60 s or more: leave it out and report | wrapper U |

Steps 2-5 share `supabase/manual/20261222172000_chess_players_ranking_indexes_concurrently.sql`.
Do not `\i` it: paste its two `set` lines, then one statement per step.

Function md5s (`md5(prosrc)`): `streaks_reconcile_recent`
3f2c4f9c6d641273c8f55cff2219dc66 before and 3ef64d3cfdf6cbd4b70159a6ba710172
after.

```sql
-- M: apply a migration and record it in one transaction, as one statement, like
-- the other migrations of 2026-12-22. First replace its NOT APPLIED line with
-- the date. On an error type `rollback;`.
\set version 20261222170000
\set name streaks_reconcile_rotation
\set body `cat supabase/migrations/20261222170000_streaks_reconcile_rotation.sql`
begin;
set local lock_timeout = '2s';
set local statement_timeout = '30s';
\i supabase/migrations/20261222170000_streaks_reconcile_rotation.sql
insert into supabase_migrations.schema_migrations (version, name, statements)
values (:'version', :'name', array[:'body']);
commit;

-- U: undo it. PostgREST reloads its cache by itself after a commit with DDL.
begin;
set local lock_timeout = '2s';
\i supabase/rollbacks/20261222170000_streaks_reconcile_rotation_rollback.sql
delete from supabase_migrations.schema_migrations where version = '20261222170000';
commit;

-- I: the new index is there, valid and ready.
select indexrelid::regclass, indisvalid, indisready, pg_size_pretty(pg_relation_size(indexrelid))
from pg_index where indrelid = 'public.chess_players'::regclass order by indisvalid, 1;

-- V: visible pages, then the plan an anonymous visitor's count gets.
select round(100.0 * relallvisible / relpages) from pg_class where oid = 'public.chess_players'::regclass;
begin read only;
set local role anon;
explain select count(*) from public.chess_players
where (flag is null or flag not ilike '%i%') and fideid is not null and rating > 0 and sex = 'F';
rollback;

-- S: the Worker's last run. A failed reconcile leaves no row of its own.
select last_finished_at, last_status, last_summary->'reconcile' as reconcile,
       last_summary->'mirror'->>'complete' as mirrored, last_summary->'issues' as issues
from public.player_streak_maintenance;
```

```sql
-- J: the job as stored. Expect one active row at `25 5 2,5,12,19,26 * *`.
select jobname, schedule, command, username, active from cron.job where jobname like 'vacuum-chess-players%';
```

Proof for step 9: scheduled jobs have a 120 s limit that a psql session does not,
so let the scheduler run the same command once. Use the next :25 or :55 that is
at least two minutes away, in UTC, and remove the job in the same sitting. If it
is left behind it runs once a year.

```sql
-- P: replace 25 6 23 12 with that minute, hour, day and month.
select cron.schedule('vacuum-chess-players-proof', '25 6 23 12 *', $$vacuum (analyze, truncate false) public.chess_players$$);
-- After it: expect `succeeded`, well under 60 s.
select d.status, d.return_message, d.end_time - d.start_time as took
from cron.job_run_details d join cron.job j using (jobid)
where d.runid > (select max(runid) - 2000 from cron.job_run_details) and j.jobname = 'vacuum-chess-players-proof';
-- Keep the runid bound: the log is over 1 GB and has no index on jobid. About
-- 30 rows a minute are added, so widen it to look further back.
select cron.unschedule('vacuum-chess-players-proof');
```

The job's first own run is on 26 December at 05:25Z. Read its status the same
way that day, and again on 2 and 5 January.

Before step 7 S says `partial` with `reconcile_failed`. After it, expect a
`slot`, `true` and no `reconcile_failed`. A `skipped` result proves nothing: wait
for the next run.

Step 5 also takes a new random sample for the planner, and searches of short
words can change plan with it: the player search work found one search reading
13,000 or 2 million pages after different `ANALYZE` runs. Right before and right
after step 5, time "carlsen", "king", "li wei", "wei yi", "so we", "ma li",
"wu yi" and "li wu yi" through the API as an anonymous visitor, three calls each.
If one becomes slower than 1 s that was not before, run `analyze
public.chess_players;` once more, compare again, and report it.

Decided on 2026-12-23: if #476 is not live when this run starts, step 5 is
`vacuum (truncate false)` without `analyze`, and step 9 waits until #476 is live.
If it is live, both run as written.

## If a concurrent build fails

It leaves an INVALID index, which slows writes a little and serves no reads.
Stop, read the error, and drop that index with `drop index concurrently`. Retry
once if the cause has passed (a cancelled session, a dropped connection).
Otherwise leave it out and go on: the other steps do not need it. If the counts
index is the one missing, still run the vacuum. Never leave an invalid index
behind, and never build without `CONCURRENTLY`.

## Streaks: the first day

About 170 rows per run point at a deleted game and about 30 hold an outdated
result, on top of the last three days: roughly 8,000-10,000 rows in 24 hours.
Each can also change the running count on that player's later games.

- We found nothing that notifies a user. The only trigger on the streak tables
  recomputes that player's streak, and no database function, cron job, edge
  function, data hub job, website or Worker code turns a streak change into a
  push, post or Inbox message. Automations outside those repos were not checked.
- The sync stays small. The Worker already copies changed rows to gamebase each
  run in pages of 500, up to 20,000 rows per table and run, with a checkpoint.
  Gamebase only upserts them.
- To watch: `player_streak_run` should show 48 slots after a day. A failed or
  skipped run leaves its slot for the next day.

## Log

- **2026-12-23 10:27:5xZ to 10:29:2xZ**: step 1 applied and undone after about 90
  seconds. On its own it slowed searches of two short words: "ma li" and "wu yi"
  went from about 0.4 s to 2-4 s for an anonymous visitor. It is dropped: #476 now
  solves search on its own and leaves the function security invoker.
- #476 was not applied. In a rolled-back run "wu yi" lost an unrated player whose
  name starts with those words: 61 unrated players tie for the last 50 places of
  the 75-name shortlist, and #476 breaks the tie by FIDE ID. Preferring names
  that start with the query in that one `order by` keeps the player.
- After the undo the function, its grants and seven anonymous searches were back
  to the baseline, and the history row was gone. Nothing timed out because of it.
- **2026-12-23 12:55Z to 12:59Z**: #476 at b31dc199 rehearsed, every batch rolled
  back, 57 searches as an anonymous visitor. No search got more than 29 ms slower,
  the slowest took 0.19 s instead of up to 4.4 s, and "wu yi" was identical. Four
  searches return other ratings, all through the shortlist cut; "Tran Minh"
  changes most, with 18 of 25 players replaced. The live function was unchanged
  afterwards and nothing was recorded.
- **2026-12-23 18:17Z**: #476 at c451e148 rehearsed in part and withdrawn: "wu yi"
  lost the unrated player it shows today.
- **2026-12-23 20:38Z to 20:53Z**: #476 at 69e8171a rehearsed in full, rolled
  back: 91 searches at 12, 25 and 40 results. The answers pass. One search misses
  the 100 ms rule: "ma mo" at 12 results, 83 to 195 ms. No search takes over
  0.22 s, where 63 of 273 take over 0.5 s today. Not applied; the live function
  is unchanged.
- **2026-12-23 21:39Z to 22:10Z**: #476 at 12b75b7f rehearsed in full, rolled
  back, and passes: 91 searches at 12, 25 and 40 results, every answer identical
  to 69e8171a. "ma mo" at 12 is now 87 to 118 ms, the largest slowdown is 88 ms
  ("anton" at 40) and no search takes over 0.17 s. Not applied; waiting for the
  owner's yes.
- **2026-12-24 00:05Z**: #476 applied (search md5 b1ecbdc1...) and merged. 129
  real searches until 05:55Z, no failure, slowest 0.98 s.
- **2026-12-24 05:57Z to 06:55Z**: rows 2-9, in order. Home and the live list
  stayed normal between all rows, and no one waited on our locks.
  - Rows 2-4: 45 s, 31 s and 16 s; 45 MB, 4.9 MB and 3.7 MB; all valid.
  - Row 5: 26 s, 100% all-visible. The world counts went from 0.7-2.3 s to
    0.2-0.5 s; 108 searches returned the same as before it.
  - Row 6: 5.1 s for a full run. Row 7 applied at 06:23Z. The Worker's run at
    06:37Z completed in 3.7 s, the first since 2026-10-03: slot 13, 111 rows
    updated, 91 moved to a surviving copy, 97 withdrawn, synced in 3 pages.
  - Row 8, in part: only idx_chess_players_country_rating was dropped. Its
    condition no longer held for chess_players_country_idx, which had 10 reads,
    so that one stays.
  - Row 9: scheduled. The one-off proof ran at 06:55Z in 3.6 s and was removed.
    The job's first own run is on 26 December at 05:25Z.
  - 05:57Z to 06:57Z: no ranking count timed out (6 and 5 in the same hour of the
    two days before); Home, live list and search had no errors.
