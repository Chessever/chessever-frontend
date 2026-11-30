import { assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1";
import {
  paymentIntentView,
  sessionView,
  STRIPE_API_VERSION,
  stripeClient,
  stripeGateway,
} from "./stripe_client.ts";
import { stripeSignature } from "./collection_test_fakes.ts";

Deno.test("stripe: the API version stays pinned to the desktop copy", () => {
  assertEquals(STRIPE_API_VERSION, "2024-12-18.acacia");
});

Deno.test("stripe: no key, no client", () => {
  assertThrows(() => stripeClient(""), Error, "STRIPE_SECRET_KEY");
});

Deno.test("stripe: session view keeps only what the rules read", () => {
  const view = sessionView({
    id: "cs_1",
    url: "https://checkout.stripe.com/c/pay/cs_1",
    client_reference_id: "u",
    livemode: true,
    status: "complete",
    payment_status: "paid",
    amount_total: 2999,
    currency: "EUR",
    metadata: { purchase_kind: "collection", n: 3 },
    payment_intent: { id: "pi_1" },
    customer: "cus_1",
    expires_at: 1,
    line_items: { data: [{ price: { lookup_key: "col_2999" } }, {}] },
  });
  assertEquals(view.currency, "eur");
  assertEquals(view.metadata, { purchase_kind: "collection" });
  assertEquals(view.payment_intent, "pi_1");
  assertEquals(view.lookup_keys, ["col_2999"]);
});

Deno.test("stripe: payment intent view reads the charge and its balance", () => {
  const view = paymentIntentView({
    id: "pi_1",
    metadata: { purchase_kind: "collection" },
    latest_charge: {
      id: "ch_1",
      amount: 2999,
      amount_refunded: 0,
      refunded: false,
      disputed: false,
      balance_transaction: {
        amount: 2999,
        fee: 117,
        net: 2882,
        currency: "USD",
      },
    },
  });
  assertEquals(view.latest_charge?.balance, {
    amount: 2999,
    fee: 117,
    net: 2882,
    currency: "usd",
  });
  assertEquals(paymentIntentView({ id: "pi_2" }).latest_charge, null);
});

Deno.test("stripe: webhook signatures are verified", async () => {
  const gateway = stripeGateway(stripeClient("sk_test_offline"));
  const body = JSON.stringify({
    id: "evt_1",
    object: "event",
    type: "charge.refunded",
    livemode: true,
    data: { object: { id: "ch_1" } },
  });
  const secret = "whsec_test_only";
  const event = await gateway.verifyEvent(
    body,
    await stripeSignature(body, secret),
    secret,
  );
  assertEquals(event.id, "evt_1");
  await assertRejects(async () =>
    gateway.verifyEvent(
      body,
      await stripeSignature(body, "whsec_other"),
      secret,
    )
  );
  await assertRejects(async () =>
    gateway.verifyEvent(
      body,
      await stripeSignature(body, secret, Math.floor(Date.now() / 1000) - 3600),
      secret,
    )
  );
  await assertRejects(() => gateway.verifyEvent(body, "", secret));
});
