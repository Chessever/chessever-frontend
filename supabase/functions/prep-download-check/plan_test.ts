/**
 * Run: deno test --allow-read supabase/functions/prep-download-check/plan_test.ts
 */
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  DOWNLOAD_TIMEOUT_MS,
  pendingDownloadFromRow,
  planDownloadPoll,
  type PendingDownload,
  type PollResult,
} from "./plan.ts";

const NOW = Date.parse("2026-12-09T12:00:00Z");

function row(overrides: Partial<PendingDownload> = {}): PendingDownload {
  return {
    id: "d1",
    source: "lichess",
    username: "DrNykterstein",
    timeControls: ["blitz", "rapid"],
    dateFromMs: null,
    untilMs: null,
    preparedGames: 40,
    expectedGames: 100,
    attempts: 3,
    requestedAtMs: NOW - 60_000,
    ...overrides,
  };
}

function poll(overrides: Partial<PollResult> = {}): PollResult {
  return { status: 0, gameCount: null, progress: null, ...overrides };
}

Deno.test("202 touches with the server's counts", () => {
  assertEquals(
    planDownloadPoll(
      row(),
      poll({
        status: 202,
        progress: { preparedGames: 55, expectedGames: 100 },
      }),
      NOW,
    ),
    {
      kind: "touch",
      preparedGames: 55,
      expectedGames: 100,
      monthsDone: null,
      monthsTotal: null,
    },
  );
  // A queued job reports no counts yet: touch keeps the last ones.
  assertEquals(
    planDownloadPoll(row(), poll({ status: 202 }), NOW),
    {
      kind: "touch",
      preparedGames: null,
      expectedGames: null,
      monthsDone: null,
      monthsTotal: null,
    },
  );
});

Deno.test("200 is ready, with the header count when it came", () => {
  assertEquals(
    planDownloadPoll(row(), poll({ status: 200, gameCount: 120 }), NOW),
    { kind: "ready", gameCount: 120 },
  );
  assertEquals(
    planDownloadPoll(row(), poll({ status: 200 }), NOW),
    { kind: "ready", gameCount: null },
  );
});

Deno.test("terminal preparation failures fail with their reason", () => {
  assertEquals(
    planDownloadPoll(row(), poll({ status: 404 }), NOW),
    { kind: "failed", errorCode: "not_found" },
  );
  assertEquals(
    planDownloadPoll(row(), poll({ status: 413 }), NOW),
    { kind: "failed", errorCode: "too_large" },
  );
});

Deno.test("rate limits and server errors wait for the next run", () => {
  for (const status of [0, 429, 500, 502, 503]) {
    assertEquals(planDownloadPoll(row(), poll({ status }), NOW), {
      kind: "later",
    });
  }
});

Deno.test("a week-old download times out whatever the poll says", () => {
  const stale = row({ requestedAtMs: NOW - DOWNLOAD_TIMEOUT_MS - 1 });
  assertEquals(
    planDownloadPoll(stale, poll({ status: 202 }), NOW),
    { kind: "failed", errorCode: "timeout" },
  );
  assertEquals(
    planDownloadPoll(stale, poll({ status: 200, gameCount: 5 }), NOW),
    { kind: "failed", errorCode: "timeout" },
  );
});

Deno.test("rows are read defensively", () => {
  assertEquals(
    pendingDownloadFromRow({
      id: "d1",
      source: "chesscom",
      username: "Hikaru",
      time_controls: ["blitz", 3, null],
      date_from_ms: "1700000000000",
      until_ms: null,
      prepared_games: 12,
      expected_games: null,
      attempts: 2,
      requested_at: "2026-12-09T11:00:00.000Z",
    }),
    {
      id: "d1",
      source: "chesscom",
      username: "Hikaru",
      timeControls: ["blitz"],
      dateFromMs: 1700000000000,
      untilMs: null,
      preparedGames: 12,
      expectedGames: null,
      attempts: 2,
      requestedAtMs: Date.parse("2026-12-09T11:00:00.000Z"),
    },
  );
  assertEquals(pendingDownloadFromRow({}), null);
  assertEquals(
    pendingDownloadFromRow({ id: "d1", source: "chessever", username: "x" }),
    null,
  );
  assertEquals(pendingDownloadFromRow(null), null);
});

Deno.test("202 keeps the months read when the server reports a sound pair", () => {
  const row = pendingDownloadFromRow({
    id: "r",
    source: "chesscom",
    username: "hikaru",
    requested_at: new Date(1000).toISOString(),
  })!;
  const touch = planDownloadPoll(row, {
    status: 202,
    gameCount: null,
    progress: { preparedGames: 40, expectedGames: null, monthsDone: 14, monthsTotal: 24 },
  }, 2000);
  assertEquals(touch, {
    kind: "touch",
    preparedGames: 40,
    expectedGames: null,
    monthsDone: 14,
    monthsTotal: 24,
  });
  // Done past total is no pair worth storing.
  assertEquals(
    planDownloadPoll(row, {
      status: 202,
      gameCount: null,
      progress: { preparedGames: 40, expectedGames: null, monthsDone: 30, monthsTotal: 24 },
    }, 2000),
    {
      kind: "touch",
      preparedGames: 40,
      expectedGames: null,
      monthsDone: null,
      monthsTotal: null,
    },
  );
});
