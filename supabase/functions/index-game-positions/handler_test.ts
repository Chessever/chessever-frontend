// Run: deno test --allow-read --allow-env --allow-net=registry.npmjs.org supabase/functions/index-game-positions/
import {
  assert,
  assertEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  CLAIM_TTL_SECONDS,
  createHandler,
  HEARTBEAT_INTERVAL_MS,
  type HandlerDeps,
  worthLogging,
} from "./handler.ts";
import {
  createWorkerTally,
  type IndexerDb,
  type Mode,
  type RunOptions,
  type RunResult,
  runIndexer,
} from "./indexer.ts";
import type { PendingGame } from "./positions.ts";

const TOKEN = "stream-token-for-the-test";

function deferred<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>((done) => (resolve = done));
  return { promise, resolve };
}

function request(body: unknown, token: string | null = TOKEN, method = "POST"): Request {
  const headers = new Headers({ "Content-Type": "application/json" });
  if (token !== null) headers.set("x-stream-token", token);
  return new Request("http://localhost/index-game-positions", {
    method,
    headers,
    body: method === "POST" && body !== undefined ? JSON.stringify(body) : undefined,
  });
}

function emptyResult(mode: Mode, overrides: Partial<RunResult> = {}): RunResult {
  return {
    mode,
    dryRun: false,
    indexVersion: 1,
    passes: 1,
    games: 0,
    written: 0,
    declined: 0,
    failed: 0,
    ok: 0,
    partial: 0,
    unparsed: 0,
    orphan: 0,
    live: 0,
    plies: 0,
    more: false,
    stoppedBy: "idle",
    readMs: 0,
    parseMs: 0,
    writeMs: 0,
    elapsedMs: 0,
    errors: [],
    ...overrides,
  };
}

interface Harness extends HandlerDeps {
  claims: Array<{ mode: Mode; runId: string; ttl: number }>;
  releases: Array<{ mode: Mode; runId: string }>;
  runs: RunOptions[];
  tasks: Promise<unknown>[];
  lines: Array<{ line: string; isError: boolean }>;
  time: number;
  holder: Map<Mode, string>;
}

/** Claims behave like game_position_index_claim on one row per mode. */
function harness(
  run: (options: RunOptions, heartbeat: () => Promise<boolean>) => Promise<RunResult>,
  overrides: Partial<HandlerDeps> = {},
): Harness {
  let ids = 0;
  const h: Harness = {
    claims: [],
    releases: [],
    runs: [],
    tasks: [],
    lines: [],
    time: 0,
    holder: new Map(),
    token: () => Promise.resolve(TOKEN),
    claim(mode, runId, ttl) {
      h.claims.push({ mode, runId, ttl });
      const current = h.holder.get(mode);
      if (current && current !== runId) return Promise.resolve(false);
      h.holder.set(mode, runId);
      return Promise.resolve(true);
    },
    release(mode, runId) {
      h.releases.push({ mode, runId });
      if (h.holder.get(mode) === runId) h.holder.delete(mode);
      return Promise.resolve();
    },
    run(options, heartbeat) {
      h.runs.push(options);
      return run(options, heartbeat);
    },
    background(task) {
      h.tasks.push(task);
    },
    runId: () => `run-${++ids}`,
    now: () => h.time,
    log(line, isError = false) {
      h.lines.push({ line, isError });
    },
    ...overrides,
  };
  return h;
}

Deno.test("only a POST with the stream token runs anything", async () => {
  const h = harness(() => Promise.resolve(emptyResult("live")));
  const handler = createHandler(h);
  assertEquals((await handler(request(undefined, TOKEN, "GET"))).status, 405);
  assertEquals((await handler(request({}, null))).status, 401);
  assertEquals((await handler(request({}, "wrong"))).status, 401);
  const noToken = createHandler({ ...h, token: () => Promise.resolve(null) });
  assertEquals((await noToken(request({}))).status, 401);
  assertEquals(h.runs.length, 0);
  assertEquals(h.claims.length, 0);
});

