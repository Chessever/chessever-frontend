// The collection branch through the deployed entrypoint, with every outbound
// request intercepted: it must return before the subscription sync, never
// touch the affiliate ledger, and record payment analytics exactly once.
let handleWebhook: (request: Request) => Promise<Response>;
const originalServe = Deno.serve;
try {
  Deno.serve = ((handler: typeof handleWebhook) => {
    handleWebhook = handler;
  }) as typeof Deno.serve;
  await import("./index.ts");
} finally {
  Deno.serve = originalServe;
}

const userId = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
type Call = { path: string; method: string; body: unknown };

function equal(actual: unknown, expected: unknown) {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(
      `Expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`,
    );
  }
}

async function deliver(
  event: Record<string, unknown>,
  options: { rpcFails?: boolean; anonymous?: boolean } = {},
) {
  const environment = {
    SUPABASE_URL: "https://webhook.test",
    SUPABASE_SERVICE_ROLE_KEY: "test-only-service-key",
    PAYMENT_ANALYTICS_TOKEN: "test-only-reporting-token",
    REVENUECAT_WEBHOOK_AUTH: "test-only-webhook-secret",
    REVENUECAT_SYNC_TOKEN: "test-only-sync-secret",
  };
  const previous = new Map<string, string | undefined>();
  for (const [key, value] of Object.entries(environment)) {
    previous.set(key, Deno.env.get(key));
    Deno.env.set(key, value);
  }
  const calls: Call[] = [];
  const originalFetch = globalThis.fetch;
  const originalTimeout = globalThis.setTimeout;
  const originalInterval = globalThis.setInterval;
  const timers = new Set<number>();
  globalThis.setTimeout = ((
    callback: (...args: unknown[]) => void,
    delay?: number,
    ...args: unknown[]
  ) => {
    const id = originalTimeout(callback, delay, ...args);
    timers.add(id);
    return id;
  }) as typeof setTimeout;
  globalThis.setInterval = ((
    callback: (...args: unknown[]) => void,
    delay?: number,
    ...args: unknown[]
  ) => {
    const id = originalInterval(callback, delay, ...args);
    timers.add(id);
    return id;
  }) as typeof setInterval;
  globalThis.fetch = (input, init) => {
    const url = new URL(input instanceof Request ? input.url : String(input));
    const method = (init as { method?: string } | undefined)?.method ?? "GET";
    const raw = (init as { body?: unknown } | undefined)?.body;
    const body = typeof raw === "string" ? JSON.parse(raw) : null;
    calls.push({ path: url.pathname, method, body });
    if (url.pathname === "/functions/v1/payment-analytics") {
      return Promise.resolve(Response.json({ status: "queued" }));
    }
    if (url.pathname === `/auth/v1/admin/users/${userId}`) {
      return Promise.resolve(
        Response.json({ id: userId, is_anonymous: options.anonymous === true }),
      );
    }
    if (
      url.pathname === "/rest/v1/collection_purchases" ||
      url.pathname === "/rest/v1/collection_purchase_intents"
    ) return Promise.resolve(Response.json([]));
    if (url.pathname === "/rest/v1/rpc/collection_record_purchase") {
      if (options.rpcFails) {
        return Promise.resolve(
          Response.json({ message: "database unavailable" }, { status: 503 }),
        );
      }
      return Promise.resolve(Response.json({
        outcome: "inserted",
        purchase: { id: "p1", status: "credit" },
      }));
    }
    if (url.pathname === "/rest/v1/rpc/collection_store_reversal") {
      return Promise.resolve(Response.json({
        outcome: "tombstone",
        purchase: { id: "p2", status: "refunded" },
      }));
    }
    throw new Error(`Unexpected request: ${method} ${url}`);
  };
  try {
    const response = await handleWebhook(
      new Request("https://webhook.test", {
        method: "POST",
        headers: {
          "content-type": "application/json",
          authorization: environment.REVENUECAT_WEBHOOK_AUTH,
        },
        body: JSON.stringify({
          event: {
            id: "test-only-event",
            app_user_id: userId,
            environment: "PRODUCTION",
            store: "APP_STORE",
            type: "NON_RENEWING_PURCHASE",
            product_id: "col_2999",
            transaction_id: "2000000001",
            purchased_at_ms: Date.parse("2026-12-01T12:00:00Z"),
            price: 29.99,
            currency: "USD",
            ...event,
          },
        }),
      }),
    );
    return { status: response.status, body: await response.json(), calls };
  } finally {
    await new Promise((resolve) => originalTimeout(resolve, 0));
    for (const id of timers) {
      clearTimeout(id);
      clearInterval(id);
    }
    globalThis.setTimeout = originalTimeout;
    globalThis.setInterval = originalInterval;
    globalThis.fetch = originalFetch;
    for (const [key, value] of previous) {
      if (value === undefined) Deno.env.delete(key);
      else Deno.env.set(key, value);
    }
  }
}

