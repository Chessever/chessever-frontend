// collection-purchase (CONTRACT §3.2): status, intent, claim, reconcile,
// checkout, confirm. Every request is POST JSON {action, ...} from a signed-in,
// permanent account. The gateway runs with verify_jwt=false; the bearer check
// here is the auth boundary. All dependencies are injected for tests.
//
// The Mac App Store edition buys through RevenueCat like the phone, on channel
// mac_app_store with mac_col_ product ids (CONTRACT §9).

import { jsonResponse, preflight } from "../_shared/cors.ts";
import {
  authorUserId,
  type CollectionCard,
  collectionCard,
  type CollectionEnv,
  type CommerceCollection,
  GamebaseUnavailable,
  isRevenueCatChannel,
  isSalesChannel,
  isUuid,
  type OfferLookup,
  offerPrices,
  premiumIncluded,
  type PriceKind,
  priceKindFor,
  type RevenueCatChannel,
  salesOpen,
  sandboxAllowed,
  storeSandboxAllowed,
} from "../_shared/collection_commerce.ts";
import {
  bestEffortOffer,
  cardFromPurchase,
  type GrantDeps,
  grantStripeSession,
  INTENT_SKEW_MS,
  pickIntent,
  recordStorePurchase,
} from "../_shared/collection_grants.ts";
import type {
  CollectionLedger,
  PurchaseRow,
} from "../_shared/collection_ledger.ts";
import {
  channelPrice,
  isCollectionProductId,
  type LadderPrice,
  productFitsProvider,
} from "../_shared/collection_price_ladder.ts";
import {
  collectionProviderFor,
  findNonSubscription,
  RevenueCatUnavailable,
  type SubscriberClient,
} from "../_shared/revenuecat_subscriber.ts";
import type { StripeGateway } from "../_shared/stripe_client.ts";
import type { BearerUser } from "../_shared/user_from_bearer.ts";

export type PurchaseDeps = {
  ledger: CollectionLedger;
  offer: OfferLookup;
  subscriber: SubscriberClient;
  /** Lazy: phone actions never need a Stripe key. */
  stripe: () => StripeGateway;
  env: CollectionEnv;
  now: () => Date;
  authenticate: (req: Request) => Promise<BearerUser | null>;
};

export const CHECKOUT_LIFETIME_S = 35 * 60;
/** An open session is handed out again only with this much life left. */
export const CHECKOUT_REUSE_MARGIN_MS = 5 * 60 * 1000;
export const TOS_WAIVER =
  "You ask for immediate access and lose the 14-day withdrawal right.";

export type ReturnTo = "desktop" | "desktop-dev" | "web";

export function checkoutReturnUrls(
  returnTo: ReturnTo,
  slug: string,
): { success_url: string; cancel_url: string } {
  switch (returnTo) {
    case "desktop":
      return {
        success_url:
          "chessever://billing/collection-success?session_id={CHECKOUT_SESSION_ID}",
        cancel_url: "chessever://billing/collection-cancel",
      };
    case "desktop-dev":
      return {
        success_url:
          "chessever-development://billing/collection-success?session_id={CHECKOUT_SESSION_ID}",
        cancel_url: "chessever-development://billing/collection-cancel",
      };
    case "web": {
      const base = `https://app.chessever.com/collections/${
        encodeURIComponent(slug)
      }`;
      return {
        success_url:
          `${base}?purchase=success&session_id={CHECKOUT_SESSION_ID}`,
        cancel_url: `${base}?purchase=canceled`,
      };
    }
  }
}

