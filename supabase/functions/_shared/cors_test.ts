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
      "https://chessever.com.evil.test",
      "https://evilchessever.com",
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

Deno.test("cors: preflight answers 204 for allowed, 403 for others", () => {
  const ok = preflight(req("https://app.chessever.com", "OPTIONS"));
  assertEquals(ok.status, 204);
  assertEquals(
    ok.headers.get("Access-Control-Allow-Origin"),
    "https://app.chessever.com",
  );
  assertEquals(
    ok.headers.get("Access-Control-Allow-Methods"),
    "POST, OPTIONS",
  );
  assertEquals(preflight(req("https://evil.test", "OPTIONS")).status, 403);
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
