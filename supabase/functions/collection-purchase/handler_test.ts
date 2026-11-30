import { assert, assertEquals } from "jsr:@std/assert@1";
import { FakeLedger } from "../_shared/collection_ledger_fake.ts";
import {
  ALICE,
  BOB,
  book,
  env,
  FakeCatalog,
  FakeRevenueCat,
  FakeStripe,
  NOW,
  session,
  TESTER,
} from "../_shared/collection_test_fakes.ts";
import type { CollectionEnv } from "../_shared/collection_commerce.ts";
import {
  checkoutReturnUrls,
  createCollectionPurchaseHandler,
  TOS_WAIVER,
} from "./handler.ts";

function harness(options: { env?: Partial<CollectionEnv> } = {}) {
  let now = NOW;
  const ledger = new FakeLedger(() => now);
  for (const uid of [ALICE, BOB, TESTER]) ledger.users.set(uid, false);
  const catalog = new FakeCatalog(
    book(),
    book({
      id: "c-dragon",
      slug: "dragon",
      title: "Dragon",
      mode: "paid",
      premiumPriceTier: null,
    }),
    book({
      id: "c-free",
      slug: "free-book",
      mode: "free",
      priceTier: null,
      premiumPriceTier: null,
    }),
    book({
      id: "c-premium",
      slug: "premium-book",
      mode: "premium",
      priceTier: null,
      premiumPriceTier: null,
    }),
    book({ id: "c-draft", slug: "draft", status: "draft" }),
  );
  const rc = new FakeRevenueCat();
  const stripe = new FakeStripe();
  let caller: string | null = ALICE;
  const handler = createCollectionPurchaseHandler({
    ledger,
    offer: catalog.lookup,
    subscriber: rc.client,
    stripe: () => stripe,
    env: env(options.env),
    now: () => now,
    authenticate: () =>
      Promise.resolve(
        caller
          ? { id: caller, email: "r@chessever.test", isAnonymous: false }
          : null,
      ),
  });
  async function call(
    body: Record<string, unknown>,
    as: string | null = ALICE,
  ) {
    caller = as;
    const res = await handler(
      new Request("https://fn.test/collection-purchase", {
        method: "POST",
        headers: {
          "content-type": "application/json",
          Origin: "https://app.chessever.com",
        },
        body: JSON.stringify(body),
      }),
    );
    return { status: res.status, body: await res.json(), headers: res.headers };
  }
  return {
    ledger,
    catalog,
    rc,
    stripe,
    handler,
    call,
    setNow: (date: Date) => (now = date),
    activeSub: (
      uid: string,
      status = "active",
      end: string | null = "2027-01-01T00:00:00Z",
    ) =>
      ledger.subscriptions.push({
        user_id: uid,
        status,
        current_period_end: end,
      }),
  };
}

async function openIntent(
  h: ReturnType<typeof harness>,
  collection = "najdorf-files",
  as = ALICE,
) {
  const res = await h.call({
    action: "intent",
    collection,
    channel: "app_store",
  }, as);
  assertEquals(res.status, 200, JSON.stringify(res.body));
  return res.body.intent_id as string;
}

// ---- transport and auth --------------------------------------------------

Deno.test("purchase: signed-out and anonymous callers get sign_in_required", async () => {
  const h = harness();
  const res = await h.call({
    action: "status",
    collection: "najdorf-files",
    channel: "app_store",
  }, null);
  assertEquals(res.status, 401);
  assertEquals(res.body, { code: "sign_in_required" });
});

Deno.test("purchase: CORS preflight and method guard", async () => {
  const h = harness();
  const pre = await h.handler(
    new Request("https://fn.test", {
      method: "OPTIONS",
      headers: { Origin: "https://app.chessever.com" },
    }),
  );
  assertEquals(pre.status, 204);
  assertEquals(
    pre.headers.get("Access-Control-Allow-Origin"),
    "https://app.chessever.com",
  );
  const get = await h.handler(
    new Request("https://fn.test", { method: "GET" }),
  );
  assertEquals(get.status, 405);
  const res = await h.call({ action: "nope" });
  assertEquals(res.body.code, "unknown_action");
  assertEquals(
    res.headers.get("Access-Control-Allow-Origin"),
    "https://app.chessever.com",
  );
  assertEquals(
    (await h.call({ action: "constructor" })).body.code,
    "unknown_action",
  );
});