const touched = (calls: Call[], fragment: string) =>
  calls.filter((call) => call.path.includes(fragment));

Deno.test("collection purchase: ledger only, no subscription sync, no affiliate, analytics once", async () => {
  const result = await deliver({});
  equal(result.status, 200);
  equal(result.body.message, "Collection purchase recorded");
  equal(touched(result.calls, "revenuecat-sync").length, 0);
  equal(touched(result.calls, "affiliate").length, 0);
  equal(touched(result.calls, "rpc/collection_record_purchase").length, 1);
  const analytics = touched(result.calls, "payment-analytics");
  equal(analytics.length, 1);
  const recorded = (analytics[0].body as { event: Record<string, unknown> })
    .event;
  equal(recorded.event_key, "revenuecat:test-only-event");
  equal(recorded.event_name, "purchase");
  equal(recorded.user_id, userId);
});

Deno.test("collection refund: tombstone through the branch, analytics once", async () => {
  const result = await deliver({
    type: "CANCELLATION",
    cancel_reason: "REFUND",
  });
  equal(result.status, 200);
  equal(result.body.outcome, "tombstone");
  equal(touched(result.calls, "revenuecat-sync").length, 0);
  equal(touched(result.calls, "affiliate").length, 0);
  const analytics = touched(result.calls, "payment-analytics");
  equal(analytics.length, 1);
  equal(
    (analytics[0].body as { event: Record<string, unknown> }).event.event_name,
    "refund",
  );
});

Deno.test("collection ledger failure: 500 for RevenueCat to retry, no analytics", async () => {
  const result = await deliver({}, { rpcFails: true });
  equal(result.status, 500);
  equal(touched(result.calls, "payment-analytics").length, 0);
  equal(touched(result.calls, "revenuecat-sync").length, 0);
});

Deno.test("anonymous account: skipped with 200, nothing written", async () => {
  const result = await deliver({}, { anonymous: true });
  equal(result.status, 200);
  equal(touched(result.calls, "rpc/").length, 0);
  equal(touched(result.calls, "payment-analytics").length, 0);
});

Deno.test("mac collection purchase: MAC_APP_STORE mac_ ids take the same branch", async () => {
  const result = await deliver({
    store: "MAC_APP_STORE",
    product_id: "mac_col_2999",
    transaction_id: "mas-2000000001",
  });
  equal(result.status, 200);
  equal(result.body.message, "Collection purchase recorded");
  equal(touched(result.calls, "revenuecat-sync").length, 0);
  equal(touched(result.calls, "affiliate").length, 0);
  const record = touched(result.calls, "rpc/collection_record_purchase");
  equal(record.length, 1);
  const row = (record[0].body as { p_row: Record<string, unknown> }).p_row;
  equal(
    [row.provider, row.product_id, row.price_tier, row.store_transaction_id],
    ["mac_app_store", "mac_col_2999", 3, "mas-2000000001"],
  );
  equal(touched(result.calls, "payment-analytics").length, 1);
});
