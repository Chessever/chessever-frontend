// Grant flows shared by collection-purchase (claim, reconcile, confirm),
// collection-stripe-webhook and revenuecat-webhook's collection branch, so
// every path that records a purchase applies the same checks (CONTRACT §3).

import {
  authorUserId,
  type CollectionCard,
  type CollectionEnv,
  GamebaseUnavailable,
  isUuid,
  type OfferLookup,
  type PriceKind,
  sandboxAllowed,
  storeSandboxAllowed,
} from "./collection_commerce.ts";
import type {
  CollectionLedger,
  IntentRow,
  PurchaseInput,
  PurchaseRow,
  RecordResult,
} from "./collection_ledger.ts";
import {
  isLadderTier,
  tierFromProductId,
  tierProductId,
  tierUsdCents,
} from "./collection_price_ladder.ts";
import type { CollectionProvider } from "./revenuecat_subscriber.ts";
import type { StripeGateway, StripeSessionView } from "./stripe_client.ts";

export const SANDBOX_GRANT_MS = 7 * 24 * 60 * 60 * 1000;
/** A purchase may predate its intent by this much (clock skew, slow writes). */
export const INTENT_SKEW_MS = 5 * 60 * 1000;

export type GrantDeps = {
  ledger: CollectionLedger;
  offer: OfferLookup;
  env: CollectionEnv;
  now: () => Date;
};

/** Title, cover and author for the ledger. Never blocks a paid grant. */
export async function bestEffortOffer(deps: GrantDeps, idOrSlug: string) {
  try {
    return await deps.offer(idOrSlug);
  } catch (error) {
    if (!(error instanceof GamebaseUnavailable)) throw error;
    console.warn(`collection offer unavailable for ${idOrSlug}: ${error}`);
    return null;
  }
}

export function cardFromPurchase(
  purchase: Pick<
    PurchaseRow,
    "collection_id" | "collection_slug" | "collection_title"
  >,
  fallback?: { id: string; slug: string },
): CollectionCard {
  return {
    id: purchase.collection_id ?? fallback?.id ?? "",
    slug: purchase.collection_slug ?? fallback?.slug ?? "",
    title: purchase.collection_title,
    cover_url: null,
  };
}

/**
 * The single unclaimed intent this purchase can belong to: same product and
 * store, created no later than five minutes after the purchase. Zero or
 * several candidates mean the purchase is kept as a credit.
 */
export function pickIntent(
  intents: IntentRow[],
  provider: CollectionProvider,
  purchasedAt: number | null,
): IntentRow | null {
  const candidates = intents.filter((intent) =>
    intent.status !== "claimed" && intent.channel === provider &&
    (purchasedAt === null ||
      Date.parse(intent.created_at) <= purchasedAt + INTENT_SKEW_MS)
  );
  return candidates.length === 1 ? candidates[0] : null;
}

export type StorePurchase = {
  userId: string;
  productId: string;
  provider: CollectionProvider;
  storeTransactionId: string | null;
  rcTransactionId: string | null;
  isSandbox: boolean;
  /** The intent it opens, or null to keep it as a credit. */
  intent: IntentRow | null;
  rcEventId?: string | null;
  money?: Partial<PurchaseRow>;
  raw: Record<string, unknown>;
};

/**
 * Records a RevenueCat transaction: a grant for its intent, a credit with no
 * intent, a credit when the reader owns the collection already, or a
 * sandbox_rejected tombstone for a sandbox purchase by anyone not allowlisted.
 */
export async function recordStorePurchase(
  deps: GrantDeps,
  purchase: StorePurchase,
): Promise<RecordResult> {
  const tier = tierFromProductId(purchase.productId);
  if (tier === null) throw new Error(`Not a collection product`);
  const now = deps.now();
  const base: PurchaseInput = {
    user_id: purchase.userId,
    user_ref: purchase.userId,
    provider: purchase.provider,
    product_id: purchase.productId,
    price_tier: tier,
    list_usd_cents: tierUsdCents(tier),
    store_transaction_id: purchase.storeTransactionId,
    rc_transaction_id: purchase.rcTransactionId,
    rc_event_id: purchase.rcEventId ?? null,
    is_sandbox: purchase.isSandbox,
    raw: purchase.raw,
    ...purchase.money,
    status: "credit",
  };
  if (purchase.isSandbox && !storeSandboxAllowed(deps.env, purchase.userId)) {
    return deps.ledger.recordPurchase({
      ...base,
      status: "revoked",
      collection_id: purchase.intent?.collection_id ?? null,
      collection_slug: purchase.intent?.collection_slug ?? null,
      revoked_at: now.toISOString(),
      revoke_reason: "sandbox_rejected",
    }, "credit");
  }
  const expiresAt = purchase.isSandbox
    ? new Date(now.getTime() + SANDBOX_GRANT_MS).toISOString()
    : null;
  if (!purchase.intent) {
    return deps.ledger.recordPurchase(
      { ...base, expires_at: expiresAt },
      "credit",
    );
  }
  const intent = purchase.intent;
  const offer = await bestEffortOffer(deps, intent.collection_id);
  return deps.ledger.recordPurchase({
    ...base,
    status: "active",
    collection_id: intent.collection_id,
    collection_slug: intent.collection_slug,
    collection_title: offer?.title ?? null,
    author_user_id: offer ? authorUserId(offer, deps.env.projectRef) : null,
    author_ref: offer?.authorRef ?? null,
    price_kind: intent.price_kind,
    intent_id: intent.id,
    expires_at: expiresAt,
  }, "credit");
}