export function buildCheckoutParams(input: {
  userId: string;
  customerId: string;
  priceId: string;
  offer: CommerceCollection;
  price: LadderPrice;
  priceKind: PriceKind;
  authorUserId: string | null;
  returnTo: ReturnTo;
  tosConsent: boolean;
  nowSeconds: number;
  /** A tester in COLLECTION_SANDBOX_USER_IDS: Checkout takes promotion codes. */
  tester?: boolean;
}): Record<string, unknown> {
  const title = input.offer.title ?? input.offer.slug;
  const metadata = {
    purchase_kind: "collection",
    supabase_user_id: input.userId,
    collection_id: input.offer.id,
    collection_slug: input.offer.slug,
    price_tier: String(input.price.tier),
    price_kind: input.priceKind,
    author_user_id: input.authorUserId ?? "",
    author_ref: input.offer.authorRef ?? "",
  };
  const params: Record<string, unknown> = {
    mode: "payment",
    customer: input.customerId,
    line_items: [{ price: input.priceId, quantity: 1 }],
    adaptive_pricing: { enabled: true },
    automatic_tax: { enabled: false },
    client_reference_id: input.userId,
    expires_at: input.nowSeconds + CHECKOUT_LIFETIME_S,
    ...checkoutReturnUrls(input.returnTo, input.offer.slug),
    metadata,
    payment_intent_data: {
      metadata,
      description: `ChessEver collection: ${title}`,
    },
    invoice_creation: { enabled: true },
    custom_text: {
      submit: { message: `${title}. Yours on phone, desktop and the web.` },
    },
    // Never discounts or promotion codes for readers: the ladder is the
    // price. Only an allowlisted tester may enter one (a 100% code tests the
    // flow without a charge; isStripeTestGrant grants it as sandbox).
    ...(input.tester ? { allow_promotion_codes: true } : {}),
  };
  if (input.tosConsent) {
    params.consent_collection = { terms_of_service: "required" };
    (params.custom_text as Record<string, unknown>)
      .terms_of_service_acceptance = { message: TOS_WAIVER };
  }
  return params;
}

/** Whether the open session [sessionId] returns to [returnTo]'s success URL. */
async function returnsTo(
  stripe: {
    retrieveCheckoutSession(
      id: string,
    ): Promise<
      { success_url: string | null; metadata: Record<string, string> } | null
    >;
  },
  sessionId: string,
  returnTo: ReturnTo,
): Promise<boolean> {
  const session = await stripe.retrieveCheckoutSession(sessionId);
  const slug = session?.metadata.collection_slug ?? "";
  return !!session && session.success_url ===
      checkoutReturnUrls(returnTo, slug).success_url;
}

class HttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    readonly extra: Record<string, unknown> = {},
  ) {
    super(code);
  }
}

const fail = (status: number, code: string, extra = {}) => {
  throw new HttpError(status, code, extra);
};

const stringField = (body: Record<string, unknown>, key: string, max = 200) => {
  const value = body[key];
  if (typeof value !== "string" || !value.trim() || value.length > max) {
    fail(400, "invalid_request", { field: key });
  }
  return (value as string).trim();
};

type Ctx = { req: Request; user: BearerUser; body: Record<string, unknown> };

