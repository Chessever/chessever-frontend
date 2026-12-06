// Runtime for the `gift` Edge Function: clients, caller auth and responses.
//
// Self-contained on purpose. The Stripe helpers other billing functions share
// exist in several local copies that have drifted from what is deployed, so
// gift depends on none of them: everything it needs is here or in ./lib.ts.

import Stripe from "npm:stripe@17.5.0";
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.39.0";

/** Same API version as the stripe-webhook and stripe-checkout functions. */
export const STRIPE_API_VERSION: Stripe.LatestApiVersion = "2024-12-18.acacia";

export function stripeClient(): Stripe {
  const key = Deno.env.get("STRIPE_SECRET_KEY");
  if (!key) throw new Error("STRIPE_SECRET_KEY is not set");
  return new Stripe(key, {
    apiVersion: STRIPE_API_VERSION,
    httpClient: Stripe.createFetchHttpClient(),
  });
}

export function supabaseAdmin(): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!url || !key) throw new Error("Supabase env not set");
  return createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
}

/** The caller's Supabase user from `Authorization: Bearer <jwt>`, or null. */
export async function userFromBearer(req: Request) {
  const match = (req.headers.get("Authorization") ?? "").match(/^Bearer\s+(.+)$/i);
  if (!match) return null;
  const { data, error } = await supabaseAdmin().auth.getUser(match[1].trim());
  if (error || !data?.user) return null;
  return data.user;
}

/** web_tier{n}_annual: the annual Premium price a gift is charged at. */
export function annualLookupKey(tier: 1 | 2 | 3): string {
  return `web_tier${tier}_annual`;
}

const ALLOWED_ORIGIN = /^https:\/\/([a-z0-9-]+\.)*chessever\.com$|^http:\/\/localhost(:\d{1,5})?$/;

export function corsHeaders(req: Request): Record<string, string> {
  const origin = req.headers.get("Origin");
  const headers: Record<string, string> = {
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Max-Age": "600",
    "Vary": "Origin",
  };
  if (origin && ALLOWED_ORIGIN.test(origin)) headers["Access-Control-Allow-Origin"] = origin;
  return headers;
}

export function jsonResponse(
  body: unknown,
  init: ResponseInit & { req?: Request } = {},
): Response {
  const { req, ...rest } = init;
  return new Response(JSON.stringify(body), {
    ...rest,
    headers: {
      "Content-Type": "application/json",
      ...(req ? corsHeaders(req) : {}),
      ...(rest.headers ?? {}),
    },
  });
}
