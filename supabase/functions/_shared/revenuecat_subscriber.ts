// The RevenueCat subscriber client, ported from chessever_frontend_desktop_oss
// supabase/functions/revenuecat-sync/index.ts (fetchRevenueCatSubscriber).
//
// Difference from that copy: one pinned key, never a list tried in turn. A key
// from another RevenueCat project answering 200 would let its transactions
// satisfy a production claim. The key is REVENUECAT_SECRET_KEY, else the first
// entry of REVENUECAT_API_KEYS, else REVENUECAT_API_KEY (CONTRACT §3.2).

import { isMacProductId } from "./collection_price_ladder.ts";

export const REVENUECAT_LOOKUP_TIMEOUT_MS = 8_000;

/** One entry of `subscriber.non_subscriptions[product_id]`. */
export type RcNonSubscription = {
  id: string;
  store_transaction_id: string | null;
  purchase_date: string | null;
  store: string | null;
  is_sandbox: boolean;
};

export type RcSubscriber = {
  non_subscriptions: Record<string, RcNonSubscription[]>;
};

export type CollectionProvider =
  | "app_store"
  | "play_store"
  | "mac_app_store"
  | "stripe";

export function pinnedRevenueCatKey(
  env: (name: string) => string | undefined = (name) => Deno.env.get(name),
): string | null {
  const secret = env("REVENUECAT_SECRET_KEY")?.trim();
  if (secret) return secret;
  const first = (env("REVENUECAT_API_KEYS") ?? "").split(",").map((key) =>
    key.trim()
  ).find((key) => key.length > 0);
  if (first) return first;
  return env("REVENUECAT_API_KEY")?.trim() || null;
}

/** RevenueCat's `store` (REST lower case, webhooks upper case) to a ledger provider. */
export function rcStoreToProvider(
  store: unknown,
): CollectionProvider | null {
  switch (String(store ?? "").toLowerCase()) {
    case "app_store":
      return "app_store";
    case "play_store":
      return "play_store";
    case "mac_app_store":
      return "mac_app_store";
    case "stripe":
      return "stripe";
    default:
      return null;
  }
}

/**
 * The ledger provider of a collection purchase. RevenueCat keeps the Mac App
 * Store edition as an App Store app (com.chessever.desktop), so its purchases
 * can arrive as `app_store`; a mac_col_ product exists only in that app, so
 * the product id names the Mac App Store whichever label RevenueCat used.
 * Every other product keeps rcStoreToProvider's answer.
 */
export function collectionProviderFor(
  store: unknown,
  productId: unknown,
): CollectionProvider | null {
  const provider = rcStoreToProvider(store);
  if (provider === "app_store" && isMacProductId(productId)) {
    return "mac_app_store";
  }
  return provider;
}

function entryOf(raw: unknown): RcNonSubscription | null {
  if (!raw || typeof raw !== "object") return null;
  const value = raw as Record<string, unknown>;
  const id = typeof value.id === "string" && value.id ? value.id : null;
  if (!id) return null;
  const txn = typeof value.store_transaction_id === "string" &&
      value.store_transaction_id
    ? value.store_transaction_id
    : null;
  return {
    id,
    store_transaction_id: txn,
    purchase_date: typeof value.purchase_date === "string"
      ? value.purchase_date
      : null,
    store: typeof value.store === "string" ? value.store : null,
    is_sandbox: value.is_sandbox === true,
  };
}

export function parseSubscriber(payload: unknown): RcSubscriber | null {
  const subscriber = (payload as { subscriber?: unknown } | null)?.subscriber;
  if (!subscriber || typeof subscriber !== "object") return null;
  const raw = (subscriber as { non_subscriptions?: unknown }).non_subscriptions;
  const nonSubscriptions: Record<string, RcNonSubscription[]> = {};
  if (raw && typeof raw === "object") {
    for (const [productId, list] of Object.entries(raw)) {
      if (!Array.isArray(list)) continue;
      nonSubscriptions[productId] = list.map(entryOf).filter((
        entry,
      ): entry is RcNonSubscription => entry !== null);
    }
  }
  return { non_subscriptions: nonSubscriptions };
}

/**
 * The entry of `productId` whose store_transaction_id or RevenueCat id equals
 * the client's value. Callers store the entry's own ids, never the client's.
 */
export function findNonSubscription(
  subscriber: RcSubscriber | null,
  productId: string,
  clientTransactionId: string,
): RcNonSubscription | null {
  const list = subscriber?.non_subscriptions[productId] ?? [];
  return list.find((entry) =>
    entry.store_transaction_id === clientTransactionId ||
    entry.id === clientTransactionId
  ) ?? null;
}

export class RevenueCatUnavailable extends Error {}

export type SubscriberClient = (uid: string) => Promise<RcSubscriber | null>;

/** GET /v1/subscribers/{uid}. null when RevenueCat has no such subscriber. */
export function revenueCatSubscriberClient(
  options: {
    key?: string | null;
    fetcher?: typeof fetch;
    timeoutMs?: number;
  } = {},
): SubscriberClient {
  const fetcher = options.fetcher ?? fetch;
  return async (uid) => {
    const key = options.key === undefined ? pinnedRevenueCatKey() : options.key;
    if (!key) throw new RevenueCatUnavailable("No RevenueCat secret key");
    let response: Response;
    try {
      response = await fetcher(
        `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(uid)}`,
        {
          headers: {
            Authorization: `Bearer ${key}`,
            Accept: "application/json",
          },
          signal: AbortSignal.timeout(
            options.timeoutMs ?? REVENUECAT_LOOKUP_TIMEOUT_MS,
          ),
        },
      );
    } catch (error) {
      throw new RevenueCatUnavailable(`RevenueCat lookup failed: ${error}`);
    }
    if (response.status === 404) {
      await response.body?.cancel();
      return null;
    }
    if (!response.ok) {
      await response.body?.cancel();
      throw new RevenueCatUnavailable(`RevenueCat returned ${response.status}`);
    }
    return parseSubscriber(await response.json());
  };
}
