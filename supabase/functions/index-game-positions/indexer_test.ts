// Run: deno test --allow-read --allow-env --allow-net=registry.npmjs.org supabase/functions/index-game-positions/
import {
  assert,
  assertEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  APPLY_CHUNK,
  createWorkerTally,
  DEFAULT_SWEEP_DAYS,
  type IndexerClock,
  type IndexerDb,
  MAX_GAMES_PER_CALL,
  MAX_LIMIT,
  MAX_TRIES_PER_STAMP,
  type Mode,
  PARSE_BUDGET_MS,
  readOptions,
  type RunOptions,
  runIndexer,
} from "./indexer.ts";
import {
  INDEX_VERSION,
  type IndexRow,
  type PendingGame,
  positionKeyHash,
} from "./positions.ts";

const START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -";

function game(id: string, stamp = "s1", pgn: string | null = "1. e4 e5 *"): PendingGame {
  return { game_id: id, pgn, eco: null, game_day: "2026-12-08", source_stamp: stamp };
}

/** A clock that only moves when asked to: by a sleep, or `tick` ms a reading. */
function fakeClock(tick = 0): IndexerClock & { time: number; sleeps: number[] } {
  return {
    time: 0,
    sleeps: [],
    now() {
      this.time += tick;
      return this.time;
    },
    sleep(ms: number) {
      this.sleeps.push(ms);
      this.time += ms;
      return Promise.resolve();
    },
  };
}

interface FakeDb extends IndexerDb {
  reads: Array<{ mode: Mode; limit: number; floorDays: number; at: number }>;
  writes: IndexRow[][];
  rows: Map<string, IndexRow>;
}

/**
 * A database that hands out `batches` one read at a time (then nothing) and
 * keeps what is written. Like the pending functions, a read leaves out a
 * game whose row already holds the stamp it would be read with.
 * `failWrite` decides which writes throw; `decline` which rows apply
 * declines (a gone game, an older read).
 */
function fakeDb(
  batches: PendingGame[][] | ((read: number) => PendingGame[]),
  clock: { time: number },
  failWrite: (rows: IndexRow[]) => boolean = () => false,
  decline: (row: IndexRow) => boolean = () => false,
): FakeDb {
  const db: FakeDb = {
    reads: [],
    writes: [],
    rows: new Map(),
    pending(mode, limit, floorDays) {
      const read = db.reads.length;
      db.reads.push({ mode, limit, floorDays, at: clock.time });
      const batch = typeof batches === "function"
        ? batches(read)
        : batches[read] ?? [];
      return Promise.resolve(
        batch.filter((g) => db.rows.get(g?.game_id)?.source_stamp !== g?.source_stamp),
      );
    },
    apply(rows) {
      db.writes.push(rows);
      if (failWrite(rows)) return Promise.reject(new Error("57014 canceling statement"));
      const declined: string[] = [];
      let applied = 0;
      for (const row of rows) {
        if (decline(row)) {
          declined.push(row.game_id);
        } else {
          db.rows.set(row.game_id, row);
          applied++;
        }
      }
      return Promise.resolve({ applied, declined: declined.sort() });
    },
  };
  return db;
}

const live: RunOptions = {
  mode: "live",
  limit: 200,
  loopSeconds: 50,
  floorDays: 90,
  dryRun: false,
  wait: false,
};
const backfill: RunOptions = {
  mode: "backfill",
  limit: 200,
  loopSeconds: 40,
  floorDays: 90,
  dryRun: false,
  wait: false,
};

Deno.test("an empty body is the cron's live call", () => {
  assertEquals(readOptions({}), live);
  assertEquals(readOptions(null), live);
  assertEquals(readOptions("live"), live);
  assertEquals(readOptions([1, 2]), live);
  assertEquals(readOptions({ mode: "everything" }), live);
});

