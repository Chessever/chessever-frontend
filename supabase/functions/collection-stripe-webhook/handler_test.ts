import { assertEquals } from "jsr:@std/assert@1";
import { FakeLedger } from "../_shared/collection_ledger_fake.ts";
import {
  ALICE,
  book,
  env,
  FakeCatalog,
  FakeStripe,
  NOW,
  session,
  stripeSignature,
  TESTER,
} from "../_shared/collection_test_fakes.ts";
import type { CommerceCollection } from "../_shared/collection_commerce.ts";
import { stripeClient, stripeGateway } from "../_shared/stripe_client.ts";
import { createCollectionStripeWebhookHandler } from "./handler.ts";

const SECRET = "whsec_test_only";
const PI_META = {
  purchase_kind: "collection",
  supabase_user_id: ALICE,
  collection_id: "c-najdorf",
  collection_slug: "najdorf-files",
  price_tier: "3",
  price_kind: "full",
};

function harness(
  options: {
    secret?: string;
    realSignatures?: boolean;
    book?: Partial<CommerceCollection>;
  } = {},
) {
  const ledger = new FakeLedger(() => NOW);
  ledger.users.set(ALICE, false);
  ledger.users.set(TESTER, false);
  const stripe = new FakeStripe();
  if (options.realSignatures) {
    stripe.verify = stripeGateway(stripeClient("sk_test_offline")).verifyEvent;
  }
  const handler = createCollectionStripeWebhookHandler({
    ledger,
    offer: new FakeCatalog(book(options.book)).lookup,
    stripe: () => stripe,
    env: env(),
    now: () => NOW,
    secret: "secret" in options ? options.secret : SECRET,
  });
  async function deliver(
    type: string,
    object: Record<string, unknown>,
    extra: { livemode?: boolean; signature?: string } = {},
  ) {
    const body = JSON.stringify({
      id: `evt_${Math.random().toString(36).slice(2)}`,
      object: "event",
      type,
      livemode: extra.livemode ?? true,
      data: { object },
    });
    const signature = extra.signature ??
      (options.realSignatures
        ? await stripeSignature(body, SECRET)
        : `ok:${SECRET}`);
    const res = await handler(
      new Request("https://fn.test", {
        method: "POST",
        headers: { "stripe-signature": signature },
        body,
      }),
    );
    return { status: res.status, body: await res.json() };
  }
  /** A checkout row as collection-purchase would have written it. */
  function opened(id = "cs_live_1", tier = 3, user = ALICE) {
    ledger.sessions.push({
      user_id: user,
      collection_id: "c-najdorf",
      collection_slug: "najdorf-files",
      session_id: id,
      url: `https://checkout.stripe.com/c/pay/${id}`,
      price_tier: tier,
      price_kind: "full",
      expires_at: new Date(NOW.getTime() + 35 * 60_000).toISOString(),
      status: "open",
    });
    stripe.sessions.set(id, session({ id, payment_intent: `pi_${id}` }));
    stripe.intents.set(`pi_${id}`, {
      id: `pi_${id}`,
      metadata: PI_META,
      latest_charge: {
        id: `ch_${id}`,
        amount: 2999,
        amount_refunded: 0,
        refunded: false,
        disputed: false,
        balance: { amount: 2999, fee: 117, net: 2882, currency: "usd" },
      },
    });
    return id;
  }
  const completed = (id: string, type = "checkout.session.completed") =>
    deliver(type, { id, metadata: { purchase_kind: "collection" } });
  return { ledger, stripe, deliver, opened, completed };
}

const charge = (pi: string, fields: Record<string, unknown> = {}) => ({
  id: `ch_${pi}`,
  payment_intent: pi,
  amount: 2999,
  amount_refunded: 2999,
  refunded: true,
  metadata: {},
  ...fields,
});

Deno.test("webhook: signatures are verified with the collection secret", async () => {
  const h = harness({ realSignatures: true });
  const id = h.opened();
  const bad = await h.deliver("checkout.session.completed", { id }, {
    signature: await stripeSignature("{}", SECRET),
  });
  assertEquals([bad.status, bad.body.code], [400, "invalid_signature"]);
  const other = await h.deliver("checkout.session.completed", { id }, {
    signature: "t=1,v1=00",
  });
  assertEquals(other.status, 400);
  assertEquals(h.ledger.purchases.length, 0);
  const ok = await h.completed(id);
  assertEquals([ok.status, ok.body.state], [200, "granted"]);
});

