// Gift subscriptions: buy a year of ChessEver Premium for someone else.
//
// Routes (verify_jwt = false; each route authenticates its own caller):
//   POST /gift/checkout  public. Creates the gift row and a Stripe Checkout
//                        Session (mode: payment). Called by chessever.com's
//                        /api/gift/checkout, which sets the price tier from
//                        the buyer's country, as /premium does for plans.
//   GET  /gift/status?session_id=cs_...  the buyer's success page. Fulfils the
//                        gift if the webhook has not yet (gift_fulfil is
//                        idempotent), then returns what the page shows.
//   GET  /gift/card?t=<token> | ?code=XXXX-XXXX-XXXX  the recipient's page.
//   POST /gift/claim     Bearer JWT. { token } -> gift_claim().
//   POST /gift/email-sign-in  { token, email_token }: only the recipient's
//                        email holds email_token, so it signs them in as the
//                        gift's address (account created if new) and returns a
//                        one-time token_hash for supabase.auth.verifyOtp.
//   POST /gift/webhook   Stripe, signed with GIFT_STRIPE_WEBHOOK_SECRET (a
//                        separate endpoint from stripe-webhook, which ignores
//                        gift sessions: they are not Lifetime and have no
//                        subscription).
//
// Pricing: the line item is the annual Premium price of the buyer's tier
// (lookup key web_tier{n}_annual), charged once. There is no promotion-code
// box, deliberately: Checkout's box accepts any active code on the account,
// including 100% ones, which would make free gifts. The campaign code named
// first active code of GIFT_PROMOTION_CODES (default CYBER, then NEWYEAR) is
// applied automatically and nothing else is ever applied.

import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import Stripe from "npm:stripe@17.5.0";
import {
  annualLookupKey,
  corsHeaders,
  jsonResponse,
  stripeClient,
  supabaseAdmin,
  userFromBearer,
} from "./runtime.ts";
import {
  buyerEmail,
  claimUrl,
  GIFT_MONTHS,
  type GiftForEmail,
  makeClaimToken,
  makeGiftCode,
  normalizeGiftCode,
  recipientEmail,
  SITE,
  validateGiftInput,
} from "./lib.ts";

type GiftRow = {
  id: string;
  code: string;
  claim_token: string;
  email_token: string | null;
  status: "pending_payment" | "paid" | "claimed" | "refunded" | "expired";
  tier: number;
  buyer_name: string;
  buyer_email: string | null;
  recipient_name: string;
  recipient_email: string;
  message: string;
  deliver_at: string;
  deliver_timezone: string | null;
  stripe_session_id: string | null;
  amount_cents: number | null;
  currency: string | null;
  starts_at: string | null;
  ends_at: string | null;
};

/**
 * Campaign codes to apply automatically, first active one wins: chessever.com
 * advertises whichever campaign is running (CYBER until Dec 6, 11:59 p.m.
 * Central, then NEWYEAR), and a gift is charged what the page says.
 */
const PROMOTION_CODES = (Deno.env.get("GIFT_PROMOTION_CODES") ?? Deno.env.get("GIFT_PROMOTION_CODE") ?? "CYBER,NEWYEAR")
  .split(",").map((code) => code.trim()).filter(Boolean);

function route(req: Request): string {
  const path = new URL(req.url).pathname;
  const index = path.indexOf("/gift");
  return index === -1 ? "" : path.slice(index + "/gift".length).replace(/\/+$/, "") || "/";
}

function forEmail(row: GiftRow): GiftForEmail {
  return {
    code: row.code,
    claim_token: row.claim_token,
    email_token: row.email_token,
    buyer_name: row.buyer_name,
    recipient_name: row.recipient_name,
    message: row.message,
    deliver_at: new Date(row.deliver_at),
    deliver_timezone: row.deliver_timezone,
  };
}

/** The first campaign promotion code that is active right now. */
async function activePromotion(stripe: Stripe): Promise<string | null> {
  for (const code of PROMOTION_CODES) {
    try {
      const found = await stripe.promotionCodes.list({ code, active: true, limit: 1 });
      const promo = found.data[0];
      if (!promo) continue;
      if (promo.expires_at && promo.expires_at * 1000 <= Date.now()) continue;
      return promo.id;
    } catch (e) {
      console.error(`gift: promotion lookup failed for ${code}`, e);
    }
  }
  return null;
}

