/**
 * The HTTP side of the indexer: who may call, what is answered, and when.
 *
 * pg_cron's `kick_index_game_positions` posts with a five-second timeout,
 * and pg_net reads no further request of its queue until every request of
 * the current batch has finished. So the function never makes it wait: it
 * claims the run of the mode (`game_position_index_claim`, a row with an
 * expiry), answers 202 at once, and runs in the background
 * (`EdgeRuntime.waitUntil`). A second call while a run of the mode is alive
 * answers 202 and does nothing. The run renews its claim as it goes and
 * releases it when it ends; a worker that dies leaves a claim that expires
 * after `CLAIM_TTL_SECONDS`.
 *
 * Requests (POST, `x-stream-token`, JSON body, every field optional):
 *   { "mode": "live" | "backfill" | "sweep", "limit", "loopSeconds",
 *     "floorDays", "dryRun": false, "wait": false }
 * Answers:
 *   405  not a POST                         (text)
 *   401  no or wrong stream token           (text)
 *   202  { mode, started: true, runId }     the run goes on in the background
 *   202  { mode, started: false, reason: "running" }
 *                                           a run of the mode is alive
 *   503  { mode, started: false, reason: "claim_failed" }
 *                                           the claim could not be read
 *   dryRun: true  runs at once, no claim, writes nothing; 200 (500 when a
 *                 read failed) with the RunResult
 *   wait: true    claims like the cron's call and answers when the run ends:
 *                 200 (500 on a failed read or write) with the RunResult;
 *                 409 { mode, started: false, reason: "running" } when a run
 *                 of the mode is alive. For manual runs; the cron never
 *                 waits.
 */
import { type Mode, readOptions, type RunOptions, type RunResult } from "./indexer.ts";

/** A claim lives this long without being renewed. */
export const CLAIM_TTL_SECONDS = 30;
/** A run renews its claim at most this often (it reads every ten seconds). */
export const HEARTBEAT_INTERVAL_MS = 10_000;

export interface HandlerDeps {
  /** The stream token callers must send; null when it cannot be read. */
  token(): Promise<string | null>;
  /** `game_position_index_claim`: true when [runId] holds the mode's run. */
  claim(mode: Mode, runId: string, ttlSeconds: number): Promise<boolean>;
  /** `game_position_index_release`. */
  release(mode: Mode, runId: string): Promise<void>;
  /** One run; `heartbeat` before every read but the first. */
  run(options: RunOptions, heartbeat: () => Promise<boolean>): Promise<RunResult>;
  /** Keeps the worker alive until [task] settles (EdgeRuntime.waitUntil). */
  background(task: Promise<unknown>): void;
  runId(): string;
  /** Milliseconds, monotonic. */
  now(): number;
  log(line: string, isError?: boolean): void;
}

const jsonHeaders = { "Content-Type": "application/json" };

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), { status, headers: jsonHeaders });
}

function failed(result: RunResult): boolean {
  return result.stoppedBy === "error" || result.failed > 0;
}

/**
 * Whether a run goes to the log. Only a run that found nothing to do and
 * stopped because of that, or because its time was up, stays out: every run
 * that indexed, failed, left work behind or was cut short (budget, game cap,
 * a lost claim) is logged, so a run that stops early is always seen.
 */
export function worthLogging(result: RunResult): boolean {
  return failed(result) || result.games > 0 || result.more ||
    (result.stoppedBy !== "idle" && result.stoppedBy !== "time");
}

function shortMessage(error: unknown): string {
  const text = error instanceof Error ? error.message : String(error);
  return text.replace(/\s+/g, " ").slice(0, 200);
}

export function createHandler(deps: HandlerDeps): (req: Request) => Promise<Response> {
  const report = (result: RunResult, runId: string | null) => {
    if (failed(result)) {
      deps.log(`[index-game-positions] ${JSON.stringify({ runId, ...result })}`, true);
    } else if (worthLogging(result)) {
      // A dry run's sample is for the caller, not the log.
      const { sample: _sample, ...summary } = result;
      deps.log(`[index-game-positions] ${JSON.stringify({ runId, ...summary })}`);
    }
  };

  // Runs [options] under the claim [runId] holds, then gives the claim back.
  const claimedRun = async (options: RunOptions, runId: string): Promise<RunResult> => {
    let lastClaimAt = deps.now();
    const heartbeat = async () => {
      if (deps.now() - lastClaimAt < HEARTBEAT_INTERVAL_MS) return true;
      const held = await deps.claim(options.mode, runId, CLAIM_TTL_SECONDS);
      lastClaimAt = deps.now();
      return held;
    };
    try {
      const result = await deps.run(options, heartbeat);
      report(result, runId);
      return result;
    } finally {
      try {
        await deps.release(options.mode, runId);
      } catch (error) {
        // The claim expires by itself.
        deps.log(`[index-game-positions] release ${options.mode}: ${shortMessage(error)}`, true);
      }
    }
  };

  return async (req: Request): Promise<Response> => {
    if (req.method !== "POST") {
      return new Response("Method Not Allowed", { status: 405 });
    }
    const token = await deps.token();
    if (!token || req.headers.get("x-stream-token") !== token) {
      return new Response("Unauthorized", { status: 401 });
    }

    let body: unknown = {};
    try {
      body = await req.json();
    } catch {
      // An empty body is a live run.
    }
    const options = readOptions(body);

    if (options.dryRun) {
      const result = await deps.run(options, () => Promise.resolve(true));
      report(result, null);
      return json(result, failed(result) ? 500 : 200);
    }

    const runId = deps.runId();
    let claimed: boolean;
    try {
      claimed = await deps.claim(options.mode, runId, CLAIM_TTL_SECONDS);
    } catch (error) {
      deps.log(`[index-game-positions] claim ${options.mode}: ${shortMessage(error)}`, true);
      return json({ mode: options.mode, started: false, reason: "claim_failed" }, 503);
    }
    if (!claimed) {
      return json(
        { mode: options.mode, started: false, reason: "running" },
        options.wait ? 409 : 202,
      );
    }

    const task = claimedRun(options, runId);
    if (options.wait) {
      try {
        const result = await task;
        return json(result, failed(result) ? 500 : 200);
      } catch (error) {
        deps.log(`[index-game-positions] run ${options.mode}: ${shortMessage(error)}`, true);
        return json({ mode: options.mode, started: true, runId, reason: "run_failed" }, 500);
      }
    }
    deps.background(task.catch((error) => {
      deps.log(`[index-game-positions] run ${options.mode}: ${shortMessage(error)}`, true);
    }));
    return json({ mode: options.mode, started: true, runId }, 202);
  };
}
