import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.39.0";
import {
  collectionEnv,
  gamebaseCommerceClient,
} from "../_shared/collection_commerce.ts";
import { supabaseCollectionLedger } from "../_shared/collection_ledger.ts";
import { type StripeGateway, stripeGateway } from "../_shared/stripe_client.ts";
import { createCollectionStripeWebhookHandler } from "./handler.ts";

// verify_jwt=false (supabase/config.toml): Stripe signs with
// STRIPE_COLLECTION_WEBHOOK_SECRET, which the handler verifies.
const admin = createClient(
  Deno.env.get("SUPABASE_URL") ?? "",
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  { auth: { persistSession: false, autoRefreshToken: false } },
);
let stripe: StripeGateway | null = null;

Deno.serve(createCollectionStripeWebhookHandler({
  ledger: supabaseCollectionLedger(admin),
  offer: gamebaseCommerceClient(),
  stripe: () => stripe ??= stripeGateway(),
  env: collectionEnv(),
  now: () => new Date(),
  secret: Deno.env.get("STRIPE_COLLECTION_WEBHOOK_SECRET"),
}));
