// Pure helpers for the `gift` Edge Function: input validation, codes and
// tokens, and the two emails. No I/O here, so gift/lib_test.ts can drive it.

export const SITE = "https://chessever.com";
export const GIFT_MONTHS = 12;
/** The farthest ahead a gift can be scheduled. */
export const MAX_SCHEDULE_DAYS = 365;
export const MESSAGE_MAX = 300;
export const NAME_MAX = 80;

/** Letters and digits nobody misreads in a handwritten card: no 0/O, 1/I/L. */
const CODE_ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ";

export interface GiftInput {
  tier: 1 | 2 | 3;
  currency: string;
  buyer_name: string;
  buyer_email: string | null;
  recipient_name: string;
  recipient_email: string;
  message: string;
  /** The instant the gift email goes out. */
  deliver_at: Date;
  /** IANA zone the buyer picked the time in, for display only. */
  deliver_timezone: string | null;
}

export type ValidationResult =
  | { ok: true; value: GiftInput }
  | { ok: false; error: string; field?: string };

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function cleanText(value: unknown, max: number, singleLine = false): string | null {
  if (typeof value !== "string") return null;
  // Collapse runs of spaces, keep line breaks (messages only), drop control chars.
  let text = value.replace(/\r\n?/g, "\n")
    .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, "");
  if (singleLine) text = text.replace(/\n/g, " ");
  text = text.replace(/[ \t]+/g, " ").replace(/\n{3,}/g, "\n\n").trim();
  if (text.length > max) return null;
  return text;
}

function cleanEmail(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const email = value.trim().toLowerCase();
  if (email.length > 254 || !EMAIL_RE.test(email)) return null;
  return email;
}

function validZone(value: unknown): string | null {
  if (typeof value !== "string" || value.length > 64) return null;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: value });
    return value;
  } catch {
    return null;
  }
}

export function validateGiftInput(body: Record<string, unknown>, now = new Date()): ValidationResult {
  const tier = body.tier;
  if (tier !== 1 && tier !== 2 && tier !== 3) return { ok: false, error: "invalid_tier" };
  const currency = typeof body.currency === "string" && /^[a-z]{3}$/.test(body.currency)
    ? body.currency
    : "usd";

  const buyerName = cleanText(body.buyer_name, NAME_MAX, true);
  if (!buyerName) return { ok: false, error: "invalid_field", field: "buyer_name" };
  const recipientName = cleanText(body.recipient_name, NAME_MAX, true);
  if (!recipientName) return { ok: false, error: "invalid_field", field: "recipient_name" };
  const recipientEmail = cleanEmail(body.recipient_email);
  if (!recipientEmail) return { ok: false, error: "invalid_field", field: "recipient_email" };
  let buyerEmail: string | null = null;
  if (body.buyer_email !== undefined && body.buyer_email !== null && body.buyer_email !== "") {
    buyerEmail = cleanEmail(body.buyer_email);
    if (!buyerEmail) return { ok: false, error: "invalid_field", field: "buyer_email" };
  }
  const message = cleanText(body.message ?? "", MESSAGE_MAX);
  if (message === null) return { ok: false, error: "invalid_field", field: "message" };

  let deliverAt = now;
  if (body.deliver_at !== undefined && body.deliver_at !== null && body.deliver_at !== "") {
    const parsed = typeof body.deliver_at === "string" ? new Date(body.deliver_at) : null;
    if (!parsed || Number.isNaN(parsed.getTime())) {
      return { ok: false, error: "invalid_field", field: "deliver_at" };
    }
    if (parsed.getTime() > now.getTime() + MAX_SCHEDULE_DAYS * 86_400_000) {
      return { ok: false, error: "invalid_field", field: "deliver_at" };
    }
    // A time already passed (or a minute away) is "now".
    deliverAt = parsed.getTime() < now.getTime() ? now : parsed;
  }

  return {
    ok: true,
    value: {
      tier,
      currency,
      buyer_name: buyerName,
      buyer_email: buyerEmail,
      recipient_name: recipientName,
      recipient_email: recipientEmail,
      message,
      deliver_at: deliverAt,
      deliver_timezone: validZone(body.deliver_timezone),
    },
  };
}

function randomFrom(alphabet: string, length: number, rand: (n: number) => Uint8Array): string {
  // Rejection sampling keeps every letter equally likely.
  const limit = 256 - (256 % alphabet.length);
  let out = "";
  while (out.length < length) {
    for (const byte of rand(length * 2)) {
      if (byte < limit) out += alphabet[byte % alphabet.length];
      if (out.length === length) break;
    }
  }
  return out;
}

const cryptoRand = (n: number) => crypto.getRandomValues(new Uint8Array(n));