Deno.test("webhook: an unset secret answers 503", async () => {
  const h = harness({ secret: undefined });
  assertEquals((await h.completed("cs_live_1")).status, 503);
});

Deno.test("webhook: test-mode events are refused", async () => {
  const h = harness();
  const id = h.opened();
  const res = await h.deliver("checkout.session.completed", {
    id,
    metadata: { purchase_kind: "collection" },
  }, { livemode: false });
  assertEquals([res.status, res.body.code], [400, "livemode_required"]);
  assertEquals(h.ledger.calls, []);
});

Deno.test("webhook: only purchase_kind=collection is acted on", async () => {
  const h = harness();
  const res = await h.deliver("checkout.session.completed", {
    id: "cs_live_premium",
    metadata: { supabase_user_id: ALICE, interval: "lifetime" },
  });
  assertEquals(res.body, { ignored: "not_collection" });
  // A Premium subscription refund: its payment intent has no collection metadata.
  h.stripe.intents.set("pi_sub", {
    id: "pi_sub",
    metadata: { tier: "1" },
    latest_charge: null,
  });
  const refund = await h.deliver("charge.refunded", charge("pi_sub"));
  assertEquals(refund.body, { ignored: "not_collection" });
  assertEquals(h.ledger.purchases.length, 0);
  assertEquals((await h.deliver("invoice.paid", {})).body, {
    ignored: "invoice.paid",
  });
});

Deno.test("webhook: a session collection-purchase never created is refused", async () => {
  const h = harness();
  h.stripe.sessions.set("cs_live_x", session({ id: "cs_live_x" }));
  const res = await h.completed("cs_live_x");
  assertEquals(res.body, { refused: "unknown_session" });
  assertEquals(h.ledger.purchases.length, 0);
});

Deno.test("webhook: completed and async-succeeded sessions grant once", async () => {
  const h = harness();
  const id = h.opened();
  h.stripe.sessions.set(
    id,
    session({ id, payment_intent: `pi_${id}`, payment_status: "unpaid" }),
  );
  assertEquals((await h.completed(id)).body.state, "processing");
  assertEquals(h.ledger.purchases.length, 0);
  h.stripe.sessions.set(id, session({ id, payment_intent: `pi_${id}` }));
  assertEquals(
    (await h.completed(id, "checkout.session.async_payment_succeeded")).body
      .state,
    "granted",
  );
  assertEquals((await h.completed(id)).body.state, "granted");
  assertEquals(h.ledger.purchases.length, 1);
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), true);
});

Deno.test("webhook: a premium_or_paid book is granted like any sold book (§11.1)", async () => {
  const h = harness({
    book: { mode: "premium_or_paid", premiumPriceTier: null },
  });
  const id = h.opened();
  assertEquals((await h.completed(id)).body.state, "granted");
  assertEquals(h.ledger.purchases.length, 1);
  assertEquals(h.ledger.purchases[0].price_kind, "full");
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), true);
});

Deno.test("webhook: the line item must be the metadata tier's price", async () => {
  const h = harness();
  const id = h.opened();
  h.stripe.sessions.set(
    id,
    session({ id, payment_intent: `pi_${id}`, lookup_keys: ["col_0999"] }),
  );
  assertEquals((await h.completed(id)).body, { refused: "price_mismatch" });
  h.stripe.sessions.set(
    id,
    session({ id, payment_intent: `pi_${id}`, amount_total: 0 }),
  );
  assertEquals((await h.completed(id)).body, { refused: "zero_amount" });
  h.stripe.sessions.set(
    id,
    session({
      id,
      payment_intent: `pi_${id}`,
      payment_status: "no_payment_required",
    }),
  );
  assertEquals((await h.completed(id)).body, { refused: "not_paid" });
  assertEquals(h.ledger.purchases.length, 0);
});

