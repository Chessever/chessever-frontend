/**
 * One run of the position indexer: what it reads, how much it does, when it
 * stops. The database, the clock and the worker's CPU budget are passed in,
 * so `indexer_test.ts` runs the whole loop without any of them.
 *
 *   live      Reads the games that moved, and the rows still in play, that
 *             are not indexed as they stand, indexes them, and reads again
 *             every ten seconds until `loopSeconds` have passed. pg_cron
 *             starts a run a minute when there is work and none is running.
 *   backfill  Reads, newest day first and back `floorDays` days, games with
 *             no row or a row that no longer matches the game, then the rows
 *             of days past the floor that are due their weekly re-check,
 *             until none is left or the run's budget is spent.
 *   sweep     Re-checks the last `floorDays` days (default 7, the data hub's
 *             own look back): a cheap comparison for every day, the PGN's
 *             hash for the last two.
 *
 * A run does a bounded amount of work whatever it finds. The platform gives
 * a request two seconds of CPU; replaying one finished game costs about
 * 0.3 ms on a laptop (87 plies, 4.7 KB of PGN). A run stops reading once it
 * has spent `PARSE_BUDGET_MS` replaying or has taken `MAX_GAMES_PER_CALL`
 * games. What is left is read by the next run.
 *
 * Every run has its own budget, whatever the worker served before: a worker
 * lives for minutes and serves many runs, and a budget shared by all of them
 * and never given back once silently turned every later call into a run
 * that read nothing. A worker that uses up the platform's CPU is retired by
 * the platform (`beforeunload`, reason CPUTime) and the next call goes to a
 * new one. A run cut short there loses at most the rows it had not written
 * (`APPLY_CHUNK`), which the next run reads again, and its claim expires.
 * `WorkerTally` only counts, for the worker's shutdown line.
 *
 * Every write is an upsert of the whole row, and the database declines a
 * read older than the row it holds, so a run that overlaps another, or runs
 * twice, leaves the same rows.
 */
import {
  INDEX_VERSION,
  type IndexRow,
  indexRowFor,
  type PendingGame,
  type RowStatus,
} from "./positions.ts";

export type Mode = "live" | "backfill" | "sweep";

export interface RunOptions {
  mode: Mode;
  /** Games per read. */
  limit: number;
  /** live: how long to keep re-reading. backfill, sweep: the time budget. */
  loopSeconds: number;
  /** backfill: how many days back. sweep: how many days to re-check. */
  floorDays: number;
  /** Read and replay, write nothing. One read only, answered at once. */
  dryRun: boolean;
  /** Answer when the run ends instead of at once (manual runs only). */
  wait: boolean;
}

export const DEFAULT_LIMIT = 200;
export const MAX_LIMIT = 500;
/** live re-reads this often. */
export const LIVE_INTERVAL_MS = 10_000;
/** A live run ends before the next minute's kick looks for one. */
export const DEFAULT_LIVE_LOOP_SECONDS = 50;
export const DEFAULT_BATCH_LOOP_SECONDS = 40;
export const MAX_LOOP_SECONDS = 110;
export const DEFAULT_BACKFILL_FLOOR_DAYS = 90;
export const MAX_BACKFILL_FLOOR_DAYS = 36_500;
/** The data hub's finished-round reconciler looks back seven days. */
export const DEFAULT_SWEEP_DAYS = 7;
export const MAX_SWEEP_DAYS = 30;
/**
 * Time one run may spend replaying PGNs. Under a third of a request's two
 * seconds of CPU: another run may share the worker, and reading and writing
 * JSON takes its share of the rest.
 */
export const PARSE_BUDGET_MS = 600;
/** At 0.3 ms a game the budget above is some 2,000 games; never more than this. */
export const MAX_GAMES_PER_CALL = 1_500;
/** Rows per write: about 170 KB of JSON. */
export const APPLY_CHUNK = 100;
/**
 * How often one run replays a game seen with the same stamp. A row written
 * and then read back unchanged was overwritten since; it is written again,
 * once.
 */
export const MAX_TRIES_PER_STAMP = 2;
/** Single-row writes that may fail in a row before the run gives up. */
const MAX_CONSECUTIVE_WRITE_FAILURES = 3;