/** KNGT-7Q4F-X2M9: 12 letters from 31, about 2^59 codes. */
export function makeGiftCode(rand = cryptoRand): string {
  const raw = randomFrom(CODE_ALPHABET, 12, rand);
  return `${raw.slice(0, 4)}-${raw.slice(4, 8)}-${raw.slice(8, 12)}`;
}

/** 32 base64url characters, 192 bits. Whoever holds it can claim. */
export function makeClaimToken(rand = cryptoRand): string {
  const bytes = rand(24);
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/** Accepts a code typed in any case, with or without dashes or spaces. */
export function normalizeGiftCode(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const raw = value.toUpperCase().replace(/[^A-Z0-9]/g, "");
  if (raw.length !== 12) return null;
  for (const ch of raw) if (!CODE_ALPHABET.includes(ch)) return null;
  return `${raw.slice(0, 4)}-${raw.slice(4, 8)}-${raw.slice(8, 12)}`;
}

export function claimUrl(token: string): string {
  return `${SITE}/gift/claim?t=${encodeURIComponent(token)}`;
}

/**
 * Whether an account can be signed in to from the ChessEver apps, which offer
 * Google and Apple only. Premium opened into any other account (a guest, an
 * address without a provider) could not be reached there.
 */
export function reachableFromApps(user: { is_anonymous?: boolean; app_metadata?: { providers?: unknown } }): boolean {
  const providers = user.app_metadata?.providers;
  return !user.is_anonymous && Array.isArray(providers) &&
    providers.some((name) => name === "google" || name === "apple");
}

export function escapeHtml(value: string): string {
  return value.replace(/[&<>"']/g, (ch) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[ch]!
  )
    // The SES worker fills {{name}} itself; a buyer's words must stay as typed.
    .replace(/\{\{/g, "&#123;&#123;");
}

/** Plain-text bodies never pass through HTML, but the worker still fills {{name}}. */
function guardTemplate(value: string): string {
  return value.replace(/\{\{/g, "{ {");
}

export function formatDelivery(at: Date, zone: string | null): string {
  try {
    return new Intl.DateTimeFormat("en-US", {
      weekday: "long",
      month: "long",
      day: "numeric",
      hour: "numeric",
      minute: "2-digit",
      timeZone: zone ?? "UTC",
      timeZoneName: "short",
    }).format(at);
  } catch {
    return at.toUTCString();
  }
}

export interface GiftForEmail {
  code: string;
  claim_token: string;
  buyer_name: string;
  recipient_name: string;
  message: string;
  deliver_at: Date;
  deliver_timezone: string | null;
}

/**
 * The front of the card follows the day the gift arrives, in the zone the
 * buyer picked. Keep the dates in step with giftCardFront in the website's
 * src/lib/gift.ts and GiftCardFront.on in the desktop app.
 */
export function cardFront(at: Date, zone: string | null): "christmas" | "new-year" | "king" {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: validZone(zone) ?? "UTC",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(at);
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
  const day = `${get("month")}-${get("day")}`;
  if (day >= "12-20" && day <= "12-28") return "christmas";
  if (day >= "12-29" || day <= "01-07") return "new-year";
  return "king";
}

const FRONT_ALT = {
  "christmas": "Christmas at the chess café, presents at the door",
  "new-year": "Fireworks over the chess square",
  "king": "A chess king drawn in dots",
};

function frontImage(gift: GiftForEmail): string {
  const front = cardFront(gift.deliver_at, gift.deliver_timezone);
  return `<img src="${SITE}/gift/email-${front}.png" width="520" alt="${FRONT_ALT[front]}" style="display:block;width:100%;max-width:520px;height:auto;border:0;">`;
}

const SERIF = "Georgia,'Times New Roman',serif";
const BUTTON =
  "display:block;padding:14px 22px;background:#f2b65c;color:#1a1206;font-size:16px;font-weight:700;text-align:center;text-decoration:none;border-radius:6px;";

/** White card stock on the night sky, as on chessever.com/gift. */
function shell(preheader: string, card: string, below: string): string {
  return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light"><title>ChessEver</title></head>
<body style="margin:0;padding:0;background:#0e171d;">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;">${escapeHtml(preheader)}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#0e171d" style="background:#0e171d;">
<tr><td align="center" style="padding:28px 12px 40px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#f7f9fa" style="max-width:560px;table-layout:fixed;word-break:break-word;overflow-wrap:anywhere;background:#f7f9fa;border-radius:3px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif;color:#16232b;">
${card}
</table>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;table-layout:fixed;word-break:break-word;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif;color:#b9c6ce;">
${below}
<tr><td style="padding:24px 20px 0;font-size:12px;line-height:18px;color:#93a3ad;">ChessEver · chessever.com</td></tr>
</table></td></tr></table></body></html>`;
}

export function recipientEmail(gift: GiftForEmail): { subject: string; html: string; text: string } {
  const from = escapeHtml(gift.buyer_name);
  const to = escapeHtml(gift.recipient_name);
  const url = claimUrl(gift.claim_token);
  const subject = guardTemplate(`${gift.buyer_name} gave you a year of ChessEver Premium`);
  const message = gift.message
    ? `<p dir="auto" style="margin:10px 0 0;font-size:20px;line-height:29px;">${escapeHtml(gift.message).replace(/\n/g, "<br>")}</p>`
    : "";
  const html = shell(
    `${gift.buyer_name} sent you a gift.`,
    `<tr><td style="padding:20px 20px 0;">${frontImage(gift)}</td></tr>
<tr><td style="padding:22px 24px 0;font-family:${SERIF};">
<p style="margin:0;font-size:24px;line-height:32px;">Dear ${to},</p>
${message}
<p style="margin:12px 0 0;font-size:24px;line-height:32px;font-style:italic;text-align:right;">${from}</p>
</td></tr>
<tr><td style="padding:18px 24px 26px;">
<p style="margin:0 0 16px;font-size:17px;line-height:25px;font-weight:600;">${from} gave you a year of ChessEver Premium.</p>
<a href="${escapeHtml(url)}" style="${BUTTON}">Open your gift</a>
</td></tr>`,
    `<tr><td style="padding:22px 20px 0;font-size:14px;line-height:22px;">
Every top tournament live, no ads, opponent prep, and your games synced on phone, desktop and the web. Your year starts the day you open it.
</td></tr>
<tr><td style="padding:14px 20px 0;font-size:13px;line-height:20px;">
The button not working? Go to chessever.com/gift/claim and enter <span style="color:#f4f5f7;font-family:ui-monospace,Menlo,monospace;letter-spacing:1px;white-space:nowrap;">${gift.code}</span>
</td></tr>`,
  );
  const text = guardTemplate([
    `${gift.recipient_name},`,
    "",
    `${gift.buyer_name} gave you a year of ChessEver Premium.`,
    ...(gift.message ? ["", gift.message, `From ${gift.buyer_name}`] : []),
    "",
    `Open your gift: ${url}`,
    "",
    "Every top tournament live, no ads, opponent prep, and your games synced on phone, desktop and the web. Your year starts the day you open it.",
    "",
    `Or go to chessever.com/gift/claim and enter ${gift.code}`,
  ].join("\n"));
  return { subject, html, text };
}

export function buyerEmail(gift: GiftForEmail, now = new Date()): { subject: string; html: string; text: string } {
  const to = escapeHtml(gift.recipient_name);
  const when = formatDelivery(gift.deliver_at, gift.deliver_timezone);
  const immediate = gift.deliver_at.getTime() <= now.getTime() + 60_000;
  const url = claimUrl(gift.claim_token);
  const subject = guardTemplate(
    immediate
      ? `Your gift for ${gift.recipient_name} is on its way`
      : `Your gift for ${gift.recipient_name} arrives ${when}`,
  );
  const deliveryLine = immediate
    ? `We have emailed it to ${to}.`
    : `We will email it to ${to} on ${escapeHtml(when)}.`;
  const html = shell(
    "Your ChessEver gift is set.",
    `<tr><td style="padding:20px 20px 0;">${frontImage(gift)}</td></tr>
<tr><td style="padding:22px 24px 26px;">
<h1 style="margin:0;font-family:${SERIF};font-size:28px;line-height:34px;font-weight:400;">A year of Premium for ${to}.</h1>
<p style="margin:10px 0 0;font-size:15px;line-height:23px;color:#52616b;">${deliveryLine}</p>
<p style="margin:20px 0 0;font-size:15px;line-height:23px;color:#52616b;">Prefer to hand it over yourself? Share this link, or write the code in a card:</p>
<p style="margin:10px 0 0;font-size:22px;line-height:28px;font-family:ui-monospace,Menlo,monospace;letter-spacing:2px;">${gift.code}</p>
<p style="margin:8px 0 0;font-size:13px;line-height:20px;word-break:break-all;"><a href="${escapeHtml(url)}" style="color:#16232b;">${escapeHtml(url)}</a></p>
</td></tr>`,
    `<tr><td style="padding:22px 20px 0;font-size:13px;line-height:20px;">
Anyone with the link or the code can open the gift, so keep it for ${to}. They can open it at chessever.com/gift/claim.
</td></tr>`,
  );
  const text = guardTemplate([
    `A year of Premium for ${gift.recipient_name}.`,
    immediate ? `We have emailed it to ${gift.recipient_name}.` : `We will email it to ${gift.recipient_name} on ${when}.`,
    "",
    "Prefer to hand it over yourself? Share this link, or write the code in a card:",
    gift.code,
    url,
    "",
    `Anyone with the link or the code can open the gift, so keep it for ${gift.recipient_name}.`,
  ].join("\n"));
  return { subject, html, text };
}