Deno.test("webhook: a refund that beats the grant leaves a tombstone the grant cannot pass", async () => {
  const h = harness();
  const id = h.opened();
  const refund = await h.deliver(
    "charge.refunded",
    charge(`pi_${id}`, { metadata: PI_META }),
  );
  assertEquals(refund.body.outcome, "tombstone");
  const tomb = h.ledger.purchases[0];
  assertEquals(
    [tomb.status, tomb.collection_id, tomb.stripe_payment_intent_id],
    ["refunded", null, `pi_${id}`],
  );
  const grant = await h.completed(id);
  assertEquals(grant.body.state, "refunded");
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), false);
  assertEquals(h.ledger.purchases.length, 1);
});

Deno.test("webhook: a second payment for an owned book is refunded with an idempotency key", async () => {
  const h = harness();
  // The reader already owns it from the phone.
  h.ledger.purchases.push(h.ledger.purchase({
    user_id: ALICE,
    collection_id: "c-najdorf",
    provider: "app_store",
    product_id: "col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "active",
    store_transaction_id: "2000000001",
  }));
  const id = h.opened();
  assertEquals((await h.completed(id)).body.state, "granted");
  assertEquals(h.ledger.purchases[1].status, "duplicate");
  assertEquals(h.stripe.refunds, [{
    paymentIntent: `pi_${id}`,
    key: `refund:pi_${id}`,
  }]);
  // A retry asks again with the same key, so Stripe refunds once.
  await h.completed(id);
  assertEquals(h.stripe.refunds.length, 2);
  assertEquals(new Set(h.stripe.refunds.map((r) => r.key)).size, 1);
  assertEquals(h.ledger.purchases.length, 2);
  // The refund event for the duplicate changes nothing.
  const refund = await h.deliver("charge.refunded", charge(`pi_${id}`));
  assertEquals(refund.body.outcome, "unchanged");
});

Deno.test("webhook: full refunds revoke, partial refunds do not", async () => {
  const h = harness();
  const id = h.opened();
  await h.completed(id);
  const partial = await h.deliver(
    "charge.refunded",
    charge(`pi_${id}`, { refunded: false, amount_refunded: 500 }),
  );
  assertEquals(partial.body, { ignored: "partial_refund" });
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), true);
  const full = await h.deliver("charge.refunded", charge(`pi_${id}`));
  assertEquals(full.body.outcome, "changed");
  assertEquals(h.ledger.purchases[0].status, "refunded");
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), false);
  // A replayed completion never re-activates it.
  await h.completed(id);
  assertEquals(h.ledger.purchases[0].status, "refunded");
});

const dispute = (pi: string, fields: Record<string, unknown> = {}) => ({
  id: `dp_${pi}`,
  payment_intent: pi,
  charge: `ch_${pi}`,
  reason: "fraudulent",
  status: "needs_response",
  metadata: {},
  ...fields,
});

Deno.test("webhook: dispute suspends, won restores", async () => {
  const h = harness();
  const id = h.opened();
  await h.completed(id);
  await h.deliver("charge.dispute.created", dispute(`pi_${id}`));
  assertEquals(h.ledger.purchases[0].status, "disputed");
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), false);
  await h.deliver(
    "charge.dispute.closed",
    dispute(`pi_${id}`, { status: "won" }),
  );
  assertEquals(h.ledger.purchases[0].status, "active");
  assertEquals(h.stripe.refunds.length, 0);
  // Stripe may also say no_payment_required for the same session.
  const other = h.opened("cs_live_test2", 3, TESTER);
  h.stripe.sessions.set(other, {
    ...freeSession(other, TESTER),
    payment_status: "no_payment_required",
  });
  assertEquals((await h.completed(other)).body.state, "granted");
});

Deno.test("webhook: dispute lost (or warning_closed) revokes", async () => {
  for (const status of ["lost", "warning_closed"]) {
    const h = harness();
    const id = h.opened();
    await h.completed(id);
    await h.deliver("charge.dispute.created", dispute(`pi_${id}`));
    await h.deliver("charge.dispute.closed", dispute(`pi_${id}`, { status }));
    assertEquals(
      [h.ledger.purchases[0].status, h.ledger.purchases[0].revoke_reason],
      ["revoked", `dispute_${status}`],
    );
  }
});

