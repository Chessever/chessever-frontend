import { compactPushData, handoffNotification } from "./notification_handoff.ts";
import { HISTORICAL_EVENT_TYPES } from "./historical_guard.ts";
import {
  isMirrorSection,
  speaksForEventStars,
  suppressCombinedMirror,
} from "./combined_section.ts";
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  favoriteNamesForBoard,
  groupFavoriteBoardCopy,
} from "./favorite_copy.ts";
import { collectionStarRecipients } from "./collection_subscribers.ts";
import {
  authorPublicationFromPayload,
  authorPublishedCopy,
  authorStarId,
  authorStarRecipients,
} from "./collection_author_copy.ts";
import {
  collectionGamesAddedCopy,
  collectionGamesPushFromPayload,
} from "./collection_copy.ts";
import {
  prepDownloadCopy,
  prepDownloadPushFromPayload,
  prepGamesAddedCopy,
  prepGamesPushFromPayload,
} from "./prep_copy.ts";
import {
  smartEventDigestCopy,
  smartEventDigestFromPayload,
  smartEventLiveCopy,
  smartEventLiveFromPayload,
} from "./smart_event_copy.ts";
import {
  repertoireDigestCopy,
  repertoireDigestFromPayload,
  repertoireFeaturedFromPayload,
  repertoireLiveCopy,
  repertoireLiveFromPayload,
} from "./repertoire_copy.ts";
import { timezoneFromOneSignalUser } from "./user_timezone.ts";
import {
  collectFavoriteMatches,
  FAVORITE_MATCH_PAGE,
} from "./favorite_match.ts";
import {
  type AlertChoice,
  alertChoiceFor,
  boardsForFavorite,
  coveredBoardsByUser,
  filterGameStartedPlayerRecipients,
  gameStartWindowFamily,
  indexRoundBoards,
  planRoundStartBoards,
  preferencesAfterChoices,
  type RoundBoard,
  type RoundBoardRow,
  splitRoundRecipients,
  usersCoveredForBoard,
} from "./player_game_recipients.ts";
import {
  hasRepeatedPair,
  headsUpBoardScope,
  headsUpReaders,
  isMatchPlayRound,
  type KnockoutFacts,
  knockoutFactsFromTour,
  liveBoardIds,
  readersWithLiveFavorite,
  roundStartBoardScope,
} from "./match_play.ts";
import { chunk, packForUrlBudget } from "./postgrest_in.ts";
import { pushImageUrl } from "./push_image.ts";
import {
  describeError,
  isTransientError,
  type PostgrestResult,
  runQuery,
  runQuerySettled,
} from "./transient.ts";

type OutboxItem = {
  id: string;
  event_type: string;
  game_id: string | null;
  round_id: string | null;
  tour_id: string | null;
  group_broadcast_id: string | null;
  payload: Record<string, unknown>;
  status: string;
  attempts: number;
  not_before: string;
  created_at: string;
};

type GameRow = {
  id: string;
  tour_id: string | null;
  player_white: string | null;
  player_black: string | null;
  player_fide_ids: number[] | null;
  fen: string | null;
  players: Record<string, unknown>[] | null;
  status: string | null;
  last_move: string | null;
  last_move_time: string | null;
  last_clock_white: number | null;
  last_clock_black: number | null;
};

type RoundGameRow = RoundBoardRow;

type RoundRow = {
  id: string;
  tour_id: string | null;
  name: string | null;
  starts_at: string | null;
};

type TourRow = {
  id: string;
  name: string | null;
  slug: string | null;
  group_broadcast_id: string | null;
  is_mirror: boolean | null;
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
  Deno.env.get("SERVICE_ROLE_KEY") ??
  "";
const ONESIGNAL_APP_ID = Deno.env.get("ONESIGNAL_APP_ID") ?? "";
const ONESIGNAL_REST_API_KEY = Deno.env.get("ONESIGNAL_REST_API_KEY") ?? "";

if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
  throw new Error("Missing Supabase environment variables.");
}
if (!ONESIGNAL_APP_ID || !ONESIGNAL_REST_API_KEY) {
  throw new Error("Missing OneSignal environment variables.");
}

const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
  auth: { persistSession: false },
});

const jsonHeaders = { "Content-Type": "application/json" };
const CLAIM_PAGE = 25;
const INVOCATION_DEADLINE_MS = 120_000;
const STOP_CLAIMING_WITH_MS = 20_000;
const ONESIGNAL_EXTERNAL_ID_CHUNK_SIZE = 1000;
const ONESIGNAL_SUBSCRIPTION_ID_CHUNK_SIZE = 20000;
const dispatchTokenCache: { token: string | null; expiresAtMs: number } = {
  token: null,
  expiresAtMs: 0,
};

let invocationDeadlineMs = 0;

function remainingInvocationMs(): number {
  return invocationDeadlineMs - Date.now();
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method Not Allowed", { status: 405 });
  }
  const requiredToken = await resolveDispatchToken();
  const providedToken = req.headers.get("x-stream-token");
  if (providedToken !== requiredToken) {
    return new Response("Unauthorized", { status: 401 });
  }

  invocationDeadlineMs = Date.now() + INVOCATION_DEADLINE_MS;
  const claimPage = await resolveClaimPage(req);
  const results: Array<Record<string, unknown>> = [];

  // Keep claiming until the queue is empty or this isolate is out of time.
  // A page is a work unit, not a product max. Remaining due rows are handed
  // to the next invocation via pg_net (dispatch_notification_now).
  while (remainingInvocationMs() > STOP_CLAIMING_WITH_MS) {
    const items = await claimPending(claimPage);
    if (items.length === 0) break;
    results.push(...await processClaimedItems(items));
  }

  let continued = false;
  try {
    const due = await runQuery<boolean>(
      "Due work check",
      () => supabase.rpc("outbox_has_due_work"),
    );
    if (due) {
      continued = true;
      await runQuery(
        "Kick next dispatch",
        () => supabase.rpc("dispatch_notification_now"),
      );
    }
  } catch (error) {
    console.error(
      `[onesignal-dispatch] continue-kick failed: ${describeError(error)}`,
    );
  }

  // SEND-AND-FORGET: purge clock-ping refresh rows that are already done so they
  // never accumulate. The ~1s clock ping makes this run every second, so a
  // clock_ping row lives only for the one invocation that dispatches it. Real
  // move/finish rows keep their 'sent' record for audit/dedupe.
  try {
    await supabase
      .from("notification_outbox")
      .delete()
      .like("dedupe_key", "clock_ping%")
      .in("status", ["sent", "skipped", "failed"]);
  } catch (_err) {
    // Non-fatal — the 6h cleanup cron is the backstop.
  }

  return new Response(
    JSON.stringify({
      processed: results.length,
      continued,
      results,
    }),
    { headers: jsonHeaders },
  );
});

async function resolveDispatchToken(): Promise<string> {
  const now = Date.now();
  if (dispatchTokenCache.expiresAtMs > now && dispatchTokenCache.token) {
    return dispatchTokenCache.token;
  }

  const { data, error } = await supabase.rpc("get_vault_secret", {
    secret_name: "live_dispatch_token",
  });

  if (error) {
    throw new Error(`Dispatch token lookup failed: ${error.message}`);
  }

  const vaultToken = typeof data === "string" && data.length > 0 ? data : null;
  if (!vaultToken) {
    throw new Error("Dispatch token is not configured");
  }
  dispatchTokenCache.token = vaultToken;
  dispatchTokenCache.expiresAtMs = now + 60_000;
  return vaultToken;
}

async function resolveClaimPage(req: Request): Promise<number> {
  try {
    const body = await req.json();
    const requested = body?.limit;
    if (typeof requested === "number" && Number.isFinite(requested)) {
      const normalized = Math.trunc(requested);
      if (normalized >= 1) return normalized;
    }
  } catch (_error) {
    // Empty / non-JSON body: drain with the default page.
  }
  return CLAIM_PAGE;
}

async function claimPending(limit: number): Promise<OutboxItem[]> {
  // Retrying a claim whose response was lost is safe: the rows it moved to
  // 'processing' are orphaned, and requeue_stuck_notification_outbox hands
  // them back within a minute. The retry simply claims the next batch.
  const data = await runQuery<OutboxItem[]>(
    "Outbox claim",
    () => supabase.rpc("claim_notification_outbox_batch", { p_limit: limit }),
  );
  return data ?? [];
}

const STALE_THRESHOLD_MS = 60 * 60 * 1000; // 1 hour
const ROUND_START_RETRY_DELAY_MS = 10 * 1000;

// A claimed batch used to be walked one item at a time. Rounds start on the
// hour together, so a burst put the last board of the last event minutes behind
// the first — the whole point of a start alert is that it is not late.
//
// Items that share a round also share dedupe state (the grouped-round-start
// lookup, the game_start windows), so they stay strictly ordered relative to
// each other. Only independent rounds overlap.
const DISPATCH_CONCURRENCY = 6;

function dispatchGroupKey(item: OutboxItem): string {
  return item.round_id ?? item.game_id ?? item.id;
}

async function processClaimedItems(items: OutboxItem[]) {
  const groups = new Map<string, OutboxItem[]>();
  for (const item of items) {
    const key = dispatchGroupKey(item);
    const bucket = groups.get(key);
    if (bucket) bucket.push(item);
    else groups.set(key, [item]);
  }

  const queue = [...groups.values()];
  const results: Array<Record<string, unknown>> = [];
  let cursor = 0;

  async function drainQueue() {
    while (cursor < queue.length) {
      const group = queue[cursor++];
      for (const item of group) {
        results.push(await processItem(item));
      }
    }
  }

  const workers = Math.min(DISPATCH_CONCURRENCY, queue.length);
  await Promise.all(Array.from({ length: workers }, () => drainQueue()));
  return results;
}

/** Reserve the all-user round message before follower targeting or grouped dedupe.
 * Database acceptance is durable, including the wait for fresh standings.
 * Failures retry the outbox item; never send a competing follower alert.
 * Owned by chessever-admin-portal (integrations/onesignal-dispatch); kept
 * here so a deploy from this repo never drops it.
 */
async function reserveTournamentNotification(outboxId: string): Promise<boolean> {
  const reserved = await runQuery<boolean>(
    "Tournament broadcast reservation",
    () =>
      supabase.rpc("chessever_admin_tournaments", {
        operation: "observe",
        input: { outboxId },
      }),
  );
  return reserved === true;
}