export function createCollectionPurchaseHandler(deps: PurchaseDeps) {
  const grantDeps: GrantDeps = {
    ledger: deps.ledger,
    offer: deps.offer,
    env: deps.env,
    now: deps.now,
  };
  // Store purchases and credits; Stripe's test flag stays on the allowlist.
  const allowSandbox = (uid: string) => storeSandboxAllowed(deps.env, uid);

  async function requireOffer(idOrSlug: string) {
    const offer = await deps.offer(idOrSlug);
    if (!offer) fail(404, "not_found");
    return offer as CommerceCollection;
  }

  /** The 409s intent and checkout share, in contract order. */
  async function sellable(
    user: BearerUser,
    offer: CommerceCollection,
    channel: string,
  ) {
    if (await deps.ledger.owns(user.id, offer.id)) fail(409, "already_owned");
    const prices = offerPrices(offer);
    if (!prices) fail(409, "not_for_sale");
    // A Premium member already reads a premium_or_paid book: never sell it to
    // them (CONTRACT §11.1). Before sales_closed, which would hide that.
    if (
      offer.mode === "premium_or_paid" &&
      premiumIncluded(offer.mode, await deps.ledger.premiumMember(user.id))
    ) fail(409, "premium_included");
    if (!salesOpen(offer, channel, deps.env)) fail(409, "sales_closed");
    const eligible = await deps.ledger.premiumEligible(user.id);
    const kind = priceKindFor(offer.mode, eligible);
    const price = kind === "premium" ? prices!.premium! : prices!.full;
    return { kind, price };
  }

  async function status({ user, body }: Ctx) {
    const collection = stringField(body, "collection");
    const channel = body.channel;
    if (!isSalesChannel(channel)) fail(400, "invalid_channel");
    const offer = await requireOffer(collection);
    const prices = offerPrices(offer);
    const [owned, eligible, member] = await Promise.all([
      deps.ledger.owns(user.id, offer.id),
      deps.ledger.premiumEligible(user.id),
      offer.mode === "premium_or_paid"
        ? deps.ledger.premiumMember(user.id)
        : Promise.resolve(false),
    ]);
    const kind = prices ? priceKindFor(offer.mode, eligible) : null;
    // Each store sells the tier under its own id: mac_col_ on the Mac App
    // Store, col_ everywhere else.
    const inStore = (p: LadderPrice | null | undefined) =>
      p ? channelPrice(p, channel as string) : null;
    const price = inStore(
      kind === "premium" ? prices!.premium : prices?.full ?? null,
    );
    const credit = price && !owned && isRevenueCatChannel(channel)
      ? await deps.ledger.usableCredit(
        user.id,
        price.productId,
        allowSandbox(user.id),
      )
      : null;
    const pair = (p: LadderPrice | null | undefined) => {
      const sold = inStore(p);
      return sold
        ? { product_id: sold.productId, usd_cents: sold.usdCents }
        : null;
    };
    return {
      status: 200,
      body: {
        mode: offer.mode,
        owned,
        sales_open: salesOpen(offer, channel as string, deps.env),
        premium_eligible: eligible,
        // Additive (§11.1): a premium_or_paid book this Premium member reads
        // without buying. intent and checkout answer 409 premium_included.
        premium_included: premiumIncluded(offer.mode, member),
        viewer_price: kind,
        product_id: price?.productId ?? null,
        usd_cents: price?.usdCents ?? null,
        full: pair(prices?.full),
        premium: pair(prices?.premium),
        credit: credit
          ? { purchase_id: credit.id, product_id: credit.product_id }
          : null,
        collection: collectionCard(offer),
      },
    };
  }

  async function intent({ user, body }: Ctx) {
    const collection = stringField(body, "collection");
    const channel = body.channel;
    if (!isRevenueCatChannel(channel)) fail(400, "invalid_channel");
    const offer = await requireOffer(collection);
    const sold = await sellable(user, offer, channel as string);
    const kind = sold.kind;
    const price = channelPrice(sold.price, channel as string);
    const result = await deps.ledger.openIntent({
      user_id: user.id,
      collection_id: offer.id,
      collection_slug: offer.slug,
      collection_title: offer.title,
      author_user_id: authorUserId(offer, deps.env.projectRef),
      author_ref: offer.authorRef,
      product_id: price.productId,
      price_tier: price.tier,
      price_kind: kind,
      channel: channel as RevenueCatChannel,
    }, allowSandbox(user.id));
    if (result.outcome === "owned") fail(409, "already_owned");
    if (result.outcome === "credit") {
      return {
        status: 200,
        body: {
          granted: true,
          via: "credit",
          collection: collectionCard(offer),
        },
      };
    }
    return {
      status: 200,
      body: {
        intent_id: (result as { intent: { id: string } }).intent.id,
        product_id: price.productId,
      },
    };
  }

  async function claimCard(purchase: PurchaseRow | null, fallback: {
    id: string;
    slug: string;
  }): Promise<CollectionCard> {
    const offer = await bestEffortOffer(grantDeps, fallback.id);
    if (offer) return collectionCard(offer);
    return purchase
      ? cardFromPurchase(purchase, fallback)
      : { id: fallback.id, slug: fallback.slug, title: null, cover_url: null };
  }

  async function claim({ user, body }: Ctx) {
    const intentId = stringField(body, "intent_id", 64);
    const transactionId = stringField(body, "transaction_id", 256);
    if (!isUuid(intentId)) fail(400, "invalid_request", { field: "intent_id" });
    const intent = await deps.ledger.intent(intentId);
    // Another reader's intent looks exactly like a missing one.
    if (!intent || intent.user_id !== user.id) fail(404, "intent_not_found");
    const own = intent!;
    const subscriber = await deps.subscriber(user.id);
    const entry = findNonSubscription(
      subscriber,
      own.product_id,
      transactionId,
    );
    if (!entry) return { status: 202, body: { pending: true } };
    const provider = collectionProviderFor(entry.store, own.product_id);
    if (provider !== own.channel) fail(409, "store_mismatch");
    const purchasedAt = entry.purchase_date
      ? Date.parse(entry.purchase_date)
      : NaN;
    if (
      !Number.isFinite(purchasedAt) ||
      purchasedAt < Date.parse(own.created_at) - INTENT_SKEW_MS
    ) fail(409, "transaction_mismatch");

    const result = await recordStorePurchase(grantDeps, {
      userId: user.id,
      productId: own.product_id,
      provider: provider!,
      // RevenueCat's own ids, never the client's string.
      storeTransactionId: entry.store_transaction_id,
      rcTransactionId: entry.id,
      isSandbox: entry.is_sandbox,
      intent: own,
      raw: { source: "claim", entry },
    });
    const p = result.purchase;
    const fallback = { id: own.collection_id, slug: own.collection_slug };
    const granted = async (extra: Record<string, unknown> = {}) => ({
      status: 200,
      body: {
        granted: true,
        collection: await claimCard(p, fallback),
        ...extra,
      },
    });
    if (p.status === "revoked" && p.revoke_reason === "sandbox_rejected") {
      fail(403, "sandbox_rejected");
    }
    switch (result.outcome) {
      case "inserted":
      case "credit_applied":
        return granted();
      case "owned":
        // Bought twice: they own it, and the second payment waits as a credit.
        return granted({
          credit: { purchase_id: p.id, product_id: p.product_id },
        });
      case "intent_taken":
        fail(409, "intent_claimed", {
          credit: { purchase_id: p.id, product_id: p.product_id },
        });
        break;
      case "exists": {
        if (p.user_id !== user.id) fail(409, "transaction_used");
        if (["refunded", "revoked", "disputed"].includes(p.status)) {
          fail(409, "refunded");
        }
        if (p.status === "active" && p.collection_id === own.collection_id) {
          return granted();
        }
        if (await deps.ledger.owns(user.id, own.collection_id)) {
          return granted();
        }
        fail(409, "transaction_used");
        break;
      }
      case "refused":
        fail(409, "refunded");
    }
    throw new Error(`unhandled claim outcome ${result.outcome}`);
  }

  async function reconcile({ user, body }: Ctx) {
    if (!isRevenueCatChannel(body.channel)) fail(400, "invalid_channel");
    const subscriber = await deps.subscriber(user.id);
    const granted: CollectionCard[] = [];
    for (
      const [productId, entries] of Object.entries(
        subscriber?.non_subscriptions ?? {},
      )
    ) {
      if (!isCollectionProductId(productId)) continue;
      for (const entry of entries) {
        if (
          await deps.ledger.purchaseByStoreIds(
            entry.store_transaction_id,
            entry.id,
          )
        ) continue;
        const provider = collectionProviderFor(entry.store, productId);
        // col_ ids from the phone stores, mac_col_ ids from the Mac App Store.
        if (
          provider === null || provider === "stripe" ||
          !productFitsProvider(productId, provider)
        ) continue;
        const purchasedAt = entry.purchase_date
          ? Date.parse(entry.purchase_date)
          : NaN;
        const intents = await deps.ledger.unclaimedIntents(user.id, productId);
        const intent = pickIntent(
          intents,
          provider,
          Number.isFinite(purchasedAt) ? purchasedAt : null,
        );
        const result = await recordStorePurchase(grantDeps, {
          userId: user.id,
          productId,
          provider,
          storeTransactionId: entry.store_transaction_id,
          rcTransactionId: entry.id,
          isSandbox: entry.is_sandbox,
          intent,
          raw: { source: "reconcile", entry },
        });
        if (
          result.purchase.status === "active" &&
          (result.outcome === "inserted" || result.outcome === "credit_applied")
        ) {
          granted.push(
            await claimCard(result.purchase, {
              id: result.purchase.collection_id!,
              slug: result.purchase.collection_slug ?? "",
            }),
          );
        }
      }
    }
    // Only credits this channel can spend: a Mac credit never opens a phone
    // intent, nor a phone credit a Mac one.
    const credits = await deps.ledger.creditCount(
      user.id,
      allowSandbox(user.id),
      body.channel as RevenueCatChannel,
    );
    return { status: 200, body: { granted, credits } };
  }

  async function checkout({ user, body }: Ctx) {
    const collection = stringField(body, "collection");
    const returnTo = body.return_to;
    if (
      returnTo !== "desktop" && returnTo !== "desktop-dev" && returnTo !== "web"
    ) fail(400, "invalid_return_to");
    const offer = await requireOffer(collection);
    const { kind, price } = await sellable(user, offer, "stripe");
    const now = deps.now();
    const reuse = await deps.ledger.openCheckoutSession(
      user.id,
      offer.id,
      price.tier,
      new Date(now.getTime() + CHECKOUT_REUSE_MARGIN_MS),
    );
    const stripe = deps.stripe();
    // Reuse an open session only when it returns where this one would: a
    // session opened on the web sends a desktop reader to the web after
    // paying (seen in the 2026-12-02 purchase test).
    if (
      reuse && await returnsTo(stripe, reuse.session_id, returnTo as ReturnTo)
    ) {
      return {
        status: 200,
        body: { url: reuse!.url, session_id: reuse!.session_id },
      };
    }
    const priceId = await stripe.priceIdForLookupKey(price.productId);
    if (!priceId) fail(503, "price_unavailable");
    let customerId = await deps.ledger.stripeCustomerId(user.id);
    if (!customerId) {
      customerId = await stripe.createCustomer({
        email: user.email,
        userId: user.id,
      });
      await deps.ledger.saveStripeCustomer(user.id, customerId);
    }
    const nowSeconds = Math.floor(now.getTime() / 1000);
    const session = await stripe.createCheckoutSession(buildCheckoutParams({
      userId: user.id,
      customerId,
      priceId: priceId!,
      offer,
      price,
      priceKind: kind,
      authorUserId: authorUserId(offer, deps.env.projectRef),
      returnTo: returnTo as ReturnTo,
      tosConsent: deps.env.tosConsent,
      nowSeconds,
      tester: sandboxAllowed(deps.env, user.id),
    }));
    if (!session.url) {
      throw new Error("Stripe returned a session without a url");
    }
    await deps.ledger.insertCheckoutSession({
      user_id: user.id,
      collection_id: offer.id,
      collection_slug: offer.slug,
      session_id: session.id,
      url: session.url,
      price_tier: price.tier,
      price_kind: kind,
      expires_at: new Date(
        (session.expires_at ?? nowSeconds + CHECKOUT_LIFETIME_S) * 1000,
      ).toISOString(),
      status: "open",
    });
    return { status: 200, body: { url: session.url, session_id: session.id } };
  }

  async function confirm({ user, body }: Ctx) {
    const sessionId = stringField(body, "session_id", 255);
    if (!/^cs_[A-Za-z0-9_]+$/.test(sessionId)) {
      fail(400, "invalid_request", { field: "session_id" });
    }
    const stripe = deps.stripe();
    const session = await stripe.retrieveCheckoutSession(sessionId);
    if (!session || session.metadata.purchase_kind !== "collection") {
      fail(404, "not_found");
    }
    if (session!.client_reference_id !== user.id) fail(403, "not_yours");
    const grant = await grantStripeSession({ ...grantDeps, stripe }, session!);
    if (grant.state === "refused") fail(409, grant.reason ?? "refused");
    const meta = session!.metadata;
    const fallback = {
      id: meta.collection_id ?? "",
      slug: meta.collection_slug ?? "",
    };
    return {
      status: 200,
      body: {
        state: grant.state,
        collection: await claimCard(grant.purchase ?? null, fallback),
        amount_minor: session!.amount_total,
        currency: session!.currency,
      },
    };
  }

  const actions: Record<
    string,
    (ctx: Ctx) => Promise<{ status: number; body: unknown }>
  > = { status, intent, claim, reconcile, checkout, confirm };

  return async (req: Request): Promise<Response> => {
    if (req.method === "OPTIONS") return preflight(req);
    if (req.method !== "POST") {
      return jsonResponse(req, { code: "method_not_allowed" }, 405);
    }
    try {
      let user: BearerUser | null;
      try {
        user = await deps.authenticate(req);
      } catch (error) {
        console.error("auth lookup failed", error);
        return jsonResponse(req, { code: "auth_unavailable" }, 503);
      }
      if (!user) return jsonResponse(req, { code: "sign_in_required" }, 401);
      const text = await req.text();
      if (text.length > 8_192) fail(413, "invalid_request");
      let body: unknown;
      try {
        body = JSON.parse(text);
      } catch {
        fail(400, "invalid_request");
      }
      if (!body || typeof body !== "object" || Array.isArray(body)) {
        fail(400, "invalid_request");
      }
      const record = body as Record<string, unknown>;
      const action = actions[String(record.action)];
      if (!action || !Object.hasOwn(actions, String(record.action))) {
        fail(400, "unknown_action");
      }
      const result = await action({ req, user, body: record });
      return jsonResponse(req, result.body, result.status);
    } catch (error) {
      if (error instanceof HttpError) {
        return jsonResponse(
          req,
          { code: error.code, ...error.extra },
          error.status,
        );
      }
      if (error instanceof GamebaseUnavailable) {
        console.error("gamebase unavailable", error);
        return jsonResponse(req, { code: "catalog_unavailable" }, 503);
      }
      if (error instanceof RevenueCatUnavailable) {
        console.error("revenuecat unavailable", error);
        return jsonResponse(req, { code: "store_unavailable" }, 503);
      }
      console.error("collection-purchase failed", error);
      return jsonResponse(req, { code: "internal" }, 500);
    }
  };
}
