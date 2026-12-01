import { assertEquals } from "jsr:@std/assert@1";
import { FakeLedger } from "../_shared/collection_ledger_fake.ts";
import {
  ALICE,
  book,
  env,
  FakeCatalog,
  NOW,
  TESTER,
} from "../_shared/collection_test_fakes.ts";
import {
  handleCollectionEvent,
  isCollectionEvent,
} from "./collection-purchases.ts";

function harness() {
  const ledger = new FakeLedger(() => NOW);
  ledger.users.set(ALICE, false);
  ledger.users.set(TESTER, false);
  const deps = {
    ledger,
    offer: new FakeCatalog(book()).lookup,
    env: env(),
    now: () => NOW,
  };
  const intent = (collection = "c-najdorf", createdAt = NOW, uid = ALICE) =>
    ledger.newIntent(
      {
        user_id: uid,
        collection_id: collection,
        collection_slug: collection,
        collection_title: null,
        author_user_id: null,
        author_ref: null,
        product_id: "col_2999",
        price_tier: 3,
        price_kind: "full",
        channel: "app_store",
      },
      "pending",
      null,
      createdAt.toISOString(),
    );
  const deliver = (fields: Record<string, unknown> = {}) =>
    handleCollectionEvent({
      id: "evt-1",
      type: "NON_RENEWING_PURCHASE",
      app_user_id: ALICE,
      product_id: "col_2999",
      store: "APP_STORE",
      environment: "PRODUCTION",
      transaction_id: "2000000001",
      purchased_at_ms: NOW.getTime(),
      price: 29.99,
      price_in_purchased_currency: 27.99,
      currency: "EUR",
      commission_percentage: 0.15,
      tax_percentage: 0.2,
      ...fields,
    }, deps);
  return { ledger, intent, deliver };
}

Deno.test("revenuecat branch: only ladder products are collection events", () => {
  assertEquals(isCollectionEvent({ product_id: "col_2999" }), true);
  assertEquals(isCollectionEvent({ product_id: "chessever_monthly" }), false);
  assertEquals(isCollectionEvent({ product_id: "prod_Stripe123" }), false);
  assertEquals(isCollectionEvent({}), false);
});

Deno.test("revenuecat branch: exactly one unclaimed intent is claimed", async () => {
  const h = harness();
  const intent = h.intent();
  const res = await h.deliver();
  assertEquals(res.status, 200);
  const row = h.ledger.purchases[0];
  assertEquals([row.status, row.collection_id, row.intent_id], [
    "active",
    "c-najdorf",
    intent.id,
  ]);
  assertEquals((await h.ledger.intent(intent.id))?.status, "claimed");
  assertEquals(row.collection_title, "The Najdorf Files");
  assertEquals(
    [
      row.paid_amount_minor,
      row.paid_currency,
      row.paid_usd_cents,
      row.store_commission_pct,
      row.tax_pct,
      row.net_usd_cents,
    ],
    [2799, "EUR", 2999, 0.15, 0.2, 2039],
  );
  assertEquals(row.rc_event_id, "evt-1");
});

Deno.test("revenuecat branch: two intents, or none, keep the money as a credit", async () => {
  const h = harness();
  h.intent("c-najdorf");
  h.intent("c-dragon");
  await h.deliver();
  assertEquals(h.ledger.purchases[0].status, "credit");
  assertEquals(h.ledger.purchases[0].collection_id, null);
  assertEquals(h.ledger.intents.every((i) => i.status === "pending"), true);

  const none = harness();
  await none.deliver();
  assertEquals(none.ledger.purchases[0].status, "credit");
});

Deno.test("revenuecat branch: an intent opened after the purchase is not a candidate", async () => {
  const h = harness();
  h.intent("c-najdorf", new Date(NOW.getTime() + 6 * 60_000));
  await h.deliver();
  assertEquals(h.ledger.purchases[0].status, "credit");
});

Deno.test("revenuecat branch: a known transaction only gains its amounts", async () => {
  const h = harness();
  h.ledger.purchases.push(h.ledger.purchase({
    user_id: ALICE,
    collection_id: "c-najdorf",
    provider: "app_store",
    product_id: "col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "active",
    store_transaction_id: "2000000001",
    rc_transaction_id: "rc_1",
  }));
  const res = await h.deliver();
  assertEquals(res.body.message, "Collection purchase amounts recorded");
  assertEquals(h.ledger.purchases.length, 1);
  assertEquals(h.ledger.purchases[0].paid_usd_cents, 2999);
  assertEquals(h.ledger.calls, ["fillStoreMoney"]);
  // The analytics row is still produced once, keyed by the event.
  assertEquals(res.analyticsEvent?.event_key, "revenuecat:evt-1");
});

