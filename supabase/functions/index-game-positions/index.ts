/**
 * Keeps `public.game_position_index` current: for every broadcast game, the
 * key of every position its mainline passes through. The Repertoire reads it
 * (`repertoire_games`, `repertoire_newest_day`) to find games by position,
 * games in play included.
 *
 * pg_cron starts it (`kick_index_game_positions`) only when there is work
 * and no run of the mode is alive:
 *   live      every minute; the run re-reads the games that moved, and the
 *             rows in play, every ten seconds for about fifty seconds
 *   backfill  every two minutes: games of the last 90 days with no row or a
 *             stale one, newest day first; then, once a week per day, the
 *             rows of the days past the 90 that have them
 *   sweep     every ten minutes: the re-check of the last seven days
 *
 * Every call answers at once (202) and the run goes on in the background;
 * `handler.ts` has the request and response contract, `indexer.ts` the loop
 * and its budgets, `positions.ts` the replay.
 *
 * Authenticates with the dispatcher's stream token, so it stays behind
 * `verify_jwt = false` like every function here.
 */
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { createHandler } from "./handler.ts";
import {
  createWorkerTally,
  type IndexerDb,
  type Mode,
  runIndexer,
} from "./indexer.ts";
import { INDEX_VERSION, type IndexRow, type PendingGame } from "./positions.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
  Deno.env.get("SERVICE_ROLE_KEY") ??
  "";
if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
  throw new Error("Missing Supabase environment variables.");
}

const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
  auth: { persistSession: false },
});

let tokenCache: { token: string; expiresAtMs: number } | null = null;

async function streamToken(): Promise<string | null> {
  const now = Date.now();
  if (tokenCache && tokenCache.expiresAtMs > now) return tokenCache.token;
  const { data, error } = await supabase.rpc("get_vault_secret", {
    secret_name: "live_dispatch_token",
  });
  if (error || typeof data !== "string" || data.length === 0) return null;
  tokenCache = { token: data, expiresAtMs: now + 60_000 };
  return data;
}

function pendingCall(
  mode: Mode,
  limit: number,
  floorDays: number,
): [string, Record<string, number>] {
  const common = { p_limit: limit, p_index_version: INDEX_VERSION };
  switch (mode) {
    case "backfill":
      return ["game_position_index_pending_backfill", {
        ...common,
        p_floor_days: floorDays,
      }];
    case "sweep":
      return ["game_position_index_pending_sweep", {
        ...common,
        p_days: floorDays,
      }];
    default:
      return ["game_position_index_pending_live", common];
  }
}

const db: IndexerDb = {
  async pending(mode, limit, floorDays) {
    const [name, params] = pendingCall(mode, limit, floorDays);
    const { data, error } = await supabase.rpc(name, params);
    if (error) throw new Error(`${name}: ${error.code ?? ""} ${error.message}`);
    return (data ?? []) as PendingGame[];
  },
  async apply(rows: IndexRow[]) {
    const { data, error } = await supabase.rpc("game_position_index_apply", {
      p_rows: rows,
    });
    if (error) {
      throw new Error(
        `game_position_index_apply: ${error.code ?? ""} ${error.message}`,
      );
    }
    const answer = (data ?? {}) as { applied?: unknown; declined?: unknown };
    const applied = Number(answer.applied);
    return {
      applied: Number.isFinite(applied) ? applied : 0,
      declined: Array.isArray(answer.declined)
        ? answer.declined.filter((id): id is string => typeof id === "string")
        : [],
    };
  },
};

const clock = {
  now: () => performance.now(),
  sleep: (ms: number) => new Promise<void>((done) => setTimeout(done, ms)),
};

/**
 * The edge runtime's background tasks: the worker stays up until the promise
 * settles (or its wall clock runs out). Read from globalThis, as the type
 * declarations do not reach this module; absent when served locally by plain
 * Deno, where a floating promise runs anyway.
 */
const edgeRuntime = (globalThis as {
  EdgeRuntime?: { waitUntil(promise: Promise<unknown>): unknown };
}).EdgeRuntime;

/**
 * What this worker did, for its shutdown line: how long workers live and how
 * many runs one serves. A count only; every run has its own budget.
 */
const workerStartedAt = Date.now();
const workerTally = createWorkerTally();

/** Claims this worker holds, so a shutdown can hand them back. */
const heldRuns = new Map<string, Mode>();

async function claim(mode: Mode, runId: string, ttlSeconds: number) {
  const { data, error } = await supabase.rpc("game_position_index_claim", {
    p_mode: mode,
    p_run_id: runId,
    p_ttl_seconds: ttlSeconds,
  });
  if (error) {
    throw new Error(`game_position_index_claim: ${error.code ?? ""} ${error.message}`);
  }
  if (data === true) heldRuns.set(runId, mode);
  else heldRuns.delete(runId);
  return data === true;
}

async function release(mode: Mode, runId: string) {
  heldRuns.delete(runId);
  const { error } = await supabase.rpc("game_position_index_release", {
    p_mode: mode,
    p_run_id: runId,
  });
  if (error) {
    throw new Error(`game_position_index_release: ${error.code ?? ""} ${error.message}`);
  }
}

// The worker is being shut down (wall clock or CPU limit, or idle): log why,
// and try to hand back the claims it holds. What does not get through
// expires after CLAIM_TTL_SECONDS.
addEventListener("beforeunload", (event) => {
  const reason = (event as CustomEvent<{ reason?: string }>).detail?.reason ??
    "unknown";
  console.log(
    `[index-game-positions] shutdown: ${reason}, ` +
      `up ${Math.round((Date.now() - workerStartedAt) / 1000)} s, ` +
      `${workerTally.runs} run(s), ${Math.round(workerTally.replayMs)} ms replayed, ` +
      `${heldRuns.size} run(s) held`,
  );
  for (const [runId, mode] of heldRuns) {
    release(mode, runId).catch(() => {});
  }
});

Deno.serve(createHandler({
  token: streamToken,
  claim,
  release,
  run: (options, heartbeat) =>
    runIndexer(db, options, clock, {
      beforePass: heartbeat,
      tally: workerTally,
    }),
  background: (task) => {
    edgeRuntime?.waitUntil(task);
  },
  runId: () => crypto.randomUUID(),
  now: () => performance.now(),
  log: (line, isError) => isError ? console.error(line) : console.log(line),
}));
