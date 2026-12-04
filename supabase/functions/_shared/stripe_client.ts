// Stripe for the collection functions. The client is ported from
// chessever_frontend_desktop_oss supabase/functions/_shared/stripe.ts with the
// same pinned API version, so both repos read Stripe objects the same way.
//
// Handlers never touch the SDK directly: they talk to a StripeGateway, which
// tests replace with a fake. The gateway returns small plain views of the
// Stripe objects, holding only the fields the purchase rules read.

import Stripe from "npm:stripe@17.5.0";

export const STRIPE_API_VERSION: Stripe.LatestApiVersion = "2024-12-18.acacia";

export function stripeClient(
  key: string | undefined = Deno.env.get("STRIPE_SECRET_KEY"),
): Stripe {
  if (!key) throw new Error("STRIPE_SECRET_KEY is not set");
  return new Stripe(key, {
    apiVersion: STRIPE_API_VERSION,
    httpClient: Stripe.createFetchHttpClient(),
  });
}

export type StripeSessionView = {
  id: string;
  url: string | null;
  /** Where Stripe sends the reader after paying (the session's return target). */
  success_url: string | null;
  client_reference_id: string | null;
  livemode: boolean;
  status: string | null;
  payment_status: string | null;
  amount_total: number | null;
  /** total_details.amount_discount: what promotion codes took off. */
  amount_discount: number;
  currency: string | null;
  metadata: Record<string, string>;
  payment_intent: string | null;
  customer: string | null;
  expires_at: number | null;
  /** lookup_key of every line item's price. */
  lookup_keys: string[];
};

export type StripeBalanceView = {
  amount: number;
  fee: number;
  net: number;
  currency: string;
};

export type StripeChargeView = {
  id: string;
  amount: number;
  amount_refunded: number;
  refunded: boolean;
  disputed: boolean;
  balance: StripeBalanceView | null;
};

export type StripePaymentIntentView = {
  id: string;
  metadata: Record<string, string>;
  latest_charge: StripeChargeView | null;
};

export type StripeEventView = {
  id: string;
  type: string;
  livemode: boolean;
  data: { object: Record<string, unknown> };
};

export interface StripeGateway {
  priceIdForLookupKey(lookupKey: string): Promise<string | null>;
  createCustomer(input: { email: string | null; userId: string }): Promise<
    string
  >;
  createCheckoutSession(
    params: Record<string, unknown>,
  ): Promise<{ id: string; url: string | null; expires_at: number | null }>;
  /** null when Stripe does not know the session. */
  retrieveCheckoutSession(id: string): Promise<StripeSessionView | null>;
  expireCheckoutSession(id: string): Promise<void>;
  retrievePaymentIntent(id: string): Promise<StripePaymentIntentView | null>;
  refundPaymentIntent(
    paymentIntentId: string,
    idempotencyKey: string,
  ): Promise<void>;
  verifyEvent(
    rawBody: string,
    signature: string,
    secret: string,
  ): Promise<StripeEventView>;
}

const idOf = (value: unknown): string | null => {
  if (typeof value === "string") return value;
  if (value && typeof value === "object" && "id" in value) {
    const id = (value as { id?: unknown }).id;
    return typeof id === "string" ? id : null;
  }
  return null;
};

const stringMap = (value: unknown): Record<string, string> => {
  const out: Record<string, string> = {};
  if (!value || typeof value !== "object") return out;
  for (const [key, entry] of Object.entries(value)) {
    if (typeof entry === "string") out[key] = entry;
  }
  return out;
};

