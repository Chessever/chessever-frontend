// Who may open a gift, driven through the function's own routes with a fake
// Auth and database behind it.
import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";

const TOKEN = "t".repeat(32);
const users: Record<string, unknown> = {
  google: { id: "u-google", app_metadata: { providers: ["google"] } },
  linked: { id: "u-linked", app_metadata: { providers: ["email", "apple"] } },
  email: { id: "u-email", app_metadata: { providers: ["email"] } },
  guest: { id: "u-guest", is_anonymous: true, app_metadata: {} },
};
let gift = { status: "paid", claimed_by: null as string | null };
const calls: string[] = [];

function reply(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
}

globalThis.fetch = (async (input: Request | URL | string, init?: RequestInit) => {
  const req = new Request(input, init);
  const url = new URL(req.url);
  calls.push(`${req.method} ${url.pathname}`);
  if (url.pathname === "/auth/v1/user") {
    const user = users[(req.headers.get("authorization") ?? "").replace("Bearer ", "")];
    return user ? reply(user) : reply({ message: "bad jwt" }, 401);
  }
  if (url.pathname === "/rest/v1/rpc/gift_claim") {
    // The rules of gift_claim() that matter here: one winner, and its owner may ask again.
    const { p_user } = await req.json();
    if (gift.status === "claimed" && gift.claimed_by !== p_user) return reply({ message: "gift_already_claimed" }, 400);
    gift = { status: "claimed", claimed_by: p_user };
    return reply({ starts_at: "2026-12-25T08:00:00Z", ends_at: "2027-12-25T08:00:00Z" });
  }
  if (url.pathname === "/rest/v1/gift_subscriptions") {
    return reply({ ...gift, claim_token: TOKEN, email_token: "e".repeat(32), recipient_email: "sam@example.com", buyer_name: "Alex", recipient_name: "Sam", message: "", deliver_at: "2026-12-25T08:00:00Z", deliver_timezone: null, starts_at: null, ends_at: null });
  }
  return reply({ message: `unexpected ${url.pathname}` }, 500);
}) as typeof fetch;

Deno.env.set("SUPABASE_URL", "https://fake.test");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "fake");
let handler: (req: Request) => Promise<Response>;
const serve = Deno.serve;
Object.defineProperty(Deno, "serve", { value: (fn: typeof handler) => (handler = fn), configurable: true });
await import("./index.ts");
Object.defineProperty(Deno, "serve", { value: serve, configurable: true });

async function post(path: string, body: unknown, as?: string) {
  const res = await handler(
    new Request(`https://fake.test/gift/${path}`, {
      method: "POST",
      headers: as ? { authorization: `Bearer ${as}` } : {},
      body: JSON.stringify(body),
    }),
  );
  return { status: res.status, body: await res.json() };
}

function reset() {
  gift = { status: "paid", claimed_by: null };
  calls.length = 0;
}

Deno.test("a gift opens into a Google or Apple account, also one that began with an email", async () => {
  for (const [who, id] of [["google", "u-google"], ["linked", "u-linked"]]) {
    reset();
    const opened = await post("claim", { token: TOKEN }, who);
    assertEquals([opened.status, gift.claimed_by], [200, id]);
  }
});

Deno.test("no gift opens into an account the apps cannot sign in to", async () => {
  for (const [who, status, error] of [["email", 409, "needs_provider"], ["guest", 409, "needs_provider"], ["nobody", 401, "unauthenticated"]] as const) {
    reset();
    assertEquals(await post("claim", { token: TOKEN }, who), { status, body: { error } });
    assertEquals(gift.status, "paid");
  }
});

Deno.test("an opened gift stays with its owner, who may open the link again", async () => {
  reset();
  const [first, second] = await Promise.all([post("claim", { token: TOKEN }, "google"), post("claim", { token: TOKEN }, "linked")]);
  assertEquals([first.status, second.status].sort(), [200, 409]);
  const owner = gift.claimed_by === "u-google" ? "google" : "linked";
  assertEquals((await post("claim", { token: TOKEN }, owner)).status, 200);
});

Deno.test("a link from an email signs nobody in, before or after the gift is opened", async () => {
  for (const status of ["paid", "claimed"]) {
    reset();
    gift.status = status;
    const res = await post("email-sign-in", { token: TOKEN, email_token: "e".repeat(32) });
    assertEquals(res, { status: 410, body: { error: "sign_in_failed" } });
    // It never even asks Auth or the database.
    assertEquals(calls, []);
  }
});

Deno.test("the card shows what the page needs and not the reader's address", async () => {
  reset();
  const res = await handler(new Request(`https://fake.test/gift/card?t=${TOKEN}`));
  const text = await res.text();
  assertStringIncludes(text, '"deliver_at"');
  assertEquals(/sam@example\.com|email_token|eeee/.test(text), false);
});
