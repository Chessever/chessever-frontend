/**
 * What one poll of a pending Prep download means, decided without any I/O
 * so it can be tested on its own (plan_test.ts).
 *
 * The poll is one GET of the Gamebase snapshot endpoint with
 * `prepare=true`: while the server prepares, it answers 202 with the
 * counts; ready answers 200 with the whole PGN (the caller reads only the
 * status and the game-count header, then drops the body); a terminal
 * preparation failure answers its mapped status. Anything else is "look
 * again next run": the row stays pending, and its age is the backstop.
 */

export type PendingDownload = {
  id: string;
  source: string;
  username: string;
  timeControls: string[];
  dateFromMs: number | null;
  untilMs: number | null;
  preparedGames: number | null;
  expectedGames: number | null;
  attempts: number;
  requestedAtMs: number;
};

export type PollResult = {
  /** HTTP status, or 0 when the request itself failed. */
  status: number;
  /** `x-game-count` on a 200, when the server sent one. */
  gameCount: number | null;
  /** The 202 body's progress counts, when it sent any. */
  progress: {
    preparedGames: number | null;
    expectedGames: number | null;
    /** Gamebase 1.36.0: months read of the months selected. */
    monthsDone?: number | null;
    monthsTotal?: number | null;
  } | null;
};

/** After this long a pending download is agreed to have timed out. */
export const DOWNLOAD_TIMEOUT_MS = 7 * 24 * 60 * 60 * 1000;

export type DownloadAction =
  | {
    kind: "touch";
    preparedGames: number | null;
    expectedGames: number | null;
    monthsDone: number | null;
    monthsTotal: number | null;
  }
  | { kind: "ready"; gameCount: number | null }
  | { kind: "failed"; errorCode: "not_found" | "too_large" | "timeout" | "unavailable" }
  | { kind: "later" };

/** Months stored only as a pair the server could stand behind. */
function plannedMonths(
  poll: PollResult,
): { monthsDone: number | null; monthsTotal: number | null } {
  const done = poll.progress?.monthsDone ?? null;
  const total = poll.progress?.monthsTotal ?? null;
  return done != null && total != null && total > 0 && done <= total
    ? { monthsDone: done, monthsTotal: total }
    : { monthsDone: null, monthsTotal: null };
}

export function planDownloadPoll(
  row: PendingDownload,
  poll: PollResult,
  nowMs: number,
): DownloadAction {
  if (nowMs - row.requestedAtMs > DOWNLOAD_TIMEOUT_MS) {
    return { kind: "failed", errorCode: "timeout" };
  }
  switch (poll.status) {
    case 202:
      return {
        kind: "touch",
        preparedGames: poll.progress?.preparedGames ?? null,
        expectedGames: poll.progress?.expectedGames ?? null,
        ...plannedMonths(poll),
      };
    case 200:
      return { kind: "ready", gameCount: poll.gameCount };
    case 404:
      return { kind: "failed", errorCode: "not_found" };
    case 413:
      return { kind: "failed", errorCode: "too_large" };
    default:
      // Rate limited, a server error, or unreachable: the preparation may
      // still land (its own queue retries), so the row waits for the
      // next run. The seven-day age above ends a truly stuck one.
      return { kind: "later" };
  }
}

/** The row `prep_downloads_to_check` returned, read safely. */
export function pendingDownloadFromRow(
  row: Record<string, unknown> | null | undefined,
): PendingDownload | null {
  if (!row || typeof row.id !== "string" || row.id === "") return null;
  const source = typeof row.source === "string" ? row.source : "";
  const username = typeof row.username === "string" ? row.username : "";
  if (source !== "lichess" && source !== "chesscom") return null;
  if (username === "") return null;
  const count = (value: unknown): number | null => {
    if (value == null || value === "") return null;
    const n = typeof value === "number" ? value : Number(value);
    return Number.isFinite(n) && n >= 0 ? Math.trunc(n) : null;
  };
  const requested = typeof row.requested_at === "string"
    ? Date.parse(row.requested_at)
    : NaN;
  return {
    id: row.id,
    source,
    username,
    timeControls: Array.isArray(row.time_controls)
      ? row.time_controls.filter((c): c is string => typeof c === "string")
      : [],
    dateFromMs: count(row.date_from_ms),
    untilMs: count(row.until_ms),
    preparedGames: count(row.prepared_games),
    expectedGames: count(row.expected_games),
    attempts: count(row.attempts) ?? 0,
    requestedAtMs: Number.isFinite(requested) ? requested : 0,
  };
}