Deno.test("revenuecat branch: refunds revoke, and a refund with no row leaves a tombstone", async () => {
  const h = harness();
  h.intent();
  await h.deliver();
  const refund = await h.deliver({
    type: "CANCELLATION",
    cancel_reason: "CUSTOMER_SUPPORT",
    id: "evt-2",
  });
  assertEquals(refund.body.outcome, "refunded");
  assertEquals(h.ledger.purchases[0].status, "refunded");
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), false);
  assertEquals(refund.analyticsEvent?.event_name, "refund");
  assertEquals(refund.analyticsEvent?.amount, -27.99);

  const early = harness();
  const tomb = await early.deliver({
    type: "CANCELLATION",
    cancel_reason: "REFUND",
    transaction_id: "2000000009",
  });
  assertEquals(tomb.body.outcome, "tombstone");
  // The purchase event arriving afterwards cannot open anything.
  early.intent();
  await early.deliver({ transaction_id: "2000000009" });
  assertEquals(early.ledger.purchases.map((p) => p.status), ["refunded"]);
  assertEquals(await early.ledger.owns(ALICE, "c-najdorf"), false);
});

Deno.test("revenuecat branch: other cancellations and event types are ignored", async () => {
  const h = harness();
  for (
    const fields of [
      { type: "CANCELLATION", cancel_reason: "UNSUBSCRIBE" },
      { type: "INITIAL_PURCHASE" },
      { type: "TRANSFER" },
      { type: "EXPIRATION" },
    ]
  ) {
    const res = await h.deliver(fields);
    assertEquals(res.body.message, "Collection event ignored");
    assertEquals(res.analyticsEvent, null);
  }
  assertEquals(h.ledger.calls, []);
});

Deno.test("revenuecat branch: app_user_id only, and only a permanent account", async () => {
  const h = harness();
  h.ledger.users.set("dddddddd-dddd-4ddd-8ddd-dddddddddddd", true); // anonymous
  for (
    const fields of [
      // RevenueCat's anonymous id, with the real account only in aliases.
      {
        app_user_id: "$RCAnonymousID:abc",
        original_app_user_id: ALICE,
        aliases: [ALICE],
      },
      { app_user_id: "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee" }, // no such user
      { app_user_id: "dddddddd-dddd-4ddd-8ddd-dddddddddddd" }, // anonymous
      { transferred_to: [ALICE], app_user_id: null },
    ]
  ) {
    const res = await h.deliver(fields);
    assertEquals(res.status, 200);
    assertEquals(res.analyticsEvent, null, JSON.stringify(fields));
  }
  assertEquals(h.ledger.purchases.length, 0);
});

Deno.test("revenuecat branch: sandbox purchases follow the allowlist", async () => {
  const h = harness();
  h.intent();
  await h.deliver({ environment: "SANDBOX" });
  const row = h.ledger.purchases[0];
  assertEquals([row.status, row.revoke_reason, row.is_sandbox], [
    "revoked",
    "sandbox_rejected",
    true,
  ]);
  assertEquals(h.ledger.intents[0].status, "pending");

  const t = harness();
  t.intent("c-najdorf", NOW, TESTER);
  const res = await t.deliver({ environment: "SANDBOX", app_user_id: TESTER });
  assertEquals(res.analyticsEvent?.is_sandbox, true);
  const granted = t.ledger.purchases[0];
  assertEquals(granted.status, "active");
  assertEquals(
    granted.expires_at,
    new Date(NOW.getTime() + 7 * 86_400_000).toISOString(),
  );
});

Deno.test("revenuecat branch: the analytics row matches the subscription path's shape", async () => {
  const h = harness();
  const res = await h.deliver({
    subscriber_attributes: { $appsflyerId: { value: "af-1" } },
  });
  assertEquals(res.analyticsEvent, {
    event_key: "revenuecat:evt-1",
    channel: "mobile",
    provider: "revenuecat",
    user_id: ALICE,
    appsflyer_id: "af-1",
    app_id: "id6752567269",
    event_name: "purchase",
    transaction_id: "2000000001",
    amount: 27.99,
    currency: "EUR",
    occurred_at: NOW.toISOString(),
    is_sandbox: false,
  });
});