// deno-lint-ignore no-explicit-any
export function sessionView(raw: any): StripeSessionView {
  const items = Array.isArray(raw?.line_items?.data) ? raw.line_items.data : [];
  return {
    id: String(raw.id),
    url: raw.url ?? null,
    success_url: typeof raw.success_url === "string" ? raw.success_url : null,
    client_reference_id: raw.client_reference_id ?? null,
    livemode: raw.livemode === true,
    status: raw.status ?? null,
    payment_status: raw.payment_status ?? null,
    amount_total: typeof raw.amount_total === "number"
      ? raw.amount_total
      : null,
    amount_discount: typeof raw?.total_details?.amount_discount === "number"
      ? raw.total_details.amount_discount
      : 0,
    currency: typeof raw.currency === "string"
      ? raw.currency.toLowerCase()
      : null,
    metadata: stringMap(raw.metadata),
    payment_intent: idOf(raw.payment_intent),
    customer: idOf(raw.customer),
    expires_at: typeof raw.expires_at === "number" ? raw.expires_at : null,
    lookup_keys: items
      // deno-lint-ignore no-explicit-any
      .map((item: any) => item?.price?.lookup_key)
      .filter((key: unknown): key is string => typeof key === "string"),
  };
}

// deno-lint-ignore no-explicit-any
export function chargeView(raw: any): StripeChargeView | null {
  if (!raw || typeof raw !== "object") return null;
  const bt = raw.balance_transaction;
  const balance = bt && typeof bt === "object" && typeof bt.net === "number"
    ? {
      amount: Number(bt.amount ?? 0),
      fee: Number(bt.fee ?? 0),
      net: Number(bt.net),
      currency: String(bt.currency ?? "").toLowerCase(),
    }
    : null;
  return {
    id: String(raw.id),
    amount: Number(raw.amount ?? 0),
    amount_refunded: Number(raw.amount_refunded ?? 0),
    refunded: raw.refunded === true,
    disputed: raw.disputed === true,
    balance,
  };
}

// deno-lint-ignore no-explicit-any
export function paymentIntentView(raw: any): StripePaymentIntentView {
  return {
    id: String(raw.id),
    metadata: stringMap(raw.metadata),
    latest_charge: chargeView(raw.latest_charge),
  };
}

const isMissing = (error: unknown) =>
  (error as { statusCode?: number })?.statusCode === 404 ||
  (error as { code?: string })?.code === "resource_missing";

export function stripeGateway(stripe: Stripe = stripeClient()): StripeGateway {
  const crypto = Stripe.createSubtleCryptoProvider();
  return {
    async priceIdForLookupKey(lookupKey) {
      const prices = await stripe.prices.list({
        lookup_keys: [lookupKey],
        active: true,
        limit: 1,
      });
      return prices.data[0]?.id ?? null;
    },
    async createCustomer({ email, userId }) {
      // No idempotency key: a retry with a different email would 400.
      const customer = await stripe.customers.create({
        email: email ?? undefined,
        metadata: { supabase_user_id: userId },
      });
      return customer.id;
    },
    async createCheckoutSession(params) {
      const session = await stripe.checkout.sessions.create(
        params as unknown as Stripe.Checkout.SessionCreateParams,
      );
      return {
        id: session.id,
        url: session.url,
        expires_at: session.expires_at,
      };
    },
    async retrieveCheckoutSession(id) {
      try {
        return sessionView(
          await stripe.checkout.sessions.retrieve(id, {
            expand: ["line_items"],
          }),
        );
      } catch (error) {
        if (isMissing(error)) return null;
        throw error;
      }
    },
    async expireCheckoutSession(id) {
      await stripe.checkout.sessions.expire(id);
    },
    async retrievePaymentIntent(id) {
      try {
        return paymentIntentView(
          await stripe.paymentIntents.retrieve(id, {
            expand: ["latest_charge.balance_transaction"],
          }),
        );
      } catch (error) {
        if (isMissing(error)) return null;
        throw error;
      }
    },
    async refundPaymentIntent(paymentIntentId, idempotencyKey) {
      try {
        await stripe.refunds.create({
          payment_intent: paymentIntentId,
          reason: "duplicate",
          metadata: { purchase_kind: "collection" },
        }, { idempotencyKey });
      } catch (error) {
        // A retry after the idempotency window: the money is already back.
        if ((error as { code?: string })?.code === "charge_already_refunded") {
          return;
        }
        throw error;
      }
    },
    async verifyEvent(rawBody, signature, secret) {
      const event = await stripe.webhooks.constructEventAsync(
        rawBody,
        signature,
        secret,
        undefined,
        crypto,
      );
      return event as unknown as StripeEventView;
    },
  };
}