/** What `game_position_index_apply` answers. */
export interface ApplyResult {
  /** Rows written. */
  applied: number;
  /**
   * Games the database would not write: gone, written by a newer indexer,
   * or read before the row it holds.
   */
  declined: string[];
}

/** What the run needs from the database. */
export interface IndexerDb {
  /** Games to index for [mode]: `game_position_index_pending_*`. */
  pending(mode: Mode, limit: number, floorDays: number): Promise<PendingGame[]>;
  /** Writes rows: `game_position_index_apply`. */
  apply(rows: IndexRow[]): Promise<ApplyResult>;
}

export interface IndexerClock {
  /** Milliseconds, monotonic. */
  now(): number;
  sleep(ms: number): Promise<void>;
}

/**
 * What every run of one worker did, for the worker's shutdown line. A count,
 * never a limit: no run reads it to decide anything.
 */
export interface WorkerTally {
  runs: number;
  replayMs: number;
}

/** One per worker (module scope in index.ts). */
export function createWorkerTally(): WorkerTally {
  return { runs: 0, replayMs: 0 };
}

export interface RunHooks {
  /**
   * Called before every read but the first. False ends the run: another run
   * of the mode has taken over.
   */
  beforePass?: () => Promise<boolean>;
  /** The worker's tally, added to as the run goes. */
  tally?: WorkerTally;
}

export type StopReason =
  /** Nothing left to read. */
  | "idle"
  /** live: `loopSeconds` passed. backfill, sweep: the time budget is spent. */
  | "time"
  /** The run's replay budget (`PARSE_BUDGET_MS`) is spent. */
  | "cpu"
  /** `MAX_GAMES_PER_CALL` games taken. */
  | "games"
  /** A dry run reads once. */
  | "dry_run"
  /** The run lost its claim to another run of the mode. */
  | "claim"
  /** A read failed, or writes kept failing. */
  | "error";

export interface RunResult {
  mode: Mode;
  dryRun: boolean;
  indexVersion: number;
  /** Reads of pending games. */
  passes: number;
  /** Games replayed (or blanked, for an orphan). */
  games: number;
  /** Rows written (0 in a dry run). */
  written: number;
  /** Rows the database declined: gone, a newer indexer's, or an older read. */
  declined: number;
  /** Games whose write failed or was refused as malformed. */
  failed: number;
  ok: number;
  partial: number;
  unparsed: number;
  /** Rows of games that no longer exist, blanked. */
  orphan: number;
  /** Rows written in play (keys in live_keys). */
  live: number;
  /** Mainline plies replayed. */
  plies: number;
  /** True when the run stopped with games still to read. */
  more: boolean;
  stoppedBy: StopReason;
  readMs: number;
  parseMs: number;
  writeMs: number;
  elapsedMs: number;
  /** Short messages of what failed. Never a PGN, never a secret. */
  errors: string[];
  /** A dry run's first games: what would have been written. */
  sample?: Array<{
    game_id: string;
    game_day: string | null;
    eco: string | null;
    parse_status: RowStatus;
    is_live: boolean;
    ply_count: number;
    keys: number;
  }>;
}

function wholeNumber(value: unknown): number | null {
  const n = typeof value === "number"
    ? value
    : typeof value === "string" && value.trim() !== ""
    ? Number(value)
    : NaN;
  return Number.isFinite(n) ? Math.floor(n) : null;
}

function clamp(value: number, low: number, high: number): number {
  return Math.min(Math.max(value, low), high);
}

/**
 * The request body as options. Anything missing or out of range takes its
 * default or its bound; an empty body is the cron's live run.
 */