// ---- status ----------------------------------------------------------------

Deno.test("status: the full contract shape for a paid_discount book", async () => {
  const h = harness();
  const res = await h.call({
    action: "status",
    collection: "najdorf-files",
    channel: "app_store",
  });
  assertEquals(res.status, 200);
  assertEquals(res.body, {
    mode: "paid_discount",
    owned: false,
    sales_open: true,
    premium_eligible: false,
    viewer_price: "full",
    product_id: "col_2999",
    usd_cents: 2999,
    full: { product_id: "col_2999", usd_cents: 2999 },
    premium: { product_id: "col_1999", usd_cents: 1999 },
    credit: null,
    collection: {
      id: "c-najdorf",
      slug: "najdorf-files",
      title: "The Najdorf Files",
      cover_url: "https://img.test/najdorf.webp",
    },
  });
});

Deno.test("status: premium eligibility is active-only, never trialing or past_due", async () => {
  for (
    const [status, end, eligible] of [
      ["active", "2027-01-01T00:00:00Z", true],
      ["active", null, true],
      ["active", "2026-11-30T00:00:00Z", false],
      ["trialing", "2027-01-01T00:00:00Z", false],
      ["past_due", "2027-01-01T00:00:00Z", false],
    ] as const
  ) {
    const h = harness();
    h.activeSub(ALICE, status, end);
    const res = await h.call({
      action: "status",
      collection: "najdorf-files",
      channel: "stripe",
    });
    assertEquals(res.body.premium_eligible, eligible, `${status} ${end}`);
    assertEquals(res.body.viewer_price, eligible ? "premium" : "full");
    assertEquals(res.body.product_id, eligible ? "col_1999" : "col_2999");
  }
});

Deno.test("status: a book that is not sold has no price and closed sales", async () => {
  const h = harness();
  const res = await h.call({
    action: "status",
    collection: "premium-book",
    channel: "app_store",
  });
  assertEquals(res.body.mode, "premium");
  assertEquals(res.body.sales_open, false);
  assertEquals(res.body.product_id, null);
  assertEquals(res.body.full, null);
  assertEquals(res.body.viewer_price, null);
  const closed = harness({ env: { salesChannels: new Set(["stripe"]) } });
  assertEquals(
    (await closed.call({
      action: "status",
      collection: "najdorf-files",
      channel: "app_store",
    })).body.sales_open,
    false,
  );
  assertEquals(
    (await h.call({
      action: "status",
      collection: "nope",
      channel: "app_store",
    })).status,
    404,
  );
  assertEquals(
    (await h.call({
      action: "status",
      collection: "najdorf-files",
      channel: "share",
    })).body.code,
    "invalid_channel",
  );
});

Deno.test("status: a usable credit for the viewer's product is reported", async () => {
  const h = harness();
  h.ledger.purchases.push(h.ledger.purchase({
    user_id: ALICE,
    provider: "play_store",
    product_id: "col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "credit",
    store_transaction_id: "GPA.9",
  }));
  const res = await h.call({
    action: "status",
    collection: "najdorf-files",
    channel: "play_store",
  });
  assertEquals(res.body.credit, {
    purchase_id: h.ledger.purchases[0].id,
    product_id: "col_2999",
  });
});

Deno.test("status: catalog outage answers 503", async () => {
  const h = harness();
  h.catalog.down = true;
  const res = await h.call({
    action: "status",
    collection: "najdorf-files",
    channel: "app_store",
  });
  assertEquals(res.status, 503);
  assertEquals(res.body.code, "catalog_unavailable");
});

// ---- intent ----------------------------------------------------------------