Deno.test("options take their defaults and their bounds", () => {
  assertEquals(readOptions({ mode: "backfill" }), backfill);
  assertEquals(readOptions({ mode: " Sweep " }), {
    mode: "sweep",
    limit: 200,
    loopSeconds: 40,
    floorDays: 7,
    dryRun: false,
    wait: false,
  });
  assertEquals(DEFAULT_SWEEP_DAYS, 7);
  assertEquals(readOptions({ mode: "sweep", floorDays: 400 }).floorDays, 30);
  assertEquals(readOptions({ mode: "backfill", floorDays: 400 }).floorDays, 400);
  assertEquals(readOptions({ mode: "backfill", floorDays: -3 }).floorDays, 0);
  assertEquals(readOptions({ mode: "backfill", floorDays: 1e9 }).floorDays, 36_500);
  assertEquals(readOptions({ limit: 0 }).limit, 200);
  assertEquals(readOptions({ limit: -5 }).limit, 200);
  assertEquals(readOptions({ limit: "50" }).limit, 50);
  assertEquals(readOptions({ limit: 12.9 }).limit, 12);
  assertEquals(readOptions({ limit: 100_000 }).limit, MAX_LIMIT);
  assertEquals(readOptions({ limit: "many" }).limit, 200);
  assertEquals(readOptions({ loopSeconds: 0 }).loopSeconds, 0);
  assertEquals(readOptions({ loopSeconds: 5 }).loopSeconds, 5);
  assertEquals(readOptions({ loopSeconds: 9999 }).loopSeconds, 110);
  assertEquals(readOptions({ loopSeconds: -1 }).loopSeconds, 50);
  assertEquals(readOptions({ dryRun: true }).dryRun, true);
  assertEquals(readOptions({ dryRun: "true" }).dryRun, false);
  assertEquals(readOptions({ wait: true }).wait, true);
  assertEquals(readOptions({ wait: 1 }).wait, false);
});

Deno.test("live reads every ten seconds for fifty, then ends", async () => {
  const clock = fakeClock();
  const db = fakeDb([[game("a")], [], [game("b"), game("c")], [], [], [game("a", "s2", "1. e4 e5 2. Nf3 *")]], clock);
  const result = await runIndexer(db, live, clock);

  assertEquals(db.reads.map((read) => read.at), [0, 10_000, 20_000, 30_000, 40_000, 50_000]);
  assertEquals(db.reads[0], { mode: "live", limit: 200, floorDays: 90, at: 0 });
  assertEquals(clock.sleeps, [10_000, 10_000, 10_000, 10_000, 10_000]);
  assertEquals(result.passes, 6);
  assertEquals(result.games, 4);
  assertEquals(result.written, 4);
  assertEquals(result.stoppedBy, "time");
  assertEquals(result.more, false);
  assertEquals(result.failed, 0);
  assertEquals(result.errors, []);
  assertEquals(result.elapsedMs, 50_000);
  // The game that moved was written again, whole.
  assertEquals(db.rows.get("a")!.ply_count, 3);
  assertEquals(db.rows.get("a")!.source_stamp, "s2");
  assertEquals(db.rows.get("b")!.ply_count, 2);
});

Deno.test("live with no loop reads once", async () => {
  const clock = fakeClock();
  const db = fakeDb([[game("a")], [game("b")]], clock);
  const result = await runIndexer(db, { ...live, loopSeconds: 0 }, clock);
  assertEquals(result.passes, 1);
  assertEquals(result.written, 1);
  assertEquals(clock.sleeps, []);
});

Deno.test("live reads again at once while a read comes back full", async () => {
  const clock = fakeClock();
  const db = fakeDb([[game("a"), game("b")], [game("c"), game("d")], [game("e")]], clock);
  const result = await runIndexer(db, { ...live, limit: 2, loopSeconds: 10 }, clock);
  // Three reads at time 0, one more after the interval.
  assertEquals(db.reads.map((read) => read.at), [0, 0, 0, 10_000]);
  assertEquals(result.written, 5);
  assertEquals(result.stoppedBy, "time");
});

