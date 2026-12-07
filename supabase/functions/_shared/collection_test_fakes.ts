// Fakes for the collection handler tests. Test-only: no function imports it.

import type {
  CollectionEnv,
  CommerceCollection,
  OfferLookup,
} from "./collection_commerce.ts";
import type {
  RcNonSubscription,
  RcSubscriber,
  SubscriberClient,
} from "./revenuecat_subscriber.ts";
import type {
  StripeEventView,
  StripeGateway,
  StripePaymentIntentView,
  StripeSessionView,
} from "./stripe_client.ts";

export const ALICE = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
export const BOB = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
export const TESTER = "cccccccc-cccc-4ccc-8ccc-cccccccccccc";
export const NOW = new Date("2026-12-01T12:00:00Z");

export function env(fields: Partial<CollectionEnv> = {}): CollectionEnv {
  return {
    salesChannels: new Set(["app_store", "play_store", "stripe"]),
    sandboxUserIds: new Set([TESTER]),
    storeSandboxOpen: false,
    tosConsent: false,
    projectRef: "oelbsuggrzyqwzmvidju",
    ...fields,
  };
}

export function book(
  fields: Partial<CommerceCollection> = {},
): CommerceCollection {
  return {
    id: "c-najdorf",
    slug: "najdorf-files",
    title: "The Najdorf Files",
    kind: "book",
    coverUrl: "https://img.test/najdorf.webp",
    status: "published",
    mode: "paid_discount",
    priceTier: 3,
    premiumPriceTier: 2,
    ownerUserId: BOB,
    ownerAuthProject: "oelbsuggrzyqwzmvidju",
    authorRef: "account:bob",
    ...fields,
  };
}

export class FakeCatalog {
  books = new Map<string, CommerceCollection>();
  down = false;
  calls = 0;
  constructor(...items: CommerceCollection[]) {
    for (const item of items) this.add(item);
  }
  add(item: CommerceCollection) {
    this.books.set(item.id, item);
    this.books.set(item.slug, item);
  }
  lookup: OfferLookup = async (idOrSlug) => {
    this.calls += 1;
    if (this.down) {
      const { GamebaseUnavailable } = await import("./collection_commerce.ts");
      throw new GamebaseUnavailable("down");
    }
    return this.books.get(idOrSlug) ?? null;
  };
}

export class FakeRevenueCat {
  subscribers = new Map<string, RcSubscriber>();
  down = false;
  add(uid: string, productId: string, entry: Partial<RcNonSubscription>) {
    const subscriber = this.subscribers.get(uid) ??
      { non_subscriptions: {} };
    (subscriber.non_subscriptions[productId] ??= []).push({
      id: "rc_1",
      store_transaction_id: "2000000001",
      purchase_date: NOW.toISOString(),
      store: "app_store",
      is_sandbox: false,
      ...entry,
    });
    this.subscribers.set(uid, subscriber);
  }
  client: SubscriberClient = async (uid) => {
    if (this.down) {
      const { RevenueCatUnavailable } = await import(
        "./revenuecat_subscriber.ts"
      );
      throw new RevenueCatUnavailable("down");
    }
    return this.subscribers.get(uid) ?? null;
  };
}

export function session(
  fields: Partial<StripeSessionView> = {},
): StripeSessionView {
  return {
    id: "cs_live_1",
    url: "https://checkout.stripe.com/c/pay/cs_live_1",
    success_url: null,
    client_reference_id: ALICE,
    livemode: true,
    status: "complete",
    payment_status: "paid",
    amount_total: 2999,
    amount_discount: 0,
    currency: "usd",
    metadata: {
      purchase_kind: "collection",
      supabase_user_id: ALICE,
      collection_id: "c-najdorf",
      collection_slug: "najdorf-files",
      price_tier: "3",
      price_kind: "full",
      author_user_id: BOB,
      author_ref: "account:bob",
    },
    payment_intent: "pi_1",
    customer: "cus_1",
    expires_at: Math.floor(NOW.getTime() / 1000) + 2100,
    lookup_keys: ["col_2999"],
    ...fields,
  };
}

export class FakeStripe implements StripeGateway {
  sessions = new Map<string, StripeSessionView>();
  intents = new Map<string, StripePaymentIntentView>();
  created: Record<string, unknown>[] = [];
  customersCreated: string[] = [];
  expired: string[] = [];
  refunds: Array<{ paymentIntent: string; key: string }> = [];
  prices = new Map<string, string>(
    Array.from({ length: 40 }, (_, i) => {
      const cents = 999 + i * 1000;
      const id = `col_${String(cents).padStart(4, "0")}`;
      return [id, `price_${id}`];
    }),
  );
  verify?: StripeGateway["verifyEvent"];
  private seq = 0;

  priceIdForLookupKey(lookupKey: string) {
    return Promise.resolve(this.prices.get(lookupKey) ?? null);
  }
  createCustomer(input: { email: string | null; userId: string }) {
    this.customersCreated.push(input.userId);
    return Promise.resolve(`cus_new_${input.userId.slice(0, 4)}`);
  }
  createCheckoutSession(params: Record<string, unknown>) {
    this.seq += 1;
    this.created.push(params);
    const id = `cs_live_new${this.seq}`;
    this.sessions.set(
      id,
      session({
        id,
        status: "open",
        payment_status: "unpaid",
        success_url: (params.success_url as string) ?? null,
        metadata: (params.metadata as Record<string, string>) ??
          session().metadata,
      }),
    );
    return Promise.resolve({
      id,
      url: `https://checkout.stripe.com/c/pay/${id}`,
      expires_at: params.expires_at as number,
    });
  }
  retrieveCheckoutSession(id: string) {
    return Promise.resolve(this.sessions.get(id) ?? null);
  }
  expireCheckoutSession(id: string) {
    this.expired.push(id);
    return Promise.resolve();
  }
  retrievePaymentIntent(id: string) {
    return Promise.resolve(
      this.intents.get(id) ??
        {
          id,
          metadata: {},
          latest_charge: {
            id: `ch_${id}`,
            amount: 2999,
            amount_refunded: 0,
            refunded: false,
            disputed: false,
            balance: { amount: 2999, fee: 117, net: 2882, currency: "usd" },
          },
        },
    );
  }
  refundPaymentIntent(paymentIntent: string, key: string) {
    this.refunds.push({ paymentIntent, key });
    return Promise.resolve();
  }
  verifyEvent(
    rawBody: string,
    signature: string,
    secret: string,
  ): Promise<StripeEventView> {
    if (this.verify) return this.verify(rawBody, signature, secret);
    if (signature !== `ok:${secret}`) {
      return Promise.reject(new Error("bad signature"));
    }
    return Promise.resolve(JSON.parse(rawBody) as StripeEventView);
  }
}

/** Signs a payload the way Stripe does: v1 = HMAC-SHA256(secret, `${t}.${body}`). */
export async function stripeSignature(
  body: string,
  secret: string,
  timestamp = Math.floor(Date.now() / 1000),
): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const mac = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(`${timestamp}.${body}`),
  );
  const hex = [...new Uint8Array(mac)].map((b) =>
    b.toString(16).padStart(2, "0")
  ).join("");
  return `t=${timestamp},v1=${hex}`;
}