export function readOptions(body: unknown): RunOptions {
  const source = body && typeof body === "object" && !Array.isArray(body)
    ? body as Record<string, unknown>
    : {};
  const asked = typeof source.mode === "string"
    ? source.mode.trim().toLowerCase()
    : "";
  const mode: Mode = asked === "backfill" || asked === "sweep" ? asked : "live";

  const limit = wholeNumber(source.limit);
  const loopSeconds = wholeNumber(source.loopSeconds);
  const floorDays = wholeNumber(source.floorDays);
  return {
    mode,
    limit: limit !== null && limit > 0
      ? Math.min(limit, MAX_LIMIT)
      : DEFAULT_LIMIT,
    loopSeconds: loopSeconds !== null && loopSeconds >= 0
      ? Math.min(loopSeconds, MAX_LOOP_SECONDS)
      : mode === "live"
      ? DEFAULT_LIVE_LOOP_SECONDS
      : DEFAULT_BATCH_LOOP_SECONDS,
    floorDays: mode === "sweep"
      ? clamp(floorDays ?? DEFAULT_SWEEP_DAYS, 0, MAX_SWEEP_DAYS)
      : clamp(
        floorDays ?? DEFAULT_BACKFILL_FLOOR_DAYS,
        0,
        MAX_BACKFILL_FLOOR_DAYS,
      ),
    dryRun: source.dryRun === true,
    wait: source.wait === true,
  };
}

function shortMessage(error: unknown): string {
  const text = error instanceof Error ? error.message : String(error);
  return text.replace(/\s+/g, " ").slice(0, 200);
}

/** A game as this run last saw it. */
interface Seen {
  stamp: string;
  /** Replays of the game at this stamp. */
  tries: number;
  /**
   * Nothing more to do at this stamp: the database declined it, or the PGN
   * gives no position (replaying it again gives the same nothing).
   */
  done: boolean;
}