Deno.test("a row overwritten since it was written is written again, a bounded number of times", async () => {
  // Another writer puts an older row back after each of this run's writes,
  // so the game keeps coming back with the stamp this run wrote.
  const clock = fakeClock();
  const db = fakeDb(() => [game("a", "s1"), game("b", "s2", "1. d4 *")], clock);
  const overwritten: IndexerDb = {
    pending: async (mode, limit, floorDays) => {
      db.rows.delete("a");
      return await db.pending(mode, limit, floorDays);
    },
    apply: (rows) => db.apply(rows),
  };
  const result = await runIndexer(overwritten, { ...live, loopSeconds: 30 }, clock);
  assertEquals(result.passes, 4);
  assertEquals(
    db.writes.map((rows) => rows.map((row) => `${row.game_id}:${row.source_stamp}`)),
    [["a:s1", "b:s2"], ["a:s1"]],
  );
  assertEquals(MAX_TRIES_PER_STAMP, 2);
  assertEquals(result.games, 3);
});

Deno.test("a game whose stamp changes is replayed at once", async () => {
  const clock = fakeClock();
  const db = fakeDb([
    [game("a", "s1"), game("b", "s1")],
    [game("a", "s1"), game("b", "s2", "1. d4 *")],
    [game("a", "s1"), game("b", "s2", "1. d4 *")],
  ], clock);
  const result = await runIndexer(db, { ...live, loopSeconds: 20 }, clock);
  assertEquals(result.passes, 3);
  assertEquals(result.games, 3);
  assertEquals(db.writes.map((rows) => rows.map((row) => `${row.game_id}:${row.source_stamp}`)), [
    ["a:s1", "b:s1"],
    ["b:s2"],
  ]);
});

Deno.test("one bad PGN never fails the batch", async () => {
  const clock = fakeClock();
  const db = fakeDb([[
    game("good", "s", "1. e4 e5 2. Nf3 Nc6 *"),
    game("null", "s", null),
    game("blank", "s", "   "),
    game("illegal", "s", "1. e4 e5 2. Ke3 Nc6 *"),
    game("noise", "s", "\u0000\u0001 {unclosed ( [Event"),
    { game_id: "odd", pgn: 42 as unknown as string, eco: "B90", game_day: null, source_stamp: "s" },
    game("after", "s", "1. d4 d5 *"),
  ]], clock);
  const result = await runIndexer(db, { ...backfill, limit: 50 }, clock);

  assertEquals(result.games, 7);
  assertEquals(result.written, 7);
  assertEquals(result.failed, 0);
  assertEquals(result.ok + result.partial + result.unparsed, 7);
  assertEquals(db.rows.get("good")!.parse_status, "ok");
  assertEquals(db.rows.get("good")!.ply_count, 4);
  assertEquals(db.rows.get("null")!.parse_status, "unparsed");
  assertEquals(db.rows.get("null")!.position_keys, []);
  assertEquals(db.rows.get("blank")!.parse_status, "unparsed");
  assertEquals(db.rows.get("illegal")!.parse_status, "partial");
  assertEquals(db.rows.get("illegal")!.ply_count, 2);
  assertEquals(db.rows.get("odd")!.parse_status, "unparsed");
  assertEquals(db.rows.get("odd")!.eco, "B90");
  assertEquals(db.rows.get("after")!.parse_status, "ok");
  assertEquals(result.plies, 4 + 2 + db.rows.get("noise")!.ply_count + 2);
});

