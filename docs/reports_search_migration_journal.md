# Reports search migration journal (Trello #1535)

Contract: [reports_search_contract.md](reports_search_contract.md).

## 2026-12-21 — Phase 2 go (Berkay, via hub)

Decisions recorded: every open question in contract §10 uses the defaults:
1. Triggers on `games`, `tours` and `group_broadcasts`: approved.
2. Time-control basis: event label (`group_broadcasts.time_control` through
   the tour, what the card shows).
3. Missed Chance stored scramble flag: approved; the analysis Worker change is
   routed by the hub, clients keep their fallback until it lands.
4. `½-½` counts as a draw; the 441 legacy-draw reports stay under All only
   until the classification writer is widened (separate change).
5. Date filter on the listed day: yes.
6. Rating basis: average with the 1800 fallback.
7. Hub defaults 1–5 as in the contract.

### Pre-apply checks
- Scratch PostgreSQL 16 test (`supabase/tests/report_search.sql`) passed on
  the exact committed migration.
- Rollback ready: `supabase/manual/20261221120000_report_search_rollback.sql`.

### Apply log
- **2026-12-21 15:46 UTC** — `20261221120000_report_search.sql` applied to prod
  (`oelbsuggrzyqwzmvidju`) via `supabase db query --linked -f`, 3.4 s.
  Verified: `report_search` table, 2 RPCs, 5 triggers, cron job
  `report-search-dirty-tours` present; 0 rows.
- **15:50–16:00 UTC** — Backfill run in autocommit batches (4,000 ids per
  `report_search_refresh` call, 20 batches; the Management API cuts requests
  at ~100 s, so the psql loop was split into batch calls). 81,934 candidate
  ids (81,492 indexed-status reports + 442 legacy-draw reports; mirror copies
  are rejected by `report_search_row` as designed).
- **16:00 UTC** — `analyze public.report_search`; 81,922 rows.
- **Drift check** (read-only, chunked by `ctid` to stay under the API limit):
  - missing: 0 (indexed statuses and all four legacy-draw heap chunks);
  - extra: 0;
  - stale values (`report_search_row(g)` vs stored row, all 4,200 pages):
    0.
- **REST probe** (anon): `POST /rest/v1/rpc/search_report_games`
  `{"p_query":"carlsen","p_limit":2}` → 200, 2 rows, contract order.
- Rollback: `supabase/manual/20261221120000_report_search_rollback.sql`
  (not run).

## 2026-12-21 — Phase 2 mobile client and verification matrix

### Mobile (chessever-frontend)
- `ReportsQuery` (`lib/screens/for_you/discovery/models/reports_query.dart`)
  maps every contract filter and the raw-string keyset cursor to
  `search_report_games` / `count_report_games` parameters. Report types are
  multi-select; all three time controls selected sends null (off); colour and
  player-relative result require a player; rating and date bounds are ordered
  before sending.
- `DiscoveryRepository.fetchReportGamesPage` calls the RPC with the existing
  `GamesTourModel` columns + `tours`/`group_broadcasts` embeds (never
  `order=`), preserves the raw `last_move_time` string as the cursor, keeps
  `hasSavedGameReport` as a skip-and-continue assertion, applies the Missed
  Chance scramble rule per selected tag, and falls back to the legacy table
  read only for All / one type / one UTC day when the RPC is missing
  (`PGRST202` / `42883`); other queries show "Search isn't available right
  now" instead of searching loaded pages.
- Reports screen: debounced server search (300 ms; the search field's
  `onQuery`), multi-select report type chips, a filter dialog (player picker
  by name/FIDE id, colour, player result, absolute result, time control, ECO
  with browse + ranges + `?`, rating average/max range, federations, titles,
  event picker resolving all tours of an event, inclusive UTC date range),
  active-filter row with Clear all, filter badge count, and the same
  glass/choice-chip components as the tournament/Library filter dialog.
- Undated reports parse `game_day`/`date_start` as UTC days for display
  grouping; the cursor remains the raw `last_move_time`.
- Version: 40.8.1+4187. Dart tests added for the query/cursor mapping
  (`test/reports_query_test.dart`), RPC mapping/fallback/stalled-request
  (`test/discovery_repository_test.dart`), and filter dialog/multi-select
  UI (`test/reports_search_test.dart`).

### Verification matrix on prod (read-only)
Script: `scripts/reports_search_matrix.py`.

- Ground truth is derived only from `games` / `tours` / `group_broadcasts`
  (never `report_search` or `report_search_row`): a read-only snapshot built
  in 12 hash chunks in `REPEATABLE READ` transactions (81,945 rows), then
  hand-written SQL predicates in SQLite. RPC pages are fetched from prod
  page by page with `p_limit` 30 and 7 plus `count_report_games`.
- **340 cases, 0 failures**:
  - 78 singles (Q, each report type, player, colour, player result, result,
    time control, ECO code/family/letter/range/`?`, rating min/max/both on
    both bases and unrated fallback, federation, title, event, dates);
  - 198 pairs: every pair of the 12 filter dimensions × (no search, common
    word `carlsen`, rare word `kessler`);
  - 53 higher-order combinations (3–6 dimensions, mandatory cases plus a
    seeded sample, with and without search);
  - 11 edge cases (150-game timestamp tie across page boundary, undated
    rows, mirror copies, stale classifications, classification result ≠
    status, null ECO/rating, Keßler/Hellebø/Bård/Türkiye, Müller/Mueller,
    Cyrillic event names, Lastname/Firstname order, multi-spelling FIDE id).
- For every case the full ordered id list at both limits was identical to
  ground truth, with zero missing, zero extra, zero duplicates, and
  `count_report_games` equal to the ground-truth count (537,595 rows checked
  across cases). 192 cases carried search text.
- Live-data note: during the matrix run the Open de Vandoeuvre 2026 event's
  `time_control` was edited twice by the data hub (rapid → standard → rapid →
  standard). The affected 43 report rows in the ground-truth snapshot were
  refreshed to the event's final state and the 10 time-control cases were
  re-walked; all 340 then matched.