const THREE_DECIMAL = new Set(["bhd", "jod", "kwd", "omr", "tnd"]);
const ZERO_DECIMAL = new Set([
  "bif",
  "clp",
  "djf",
  "gnf",
  "jpy",
  "kmf",
  "krw",
  "mga",
  "pyg",
  "rwf",
  "ugx",
  "vnd",
  "vuv",
  "xaf",
  "xof",
  "xpf",
]);

export function majorToMinor(amount: number, currency: string): number {
  const code = currency.toLowerCase();
  const factor = THREE_DECIMAL.has(code)
    ? 1000
    : ZERO_DECIMAL.has(code)
    ? 1
    : 100;
  return Math.round(amount * factor);
}

/** Money fields from a RevenueCat event. Net is an estimate for payouts. */
export function moneyFromRevenueCatEvent(
  event: Record<string, unknown>,
): Partial<PurchaseRow> {
  const num = (value: unknown) =>
    typeof value === "number" && Number.isFinite(value) ? value : null;
  const price = num(event.price);
  const local = num(event.price_in_purchased_currency);
  const currency = typeof event.currency === "string" && event.currency
    ? event.currency.toUpperCase()
    : null;
  const commission = num(event.commission_percentage);
  const tax = num(event.tax_percentage);
  const money: Partial<PurchaseRow> = {};
  if (local !== null && currency) {
    money.paid_amount_minor = majorToMinor(local, currency);
    money.paid_currency = currency;
  }
  if (price !== null) money.paid_usd_cents = Math.round(price * 100);
  if (commission !== null) money.store_commission_pct = commission;
  if (tax !== null) money.tax_pct = tax;
  if (price !== null && commission !== null && tax !== null) {
    money.net_usd_cents = Math.round(
      price * (1 - tax) * (1 - commission) * 100,
    );
  }
  if (typeof event.id === "string") money.rc_event_id = event.id;
  return money;
}

export type StripeGrantState =
  | "granted"
  | "processing"
  | "open"
  | "expired"
  | "refunded"
  | "refused";

export type StripeGrant = {
  state: StripeGrantState;
  /** Why a session was refused (unknown_session, livemode, ...). */
  reason?: string;
  purchase?: PurchaseRow;
};

export type StripeGrantDeps = GrantDeps & { stripe: StripeGateway };

function stateOfExisting(row: PurchaseRow): StripeGrantState {
  if (row.status === "active" || row.status === "duplicate") return "granted";
  return "refunded";
}

async function refundDuplicate(deps: StripeGrantDeps, paymentIntent: string) {
  await deps.stripe.refundPaymentIntent(
    paymentIntent,
    `refund:${paymentIntent}`,
  );
}

async function expireOtherSessions(
  deps: StripeGrantDeps,
  userId: string,
  collectionId: string,
  sessionId: string,
) {
  const others = await deps.ledger.otherOpenCheckoutSessions(
    userId,
    collectionId,
    sessionId,
  );
  for (const other of others) {
    try {
      await deps.stripe.expireCheckoutSession(other.session_id);
    } catch (error) {
      // Already completed or expired on Stripe's side; the row follows.
      console.warn(`could not expire ${other.session_id}: ${error}`);
    }
    await deps.ledger.setCheckoutStatus(other.session_id, "expired");
  }
}

/**
 * A $0 session a tester paid with a 100% promotion code: the buyer is in
 * COLLECTION_SANDBOX_USER_IDS (the only readers Checkout offers a code to),
 * nothing was charged, and the discount covered the whole price. Granted as
 * a sandbox purchase that expires after SANDBOX_GRANT_MS. Every other $0
 * session is still refused.
 */
export function isStripeTestGrant(
  env: CollectionEnv,
  session: StripeSessionView,
): boolean {
  const userId = session.metadata.supabase_user_id ?? "";
  // Stripe reports a fully discounted payment session as "paid" (seen live,
  // 2026-12-02); "no_payment_required" is accepted too.
  return session.amount_total === 0 &&
    (session.payment_status === "paid" ||
      session.payment_status === "no_payment_required") &&
    session.amount_discount > 0 &&
    isUuid(userId) && sandboxAllowed(env, userId);
}

/**
 * Grants a Checkout Session, with the same checks from the webhook and from
 * confirm's pull-grant (CONTRACT §3.3). Idempotent: a repeat answers from the
 * ledger, a duplicate is refunded with the key refund:<payment_intent>.
 */
