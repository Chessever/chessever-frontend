// revenuecat-webhook's collection branch (CONTRACT §3.4). index.ts hands every
// event whose product id is on the collection ladder here, before the
// subscription sync, and returns what this answers. Collection products earn
// no affiliate commission and never touch subscriptions. The ladder includes
// the Mac App Store ids (mac_col_...), which count only with store
// MAC_APP_STORE (CONTRACT §9).
//
// Who: event.app_user_id only (never aliases or transfer lists), and only when
// it is an existing, permanent account. Anything else is skipped with 200.

import type { SupabaseClient } from "npm:@supabase/supabase-js@2.39.0";
import type { PaymentAnalyticsEvent } from "../_shared/payment-analytics.ts";
import {
  collectionEnv,
  gamebaseCommerceClient,
  isUuid,
} from "../_shared/collection_commerce.ts";
import {
  type GrantDeps,
  moneyFromRevenueCatEvent,
  pickIntent,
  recordStorePurchase,
} from "../_shared/collection_grants.ts";
import { supabaseCollectionLedger } from "../_shared/collection_ledger.ts";
import {
  isCollectionProductId,
  isMacProductId,
  tierFromProductId,
  tierUsdCents,
} from "../_shared/collection_price_ladder.ts";
import { collectionProviderFor } from "../_shared/revenuecat_subscriber.ts";

export const REFUND_REASONS = new Set(["REFUND", "CUSTOMER_SUPPORT", "FRAUD"]);

export function isCollectionEvent(event: Record<string, unknown>): boolean {
  return isCollectionProductId(event.product_id);
}

export type CollectionEventResult = {
  status: number;
  body: Record<string, unknown>;
  /** Recorded once by index.ts's finally, like the subscription path. */
  analyticsEvent: PaymentAnalyticsEvent | null;
};

const text = (value: unknown): string | null => {
  if (value === null || value === undefined) return null;
  const str = String(value).trim();
  return str.length === 0 || str === "null" ? null : str;
};

function appsflyerId(event: Record<string, unknown>): string | null {
  const attrs = (event.subscriber_attributes ?? {}) as Record<
    string,
    { value?: string }
  >;
  return text(attrs.$appsflyerId?.value);
}

function nativeAppId(store: string): string | null {
  if (store === "PLAY_STORE") return "com.chessEver.app";
  if (store === "APP_STORE") return "id6752567269";
  return Deno.env.get("APPSFLYER_MAC_APP_ID") ?? null;
}

/** The same payment analytics row the subscription path writes. */
export function collectionAnalytics(
  event: Record<string, unknown>,
  userId: string,
  kind: "purchase" | "refund",
): PaymentAnalyticsEvent {
  const eventId = String(event.id ?? "");
  const price = typeof event.price === "number" ? event.price : 0;
  const local = typeof event.price_in_purchased_currency === "number"
    ? event.price_in_purchased_currency
    : null;
  const paid = local ?? price;
  const at = (value: unknown) =>
    typeof value === "number" && Number.isFinite(value)
      ? new Date(value)
      : null;
  const occurred = kind === "refund"
    ? at(event.event_timestamp_ms) ?? at(event.purchased_at_ms) ?? new Date()
    : at(event.purchased_at_ms) ?? at(event.event_timestamp_ms) ?? new Date();
  return {
    event_key: `revenuecat:${eventId}`,
    channel: "mobile",
    provider: "revenuecat",
    user_id: userId,
    appsflyer_id: appsflyerId(event),
    app_id: nativeAppId(String(event.store ?? "").toUpperCase()),
    event_name: kind,
    transaction_id: String(event.transaction_id ?? eventId),
    amount: kind === "refund" ? -Math.abs(paid) : paid,
    currency: (local !== null ? text(event.currency) ?? "USD" : "USD")
      .toUpperCase(),
    occurred_at: occurred.toISOString(),
    is_sandbox: event.environment === "SANDBOX",
  };
}

const done = (
  message: string,
  analyticsEvent: PaymentAnalyticsEvent | null = null,
  extra: Record<string, unknown> = {},
): CollectionEventResult => ({
  status: 200,
  body: { message, ...extra },
  analyticsEvent,
});

export async function handleCollectionEvent(
  event: Record<string, unknown>,
  deps: GrantDeps,
): Promise<CollectionEventResult> {
  const type = String(event.type ?? "");
  const cancelReason = text(event.cancel_reason);
  const isPurchase = type === "NON_RENEWING_PURCHASE";
  const isRefund = type === "CANCELLATION" && cancelReason !== null &&
    REFUND_REASONS.has(cancelReason);
  if (!isPurchase && !isRefund) return done("Collection event ignored");

  const userId = text(event.app_user_id)?.toLowerCase() ?? null;
  if (!isUuid(userId)) return done("Collection event skipped: no account");
  const permanent = await deps.ledger.userIsPermanent(userId);
  if (permanent !== true) {
    return done("Collection event skipped: not a permanent account");
  }
  const productId = String(event.product_id);
  const tier = tierFromProductId(productId)!;
  const txn = text(event.transaction_id);
  const provider = collectionProviderFor(event.store, productId);
  if (!txn || !provider || provider === "stripe") {
    return done("Collection event skipped: no store transaction");
  }
  // A mac_col_ product is sold by the Mac App Store and nowhere else.
  if (isMacProductId(productId) && provider !== "mac_app_store") {
    return done("Collection event skipped: store mismatch");
  }
  const isSandbox = event.environment === "SANDBOX";

  if (isRefund) {
    const result = await deps.ledger.storeReversal({
      store_transaction_id: txn,
      user_id: userId,
      user_ref: userId,
      provider,
      product_id: productId,
      price_tier: tier,
      list_usd_cents: tierUsdCents(tier),
      rc_event_id: text(event.id),
      is_sandbox: isSandbox,
      raw: { source: "revenuecat_webhook", event_id: text(event.id), type },
    }, cancelReason!);
    return done(
      "Collection refund recorded",
      collectionAnalytics(event, userId, "refund"),
      { outcome: result.outcome },
    );
  }

  const money = moneyFromRevenueCatEvent(event);
  const analytics = collectionAnalytics(event, userId, "purchase");
  const known = await deps.ledger.purchaseByStoreIds(txn, null);
  if (known) {
    await deps.ledger.fillStoreMoney(txn, money);
    return done("Collection purchase amounts recorded", analytics);
  }
  const purchasedAt = typeof event.purchased_at_ms === "number"
    ? event.purchased_at_ms
    : null;
  const intents = await deps.ledger.unclaimedIntents(userId, productId);
  const intent = pickIntent(intents, provider, purchasedAt);
  const result = await recordStorePurchase(deps, {
    userId,
    productId,
    provider,
    storeTransactionId: txn,
    rcTransactionId: null,
    isSandbox,
    intent,
    rcEventId: text(event.id),
    money,
    raw: { source: "revenuecat_webhook", event_id: text(event.id), type },
  });
  if (result.outcome === "exists") {
    // A claim landed between the read and the write; add the amounts to it.
    await deps.ledger.fillStoreMoney(txn, money);
  }
  return done("Collection purchase recorded", analytics, {
    outcome: result.outcome,
    status: result.purchase.status,
  });
}

export function collectionWebhookDeps(admin: SupabaseClient): GrantDeps {
  return {
    ledger: supabaseCollectionLedger(admin),
    offer: gamebaseCommerceClient(),
    env: collectionEnv(),
    now: () => new Date(),
  };
}
