// Resolve the caller from `Authorization: Bearer <user jwt>`, refusing
// anonymous accounts. Ported from chessever_frontend_desktop_oss
// supabase/functions/_shared/stripe.ts (userFromBearer), plus the anonymous
// check that copy lacks. Functions using it run with verify_jwt=false: this is
// their auth boundary.

import { createClient } from "npm:@supabase/supabase-js@2.39.0";

export type BearerUser = {
  id: string;
  email: string | null;
  isAnonymous: boolean;
};

export type GetUser = (
  jwt: string,
) => Promise<
  { id?: string; email?: string | null; is_anonymous?: boolean } | null
>;

export function bearerToken(req: Request): string | null {
  const auth = req.headers.get("Authorization") ?? "";
  const match = auth.match(/^Bearer\s+(\S+)\s*$/i);
  return match ? match[1] : null;
}

/** Reads `is_anonymous` from the JWT payload without trusting the signature. */
export function jwtClaimsUnverified(jwt: string): Record<string, unknown> {
  try {
    const part = jwt.split(".")[1] ?? "";
    const padded = part.replace(/-/g, "+").replace(/_/g, "/") +
      "===".slice((part.length + 3) % 4);
    return JSON.parse(atob(padded)) as Record<string, unknown>;
  } catch {
    return {};
  }
}

function defaultGetUser(): GetUser {
  return async (jwt) => {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    if (!url || !anon) throw new Error("Supabase env not set");
    const client = createClient(url, anon, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    // getUser(jwt) asks GoTrue, which verifies the signature and expiry.
    const { data, error } = await client.auth.getUser(jwt);
    // An auth outage is not a sign-out: let the caller answer 503.
    const status = (error as { status?: number } | null)?.status;
    if (error && (!status || status >= 500)) throw error;
    if (error || !data?.user) return null;
    return data.user as {
      id: string;
      email?: string | null;
      is_anonymous?: boolean;
    };
  };
}

/**
 * The verified, permanent caller, or null. An anonymous account is never a
 * buyer: it has no email to recover a purchase with and cannot sign in again.
 */
export async function userFromBearer(
  req: Request,
  getUser: GetUser = defaultGetUser(),
): Promise<BearerUser | null> {
  const jwt = bearerToken(req);
  if (!jwt) return null;
  const user = await getUser(jwt);
  if (!user?.id) return null;
  const isAnonymous = user.is_anonymous === true ||
    jwtClaimsUnverified(jwt).is_anonymous === true;
  if (isAnonymous) return null;
  return { id: user.id, email: user.email ?? null, isAnonymous: false };
}