Deno.test("the cron's call is answered 202 before the first pass ends", async () => {
  // The indexer itself, over a database whose first read has not come back.
  const read = deferred<PendingGame[]>();
  let readsStarted = 0;
  let readsEnded = 0;
  const db: IndexerDb = {
    pending: async () => {
      readsStarted++;
      const games = readsStarted === 1 ? await read.promise : [];
      readsEnded++;
      return games;
    },
    apply: (rows) => Promise.resolve({ applied: rows.length, declined: [] }),
  };
  const clock = { now: () => 0, sleep: () => Promise.resolve() };
  const h = harness((options, heartbeat) => runIndexer(db, options, clock, { beforePass: heartbeat }));
  const handler = createHandler(h);

  const response = await handler(request({ mode: "backfill" }));
  assertEquals(response.status, 202);
  assertEquals(await response.json(), { mode: "backfill", started: true, runId: "run-1" });
  // The run has started its first read, which has not ended.
  assertEquals(readsStarted, 1);
  assertEquals(readsEnded, 0);
  assertEquals(h.tasks.length, 1);
  assertEquals(h.claims, [{ mode: "backfill", runId: "run-1", ttl: CLAIM_TTL_SECONDS }]);
  assertEquals(h.releases, []);

  // A second call while it runs starts nothing.
  const again = await handler(request({ mode: "backfill" }));
  assertEquals(again.status, 202);
  assertEquals(await again.json(), { mode: "backfill", started: false, reason: "running" });
  assertEquals(h.runs.length, 1);
  assertEquals(h.tasks.length, 1);
  // Another mode is not held up.
  const sweep = await handler(request({ mode: "sweep" }));
  assertEquals((await sweep.json()).started, true);

  // The read comes back; the run ends and hands its claim back.
  read.resolve([{ game_id: "g", pgn: "1. e4 *", eco: null, game_day: "2026-12-08", source_stamp: "s" }]);
  await Promise.all(h.tasks);
  assertEquals(readsEnded >= 1, true);
  assertEquals(h.releases.map((r) => `${r.mode}:${r.runId}`).sort(), ["backfill:run-1", "sweep:run-3"]);
  assertEquals(h.holder.size, 0);
  // The run that wrote something is logged, once, without a PGN.
  const logged = h.lines.filter((l) => l.line.includes('"mode":"backfill"'));
  assertEquals(logged.length, 1);
  assert(!logged[0].line.includes("1. e4"));
  assertEquals(logged[0].isError, false);
});

Deno.test("an empty body is a live run", async () => {
  const h = harness((options) => Promise.resolve(emptyResult(options.mode)));
  const handler = createHandler(h);
  const response = await handler(new Request("http://localhost/x", {
    method: "POST",
    headers: { "x-stream-token": TOKEN },
  }));
  assertEquals(response.status, 202);
  assertEquals((await response.json()).mode, "live");
  await Promise.all(h.tasks);
  assertEquals(h.runs[0].mode, "live");
  assertEquals(h.runs[0].wait, false);
});

Deno.test("wait: true answers with the result when the run ends", async () => {
  const h = harness((options) =>
    Promise.resolve(emptyResult(options.mode, { games: 3, written: 3 }))
  );
  const handler = createHandler(h);
  const response = await handler(request({ mode: "sweep", wait: true }));
  assertEquals(response.status, 200);
  const body = await response.json();
  assertEquals(body.mode, "sweep");
  assertEquals(body.written, 3);
  assertEquals(h.tasks.length, 0);
  assertEquals(h.releases, [{ mode: "sweep", runId: "run-1" }]);

  // A failed run is a 500, and logged as an error.
  const failing = harness((options) =>
    Promise.resolve(emptyResult(options.mode, { stoppedBy: "error", errors: ["read: x"] }))
  );
  const failed = await createHandler(failing)(request({ wait: true }));
  assertEquals(failed.status, 500);
  assert(failing.lines.some((l) => l.isError));
  assertEquals(failing.releases.length, 1);

  // A run of the mode alive: 409, nothing run.
  const busy = harness((options) => Promise.resolve(emptyResult(options.mode)));
  busy.holder.set("live", "someone-else");
  const refused = await createHandler(busy)(request({ wait: true }));
  assertEquals(refused.status, 409);
  assertEquals(await refused.json(), { mode: "live", started: false, reason: "running" });
  assertEquals(busy.runs.length, 0);
});

Deno.test("a dry run answers at once with what it would write, and claims nothing", async () => {
  const h = harness((options) =>
    Promise.resolve(emptyResult(options.mode, { dryRun: true, stoppedBy: "dry_run", games: 2, sample: [] }))
  );
  const handler = createHandler(h);
  h.holder.set("backfill", "someone-else");
  const response = await handler(request({ mode: "backfill", dryRun: true }));
  assertEquals(response.status, 200);
  assertEquals((await response.json()).stoppedBy, "dry_run");
  assertEquals(h.claims, []);
  assertEquals(h.releases, []);
  assertEquals(h.runs[0].dryRun, true);
});

