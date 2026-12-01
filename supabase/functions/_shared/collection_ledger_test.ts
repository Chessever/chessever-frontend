import { assertEquals } from "jsr:@std/assert@1";
import { createClient } from "npm:@supabase/supabase-js@2.39.0";
import { supabaseCollectionLedger } from "./collection_ledger.ts";

// The real ledger against a recording fetch: pins the RPC argument names the
// migration declares and the PostgREST filters the reads send.
type Seen = { method: string; url: URL; body: unknown };

function ledger(answer: (seen: Seen) => Response) {
  const seen: Seen[] = [];
  const fetcher: typeof fetch = async (input, init) => {
    const request = new Request(input, init);
    const text = await request.text();
    const entry = {
      method: request.method,
      url: new URL(request.url),
      body: text ? JSON.parse(text) : null,
    };
    seen.push(entry);
    return answer(entry);
  };
  const admin = createClient("https://db.test", "service-role", {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { fetch: fetcher },
  });
  return {
    seen,
    ledger: supabaseCollectionLedger(
      admin,
      () => new Date("2026-12-01T12:00:00.000Z"),
    ),
  };
}

Deno.test("ledger: RPC names and argument names match the migration", async () => {
  const { seen, ledger: l } = ledger(() =>
    Response.json({ outcome: "inserted", purchase: { id: "p" } })
  );
  await l.recordPurchase({
    user_ref: "u",
    provider: "app_store",
    status: "active",
  }, "credit");
  await l.openIntent({
    user_id: "u",
    collection_id: "c",
    collection_slug: "s",
    collection_title: null,
    author_user_id: null,
    author_ref: null,
    product_id: "col_0999",
    price_tier: 1,
    price_kind: "full",
    channel: "app_store",
  }, false);
  await l.storeReversal({ store_transaction_id: "t" }, "REFUND");
  await l.stripeReversal("pi_1", "disputed", "dispute", {});
  assertEquals(
    seen.map((s) => [s.method, s.url.pathname, Object.keys(s.body as object)]),
    [
      ["POST", "/rest/v1/rpc/collection_record_purchase", [
        "p_row",
        "p_on_owned",
      ]],
      ["POST", "/rest/v1/rpc/collection_open_intent", [
        "p_intent",
        "p_allow_sandbox",
      ]],
      ["POST", "/rest/v1/rpc/collection_store_reversal", ["p_row", "p_reason"]],
      ["POST", "/rest/v1/rpc/collection_stripe_reversal", [
        "p_payment_intent",
        "p_event",
        "p_reason",
        "p_row",
      ]],
    ],
  );
});

Deno.test("ledger: reads quote store ids and timestamps", async () => {
  const { seen, ledger: l } = ledger(() => Response.json([]));
  assertEquals(await l.purchaseByStoreIds("GPA.33,4(5)", "rc_1"), null);
  assertEquals(
    seen[0].url.searchParams.get("or"),
    '(store_transaction_id.eq."GPA.33,4(5)",rc_transaction_id.eq."rc_1")',
  );
  assertEquals(await l.purchaseByStoreIds(null, null), null);
  assertEquals(seen.length, 1);
  await l.usableCredit("u", "col_0999", false);
  const credit = seen[1].url.searchParams;
  assertEquals(
    credit.get("or"),
    '(expires_at.is.null,expires_at.gt."2026-12-01T12:00:00.000Z")',
  );
  assertEquals(credit.get("is_sandbox"), "eq.false");
  assertEquals(credit.get("status"), "eq.credit");
  assertEquals(await l.owns("u", "c"), false);
  assertEquals(seen[2].url.pathname, "/rest/v1/user_collection_ownership");
});

Deno.test("ledger: premium eligibility reads active subscriptions only", async () => {
  for (
    const [rows, expected] of [
      [[{ current_period_end: "2027-01-01T00:00:00Z" }], true],
      [[{ current_period_end: null }], true],
      [[{ current_period_end: "2026-11-01T00:00:00Z" }], false],
      [[], false],
    ] as const
  ) {
    const { seen, ledger: l } = ledger(() => Response.json(rows));
    assertEquals(await l.premiumEligible("u"), expected);
    assertEquals(seen[0].url.pathname, "/rest/v1/subscriptions");
    assertEquals(seen[0].url.searchParams.get("status"), "eq.active");
  }
});

Deno.test("ledger: permanent-user lookup", async () => {
  const uid = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
  const permanent = ledger(() => Response.json({ id: uid }));
  assertEquals(await permanent.ledger.userIsPermanent(uid), true);
  assertEquals(
    permanent.seen[0].url.pathname,
    `/auth/v1/admin/users/${uid}`,
  );
  const anonymous = ledger(() =>
    Response.json({ id: uid, is_anonymous: true })
  );
  assertEquals(await anonymous.ledger.userIsPermanent(uid), false);
  const missing = ledger(() =>
    Response.json({ code: 404, msg: "User not found" }, { status: 404 })
  );
  assertEquals(await missing.ledger.userIsPermanent(uid), null);
});
