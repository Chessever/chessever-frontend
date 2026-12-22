import { assertEquals } from "jsr:@std/assert@1";
import {
  corsHeaders,
  isAllowedOrigin,
  jsonResponse,
  preflight,
} from "./cors.ts";

const req = (origin?: string, method = "POST") =>
  new Request("https://fn.test", {
    method,
    headers: origin ? { Origin: origin } : {},
  });

Deno.test("cors: the contract's origins are allowed", () => {
  for (
    const origin of [
      "https://chessever.com",
      "https://www.chessever.com",
      "https://app.chessever.com",
      "https://staging.chessever.com",
      "https://a.b.chessever.com",
      "http://localhost",
      "http://localhost:5173",
      "http://localhost:3000",
    ]
  ) {
    assertEquals(isAllowedOrigin(origin), true, origin);
    assertEquals(
      corsHeaders(req(origin))["Access-Control-Allow-Origin"],
      origin,
    );
  }
});

Deno.test("cors: look-alike origins are refused", () => {
  for (
    const origin of [
      "http://app.chessever.com",
      "http://chessever.com",
      "https://chessever.com:8443",
      "https://chessever.com:443",
      "https://chessever.com/",
      "https://chessever.com.",
      "https://CHESSEVER.com",
      "https://chessever.com, https://evil.test",
      "https://chessever.com@evil.test",
      "https://chessever.com.evil.test",
      "https://evilchessever.com",
      "https://evil-chessever.com",
      "https://chessever.co",
      "https://chessever.org",
      "https://chesseverxcom",
      "https://.chessever.com",
      "https://app.chessever.com:8443",
      "https://localhost:5173",
      "http://localhost.evil.test",
      "http://127.0.0.1:5173",
      "null",
      "",
    ]
  ) {
    assertEquals(isAllowedOrigin(origin), false, origin);
    assertEquals(
      corsHeaders(req(origin))["Access-Control-Allow-Origin"],
      undefined,
    );
  }
});

Deno.test("cors: the website is matched whole, not as a line or a part", () => {
  // Not valid header values, so only the check itself can be asked.
  for (
    const origin of [
      "https://chessever.com\nhttps://evil.test",
      "https://evil.test\nhttps://chessever.com",
      "https://chessever.com\n",
      " https://chessever.com",
    ]
  ) {
    assertEquals(isAllowedOrigin(origin), false, JSON.stringify(origin));
  }
});

Deno.test("cors: preflight answers 204 for allowed, 403 for others", () => {
  for (const origin of ["https://chessever.com", "https://app.chessever.com"]) {
    const ok = preflight(req(origin, "OPTIONS"));
    assertEquals(ok.status, 204, origin);
    assertEquals(ok.headers.get("Access-Control-Allow-Origin"), origin);
    assertEquals(
      ok.headers.get("Access-Control-Allow-Methods"),
      "POST, OPTIONS",
    );
  }
  for (
    const origin of [
      "https://evil.test",
      "http://chessever.com",
      "https://chessever.com:8443",
      "https://chessever.com.evil.test",
      "https://evilchessever.com",
    ]
  ) {
    const refused = preflight(req(origin, "OPTIONS"));
    assertEquals(refused.status, 403, origin);
    assertEquals(refused.headers.get("Access-Control-Allow-Origin"), null);
  }
  // Native apps send no Origin.
  assertEquals(preflight(req(undefined, "OPTIONS")).status, 204);
});

Deno.test("cors: json responses carry the headers and no-store", async () => {
  const res = jsonResponse(req("http://localhost:5173"), { a: 1 }, 409);
  assertEquals(res.status, 409);
  assertEquals(res.headers.get("Cache-Control"), "no-store");
  assertEquals(
    res.headers.get("Access-Control-Allow-Origin"),
    "http://localhost:5173",
  );
  assertEquals(await res.json(), { a: 1 });
});
