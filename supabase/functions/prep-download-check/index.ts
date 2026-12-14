/**
 * Watches the downloads the reader asked for in My Prep while the app is
 * away. pg_cron starts it every five minutes (kick_prep_download_check).
 * Each run polls the Gamebase snapshot for every pending row
 * (prep_downloads_to_check): 202 refreshes its counts, 200 claims it as
 * ready, a terminal failure claims it as failed — both queue exactly one
 * notification_outbox push that onesignal-dispatch sends. A row the app
 * finished or the reader cancelled meanwhile is never claimed.
 *
 * The 200 body is the whole PGN snapshot; only its status and
 * x-game-count header are read, then the body is dropped unread.
 *
 * Authenticates with the dispatcher's stream token, so it stays behind
 * `verify_jwt = false` like every function here.
 */
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  pendingDownloadFromRow,
  planDownloadPoll,
  type PendingDownload,
  type PollResult,
} from "./plan.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
  Deno.env.get("SERVICE_ROLE_KEY") ??
  "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const GAMEBASE_PROXY_URL = Deno.env.get("GAMEBASE_PROXY_URL") ??
  (SUPABASE_URL ? `${SUPABASE_URL}/functions/v1/gamebase-proxy` : "");
if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY || !SUPABASE_ANON_KEY || !GAMEBASE_PROXY_URL) {
  throw new Error("Missing Supabase environment variables.");
}

const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
  auth: { persistSession: false },
});

const ROWS_PER_RUN = 100;
/** One poll is a status check; what is left waits five minutes. */
const READ_BUDGET_MS = 90_000;
const POLL_TIMEOUT_MS = 15_000;
const USER_AGENT = "ChessEver/1.0 (+https://chessever.com; prep download check)";
const jsonHeaders = { "Content-Type": "application/json" };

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

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: jsonHeaders });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method Not Allowed", { status: 405 });
  }
  const token = await streamToken();
  if (!token || req.headers.get("x-stream-token") !== token) {
    return new Response("Unauthorized", { status: 401 });
  }

  const { data, error } = await supabase.rpc("prep_downloads_to_check", {
    p_limit: ROWS_PER_RUN,
  });
  if (error) {
    console.error(`[prep-download-check] lookup failed: ${error.message}`);
    return json({ error: "lookup_failed" }, 500);
  }
  const rows = ((data ?? []) as Record<string, unknown>[])
    .flatMap((raw) => {
      const row = pendingDownloadFromRow(raw);
      return row ? [row] : [];
    });
  if (rows.length === 0) return json({ downloads: 0 });

  const deadline = Date.now() + READ_BUDGET_MS;
  const counts = { preparing: 0, ready: 0, failed: 0, later: 0, raced: 0 };
  for (const row of rows) {
    if (Date.now() > deadline) break;
    counts[await settle(row)]++;
  }
  return json({ downloads: rows.length, ...counts });
});

/** Polls one row's snapshot and records what the poll means. */
async function settle(
  row: PendingDownload,
): Promise<"preparing" | "ready" | "failed" | "later" | "raced"> {
  const poll = await pollSnapshot(row);
  const action = planDownloadPoll(row, poll, Date.now());
  try {
    switch (action.kind) {
      case "touch": {
        const { error } = await supabase.rpc(
          "touch_prep_download_progress",
          {
            p_id: row.id,
            p_prepared_games: action.preparedGames,
            p_expected_games: action.expectedGames,
            // Sent only when the server reported them, so this function
            // also runs against a database without the months columns.
            ...(action.monthsDone != null && action.monthsTotal != null
              ? {
                p_months_done: action.monthsDone,
                p_months_total: action.monthsTotal,
              }
              : {}),
          },
        );
        if (error) throw new Error(error.message);
        return "preparing";
      }
      case "later": {
        // Still stamp the poll: the two-minute spacing in
        // prep_downloads_to_check is what keeps overlapping runs apart.
        const { error } = await supabase.rpc(
          "touch_prep_download_progress",
          { p_id: row.id, p_prepared_games: null, p_expected_games: null },
        );
        if (error) throw new Error(error.message);
        return "later";
      }
      case "ready": {
        const { data, error } = await supabase.rpc(
          "claim_prep_download_ready",
          {
            p_id: row.id,
            p_game_count: action.gameCount,
            p_prepared_games: poll.progress?.preparedGames ?? null,
            p_expected_games: poll.progress?.expectedGames ?? null,
          },
        );
        if (error) throw new Error(error.message);
        return data === true ? "ready" : "raced";
      }
      case "failed": {
        const { data, error } = await supabase.rpc(
          "claim_prep_download_failed",
          { p_id: row.id, p_error_code: action.errorCode },
        );
        if (error) throw new Error(error.message);
        return data === true ? "failed" : "raced";
      }
    }
  } catch (error) {
    console.warn(`[prep-download-check] record failed for ${row.id}: ${error}`);
    return "later";
  }
}

/**
 * One snapshot poll through the Gamebase proxy, the same endpoint the app
 * polls: 202 while the server prepares, 200 (header only read) when ready.
 */
async function pollSnapshot(row: PendingDownload): Promise<PollResult> {
  const params = new URLSearchParams({ prepare: "true" });
  if (row.timeControls.length > 0) {
    params.set("timeControls", row.timeControls.join(","));
  }
  if (row.dateFromMs != null) params.set("dateFrom", String(row.dateFromMs));
  if (row.untilMs != null) params.set("until", String(row.untilMs));
  const url =
    `${GAMEBASE_PROXY_URL}/api/player/${row.source}/` +
    `${encodeURIComponent(row.username)}/games.pgn?${params}`;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), POLL_TIMEOUT_MS);
  try {
    const res = await fetch(url, {
      headers: {
        Accept: "application/x-chess-pgn, text/plain, */*",
        "User-Agent": USER_AGENT,
        apikey: SUPABASE_ANON_KEY,
        Authorization: `Bearer ${SUPABASE_ANON_KEY}`,
      },
      signal: controller.signal,
    });
    if (res.status === 200) {
      const gameCount = intHeader(res.headers.get("x-game-count"));
      await res.body?.cancel();
      return { status: 200, gameCount, progress: null };
    }
    if (res.status === 202) {
      return { status: 202, gameCount: null, progress: await readProgress(res) };
    }
    await res.body?.cancel();
    return { status: res.status, gameCount: null, progress: null };
  } catch (error) {
    console.warn(
      `[prep-download-check] poll failed for ${row.source}/${row.username}: ${error}`,
    );
    return { status: 0, gameCount: null, progress: null };
  } finally {
    clearTimeout(timer);
  }
}

function intHeader(value: string | null): number | null {
  if (value == null) return null;
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 ? Math.trunc(n) : null;
}

/** The 202 body's progress counts, read defensively. */
async function readProgress(
  res: Response,
): Promise<PollResult["progress"]> {
  try {
    const body = await res.json() as { progress?: unknown };
    const progress = body?.progress;
    if (!progress || typeof progress !== "object") return null;
    const p = progress as Record<string, unknown>;
    const count = (value: unknown): number | null =>
      typeof value === "number" && Number.isFinite(value) && value >= 0
        ? Math.trunc(value)
        : null;
    return {
      preparedGames: count(p.preparedGameCount),
      expectedGames: count(p.expectedGameCount),
      monthsDone: count(p.monthsDone),
      monthsTotal: count(p.monthsTotal),
    };
  } catch {
    return null;
  }
}