async function checkout(req: Request): Promise<Response> {
  const body = await req.json().catch(() => null) as Record<string, unknown> | null;
  if (!body) return jsonResponse({ error: "invalid_json" }, { status: 400, req });
  const parsed = validateGiftInput(body);
  if (!parsed.ok) {
    return jsonResponse({ error: parsed.error, field: parsed.field }, { status: 400, req });
  }
  const input = parsed.value;
  const buyer = await userFromBearer(req).catch(() => null);

  const stripe = stripeClient();
  const admin = supabaseAdmin();

  const lookupKey = annualLookupKey(input.tier);
  const prices = await stripe.prices.list({ lookup_keys: [lookupKey], active: true, limit: 1 });
  const annual = prices.data[0];
  if (!annual || annual.unit_amount === null) {
    console.error(`gift: no active price for ${lookupKey}`);
    return jsonResponse({ error: "price_not_found" }, { status: 500, req });
  }
  const product = typeof annual.product === "string" ? annual.product : annual.product.id;

  const code = makeGiftCode();
  const token = makeClaimToken();
  const { data: row, error } = await admin.from("gift_subscriptions").insert({
    code,
    claim_token: token,
    email_token: makeClaimToken(),
    tier: input.tier,
    months: GIFT_MONTHS,
    buyer_name: input.buyer_name,
    buyer_email: input.buyer_email ?? buyer?.email?.toLowerCase() ?? null,
    buyer_user_id: buyer?.id ?? null,
    recipient_name: input.recipient_name,
    recipient_email: input.recipient_email,
    message: input.message,
    deliver_at: input.deliver_at.toISOString(),
    deliver_timezone: input.deliver_timezone,
    currency: annual.currency,
  }).select("id").single();
  if (error || !row) {
    console.error("gift: insert failed", error);
    return jsonResponse({ error: "gift_create_failed" }, { status: 500, req });
  }

  const promotion = await activePromotion(stripe);
  const metadata = { kind: "gift", gift_id: row.id as string, tier: String(input.tier) };
  const buyerEmailForStripe = input.buyer_email ?? buyer?.email ?? undefined;

  const session = await stripe.checkout.sessions.create({
    mode: "payment",
    line_items: [{
      quantity: 1,
      price_data: {
        currency: annual.currency,
        product,
        unit_amount: annual.unit_amount,
      },
    }],
    ...(promotion ? { discounts: [{ promotion_code: promotion }] } : {}),
    customer_email: buyerEmailForStripe,
    invoice_creation: {
      enabled: true,
      invoice_data: {
        description: `A year of ChessEver Premium for ${input.recipient_name}, a gift from ${input.buyer_name}.`,
        metadata,
      },
    },
    payment_intent_data: {
      description: "ChessEver Premium gift (1 year)",
      metadata,
    },
    custom_text: {
      submit: {
        message: `A year of ChessEver Premium for ${input.recipient_name}. It never renews.`,
      },
    },
    metadata,
    success_url: `${SITE}/gift/sent?session_id={CHECKOUT_SESSION_ID}`,
    cancel_url: `${SITE}/gift?canceled=1`,
  });

  await admin.from("gift_subscriptions").update({ stripe_session_id: session.id }).eq("id", row.id);

  return jsonResponse({ url: session.url, id: session.id }, { req });
}

/** Mark a Checkout Session's gift paid and queue its emails. Idempotent. */
async function fulfil(stripe: Stripe, sessionId: string): Promise<GiftRow | null> {
  const admin = supabaseAdmin();
  const session = await stripe.checkout.sessions.retrieve(sessionId);
  if (session.metadata?.kind !== "gift" || !session.metadata.gift_id) return null;
  if (session.payment_status !== "paid" && session.payment_status !== "no_payment_required") {
    return null;
  }
  const { data: row } = await admin.from("gift_subscriptions").select("*")
    .eq("id", session.metadata.gift_id).single<GiftRow>();
  if (!row) {
    console.error(`gift: paid session ${session.id} names a gift that does not exist`);
    return null;
  }
  const gift = forEmail(row);
  const toRecipient = recipientEmail(gift);
  const toBuyer = buyerEmail(gift);
  const paymentIntent = typeof session.payment_intent === "string"
    ? session.payment_intent
    : session.payment_intent?.id ?? null;
  const { error } = await admin.rpc("gift_fulfil", {
    p_gift: row.id,
    p_session: session.id,
    p_payment_intent: paymentIntent,
    p_amount: session.amount_total,
    p_currency: session.currency,
    p_buyer_email: session.customer_details?.email ?? null,
    p_recipient_subject: toRecipient.subject,
    p_recipient_html: toRecipient.html,
    p_recipient_text: toRecipient.text,
    p_buyer_subject: toBuyer.subject,
    p_buyer_html: toBuyer.html,
    p_buyer_text: toBuyer.text,
  });
  if (error) {
    console.error(`gift: fulfil failed for ${session.id}`, error);
    throw new Error(error.message);
  }
  const { data: fresh } = await admin.from("gift_subscriptions").select("*").eq("id", row.id)
    .single<GiftRow>();
  return fresh ?? row;
}

