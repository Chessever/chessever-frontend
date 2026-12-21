# Repertoire: account sync and games by position

## Sync on the account

Saved openings, positions, the star and feed filters are per account in
`public.repertoire_entries` and `public.repertoire_settings` (migration
`20261211120000_repertoire_sync.sql`), shared with desktop and
app.chessever.com. Contract: `../_hubs/chessever/contracts/repertoire-sync-contract.md`.

- Last write wins per row by the client's `updated_at`. Triggers skip an
  update that is not newer (a tie keeps the stored row) and clamp clocks more
  than 5 minutes ahead. Removal is a tombstone (`deleted_at`); clients have no
  delete grant.
- The push subscription is derived: `repertoire_sync_alerts` rebuilds
  `repertoire_alerts` from live rows after every change once the account has a
  settings row. A synced account never calls `set_repertoire_alerts`.
- The first sync of an account on a device never removes anything; guest
  scopes (`my_repertoire_guest_scopes_v1`) are adopted by the first account.

## Games by position

A saved position or named line matches a game whose mainline passes through
it; a family (ECO range) matches by codes. A position key is the first four
FEN fields, with the en passant square only when a capture is legal.

Sources:

- Cloud, live and last 90 days: `public.game_position_index`, one row per
  `games` row, written by the edge function `index-game-positions`. Settled
  games keep keys in `position_keys` (GIN), live games in `live_keys` (no
  index, so moves are HOT updates). Three pg_cron jobs kick it through
  `kick_index_game_positions` only when there is work.
- Gamebase history: `GET /api/game-position/fen/games`, optionally with
  `onDate` / `dateFrom` / `dateTo`. Builds 39.31.7 to 39.34.1 require
  `status: 'success'`, `metadata.onDate` equal to the day sent,
  `metadata.pageNumber` and boolean `metadata.hasMore`. Never change those.

Rules:

- The app reads `repertoire_games` and `repertoire_newest_day` through
  `_applyCurrentSmartEventPredicates`. Every column a request filters or
  orders on must also be in its `select=`, or PostgREST answers 42703.
- No build may be worse than 39.34.1. When the server rejects the reads
  (`repertoireRpcRejected`), the feed falls back to ECO codes and retries
  after ten minutes. The off switch (header of migration `20261208120200`) is
  replacing both bodies with one that raises 42883. Never `REVOKE`, because
  42501 shows as an error.
- Keys must match across dartchess (`repertoirePositionKey`), chessops
  (`positions.ts`) and chess.js (gamebase). `fixtures/dartchess_keys.json`
  pins the first two. When keys change, raise `INDEX_VERSION` in
  `positions.ts` and `game_position_index_version()` together in a new
  migration.
- A function that reads `games` by its arguments is never `language sql`: it
  is planned without the argument values and can scan a third of `games`. Use
  plpgsql with `set plan_cache_mode = force_custom_plan`, or `EXECUTE ...
  USING`. Put sub-select values in a variable first, and join each day as an
  equality on the GIN index.
- Never hold a pg_net request open: one slow answer delays every push. The
  function answers 202 and works in `EdgeRuntime.waitUntil`; the kick's
  timeout is 5 s.
- Nothing on `public.games` changes (no column, index, trigger or FK), and
  nothing is deleted; a deleted game's row becomes an `orphan`.
- Pause the indexer with `select cron.alter_job(jobid, active := false) from
  cron.job where jobname like 'index-game-positions-%';`. After more than two
  days paused, post `{"mode":"sweep","floorDays":30}` once.
- Gamebase day windows rely on 21 partial date indexes on `game_position` and
  the trigger `game_position_date_sync` (`sql/repertoire-position-window-indexes.sql`
  in gamebase). Do not drop either. Kill switches:
  `EXPLORER_GAMES_WINDOW_DATE_INDEX=false`, `EXPLORER_GAMES_WINDOW_WALK=false`.
  A gamebase deploy answers 503 for about a minute.

Tests:

```bash
deno test --allow-read --allow-env --allow-net=registry.npmjs.org supabase/functions/index-game-positions/
flutter test --no-pub test/repertoire_*_test.dart test/my_repertoire_flow_test.dart test/smart_event_loading_test.dart
```

`supabase/tests/game_position_index.sql` runs in a scratch PostgreSQL only.
