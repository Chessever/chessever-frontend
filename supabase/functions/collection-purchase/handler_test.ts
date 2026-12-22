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
    book({
      id: "c-pop",
      slug: "premium-or-paid",
      title: "Premium or Paid",
      mode: "premium_or_paid",
      premiumPriceTier: null,
    }),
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
    premium_included: false,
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

Deno.test("claim: the store sandbox switch grants any account's sandbox purchase", async () => {
  const h = harness({ env: { storeSandboxOpen: true } });
  const intentId = await openIntent(h);
  h.rc.add(ALICE, "col_2999", { is_sandbox: true });
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "2000000001",
  });
  assertEquals(res.body.granted, true);
  assertEquals(h.ledger.purchases[0].is_sandbox, true);
  assertEquals(
    h.ledger.purchases[0].expires_at,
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

Deno.test("checkout: only an allowlisted tester's session takes promotion codes", async () => {
  const h = harness();
  const res = await h.call(
    { action: "checkout", collection: "najdorf-files", return_to: "web" },
    TESTER,
  );
  assertEquals(res.status, 200);
  const params = h.stripe.created[0];
  assertEquals(params.allow_promotion_codes, true);
  assert(!("discounts" in params));
  assertEquals(params.client_reference_id, TESTER);
});

Deno.test("checkout: the store sandbox switch never opens promotion codes", async () => {
  const h = harness({ env: { storeSandboxOpen: true } });
  const res = await h.call(
    { action: "checkout", collection: "najdorf-files", return_to: "web" },
  );
  assertEquals(res.status, 200);
  assert(!("allow_promotion_codes" in h.stripe.created[0]));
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
    return_to: "desktop",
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

Deno.test("checkout: an open session that returns elsewhere is not reused", async () => {
  const h = harness();
  const web = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "web",
  });
  const desktop = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "desktop",
  });
  assert(desktop.body.session_id !== web.body.session_id);
  assertEquals(h.stripe.created.length, 2);
  assertEquals(
    h.stripe.created[1].success_url,
    "chessever://billing/collection-success?session_id={CHECKOUT_SESSION_ID}",
  );
  // Back on the web, the newest open session (desktop's) is not the web's.
  const again = await h.call({
    action: "checkout",
    collection: "najdorf-files",
    return_to: "web",
  });
  assertEquals(h.stripe.created.length, 3);
  assert(again.body.session_id !== desktop.body.session_id);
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

Deno.test("checkout: chessever.com may read the answer, and Origin never picks the return address", async () => {
  for (
    const [origin, readable] of [
      ["https://chessever.com", true],
      ["https://chessever.com.evil.test", false],
    ] as const
  ) {
    const h = harness();
    // Sets the signed-in reader; the call itself changes nothing.
    await h.call({ action: "nope" });
    const res = await h.handler(
      new Request("https://fn.test/collection-purchase", {
        method: "POST",
        headers: { "content-type": "application/json", Origin: origin },
        body: JSON.stringify({
          action: "checkout",
          collection: "najdorf-files",
          return_to: "web",
        }),
      }),
    );
    assertEquals(res.status, 200, origin);
    assertEquals(
      res.headers.get("Access-Control-Allow-Origin"),
      readable ? origin : null,
    );
    await res.body?.cancel();
    assertEquals(
      [h.stripe.created[0].success_url, h.stripe.created[0].cancel_url],
      Object.values(checkoutReturnUrls("web", "najdorf-files")),
    );
  }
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

// ---- premium_or_paid (CONTRACT §11.1) ---------------------------------------

Deno.test("premium_or_paid status: one price for a free reader; Premium is included", async () => {
  const h = harness();
  const res = await h.call({
    action: "status",
    collection: "premium-or-paid",
    channel: "app_store",
  });
  assertEquals(res.status, 200);
  assertEquals(res.body, {
    mode: "premium_or_paid",
    owned: false,
    sales_open: true,
    premium_eligible: false,
    premium_included: false,
    viewer_price: "full",
    product_id: "col_2999",
    usd_cents: 2999,
    full: { product_id: "col_2999", usd_cents: 2999 },
    premium: null,
    credit: null,
    collection: {
      id: "c-pop",
      slug: "premium-or-paid",
      title: "Premium or Paid",
      cover_url: "https://img.test/najdorf.webp",
    },
  });
  // A trial is a Premium member here (it reads the book), unlike the
  // paid_discount price, and viewer_price stays full for everybody.
  for (const status of ["active", "trialing"]) {
    const member = harness();
    member.activeSub(ALICE, status);
    const body = (await member.call({
      action: "status",
      collection: "premium-or-paid",
      channel: "stripe",
    })).body;
    assertEquals(body.premium_included, true, status);
    assertEquals(body.viewer_price, "full", status);
    assertEquals(body.premium, null, status);
  }
});

Deno.test("premium_or_paid intent: a free reader buys at the one price", async () => {
  const h = harness();
  const res = await h.call({
    action: "intent",
    collection: "premium-or-paid",
    channel: "play_store",
  });
  assertEquals(res.status, 200, JSON.stringify(res.body));
  assertEquals(res.body.product_id, "col_2999");
  assertEquals(h.ledger.intents[0].price_kind, "full");
  assertEquals(h.ledger.intents[0].price_tier, 3);
  assertEquals(h.ledger.intents[0].collection_id, "c-pop");
});

Deno.test("premium_or_paid: a Premium member gets 409 premium_included, never an intent or a session", async () => {
  for (const status of ["active", "trialing", "past_due"]) {
    const h = harness();
    h.activeSub(ALICE, status);
    const intent = await h.call({
      action: "intent",
      collection: "premium-or-paid",
      channel: "app_store",
    });
    assertEquals(intent.status, 409, status);
    assertEquals(intent.body.code, "premium_included", status);
    const checkout = await h.call({
      action: "checkout",
      collection: "premium-or-paid",
      return_to: "web",
    });
    assertEquals(checkout.status, 409, status);
    assertEquals(checkout.body.code, "premium_included", status);
    assertEquals(h.ledger.intents.length, 0);
    assertEquals(h.stripe.created.length, 0);
  }
  // Even with sales closed on the channel, the member is told it is included.
  const closed = harness({ env: { salesChannels: new Set() } });
  closed.activeSub(ALICE);
  assertEquals(
    (await closed.call({
      action: "intent",
      collection: "premium-or-paid",
      channel: "app_store",
    })).body.code,
    "premium_included",
  );
  // Ownership still answers first: a buyer who later subscribed owns it.
  const owner = harness();
  owner.activeSub(ALICE);
  owner.ledger.purchases.push(owner.ledger.purchase({
    user_id: ALICE,
    collection_id: "c-pop",
    provider: "app_store",
    product_id: "col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "active",
    store_transaction_id: "t-pop",
  }));
  assertEquals(
    (await owner.call({
      action: "intent",
      collection: "premium-or-paid",
      channel: "app_store",
    })).body.code,
    "already_owned",
  );
  // An expired subscription is a free reader again.
  const lapsed = harness();
  lapsed.activeSub(ALICE, "active", "2026-11-30T00:00:00Z");
  assertEquals(
    (await lapsed.call({
      action: "intent",
      collection: "premium-or-paid",
      channel: "app_store",
    })).status,
    200,
  );
});

Deno.test("premium_or_paid claim: the store purchase grants the book", async () => {
  const h = harness();
  const intentId = await openIntent(h, "premium-or-paid");
  h.rc.add(ALICE, "col_2999", {
    id: "rc-pop",
    store_transaction_id: "store-pop",
    store: "app_store",
    purchase_date: NOW.toISOString(),
  });
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "store-pop",
  });
  assertEquals(res.status, 200, JSON.stringify(res.body));
  assertEquals(res.body.granted, true);
  assertEquals(res.body.collection.id, "c-pop");
  assertEquals(await h.ledger.owns(ALICE, "c-pop"), true);
});

Deno.test("premium_or_paid checkout and confirm: a Stripe purchase at the one price", async () => {
  const h = harness();
  const res = await h.call({
    action: "checkout",
    collection: "premium-or-paid",
    return_to: "web",
  });
  assertEquals(res.status, 200, JSON.stringify(res.body));
  const params = h.stripe.created[0] as Record<string, unknown>;
  const meta = params.metadata as Record<string, string>;
  assertEquals(meta.collection_id, "c-pop");
  assertEquals(meta.price_tier, "3");
  assertEquals(meta.price_kind, "full");
  const id = res.body.session_id as string;
  h.stripe.sessions.set(
    id,
    session({
      id,
      payment_intent: `pi_${id}`,
      metadata: { ...meta },
    }),
  );
  const confirmed = await h.call({ action: "confirm", session_id: id });
  assertEquals(confirmed.status, 200, JSON.stringify(confirmed.body));
  assertEquals(confirmed.body.state, "granted");
  assertEquals(await h.ledger.owns(ALICE, "c-pop"), true);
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

// ---- Mac App Store (CONTRACT §9) -------------------------------------------

const MAS_ON = {
  salesChannels: new Set([
    "app_store",
    "play_store",
    "stripe",
    "mac_app_store",
  ]),
};

async function openMacIntent(
  h: ReturnType<typeof harness>,
  collection = "najdorf-files",
  as = ALICE,
) {
  const res = await h.call({
    action: "intent",
    collection,
    channel: "mac_app_store",
  }, as);
  assertEquals(res.status, 200, JSON.stringify(res.body));
  return res.body.intent_id as string;
}

Deno.test("mas status: mac_ product ids, closed until mac_app_store is listed", async () => {
  const off = harness();
  const closed = await off.call({
    action: "status",
    collection: "najdorf-files",
    channel: "mac_app_store",
  });
  assertEquals(closed.status, 200);
  assertEquals(closed.body.sales_open, false);
  assertEquals(closed.body.product_id, "mac_col_2999");

  const h = harness({ env: MAS_ON });
  h.activeSub(ALICE);
  const res = await h.call({
    action: "status",
    collection: "najdorf-files",
    channel: "mac_app_store",
  });
  assertEquals(res.body, {
    mode: "paid_discount",
    owned: false,
    sales_open: true,
    premium_eligible: true,
    premium_included: false,
    viewer_price: "premium",
    product_id: "mac_col_1999",
    usd_cents: 1999,
    full: { product_id: "mac_col_2999", usd_cents: 2999 },
    premium: { product_id: "mac_col_1999", usd_cents: 1999 },
    credit: null,
    collection: {
      id: "c-najdorf",
      slug: "najdorf-files",
      title: "The Najdorf Files",
      cover_url: "https://img.test/najdorf.webp",
    },
  });
  // The phone and Stripe channels keep their col_ ids with the Mac switched on.
  for (const channel of ["app_store", "play_store", "stripe"]) {
    const other = await h.call({
      action: "status",
      collection: "najdorf-files",
      channel,
    });
    assertEquals(
      [other.body.product_id, other.body.full, other.body.premium],
      [
        "col_1999",
        { product_id: "col_2999", usd_cents: 2999 },
        { product_id: "col_1999", usd_cents: 1999 },
      ],
      channel,
    );
  }
});

Deno.test("mas status: a Mac credit is reported only on the Mac channel", async () => {
  const h = harness({ env: MAS_ON });
  h.ledger.purchases.push(h.ledger.purchase({
    user_id: ALICE,
    provider: "mac_app_store",
    product_id: "mac_col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "credit",
    store_transaction_id: "mas-77",
  }));
  const mac = await h.call({
    action: "status",
    collection: "najdorf-files",
    channel: "mac_app_store",
  });
  assertEquals(mac.body.credit?.product_id, "mac_col_2999");
  const phone = await h.call({
    action: "status",
    collection: "najdorf-files",
    channel: "app_store",
  });
  assertEquals(phone.body.credit, null);
});

Deno.test("mas intent: opens a mac_app_store intent on the mac_ id", async () => {
  const h = harness({ env: MAS_ON });
  const res = await h.call({
    action: "intent",
    collection: "najdorf-files",
    channel: "mac_app_store",
  });
  assertEquals(res.status, 200);
  assertEquals(res.body.product_id, "mac_col_2999");
  const intent = h.ledger.intents[0];
  assertEquals(
    [intent.channel, intent.product_id, intent.price_tier, intent.price_kind],
    ["mac_app_store", "mac_col_2999", 3, "full"],
  );
});

Deno.test("mas intent: sales_closed until listed; owned and not_for_sale as elsewhere", async () => {
  const off = harness();
  const closed = await off.call({
    action: "intent",
    collection: "najdorf-files",
    channel: "mac_app_store",
  });
  assertEquals([closed.status, closed.body.code], [409, "sales_closed"]);
  assertEquals(off.ledger.intents.length, 0);

  const h = harness({ env: MAS_ON });
  const free = await h.call({
    action: "intent",
    collection: "free-book",
    channel: "mac_app_store",
  });
  assertEquals([free.status, free.body.code], [409, "not_for_sale"]);
  h.ledger.purchases.push(h.ledger.purchase({
    user_id: ALICE,
    collection_id: "c-najdorf",
    provider: "app_store",
    product_id: "col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "active",
    store_transaction_id: "phone-1",
  }));
  const owned = await h.call({
    action: "intent",
    collection: "najdorf-files",
    channel: "mac_app_store",
  });
  assertEquals([owned.status, owned.body.code], [409, "already_owned"]);
});

Deno.test("mas intent: only a Mac credit is spent on a Mac intent", async () => {
  const phoneCredit = harness({ env: MAS_ON });
  phoneCredit.ledger.purchases.push(phoneCredit.ledger.purchase({
    user_id: ALICE,
    provider: "app_store",
    product_id: "col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "credit",
    store_transaction_id: "phone-2",
  }));
  const res = await phoneCredit.call({
    action: "intent",
    collection: "najdorf-files",
    channel: "mac_app_store",
  });
  assert(res.body.intent_id, JSON.stringify(res.body));
  assertEquals(phoneCredit.ledger.purchases[0].status, "credit");

  const macCredit = harness({ env: MAS_ON });
  macCredit.ledger.purchases.push(macCredit.ledger.purchase({
    user_id: ALICE,
    provider: "mac_app_store",
    product_id: "mac_col_2999",
    price_tier: 3,
    list_usd_cents: 2999,
    status: "credit",
    store_transaction_id: "mas-1",
  }));
  const spent = await macCredit.call({
    action: "intent",
    collection: "najdorf-files",
    channel: "mac_app_store",
  });
  assertEquals([spent.body.granted, spent.body.via], [true, "credit"]);
  assertEquals(
    [
      macCredit.ledger.purchases[0].status,
      macCredit.ledger.purchases[0].collection_id,
    ],
    ["active", "c-najdorf"],
  );
});

Deno.test("mas claim: a MAC_APP_STORE transaction grants with provider mac_app_store", async () => {
  const h = harness({ env: MAS_ON });
  const intentId = await openMacIntent(h);
  // Before RevenueCat lists it: pending.
  const pending = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "mas-tx-1",
  });
  assertEquals([pending.status, pending.body], [202, { pending: true }]);
  h.rc.add(ALICE, "mac_col_2999", {
    id: "rc_mac_1",
    store_transaction_id: "mas-tx-1",
    store: "mac_app_store",
  });
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "mas-tx-1",
  });
  assertEquals([res.status, res.body.granted], [200, true]);
  assertEquals(res.body.collection.slug, "najdorf-files");
  const row = h.ledger.purchases[0];
  assertEquals(
    [
      row.status,
      row.provider,
      row.product_id,
      row.price_tier,
      row.list_usd_cents,
      row.store_transaction_id,
      row.rc_transaction_id,
      row.intent_id,
    ],
    [
      "active",
      "mac_app_store",
      "mac_col_2999",
      3,
      2999,
      "mas-tx-1",
      "rc_mac_1",
      intentId,
    ],
  );
  assertEquals(await h.ledger.owns(ALICE, "c-najdorf"), true);
});