async function status(req: Request): Promise<Response> {
  const sessionId = new URL(req.url).searchParams.get("session_id") ?? "";
  if (!/^cs_(live|test)_[A-Za-z0-9]+$/.test(sessionId)) {
    return jsonResponse({ error: "invalid_session" }, { status: 400, req });
  }
  const admin = supabaseAdmin();
  let { data: row } = await admin.from("gift_subscriptions").select("*")
    .eq("stripe_session_id", sessionId).maybeSingle<GiftRow>();
  if (!row) return jsonResponse({ error: "gift_not_found" }, { status: 404, req });
  if (row.status === "pending_payment") {
    // The webhook may not have arrived yet: settle it from Stripe directly.
    row = (await fulfil(stripeClient(), sessionId)) ?? row;
  }
  const paid = row.status === "paid" || row.status === "claimed";
  return jsonResponse({
    status: row.status,
    buyer_name: row.buyer_name,
    recipient_name: row.recipient_name,
    recipient_email: row.recipient_email,
    message: row.message,
    deliver_at: row.deliver_at,
    deliver_timezone: row.deliver_timezone,
    amount_cents: row.amount_cents,
    currency: row.currency,
    // The code and link are the gift itself: only once it is paid for.
    code: paid ? row.code : null,
    claim_url: paid ? claimUrl(row.claim_token) : null,
  }, { req, headers: { "Cache-Control": "no-store" } });
}

async function card(req: Request): Promise<Response> {
  const params = new URL(req.url).searchParams;
  const admin = supabaseAdmin();
  const token = params.get("t");
  const code = normalizeGiftCode(params.get("code"));
  let query = admin.from("gift_subscriptions").select("*");
  if (token && token.length >= 32 && token.length <= 64) query = query.eq("claim_token", token);
  else if (code) query = query.eq("code", code);
  else return jsonResponse({ error: "invalid_gift" }, { status: 400, req });
  const { data: row } = await query.maybeSingle<GiftRow>();
  if (!row || row.status === "pending_payment" || row.status === "expired") {
    return jsonResponse({ error: "gift_not_found" }, { status: 404, req });
  }
  return jsonResponse({
    status: row.status,
    buyer_name: row.buyer_name,
    recipient_name: row.recipient_name,
    // Pre-fills "Email me a sign-in link". The token holder is the gift's
    // audience, and the buyer typed this address in the first place.
    recipient_email: row.recipient_email,
    message: row.message,
    // The page shows the same front as the email: it follows this day.
    deliver_at: row.deliver_at,
    deliver_timezone: row.deliver_timezone,
    starts_at: row.starts_at,
    ends_at: row.ends_at,
    // A code lookup hands back the token, so the page can claim with it.
    token: row.claim_token,
  }, { req, headers: { "Cache-Control": "no-store" } });
}

const CLAIM_ERRORS: Record<string, number> = {
  gift_not_found: 404,
  gift_not_paid: 409,
  gift_already_claimed: 409,
  gift_refunded: 410,
  already_lifetime: 409,
};

async function claim(req: Request): Promise<Response> {
  const user = await userFromBearer(req);
  if (!user) return jsonResponse({ error: "unauthenticated" }, { status: 401, req });
  const body = await req.json().catch(() => null) as { token?: unknown } | null;
  const token = typeof body?.token === "string" ? body.token : "";
  if (token.length < 32 || token.length > 64) {
    return jsonResponse({ error: "invalid_gift" }, { status: 400, req });
  }
  const { data, error } = await supabaseAdmin().rpc("gift_claim", { p_token: token, p_user: user.id });
  if (error) {
    const code = Object.keys(CLAIM_ERRORS).find((key) => error.message.includes(key));
    if (code) return jsonResponse({ error: code }, { status: CLAIM_ERRORS[code], req });
    console.error("gift: claim failed", error);
    return jsonResponse({ error: "claim_failed" }, { status: 500, req });
  }
  return jsonResponse(data, { req });
}

/**
 * One click from the gift email: the holder of email_token controls
 * recipient_email, so mint a one-time sign-in for that address. Nothing is
 * emailed; the page exchanges the token_hash with supabase.auth.verifyOtp.
 */