Deno.test("rows are what game_position_index_apply takes", async () => {
  const clock = fakeClock();
  const db = fakeDb([[
    { game_id: "g1", pgn: '[ECO "B90"]\n\n1. e4 c5 *', eco: "B20", game_day: "2026-12-07", source_stamp: "2.23.2.5..9837.S.B20#abc", is_live: false, gone: false },
    { game_id: "g2", pgn: '[ECO "?"]\n\n*', eco: "A00", game_day: null, source_stamp: "x#y" },
  ]], clock);
  await runIndexer(db, backfill, clock);
  assertEquals(db.rows.get("g1"), {
    game_id: "g1",
    game_day: "2026-12-07",
    eco: "B90",
    ply_count: 2,
    position_keys: [
      positionKeyHash(START).toString(),
      positionKeyHash("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -").toString(),
      positionKeyHash("rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq -").toString(),
    ],
    source_stamp: "2.23.2.5..9837.S.B20#abc",
    parse_status: "ok",
    index_version: INDEX_VERSION,
    is_live: false,
  });
  // No real code in the PGN: games.eco. Hashes travel as strings.
  assertEquals(db.rows.get("g2")!.eco, "A00");
  assertEquals(db.rows.get("g2")!.position_keys, ["413566257955888381"]);
  assertEquals(db.rows.get("g2")!.game_day, null);
  for (const key of db.rows.get("g1")!.position_keys) {
    assert(/^-?\d{1,19}$/.test(key), key);
  }
});

Deno.test("a game in play is written live, a gone game as an orphan", async () => {
  const clock = fakeClock();
  const db = fakeDb([[
    { ...game("playing", "2.1.2.5.x.9837.L.C20#a"), is_live: true, gone: false },
    { game_id: "deleted", pgn: null, eco: null, game_day: null, source_stamp: "orphan", is_live: false, gone: true },
  ]], clock);
  const result = await runIndexer(db, { ...live, loopSeconds: 0 }, clock);
  assertEquals(result.written, 2);
  assertEquals(result.live, 1);
  assertEquals(result.orphan, 1);
  assertEquals(result.ok, 1);
  assertEquals(db.rows.get("playing")!.is_live, true);
  assertEquals(db.rows.get("playing")!.position_keys.length, 3);
  assertEquals(db.rows.get("deleted")!.parse_status, "orphan");
  assertEquals(db.rows.get("deleted")!.position_keys, []);
  assertEquals(db.rows.get("deleted")!.game_day, null);
});

Deno.test("real games from the broadcast table, through the loop", async () => {
  const fixture = (name: string) =>
    Deno.readTextFileSync(new URL(`./fixtures/${name}`, import.meta.url));
  const clock = fakeClock();
  const db = fakeDb([[
    { game_id: "skj9Yjv1", pgn: fixture("skj9Yjv1.pgn"), eco: "A40", game_day: "2026-12-07", source_stamp: "a" },
    { game_id: "EZmRSF6T", pgn: fixture("EZmRSF6T.pgn"), eco: null, game_day: "2026-12-07", source_stamp: "b" },
    { game_id: "960", pgn: fixture("chess960_188715991098.pgn"), eco: null, game_day: "2026-12-06", source_stamp: "c" },
    { game_id: "08w8y9ou", pgn: fixture("08w8y9ou_shell.pgn"), eco: null, game_day: "2026-12-09", source_stamp: "d" },
  ]], clock);
  const result = await runIndexer(db, backfill, clock);
  assertEquals(result.written, 4);
  assertEquals(result.unparsed, 0);
  // The PGN's code, not the stale one in games.eco.
  assertEquals(db.rows.get("skj9Yjv1")!.eco, "A82");
  assertEquals(db.rows.get("skj9Yjv1")!.ply_count, 36);
  assertEquals(db.rows.get("skj9Yjv1")!.position_keys.length, 37);
  assertEquals(db.rows.get("EZmRSF6T")!.eco, "B00");
  assertEquals(db.rows.get("08w8y9ou")!.ply_count, 0);
  assertEquals(db.rows.get("08w8y9ou")!.eco, null);
  assertEquals(db.rows.get("08w8y9ou")!.position_keys, ["413566257955888381"]);
  assert(db.rows.get("960")!.position_keys.length > 1);
  assertEquals(result.plies, [...db.rows.values()].reduce((sum, row) => sum + row.ply_count, 0));
});