Deno.test("mas claim: RevenueCat's app_store label on a mac_col_ purchase is the Mac App Store", async () => {
  // RevenueCat keeps the Mac edition (com.chessever.desktop) as an App
  // Store app, so its purchases can carry app_store.
  const h = harness({ env: MAS_ON });
  const intentId = await openMacIntent(h);
  h.rc.add(ALICE, "mac_col_2999", {
    id: "rc_mac_label",
    store_transaction_id: "mas-tx-label",
    store: "app_store",
  });
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "mas-tx-label",
  });
  assertEquals([res.status, res.body.granted], [200, true]);
  assertEquals(
    [h.ledger.purchases[0].provider, h.ledger.purchases[0].product_id],
    ["mac_app_store", "mac_col_2999"],
  );
});

Deno.test("mas claim: a mac_col_ entry from Play never satisfies a Mac intent", async () => {
  const h = harness({ env: MAS_ON });
  const intentId = await openMacIntent(h);
  h.rc.add(ALICE, "mac_col_2999", {
    id: "rc_mac_2",
    store_transaction_id: "mas-tx-2",
    store: "play_store",
  });
  const res = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "mas-tx-2",
  });
  assertEquals([res.status, res.body.code], [409, "store_mismatch"]);
  assertEquals(h.ledger.purchases.length, 0);
  // A phone purchase of the col_ id never satisfies a Mac intent.
  h.rc.add(ALICE, "col_2999", {
    id: "rc_phone",
    store_transaction_id: "phone-tx",
    store: "app_store",
  });
  const phone = await h.call({
    action: "claim",
    intent_id: intentId,
    transaction_id: "phone-tx",
  });
  assertEquals([phone.status, phone.body], [202, { pending: true }]);
});