Deno.test("intent: opens an intent at the viewer's price", async () => {
  const h = harness();
  const res = await h.call({
    action: "intent",
    collection: "najdorf-files",
    channel: "app_store",
  });
  assertEquals(res.status, 200);
  assertEquals(res.body.product_id, "col_2999");
  const intent = h.ledger.intents[0];
  assertEquals(res.body.intent_id, intent.id);
  assertEquals([intent.price_kind, intent.channel, intent.status], [
    "full",
    "app_store",
    "pending",
  ]);
});

Deno.test("intent: an active subscriber pays the Premium price; a trial pays full", async () => {
  const h = harness();
  h.activeSub(ALICE);
  const res = await h.call({
    action: "intent",
    collection: "najdorf-files",
    channel: "play_store",
  });
  assertEquals(res.body.product_id, "col_1999");
  assertEquals(h.ledger.intents[0].price_kind, "premium");
  const t = harness();
  t.activeSub(ALICE, "trialing");
  assertEquals(
    (await t.call({
      action: "intent",
      collection: "najdorf-files",
      channel: "play_store",
    })).body.product_id,
    "col_2999",
  );
  // paid (no discount) is one price for everyone.
  const p = harness();
  p.activeSub(ALICE);
  assertEquals(
    (await p.call({
      action: "intent",
      collection: "dragon",
      channel: "app_store",
    })).body.product_id,
    "col_2999",
  );
});

Deno.test("intent: already_owned, not_for_sale and sales_closed", async () => {
  const h = harness();
  // Owned in any mode, even after the book left the paid modes.
  h.ledger.purchases.push(h.ledger.purchase({
    user_id: ALICE,
    collection_id: "c-premium",
    provider: "stripe",
    product_id: "col_0999",
    price_tier: 1,
    list_usd_cents: 999,
    status: "active",
    stripe_checkout_session_id: "cs_old",
  }));
  assertEquals(
    (await h.call({
      action: "intent",
      collection: "premium-book",
      channel: "app_store",
    })).body,
    { code: "already_owned" },
  );
  assertEquals(
    (await h.call({
      action: "intent",
      collection: "free-book",
      channel: "app_store",
    })).body.code,
    "not_for_sale",
  );
  const r = await h.call({
    action: "intent",
    collection: "draft",
    channel: "app_store",
  });
  assertEquals([r.status, r.body.code], [409, "sales_closed"]);
  const closed = harness({ env: { salesChannels: new Set(["app_store"]) } });
  assertEquals(
    (await closed.call({
      action: "intent",
      collection: "najdorf-files",
      channel: "play_store",
    })).body.code,
    "sales_closed",
  );
  assertEquals(
    (await h.call({
      action: "intent",
      collection: "najdorf-files",
      channel: "stripe",
    })).body.code,
    "invalid_channel",
  );
});

Deno.test("intent: a matching credit is spent by updating its row", async () => {
  const h = harness();
  const credit = h.ledger.purchase({
    user_id: ALICE,
    provider: "app_store",
    product_id: "col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "credit",
    store_transaction_id: "2000000077",
  });
  h.ledger.purchases.push(credit);
  const res = await h.call({
    action: "intent",
    collection: "najdorf-files",
    channel: "app_store",
  });
  assertEquals(res.body, {
    granted: true,
    via: "credit",
    collection: {
      id: "c-najdorf",
      slug: "najdorf-files",
      title: "The Najdorf Files",
      cover_url: "https://img.test/najdorf.webp",
    },
  });
  assertEquals(h.ledger.purchases.length, 1);
  const row = h.ledger.purchases[0];
  assertEquals([row.id, row.status, row.collection_id], [
    credit.id,
    "active",
    "c-najdorf",
  ]);
  assertEquals(row.store_transaction_id, "2000000077");
  assertEquals(row.author_user_id, BOB);
  assert(row.intent_id);
  // A credit at another price is not spent.
  const other = harness();
  other.ledger.purchases.push(other.ledger.purchase({
    user_id: ALICE,
    provider: "app_store",
    product_id: "col_0999",
    price_tier: 1,
    list_usd_cents: 999,
    status: "credit",
    store_transaction_id: "x",
  }));
  assert(
    (await other.call({
      action: "intent",
      collection: "najdorf-files",
      channel: "app_store",
    })).body.intent_id,
  );
});

