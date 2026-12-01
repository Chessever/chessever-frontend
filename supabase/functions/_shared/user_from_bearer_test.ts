import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import {
  bearerToken,
  type GetUser,
  userFromBearer,
} from "./user_from_bearer.ts";

const b64 = (value: unknown) =>
  btoa(JSON.stringify(value)).replace(/=+$/, "").replace(/\+/g, "-").replace(
    /\//g,
    "_",
  );
const jwt = (claims: Record<string, unknown>) =>
  `${b64({ alg: "ES256" })}.${b64(claims)}.signature`;
const req = (auth?: string) =>
  new Request("https://fn.test", {
    method: "POST",
    headers: auth ? { Authorization: auth } : {},
  });
const uid = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa";

Deno.test("bearer: only a well-formed Bearer header yields a token", () => {
  assertEquals(bearerToken(req("Bearer abc")), "abc");
  assertEquals(bearerToken(req("bearer abc")), "abc");
  assertEquals(bearerToken(req("Basic abc")), null);
  assertEquals(bearerToken(req("Bearer")), null);
  assertEquals(bearerToken(req("Bearer a b")), null);
  assertEquals(bearerToken(req()), null);
});

Deno.test("bearer: a verified permanent user is returned", async () => {
  const token = jwt({ sub: uid, is_anonymous: false });
  let seen = "";
  const getUser: GetUser = (value) => {
    seen = value;
    return Promise.resolve({ id: uid, email: "a@b.test", is_anonymous: false });
  };
  const user = await userFromBearer(req(`Bearer ${token}`), getUser);
  assertEquals(seen, token);
  assertEquals(user, { id: uid, email: "a@b.test", isAnonymous: false });
});

Deno.test("bearer: anonymous accounts are refused", async () => {
  // Flagged by GoTrue.
  assertEquals(
    await userFromBearer(
      req(`Bearer ${jwt({ sub: uid })}`),
      () => Promise.resolve({ id: uid, is_anonymous: true }),
    ),
    null,
  );
  // Flagged only in the token's claims.
  assertEquals(
    await userFromBearer(
      req(`Bearer ${jwt({ sub: uid, is_anonymous: true })}`),
      () => Promise.resolve({ id: uid }),
    ),
    null,
  );
});

Deno.test("bearer: missing header or rejected token yields null", async () => {
  let called = false;
  const getUser: GetUser = () => {
    called = true;
    return Promise.resolve(null);
  };
  assertEquals(await userFromBearer(req(), getUser), null);
  assertEquals(called, false);
  assertEquals(await userFromBearer(req("Bearer x.y.z"), getUser), null);
  assertEquals(called, true);
});

Deno.test("bearer: an auth outage propagates instead of signing out", async () => {
  await assertRejects(() =>
    userFromBearer(
      req("Bearer x.y.z"),
      () => Promise.reject(new Error("gotrue down")),
    )
  );
});