Deno.test("webhook: won after a re-buy becomes a duplicate and is refunded", async () => {
  const h = harness();
  const first = h.opened("cs_live_1");
  await h.completed(first);
  await h.deliver("charge.dispute.created", dispute(`pi_${first}`));
  const second = h.opened("cs_live_2");
  assertEquals((await h.completed(second)).body.state, "granted");
  await h.deliver(
    "charge.dispute.closed",
    dispute(`pi_${first}`, { status: "won" }),
  );
  assertEquals(h.ledger.purchases.map((p) => p.status), [
    "duplicate",
    "active",
  ]);
  assertEquals(h.stripe.refunds, [{
    paymentIntent: `pi_${first}`,
    key: `refund:pi_${first}`,
  }]);
});

Deno.test("webhook: a dispute before the grant blocks it until won", async () => {
  const h = harness();
  const id = h.opened();
  const created = await h.deliver(
    "charge.dispute.created",
    dispute(`pi_${id}`),
  );
  assertEquals(created.body.outcome, "tombstone");
  assertEquals((await h.completed(id)).body.state, "refunded");
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), false);
  await h.deliver(
    "charge.dispute.closed",
    dispute(`pi_${id}`, { status: "won" }),
  );
  assertEquals((await h.completed(id)).body.state, "granted");
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), true);
});

Deno.test("webhook: a ledger failure answers 500 so Stripe retries", async () => {
  const h = harness();
  const id = h.opened();
  h.ledger.recordPurchase = () => Promise.reject(new Error("db down"));
  const res = await h.completed(id);
  assertEquals(res.status, 500);
});

Deno.test("webhook: a dispute lost before the grant keeps blocking it", async () => {
  const h = harness();
  const id = h.opened();
  await h.deliver("charge.dispute.created", dispute(`pi_${id}`));
  await h.deliver(
    "charge.dispute.closed",
    dispute(`pi_${id}`, { status: "lost" }),
  );
  assertEquals((await h.completed(id)).body.state, "refunded");
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), false);
});

/** A tester's $0 session: what Checkout sends after a 100% promotion code. */
const freeSession = (id: string, user: string) =>
  session({
    id,
    client_reference_id: user,
    payment_intent: null,
    payment_status: "paid",
    amount_total: 0,
    amount_discount: 2999,
    metadata: { ...session().metadata, supabase_user_id: user },
  });

Deno.test("webhook: an allowlisted tester's 100% promotion code grants a sandbox purchase", async () => {
  const h = harness();
  const id = h.opened("cs_live_test", 3, TESTER);
  h.stripe.sessions.set(id, freeSession(id, TESTER));
  assertEquals((await h.completed(id)).body.state, "granted");
  assertEquals(h.ledger.purchases.length, 1);
  const row = h.ledger.purchases[0];
  assertEquals(
    [row.status, row.provider, row.is_sandbox, row.stripe_payment_intent_id],
    ["active", "stripe", true, null],
  );
  assertEquals(
    row.expires_at,
    new Date(NOW.getTime() + 7 * 24 * 60 * 60 * 1000).toISOString(),
  );
  assertEquals(await h.ledger.owns(TESTER, "c-najdorf"), true);
  // A repeat delivery answers from the ledger and refunds nothing.
  assertEquals((await h.completed(id)).body.state, "granted");
  assertEquals(h.ledger.purchases.length, 1);
  assertEquals(h.stripe.refunds.length, 0);
});

Deno.test("webhook: a $0 session is refused for every reader not on the tester list", async () => {
  const h = harness();
  const id = h.opened();
  h.stripe.sessions.set(id, freeSession(id, ALICE));
  assertEquals((await h.completed(id)).body, { refused: "zero_amount" });
  // A tester's $0 session with no discount (a $0 price) is refused too.
  const other = h.opened("cs_live_nodiscount", 3, TESTER);
  h.stripe.sessions.set(other, {
    ...freeSession(other, TESTER),
    amount_discount: 0,
  });
  assertEquals((await h.completed(other)).body, { refused: "zero_amount" });
  assertEquals(h.ledger.purchases.length, 0);
});
