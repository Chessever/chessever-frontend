# Database timeout fixes: run order and journal

Files: PR #472. Owner approval: 2026-12-22, all five steps, at a quiet hour
after Titled Tuesday. Nothing is applied until the log at the bottom says so.

## Rules for the run

- One psql session (session pooler, port 5432, `set role postgres`), one step at
  a time. Never `supabase db push`.
- Before the first step and between steps, wait until all of this is true: no
  FIDE import, no lock waits, no transaction older than 60 s, and no more than
  20 active client queries (2-8 on 2026-12-22 at 12:53Z).
- Stop at once if: anything waits on our lock for more than 5 s, active queries
  stay above 25 for a minute, more than 5 user queries time out within 5
  minutes, or a check does not give the expected result. Finished steps stay;
  each one stands alone.
- Keep the streaks steps between :12 and :32 or between :42 and :02. The Worker
  runs at :07 and :37.

## Steps

Times are estimates, except where measured.

| # | Step | Expected | Check | Stop if | Undo |
|---|---|---|---|---|---|
| 0 | Compare the live functions with the md5s below, no invalid index, baseline | 1 min | all match | anything differs | - |
| 1 | `migrations/20261222171000_player_search_uses_name_index.sql`, recorded in the same transaction | under 1 s | `prosecdef` is true; an anon call returns rows; a 4-letter search returns in under 1 s | lock not granted in 2 s, or an API error | its rollback file, and delete its history row |
| 2 | `manual/20261222172000_...`: counts index | 1-3 min | valid and ready | over 10 min | drop it concurrently |
| 3 | same file: country rapid index | about 1 min | same | over 5 min | same |
| 4 | same file: country blitz index | about 1 min | same | over 5 min | same |
| 5 | same file: `vacuum (analyze, truncate false)` | 1-3 min | over 95% of pages all-visible; `EXPLAIN` as anon shows an index-only scan for the counts | over 10 min; cancelling is safe | none needed |
| 6 | `manual/20261222170000_streaks_reconcile_rehearsal.sql` (rolled back) | 3-6 s | under 15 s, no error | 15 s or more, or any error | rolls itself back |
| 7 | `migrations/20261222170000_streaks_reconcile_rotation.sql`, recorded in the same transaction | under 1 s | the Worker's next run writes a `reconcile_recent` row with a `slot`, and the mirror completes | that run fails twice in a row | its rollback file, and delete its history row |
| 8 | `manual/20261222173000_...`: drop two duplicate indexes | seconds each | their twins are still valid; country lists still use an index | the file's own check refuses | the two `create index concurrently` lines in the file |

Function md5s (`md5(prosrc)`): `streaks_reconcile_recent`
3f2c4f9c6d641273c8f55cff2219dc66 before and 3ef64d3cfdf6cbd4b70159a6ba710172
after; `search_chess_players` 6a81a6495a57ef4a7adb701a69fcd5a2 (body unchanged).

History rows: like 2026-12-22's other migrations, one row in
`supabase_migrations.schema_migrations` with the version, the name and the whole
file as a single statement. Files in `manual/` get no row.

## If a concurrent build fails

It leaves an INVALID index, which slows writes a little and serves no reads.
Stop, read the error, and drop that index with `drop index concurrently`. Retry
once if the cause has passed (a cancelled session, a dropped connection).
Otherwise leave it out and go on: the other indexes and steps do not need it. If
the counts index is the one missing, still run the vacuum. Never leave an
invalid index behind, and never build without `CONCURRENTLY`.

## Streaks: the first day

About 170 rows per run point at a deleted game and about 30 hold an outdated
result, on top of the last three days: roughly 8,000-10,000 rows in 24 hours.

- No user is notified. The only trigger on the streak tables recomputes that
  player's streak; no function, cron job, edge function or data hub job turns
  streak changes into a push, post or Inbox message.
- The sync stays small. The Worker already copies changed rows to gamebase each
  run in pages of 500, up to 20,000 rows per table and run, with a checkpoint.
  Gamebase only upserts them; it sends nothing either.
- To watch: `player_streak_run` should show all 48 slots after a day.

## Log