/** Runs once. Never throws: what failed is in the result. */
export async function runIndexer(
  db: IndexerDb,
  options: RunOptions,
  clock: IndexerClock,
  hooks: RunHooks = {},
): Promise<RunResult> {
  const startedAt = clock.now();
  const tally = hooks.tally;
  if (tally) tally.runs++;
  const result: RunResult = {
    mode: options.mode,
    dryRun: options.dryRun,
    indexVersion: INDEX_VERSION,
    passes: 0,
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
  };
  if (options.dryRun) result.sample = [];

  // A game comes back on every read until its row matches it. Declined at a
  // stamp, or unparsable, it is left alone until the stamp changes. Written
  // and back with the same stamp, something overwrote the row: it is written
  // again, up to MAX_TRIES_PER_STAMP times in this run.
  const seen = new Map<string, Seen>();
  const markDone = (gameIds: Iterable<string>) => {
    for (const id of gameIds) {
      const entry = seen.get(id);
      if (entry) entry.done = true;
    }
  };
  const loopMs = options.loopSeconds * 1000;
  let consecutiveWriteFailures = 0;
  let giveUp = false;

  const record = (rows: IndexRow[], answer: ApplyResult) => {
    const applied = Number.isFinite(answer.applied) ? answer.applied : 0;
    result.written += applied;
    result.declined += answer.declined.length;
    markDone(answer.declined);
    const refused = rows.length - applied - answer.declined.length;
    if (refused > 0) {
      result.failed += refused;
      result.errors.push(`write of ${rows.length}: ${refused} refused as malformed`);
    }
  };

  const write = async (rows: IndexRow[]) => {
    const began = clock.now();
    try {
      record(rows, await db.apply(rows));
      consecutiveWriteFailures = 0;
    } catch (error) {
      // One by one, so a row the database cannot take does not cost the rest.
      result.errors.push(`write of ${rows.length}: ${shortMessage(error)}`);
      for (const row of rows) {
        if (giveUp) {
          result.failed++;
          continue;
        }
        try {
          record([row], await db.apply([row]));
          consecutiveWriteFailures = 0;
        } catch (single) {
          result.failed++;
          result.errors.push(`write of ${row.game_id}: ${shortMessage(single)}`);
          consecutiveWriteFailures++;
          if (consecutiveWriteFailures >= MAX_CONSECUTIVE_WRITE_FAILURES) {
            giveUp = true;
          }
        }
      }
    } finally {
      result.writeMs += clock.now() - began;
    }
  };

  while (true) {
    if (result.passes > 0 && hooks.beforePass && !options.dryRun) {
      let keep = true;
      try {
        keep = await hooks.beforePass();
      } catch (error) {
        // The claim could not be renewed; the next read shows whether the
        // database is there at all.
        result.errors.push(`claim: ${shortMessage(error)}`);
      }
      if (!keep) {
        result.more = true;
        result.stoppedBy = "claim";
        break;
      }
    }

    const passStartedAt = clock.now();
    let batch: PendingGame[];
    try {
      batch = await db.pending(options.mode, options.limit, options.floorDays);
    } catch (error) {
      result.errors.push(`read: ${shortMessage(error)}`);
      result.stoppedBy = "error";
      break;
    } finally {
      result.readMs += clock.now() - passStartedAt;
    }
    result.passes++;

    const fresh = batch.filter((game) => {
      if (typeof game?.game_id !== "string") return false;
      const entry = seen.get(game.game_id);
      return !entry || entry.stamp !== game.source_stamp ||
        (!entry.done && entry.tries < MAX_TRIES_PER_STAMP);
    });
    const full = batch.length >= options.limit;

    let rows: IndexRow[] = [];
    let stop: StopReason | null = null;
    let taken = 0;
    for (const game of fresh) {
      if (result.parseMs >= PARSE_BUDGET_MS) {
        stop = "cpu";
        break;
      }
      if (result.games >= MAX_GAMES_PER_CALL) {
        stop = "games";
        break;
      }
      const began = clock.now();
      const row = indexRowFor(game);
      const spent = clock.now() - began;
      result.parseMs += spent;
      if (tally) tally.replayMs += spent;
      taken++;
      const entry = seen.get(game.game_id);
      if (entry && entry.stamp === game.source_stamp) {
        entry.tries++;
      } else {
        seen.set(game.game_id, {
          stamp: game.source_stamp,
          tries: 1,
          done: false,
        });
      }
      if (row.parse_status === "unparsed") markDone([row.game_id]);
      result.games++;
      result.plies += row.ply_count;
      result[row.parse_status]++;
      if (row.is_live) result.live++;
      if (options.dryRun) {
        if (result.sample!.length < 20) {
          result.sample!.push({
            game_id: row.game_id,
            game_day: row.game_day,
            eco: row.eco,
            parse_status: row.parse_status,
            is_live: row.is_live,
            ply_count: row.ply_count,
            keys: row.position_keys.length,
          });
        }
        continue;
      }
      rows.push(row);
      if (rows.length >= APPLY_CHUNK) {
        await write(rows);
        rows = [];
        if (giveUp) break;
      }
    }
    if (rows.length > 0 && !giveUp) await write(rows);
    else if (rows.length > 0) result.failed += rows.length;

    if (giveUp) {
      result.more = true;
      result.stoppedBy = "error";
      break;
    }
    if (stop) {
      result.more = true;
      result.stoppedBy = stop;
      break;
    }
    if (options.dryRun) {
      result.more = full;
      result.stoppedBy = "dry_run";
      break;
    }

    const elapsed = clock.now() - startedAt;
    if (options.mode === "live") {
      // A full read means more is waiting: read again at once. Otherwise
      // wait out the interval, unless the run is over before it ends.
      if (full && taken > 0 && elapsed < loopMs) continue;
      const nextPassAt = passStartedAt + LIVE_INTERVAL_MS;
      if (nextPassAt - startedAt > loopMs) {
        result.more = full && taken > 0;
        result.stoppedBy = "time";
        break;
      }
      await clock.sleep(Math.max(0, nextPassAt - clock.now()));
      continue;
    }

    // backfill, sweep
    if (batch.length === 0) {
      result.stoppedBy = "idle";
      break;
    }
    if (taken === 0) {
      // Only games this run is done with: the database will not take them,
      // and asking again would return them again.
      result.stoppedBy = "idle";
      break;
    }
    if (elapsed >= loopMs) {
      result.more = true;
      result.stoppedBy = "time";
      break;
    }
  }

  result.readMs = Math.round(result.readMs);
  result.parseMs = Math.round(result.parseMs);
  result.writeMs = Math.round(result.writeMs);
  result.elapsedMs = Math.round(clock.now() - startedAt);
  if (result.errors.length > 10) result.errors.length = 10;
  return result;
}
