import { assert, assertEquals, assertMatch, assertStringIncludes } from "jsr:@std/assert@1";
import {
  buyerEmail,
  cardFront,
  escapeHtml,
  makeClaimToken,
  makeGiftCode,
  normalizeGiftCode,
  recipientEmail,
  validateGiftInput,
} from "./lib.ts";

const NOW = new Date("2026-12-06T12:00:00Z");
const base = {
  tier: 1,
  currency: "usd",
  buyer_name: "Alex",
  recipient_name: "Sam",
  recipient_email: "Sam@Example.com",
  message: "Merry Christmas!",
  deliver_at: "2026-12-25T08:00:00-05:00",
  deliver_timezone: "America/New_York",
};

Deno.test("a valid gift is normalised", () => {
  const r = validateGiftInput(base, NOW);
  assert(r.ok);
  assertEquals(r.value.recipient_email, "sam@example.com");
  assertEquals(r.value.deliver_at.toISOString(), "2026-12-25T13:00:00.000Z");
  assertEquals(r.value.deliver_timezone, "America/New_York");
  assertEquals(r.value.buyer_email, null);
});

Deno.test("bad input names its field", () => {
  for (const [field, value] of [
    ["recipient_email", "not-an-email"],
    ["recipient_name", ""],
    ["buyer_name", "x".repeat(81)],
    ["message", "x".repeat(301)],
    ["deliver_at", "2028-01-01T00:00:00Z"],
    ["deliver_at", "yesterday-ish"],
  ] as const) {
    const r = validateGiftInput({ ...base, [field]: value }, NOW);
    assert(!r.ok, `${field}=${value}`);
    assertEquals(r.field, field);
  }
  const tier = validateGiftInput({ ...base, tier: 4 }, NOW);
  assert(!tier.ok);
  assertEquals(tier.error, "invalid_tier");
});

Deno.test("a time in the past means now; an unknown zone is dropped", () => {
  const r = validateGiftInput({ ...base, deliver_at: "2026-12-01T00:00:00Z", deliver_timezone: "Mars/Olympus" }, NOW);
  assert(r.ok);
  assertEquals(r.value.deliver_at.getTime(), NOW.getTime());
  assertEquals(r.value.deliver_timezone, null);
});

Deno.test("names are one line; messages keep their line breaks", () => {
  const r = validateGiftInput({ ...base, buyer_name: "Alex\nBcc: x@y.z", message: "Line one\r\nLine two" }, NOW);
  assert(r.ok);
  assertEquals(r.value.buyer_name, "Alex Bcc: x@y.z");
  assertEquals(r.value.message, "Line one\nLine two");
});

Deno.test("codes are readable and round-trip however they are typed", () => {
  for (let i = 0; i < 200; i++) {
    const code = makeGiftCode();
    assertMatch(code, /^[2-9A-HJKMNP-Z]{4}-[2-9A-HJKMNP-Z]{4}-[2-9A-HJKMNP-Z]{4}$/);
    assertEquals(normalizeGiftCode(code.toLowerCase().replace(/-/g, " ")), code);
  }
  assertEquals(normalizeGiftCode("O0O0-1111-IIII"), null);
  assertEquals(normalizeGiftCode("ABC"), null);
});

Deno.test("claim tokens are 32 url-safe characters", () => {
  const token = makeClaimToken();
  assertEquals(token.length, 32);
  assertMatch(token, /^[A-Za-z0-9_-]+$/);
  assert(makeClaimToken() !== token);
});

Deno.test("buyer words are escaped and never reach the {{name}} template", () => {
  assertEquals(escapeHtml(`<b>"Hi" & {{name}}</b>`), "&lt;b&gt;&quot;Hi&quot; &amp; &#123;&#123;name}}&lt;/b&gt;");
  const gift = {
    code: "KNGT-7Q4F-X2M9",
    claim_token: "t".repeat(32),
    buyer_name: "Alex <script>",
    recipient_name: "Sam",
    message: "Hello {{name}}\n<img src=x>",
    deliver_at: new Date("2026-12-25T13:00:00Z"),
    deliver_timezone: "America/New_York",
  };
  const email = recipientEmail(gift);
  assert(!email.html.includes("<script>"));
  assert(!email.html.includes("<img src=x>"));
  assert(!email.html.includes("{{"));
  assert(!email.text.includes("{{"));
  assertStringIncludes(email.html, "https://chessever.com/gift/claim?t=" + "t".repeat(32));
  const withEmail = recipientEmail({ ...gift, email_token: "e".repeat(32) });
  assertStringIncludes(withEmail.html, "claim?t=" + "t".repeat(32) + "&amp;e=" + "e".repeat(32));
  assertStringIncludes(email.html, "KNGT-7Q4F-X2M9");
  assertStringIncludes(email.html, "Hello &#123;&#123;name}}<br>&lt;img src=x&gt;");
  assertEquals(email.subject, "Alex <script> gave you a year of ChessEver Premium");
});

Deno.test("the buyer's email says when, in the zone they picked", () => {
  const gift = {
    code: "KNGT-7Q4F-X2M9",
    claim_token: "t".repeat(32),
    buyer_name: "Alex",
    recipient_name: "Sam",
    message: "",
    deliver_at: new Date("2026-12-25T13:00:00Z"),
    deliver_timezone: "America/New_York",
  };
  const later = buyerEmail(gift, NOW);
  assertStringIncludes(later.subject, "Friday, December 25");
  assertStringIncludes(later.subject, "8:00");
  // The buyer's copy never carries the recipient's sign-in token.
  const withToken = buyerEmail({ ...gift, email_token: "e".repeat(32) }, NOW);
  assert(!withToken.html.includes("e".repeat(32)));
  assert(!withToken.text.includes("e".repeat(32)));
  const now = buyerEmail({ ...gift, deliver_at: NOW }, NOW);
  assertEquals(now.subject, "Your gift for Sam is on its way");
});

Deno.test("the card's front follows the arrival day in the receiver's zone", () => {
  assertEquals(cardFront(new Date("2026-12-25T13:00:00Z"), "America/New_York"), "christmas");
  assertEquals(cardFront(new Date("2026-12-28T20:00:00Z"), "Asia/Tokyo"), "new-year");
  assertEquals(cardFront(new Date("2026-12-28T20:00:00Z"), "America/New_York"), "christmas");
  assertEquals(cardFront(new Date("2027-01-08T12:00:00Z"), null), "king");
});
