// collection-stripe-webhook (CONTRACT §3.3). Its own Stripe endpoint and
// secret (STRIPE_COLLECTION_WEBHOOK_SECRET). The account's existing
// stripe-webhook keeps Premium; this endpoint acts only on objects whose
// metadata says purchase_kind=collection, and only in live mode.
//
// Events: checkout.session.completed, checkout.session.async_payment_succeeded,
// charge.refunded, charge.dispute.created, charge.dispute.closed.

import {
  type CollectionEnv,
  isUuid,
  type OfferLookup,
} from "../_shared/collection_commerce.ts";
import { grantStripeSession } from "../_shared/collection_grants.ts";
import type {
  CollectionLedger,
  PurchaseRow,
} from "../_shared/collection_ledger.ts";
import {
  isLadderTier,
  tierProductId,
  tierUsdCents,
} from "../_shared/collection_price_ladder.ts";
import type {
  StripeEventView,
  StripeGateway,
} from "../_shared/stripe_client.ts";

export type StripeWebhookDeps = {
  ledger: CollectionLedger;
  offer: OfferLookup;
  stripe: () => StripeGateway;
  env: CollectionEnv;
  now: () => Date;
  secret: string | undefined;
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

const idOf = (value: unknown): string | null => {
  if (typeof value === "string" && value) return value;
  if (value && typeof value === "object") {
    const id = (value as { id?: unknown }).id;
    return typeof id === "string" && id ? id : null;
  }
  return null;
};

const metadataOf = (value: unknown): Record<string, string> => {
  const raw = (value as { metadata?: unknown } | null)?.metadata;
  const out: Record<string, string> = {};
  if (raw && typeof raw === "object") {
    for (const [key, entry] of Object.entries(raw)) {
      if (typeof entry === "string") out[key] = entry;
    }
  }
  return out;
};

/** Columns for a tombstone, from the payment intent's collection metadata. */
export function tombstoneFromMetadata(
  meta: Record<string, string>,
  raw: Record<string, unknown>,
): Partial<PurchaseRow> {
  const tier = Number(meta.price_tier);
  const priced = isLadderTier(tier);
  return {
    user_id: isUuid(meta.supabase_user_id) ? meta.supabase_user_id : null,
    user_ref: meta.supabase_user_id || "unknown",
    collection_id: meta.collection_id || null,
    collection_slug: meta.collection_slug || null,
    author_user_id: isUuid(meta.author_user_id) ? meta.author_user_id : null,
    author_ref: meta.author_ref || null,
    product_id: priced ? tierProductId(tier) : null,
    price_tier: priced ? tier : null,
    price_kind: meta.price_kind === "premium"
      ? "premium"
      : meta.price_kind === "full"
      ? "full"
      : null,
    list_usd_cents: priced ? tierUsdCents(tier) : null,
    raw,
  };
}

export function createCollectionStripeWebhookHandler(deps: StripeWebhookDeps) {
  /** The payment intent's metadata, read from Stripe when the object lacks it. */
  async function collectionMetadata(
    object: Record<string, unknown>,
    paymentIntent: string,
  ): Promise<Record<string, string> | null> {
    const own = metadataOf(object);
    if (own.purchase_kind === "collection") return own;
    const intent = await deps.stripe().retrievePaymentIntent(paymentIntent);
    if (intent?.metadata.purchase_kind === "collection") return intent.metadata;
    return null;
  }

  async function onSession(event: StripeEventView) {
    const object = event.data.object;
    if (metadataOf(object).purchase_kind !== "collection") {
      return json({ ignored: "not_collection" });
    }
    const id = idOf(object);
    if (!id) return json({ ignored: "no_session" });
    const stripe = deps.stripe();
    // The event's copy has no line items; read the session as it is now.
    const session = await stripe.retrieveCheckoutSession(id);
    if (!session) return json({ refused: "unknown_session" });
    const grant = await grantStripeSession({ ...deps, stripe }, session);
    if (grant.state === "refused") {
      console.warn(`collection session ${id} refused: ${grant.reason}`);
      return json({ refused: grant.reason });
    }
    return json({ state: grant.state });
  }

  async function onRefund(event: StripeEventView) {
    const charge = event.data.object;
    const paymentIntent = idOf(charge.payment_intent);
    if (!paymentIntent) return json({ ignored: "no_payment_intent" });
    const meta = await collectionMetadata(charge, paymentIntent);
    if (!meta) return json({ ignored: "not_collection" });
    const amount = Number(charge.amount ?? 0);
    const refunded = Number(charge.amount_refunded ?? 0);
    // Full refunds only; a partial refund leaves the book with the reader.
    if (charge.refunded !== true && !(amount > 0 && refunded >= amount)) {
      return json({ ignored: "partial_refund" });
    }
    const result = await deps.ledger.stripeReversal(
      paymentIntent,
      "refunded",
      "refund",
      tombstoneFromMetadata(meta, { event: event.id, charge: idOf(charge) }),
    );
    return json({ outcome: result.outcome });
  }

  async function onDispute(event: StripeEventView) {
    const dispute = event.data.object;
    const paymentIntent = idOf(dispute.payment_intent);
    if (!paymentIntent) return json({ ignored: "no_payment_intent" });
    const meta = await collectionMetadata(dispute, paymentIntent);
    if (!meta) return json({ ignored: "not_collection" });
    const status = String(dispute.status ?? "");
    const tombstone = tombstoneFromMetadata(meta, {
      event: event.id,
      dispute: idOf(dispute),
    });
    if (event.type === "charge.dispute.created") {
      const result = await deps.ledger.stripeReversal(
        paymentIntent,
        "disputed",
        `dispute:${String(dispute.reason ?? "unknown")}`,
        tombstone,
      );
      return json({ outcome: result.outcome });
    }
    if (status === "won") {
      const result = await deps.ledger.stripeReversal(
        paymentIntent,
        "dispute_won",
        "dispute_won",
        tombstone,
      );
      // Won after the reader bought it again: the older payment goes back.
      if (result.refund_needed.length > 0) {
        await deps.stripe().refundPaymentIntent(
          paymentIntent,
          `refund:${paymentIntent}`,
        );
      }
      return json({ outcome: result.outcome });
    }
    const result = await deps.ledger.stripeReversal(
      paymentIntent,
      "dispute_lost",
      `dispute_${status || "closed"}`,
      tombstone,
    );
    return json({ outcome: result.outcome });
  }

  return async (req: Request): Promise<Response> => {
    if (req.method !== "POST") return json({ code: "method_not_allowed" }, 405);
    if (!deps.secret) {
      return json({ code: "webhook_not_configured" }, 503);
    }
    const signature = req.headers.get("stripe-signature") ?? "";
    const rawBody = await req.text();
    let event: StripeEventView;
    try {
      event = await deps.stripe().verifyEvent(rawBody, signature, deps.secret);
    } catch {
      return json({ code: "invalid_signature" }, 400);
    }
    // Test-mode events never grant or revoke production purchases.
    if (event.livemode !== true) {
      return json({ code: "livemode_required" }, 400);
    }
    try {
      switch (event.type) {
        case "checkout.session.completed":
        case "checkout.session.async_payment_succeeded":
          return await onSession(event);
        case "charge.refunded":
          return await onRefund(event);
        case "charge.dispute.created":
        case "charge.dispute.closed":
          return await onDispute(event);
        default:
          return json({ ignored: event.type });
      }
    } catch (error) {
      // 500 makes Stripe retry; every write above is idempotent.
      console.error(`collection webhook ${event.type} failed`, error);
      return json({ code: "internal" }, 500);
    }
  };
}