Deno.test("mas claim: sandbox rules apply as on the phone", async () => {
  for (const [uid, ok] of [[ALICE, false], [TESTER, true]] as const) {
    const h = harness({ env: MAS_ON });
    const intentId = await openMacIntent(h, "najdorf-files", uid);
    h.rc.add(uid, "mac_col_2999", {
      id: `rc_sb_${uid}`,
      store_transaction_id: `mas-sb-${uid}`,
      store: "mac_app_store",
      is_sandbox: true,
    });
    const res = await h.call({
      action: "claim",
      intent_id: intentId,
      transaction_id: `mas-sb-${uid}`,
    }, uid);
    if (ok) {
      assertEquals(res.status, 200);
      assert(h.ledger.purchases[0].expires_at);
    } else {
      assertEquals([res.status, res.body.code], [403, "sandbox_rejected"]);
      assertEquals(h.ledger.purchases[0].revoke_reason, "sandbox_rejected");
    }
  }
});

Deno.test("mas reconcile: Mac transactions go to Mac intents; mismatched stores are skipped", async () => {
  const h = harness({ env: MAS_ON });
  await openMacIntent(h);
  h.rc.add(ALICE, "mac_col_2999", {
    id: "rc_mac_r",
    store_transaction_id: "mas-r-1",
    store: "mac_app_store",
  });
  // Neither of these is a real Mac or phone collection purchase.
  h.rc.add(ALICE, "mac_col_0999", {
    id: "rc_wrong_1",
    store_transaction_id: "wrong-1",
    store: "play_store",
  });
  h.rc.add(ALICE, "col_0999", {
    id: "rc_wrong_2",
    store_transaction_id: "wrong-2",
    store: "mac_app_store",
  });
  const res = await h.call({ action: "reconcile", channel: "mac_app_store" });
  assertEquals(res.status, 200);
  assertEquals(res.body.granted.map((c: { slug: string }) => c.slug), [
    "najdorf-files",
  ]);
  assertEquals(res.body.credits, 0);
  assertEquals(h.ledger.purchases.length, 1);
  assertEquals(
    [h.ledger.purchases[0].provider, h.ledger.purchases[0].product_id],
    ["mac_app_store", "mac_col_2999"],
  );
  const again = await h.call({ action: "reconcile", channel: "mac_app_store" });
  assertEquals(again.body, { granted: [], credits: 0 });
});