export async function grantStripeSession(
  deps: StripeGrantDeps,
  session: StripeSessionView,
): Promise<StripeGrant> {
  const meta = session.metadata;
  if (meta.purchase_kind !== "collection") {
    return { state: "refused", reason: "not_collection" };
  }
  if (!session.livemode) return { state: "refused", reason: "livemode" };
  const row = await deps.ledger.checkoutSession(session.id);
  if (!row) return { state: "refused", reason: "unknown_session" };
  if (session.status === "expired") {
    await deps.ledger.setCheckoutStatus(session.id, "expired");
    return { state: "expired" };
  }
  if (session.status === "open") return { state: "open" };
  if (session.status !== "complete") {
    return { state: "refused", reason: "not_complete" };
  }
  const testGrant = isStripeTestGrant(deps.env, session);
  if (!testGrant) {
    if (session.payment_status === "unpaid") return { state: "processing" };
    if (session.payment_status !== "paid") {
      return { state: "refused", reason: "not_paid" };
    }
    if (!session.amount_total || session.amount_total <= 0) {
      return { state: "refused", reason: "zero_amount" };
    }
  }
  const userId = meta.supabase_user_id;
  const tier = Number(meta.price_tier);
  if (
    !isUuid(userId) || session.client_reference_id !== userId ||
    row.user_id !== userId || row.collection_id !== meta.collection_id ||
    !isLadderTier(tier) || row.price_tier !== tier
  ) {
    return { state: "refused", reason: "session_mismatch" };
  }
  const productId = tierProductId(tier);
  if (
    session.lookup_keys.length !== 1 || session.lookup_keys[0] !== productId
  ) {
    return { state: "refused", reason: "price_mismatch" };
  }
  const paymentIntent = session.payment_intent;
  if (!paymentIntent && !testGrant) {
    return { state: "refused", reason: "no_payment_intent" };
  }

  const existing = await deps.ledger.purchaseByCheckoutSession(session.id);
  if (existing) {
    if (existing.status === "duplicate" && paymentIntent) {
      await refundDuplicate(deps, paymentIntent);
    }
    return { state: stateOfExisting(existing), purchase: existing };
  }

  const intent = paymentIntent
    ? await deps.stripe.retrievePaymentIntent(paymentIntent)
    : null;
  const charge = intent?.latest_charge ?? null;
  if (charge?.refunded || charge?.disputed) {
    return { state: "refunded", reason: "charge_reversed" };
  }
  const balance = charge?.balance ?? null;
  const currency = session.currency ?? "usd";
  const priceKind: PriceKind = meta.price_kind === "premium"
    ? "premium"
    : "full";
  const offer = await bestEffortOffer(deps, row.collection_id);
  const result = await deps.ledger.recordPurchase({
    user_id: userId,
    user_ref: userId,
    provider: "stripe",
    collection_id: row.collection_id,
    collection_slug: row.collection_slug,
    collection_title: offer?.title ?? null,
    author_user_id: isUuid(meta.author_user_id) ? meta.author_user_id : null,
    author_ref: meta.author_ref || null,
    product_id: productId,
    price_tier: tier,
    price_kind: priceKind,
    list_usd_cents: tierUsdCents(tier),
    paid_amount_minor: session.amount_total,
    paid_currency: currency.toUpperCase(),
    paid_usd_cents: currency === "usd"
      ? session.amount_total
      : balance?.currency === "usd"
      ? balance.amount
      : null,
    store_commission_pct: balance && balance.amount > 0
      ? balance.fee / balance.amount
      : null,
    net_usd_cents: balance?.currency === "usd" ? balance.net : null,
    stripe_checkout_session_id: session.id,
    stripe_payment_intent_id: paymentIntent,
    stripe_customer_id: session.customer,
    status: "active",
    // A tester's 100% promotion code: counted like a store sandbox purchase.
    ...(testGrant
      ? {
        is_sandbox: true,
        expires_at: new Date(deps.now().getTime() + SANDBOX_GRANT_MS)
          .toISOString(),
      }
      : {}),
    raw: {
      session_id: session.id,
      payment_intent: paymentIntent,
      charge: charge?.id ?? null,
      amount_total: session.amount_total,
      amount_discount: session.amount_discount,
      currency,
      balance,
      ...(testGrant ? { test_grant: "sandbox_promotion_code" } : {}),
    },
  }, "duplicate");

  switch (result.outcome) {
    case "refused":
      return { state: "refunded", reason: "reversed_before_grant" };
    case "exists":
      if (result.purchase.status === "duplicate" && paymentIntent) {
        await refundDuplicate(deps, paymentIntent);
      }
      return {
        state: stateOfExisting(result.purchase),
        purchase: result.purchase,
      };
    case "owned":
      // The reader paid twice for one book: give the money back.
      if (paymentIntent) await refundDuplicate(deps, paymentIntent);
      await deps.ledger.setCheckoutStatus(session.id, "complete");
      return { state: "granted", purchase: result.purchase };
    default:
      await deps.ledger.setCheckoutStatus(session.id, "complete");
      await expireOtherSessions(deps, userId, row.collection_id, session.id);
      return { state: "granted", purchase: result.purchase };
  }
}