Deno.test("intent: sandbox credits only for allowlisted testers", async () => {
  for (const [uid, spent] of [[ALICE, false], [TESTER, true]] as const) {
    const h = harness();
    h.ledger.purchases.push(h.ledger.purchase({
      user_id: uid,
      provider: "app_store",
      product_id: "col_2999",
      price_tier: 3,
      list_usd_cents: 2999,
      status: "credit",
      is_sandbox: true,
      store_transaction_id: "sb",
    }));
    const res = await h.call({
      action: "intent",
      collection: "najdorf-files",
      channel: "app_store",
    }, uid);
    assertEquals(res.body.via === "credit", spent, uid);
  }
});

// ---- claim -----------------------------------------------------------------

Deno.test("claim: unknown transaction answers 202 pending", async () => {
  const h = harness();
  const intentId = await openIntent(h);
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "2000000001",
  });
  assertEquals([res.status, res.body], [202, { pending: true }]);
  assertEquals(h.ledger.purchases.length, 0);
});

Deno.test("claim: grants and stores RevenueCat's canonical ids, not the client's", async () => {
  const h = harness();
  const intentId = await openIntent(h);
  h.rc.add(ALICE, "col_2999", {
    id: "rc_abc",
    store_transaction_id: "2000000042",
  });
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "rc_abc",
  });
  assertEquals(res.status, 200);
  assertEquals(res.body.granted, true);
  assertEquals(res.body.collection.slug, "najdorf-files");
  const row = h.ledger.purchases[0];
  assertEquals(
    [
      row.status,
      row.store_transaction_id,
      row.rc_transaction_id,
      row.provider,
      row.intent_id,
    ],
    ["active", "2000000042", "rc_abc", "app_store", intentId],
  );
  assertEquals([row.collection_title, row.author_ref, row.price_kind], [
    "The Najdorf Files",
    "account:bob",
    "full",
  ]);
  assertEquals(row.expires_at, null);
  // Retrying the same claim is idempotent.
  const again = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "2000000042",
  });
  assertEquals([again.status, again.body.granted], [200, true]);
  assertEquals(h.ledger.purchases.length, 1);
});

Deno.test("claim: another reader's intent is not found", async () => {
  const h = harness();
  const intentId = await openIntent(h, "najdorf-files", BOB);
  h.rc.add(ALICE, "col_2999", {});
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "2000000001",
  });
  assertEquals([res.status, res.body.code], [404, "intent_not_found"]);
  assertEquals(
    (await h.call({
      action: "claim",
      intent_id: "not-a-uuid",
      transaction_id: "x",
    })).status,
    400,
  );
});

Deno.test("claim: the store must match the intent's channel", async () => {
  const h = harness();
  const intentId = await openIntent(h);
  h.rc.add(ALICE, "col_2999", {
    store: "play_store",
    store_transaction_id: "GPA.1",
  });
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "GPA.1",
  });
  assertEquals([res.status, res.body.code], [409, "store_mismatch"]);
  assertEquals(h.ledger.purchases.length, 0);
});

Deno.test("claim: a purchase older than the intent minus five minutes is refused", async () => {
  const h = harness();
  const intentId = await openIntent(h);
  h.rc.add(ALICE, "col_2999", {
    purchase_date: new Date(NOW.getTime() - 6 * 60_000).toISOString(),
  });
  assertEquals(
    (await h.call({
      action: "claim",
      intent_id: intentId,
      transaction_id: "2000000001",
    })).body.code,
    "transaction_mismatch",
  );
  const ok = harness();
  const id2 = await openIntent(ok);
  ok.rc.add(ALICE, "col_2999", {
    purchase_date: new Date(NOW.getTime() - 4 * 60_000).toISOString(),
  });
  assertEquals(
    (await ok.call({
      action: "claim",
      intent_id: id2,
      transaction_id: "2000000001",
    })).body.granted,
    true,
  );
});