// ---- Mac App Store (CONTRACT §9) -------------------------------------------

function macIntent(h: ReturnType<typeof harness>, collection = "c-najdorf") {
  return h.ledger.newIntent(
    {
      user_id: ALICE,
      collection_id: collection,
      collection_slug: collection,
      collection_title: null,
      author_user_id: null,
      author_ref: null,
      product_id: "mac_col_2999",
      price_tier: 3,
      price_kind: "full",
      channel: "mac_app_store",
    },
    "pending",
    null,
    NOW.toISOString(),
  );
}

Deno.test("revenuecat branch: mac_ ladder products are collection events", () => {
  assertEquals(isCollectionEvent({ product_id: "mac_col_2999" }), true);
  assertEquals(isCollectionEvent({ product_id: "mac_col_39999" }), true);
  assertEquals(isCollectionEvent({ product_id: "mac_col_2998" }), false);
  assertEquals(isCollectionEvent({ product_id: "mac_premium_monthly" }), false);
});

Deno.test("revenuecat branch: a MAC_APP_STORE purchase claims the Mac intent", async () => {
  const h = harness();
  h.intent(); // a phone intent at the same price is not a candidate
  const mac = macIntent(h);
  const res = await h.deliver({
    product_id: "mac_col_2999",
    store: "MAC_APP_STORE",
    transaction_id: "mas-200",
  });
  assertEquals(res.status, 200);
  assertEquals(res.body.outcome, "inserted");
  const row = h.ledger.purchases[0];
  assertEquals(
    [
      row.status,
      row.provider,
      row.product_id,
      row.price_tier,
      row.list_usd_cents,
      row.collection_id,
      row.intent_id,
      row.store_transaction_id,
    ],
    [
      "active",
      "mac_app_store",
      "mac_col_2999",
      3,
      2999,
      "c-najdorf",
      mac.id,
      "mas-200",
    ],
  );
  assertEquals(row.paid_usd_cents, 2999);
  assertEquals(res.analyticsEvent?.event_name, "purchase");
});

Deno.test("revenuecat branch: a Mac purchase with no Mac intent is a Mac credit", async () => {
  const h = harness();
  h.intent(); // phone intent only
  await h.deliver({
    product_id: "mac_col_2999",
    store: "MAC_APP_STORE",
    transaction_id: "mas-201",
  });
  const row = h.ledger.purchases[0];
  assertEquals([row.status, row.provider, row.product_id], [
    "credit",
    "mac_app_store",
    "mac_col_2999",
  ]);
  assertEquals(h.ledger.intents[0].status, "pending");
});

Deno.test("revenuecat branch: a mac_ product labelled APP_STORE is the Mac App Store's", async () => {
  // RevenueCat keeps the Mac edition as an App Store app.
  const h = harness();
  macIntent(h);
  const res = await h.deliver({
    product_id: "mac_col_2999",
    store: "APP_STORE",
    transaction_id: "mas-label-1",
  });
  assertEquals(res.status, 200);
  assertEquals(h.ledger.purchases.length, 1);
  assertEquals(h.ledger.purchases[0].provider, "mac_app_store");
});

Deno.test("revenuecat branch: a mac_ product from Play is skipped", async () => {
  for (const store of ["PLAY_STORE"]) {
    const h = harness();
    macIntent(h);
    const res = await h.deliver({
      product_id: "mac_col_2999",
      store,
      transaction_id: `wrong-${store}`,
    });
    assertEquals(res.status, 200);
    assertEquals(res.body.message, "Collection event skipped: store mismatch");
    assertEquals(h.ledger.purchases.length, 0, store);
    assertEquals(res.analyticsEvent, null);
  }
});

Deno.test("revenuecat branch: a Mac refund revokes the Mac grant", async () => {
  const h = harness();
  macIntent(h);
  await h.deliver({
    product_id: "mac_col_2999",
    store: "MAC_APP_STORE",
    transaction_id: "mas-300",
  });
  const res = await h.deliver({
    id: "evt-2",
    type: "CANCELLATION",
    cancel_reason: "REFUND",
    product_id: "mac_col_2999",
    store: "MAC_APP_STORE",
    transaction_id: "mas-300",
  });
  assertEquals(res.body.outcome, "refunded");
  assertEquals(h.ledger.purchases[0].status, "refunded");
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), false);
});