async function emailSignIn(req: Request): Promise<Response> {
  const body = await req.json().catch(() => null) as { token?: unknown; email_token?: unknown } | null;
  const token = typeof body?.token === "string" ? body.token : "";
  const emailToken = typeof body?.email_token === "string" ? body.email_token : "";
  if (token.length < 32 || token.length > 64 || emailToken.length < 32 || emailToken.length > 64) {
    return jsonResponse({ error: "invalid_gift" }, { status: 400, req });
  }
  const admin = supabaseAdmin();
  const { data: row } = await admin.from("gift_subscriptions").select("*")
    .eq("claim_token", token).eq("email_token", emailToken).maybeSingle<GiftRow>();
  if (!row) return jsonResponse({ error: "gift_not_found" }, { status: 404, req });
  if (row.status !== "paid") {
    return jsonResponse({ error: row.status === "claimed" ? "gift_already_claimed" : "gift_not_paid" }, {
      status: 409,
      req,
    });
  }
  // A new address gets a confirmed account (it has just proved its inbox);
  // an existing one is simply signed in.
  const created = await admin.auth.admin.createUser({ email: row.recipient_email, email_confirm: true });
  if (created.error && !/already|registered|exists/i.test(created.error.message)) {
    console.error("gift: createUser failed", created.error);
    return jsonResponse({ error: "sign_in_failed" }, { status: 500, req });
  }
  const link = await admin.auth.admin.generateLink({ type: "magiclink", email: row.recipient_email });
  const hash = link.data?.properties?.hashed_token;
  if (link.error || !hash) {
    console.error("gift: generateLink failed", link.error);
    return jsonResponse({ error: "sign_in_failed" }, { status: 500, req });
  }
  return jsonResponse({
    token_hash: hash,
    type: "magiclink",
    email: row.recipient_email,
    new_account: !created.error,
  }, { req, headers: { "Cache-Control": "no-store" } });
}

async function giftForPaymentIntent(paymentIntent: string | null): Promise<string | null> {
  if (!paymentIntent) return null;
  const { data } = await supabaseAdmin().from("gift_subscriptions").select("id")
    .eq("stripe_payment_intent", paymentIntent).maybeSingle<{ id: string }>();
  return data?.id ?? null;
}

async function webhook(req: Request): Promise<Response> {
  const secret = Deno.env.get("GIFT_STRIPE_WEBHOOK_SECRET");
  const signature = req.headers.get("stripe-signature");
  if (!secret || !signature) return new Response("missing_signature", { status: 400 });
  const stripe = stripeClient();
  const raw = await req.text();
  let event: Stripe.Event;
  try {
    event = await stripe.webhooks.constructEventAsync(raw, signature, secret);
  } catch {
    return new Response("bad_signature", { status: 400 });
  }
  if (!event.livemode && !Deno.env.get("GIFT_ALLOW_TEST_EVENTS")) {
    return new Response("ignored_test_event", { status: 200 });
  }

  try {
    switch (event.type) {
      case "checkout.session.completed":
      case "checkout.session.async_payment_succeeded": {
        const session = event.data.object as Stripe.Checkout.Session;
        if (session.metadata?.kind === "gift") await fulfil(stripe, session.id);
        break;
      }
      case "checkout.session.expired": {
        const session = event.data.object as Stripe.Checkout.Session;
        if (session.metadata?.kind === "gift" && session.metadata.gift_id) {
          await supabaseAdmin().from("gift_subscriptions").update({ status: "expired" })
            .eq("id", session.metadata.gift_id).eq("status", "pending_payment");
        }
        break;
      }
      case "charge.refunded": {
        const charge = event.data.object as Stripe.Charge;
        // Only a full refund takes the gift back; a partial one is a goodwill credit.
        if (!charge.refunded) break;
        const pi = typeof charge.payment_intent === "string" ? charge.payment_intent : charge.payment_intent?.id ?? null;
        const giftId = await giftForPaymentIntent(pi);
        if (giftId) await supabaseAdmin().rpc("gift_reverse", { p_gift: giftId, p_reason: "refunded" });
        break;
      }
      case "charge.dispute.created": {
        const dispute = event.data.object as Stripe.Dispute;
        const pi = typeof dispute.payment_intent === "string" ? dispute.payment_intent : dispute.payment_intent?.id ?? null;
        const giftId = await giftForPaymentIntent(pi);
        if (giftId) await supabaseAdmin().rpc("gift_reverse", { p_gift: giftId, p_reason: "disputed" });
        break;
      }
      default:
        break;
    }
  } catch (e) {
    console.error("gift: webhook handler error", event.type, e);
    return new Response("handler_error", { status: 500 });
  }
  return new Response("ok", { status: 200 });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders(req) });
  const path = route(req);
  try {
    if (path === "/checkout" && req.method === "POST") return await checkout(req);
    if (path === "/status" && req.method === "GET") return await status(req);
    if (path === "/card" && req.method === "GET") return await card(req);
    if (path === "/claim" && req.method === "POST") return await claim(req);
    if (path === "/email-sign-in" && req.method === "POST") return await emailSignIn(req);
    if (path === "/webhook" && req.method === "POST") return await webhook(req);
    return jsonResponse({ error: "not_found" }, { status: 404, req });
  } catch (e) {
    console.error("gift: unhandled", path, e);
    return jsonResponse({ error: "internal" }, { status: 500, req });
  }
});
