import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import {
  authorUserId,
  collectionEnv,
  type CommerceCollection,
  gamebaseCommerceClient,
  GamebaseUnavailable,
  isPaidMode,
  isRevenueCatChannel,
  isSalesChannel,
  isStoreChannel,
  offerPrices,
  parseCommerceCollection,
  premiumIncluded,
  priceKindFor,
  salesOpen,
} from "./collection_commerce.ts";

const offer = (
  fields: Partial<CommerceCollection> = {},
): CommerceCollection => ({
  id: "c1",
  slug: "book",
  title: "Book",
  kind: "book",
  coverUrl: null,
  status: "published",
  mode: "paid_discount",
  priceTier: 3,
  premiumPriceTier: 2,
  ownerUserId: null,
  ownerAuthProject: null,
  authorRef: "account:a",
  ...fields,
});

Deno.test("commerce: the client sends both keys and reads 404 as none", async () => {
  let headers = new Headers();
  let url = "";
  const lookup = gamebaseCommerceClient({
    base: "https://gb.test/",
    apiKey: "first-party",
    commerceKey: "commerce",
    fetcher: (input, init) => {
      url = String(input);
      headers = new Headers(init?.headers);
      return Promise.resolve(Response.json(offer()));
    },
  });
  assertEquals((await lookup("a b"))?.mode, "paid_discount");
  assertEquals(url, "https://gb.test/api/commerce/collections/a%20b");
  assertEquals(headers.get("X-API-Key"), "first-party");
  assertEquals(headers.get("X-Commerce-Key"), "commerce");

  const missing = gamebaseCommerceClient({
    base: "https://gb.test",
    apiKey: "k",
    commerceKey: "c",
    fetcher: () => Promise.resolve(new Response("", { status: 404 })),
  });
  assertEquals(await missing("x"), null);
});

Deno.test("commerce: outages and missing keys are unavailable", async () => {
  await assertRejects(
    () =>
      gamebaseCommerceClient({
        apiKey: "k",
        commerceKey: "c",
        fetcher: () => Promise.resolve(new Response("", { status: 503 })),
      })("x"),
    GamebaseUnavailable,
  );
  await assertRejects(
    () => gamebaseCommerceClient({ apiKey: "", commerceKey: "" })("x"),
    GamebaseUnavailable,
  );
});

Deno.test("commerce: unknown modes are never sold", () => {
  assertEquals(
    parseCommerceCollection({ id: "a", slug: "b", mode: "bogus" })?.mode,
    "premium",
  );
  assertEquals(parseCommerceCollection({ id: "a" }), null);
});

Deno.test("commerce: prices come only from valid ladder tiers", () => {
  assertEquals(offerPrices(offer())?.full.productId, "col_2999");
  assertEquals(offerPrices(offer())?.premium?.productId, "col_1999");
  assertEquals(
    offerPrices(offer({ mode: "paid", premiumPriceTier: null }))?.premium,
    null,
  );
  assertEquals(offerPrices(offer({ mode: "premium" })), null);
  assertEquals(offerPrices(offer({ priceTier: 41 })), null);
  assertEquals(offerPrices(offer({ premiumPriceTier: 3 })), null);
  assertEquals(offerPrices(offer({ premiumPriceTier: null })), null);
});

Deno.test("commerce: the Premium price only for paid_discount and eligible", () => {
  assertEquals(priceKindFor("paid_discount", true), "premium");
  assertEquals(priceKindFor("paid_discount", false), "full");
  assertEquals(priceKindFor("paid", true), "full");
});

