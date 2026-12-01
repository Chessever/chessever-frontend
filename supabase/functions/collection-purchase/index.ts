import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.39.0";
import {
  collectionEnv,
  gamebaseCommerceClient,
} from "../_shared/collection_commerce.ts";
import { supabaseCollectionLedger } from "../_shared/collection_ledger.ts";
import { revenueCatSubscriberClient } from "../_shared/revenuecat_subscriber.ts";
import { type StripeGateway, stripeGateway } from "../_shared/stripe_client.ts";
import { userFromBearer } from "../_shared/user_from_bearer.ts";
import { createCollectionPurchaseHandler } from "./handler.ts";

// verify_jwt=false (supabase/config.toml): userFromBearer is the auth check.
const admin = createClient(
  Deno.env.get("SUPABASE_URL") ?? "",
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  { auth: { persistSession: false, autoRefreshToken: false } },
);
let stripe: StripeGateway | null = null;

Deno.serve(createCollectionPurchaseHandler({
  ledger: supabaseCollectionLedger(admin),
  offer: gamebaseCommerceClient(),
  subscriber: revenueCatSubscriberClient(),
  stripe: () => stripe ??= stripeGateway(),
  env: collectionEnv(),
  now: () => new Date(),
  authenticate: (req) => userFromBearer(req),
}));