Deno.test("a claim that cannot be read is a 503 and runs nothing", async () => {
  const h = harness(() => Promise.resolve(emptyResult("live")), {
    claim: () => Promise.reject(new Error("PGRST202 no such function")),
  });
  const response = await createHandler(h)(request({}));
  assertEquals(response.status, 503);
  assertEquals(await response.json(), { mode: "live", started: false, reason: "claim_failed" });
  assertEquals(h.runs.length, 0);
  assert(h.lines.some((l) => l.isError && l.line.includes("PGRST202")));
});

Deno.test("the heartbeat renews the claim at most every ten seconds and reports a lost one", async () => {
  const beats: boolean[] = [];
  const h = harness(async (_options, heartbeat) => {
    beats.push(await heartbeat()); // at once: no renewal needed
    h.time += HEARTBEAT_INTERVAL_MS;
    beats.push(await heartbeat()); // renewed
    h.time += HEARTBEAT_INTERVAL_MS;
    h.holder.set("live", "a-newer-run"); // the claim expired and was taken
    beats.push(await heartbeat());
    return emptyResult("live", { stoppedBy: "claim" });
  });
  await createHandler(h)(request({}));
  await Promise.all(h.tasks);
  assertEquals(beats, [true, true, false]);
  assertEquals(h.claims.length, 3);
  assertEquals(h.claims.every((c) => c.runId === "run-1" && c.ttl === CLAIM_TTL_SECONDS), true);
  // The release of a lost claim changes nothing.
  assertEquals(h.holder.get("live"), "a-newer-run");
});

Deno.test("a worker that has served many runs still indexes and logs every call", async () => {
  // The review's reproduction: one worker, its earlier runs long past any
  // shared budget, then five calls in a row (one a minute).
  const tally = createWorkerTally();
  tally.runs = 40;
  tally.replayMs = 50_000;
  let reads = 0;
  const db: IndexerDb = {
    pending: () => {
      reads++;
      return Promise.resolve([{
        game_id: `g${reads}`,
        pgn: "1. e4 e5 *",
        eco: null,
        game_day: "2026-12-08",
        source_stamp: `s${reads}`,
        is_live: true,
      }]);
    },
    apply: (rows) => Promise.resolve({ applied: rows.length, declined: [] }),
  };
  let t = 0;
  const clock = { now: () => (t += 1), sleep: () => Promise.resolve() };
  const h = harness((options, heartbeat) =>
    runIndexer(db, { ...options, loopSeconds: 0 }, clock, { beforePass: heartbeat, tally })
  );
  const handler = createHandler(h);
  for (let minute = 1; minute <= 5; minute++) {
    const response = await handler(request({}));
    assertEquals(response.status, 202);
    assertEquals((await response.json()).started, true);
    await Promise.all(h.tasks.splice(0));
    assertEquals(reads, minute, `call ${minute} reads`);
  }
  assertEquals(tally.runs, 45);
  const logged = h.lines.filter((l) => !l.isError && l.line.includes('"written":1'));
  assertEquals(logged.length, 5, "every call is in the log");
  assertEquals(h.holder.size, 0, "every claim handed back");
});

Deno.test("only a run that found nothing to do stays out of the log", () => {
  const result = (overrides: Partial<RunResult>) => emptyResult("live", overrides);
  assertEquals(worthLogging(result({ stoppedBy: "idle" })), false);
  assertEquals(worthLogging(result({ stoppedBy: "time" })), false);
  assertEquals(worthLogging(result({ stoppedBy: "idle", games: 1 })), true);
  // Cut short with nothing replayed: logged.
  assertEquals(worthLogging(result({ stoppedBy: "cpu", more: true })), true);
  assertEquals(worthLogging(result({ stoppedBy: "cpu" })), true);
  assertEquals(worthLogging(result({ stoppedBy: "games", more: true })), true);
  assertEquals(worthLogging(result({ stoppedBy: "claim", more: true })), true);
  assertEquals(worthLogging(result({ stoppedBy: "time", more: true })), true);
  assertEquals(worthLogging(result({ stoppedBy: "error" })), true);
  assertEquals(worthLogging(result({ failed: 1 })), true);
});

Deno.test("a run that throws still hands its claim back", async () => {
  const h = harness(() => Promise.reject(new Error("worker is shutting down")));
  const response = await createHandler(h)(request({ mode: "sweep" }));
  assertEquals(response.status, 202);
  await Promise.all(h.tasks);
  assertEquals(h.releases, [{ mode: "sweep", runId: "run-1" }]);
  assert(h.lines.some((l) => l.isError && l.line.includes("worker is shutting down")));

  const waited = harness(() => Promise.reject(new Error("boom")));
  const failed = await createHandler(waited)(request({ wait: true }));
  assertEquals(failed.status, 500);
  assertEquals(waited.releases.length, 1);
});