Deno.test("writes go in chunks", async () => {
  const clock = fakeClock();
  const many = Array.from({ length: 250 }, (_, i) => game(`g${i}`));
  const db = fakeDb([many], clock);
  const result = await runIndexer(db, { ...backfill, limit: 500 }, clock);
  assertEquals(db.writes.map((rows) => rows.length), [APPLY_CHUNK, APPLY_CHUNK, 50]);
  assertEquals(result.written, 250);
  assertEquals(db.rows.size, 250);
});

Deno.test("a write that fails is tried row by row, and once more on the next read", async () => {
  const clock = fakeClock();
  const batch = Array.from({ length: 5 }, (_, i) => game(`g${i}`));
  const db = fakeDb(() => batch, clock, (rows) => rows.some((row) => row.game_id === "g2"));
  const result = await runIndexer(db, backfill, clock);
  // The chunk, the five rows one by one; then g2 again (as a chunk of one
  // and alone), then it is left for the next run.
  assertEquals(db.writes.map((rows) => rows.length), [5, 1, 1, 1, 1, 1, 1, 1]);
  assertEquals(db.writes.slice(-2).map((rows) => rows[0].game_id), ["g2", "g2"]);
  assertEquals(result.written, 4);
  assertEquals(result.failed, 2);
  assertEquals([...db.rows.keys()].sort(), ["g0", "g1", "g3", "g4"]);
  assert(result.errors.some((message) => message.startsWith("write of g2:")));
  assertEquals(result.passes, 3);
  assertEquals(result.stoppedBy, "idle");
});

Deno.test("an unparsable game is not replayed again at the same stamp", async () => {
  const clock = fakeClock();
  const db = fakeDb(() => [game("u", "s", null)], clock, () => true);
  const result = await runIndexer(db, backfill, clock);
  assertEquals(result.games, 1);
  assertEquals(result.unparsed, 1);
  assertEquals(result.passes, 2);
  assertEquals(result.stoppedBy, "idle");
});

Deno.test("writes that keep failing end the call", async () => {
  const clock = fakeClock();
  const batch = Array.from({ length: 150 }, (_, i) => game(`g${i}`));
  const db = fakeDb([batch, batch], clock, () => true);
  const result = await runIndexer(db, backfill, clock);
  // The first chunk, then three single rows, then no more.
  assertEquals(db.writes.map((rows) => rows.length), [APPLY_CHUNK, 1, 1, 1]);
  assertEquals(result.written, 0);
  assertEquals(result.failed, APPLY_CHUNK);
  assertEquals(result.stoppedBy, "error");
  assertEquals(result.more, true);
  assertEquals(result.passes, 1);
  assert(result.errors.length <= 10);
});

Deno.test("a read that fails ends the call", async () => {
  const clock = fakeClock();
  const db = fakeDb([[game("a")]], clock);
  let reads = 0;
  const failing: IndexerDb = {
    pending: (mode, limit, floorDays) => {
      reads++;
      if (reads === 2) return Promise.reject(new Error("PGRST301 token for the gateway\nrejected"));
      return db.pending(mode, limit, floorDays);
    },
    apply: (rows) => db.apply(rows),
  };
  const result = await runIndexer(failing, live, clock);
  assertEquals(result.passes, 1);
  assertEquals(result.written, 1);
  assertEquals(result.stoppedBy, "error");
  assertEquals(result.errors, ["read: PGRST301 token for the gateway rejected"]);
});