Deno.test("mas reconcile: a Mac purchase with no intent waits as a Mac credit", async () => {
  const h = harness({ env: MAS_ON });
  h.rc.add(ALICE, "mac_col_2999", {
    id: "rc_mac_c",
    store_transaction_id: "mas-c-1",
    store: "mac_app_store",
  });
  // A phone reconcile records the reader's Mac purchase too: it is their money.
  // It does not count it: no phone intent can spend a Mac credit.
  const res = await h.call({ action: "reconcile", channel: "app_store" });
  assertEquals(res.body, { granted: [], credits: 0 });
  const row = h.ledger.purchases[0];
  assertEquals([row.status, row.provider, row.product_id], [
    "credit",
    "mac_app_store",
    "mac_col_2999",
  ]);
  // The Mac edition sees it as its own credit.
  const mac = await h.call({ action: "reconcile", channel: "mac_app_store" });
  assertEquals(mac.body, { granted: [], credits: 1 });
});

Deno.test("mas reconcile: phone credits count on the phone only", async () => {
  const h = harness({ env: MAS_ON });
  h.rc.add(ALICE, "col_2999", {
    id: "rc_phone_c",
    store_transaction_id: "ios-c-1",
    store: "app_store",
  });
  for (const channel of ["app_store", "play_store"]) {
    const res = await h.call({ action: "reconcile", channel });
    assertEquals(res.body, { granted: [], credits: 1 }, channel);
  }
  const mac = await h.call({ action: "reconcile", channel: "mac_app_store" });
  assertEquals(mac.body, { granted: [], credits: 0 });
});

Deno.test("mas: unknown channels are still refused", async () => {
  const h = harness({ env: MAS_ON });
  for (const action of ["intent", "reconcile"]) {
    for (const channel of ["stripe", "MAC_APP_STORE", "mac"]) {
      const res = await h.call({
        action,
        collection: "najdorf-files",
        channel,
      });
      assertEquals([res.status, res.body.code], [400, "invalid_channel"]);
    }
  }
});