async function processItem(item: OutboxItem) {
  // Keep targeting and outbox semantics intact; switch only the transport.
  // Once handed off, an outbox "sent" row means durably accepted by our service.
  const sendOneSignal = async (userIds: string[], notification: NotificationPayload) => {
    const enabled = Deno.env.get("NOTIFICATION_SERVICE_ENABLED") === "true";
    const internal = new Set((Deno.env.get("NOTIFICATION_SERVICE_INTERNAL_USER_IDS") ?? "").split(",").map(id => id.trim()).filter(Boolean));
    const live = Deno.env.get("NOTIFICATION_SERVICE_MODE") === "live";
    const migrated = enabled ? userIds.filter(id => live || internal.has(id)) : [];
    const legacy = userIds.filter(id => !migrated.includes(id));
    if (migrated.length) {
      await handoffNotification(Deno.env.get("NOTIFICATION_SERVICE_URL") ?? "",
        Deno.env.get("NOTIFICATION_SERVICE_SECRET") ?? "", item.id, migrated, notification,
        notificationCollapseId(notification));
    }
    if (legacy.length) {
      await sendLegacyOneSignal(legacy, { ...notification, data: compactPushData(notification.data) });
    }
  };

  // Skip stale items to prevent sending outdated notifications
  const createdAt = new Date(item.created_at);
  if (Date.now() - createdAt.getTime() > STALE_THRESHOLD_MS) {
    await markSkipped(item.id, "stale");
    return { id: item.id, status: "skipped", reason: "stale" };
  }

  try {
    // A smart event's push is about its own games, never a tournament's.
    if (item.event_type === "smart_event_digest") {
      return await sendSmartEventDigest(item, sendOneSignal);
    }
    if (item.event_type === "smart_event_live") {
      return await sendSmartEventLive(item, sendOneSignal);
    }
    if (item.event_type === "repertoire_digest") {
      return await sendRepertoireDigest(item, sendOneSignal);
    }
    if (item.event_type === "repertoire_live") {
      return await sendRepertoireLive(item, sendOneSignal);
    }
    // Sends nothing: caches readers' timezones for the evening push above.
    if (item.event_type === "user_timezone_refresh") {
      return await refreshUserTimezones(item);
    }

    const context = await buildContext(item);
    if (HISTORICAL_EVENT_TYPES.has(item.event_type)) {
      // Same DB policy as the producer also protects queued/manual replay rows.
      const reason = await runQuery<string>("Historical notification guard", () =>
        supabase.rpc("notification_replay_reason", {
          p_round_id: item.round_id ?? context.round?.id ?? null,
          p_tour_id: item.tour_id ?? context.tourId ?? null,
          p_group_id: item.group_broadcast_id ?? context.groupBroadcastId ?? null,
          p_event_type: item.event_type,
          p_origin: typeof item.payload?.notification_origin === "string"
            ? item.payload.notification_origin : null,
        })
      );
      if (reason) {
        await markSkipped(item.id, reason);
        return { id: item.id, status: "skipped", reason };
      }
    }
    if (item.event_type === "round_started") {
      if (!item.round_id) {
        await markSkipped(item.id, "missing_round_id");
        return {
          id: item.id,
          status: "skipped",
          reason: "missing_round_id",
        };
      }
      if (!(await hasRoundWithMoves(item.round_id))) {
        await reschedulePending(item.id, "round_not_live_yet");
        return {
          id: item.id,
          status: "pending",
          reason: "round_not_live_yet",
        };
      }
      if (await reserveTournamentNotification(item.id)) {
        await markSent(item.id);
        return { id: item.id, status: "sent", reason: "tournament_broadcast_reserved" };
      }
      if (await hasSentGroupedRoundStart(item, context)) {
        await markSkipped(item.id, "duplicate_grouped_round_start");
        return {
          id: item.id,
          status: "skipped",
          reason: "duplicate_grouped_round_start",
        };
      }
    }
    if (item.event_type === "round_finished" && await reserveTournamentNotification(item.id)) {
      await markSent(item.id);
      return { id: item.id, status: "sent", reason: "tournament_broadcast_reserved" };
    }
    if (item.event_type === "round_finished" && isMirrorSection(context.tour)) {
      await markSkipped(item.id, "combined_round_results_suppressed");
      return {
        id: item.id,
        status: "skipped",
        reason: "combined_round_results_suppressed",
      };
    }
    // Combined repeats the real sections' boards under new game ids; letting
    // it speak doubles every start, result and heads-up for the same users.
    if (
      suppressCombinedMirror(
        item.event_type,
        context.tour,
        context.sectionTourIds.length,
      )
    ) {
      await markSkipped(item.id, "combined_section_mirror");
      return {
        id: item.id,
        status: "skipped",
        reason: "combined_section_mirror",
      };
    }

    if (item.event_type === "live_game_update") {
      // Live Activity has been fully removed from the app (iOS widget + Android
      // NotificationServiceExtension). Any legacy live_game_update transport row
      // is permanently ignored here — it must never surface as a push.
      await markSkipped(item.id, "live_activity_removed");
      return {
        id: item.id,
        status: "skipped",
        reason: "live_activity_removed",
      };
    }

    if (item.event_type === "call_to_action") {
      const recipients = await resolveCallToActionRecipients();
      if (recipients.length === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      const title = optionalPayloadString(item.payload, "title") ??
        optionalPayloadString(item.payload, "heading") ??
        "ChessEver";
      const body = optionalPayloadString(item.payload, "body") ??
        optionalPayloadString(item.payload, "message");
      if (!body) {
        await markSkipped(item.id, "missing_message");
        return { id: item.id, status: "skipped", reason: "missing_message" };
      }

      const payloadData = isPlainRecord(item.payload?.data)
        ? item.payload.data
        : {};
      await sendOneSignal(recipients, {
        title,
        body,
        url: optionalPayloadString(item.payload, "url"),
        imageUrl: pushImageUrl(item.payload?.image_url),
        data: { ...payloadData, type: "call_to_action" },
        androidChannelId: channelForEvent("call_to_action"),
      });

      await markSent(item.id);
      return { id: item.id, status: "sent", recipients: recipients.length };
    }

    if (item.event_type === "round_started") {
      const rsTimeControl = context.timeControl;
      const roundId = item.round_id ?? context.round?.id ?? "";
      // Match-play knockout round: only boards with a move that are not
      // finished may be called live (plus the boards this row announced
      // before a timeout), and a favorite counts only through such a board
      // or one whose start push already reached the reader. A reader whose
      // players' boards have no move yet is then an event star (event-level
      // copy) or nobody; their player's board raises its own game_started at
      // its first move. Null everywhere else.
      const liveBoardScope = roundStartBoardScope(
        context.matchPlay,
        context.matchPlayLiveBoards,
        readRoundStartProgress(item).boards_sent ?? [],
      );
      // Match-play reads the windows of every favorite reader first, so a
      // reader already told about their player's board stays off the event
      // path. Elsewhere they are read after the split, as before.
      const matchPlayCovered = liveBoardScope
        ? await fetchGameStartWindows(roundId, [...context.playerUserIds])
        : null;
      const roundStartPlayerUserIds = liveBoardScope
        ? readersWithLiveFavorite(
          context.playerUserIds,
          context.playerFavoriteMap,
          boardsForFavorite(context.playerGameIds),
          liveBoardScope,
          matchPlayCovered ?? new Map(),
        )
        : context.playerUserIds;
      const { playerRecipients, eventRecipients } = await filterRoundRecipients(
        context.eventUserIds,
        roundStartPlayerUserIds,
        rsTimeControl,
        context.choicesApplied,
      );

      if (playerRecipients.length === 0 && eventRecipients.length === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      const eventName = context.displayEventName ?? context.eventName ??
        "Live chess";
      const roundName = context.round?.name ?? "";
      const title = buildEventHeader(eventName, roundName) ?? eventName;

      // Boards a game_started row (or an earlier pass of this row) already
      // announced to each user. Only those boards are skipped for them: their
      // other favorites' boards in this round still go out.
      const coveredBoards = matchPlayCovered ??
        await fetchGameStartWindows(roundId, playerRecipients);
      const reachedPlayerRecipients = new Set<string>();

      // One notification PER BOARD for player-favorite users.
      //
      // A favorite's start alert has to mirror its finish alert: favorite two
      // players on two boards and you get two "… : result" pushes at the end,
      // so you must get two "… is live." pushes at the start. Grouping by the
      // user's whole favorite set instead ("X and Y are live.") collapsed every
      // board a user cared about into a single push, and split the audience of
      // one board across dozens of tiny sends — Saint Louis R4 sent 40 separate
      // notifications where 5 boards were starting.
      //
      // Wording and payload match game_started exactly, so the same board reads
      // the same whichever row wins the race to dispatch it.
      if (playerRecipients.length > 0) {
        const { boardBatches, unresolved, reached } = planRoundStartBoards({
          playerRecipients,
          favoriteNames: context.playerFavoriteMap,
          playerGameIds: context.playerGameIds,
          roundBoards: context.roundBoards,
          liveBoardScope,
          coveredBoards,
        });
        for (const userId of reached) reachedPlayerRecipients.add(userId);

        const progress = readRoundStartProgress(item);
        const sentBoards = new Set(progress.boards_sent ?? []);

        for (const [gameId, userIds] of boardBatches) {
          if (sentBoards.has(gameId)) continue;
          if (remainingInvocationMs() < STOP_CLAIMING_WITH_MS) {
            await saveRoundStartProgress(item, {
              ...progress,
              boards_sent: [...sentBoards],
            });
            await reschedulePending(item.id, "round_start_continue");
            return {
              id: item.id,
              status: "pending",
              reason: "round_start_continue",
              boards_sent: sentBoards.size,
            };
          }
          const board = context.roundBoards.get(gameId);
          // Unreachable: gameIds were filtered against roundBoards above.
          if (!board) continue;
          const fallback = {
            title,
            body: `${formatPlayerName(board.white)} vs ${
              formatPlayerName(board.black)
            } is live.`,
          };
          const copyGroups = groupFavoriteBoardCopy(
            userIds,
            context.playerFavoriteMap,
            {
              board,
              eventType: "game_started",
              eventHeader: title,
              fallback,
            },
          );
          for (const group of copyGroups) {
            await sendOneSignal(group.userIds, {
              ...group.copy,
              url: null,
              // Board-level payload: tapping opens that game (deep_link_service
              // routes `game_started` by game_id) and the push collapses per
              // board instead of once per round.
              data: {
                ...buildRoundStartedNotificationData(context, roundId),
                type: "game_started",
                game_id: gameId,
              },
              androidChannelId: channelForEvent("round_started"),
            });
          }
          // Per board, right after its send: the game_started row for this
          // board then skips exactly these users, and a continuation of this
          // row after a timeout skips it too.
          await recordGameStartWindow(userIds, roundId, gameId);
          sentBoards.add(gameId);
        }

        // Fallback for player-favorite users whose favorites resolve to no
        // paired board this round (unnamed pairing, bye) — they still matched
        // playerUserIds, so send the event-level template rather than nothing.
        if (unresolved.length > 0 && !progress.unresolved_sent) {
          const template = pickTemplate(ROUND_STARTED_EVENT, roundId);
          const filled = fillTemplate(template, { e: eventName, r: roundName });
          await sendOneSignal(unresolved, {
            title: filled.title,
            body: filled.body,
            url: null,
            data: buildRoundStartedNotificationData(context, roundId),
            androidChannelId: channelForEvent("round_started"),
          });
          progress.unresolved_sent = true;
        }

        progress.boards_sent = [...sentBoards];
        await saveRoundStartProgress(item, progress);
      }

      // Event-only recipients (starred event, no favorites playing)
      const progressAfterWindows = readRoundStartProgress(item);
      if (eventRecipients.length > 0 && !progressAfterWindows.event_sent) {
        const template = pickTemplate(ROUND_STARTED_EVENT, roundId);
        const filled = fillTemplate(template, { e: eventName, r: roundName });
        await sendOneSignal(eventRecipients, {
          title: filled.title,
          body: filled.body,
          url: null,
          data: buildRoundStartedNotificationData(context, roundId),
          androidChannelId: channelForEvent("round_started"),
        });
        await saveRoundStartProgress(item, {
          ...progressAfterWindows,
          event_sent: true,
        });
      }

      await markSent(item.id);
      return {
        id: item.id,
        status: "sent",
        recipients: reachedPlayerRecipients.size + eventRecipients.length,
        ...(liveBoardScope ? { match_play: true } : {}),
      };
    }

    if (item.event_type === "round_heads_up") {
      const roundId = item.round_id ?? context.round?.id ?? "";
      const eventName = context.eventName ?? "Live chess";
      const roundName = context.round?.name ?? "";
      const leadMinutes = (item.payload?.lead_minutes as number) ?? 30;
      const timeStr = `~${leadMinutes} min`;

      // Only send to users whose preferred lead time and time-control filter match.
      const huTimeControl = context.timeControl;
      // Match-play knockout round of several matches: name only players of
      // the matches starting now (match_play.ts headsUpBoardScope). SCC XI
      // R16 named eight matches; one was played. A reader with no such
      // favorite takes the event path when they star the event, and gets
      // nothing otherwise. The very same set and names everywhere else,
      // including a round of one match (EWC Grand Final).
      const headsUp = headsUpReaders(
        context.matchPlayHeadsUpBoards,
        context.playerUserIds,
        context.playerFavoriteMap,
        boardsForFavorite(context.playerGameIds),
      );
      const { playerRecipients, eventRecipients: headsUpEventRecipients } =
        await filterHeadsUpRecipients(
          context.eventUserIds,
          headsUp.playerUserIds,
          leadMinutes,
          huTimeControl,
          context.choicesApplied,
        );
      let eventRecipients = headsUpEventRecipients;
      if (
        eventRecipients.length > 0 &&
        !(await speaksForEventStarsAtStart(roundId, context))
      ) {
        eventRecipients = [];
      }

      if (playerRecipients.length === 0 && eventRecipients.length === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      const headsUpData = {
        type: "round_heads_up",
        round_id: roundId,
        tour_id: context.tourId ?? null,
        group_broadcast_id: context.groupBroadcastId ?? null,
      };

      // Per-user combined messages — Scenario A/B/C (same logic as round_started).
      // A (1 fav): "Carlsen at the board in ~30 min"
      // B (2 favs): "Carlsen & Caruana in ~30 min."
      // C (3+ favs): "Carlsen, Caruana & 1 more in ~30 min."
      if (playerRecipients.length > 0) {
        const msgGroups = new Map<
          string,
          { recipients: string[]; title: string; body: string }
        >();
        const ungrouped: string[] = [];

        for (const uid of playerRecipients) {
          const favs = headsUp.favoriteNames.get(uid) ?? [];
          if (favs.length === 0) {
            ungrouped.push(uid);
            continue;
          }

          let title: string;
          let body: string;

          if (favs.length === 1) {
            const template = pickTemplate(ROUND_HEADS_UP_PLAYER, roundId);
            const msg = fillTemplate(template, {
              p: extractLastName(favs[0]),
              e: eventName,
              r: roundName,
              t: timeStr,
            });
            title = msg.title;
            body = msg.body;
          } else if (favs.length === 2) {
            title = buildEventHeader(eventName, roundName) ?? eventName;
            body = `${extractLastName(favs[0])} & ${
              extractLastName(favs[1])
            } in ${timeStr}.`;
          } else {
            title = buildEventHeader(eventName, roundName) ?? eventName;
            const [a, b] = favs.slice(0, 2).map(extractLastName);
            body = `${a}, ${b} & ${favs.length - 2} more in ${timeStr}.`;
          }

          const key = `${title}|${body}`;
          if (!msgGroups.has(key)) {
            msgGroups.set(key, { recipients: [], title, body });
          }
          msgGroups.get(key)!.recipients.push(uid);
        }

        for (const { recipients, title, body } of msgGroups.values()) {
          await sendOneSignal(recipients, {
            title,
            body,
            url: null,
            data: headsUpData,
            androidChannelId: channelForEvent("round_heads_up"),
          });
        }

        // Fallback for users with no resolved favorite in this round.
        if (ungrouped.length > 0) {
          const template = pickTemplate(ROUND_HEADS_UP_EVENT, roundId);
          const { title, body } = fillTemplate(template, {
            e: eventName,
            r: roundName,
            t: timeStr,
          });
          await sendOneSignal(ungrouped, {
            title,
            body,
            url: null,
            data: headsUpData,
            androidChannelId: channelForEvent("round_heads_up"),
          });
        }
      }

      if (eventRecipients.length > 0) {
        const template = pickTemplate(ROUND_HEADS_UP_EVENT, roundId);
        const { title, body } = fillTemplate(template, {
          e: eventName,
          r: roundName,
          t: timeStr,
        });
        await sendOneSignal(eventRecipients, {
          title,
          body,
          url: null,
          data: headsUpData,
          androidChannelId: channelForEvent("round_heads_up"),
        });
      }

      await markSent(item.id);
      return {
        id: item.id,
        status: "sent",
        recipients: playerRecipients.length + eventRecipients.length,
        ...(context.matchPlay ? { match_play: true } : {}),
      };
    }

    if (item.event_type === "collection_games_added") {
      const slug = optionalPayloadString(item.payload, "slug");
      if (!slug) {
        await markSkipped(item.id, "missing_collection_slug");
        return {
          id: item.id,
          status: "skipped",
          reason: "missing_collection_slug",
        };
      }

      const subscriberIds = await resolveCollectionSubscribers(slug);
      if (subscriberIds.length === 0) {
        await markSkipped(item.id, "no_subscribers");
        return { id: item.id, status: "skipped", reason: "no_subscribers" };
      }

      const eligible = await filterCollectionRecipients(subscriberIds);
      if (eligible.length === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      const push = collectionGamesPushFromPayload(item.payload);
      const copy = collectionGamesAddedCopy(push);
      await sendOneSignal(eligible, {
        title: copy.title,
        body: copy.body,
        url: null,
        // Strings only: FCM data carries nothing else. The app names the
        // count again when the collection opens.
        data: {
          type: "collection_games_added",
          collection_slug: slug,
          ...(push.title.trim() ? { collection_title: push.title.trim() } : {}),
          ...(push.added !== null ? { added: String(push.added) } : {}),
        },
        androidChannelId: channelForEvent("collection_games_added"),
      });

      await markSent(item.id);
      return { id: item.id, status: "sent", recipients: eligible.length };
    }

    if (item.event_type === "collection_author_published") {
      const publication = authorPublicationFromPayload(item.payload);
      if (!publication.slug || publication.authors.length === 0) {
        await markSkipped(item.id, "missing_collection_author");
        return {
          id: item.id,
          status: "skipped",
          reason: "missing_collection_author",
        };
      }

      const starred = await resolveAuthorStarRecipients(publication.authors);
      if (starred.size === 0) {
        await markSkipped(item.id, "no_subscribers");
        return { id: item.id, status: "skipped", reason: "no_subscribers" };
      }

      // Same switches as a starred collection's new games.
      const eligible = new Set(
        await filterCollectionRecipients([...starred.keys()]),
      );
      if (eligible.size === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      // Readers who starred the same authors get the same words.
      const groups = new Map<string, { names: string[]; users: string[] }>();
      for (const [user, names] of starred) {
        if (!eligible.has(user)) continue;
        const key = names.join("\u0000");
        const group = groups.get(key) ?? { names, users: [] };
        group.users.push(user);
        groups.set(key, group);
      }
      for (const group of groups.values()) {
        const copy = authorPublishedCopy(publication, group.names);
        await sendOneSignal(group.users, {
          title: copy.title,
          body: copy.body,
          url: null,
          data: {
            type: "collection_author_published",
            collection_slug: publication.slug,
            ...(publication.title ? { collection_title: publication.title } : {}),
          },
          androidChannelId: channelForEvent("collection_author_published"),
        });
      }

      await markSent(item.id);
      return { id: item.id, status: "sent", recipients: eligible.size };
    }

    if (item.event_type === "prep_games_added") {
      const userId = optionalPayloadString(item.payload, "user_id");
      const profileId = optionalPayloadString(item.payload, "profile_id");
      if (!userId || !profileId) {
        await markSkipped(item.id, "missing_prep_profile");
        return {
          id: item.id,
          status: "skipped",
          reason: "missing_prep_profile",
        };
      }

      // The star may have come off between the check and this send.
      if (!await isPrepProfileWatched(userId, profileId)) {
        await markSkipped(item.id, "not_starred");
        return { id: item.id, status: "skipped", reason: "not_starred" };
      }

      const eligible = await filterPrepRecipients([userId]);
      if (eligible.length === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      const added = Number(item.payload?.added);
      const push = prepGamesPushFromPayload(item.payload);
      const copy = prepGamesAddedCopy(push);
      await sendOneSignal(eligible, {
        title: copy.title,
        body: copy.body,
        url: null,
        // Strings only: FCM data carries nothing else.
        data: {
          type: "prep_games_added",
          prep_profile_id: profileId,
          added: String(
            Number.isFinite(added) && added > 0 ? Math.trunc(added) : 1,
          ),
          // Named on a device that does not hold the profile.
          ...(push.profileName.trim()
            ? { profile_name: push.profileName.trim() }
            : {}),
        },
        androidChannelId: channelForEvent("prep_games_added"),
      });

      await markSent(item.id);
      return { id: item.id, status: "sent", recipients: eligible.length };
    }

    if (
      item.event_type === "prep_download_finished" ||
      item.event_type === "prep_download_failed"
    ) {
      const userId = optionalPayloadString(item.payload, "user_id");
      const profileId = optionalPayloadString(item.payload, "profile_id");
      if (!userId || !profileId) {
        await markSkipped(item.id, "missing_prep_download");
        return {
          id: item.id,
          status: "skipped",
          reason: "missing_prep_download",
        };
      }

      // The reader asked for this download themselves, so no star has to
      // stand: only the master push switch gates it.
      const eligible = await filterDownloadRecipients([userId]);
      if (eligible.length === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      const failed = item.event_type === "prep_download_failed";
      const push = prepDownloadPushFromPayload(item.payload, failed);
      const copy = prepDownloadCopy(push);
      await sendOneSignal(eligible, {
        title: copy.title,
        body: copy.body,
        url: null,
        data: {
          type: item.event_type,
          prep_profile_id: profileId,
          ...(push.profileName.trim()
            ? { profile_name: push.profileName.trim() }
            : {}),
          ...(!failed && push.games > 0 ? { games: String(push.games) } : {}),
          ...(push.errorCode ? { error_code: push.errorCode } : {}),
        },
        androidChannelId: channelForEvent(item.event_type),
      });

      await markSent(item.id);
      return { id: item.id, status: "sent", recipients: eligible.length };
    }

    if (item.event_type.startsWith("book_")) {
      const folderId = item.payload?.folder_id as string;
      if (!folderId) {
        await markSkipped(item.id, "missing_folder_id");
        return { id: item.id, status: "skipped", reason: "missing_folder_id" };
      }

      const subscriberIds = await resolveRecursiveBookSubscribers(folderId);
      if (subscriberIds.length === 0) {
        await markSkipped(item.id, "no_subscribers");
        return { id: item.id, status: "skipped", reason: "no_subscribers" };
      }

      const eligible = await filterBookUpdateRecipients(subscriberIds);
      if (eligible.length === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      const folderName = (item.payload?.folder_name as string) ?? "a book";
      const gameTitle = (item.payload?.game_title as string) ?? "a game";
      const ownerName = (item.payload?.owner_display_name as string) ??
        "Someone";

      let body = "";
      switch (item.event_type) {
        case "book_game_added":
          body = `${ownerName} added "${gameTitle}"`;
          break;
        case "book_game_updated":
          body = `${ownerName} updated "${gameTitle}"`;
          break;
        case "book_game_removed":
          body = `${ownerName} removed "${gameTitle}"`;
          break;
        case "book_folder_added":
          body = `${ownerName} added sub-database "${gameTitle}"`;
          break;
        case "book_folder_updated":
          body = `${ownerName} updated sub-database "${gameTitle}"`;
          break;
        case "book_folder_removed":
          body = `${ownerName} removed sub-database "${gameTitle}"`;
          break;
      }

      if (!body) {
        await markSkipped(item.id, "unsupported_book_event");
        return {
          id: item.id,
          status: "skipped",
          reason: "unsupported_book_event",
        };
      }

      await sendOneSignal(eligible, {
        title: folderName,
        body,
        url: `https://chessever.com/databases/${folderId}`,
        data: {
          type: item.event_type,
          folder_id: folderId,
          analysis_id: item.payload?.analysis_id,
        },
        androidChannelId: ANDROID_CHANNELS.general,
      });

      await markSent(item.id);
      return { id: item.id, status: "sent", recipients: eligible.length };
    }

    // --- round_finished: one results digest per round, event-starred users only ---
    // Anti-spam guarantees:
    //   1. DB trigger uses ON CONFLICT (dedupe_key) DO NOTHING → max 1 outbox row per round.
    //   2. Only eventRecipients receive this — player-fav users already got
    //      individual game_finished pushes for each game they follow.
    //   3. Muted users are already stripped by resolveRecipients() above.
    //   4. Requires favorite_event_alerts opt-in (handled by filterRoundRecipients).
    //   5. Dual-channel users (star + player fav in round) still get the results
    //      digest: pass an empty player set so they are not demoted out of
    //      eventRecipients by filterRoundRecipients.
    if (item.event_type === "round_finished") {
      const rfTimeControl = context.timeControl;
      const { eventRecipients } = await filterRoundRecipients(
        context.eventUserIds,
        new Set<string>(),
        rfTimeControl,
        context.choicesApplied,
      );

      if (eventRecipients.length === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      const roundId = item.round_id ?? context.round?.id ?? "";
      const eventName = context.eventName ?? "Chess";
      const roundName = context.round?.name ?? "";

      // Title clearly signals results, not a new round starting.
      const title = roundName
        ? `${eventName} - ${roundName} Results`
        : `${eventName} Results`;

      // Results are embedded in the payload by the DB trigger.
      const rawResults =
        (item.payload?.results as Array<Record<string, unknown>>) ?? [];
      const results = rawResults.map((r) => ({
        white: (r.white as string) ?? "White",
        black: (r.black as string) ?? "Black",
        status: (r.status as string) ?? "*",
        boardNr: (r.board_nr as number | null) ?? null,
      }));

      const body = results.length > 0
        ? buildResultsBody(results)
        : "Round results are in.";

      await sendOneSignal(eventRecipients, {
        title,
        body,
        url: null,
        data: {
          type: "round_finished",
          round_id: roundId,
          tour_id: context.tourId ?? null,
          group_broadcast_id: context.groupBroadcastId ?? null,
        },
        androidChannelId: channelForEvent("round_finished"),
      });

      await markSent(item.id);
      return {
        id: item.id,
        status: "sent",
        recipients: eventRecipients.length,
      };
    }

    if (item.event_type === "game_finished") {
      const payload = item.payload ?? {};
      const white = (payload.player_white as string) ??
        context.game?.player_white ?? "White";
      const black = (payload.player_black as string) ??
        context.game?.player_black ?? "Black";
      const status = (payload.status as string) ?? context.game?.status ?? "";
      const result = status || "Game over";

      const allUserIds = new Set([
        ...context.eventUserIds,
        ...context.playerUserIds,
      ]);
      const timeControl = context.timeControl;
      const filteredUserIds = await applyPreferences(
        item.event_type,
        allUserIds,
        context.eventUserIds,
        context.playerUserIds,
        timeControl,
        context.choicesApplied,
      );

      if (filteredUserIds.size === 0) {
        await markSkipped(item.id, "no_recipients");
        return { id: item.id, status: "skipped", reason: "no_recipients" };
      }

      const title = buildEventHeader(context.eventName, context.round?.name) ??
        `${formatPlayerName(white)} vs ${formatPlayerName(black)}`;
      const body = `${formatPlayerName(white)} vs ${
        formatPlayerName(black)
      }: ${result}`;

      const copyGroups = groupFavoriteBoardCopy(
        filteredUserIds,
        context.playerFavoriteMap,
        {
          board: { white, black },
          eventType: "game_finished",
          status,
          eventHeader: buildEventHeader(context.eventName, context.round?.name),
          fallback: { title, body },
        },
      );
      for (const group of copyGroups) {
        await sendOneSignal(group.userIds, {
          ...group.copy,
          url: null,
          data: { type: "game_finished", game_id: item.game_id },
          androidChannelId: channelForEvent("game_finished"),
        });
      }

      await markSent(item.id);
      return {
        id: item.id,
        status: "sent",
        recipients: filteredUserIds.size,
      };
    }

    // Guard: skip game_started if the game already ended before the dispatcher
    // claimed this row. Happens when a game starts and finishes within the
    // 1-minute cron window — prevents "is live" pings for finished games.
    if (
      item.event_type === "game_started" &&
      isGameOverStatus(context.game?.status ?? null)
    ) {
      await markSkipped(item.id, "game_already_finished");
      return {
        id: item.id,
        status: "skipped",
        reason: "game_already_finished",
      };
    }

    const allUserIds = new Set([
      ...context.eventUserIds,
      ...context.playerUserIds,
    ]);
    const gsTimeControl = context.timeControl;
    const filteredUserIds = await applyPreferences(
      item.event_type,
      allUserIds,
      context.eventUserIds,
      context.playerUserIds,
      gsTimeControl,
      context.choicesApplied,
    );

    if (filteredUserIds.size === 0) {
      await markSkipped(item.id, "no_recipients");
      return { id: item.id, status: "skipped", reason: "no_recipients" };
    }

    // For game_started, drop only users whom round_started already told about
    // THIS board. Another favorite's board in the same round is not cover:
    // every favorite's board gets its own start alert.
    if (item.event_type === "game_started" && item.round_id && item.game_id) {
      const windows = await fetchGameStartWindows(
        item.round_id,
        Array.from(filteredUserIds),
      );
      const { keep } = filterGameStartedPlayerRecipients(
        filteredUserIds,
        usersCoveredForBoard(windows, item.game_id),
      );
      filteredUserIds.clear();
      for (const uid of keep) filteredUserIds.add(uid);
    }

    if (filteredUserIds.size === 0) {
      // Honest skip — never markSent with zero recipients (that hid misses).
      await markSkipped(item.id, "no_game_started_recipients");
      return {
        id: item.id,
        status: "skipped",
        reason: "no_game_started_recipients",
      };
    }

    const notification = buildNotification(context, item);
    if (item.event_type === "game_started") {
      const payload = item.payload ?? {};
      const copyGroups = groupFavoriteBoardCopy(
        filteredUserIds,
        context.playerFavoriteMap,
        {
          board: {
            white: (payload.player_white as string) ??
              context.game?.player_white ?? "White",
            black: (payload.player_black as string) ??
              context.game?.player_black ?? "Black",
          },
          eventType: "game_started",
          eventHeader: buildEventHeader(context.eventName, context.round?.name),
          fallback: notification,
        },
      );
      for (const group of copyGroups) {
        await sendOneSignal(group.userIds, { ...notification, ...group.copy });
      }
    } else {
      await sendOneSignal(Array.from(filteredUserIds), notification);
    }

    // Record this board for the users who just got it, so a round_started
    // still waiting for moves does not announce the same board again.
    if (item.event_type === "game_started" && item.round_id && item.game_id) {
      const playerRecipients = Array.from(filteredUserIds).filter(
        (uid) => context.playerUserIds.has(uid),
      );
      if (playerRecipients.length > 0) {
        await recordGameStartWindow(
          playerRecipients,
          item.round_id,
          item.game_id,
        );
      }
    }

    await markSent(item.id);

    return {
      id: item.id,
      status: "sent",
      recipients: filteredUserIds.size,
    };
  } catch (error) {
    // A transient PostgREST hiccup or a OneSignal 5xx used to burn the row
    // permanently on the first try, so the push simply never arrived. Retry
    // instead; every board/round push carries a collapse_id, so a duplicate
    // after a partial send replaces the tray entry rather than stacking a
    // second one.
    //
    // How long we keep trying depends on what failed. A dropped HTTP/2 stream
    // or a gateway 503 resolves on the provider's schedule, so it gets a
    // budget that outlasts a real incident. A bad payload or a query
    // PostgREST rejects never resolves, so it still fails after four claims.
    const transient = isTransientError(error);
    const message = describeError(error);
    if (item.attempts < retryBudgetFor(transient)) {
      await markRetry(item.id, item.attempts, message, transient);
      return {
        id: item.id,
        status: "pending",
        reason: `retry: ${message}`,
        transient,
      };
    }
    await markFailed(item.id, item.attempts, message);
    return { id: item.id, status: "failed", error: message, transient };
  }
}

// Outbox state writes are best-effort: they retry a transient failure
// in-process, then log and move on. Throwing here would re-run the business
// logic above (and re-send) for a row that was already delivered; a row whose
// terminal write was lost is parked in 'processing' and handed back by
// requeue_stuck_notification_outbox instead.
async function persistOutboxState(
  label: string,
  id: string,
  write: () => PromiseLike<PostgrestResult<unknown>>,
) {
  try {
    await runQuery(label, write);
  } catch (error) {
    console.error(
      `[onesignal-dispatch] ${label} for ${id} could not be persisted: ${
        describeError(error, 300)
      }`,
    );
  }
}

type RoundStartProgress = {
  event_sent?: boolean;
  boards_sent?: string[];
  unresolved_sent?: boolean;
};

function readRoundStartProgress(item: OutboxItem): RoundStartProgress {
  const raw = item.payload?.dispatch_progress;
  if (!isPlainRecord(raw)) return {};
  const boards = raw.boards_sent;
  return {
    event_sent: raw.event_sent === true,
    boards_sent: Array.isArray(boards)
      ? boards.filter((id): id is string => typeof id === "string")
      : [],
    unresolved_sent: raw.unresolved_sent === true,
  };
}

async function saveRoundStartProgress(
  item: OutboxItem,
  progress: RoundStartProgress,
) {
  const payload = {
    ...(item.payload ?? {}),
    dispatch_progress: progress,
  };
  item.payload = payload;
  await persistOutboxState("Save round-start progress", item.id, () =>
    supabase
      .from("notification_outbox")
      .update({ payload })
      .eq("id", item.id));
}

async function markSent(id: string) {
  await persistOutboxState("Mark sent", id, () =>
    supabase
      .from("notification_outbox")
      .update({ status: "sent", last_error: null })
      .eq("id", id));
}

async function markSkipped(id: string, reason: string) {
  await persistOutboxState("Mark skipped", id, () =>
    supabase
      .from("notification_outbox")
      .update({ status: "skipped", last_error: reason })
      .eq("id", id));
}

async function reschedulePending(id: string, reason: string) {
  await persistOutboxState("Reschedule pending", id, () =>
    supabase
      .from("notification_outbox")
      .update({
        status: "pending",
        last_error: reason,
        // Waiting is not a failed attempt. Every claim increments attempts, so
        // a round that sits 10 minutes between its outbox row and its first
        // move would otherwise exhaust the error-retry budget before it ever
        // tried to send, and the first transient blip would burn the row.
        attempts: 0,
        not_before: new Date(Date.now() + ROUND_START_RETRY_DELAY_MS)
          .toISOString(),
      })
      .eq("id", id));
}

// Deterministic failures — a bad payload, a OneSignal 4xx, a query PostgREST
// rejects — do not fix themselves: four claims and the row is failed.
const MAX_DISPATCH_ATTEMPTS = 4;
const RETRY_BACKOFF_MS = 15 * 1000;

// Transport and gateway failures fix themselves on the provider's schedule.
// Heartbeats claim every 15 s, so the old budget (15/30/45 s backoff, four
// claims) burned a row about two minutes after the first dropped HTTP/2
// stream — 152 start alerts on 2026-09-01. Twenty claims at a 90 s cap keep a
// row alive for roughly half an hour, inside the 1 h stale guard, which is the
// bound a start alert can still be true under.
const MAX_TRANSIENT_ATTEMPTS = 20;
const TRANSIENT_BACKOFF_CAP_MS = 90 * 1000;

function retryBudgetFor(transient: boolean): number {
  return transient ? MAX_TRANSIENT_ATTEMPTS : MAX_DISPATCH_ATTEMPTS;
}

function retryDelayMs(attempts: number, transient: boolean): number {
  if (!transient) return RETRY_BACKOFF_MS * attempts;
  // 15 s, 30 s, 60 s, then 90 s flat.
  return Math.min(
    TRANSIENT_BACKOFF_CAP_MS,
    RETRY_BACKOFF_MS * 2 ** Math.max(0, attempts - 1),
  );
}

async function markRetry(
  id: string,
  attempts: number,
  error: string,
  transient: boolean,
) {
  const delayMs = retryDelayMs(attempts, transient);
  console.warn(
    `[onesignal-dispatch] ${
      transient ? "transient" : "dispatch"
    } failure on ${id} (attempt ${attempts}/${
      retryBudgetFor(transient)
    }), retrying in ${delayMs}ms: ${error.slice(0, 300)}`,
  );
  await persistOutboxState("Mark retry", id, () =>
    supabase
      .from("notification_outbox")
      .update({
        status: "pending",
        last_error: error,
        not_before: new Date(Date.now() + delayMs).toISOString(),
      })
      .eq("id", id));
}

async function markFailed(id: string, attempts: number, error: string) {
  console.error(
    `[onesignal-dispatch] ${id} failed terminally after ${attempts} attempts: ${
      error.slice(0, 300)
    }`,
  );
  await persistOutboxState("Mark failed", id, () =>
    supabase
      .from("notification_outbox")
      .update({ status: "failed", attempts, last_error: error })
      .eq("id", id));
}

// A board starts once, so a per-board window can only ever stop the same
// board being announced twice. It has to outlive the gap between the round
// push and that board's own first move (a late arrival, a relay that comes
// online late), not the 15 minutes the old round-wide window allowed.
const GAME_START_WINDOW_SECONDS = 4 * 60 * 60;
const GAME_START_WINDOW_WRITE_ROWS = 500;

// Written after the push went out, so this must never throw: a retry from
// here would re-send. Lose the window and the worst case is one duplicate
// board alert, which the per-board collapse_id folds into the same tray entry.
async function recordGameStartWindow(
  userIds: string[],
  roundId: string,
  gameId: string,
) {
  const family = gameStartWindowFamily(gameId);
  const expiresAt = new Date(Date.now() + GAME_START_WINDOW_SECONDS * 1000)
    .toISOString();
  try {
    for (const batch of chunk(userIds, GAME_START_WINDOW_WRITE_ROWS)) {
      await runQuery(
        "Game-start window record",
        () =>
          supabase
            .from("notification_user_windows")
            .upsert(
              batch.map((userId) => ({
                user_id: userId,
                round_id: roundId,
                family,
                expires_at: expiresAt,
              })),
              { onConflict: "user_id,round_id,family" },
            ),
      );
    }
  } catch (error) {
    console.error(
      `[onesignal-dispatch] game-start window for board ${gameId} (round ${roundId}) not recorded (${userIds.length} users): ${
        describeError(error, 300)
      }`,
    );
  }
}

async function buildContext(item: OutboxItem) {
  let game: GameRow | null = null;
  let round: RoundRow | null = null;
  let tour: TourRow | null = null;
  let eventName: string | null = null;
  let groupBroadcastId = item.group_broadcast_id ?? null;
  let sectionTourIds: string[] = [];

  // Every lookup here fails loud. They used to discard `error` and carry on
  // with a null row, so one dropped HTTP/2 stream on the games read turned a
  // real board into "no_recipients" — a skip the health check never sees.
  const gameId = item.game_id;
  if (gameId) {
    game = await runQuery<GameRow>("Game lookup", () =>
      supabase
        .from("games")
        .select(
          "id,tour_id,player_white,player_black,player_fide_ids,fen,players,status,last_move,last_move_time,last_clock_white,last_clock_black",
        )
        .eq("id", gameId)
        .maybeSingle());
  }

  const roundId = item.round_id;
  if (roundId) {
    round = await runQuery<RoundRow>("Round lookup", () =>
      supabase
        .from("rounds")
        .select("id,tour_id,name,starts_at")
        .eq("id", roundId)
        .maybeSingle());
  }

  const tourId = item.tour_id ?? game?.tour_id ?? round?.tour_id ?? null;
  if (tourId) {
    tour = await runQuery<TourRow>("Tour lookup", () =>
      supabase
        .from("tours")
        .select("id,name,slug,group_broadcast_id,is_mirror")
        .eq("id", tourId)
        .maybeSingle());
    groupBroadcastId = groupBroadcastId ?? tour?.group_broadcast_id ?? null;
  }

  if (groupBroadcastId) {
    const broadcastId = groupBroadcastId;
    const groupBroadcast = await runQuery<{ name: string | null }>(
      "Group broadcast lookup",
      () =>
        supabase
          .from("group_broadcasts")
          .select("name")
          .eq("id", broadcastId)
          .maybeSingle(),
    );
    eventName = groupBroadcast?.name ?? null;

    const groupedTours = await runQuery<
      Pick<TourRow, "id" | "name" | "slug" | "is_mirror">[]
    >(
      "Group sections lookup",
      () =>
        supabase
          .from("tours")
          .select("id,name,slug,is_mirror")
          .eq("group_broadcast_id", broadcastId),
    );
    sectionTourIds = (groupedTours ?? [])
      .filter((row) => !isMirrorSection(row))
      .map((row) => row.id);
  }

  const displayEventName = buildRoundEventDisplayName(
    eventName,
    tour?.name ?? null,
    sectionTourIds.length,
  );

  const playerNames = new Set<string>();
  const fideIdSet = new Set<string>();

  const seedPlayers = [
    item.payload?.player_white as string | undefined,
    item.payload?.player_black as string | undefined,
    game?.player_white ?? undefined,
    game?.player_black ?? undefined,
  ].filter(Boolean) as string[];

  for (const name of seedPlayers) {
    playerNames.add(name);
  }

  for (const id of game?.player_fide_ids ?? []) {
    fideIdSet.add(id.toString());
  }

  let playerGameIds = new Map<string, Set<string>>();
  let roundBoards = new Map<string, RoundBoard>();
  // Match-play knockout round (match_play.ts). False everywhere else, and
  // every branch that reads it keeps today's behaviour when it is false.
  let matchPlay = false;
  let matchPlayLiveBoards = new Set<string>();
  // round_heads_up only: the boards whose players it may name; null names
  // every favorite (today's behaviour).
  let matchPlayHeadsUpBoards: Set<string> | null = null;

  if (
    (item.event_type === "round_started" ||
      item.event_type === "round_heads_up") &&
    item.round_id
  ) {
    const roundPlayers = await fetchRoundPlayers(item.round_id);
    for (const name of roundPlayers.playerNames) {
      playerNames.add(name);
    }
    for (const id of roundPlayers.fideIds) {
      fideIdSet.add(id);
    }
    playerGameIds = roundPlayers.playerGameIds;
    roundBoards = roundPlayers.roundBoards;

    // No extra query unless a pair repeats in the round.
    if (roundPlayers.repeatedPair) {
      const facts = await fetchKnockoutFacts(round?.tour_id ?? tourId);
      matchPlay = isMatchPlayRound(
        { ...facts, roundName: round?.name ?? null },
        roundPlayers.rows,
      );
      if (matchPlay) {
        matchPlayLiveBoards = liveBoardIds(roundPlayers.rows);
        if (item.event_type === "round_heads_up") {
          const startsAt = item.payload?.starts_at;
          matchPlayHeadsUpBoards = headsUpBoardScope({
            matchPlay,
            boards: roundPlayers.rows,
            roundId: item.round_id,
            startsAt: typeof startsAt === "string"
              ? startsAt
              : round?.starts_at ?? null,
            matchSchedule: facts.matchSchedule,
          });
        }
        console.log(
          `[onesignal-dispatch] match-play round ${item.round_id} (${item.event_type}): ${matchPlayLiveBoards.size} of ${roundBoards.size} paired boards live${
            matchPlayHeadsUpBoards
              ? `, heads-up names ${matchPlayHeadsUpBoards.size} boards`
              : ""
          }`,
        );
      }
    }
  }

  const timeControl = await resolveGameTimeControl({
    groupBroadcastId,
    tourId,
  });
  const choice = alertChoiceFor(item.event_type, item.payload, timeControl);
  const { eventUserIds, playerUserIds, playerFavoriteRows, choicesApplied } =
    await resolveRecipients({
      groupBroadcastId,
      eventName,
      fideIds: Array.from(fideIdSet),
      players: Array.from(playerNames),
      choice,
    });
  // Without the choices this row would reach everyone who favorites the
  // players, not just those who asked for every game. Better late than wrong.
  if (item.payload?.every_game_only === true && !choicesApplied) {
    throw new Error("Alert choices unavailable for an every-game alert");
  }

  // Per-user favorite names word board alerts as well as round heads-up.
  // game_started must not load every board in the round — Olympiad R1 Open is
  // 404 games, and doing that on each of 200 start rows is what left those
  // rows stuck in `processing` on 2026-09-16.
  let playerFavoriteMap = new Map<string, string[]>();
  if (
    item.event_type === "game_started" || item.event_type === "game_finished"
  ) {
    // Reuse the board-scoped recipient match: no extra query or round scan.
    for (const [uid, rows] of playerFavoriteRows) {
      playerFavoriteMap.set(
        uid,
        favoriteNamesForBoard(rows, game?.players ?? []),
      );
    }
  }
  if (
    (item.event_type === "round_started" ||
      item.event_type === "round_heads_up") &&
    item.round_id
  ) {
    try {
      playerFavoriteMap = await resolvePlayerFavoriteMap(
        item.round_id,
        playerUserIds,
        choice,
        // The lookup by choice just failed: name the favorites it fell back to.
        choicesApplied ? null : playerFavoriteRows,
      );
    } catch (error) {
      console.error(
        `[onesignal-dispatch] favorite map failed for ${item.event_type} ${item.round_id}; sending event-level copy: ${
          describeError(error)
        }`,
      );
    }
  }

  return {
    game,
    round,
    tour,
    eventName,
    displayEventName,
    groupBroadcastId,
    sectionTourIds,
    tourId,
    eventUserIds,
    playerUserIds,
    playerFavoriteMap,
    playerGameIds,
    roundBoards,
    matchPlay,
    matchPlayLiveBoards,
    matchPlayHeadsUpBoards,
    timeControl,
    choicesApplied,
  };
}

/** One heads-up per event and start time for event stars, not one per section. */
async function speaksForEventStarsAtStart(
  roundId: string,
  context: { round: RoundRow | null; sectionTourIds: string[] },
): Promise<boolean> {
  const startsAt = context.round?.starts_at;
  if (!roundId || !startsAt || context.sectionTourIds.length < 2) return true;
  const rows = await runQuery<{ id: string }[]>(
    "Simultaneous section rounds lookup",
    () =>
      supabase
        .from("rounds")
        .select("id")
        .in("tour_id", context.sectionTourIds)
        .eq("starts_at", startsAt),
  );
  return speaksForEventStars(roundId, (rows ?? []).map((row) => row.id));
}

function groupedRoundStartCollapseKey(
  context: { round: RoundRow | null; groupBroadcastId: string | null },
): string | null {
  const startsAt = context.round?.starts_at;
  const groupId = context.groupBroadcastId;
  if (!startsAt || !groupId) return null;
  return `round_started:${groupId}:${startsAt}`;
}

function buildRoundStartedNotificationData(
  context: { round: RoundRow | null; groupBroadcastId: string | null },
  roundId: string,
) {
  return {
    type: "round_started",
    round_id: roundId,
    group_broadcast_id: context.groupBroadcastId ?? null,
    grouped_round_start_key: groupedRoundStartCollapseKey(context),
  };
}

async function hasSentGroupedRoundStart(
  item: OutboxItem,
  context: { round: RoundRow | null; groupBroadcastId: string | null },
): Promise<boolean> {
  const startsAt = context.round?.starts_at;
  const groupId = context.groupBroadcastId;
  if (!startsAt || !groupId) return false;

  const itemCreatedAt = new Date(item.created_at).getTime();
  const minCreatedAt = new Date(itemCreatedAt - 60 * 60 * 1000).toISOString();

  // A failed dedupe read used to answer "not sent yet", which is exactly the
  // answer that double-sends a grouped round start. Fail loud and retry.
  const data = await fetchAllPages<
    { payload?: Record<string, unknown> | null }
  >(
    "Grouped round-start dedupe lookup",
    (from, to) =>
      supabase
        .from("notification_outbox")
        .select("id,payload")
        .eq("event_type", "round_started")
        .eq("group_broadcast_id", groupId)
        .eq("status", "sent")
        .neq("id", item.id)
        .gte("created_at", minCreatedAt)
        .order("id")
        .range(from, to),
  );

  return (data ?? [])
    .some((row) => sameInstant(row.payload?.starts_at, startsAt));
}

async function hasRoundWithMoves(roundId: string): Promise<boolean> {
  // A broken lookup used to be indistinguishable from "no moves yet": the row
  // rescheduled every retry with last_error='round_not_live_yet' until the 1h
  // stale guard skipped it, and nothing in the outbox said the query was at
  // fault. Fail loud — runQuery throws `Round move lookup failed: …` once its
  // in-process retries are spent, and processItem's catch backs off instead.
  const data = await runQuery<Array<{ id: string }>>(
    "Round move lookup",
    () =>
      supabase
        .from("games")
        .select("id")
        .eq("round_id", roundId)
        .not("last_move_time", "is", null)
        .limit(1),
  );
  return (data ?? []).length > 0;
}

function sameInstant(a: unknown, b: string): boolean {
  if (typeof a !== "string" || !a) return false;
  const aTime = Date.parse(a);
  const bTime = Date.parse(b);
  if (Number.isNaN(aTime) || Number.isNaN(bTime)) {
    return a === b;
  }
  return aTime === bTime;
}

async function fetchRoundPlayers(roundId: string) {
  const data = await fetchAllPages<RoundGameRow>(
    "Round players lookup",
    (from, to) =>
      supabase
        .from("games")
        .select(
          "id,player_white,player_black,player_fide_ids,players,status,last_move,last_move_time,date_start",
        )
        .eq("round_id", roundId)
        .order("id")
        .range(from, to),
  );

  const rows = (data ?? []) as RoundGameRow[];
  return {
    ...indexRoundBoards(rows),
    // Read by the match-play gate only (match_play.ts).
    rows,
    repeatedPair: hasRepeatedPair(rows),
  };
}

/**
 * The tour facts the match-play gate reads (format, team signals, names,
 * `info.matchSchedule`), read only for a round where a pair repeats.
 */
async function fetchKnockoutFacts(
  tourId: string | null,
): Promise<KnockoutFacts & { matchSchedule: unknown }> {
  if (!tourId) return knockoutFactsFromTour(null);
  // Fails loud like every context lookup: answering "not match-play" on a
  // dropped stream would send the very pushes this gate exists to stop.
  const tour = await runQuery<
    { name: unknown; info: unknown; players: unknown }
  >(
    "Tour format lookup",
    () =>
      supabase
        .from("tours")
        .select("name,info,players")
        .eq("id", tourId)
        .maybeSingle(),
  );
  return knockoutFactsFromTour(tour);
}

/** Calendar-card favorite id: cal_event_<sanitized name> (matches Flutter). */
function calendarEventFavoriteIdFromName(name: string): string {
  const sanitized = name
    .replaceAll(" ", "_")
    .replace(/[^\w\-]/g, "")
    .toLowerCase();
  return `cal_event_${sanitized}`;
}

// Missing is legacy behavior; only an explicit Just star opts out.
const STAR_ALERT_CHOICE =
  "metadata->>starAlertsOptIn.is.null,metadata->>starAlertsOptIn.neq.false";

/** The plain tables cannot weigh a reader's own choice for one player or event.
 * When they stand in for the database's lookup such rows stay out: an alert
 * missed for a moment, never one the reader switched off. */
const OWN_ALERTS = "metadata->>alerts";

/** The database's favorites lookup, by the readers' own choices when the
 * alert has a [choice]. */
function matchFavoritePlayers(
  params: Record<string, unknown>,
  choice: AlertChoice | null,
) {
  return choice
    ? supabase.rpc("match_alert_favorites", {
      ...params,
      p_kind: choice.kind,
      p_speed: choice.speed,
      p_lead: choice.lead,
    })
    : supabase.rpc("match_notification_favorite_players", params);
}

async function resolveRecipients(args: {
  groupBroadcastId: string | null;
  eventName?: string | null;
  fideIds: string[];
  players: string[];
  choice?: AlertChoice | null;
}) {
  const choice = args.choice ?? null;
  // False once a lookup had to fall back to the plain tables: the account's
  // switches then decide, for the rows without a choice of their own.
  let choicesApplied = choice !== null;
  const eventUserIds = new Set<string>();
  const playerUserIds = new Set<string>();
  const playerFavoriteRows = new Map<
    string,
    Array<{ fide_id: string | null; player_name: string | null }>
  >();

  if (args.groupBroadcastId) {
    // Match every id shape used across Calendar / For You / Current:
    // 1) group_broadcasts.id (Current + For You + remapped calendar stars)
    // 2) cal_event_<sanitized name> (historical calendar stars)
    const eventIds = new Set<string>([args.groupBroadcastId]);
    const name = args.eventName?.trim();
    if (name) {
      eventIds.add(calendarEventFavoriteIdFromName(name));
    }

    if (choice) {
      try {
        for (let from = 0;; from += FAVORITE_MATCH_PAGE) {
          const stars = await runQuery<Array<{ user_id: string }>>(
            "Starred event match",
            () =>
              supabase.rpc("match_alert_stars", {
                p_event_ids: Array.from(eventIds),
                p_name: name || null,
                p_offset: from,
                p_limit: FAVORITE_MATCH_PAGE,
                p_kind: choice.kind,
                p_speed: choice.speed,
                p_lead: choice.lead,
              }),
          );
          for (const row of stars ?? []) eventUserIds.add(row.user_id);
          if ((stars?.length ?? 0) < FAVORITE_MATCH_PAGE) break;
        }
      } catch (error) {
        choicesApplied = false;
        eventUserIds.clear();
        console.error(
          `[onesignal-dispatch] event choices unavailable, plain lookup: ${
            describeError(error)
          }`,
        );
      }
    }
    const plain = !choicesApplied;

    const byId = !plain ? [] : await fetchAllPages<{ user_id: string | null }>(
      "Favorite event lookup",
      (from, to) => {
        const rows = supabase
          .from("user_favorite_events")
          .select("user_id")
          .or(STAR_ALERT_CHOICE)
          .in("event_id", Array.from(eventIds));
        return (choice ? rows.is(OWN_ALERTS, null) : rows)
          .order("id")
          .range(from, to);
      },
    );
    for (const row of byId) {
      if (row.user_id) eventUserIds.add(row.user_id);
    }

    // Also match by display name (case-insensitive) so renamed-id leftovers
    // and pure name-starred rows still receive round notifications. A starred
    // collection or smart event that shares the name is not this event's
    // star: those rows send their own pushes (smart_event_digest,
    // collection_games_added), never this event's round alerts.
    if (name && plain) {
      const byName = await fetchAllPages<{ user_id: string | null }>(
        "Favorite event name lookup",
        (from, to) => {
          const rows = supabase
            .from("user_favorite_events")
            .select("user_id")
            .or(STAR_ALERT_CHOICE)
            .ilike("event_name", name)
            .not("event_id", "like", "collection:%")
            .not("event_id", "like", "smart_event:%");
          return (choice ? rows.is(OWN_ALERTS, null) : rows)
            .order("id")
            .range(from, to);
        },
      );
      for (const row of byName) {
        if (row.user_id) eventUserIds.add(row.user_id);
      }
    }
  }

  try {
    const matches = await collectFavoriteMatches({
      fideIds: args.fideIds,
      names: args.players,
      rpc: (params) => matchFavoritePlayers(params, choice),
      restPage: (column, values, from, to) => {
        choicesApplied = false;
        const rows = supabase
          .from("user_favorite_players")
          .select("user_id,fide_id,player_name")
          .or(STAR_ALERT_CHOICE)
          .in(column, values);
        return (choice ? rows.is(OWN_ALERTS, null) : rows)
          .order("id")
          .range(from, to);
      },
    });
    for (const row of matches) {
      if (row.user_id) {
        playerUserIds.add(row.user_id);
        const rows = playerFavoriteRows.get(row.user_id) ?? [];
        rows.push(row);
        playerFavoriteRows.set(row.user_id, rows);
      }
    }
  } catch (error) {
    // Event-starred users are already in eventUserIds. A lookup failure
    // must not take the whole round start down with it.
    console.error(
      `[onesignal-dispatch] player favorite lookup failed; event stars still used: ${
        describeError(error)
      }`,
    );
  }

  // Remove muted users from BOTH channels.
  // A user who has muted this event must receive no notification from it —
  // regardless of whether they arrive via eventUserIds (starred) or
  // playerUserIds (favorite player).
  if (args.groupBroadcastId) {
    const allCandidates = new Set([...eventUserIds, ...playerUserIds]);
    if (allCandidates.size > 0) {
      for (
        const batch of packForUrlBudget(Array.from(allCandidates))
      ) {
        const mutedData = await runQuery<Array<{ user_id: string }>>(
          "Muted event lookup",
          () =>
            supabase
              .from("user_muted_events")
              .select("user_id")
              .eq("group_broadcast_id", args.groupBroadcastId)
              .in("user_id", batch),
        );
        for (const row of mutedData ?? []) {
          const uid = row.user_id as string;
          eventUserIds.delete(uid);
          playerUserIds.delete(uid);
        }
      }
    }
  }

  return { eventUserIds, playerUserIds, playerFavoriteRows, choicesApplied };
}

type TimeControlLookup = {
  groupBroadcastId: string | null;
  tourId: string | null;
};

function pushUniqueId(ids: string[], id: string | null | undefined) {
  if (id && !ids.includes(id)) ids.push(id);
}

// Normalises a raw bucket string from group_broadcasts.time_control into one of
// the three canonical values the preference columns use. This column only ever
// holds a coarse bucket word, so a simple lookup suffices. It is an UNRELIABLE
// secondary source (NULL on ~46% of events and mislabels many blitz events as
// "standard"), used only as a fallback — see classifyTimeControlString below.
function normaliseTimeControl(
  raw: string | null | undefined,
): "classical" | "rapid" | "blitz" | null {
  if (!raw) return null;
  const s = raw.trim().toLowerCase();
  if (s === "classical" || s === "standard") return "classical";
  if (s === "rapid") return "rapid";
  if (s === "blitz" || s === "bullet") return "blitz";
  return null;
}

// PRIMARY time-control source. Classifies the real lichess time control carried
// in tours.info->>'tc' — a free-form string in many shapes: a bucket word
// ("blitz"), a clock pair ("3+2", "90+30"), verbose text ("90 min + 30 sec /
// move"), PGN ("g/3;+2", "g60+30"), or multilingual ("3 minutos + 2 segundos").
// Returns the canonical bucket, or null when the string carries no usable
// signal (caller then falls back to the group bucket).
//
// Harm asymmetry drives the heuristics: wrongly calling a slow event "blitz"
// would SUPPRESS a wanted push, so every ambiguity resolves toward the slower
// bucket (over-send) — never toward blitz.
function classifyTimeControlString(
  raw: string | null | undefined,
): "classical" | "rapid" | "blitz" | null {
  if (!raw) return null;
  let s = String(raw).toLowerCase().trim();
  if (!s) return null;
  s = s.replace(/^["']+|["']+$/g, "").trim();

  // 1. Explicit speed words win outright. Checked slowest-first so a mixed
  //    label ("classical & rapid", "rapid & blitz") resolves to the slower
  //    bucket.
  if (/\b(classical|standard|cl\u00e1sico|classic)\b/.test(s)) return "classical";
  if (/\brapid\b/.test(s)) return "rapid";
  if (/\bblitz\b/.test(s)) return "blitz";
  if (/\bbullet\b/.test(s)) return "blitz"; // app has no bullet bucket

  // 2. Strip a leading PGN game marker ("g/", "g:", "g60") so its slash/colon
  //    is not mistaken for a move-based control.
  s = s.replace(/^g\s*[\/:]\s*/, "").replace(/^g(?=\d)/, "");

  // 3. Move-/phase-based controls ("40/90", "90 min / 40 moves") are classical
  //    by nature. Require digits on BOTH sides of the slash so the "/ move"
  //    increment suffix is not matched.
  if (
    /\d+\s*\/\s*\d+/.test(s) ||
    /\d+\s*(?:moves?|m[o\u00f3]vimientos?|jugadas?|z(?:\u00fc|u)ge|mvs)\b/.test(s)
  ) {
    return "classical";
  }

  // 4. Base minutes: prefer a number anchored to a minute marker; handle hours.
  //    Anchoring prevents stray leading numbers (round ranges, game counts)
  //    from being read as the base time.
  let baseMinutes: number | null = null;
  const hourMatch = s.match(/(\d+)\s*h\s*(\d+)?/);
  if (hourMatch) {
    baseMinutes = parseInt(hourMatch[1], 10) * 60 +
      (hourMatch[2] ? parseInt(hourMatch[2], 10) : 0);
  } else {
    const minMatch = s.match(
      /(\d+)\s*(?:minutos|minutes|minute|mins|min|mn|m\b|')/,
    );
    if (minMatch) baseMinutes = parseFloat(minMatch[1]);
  }

  // 5. Increment seconds: number anchored to a second marker.
  let incrementSeconds = 0;
  const secMatch = s.match(
    /(\d+)\s*(?:segundos|seconds|second|secs|sec|seg|sek|s\b|''|"|\u2033)/,
  );
  if (secMatch) incrementSeconds = parseFloat(secMatch[1]);

  // 6. Fallback to a plain "M+S" numeric form when no minute marker present
  //    (covers "3+2", "90+30", "5+0").
  if (baseMinutes === null) {
    const nums = s.match(/\d+(?:\.\d+)?/g);
    if (!nums || nums.length === 0) return null;
    baseMinutes = parseFloat(nums[0]);
    if (!secMatch && nums.length > 1) incrementSeconds = parseFloat(nums[1]);
  }
  if (!Number.isFinite(baseMinutes)) return null;

  // Estimate full game length the way lichess does (base + 40 * increment).
  const estimatedSeconds = baseMinutes * 60 + 40 * incrementSeconds;
  if (estimatedSeconds < 480) return "blitz"; // < 8 min (covers bullet)
  if (estimatedSeconds < 1500) return "rapid"; // < 25 min
  return "classical";
}

function optionalPayloadString(
  payload: Record<string, unknown> | null | undefined,
  key: string,
): string | null {
  const value = payload?.[key];
  return typeof value === "string" && value.trim().length > 0
    ? value.trim()
    : null;
}

function isPlainRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

// Resolve from the two identifiers notification rows may carry directly or via
// context. Some event types have a group broadcast id, others only have a tour.
async function resolveGameTimeControl(
  lookup: TimeControlLookup,
): Promise<"classical" | "rapid" | "blitz" | null> {
  try {
    const broadcastIds: string[] = [];
    pushUniqueId(broadcastIds, lookup.groupBroadcastId);

    const tourId = lookup.tourId;

    // PRIMARY: the per-tour lichess time control (tours.info->>'tc'). This is
    // section-accurate and far more reliable than the group-level bucket, which
    // is NULL on ~46% of events and mislabels many blitz events as "standard"
    // (→ classical). Reading it here is the fix for blitz pushes leaking to
    // users who turned blitz off.
    if (tourId) {
      // Time control deliberately degrades to "unknown" on a deterministic
      // error; a transient one is still retried in-process first.
      const { data: tourData, error: tourError } = await runQuerySettled<
        { info: unknown; group_broadcast_id: string | null }
      >("Tour time-control lookup", () =>
        supabase
          .from("tours")
          .select("info,group_broadcast_id")
          .eq("id", tourId)
          .maybeSingle());

      if (tourError) {
        console.warn(
          `[onesignal-dispatch] Tour time-control lookup failed for ${tourId}: ${tourError.message}`,
        );
      } else {
        const info = tourData?.info as Record<string, unknown> | null;
        const rawTc = info && typeof info["tc"] === "string"
          ? (info["tc"] as string)
          : null;
        const parsed = classifyTimeControlString(rawTc);
        if (parsed) return parsed;

        pushUniqueId(
          broadcastIds,
          (tourData?.group_broadcast_id as string | null) ?? null,
        );
      }
    }

    // FALLBACK: the coarse group_broadcasts.time_control bucket.
    for (const broadcastId of broadcastIds) {
      const { data, error } = await runQuerySettled<
        { time_control: string | null }
      >("Group time-control lookup", () =>
        supabase
          .from("group_broadcasts")
          .select("time_control")
          .eq("id", broadcastId)
          .maybeSingle());

      if (error) continue;
      const timeControl = normaliseTimeControl(
        data?.time_control as string | null,
      );
      if (timeControl) return timeControl;
    }

    return null;
  } catch (_) {
    return null;
  }
}

async function resolveCallToActionRecipients(): Promise<string[]> {
  const recipients = new Set<string>();
  const pageSize = 1000;
  let from = 0;

  while (true) {
    const start = from;
    const data = await runQuery<Array<{ user_id: string | null }>>(
      "Call-to-action recipient lookup",
      () =>
        supabase
          .from("user_notification_preferences")
          .select("user_id")
          .eq("push_enabled", true)
          .eq("call_to_action_alerts", true)
          .range(start, start + pageSize - 1),
    );

    const rows = data ?? [];
    for (const row of rows) {
      if (row.user_id) recipients.add(row.user_id);
    }

    if (rows.length < pageSize) break;
    from += pageSize;
  }

  return Array.from(recipients);
}

async function applyPreferences(
  eventType: string,
  allUserIds: Set<string>,
  eventUserIds: Set<string>,
  playerUserIds: Set<string>,
  // Canonical time control for the game/round being notified about.
  // null means "unknown — skip time-control filtering".
  gameTimeControl: "classical" | "rapid" | "blitz" | null = null,
  choicesApplied = false,
) {
  const ids = Array.from(allUserIds);
  if (ids.length === 0) return allUserIds;

  let prefsMap = await fetchPreferenceMap(
    ids,
    "user_id,push_enabled,favorite_event_alerts,favorite_player_alerts," +
      "call_to_action_alerts," +
      "fp_classical,fp_rapid,fp_blitz,fp_result," +
      "se_classical,se_rapid,se_blitz",
  );
  if (choicesApplied) prefsMap = preferencesAfterChoices(prefsMap);

  const filtered = new Set<string>();

  for (const userId of ids) {
    const prefs = prefsMap.get(userId);
    if (prefs && prefs.push_enabled === false) continue;

    const isEventFav = eventUserIds.has(userId);
    const isPlayerFav = playerUserIds.has(userId);

    // Time-control filter: apply category-specific columns.
    // fp_* governs player-favourite notifications; se_* governs event-starred.
    // When a user is both, the notification is allowed if either category
    // permits it (most-permissive wins).
    // No prefs row → all columns default to true (fail-open).
    if (gameTimeControl && prefs) {
      const tc = gameTimeControl;
      const fpBlocked = prefs[`fp_${tc}`] === false;
      const seBlocked = prefs[`se_${tc}`] === false;

      if (isPlayerFav && !isEventFav && fpBlocked) continue;
      if (isEventFav && !isPlayerFav && seBlocked) continue;
      if (isPlayerFav && isEventFav && fpBlocked && seBlocked) continue;
    }

    if (eventType === "game_started" || eventType === "game_finished") {
      // Only player-favorite users get individual game notifications.
      // Event-favorite users only receive round-level notifications.
      const playerAllowed = !prefs || prefs.favorite_player_alerts !== false;
      // Already weighed, per player, once the choices are applied.
      const noResult = !choicesApplied && eventType === "game_finished" &&
        prefs?.fp_result === false;
      if (isPlayerFav && playerAllowed && !noResult) {
        filtered.add(userId);
      }
      continue;
    }

    if (eventType === "call_to_action") {
      // Off by default — only send to users who explicitly opted in
      if (!prefs || prefs.call_to_action_alerts !== true) {
        continue;
      }
      filtered.add(userId);
      continue;
    }

    filtered.add(userId);
  }

  return filtered;
}

async function fetchPreferenceMap(
  userIds: string[],
  columns: string,
): Promise<Map<string, Record<string, unknown>>> {
  const prefsMap = new Map<string, Record<string, unknown>>();
  const uniqueUserIds = [...new Set(userIds.filter(Boolean))];

  for (const batch of packForUrlBudget(uniqueUserIds)) {
    const data = await runQuery<unknown[]>(
      "Preference lookup",
      () =>
        supabase
          .from("user_notification_preferences")
          .select(columns)
          .in("user_id", batch),
    );

    const preferenceRows = (data ?? []) as unknown as Array<
      Record<string, unknown> & { user_id: string }
    >;
    for (const row of preferenceRows) {
      prefsMap.set(row.user_id, row);
    }
  }

  return prefsMap;
}

async function filterRoundRecipients(
  eventUserIds: Set<string>,
  playerUserIds: Set<string>,
  gameTimeControl: "classical" | "rapid" | "blitz" | null = null,
  choicesApplied = false,
) {
  const allUserIds = new Set([...eventUserIds, ...playerUserIds]);
  const ids = Array.from(allUserIds);
  if (ids.length === 0) {
    return { playerRecipients: [], eventRecipients: [] };
  }

  const prefsMap = await fetchPreferenceMap(
    ids,
    "user_id,push_enabled,favorite_event_alerts,favorite_player_alerts," +
      "fp_classical,fp_rapid,fp_blitz," +
      "se_classical,se_rapid,se_blitz",
  );

  return splitRoundRecipients(
    eventUserIds,
    playerUserIds,
    choicesApplied ? preferencesAfterChoices(prefsMap) : prefsMap,
    gameTimeControl,
  );
}

async function fetchMutedUserIds(
  groupBroadcastId: string | null,
  candidateUserIds: string[],
): Promise<Set<string>> {
  const muted = new Set<string>();
  if (!groupBroadcastId || candidateUserIds.length === 0) return muted;
  const unique = Array.from(new Set(candidateUserIds));
  for (const batch of packForUrlBudget(unique)) {
    const data = await runQuery<Array<{ user_id: string }>>(
      "Muted event lookup",
      () =>
        supabase
          .from("user_muted_events")
          .select("user_id")
          .eq("group_broadcast_id", groupBroadcastId)
          .in("user_id", batch),
    );
    for (const row of data ?? []) {
      muted.add(row.user_id);
    }
  }
  return muted;
}

// user → boards of this round whose start push already reached them. Rows
// of the old round-wide `game_start` family are ignored: they silenced every
// other favorite's board for the round.
async function fetchGameStartWindows(
  roundId: string,
  userIds: string[],
): Promise<Map<string, Set<string>>> {
  if (userIds.length === 0) return new Map();
  const nowIso = new Date().toISOString();
  const rows: Array<{ user_id: string; family: string }> = [];
  for (const batch of packForUrlBudget(userIds)) {
    // A failed window read must fail the item (and retry) rather than treat
    // covered users as uncovered and double-send. fetchAllPages throws
    // `Game-start window lookup failed: …` once its in-process retries are
    // spent. One row per user AND board, so a page can pass PostgREST's
    // silent 1000-row cap: walk every page.
    rows.push(
      ...await fetchAllPages<{ user_id: string; family: string }>(
        "Game-start window lookup",
        (from, to) =>
          supabase
            .from("notification_user_windows")
            .select("user_id, family")
            .eq("round_id", roundId)
            .gt("expires_at", nowIso)
            .in("user_id", batch)
            .order("user_id")
            .order("family")
            .range(from, to),
      ),
    );
  }
  return coveredBoardsByUser(rows);
}

async function resolveRecursiveBookSubscribers(
  folderId: string,
): Promise<string[]> {
  const allFolderIds = new Set<string>();
  let currentId: string | null = folderId;

  // Traverse up the folder hierarchy to collect all parent folder IDs
  while (currentId) {
    allFolderIds.add(currentId);
    const lookupId: string = currentId;
    const folder = await runQuery<{ parent_id: string | null }>(
      "Folder parent lookup",
      () =>
        supabase
          .from("user_folders")
          .select("parent_id")
          .eq("id", lookupId)
          .maybeSingle(),
    );
    const parentId: string | null = folder?.parent_id ?? null;
    // A parent we have already visited means a cycle; stop rather than spin.
    currentId = parentId && !allFolderIds.has(parentId) ? parentId : null;
  }

  const subs = await runQuery<Array<{ subscriber_id: string }>>(
    "Book subscription lookup",
    () =>
      supabase
        .from("book_subscriptions")
        .select("subscriber_id")
        .in("folder_id", Array.from(allFolderIds)),
  );

  return [...new Set((subs ?? []).map((s) => s.subscriber_id))];
}

/**
 * The users who starred the collection `slug`, except those who turned its
 * notifications off (see collection_subscribers.ts). A star is the row keyed
 * `collection:<slug>`, or an older row the app still reads as the star
 * (`metadata.kind: collection` with the slug in `metadata.slug`).
 */
async function resolveCollectionSubscribers(slug: string): Promise<string[]> {
  type StarRow = { user_id: string | null; notifications: unknown };
  const select = "user_id, notifications:metadata->notificationsEnabled";
  const keyed = await fetchAllPages<StarRow>(
    "Collection subscription lookup",
    (from, to) =>
      supabase
        .from("user_favorite_events")
        .select(select)
        .eq("event_id", `collection:${slug}`)
        .order("id")
        .range(from, to),
  );
  const legacy = await fetchAllPages<StarRow>(
    "Collection legacy star lookup",
    (from, to) =>
      supabase
        .from("user_favorite_events")
        .select(select)
        .eq("metadata->>kind", "collection")
        .eq("metadata->>slug", slug)
        .neq("event_id", `collection:${slug}`)
        .order("id")
        .range(from, to),
  );
  // A reader with both rows answered on the current one: it decides.
  const current = new Set(keyed.map((row) => row.user_id));
  return collectionStarRecipients([
    ...keyed,
    ...legacy.filter((row) => !current.has(row.user_id)),
  ]);
}

/** A starred collection is a starred event to the settings: same switch. */
/** Who starred any of [authors], each with the names they starred. */
async function resolveAuthorStarRecipients(
  authors: { id: string; name: string }[],
): Promise<Map<string, string[]>> {
  type StarRow = { user_id: string | null; event_id: string; opt_in: unknown };
  const ids = authors.map((a) => authorStarId(a.id));
  const rows = await fetchAllPages<StarRow>(
    "Collection author star lookup",
    (from, to) =>
      supabase
        .from("user_favorite_events")
        .select("user_id, event_id, opt_in:metadata->starAlertsOptIn")
        .in("event_id", ids)
        .or(STAR_ALERT_CHOICE)
        .order("id")
        .range(from, to),
  );
  return authorStarRecipients(rows, authors);
}

async function filterCollectionRecipients(
  userIds: string[],
): Promise<string[]> {
  if (userIds.length === 0) return [];

  const prefsMap = await fetchPreferenceMap(
    userIds,
    "user_id,push_enabled,favorite_event_alerts",
  );

  const filtered: string[] = [];
  for (const userId of userIds) {
    const prefs = prefsMap.get(userId);
    if (prefs && prefs.push_enabled === false) continue;
    if (prefs && prefs.favorite_event_alerts === false) continue;
    filtered.push(userId);
  }
  return filtered;
}

/**
 * One starred smart event's four-hour push, queued by
 * `public.queue_smart_event_digests` with the games its filter caught.
 * Tapping it opens the smart event (data `smart_event_id`); app builds that
 * predate the route open the strongest game instead (`game_id`).
 */
async function sendSmartEventDigest(
  item: OutboxItem,
  send: (userIds: string[], notification: NotificationPayload) => Promise<void>,
) {
  const userId = optionalPayloadString(item.payload, "user_id");
  const smartEventId = optionalPayloadString(item.payload, "smart_event_id");
  if (!userId || !smartEventId) {
    await markSkipped(item.id, "missing_smart_event");
    return { id: item.id, status: "skipped", reason: "missing_smart_event" };
  }

  const digest = smartEventDigestFromPayload(item.payload);
  if (digest.games <= 0) {
    await markSkipped(item.id, "no_games");
    return { id: item.id, status: "skipped", reason: "no_games" };
  }

  // Recheck the star and its alert choice: either may have changed since queueing.
  if (!await isSmartEventStarred(userId, smartEventId)) {
    await markSkipped(item.id, "not_starred");
    return { id: item.id, status: "skipped", reason: "not_starred" };
  }

  const eligible = await filterCollectionRecipients([userId]);
  if (eligible.length === 0) {
    await markSkipped(item.id, "no_recipients");
    return { id: item.id, status: "skipped", reason: "no_recipients" };
  }

  const copy = smartEventDigestCopy(digest);
  const topGameId = optionalPayloadString(item.payload, "top_game_id");
  const smartEventName = optionalPayloadString(
    item.payload,
    "smart_event_name",
  );
  await send(eligible, {
    title: copy.title,
    body: copy.body,
    url: null,
    // Strings only, like every other push: FCM data carries nothing else
    // (the notification service JSON-encodes anything that is not one).
    data: {
      type: "smart_event_games",
      smart_event_id: smartEventId,
      smart_event_kind: copy.kind,
      games: String(digest.games),
      // The criteria, so the app can open a smart event it no longer lists.
      min_elo: String(digest.minElo),
      max_elo: String(digest.maxElo),
      formats: digest.formats.join(","),
      ...(digest.ecoCode ? { eco_code: digest.ecoCode } : {}),
      ...(digest.label ? { label: digest.label } : {}),
      ...(smartEventName ? { smart_event_name: smartEventName } : {}),
      // Builds without the smart event route open this game instead.
      ...(topGameId ? { game_id: topGameId } : {}),
    },
    androidChannelId: channelForEvent("smart_event_digest"),
  });

  await markSent(item.id);
  return { id: item.id, status: "sent", recipients: eligible.length };
}

/**
 * One starred smart event's afternoon push, queued by
 * `public.queue_smart_event_digests` when one of its boards is in play: the
 * strongest of them. Tapping opens the smart event's Games tab, as the
 * evening push does (same data, `type: smart_event_games`).
 */
async function sendSmartEventLive(
  item: OutboxItem,
  send: (userIds: string[], notification: NotificationPayload) => Promise<void>,
) {
  const userId = optionalPayloadString(item.payload, "user_id");
  const smartEventId = optionalPayloadString(item.payload, "smart_event_id");
  if (!userId || !smartEventId) {
    await markSkipped(item.id, "missing_smart_event");
    return { id: item.id, status: "skipped", reason: "missing_smart_event" };
  }

  const live = smartEventLiveFromPayload(item.payload);
  if (live.liveGames <= 0 || !live.white || !live.black) {
    await markSkipped(item.id, "no_live_board");
    return { id: item.id, status: "skipped", reason: "no_live_board" };
  }

  // Recheck the star and its alert choice: either may have changed since queueing.
  if (!await isSmartEventStarred(userId, smartEventId)) {
    await markSkipped(item.id, "not_starred");
    return { id: item.id, status: "skipped", reason: "not_starred" };
  }

  const eligible = await filterCollectionRecipients([userId]);
  if (eligible.length === 0) {
    await markSkipped(item.id, "no_recipients");
    return { id: item.id, status: "skipped", reason: "no_recipients" };
  }

  const copy = smartEventLiveCopy(live);
  const liveGameId = optionalPayloadString(item.payload, "live_game_id");
  const smartEventName = optionalPayloadString(
    item.payload,
    "smart_event_name",
  );
  await send(eligible, {
    title: copy.title,
    body: copy.body,
    url: null,
    data: {
      type: "smart_event_games",
      smart_event_id: smartEventId,
      smart_event_kind: copy.kind,
      games: String(live.games),
      min_elo: String(live.minElo),
      max_elo: String(live.maxElo),
      formats: live.formats.join(","),
      ...(live.ecoCode ? { eco_code: live.ecoCode } : {}),
      ...(live.label ? { label: live.label } : {}),
      ...(smartEventName ? { smart_event_name: smartEventName } : {}),
      // Builds without the smart event route open the board instead.
      ...(liveGameId ? { game_id: liveGameId } : {}),
    },
    androidChannelId: channelForEvent("smart_event_live"),
  });

  await markSent(item.id);
  return { id: item.id, status: "sent", recipients: eligible.length };
}

/**
 * One starred Repertoire's evening push, queued by
 * `public.queue_repertoire_pushes` with the games its saved openings and
 * positions caught today. Tapping it opens the entry the strongest game
 * matched (`position_key` / `eco_code`); builds without that route open
 * the repertoire itself (`type: repertoire_game_added` since 39.31.7).
 */
async function sendRepertoireDigest(
  item: OutboxItem,
  send: (userIds: string[], notification: NotificationPayload) => Promise<void>,
) {
  const userId = optionalPayloadString(item.payload, "user_id");
  if (!userId) {
    await markSkipped(item.id, "missing_repertoire");
    return { id: item.id, status: "skipped", reason: "missing_repertoire" };
  }

  const digest = repertoireDigestFromPayload(item.payload);
  if (digest.games <= 0) {
    await markSkipped(item.id, "no_games");
    return { id: item.id, status: "skipped", reason: "no_games" };
  }

  // Recheck the subscription: it may have been turned off since queueing.
  if (!await isRepertoireAlertsOn(userId)) {
    await markSkipped(item.id, "not_subscribed");
    return { id: item.id, status: "skipped", reason: "not_subscribed" };
  }

  const eligible = await filterRepertoireRecipients([userId]);
  if (eligible.length === 0) {
    await markSkipped(item.id, "no_recipients");
    return { id: item.id, status: "skipped", reason: "no_recipients" };
  }

  const copy = repertoireDigestCopy(digest);
  // The tap data names the game the copy is about: the upset when it
  // leads, else the strongest game. The app opens that exact game and
  // lands it on the matched position.
  const featured = repertoireFeaturedFromPayload(item.payload, digest);
  await send(eligible, {
    title: copy.title,
    body: copy.body,
    url: null,
    // Strings only, like every other push.
    data: {
      type: "repertoire_game_added",
      repertoire_kind: copy.kind,
      games: String(featured.games),
      ...(featured.positionKey
        ? { position_key: featured.positionKey }
        : {}),
      ...(featured.ecoCode ? { eco_code: featured.ecoCode } : {}),
      ...(featured.opening ? { opening: featured.opening } : {}),
      ...(featured.gameId ? { game_id: featured.gameId } : {}),
    },
    androidChannelId: channelForEvent("repertoire_digest"),
  });

  await markSent(item.id);
  return { id: item.id, status: "sent", recipients: eligible.length };
}

/**
 * One starred Repertoire's afternoon push, queued by
 * `public.queue_repertoire_pushes` when a matched board is in play: the
 * strongest of them. Tapping opens the entry it matched, as the evening
 * push does (same data, `type: repertoire_game_added`).
 */
async function sendRepertoireLive(
  item: OutboxItem,
  send: (userIds: string[], notification: NotificationPayload) => Promise<void>,
) {
  const userId = optionalPayloadString(item.payload, "user_id");
  if (!userId) {
    await markSkipped(item.id, "missing_repertoire");
    return { id: item.id, status: "skipped", reason: "missing_repertoire" };
  }

  const live = repertoireLiveFromPayload(item.payload);
  if (live.liveGames <= 0 || !live.white || !live.black) {
    await markSkipped(item.id, "no_live_board");
    return { id: item.id, status: "skipped", reason: "no_live_board" };
  }

  if (!await isRepertoireAlertsOn(userId)) {
    await markSkipped(item.id, "not_subscribed");
    return { id: item.id, status: "skipped", reason: "not_subscribed" };
  }

  const eligible = await filterRepertoireRecipients([userId]);
  if (eligible.length === 0) {
    await markSkipped(item.id, "no_recipients");
    return { id: item.id, status: "skipped", reason: "no_recipients" };
  }

  const copy = repertoireLiveCopy(live);
  const liveGameId = optionalPayloadString(item.payload, "live_game_id");
  const positionKey = optionalPayloadString(
    item.payload,
    "live_position_key",
  );
  await send(eligible, {
    title: copy.title,
    body: copy.body,
    url: null,
    data: {
      type: "repertoire_game_added",
      repertoire_kind: copy.kind,
      games: String(live.entryGames),
      ...(positionKey ? { position_key: positionKey } : {}),
      ...(live.ecoCode ? { eco_code: live.ecoCode } : {}),
      ...(live.opening ? { opening: live.opening } : {}),
      ...(liveGameId ? { game_id: liveGameId } : {}),
    },
    androidChannelId: channelForEvent("repertoire_live"),
  });

  await markSent(item.id);
  return { id: item.id, status: "sent", recipients: eligible.length };
}

/** Whether [userId]'s repertoire subscription is still on. */
async function isRepertoireAlertsOn(userId: string): Promise<boolean> {
  const rows = await runQuery<Array<{ user_id: string }>>(
    "Repertoire alerts lookup",
    () =>
      supabase
        .from("repertoire_alerts")
        .select("user_id")
        .eq("user_id", userId)
        .eq("enabled", true)
        .limit(1),
  );
  return (rows ?? []).length > 0;
}

/** The repertoire switch is its own preference column; a missing row or
 * column value allows, as the other categories do. */
async function filterRepertoireRecipients(
  userIds: string[],
): Promise<string[]> {
  if (userIds.length === 0) return [];

  const prefsMap = await fetchPreferenceMap(
    userIds,
    "user_id,push_enabled,repertoire_alerts",
  );

  const filtered: string[] = [];
  for (const userId of userIds) {
    const prefs = prefsMap.get(userId);
    if (prefs && prefs.push_enabled === false) continue;
    if (prefs && prefs.repertoire_alerts === false) continue;
    filtered.push(userId);
  }
  return filtered;
}

/** Whether [userId] still stars [smartEventId]. */
async function isSmartEventStarred(
  userId: string,
  smartEventId: string,
): Promise<boolean> {
  const rows = await runQuery<Array<{ id: string }>>(
    "Smart event star lookup",
    () =>
      supabase
        .from("user_favorite_events")
        .select("id")
        .or(STAR_ALERT_CHOICE)
        .eq("user_id", userId)
        .eq("event_id", smartEventId)
        .limit(1),
  );
  return (rows ?? []).length > 0;
}

const USER_ID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Looks up each reader's timezone in OneSignal and stores it in
 * `user_timezones` (null when OneSignal has none). A lookup that fails is
 * not stored, so the next run asks again. Sends no push.
 */
async function refreshUserTimezones(item: OutboxItem) {
  const raw = Array.isArray(item.payload?.user_ids)
    ? item.payload.user_ids as unknown[]
    : [];
  const userIds = raw.filter((id): id is string =>
    typeof id === "string" && USER_ID_PATTERN.test(id)
  );
  if (userIds.length === 0) {
    await markSkipped(item.id, "no_users");
    return { id: item.id, status: "skipped", reason: "no_users" };
  }

  const found: { user_id: string; timezone: string | null }[] = [];
  let failed = 0;
  for (const batch of chunk(userIds, 5)) {
    if (remainingInvocationMs() < STOP_CLAIMING_WITH_MS) break;
    const results = await Promise.all(batch.map(async (userId) => {
      try {
        const res = await fetch(
          `https://api.onesignal.com/apps/${ONESIGNAL_APP_ID}/users/by/external_id/${userId}`,
          { headers: { Authorization: `Key ${ONESIGNAL_REST_API_KEY}` } },
        );
        if (res.status === 404) {
          await res.body?.cancel();
          return { user_id: userId, timezone: null };
        }
        if (!res.ok) {
          await res.body?.cancel();
          throw new Error(`OneSignal ${res.status}`);
        }
        return {
          user_id: userId,
          timezone: timezoneFromOneSignalUser(await res.json()),
        };
      } catch (error) {
        console.warn(
          `[onesignal-dispatch] timezone lookup failed for ${userId}: ${
            describeError(error)
          }`,
        );
        return null;
      }
    }));
    for (const result of results) {
      if (result) found.push(result);
      else failed++;
    }
  }

  if (found.length > 0) {
    const checkedAt = new Date().toISOString();
    await runQuery("User timezone upsert", () =>
      supabase.from("user_timezones").upsert(
        found.map((row) => ({
          ...row,
          source: "onesignal",
          checked_at: checkedAt,
        })),
        { onConflict: "user_id" },
      ));
  }

  const known = found.filter((row) => row.timezone !== null).length;
  console.log(
    `[onesignal-dispatch] timezones: ${known} known, ${
      found.length - known
    } unknown, ${failed} failed of ${userIds.length}`,
  );
  await markSent(item.id);
  return {
    id: item.id,
    status: "sent",
    timezones: { known, unknown: found.length - known, failed },
  };
}

/** Whether [userId] still stars the My Prep profile [profileId]. */
async function isPrepProfileWatched(
  userId: string,
  profileId: string,
): Promise<boolean> {
  const rows = await runQuery<Array<{ id: string }>>(
    "Prep star lookup",
    () =>
      supabase
        .from("prep_profile_watches")
        .select("id")
        .eq("user_id", userId)
        .eq("profile_id", profileId)
        .limit(1),
  );
  return (rows ?? []).length > 0;
}

/** A download the reader asked for: only the master push switch gates it. */
async function filterDownloadRecipients(userIds: string[]): Promise<string[]> {
  if (userIds.length === 0) return [];

  const prefsMap = await fetchPreferenceMap(userIds, "user_id,push_enabled");

  const filtered: string[] = [];
  for (const userId of userIds) {
    const prefs = prefsMap.get(userId);
    if (prefs && prefs.push_enabled === false) continue;
    filtered.push(userId);
  }
  return filtered;
}

/** A starred Prep player is a favorite player to the settings: same switch. */
async function filterPrepRecipients(userIds: string[]): Promise<string[]> {
  if (userIds.length === 0) return [];

  const prefsMap = await fetchPreferenceMap(
    userIds,
    "user_id,push_enabled,favorite_player_alerts",
  );

  const filtered: string[] = [];
  for (const userId of userIds) {
    const prefs = prefsMap.get(userId);
    if (prefs && prefs.push_enabled === false) continue;
    if (prefs && prefs.favorite_player_alerts === false) continue;
    filtered.push(userId);
  }
  return filtered;
}

async function filterBookUpdateRecipients(
  userIds: string[],
): Promise<string[]> {
  if (userIds.length === 0) return [];

  const prefsMap = await fetchPreferenceMap(
    userIds,
    "user_id,push_enabled,book_update_alerts",
  );

  const filtered: string[] = [];
  for (const userId of userIds) {
    const prefs = prefsMap.get(userId);
    if (prefs && prefs.push_enabled === false) continue;
    if (prefs && prefs.book_update_alerts === false) continue;
    filtered.push(userId);
  }
  return filtered;
}

async function filterHeadsUpRecipients(
  eventUserIds: Set<string>,
  playerUserIds: Set<string>,
  // The lead time of this specific outbox row (5, 10 or 30 minutes).
  // Only users whose heads_up_lead_minutes preference matches will be included.
  leadMinutes: number = 30,
  gameTimeControl: "classical" | "rapid" | "blitz" | null = null,
  choicesApplied = false,
) {
  const allUserIds = new Set([...eventUserIds, ...playerUserIds]);
  const ids = Array.from(allUserIds);
  if (ids.length === 0) {
    return { playerRecipients: [], eventRecipients: [] };
  }

  let prefsMap = await fetchPreferenceMap(
    ids,
    "user_id,push_enabled,favorite_event_alerts,favorite_player_alerts," +
      "heads_up_alerts,heads_up_lead_minutes," +
      "fp_classical,fp_rapid,fp_blitz," +
      "se_classical,se_rapid,se_blitz",
  );
  if (choicesApplied) {
    prefsMap = preferencesAfterChoices(prefsMap, leadMinutes);
  }

  const playerRecipients = new Set<string>();
  const eventRecipients = new Set<string>();

  for (const userId of ids) {
    const prefs = prefsMap.get(userId);
    if (prefs && prefs.push_enabled === false) continue;
    if (!prefs || prefs.heads_up_alerts !== true) continue;

    // Lead-time gate: user's preference must match this outbox row's lead time.
    // No prefs row → default is 30 min (matches the DB column default).
    const userLeadMinutes = (prefs?.heads_up_lead_minutes as number) ?? 30;
    if (userLeadMinutes !== leadMinutes) continue;

    const isPlayerFav = playerUserIds.has(userId);
    const isEventFav = eventUserIds.has(userId);
    const playerAllowed = !prefs || prefs.favorite_player_alerts !== false;
    const eventAllowed = !prefs || prefs.favorite_event_alerts !== false;

    // Category-specific time-control gate for heads-up notifications.
    if (gameTimeControl && prefs) {
      const tc = gameTimeControl;
      const fpBlocked = prefs[`fp_${tc}`] === false;
      const seBlocked = prefs[`se_${tc}`] === false;

      if (isPlayerFav && playerAllowed && fpBlocked) {
        // Player-fav blocked by fp_* — promote to event recipient if eligible.
        if (isEventFav && eventAllowed && !seBlocked) {
          eventRecipients.add(userId);
        }
        continue;
      }
      if (isEventFav && !isPlayerFav && eventAllowed && seBlocked) continue;
    }

    if (isPlayerFav && playerAllowed) {
      playerRecipients.add(userId);
      continue;
    }

    if (isEventFav && eventAllowed && !playerRecipients.has(userId)) {
      eventRecipients.add(userId);
    }
  }

  return {
    playerRecipients: Array.from(playerRecipients),
    eventRecipients: Array.from(eventRecipients),
  };
}

type NotificationPayload = {
  title: string;
  body: string;
  url: string | null;
  data: Record<string, unknown>;
  androidChannelId?: string;
  iosSound?: string;
  androidSound?: string;
  /** A picture shown with the push; see [pushImageUrl]. */
  imageUrl?: string | null;
};

const ANDROID_CHANNELS = {
  favorites: "fav_updates",
  headsUp: "heads_up",
  callToAction: "call_to_action",
  general: "general",
} as const;

// --- Smart notification templates ---

type Template = { title: string; body: string };

const ROUND_STARTED_EVENT: Template[] = [
  { title: "{e} - {r}", body: "Games are live" },
  { title: "{e} is live", body: "{r}: First moves have been played" },
  { title: "{e} - {r}", body: "Games just started" },
  { title: "{e}", body: "{r} started. Watch live." },
  { title: "{e} - {r}", body: "The wait is over. Games are live." },
  { title: "{e} is live", body: "{r}. Don't miss it." },
  { title: "{e} - {r}", body: "It's live. Get in here." },
  { title: "{e}", body: "{r} is underway. Follow the games live." },
  { title: "{e} - {r}", body: "The round just started" },
  { title: "{e}", body: "{r} started. Games are live now." },
];

const ROUND_HEADS_UP_PLAYER: Template[] = [
  { title: "{e} - {r}", body: "{p} at the board in {t}" },
  { title: "Heads up", body: "{p} in {e} {r}. {t} to go." },
  { title: "{e} in {t}", body: "{r}: {p} on the schedule" },
  { title: "{e} - {r}", body: "{p} in about {t}. Don't forget." },
  { title: "Heads up", body: "{p} in {t}. {e} - {r}." },
  { title: "{e} - {r}", body: "{p} in about {t}" },
  { title: "{e}", body: "{r}: {p} at the board in {t}. Got time?" },
  { title: "Heads up", body: "{r} in {t}. {p} at the board." },
  { title: "{e} - {r}", body: "{t} to go. {p} on the schedule." },
  { title: "Almost time", body: "{p} in {e} {r}. About {t}." },
  { title: "{e} - {r}", body: "{p} coming up in {t}" },
  { title: "Heads up", body: "{p} in {t}. {e} - {r}." },
  { title: "{e}", body: "{r}: {p} in {t}. Clear your schedule." },
  { title: "{e} - {r}", body: "{t} until {p} at the board" },
  { title: "Heads up", body: "{p} in {e} {r}. About {t} out." },
];

const ROUND_HEADS_UP_EVENT: Template[] = [
  { title: "Heads up", body: "{e} {r} starts in {t}" },
  { title: "{e} - {r}", body: "Starting in {t}" },
  { title: "{e} in {t}", body: "{r} starting soon" },
  { title: "Heads up", body: "{e} {r} in {t}. Set a reminder." },
  { title: "{e} - {r}", body: "About {t} to go" },
  { title: "{e}", body: "{r} starts in {t}. Don't miss it." },
  { title: "Heads up", body: "{e} {r} in about {t}" },
  { title: "{e} - {r}", body: "{t} to go" },
  { title: "Almost time", body: "{e} {r} in {t}" },
  { title: "{e}", body: "{r}: {t} until games begin" },
];

function pickTemplate(templates: Template[], roundId: string): Template {
  let hash = 0;
  for (let i = 0; i < roundId.length; i++) {
    hash = ((hash << 5) - hash + roundId.charCodeAt(i)) | 0;
  }
  return templates[Math.abs(hash) % templates.length];
}

function fillTemplate(
  template: Template,
  vars: { p?: string; e: string; r?: string; t?: string },
): { title: string; body: string } {
  const replace = (s: string) => {
    let result = s
      .replace(/\{p\}/g, vars.p ?? "")
      .replace(/\{e\}/g, vars.e)
      .replace(/\{r\}/g, vars.r ?? "")
      .replace(/\{t\}/g, vars.t ?? "");
    // Clean up dangling separators when round name is empty
    result = result
      .replace(/ - (?=\.|,|$)/g, "") // "Event - ." → "Event."
      .replace(/ - \s*$/g, "") // "Event - " → "Event"
      .replace(/:\s*\./g, ".") // ": ." → "."
      .replace(/:\s*$/g, "") // trailing ":"
      .replace(/\s{2,}/g, " ") // collapse double spaces
      .trim();
    return result;
  };
  return { title: replace(template.title), body: replace(template.body) };
}

function formatPlayerName(name: string): string {
  const trimmed = name.trim();
  // Already "Last, First" format
  if (trimmed.includes(",")) return trimmed;
  const parts = trimmed.split(/\s+/);
  if (parts.length <= 1) return trimmed;
  // "Gukesh D" — single-char last token is ambiguous, keep as-is
  if (parts[parts.length - 1].length <= 2 && parts.length >= 2) {
    return trimmed;
  }
  const last = parts[parts.length - 1];
  const first = parts.slice(0, -1).join(" ");
  return `${last}, ${first}`;
}

function extractLastName(name: string): string {
  const trimmed = name.trim();
  // "Carlsen, Magnus" or "GM Carlsen, Magnus" → "Carlsen"
  if (trimmed.includes(",")) {
    const before = trimmed.split(",")[0].trim();
    // Strip title prefix: "GM Carlsen" → "Carlsen"
    const parts = before.split(/\s+/);
    return parts.length > 1 ? parts[parts.length - 1] : parts[0];
  }
  // "Gukesh D" → "Gukesh" (last word is single letter)
  const parts = trimmed.split(/\s+/);
  if (parts.length >= 2 && parts[parts.length - 1].length <= 2) {
    return parts[parts.length - 2];
  }
  // Fallback: last word
  return parts[parts.length - 1];
}

// Normalise all result strings to the three standard chess symbols.
function formatResultSymbol(status: string): string {
  const s = (status ?? "").trim();
  if (s === "1-0" || s === "W") return "1-0";
  if (s === "0-1" || s === "B") return "0-1";
  if (
    s === "1/2-1/2" || s === "\u00bd-\u00bd" || s === "D" || s.toUpperCase() === "DRAW"
  ) return "\u00bd-\u00bd";
  return s || "*";
}

// Builds a compact results digest body for a round_finished notification.
// Shows up to 3 boards sorted by board number, then "+N more" for the rest.
// Example: "Carlsen 1-0 Nepo · Caruana ½-½ Giri · Nakamura 1-0 Duda +4 more"
function buildResultsBody(
  results: Array<
    { white: string; black: string; status: string; boardNr: number | null }
  >,
): string {
  const sorted = [...results].sort((a, b) => {
    if (a.boardNr !== null && b.boardNr !== null) return a.boardNr - b.boardNr;
    if (a.boardNr !== null) return -1;
    if (b.boardNr !== null) return 1;
    return 0;
  });

  const MAX_SHOWN = 3;
  const shown = sorted.slice(0, MAX_SHOWN);
  const rest = sorted.length - MAX_SHOWN;

  const parts = shown.map((r) => {
    const w = extractLastName(r.white);
    const b = extractLastName(r.black);
    const sym = formatResultSymbol(r.status);
    return `${w} ${sym} ${b}`;
  });

  let body = parts.join("; ");
  if (rest > 0) body += ` +${rest} more`;
  return body;
}

async function resolvePlayerFavoriteMap(
  roundId: string,
  playerUserIds: Set<string>,
  choice: AlertChoice | null,
  knownRows:
    | Map<string, Array<{ fide_id: string | null; player_name: string | null }>>
    | null,
): Promise<Map<string, string[]>> {
  // Returns Map<userId, playerName[]> — which specific round players each user favorited.
  const result = new Map<string, string[]>();
  if (playerUserIds.size === 0) return result;

  const games = await fetchAllPages<
    Pick<RoundGameRow, "id" | "player_white" | "player_black" | "players">
  >(
    "Favorite map round games lookup",
    (from, to) =>
      supabase
        .from("games")
        .select("id,player_white,player_black,players")
        .eq("round_id", roundId)
        .order("id")
        .range(from, to),
  );

  if (games.length === 0) return result;

  const roundFideIds = new Set<string>();
  const roundPlayerNames = new Set<string>();
  const fideIdToName = new Map<string, string>();

  for (const g of games) {
    if (g.player_white) {
      roundPlayerNames.add(g.player_white);
    }
    if (g.player_black) {
      roundPlayerNames.add(g.player_black);
    }
    // Use players JSONB array for deterministic fideId→name mapping.
    // player_fide_ids uses array_agg(DISTINCT) which has non-deterministic
    // order, so positional indexing ([0]=white, [1]=black) is unreliable.
    for (const p of g.players ?? []) {
      const fideId = (p as Record<string, unknown>)["fideId"];
      const name = (p as Record<string, unknown>)["name"];
      if (fideId != null && name) {
        const fid = String(fideId);
        roundFideIds.add(fid);
        fideIdToName.set(fid, name as string);
      }
    }
  }

  const matches = knownRows
    ? Array.from(knownRows).flatMap(([user_id, rows]) =>
      rows.map((row) => ({ ...row, user_id }))
    )
    : await collectFavoriteMatches({
      fideIds: Array.from(roundFideIds),
      names: Array.from(roundPlayerNames),
      userIds: Array.from(playerUserIds),
      rpc: (params) => matchFavoritePlayers(params, choice),
      restPage: (column, values, from, to) => {
        const rows = supabase
          .from("user_favorite_players")
          .select("user_id,fide_id,player_name")
          .or(STAR_ALERT_CHOICE)
          .in(column, values);
        return (choice ? rows.is(OWN_ALERTS, null) : rows)
          .order("id")
          .range(from, to);
      },
    });

  for (const row of matches) {
    const userId = row.user_id;
    if (!userId || !playerUserIds.has(userId)) continue;
    if (!result.has(userId)) result.set(userId, []);
    const existing = result.get(userId)!;

    const fideName = row.fide_id ? fideIdToName.get(String(row.fide_id)) : null;
    const name = fideName ?? row.player_name;
    if (!name) continue;
    const lastNameLower = extractLastName(name).toLowerCase();
    const alreadyHas = existing.some(
      (n) => extractLastName(n).toLowerCase() === lastNameLower,
    );
    if (!alreadyHas) existing.push(name);
  }

  return result;
}

function buildEventHeader(
  eventName: string | null,
  roundName: string | null | undefined,
): string | null {
  if (eventName && roundName) return `${eventName} - ${roundName}`;
  if (eventName) return eventName;
  return null;
}

function buildRoundEventDisplayName(
  eventName: string | null,
  tourName: string | null,
  groupSectionCount: number,
): string | null {
  if (!eventName) return tourName;
  if (!tourName || groupSectionCount <= 1) return eventName;

  if (
    normalizeEventLabel(tourName).startsWith(normalizeEventLabel(eventName))
  ) {
    return tourName;
  }

  if (isRedundantOpenSection(eventName, tourName)) {
    return eventName;
  }

  const sectionName = extractTourSection(eventName, tourName);
  if (!sectionName || isRedundantOpenSection(eventName, sectionName)) {
    return eventName;
  }

  return `${eventName} - ${sectionName}`;
}

function extractTourSection(
  eventName: string,
  tourName: string,
): string | null {
  const pipeSection = tourName.split("|").pop()?.trim();
  if (pipeSection && pipeSection !== tourName.trim()) return pipeSection;

  const normalizedEvent = normalizeEventLabel(eventName);
  const normalizedTour = normalizeEventLabel(tourName);
  if (!normalizedTour.startsWith(normalizedEvent)) return null;

  return tourName.slice(eventName.length).replace(/^\s*[-\u2013\u2014:|]\s*/, "")
    .trim() || null;
}

function isRedundantOpenSection(
  eventName: string,
  sectionName: string,
): boolean {
  return /\bopen\b/i.test(sectionName) && /\bopen\b/i.test(eventName);
}

function normalizeEventLabel(value: string): string {
  return value.toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
}

function channelForEvent(eventType: string) {
  switch (eventType) {
    case "round_heads_up":
      return ANDROID_CHANNELS.headsUp;
    case "round_started":
    case "round_finished":
    case "game_started":
    case "game_finished":
      return ANDROID_CHANNELS.favorites;
    case "call_to_action":
      return ANDROID_CHANNELS.callToAction;
    case "collection_games_added":
    case "collection_author_published":
    case "prep_games_added":
    case "prep_download_finished":
    case "prep_download_failed":
    case "smart_event_digest":
    case "smart_event_live":
    case "repertoire_digest":
    case "repertoire_live":
      return ANDROID_CHANNELS.favorites;
    case "book_game_added":
    case "book_game_updated":
    case "book_game_removed":
      return ANDROID_CHANNELS.general;
    default:
      return ANDROID_CHANNELS.general;
  }
}

function buildNotification(
  context: {
    game: GameRow | null;
    round: RoundRow | null;
    eventName: string | null;
    groupBroadcastId: string | null;
  },
  item: OutboxItem,
): NotificationPayload {
  const payload = item.payload ?? {};
  const white = (payload.player_white as string) ??
    context.game?.player_white ??
    "White";
  const black = (payload.player_black as string) ??
    context.game?.player_black ??
    "Black";
  const status = (payload.status as string) ?? context.game?.status ?? "";
  const androidChannelId = channelForEvent(item.event_type);

  if (item.event_type === "game_started") {
    const eventHeader = buildEventHeader(
      context.eventName,
      context.round?.name,
    );
    const playerLine = `${formatPlayerName(white)} vs ${
      formatPlayerName(black)
    } is live.`;
    return {
      title: eventHeader ??
        `${formatPlayerName(white)} vs ${formatPlayerName(black)}`,
      body: playerLine,
      url: null,
      data: { type: "game_started", game_id: item.game_id },
      androidChannelId,
    };
  }

  return {
    title: "ChessEver update",
    body: "You have a new update.",
    url: null,
    data: { type: item.event_type },
    androidChannelId,
  };
}

function isGameOverStatus(status: string | null) {
  if (!status) return false;
  const trimmed = status.trim().toLowerCase();
  if (trimmed.length === 0) return false;
  return trimmed !== "*" && trimmed !== "ongoing";
}

// Deliberately NOT wrapped in an in-process retry: a request that died after
// OneSignal accepted it would be re-sent seconds later. A 5xx/429 or a dropped
// stream here classifies as transient in processItem's catch and takes the
// long outbox backoff instead, where the collapse_id folds any duplicate.
async function sendOneSignalPayload(
  payload: Record<string, unknown>,
): Promise<number | null> {
  const res = await fetch("https://api.onesignal.com/notifications", {
    method: "POST",
    headers: {
      ...jsonHeaders,
      Authorization: `Key ${ONESIGNAL_REST_API_KEY}`,
    },
    body: JSON.stringify(payload),
  });

  if (!res.ok) {
    const text = await res.text();
    throw new Error(`OneSignal API error: ${res.status} ${text}`);
  }

  try {
    const response = await res.json() as { recipients?: unknown };
    if (typeof response?.recipients === "number") {
      return response.recipients;
    }
  } catch {
    // A successful response without JSON may still have been accepted. Do not
    // issue a fallback send when acceptance is uncertain; that could duplicate.
  }
  return null;
}

async function sendLegacyOneSignal(
  userIds: string[],
  notification: NotificationPayload,
) {
  const uniqueUserIds = [...new Set(userIds.filter(Boolean))];
  if (uniqueUserIds.length === 0) return;

  // OneSignal.login() links every enabled subscription for an authenticated
  // account to this external_id. Alias targeting is therefore the canonical
  // multi-device path: it reaches the user's enabled iOS and Android devices
  // without depending on an eventually consistent local token mirror.
  for (
    const batch of chunk(uniqueUserIds, ONESIGNAL_EXTERNAL_ID_CHUNK_SIZE)
  ) {
    const payload: Record<string, unknown> = {
      ...buildOneSignalPayload(notification),
      app_id: ONESIGNAL_APP_ID,
      include_aliases: { external_id: batch },
      target_channel: "push",
    };

    const aliasRecipientCount = await sendOneSignalPayload(payload);
    if (aliasRecipientCount !== 0) continue;

    // External-ID login and the token mirror shipped together. This fallback is
    // only for a legacy/race edge where OneSignal resolves none of the alias
    // batch but an opted-in mirrored subscription still exists. It runs only
    // after a confirmed zero, so it cannot duplicate an accepted alias send.
    const fallbackSubscriptionIds = await fetchLegacySubscriptionFallback(
      batch,
    );
    for (
      const subscriptionBatch of chunk(
        fallbackSubscriptionIds,
        ONESIGNAL_SUBSCRIPTION_ID_CHUNK_SIZE,
      )
    ) {
      await sendOneSignalPayload({
        ...buildOneSignalPayload(notification),
        app_id: ONESIGNAL_APP_ID,
        include_subscription_ids: subscriptionBatch,
        target_channel: "push",
      });
    }
  }
}

// Board alerts are worthless late. Without an explicit priority OneSignal hands
// FCM a normal-priority message, which Android may hold until the next Doze
// maintenance window — minutes after the first move. 10 is "wake the device" on
// both transports and is what OneSignal documents for standard notifications.
const ONESIGNAL_HIGH_PRIORITY = 10;

// ...and if it could not be delivered inside the window where "is live" is
// still true, drop it rather than push a stale board. Finish/results pushes
// keep OneSignal's default TTL: they stay true.
const TIME_CRITICAL_TTL_SECONDS = 900;
const TIME_CRITICAL_TYPES = new Set(["game_started", "round_started"]);

function buildOneSignalPayload(notification: NotificationPayload) {
  const payload: Record<string, unknown> = {
    headings: { en: notification.title },
    contents: { en: notification.body },
    data: notification.data,
    priority: ONESIGNAL_HIGH_PRIORITY,
  };

  const notificationType = typeof notification.data?.type === "string"
    ? notification.data.type
    : null;
  if (notificationType && TIME_CRITICAL_TYPES.has(notificationType)) {
    payload.ttl = TIME_CRITICAL_TTL_SECONDS;
  }

  const collapseId = notificationCollapseId(notification);
  if (collapseId) {
    payload.collapse_id = collapseId;
  }

  if (notification.url) {
    payload.url = notification.url;
  }

  if (notification.imageUrl) {
    // Android draws the big picture as is. iOS downloads an attachment only
    // through a notification service extension, so `mutable_content` is set
    // for the app builds that carry one; without it the text still arrives.
    payload.big_picture = notification.imageUrl;
    payload.ios_attachments = { image: notification.imageUrl };
    payload.mutable_content = true;
  }

  // NOTE: android_channel_id omitted — channels are not registered in
  // OneSignal yet. Notifications use the default channel instead.

  if (notification.iosSound) {
    payload.ios_sound = notification.iosSound;
  }
  if (notification.androidSound) {
    payload.android_sound = notification.androidSound;
  }

  return payload;
}

function notificationCollapseId(
  notification: NotificationPayload,
): string | null {
  const type = typeof notification.data?.type === "string"
    ? notification.data.type
    : null;
  const gameId = typeof notification.data?.game_id === "string"
    ? notification.data.game_id
    : null;
  const roundId = typeof notification.data?.round_id === "string"
    ? notification.data.round_id
    : null;

  if (gameId) return compactCollapseId(`game:${type ?? "update"}:${gameId}`);

  // A later day's push for the same player replaces an unread one.
  const prepProfileId = typeof notification.data?.prep_profile_id === "string"
    ? notification.data.prep_profile_id
    : null;
  if (type === "prep_games_added" && prepProfileId) {
    return compactCollapseId(`prep:${prepProfileId}`);
  }
  // A finished download replaces its failure notice and vice versa.
  if (
    (type === "prep_download_finished" || type === "prep_download_failed") &&
    prepProfileId
  ) {
    return compactCollapseId(`prep-download:${prepProfileId}`);
  }

  if (type === "round_started") {
    const groupedRoundStartKey = notification.data?.grouped_round_start_key;
    if (typeof groupedRoundStartKey === "string" && groupedRoundStartKey) {
      return compactCollapseId(groupedRoundStartKey);
    }
  }

  if (roundId) return compactCollapseId(`round:${type ?? "update"}:${roundId}`);
  return null;
}

function compactCollapseId(value: string): string {
  if (value.length <= 64) return value;
  let hash = 0;
  for (let i = 0; i < value.length; i++) {
    hash = ((hash << 5) - hash + value.charCodeAt(i)) | 0;
  }
  return `${value.slice(0, 48)}:${Math.abs(hash).toString(36)}`;
}

async function fetchLegacySubscriptionFallback(
  userIds: string[],
): Promise<string[]> {
  const subscriptionIds = new Set<string>();
  for (const batch of packForUrlBudget(userIds)) {
    const data = await runQuery<Array<{ subscription_id: string | null }>>(
      "Legacy push token lookup",
      () =>
        supabase
          .from("user_push_tokens")
          .select("subscription_id")
          .eq("provider", "onesignal")
          .eq("opted_in", true)
          .in("user_id", batch),
    );
    for (const row of data ?? []) {
      const subscriptionId = row.subscription_id;
      if (subscriptionId) subscriptionIds.add(subscriptionId);
    }
  }
  return [...subscriptionIds];
}

const POSTGREST_PAGE_SIZE = 1000;

// PostgREST silently caps un-ranged selects at 1000 rows. Any query whose
// result set can exceed that (favorite rows for a star-studded round) must
// page with a stable ORDER BY, or an arbitrary subset of users is dropped.
async function fetchAllPages<T>(
  label: string,
  page: (from: number, to: number) => PromiseLike<PostgrestResult<T[]>>,
): Promise<T[]> {
  const rows: T[] = [];
  let from = 0;
  while (true) {
    // Each page is its own request on the pooled connection, so each page
    // gets its own in-process retry: a stream reset on page 3 of 5 re-fetches
    // page 3, not the whole lookup, and never reaches the outbox retry.
    const start = from;
    const to = from + POSTGREST_PAGE_SIZE - 1;
    const batch = (await runQuery(label, () => page(start, to))) ?? [];
    rows.push(...batch);
    if (batch.length < POSTGREST_PAGE_SIZE) return rows;
    from += POSTGREST_PAGE_SIZE;
  }
}