Deno.test("claim: one purchase cannot open two books by switching ids", async () => {
  const h = harness();
  const first = await openIntent(h, "najdorf-files");
  const second = await openIntent(h, "dragon");
  h.rc.add(ALICE, "col_2999", {
    id: "rc_1",
    store_transaction_id: "2000000001",
  });
  assertEquals(
    (await h.call({
      action: "claim",
      intent_id: first,
      transaction_id: "2000000001",
    })).body.granted,
    true,
  );
  const res = await h.call({
    action: "claim",
    intent_id: second,
    transaction_id: "rc_1",
  });
  assertEquals([res.status, res.body.code], [409, "transaction_used"]);
  assertEquals(h.ledger.purchases.length, 1);
  assertEquals(await h.ledger.owns(ALICE, "c-dragon"), false);
  assertEquals((await h.ledger.intent(second))?.status, "pending");
});

Deno.test("claim: sandbox purchases are rejected unless allowlisted", async () => {
  const h = harness();
  const intentId = await openIntent(h);
  h.rc.add(ALICE, "col_2999", { is_sandbox: true });
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "2000000001",
  });
  assertEquals([res.status, res.body.code], [403, "sandbox_rejected"]);
  const row = h.ledger.purchases[0];
  assertEquals([row.status, row.revoke_reason], [
    "revoked",
    "sandbox_rejected",
  ]);
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), false);
  // Retried: still rejected, nothing new.
  assertEquals(
    (await h.call({
      action: "claim",
      intent_id: intentId,
      transaction_id: "2000000001",
    })).body.code,
    "sandbox_rejected",
  );
  assertEquals(h.ledger.purchases.length, 1);

  const t = harness();
  const testerIntent = await openIntent(t, "najdorf-files", TESTER);
  t.rc.add(TESTER, "col_2999", { is_sandbox: true });
  const ok = await t.call({
    action: "claim",
    intent_id: testerIntent,
    transaction_id: "2000000001",
  }, TESTER);
  assertEquals(ok.body.granted, true);
  assertEquals(
    t.ledger.purchases[0].expires_at,
    new Date(NOW.getTime() + 7 * 86_400_000).toISOString(),
  );
});

Deno.test("claim: a second purchase of an owned book becomes a credit", async () => {
  const h = harness();
  const first = await openIntent(h);
  h.rc.add(ALICE, "col_2999", {
    id: "rc_1",
    store_transaction_id: "2000000001",
  });
  await h.call({
    action: "claim",
    intent_id: first,
    transaction_id: "2000000001",
  });
  // A second intent opened on another device before the first grant landed.
  const second = h.ledger.newIntent(
    {
      user_id: ALICE,
      collection_id: "c-najdorf",
      collection_slug: "najdorf-files",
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
  ).id;
  h.rc.add(ALICE, "col_2999", {
    id: "rc_2",
    store_transaction_id: "2000000002",
  });
  const res = await h.call({
    action: "claim",
    intent_id: second,
    transaction_id: "2000000002",
  });
  assertEquals(res.body.granted, true);
  assertEquals(res.body.credit.product_id, "col_2999");
  assertEquals(h.ledger.purchases.map((p) => p.status), ["active", "credit"]);
});

Deno.test("claim: a refund that arrived first leaves the book locked", async () => {
  const h = harness();
  const intentId = await openIntent(h);
  await h.ledger.storeReversal({
    store_transaction_id: "2000000001",
    user_id: ALICE,
    provider: "app_store",
  }, "REFUND");
  h.rc.add(ALICE, "col_2999", {});
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "2000000001",
  });
  assertEquals([res.status, res.body.code], [409, "refunded"]);
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), false);
});

Deno.test("claim: RevenueCat outage answers 503", async () => {
  const h = harness();
  const intentId = await openIntent(h);
  h.rc.down = true;
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "x",
  });
  assertEquals([res.status, res.body.code], [503, "store_unavailable"]);
});