Deno.test("rows the database declines are counted, and left alone at that stamp", async () => {
  const clock = fakeClock();
  // The game was deleted between the read and the write, or the row holds a
  // newer read: apply declines it, and every read returns it again.
  const db = fakeDb(() => [game("gone"), game("kept")], clock, () => false, (row) => row.game_id === "gone");
  const result = await runIndexer(db, backfill, clock);
  assertEquals(result.games, 2);
  assertEquals(result.written, 1);
  assertEquals(result.declined, 1);
  assertEquals(result.failed, 0);
  // The second read brought nothing new, so the call ended there.
  assertEquals(result.passes, 2);
  assertEquals(result.stoppedBy, "idle");
  assertEquals(db.writes.length, 1);
});

Deno.test("rows apply neither writes nor declines are counted as failed", async () => {
  const clock = fakeClock();
  const db: IndexerDb = {
    pending: (_mode, _limit, _floorDays) => Promise.resolve([game("a"), game("b")]),
    apply: (rows) => Promise.resolve({ applied: rows.length - 1, declined: [] }),
  };
  const result = await runIndexer(db, { ...backfill, loopSeconds: 0 }, clock);
  assertEquals(result.written, 1);
  assertEquals(result.failed, 1);
  assert(result.errors.some((message) => message.includes("refused as malformed")));
});

Deno.test("backfill reads until nothing is left", async () => {
  const clock = fakeClock();
  const db = fakeDb([
    [game("a"), game("b")],
    [game("c"), game("d")],
    [game("e")],
  ], clock);
  const result = await runIndexer(db, { ...backfill, limit: 2, floorDays: 30 }, clock);
  assertEquals(db.reads.map((read) => [read.mode, read.limit, read.floorDays]), [
    ["backfill", 2, 30],
    ["backfill", 2, 30],
    ["backfill", 2, 30],
    ["backfill", 2, 30],
  ]);
  assertEquals(result.written, 5);
  assertEquals(result.stoppedBy, "idle");
  assertEquals(result.more, false);
  assertEquals(clock.sleeps, []);
});

Deno.test("backfill and sweep stop at their time budget", async () => {
  const clock = fakeClock();
  let n = 0;
  const db = fakeDb(() => {
    clock.time += 15_000; // a slow read
    return [game(`g${n++}`), game(`g${n++}`)];
  }, clock);
  const result = await runIndexer(db, { ...backfill, mode: "sweep", limit: 2, floorDays: 2, loopSeconds: 40 }, clock);
  assertEquals(result.passes, 3);
  assertEquals(result.written, 6);
  assertEquals(result.stoppedBy, "time");
  assertEquals(result.more, true);
  assertEquals(db.reads[0].mode, "sweep");
  assertEquals(result.readMs, 45_000);
});

Deno.test("a call stops replaying at its CPU budget and writes what it has", async () => {
  // Every reading of the clock moves it 100 ms: a replay "costs" 100 ms.
  const clock = fakeClock(100);
  const batch = Array.from({ length: 50 }, (_, i) => game(`g${i}`));
  const db = fakeDb([batch, batch], clock);
  const result = await runIndexer(db, { ...backfill, limit: 50 }, clock);
  assertEquals(result.games, PARSE_BUDGET_MS / 100);
  assertEquals(result.written, PARSE_BUDGET_MS / 100);
  assertEquals(result.parseMs, PARSE_BUDGET_MS);
  assertEquals(result.stoppedBy, "cpu");
  assertEquals(result.more, true);
  assertEquals(result.passes, 1);
});