Deno.test("commerce: premium_or_paid is a paid mode with one price (§11.1)", () => {
  assertEquals(
    parseCommerceCollection({ id: "a", slug: "b", mode: "premium_or_paid" })
      ?.mode,
    "premium_or_paid",
  );
  assertEquals(isPaidMode("premium_or_paid"), true);
  assertEquals(isPaidMode("premium"), false);
  const sold = offerPrices(
    offer({ mode: "premium_or_paid", premiumPriceTier: null }),
  );
  assertEquals(sold?.full.productId, "col_2999");
  assertEquals(sold?.premium, null);
  // A Premium price on it is malformed (gamebase's check refuses it): not sold.
  assertEquals(offerPrices(offer({ mode: "premium_or_paid" })), null);
  assertEquals(
    offerPrices(offer({ mode: "premium_or_paid", priceTier: null })),
    null,
  );
  // Everyone who buys it pays the one price.
  assertEquals(priceKindFor("premium_or_paid", true), "full");
  assertEquals(premiumIncluded("premium_or_paid", true), true);
  assertEquals(premiumIncluded("premium_or_paid", false), false);
  assertEquals(premiumIncluded("paid", true), false);
  assertEquals(premiumIncluded("paid_discount", true), false);
  assertEquals(
    salesOpen(
      offer({ mode: "premium_or_paid", premiumPriceTier: null }),
      "app_store",
      collectionEnv((name) =>
        name === "COLLECTION_SALES_CHANNELS" ? "app_store" : undefined
      ),
    ),
    true,
  );
});

Deno.test("commerce: env, sales channels and the payable author", () => {
  const env = collectionEnv((name) =>
    ({
      SUPABASE_URL: "https://oelbsuggrzyqwzmvidju.supabase.co",
      COLLECTION_SALES_CHANNELS: " app_store, stripe ,",
      COLLECTION_SANDBOX_USER_IDS: "AAAAAAAA-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
      COLLECTION_CHECKOUT_TOS_CONSENT: "true",
    } as Record<string, string>)[name]
  );
  assertEquals([...env.salesChannels], ["app_store", "stripe"]);
  assertEquals(env.projectRef, "oelbsuggrzyqwzmvidju");
  assertEquals(env.tosConsent, true);
  assertEquals(
    env.sandboxUserIds.has("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
    true,
  );
  assertEquals(env.storeSandboxOpen, false);
  assertEquals(
    collectionEnv((name) =>
      name === "COLLECTION_STORE_SANDBOX_OPEN" ? "true" : undefined
    ).storeSandboxOpen,
    true,
  );
  assertEquals(salesOpen(offer(), "app_store", env), true);
  assertEquals(salesOpen(offer(), "play_store", env), false);
  assertEquals(salesOpen(offer({ status: "draft" }), "app_store", env), false);
  assertEquals(salesOpen(offer({ mode: "premium" }), "app_store", env), false);
  const empty = collectionEnv(() => undefined);
  assertEquals(empty.salesChannels.size, 0);
  assertEquals(empty.tosConsent, false);

  const uid = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb";
  assertEquals(
    authorUserId(
      offer({ ownerUserId: uid, ownerAuthProject: "oelbsuggrzyqwzmvidju" }),
      env.projectRef,
    ),
    uid,
  );
  assertEquals(
    authorUserId(
      offer({ ownerUserId: uid, ownerAuthProject: "other" }),
      env.projectRef,
    ),
    null,
  );
});

Deno.test("commerce: the Mac App Store is a RevenueCat channel, closed until listed", () => {
  for (const channel of ["app_store", "play_store", "mac_app_store"]) {
    assertEquals(isRevenueCatChannel(channel), true, channel);
    assertEquals(isSalesChannel(channel), true, channel);
  }
  for (const channel of ["stripe", "share", "MAC_APP_STORE", "", null]) {
    assertEquals(isRevenueCatChannel(channel), false, String(channel));
  }
  // The phone-only guard is unchanged.
  assertEquals(isStoreChannel("mac_app_store"), false);
  assertEquals(isStoreChannel("app_store"), true);

  const phoneOnly = collectionEnv((name) =>
    ({ COLLECTION_SALES_CHANNELS: "app_store,play_store,stripe" } as Record<
      string,
      string
    >)[name]
  );
  assertEquals(salesOpen(offer(), "mac_app_store", phoneOnly), false);
  const withMac = collectionEnv((name) =>
    ({ COLLECTION_SALES_CHANNELS: "app_store,mac_app_store" } as Record<
      string,
      string
    >)[name]
  );
  assertEquals(salesOpen(offer(), "mac_app_store", withMac), true);
  assertEquals(
    salesOpen(offer({ status: "draft" }), "mac_app_store", withMac),
    false,
  );
});