Deno.test("claim: the client's claim spends the webhook's credit for that transaction", async () => {
  const h = harness();
  const intentId = await openIntent(h);
  // The webhook saw two open intents and kept the money as a credit.
  h.ledger.purchases.push(h.ledger.purchase({
    user_id: ALICE,
    provider: "app_store",
    product_id: "col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "credit",
    store_transaction_id: "2000000001",
  }));
  h.rc.add(ALICE, "col_2999", {});
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "2000000001",
  });
  assertEquals(res.body.granted, true);
  assertEquals(h.ledger.purchases.length, 1);
  assertEquals(h.ledger.purchases[0].status, "active");
  assertEquals(h.ledger.purchases[0].rc_transaction_id, null);
});

// ---- reconcile -------------------------------------------------------------

Deno.test("reconcile: one intent is claimed, ambiguity becomes a credit", async () => {
  const h = harness();
  await openIntent(h, "najdorf-files");
  h.rc.add(ALICE, "col_2999", {
    id: "rc_1",
    store_transaction_id: "2000000001",
  });
  // A second open intent at the same price (Dragon is col_2999 too).
  await openIntent(h, "dragon");
  const res = await h.call({ action: "reconcile", channel: "app_store" });
  assertEquals(res.status, 200);
  // Two candidate intents: ambiguous, so the money waits as a credit.
  assertEquals(res.body, { granted: [], credits: 1 });

  const one = harness();
  await openIntent(one, "najdorf-files");
  one.rc.add(ALICE, "col_2999", {
    id: "rc_1",
    store_transaction_id: "2000000001",
  });
  one.rc.add(ALICE, "web_lifetime", { id: "rc_x" });
  const ok = await one.call({ action: "reconcile", channel: "app_store" });
  assertEquals(ok.body.granted.map((c: { slug: string }) => c.slug), [
    "najdorf-files",
  ]);
  assertEquals(ok.body.credits, 0);
  // Known transactions are skipped on the next run.
  const again = await one.call({ action: "reconcile", channel: "app_store" });
  assertEquals(again.body, { granted: [], credits: 0 });
  assertEquals(one.ledger.purchases.length, 1);
});

// ---- checkout --------------------------------------------------------------

Deno.test("checkout: the session carries the contract's parameters", async () => {
  const h = harness();
  const res = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "web",
  });
  assertEquals(res.status, 200);
  assertEquals(res.body.session_id, "cs_live_new1");
  const params = h.stripe.created[0];
  const metadata = {
    purchase_kind: "collection",
    supabase_user_id: ALICE,
    collection_id: "c-najdorf",
    collection_slug: "najdorf-files",
    price_tier: "3",
    price_kind: "full",
    author_user_id: BOB,
    author_ref: "account:bob",
  };
  assertEquals(params, {
    mode: "payment",
    customer: "cus_new_aaaa",
    line_items: [{ price: "price_col_2999", quantity: 1 }],
    adaptive_pricing: { enabled: true },
    automatic_tax: { enabled: false },
    client_reference_id: ALICE,
    expires_at: Math.floor(NOW.getTime() / 1000) + 35 * 60,
    success_url:
      "https://app.chessever.com/collections/najdorf-files?purchase=success&session_id={CHECKOUT_SESSION_ID}",
    cancel_url:
      "https://app.chessever.com/collections/najdorf-files?purchase=canceled",
    metadata,
    payment_intent_data: {
      metadata,
      description: "ChessEver collection: The Najdorf Files",
    },
    invoice_creation: { enabled: true },
    custom_text: {
      submit: {
        message: "The Najdorf Files. Yours on phone, desktop and the web.",
      },
    },
  });
  assert(!("discounts" in params) && !("allow_promotion_codes" in params));
  assertEquals(h.ledger.sessions[0].status, "open");
  assertEquals(h.ledger.customers.get(ALICE), "cus_new_aaaa");
});

Deno.test("checkout: an open session is reused; a near-expired one is not", async () => {
  const h = harness();
  const first = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "desktop",
  });
  const second = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "web",
  });
  assertEquals(second.body, first.body);
  assertEquals(h.stripe.created.length, 1);
  h.setNow(new Date(NOW.getTime() + 31 * 60_000));
  const third = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "desktop",
  });
  assert(third.body.session_id !== first.body.session_id);
  assertEquals(h.stripe.created.length, 2);
  // The existing customer is reused.
  assertEquals(h.stripe.customersCreated.length, 1);
});

