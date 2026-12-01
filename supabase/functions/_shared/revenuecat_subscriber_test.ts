import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import {
  collectionProviderFor,
  findNonSubscription,
  parseSubscriber,
  pinnedRevenueCatKey,
  rcStoreToProvider,
  revenueCatSubscriberClient,
  RevenueCatUnavailable,
} from "./revenuecat_subscriber.ts";

const env = (values: Record<string, string>) => (name: string) => values[name];

Deno.test("revenuecat: one pinned key, in contract order", () => {
  assertEquals(
    pinnedRevenueCatKey(env({
      REVENUECAT_SECRET_KEY: "sk_pinned",
      REVENUECAT_API_KEYS: "sk_a,sk_b",
      REVENUECAT_API_KEY: "sk_single",
    })),
    "sk_pinned",
  );
  assertEquals(
    pinnedRevenueCatKey(env({
      REVENUECAT_API_KEYS: " , sk_a ,sk_b",
      REVENUECAT_API_KEY: "sk_single",
    })),
    "sk_a",
  );
  assertEquals(
    pinnedRevenueCatKey(env({ REVENUECAT_API_KEY: "sk_single" })),
    "sk_single",
  );
  assertEquals(pinnedRevenueCatKey(env({})), null);
});

Deno.test("revenuecat: stores map to ledger providers", () => {
  assertEquals(rcStoreToProvider("APP_STORE"), "app_store");
  assertEquals(rcStoreToProvider("play_store"), "play_store");
  assertEquals(rcStoreToProvider("MAC_APP_STORE"), "mac_app_store");
  assertEquals(rcStoreToProvider("stripe"), "stripe");
  assertEquals(rcStoreToProvider("promotional"), null);
  assertEquals(rcStoreToProvider(undefined), null);
});

const payload = {
  subscriber: {
    non_subscriptions: {
      col_2999: [
        {
          id: "rc_1",
          store_transaction_id: "2000000111",
          purchase_date: "2026-12-01T10:00:00Z",
          store: "app_store",
          is_sandbox: false,
        },
        { id: "", store_transaction_id: "broken" },
      ],
      web_lifetime: "not a list",
    },
  },
};

Deno.test("revenuecat: matching by store id or RevenueCat id", () => {
  const subscriber = parseSubscriber(payload);
  assertEquals(subscriber?.non_subscriptions.col_2999.length, 1);
  assertEquals(
    findNonSubscription(subscriber, "col_2999", "2000000111")?.id,
    "rc_1",
  );
  assertEquals(
    findNonSubscription(subscriber, "col_2999", "rc_1")?.store_transaction_id,
    "2000000111",
  );
  assertEquals(findNonSubscription(subscriber, "col_2999", "other"), null);
  // The same id under another product never matches.
  assertEquals(findNonSubscription(subscriber, "col_1999", "rc_1"), null);
  assertEquals(parseSubscriber({}), null);
});

Deno.test("revenuecat: the client sends the pinned key and reads 404 as none", async () => {
  let auth = "";
  let url = "";
  const client = revenueCatSubscriberClient({
    key: "sk_pinned",
    fetcher: (input, init) => {
      url = String(input);
      auth = new Headers(init?.headers).get("Authorization") ?? "";
      return Promise.resolve(Response.json(payload));
    },
  });
  const subscriber = await client("user/1");
  assertEquals(auth, "Bearer sk_pinned");
  assertEquals(url, "https://api.revenuecat.com/v1/subscribers/user%2F1");
  assertEquals(subscriber?.non_subscriptions.col_2999[0].id, "rc_1");

  const none = revenueCatSubscriberClient({
    key: "k",
    fetcher: () => Promise.resolve(new Response("{}", { status: 404 })),
  });
  assertEquals(await none("u"), null);
});

Deno.test("revenuecat: failures and a missing key are unavailable, not empty", async () => {
  await assertRejects(
    () =>
      revenueCatSubscriberClient({
        key: "k",
        fetcher: () => Promise.resolve(new Response("", { status: 500 })),
      })("u"),
    RevenueCatUnavailable,
  );
  await assertRejects(
    () =>
      revenueCatSubscriberClient({
        key: "k",
        fetcher: () => Promise.reject(new TypeError("network")),
      })("u"),
    RevenueCatUnavailable,
  );
  await assertRejects(
    () => revenueCatSubscriberClient({ key: null })("u"),
    RevenueCatUnavailable,
  );
});

Deno.test("a mac_col_ purchase is the Mac App Store's whichever label RevenueCat gives it", () => {
  // RevenueCat keeps the Mac edition as an App Store app.
  assertEquals(
    collectionProviderFor("app_store", "mac_col_2999"),
    "mac_app_store",
  );
  assertEquals(
    collectionProviderFor("APP_STORE", "mac_col_2999"),
    "mac_app_store",
  );
  assertEquals(
    collectionProviderFor("mac_app_store", "mac_col_2999"),
    "mac_app_store",
  );
  // Phone products keep their store, byte for byte.
  assertEquals(collectionProviderFor("app_store", "col_2999"), "app_store");
  assertEquals(collectionProviderFor("PLAY_STORE", "col_2999"), "play_store");
  assertEquals(
    collectionProviderFor("play_store", "mac_col_2999"),
    "play_store",
  );
  assertEquals(collectionProviderFor("stripe", "col_2999"), "stripe");
  assertEquals(collectionProviderFor("amazon", "col_2999"), null);
});