Deno.test("every run of a worker has its own budget, however much the worker replayed before", async () => {
  // A worker that has served many runs (the backfill's 4 hours, say). Each
  // run is still budgeted on its own; the worker only counts.
  const tally = createWorkerTally();
  let n = 0;
  const many = () => Array.from({ length: 50 }, () => game(`g${n++}`));
  for (let run = 1; run <= 5; run++) {
    const db = fakeDb(many, { time: 0 });
    const result = await runIndexer(db, { ...backfill, limit: 50 }, fakeClock(100), { tally });
    assertEquals(db.reads.length, 1, `run ${run} reads`);
    assertEquals(result.games, PARSE_BUDGET_MS / 100, `run ${run} replays its own budget`);
    assertEquals(result.written, PARSE_BUDGET_MS / 100, `run ${run} writes`);
    assertEquals(result.parseMs, PARSE_BUDGET_MS);
    assertEquals(result.stoppedBy, "cpu");
    assertEquals(result.more, true);
  }
  assertEquals(tally.runs, 5);
  assertEquals(tally.replayMs, 5 * PARSE_BUDGET_MS);

  // A tally far past anything a worker could spend changes nothing.
  tally.replayMs = 1e9;
  const db = fakeDb([[game("late")]], { time: 0 });
  const result = await runIndexer(db, { ...live, loopSeconds: 0 }, fakeClock(), { tally });
  assertEquals(db.reads.length, 1);
  assertEquals(result.written, 1);
  assertEquals(tally.runs, 6);
});

Deno.test("a call takes a bounded number of games", async () => {
  const clock = fakeClock();
  let n = 0;
  const db = fakeDb(() => Array.from({ length: MAX_LIMIT }, () => game(`g${n++}`)), clock);
  const result = await runIndexer(db, { ...backfill, limit: MAX_LIMIT }, clock);
  assertEquals(result.games, MAX_GAMES_PER_CALL);
  assertEquals(result.written, MAX_GAMES_PER_CALL);
  assertEquals(result.stoppedBy, "games");
  assertEquals(result.more, true);
});

Deno.test("a run renews its claim before every read but the first, and stops when it is lost", async () => {
  const clock = fakeClock();
  let n = 0;
  const db = fakeDb(() => [game(`g${n++}`)], clock);
  const answers = [true, true, false];
  let asked = 0;
  const result = await runIndexer(db, live, clock, {
    beforePass: () => Promise.resolve(answers[asked++]),
  });
  assertEquals(asked, 3);
  assertEquals(result.passes, 3);
  assertEquals(result.stoppedBy, "claim");
  assertEquals(result.more, true);
  assertEquals(result.written, 3);
});

Deno.test("a claim that cannot be renewed does not stop the run", async () => {
  const clock = fakeClock();
  const db = fakeDb([[game("a")], [game("b")]], clock);
  const result = await runIndexer(db, { ...backfill, loopSeconds: 40 }, clock, {
    beforePass: () => Promise.reject(new Error("fetch failed")),
  });
  assertEquals(result.written, 2);
  assertEquals(result.stoppedBy, "idle");
  assert(result.errors.includes("claim: fetch failed"));
});

Deno.test("a dry run reads once, writes nothing and claims nothing", async () => {
  const clock = fakeClock();
  const db = fakeDb([[game("a"), { ...game("b", "s", null), is_live: true }], [game("c")]], clock);
  let claims = 0;
  const result = await runIndexer(db, { ...live, limit: 2, dryRun: true }, clock, {
    beforePass: () => {
      claims++;
      return Promise.resolve(true);
    },
  });
  assertEquals(db.writes, []);
  assertEquals(claims, 0);
  assertEquals(result.passes, 1);
  assertEquals(result.games, 2);
  assertEquals(result.written, 0);
  assertEquals(result.stoppedBy, "dry_run");
  assertEquals(result.more, true);
  assertEquals(result.sample, [
    { game_id: "a", game_day: "2026-12-08", eco: null, parse_status: "ok", is_live: false, ply_count: 2, keys: 3 },
    { game_id: "b", game_day: "2026-12-08", eco: null, parse_status: "unparsed", is_live: true, ply_count: 0, keys: 0 },
  ]);
});

Deno.test("the result carries no PGN", async () => {
  const clock = fakeClock();
  const secretLooking = '[Event "do-not-echo"]\n\n1. e4 *';
  const db = fakeDb([[game("a", "s", secretLooking)]], clock, () => true);
  const result = await runIndexer(db, backfill, clock);
  assert(!JSON.stringify(result).includes("do-not-echo"));
  assertEquals(result.failed, 1);
});
