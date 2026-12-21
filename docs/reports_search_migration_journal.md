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