Deno.test("checkout: a different price tier opens a new session", async () => {
  const h = harness();
  await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "web",
  });
  h.activeSub(ALICE);
  const res = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "web",
  });
  assertEquals(h.stripe.created.length, 2);
  assertEquals(
    (h.stripe.created[1].line_items as Array<{ price: string }>)[0].price,
    "price_col_1999",
  );
  assertEquals(
    h.ledger.sessions.find((s) => s.session_id === res.body.session_id)
      ?.price_kind,
    "premium",
  );
});

Deno.test("checkout: return URLs are built on the server", () => {
  assertEquals(checkoutReturnUrls("desktop", "x"), {
    success_url:
      "chessever://billing/collection-success?session_id={CHECKOUT_SESSION_ID}",
    cancel_url: "chessever://billing/collection-cancel",
  });
  assertEquals(checkoutReturnUrls("desktop-dev", "x"), {
    success_url:
      "chessever-development://billing/collection-success?session_id={CHECKOUT_SESSION_ID}",
    cancel_url: "chessever-development://billing/collection-cancel",
  });
  assertEquals(checkoutReturnUrls("web", "a b/c"), {
    success_url:
      "https://app.chessever.com/collections/a%20b%2Fc?purchase=success&session_id={CHECKOUT_SESSION_ID}",
    cancel_url:
      "https://app.chessever.com/collections/a%20b%2Fc?purchase=canceled",
  });
});

Deno.test("checkout: client URLs and unknown return_to are refused", async () => {
  const h = harness();
  const res = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "https://evil.test",
    success_url: "https://evil.test",
  });
  assertEquals([res.status, res.body.code], [400, "invalid_return_to"]);
  assertEquals(h.stripe.created.length, 0);
});

Deno.test("checkout: the withdrawal waiver is asked when configured", async () => {
  const h = harness({ env: { tosConsent: true } });
  await h.call({ action: "checkout", collection: "dragon", return_to: "web" });
  const params = h.stripe.created[0];
  assertEquals(params.consent_collection, { terms_of_service: "required" });
  assertEquals(
    (params.custom_text as Record<string, unknown>).terms_of_service_acceptance,
    { message: TOS_WAIVER },
  );
});

Deno.test("checkout: owned, not for sale and sales closed answer 409", async () => {
  const h = harness();
  h.ledger.purchases.push(h.ledger.purchase({
    user_id: ALICE,
    collection_id: "c-najdorf",
    provider: "app_store",
    product_id: "col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "active",
    store_transaction_id: "t",
  }));
  assertEquals(
    (await h.call({
      action: "checkout",
      collection: "najdorf-files",
      return_to: "web",
    })).body.code,
    "already_owned",
  );
  assertEquals(
    (await h.call({
      action: "checkout",
      collection: "free-book",
      return_to: "web",
    })).body.code,
    "not_for_sale",
  );
  const closed = harness({ env: { salesChannels: new Set(["app_store"]) } });
  assertEquals(
    (await closed.call({
      action: "checkout",
      collection: "dragon",
      return_to: "web",
    })).body.code,
    "sales_closed",
  );
  assertEquals(h.stripe.created.length + closed.stripe.created.length, 0);
});

// ---- confirm ---------------------------------------------------------------

async function checkoutThenPay(h: ReturnType<typeof harness>, fields = {}) {
  const res = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "web",
  });
  const id = res.body.session_id as string;
  h.stripe.sessions.set(
    id,
    session({ id, payment_intent: `pi_${id}`, ...fields }),
  );
  return id;
}

Deno.test("confirm: pull-grants a paid session and expires the reader's others", async () => {
  const h = harness();
  const other = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "desktop",
  });
  // A second, older session at another tier stays open until the grant.
  h.ledger.sessions[0].price_tier = 2;
  const id = await checkoutThenPay(h);
  assert(id !== other.body.session_id);
  const res = await h.call({ action: "confirm", session_id: id });
  assertEquals(res.status, 200);
  assertEquals(res.body.state, "granted");
  assertEquals(res.body.amount_minor, 2999);
  assertEquals(res.body.currency, "usd");
  assertEquals(res.body.collection.slug, "najdorf-files");
  const row = h.ledger.purchases[0];
  assertEquals(
    [
      row.status,
      row.provider,
      row.stripe_checkout_session_id,
      row.stripe_payment_intent_id,
    ],
    ["active", "stripe", id, `pi_${id}`],
  );
  assertEquals([row.paid_usd_cents, row.net_usd_cents], [2999, 2882]);
  assertEquals(h.stripe.expired, [other.body.session_id]);
  assertEquals(h.ledger.sessions.map((s) => s.status), ["expired", "complete"]);
  // Confirm is idempotent.
  assertEquals(
    (await h.call({ action: "confirm", session_id: id })).body.state,
    "granted",
  );
  assertEquals(h.ledger.purchases.length, 1);
});

Deno.test("confirm: another reader's session is refused", async () => {
  const h = harness();
  const id = await checkoutThenPay(h, { client_reference_id: BOB });
  const res = await h.call({ action: "confirm", session_id: id });
  assertEquals([res.status, res.body.code], [403, "not_yours"]);
  assertEquals(h.ledger.purchases.length, 0);
});

Deno.test("confirm: open, processing, expired", async () => {
  const h = harness();
  const open = await checkoutThenPay(h, {
    status: "open",
    payment_status: "unpaid",
  });
  assertEquals(
    (await h.call({ action: "confirm", session_id: open })).body.state,
    "open",
  );
  h.stripe.sessions.set(
    open,
    session({ id: open, status: "complete", payment_status: "unpaid" }),
  );
  assertEquals(
    (await h.call({ action: "confirm", session_id: open })).body.state,
    "processing",
  );
  h.stripe.sessions.set(
    open,
    session({ id: open, status: "expired", payment_status: "unpaid" }),
  );
  assertEquals(
    (await h.call({ action: "confirm", session_id: open })).body.state,
    "expired",
  );
  assertEquals(h.ledger.sessions[0].status, "expired");
  assertEquals(h.ledger.purchases.length, 0);
});

Deno.test("confirm: a refunded or disputed charge is never granted", async () => {
  for (const flag of ["refunded", "disputed"] as const) {
    const h = harness();
    const id = await checkoutThenPay(h);
    h.stripe.intents.set(`pi_${id}`, {
      id: `pi_${id}`,
      metadata: {},
      latest_charge: {
        id: "ch",
        amount: 2999,
        amount_refunded: flag === "refunded" ? 2999 : 0,
        refunded: flag === "refunded",
        disputed: flag === "disputed",
        balance: null,
      },
    });
    const res = await h.call({ action: "confirm", session_id: id });
    assertEquals(res.body.state, "refunded", flag);
    assertEquals(h.ledger.purchases.length, 0);
  }
});

Deno.test("confirm: the webhook's checks apply (unknown session, test mode, wrong price)", async () => {
  const h = harness();
  h.stripe.sessions.set(
    "cs_live_stranger",
    session({ id: "cs_live_stranger" }),
  );
  assertEquals(
    (await h.call({ action: "confirm", session_id: "cs_live_stranger" })).body
      .code,
    "unknown_session",
  );
  const test = await checkoutThenPay(h, { livemode: false });
  assertEquals(
    (await h.call({ action: "confirm", session_id: test })).body.code,
    "livemode",
  );
  const g = harness();
  const wrong = await checkoutThenPay(g, { lookup_keys: ["col_0999"] });
  assertEquals(
    (await g.call({ action: "confirm", session_id: wrong })).body.code,
    "price_mismatch",
  );
  assertEquals(
    (await g.call({ action: "confirm", session_id: "pi_123" })).status,
    400,
  );
  assertEquals(h.ledger.purchases.length + g.ledger.purchases.length, 0);
});
