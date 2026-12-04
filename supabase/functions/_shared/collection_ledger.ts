// The collection purchases ledger (CONTRACT §3.1), as the edge functions see
// it. Race-sensitive writes go through the SQL functions of migration
// 20261202120000_collection_purchases.sql (intent channels widened to the Mac
// App Store by 20261202130000), each one transaction:
//   collection_record_purchase   insert ON CONFLICT DO NOTHING, then re-read
//   collection_open_intent       spend a credit FOR UPDATE SKIP LOCKED, or open an intent
//   collection_store_reversal    refund by store transaction, or leave a tombstone
//   collection_stripe_reversal   refund or dispute by payment intent, or a tombstone
// Plain reads and single-row updates use the REST API. Handlers depend on the
// CollectionLedger interface only, so tests swap in collection_ledger_fake.ts.

import type { SupabaseClient } from "npm:@supabase/supabase-js@2.39.0";
import type { PriceKind, RevenueCatChannel } from "./collection_commerce.ts";
import type { CollectionProvider } from "./revenuecat_subscriber.ts";

export type PurchaseStatus =
  | "active"
  | "credit"
  | "refunded"
  | "disputed"
  | "revoked"
  | "duplicate";

export type PurchaseRow = {
  id: string;
  user_id: string | null;
  user_ref: string;
  collection_id: string | null;
  collection_slug: string | null;
  collection_title: string | null;
  author_user_id: string | null;
  author_ref: string | null;
  provider: CollectionProvider;
  product_id: string | null;
  price_tier: number | null;
  price_kind: PriceKind | null;
  list_usd_cents: number | null;
  paid_amount_minor: number | null;
  paid_currency: string | null;
  paid_usd_cents: number | null;
  store_commission_pct: number | null;
  tax_pct: number | null;
  net_usd_cents: number | null;
  store_transaction_id: string | null;
  rc_transaction_id: string | null;
  rc_event_id: string | null;
  stripe_checkout_session_id: string | null;
  stripe_payment_intent_id: string | null;
  stripe_customer_id: string | null;
  intent_id: string | null;
  status: PurchaseStatus;
  is_sandbox: boolean;
  expires_at: string | null;
  granted_at: string;
  revoked_at: string | null;
  revoke_reason: string | null;
  raw: Record<string, unknown>;
};

export type PurchaseInput = Partial<PurchaseRow> & {
  user_ref: string;
  provider: CollectionProvider;
  status: "active" | "credit" | "revoked";
};

export type IntentRow = {
  id: string;
  user_id: string;
  collection_id: string;
  collection_slug: string;
  product_id: string;
  price_tier: number;
  price_kind: PriceKind;
  channel: RevenueCatChannel;
  status: "pending" | "claimed" | "expired";
  purchase_id: string | null;
  created_at: string;
  expires_at: string;
};

export type OpenIntentInput = {
  user_id: string;
  collection_id: string;
  collection_slug: string;
  collection_title: string | null;
  author_user_id: string | null;
  author_ref: string | null;
  product_id: string;
  price_tier: number;
  price_kind: PriceKind;
  channel: RevenueCatChannel;
};

export type CheckoutRow = {
  user_id: string;
  collection_id: string;
  collection_slug: string;
  session_id: string;
  url: string;
  price_tier: number;
  price_kind: PriceKind;
  expires_at: string;
  status: "open" | "complete" | "expired";
};

export type RecordOutcome =
  | "inserted"
  | "owned"
  | "intent_taken"
  | "credit_applied"
  | "exists"
  | "refused";

export type RecordResult = { outcome: RecordOutcome; purchase: PurchaseRow };

export type OpenIntentResult =
  | { outcome: "owned" }
  | { outcome: "credit"; purchase: PurchaseRow; intent: IntentRow }
  | { outcome: "intent"; intent: IntentRow };

export type StoreReversalResult = {
  outcome: "refunded" | "unchanged" | "tombstone";
  purchase: PurchaseRow;
};

export type StripeReversalEvent =
  | "refunded"
  | "disputed"
  | "dispute_won"
  | "dispute_lost";

export type StripeReversalResult = {
  outcome: "changed" | "unchanged" | "tombstone";
  purchases: PurchaseRow[];
  refund_needed: string[];
};

export interface CollectionLedger {
  recordPurchase(
    row: PurchaseInput,
    onOwned: "credit" | "duplicate",
  ): Promise<RecordResult>;
  openIntent(
    input: OpenIntentInput,
    allowSandboxCredit: boolean,
  ): Promise<OpenIntentResult>;
  storeReversal(
    row: Partial<PurchaseRow> & { store_transaction_id: string },
    reason: string,
  ): Promise<StoreReversalResult>;
  stripeReversal(
    paymentIntent: string,
    event: StripeReversalEvent,
    reason: string,
    tombstone: Partial<PurchaseRow>,
  ): Promise<StripeReversalResult>;

  /** Active, unexpired ownership: the user_collection_ownership rule. */
  owns(userId: string, collectionId: string): Promise<boolean>;
  usableCredit(
    userId: string,
    productId: string,
    allowSandbox: boolean,
  ): Promise<PurchaseRow | null>;
  /**
   * Unspent credits. With a channel, only those an intent on that channel
   * can spend: mac_col_ credits on the Mac App Store, the others elsewhere.
   */
  creditCount(
    userId: string,
    allowSandbox: boolean,
    channel?: RevenueCatChannel,
  ): Promise<number>;
  purchaseByStoreIds(
    storeTransactionId: string | null,
    rcTransactionId: string | null,
  ): Promise<PurchaseRow | null>;
  purchaseByCheckoutSession(sessionId: string): Promise<PurchaseRow | null>;
  fillStoreMoney(
    storeTransactionId: string,
    money: Partial<PurchaseRow>,
  ): Promise<void>;

  intent(id: string): Promise<IntentRow | null>;
  /** Pending or expired (never claimed) intents of a user for a product. */
  unclaimedIntents(userId: string, productId: string): Promise<IntentRow[]>;

  /** A paid, active subscription with a current period (CONTRACT §0). */
  premiumEligible(userId: string): Promise<boolean>;
  /**
   * A Premium member as gamebase reads them (user_premium_view.is_premium:
   * active or trialing, and the past_due grace). This is who reads a
   * premium_or_paid book without buying it (CONTRACT §11.1); the discount
   * rule above is narrower on purpose.
   */
  premiumMember(userId: string): Promise<boolean>;
  /** true permanent, false anonymous, null no such user. */
  userIsPermanent(userId: string): Promise<boolean | null>;

  stripeCustomerId(userId: string): Promise<string | null>;
  saveStripeCustomer(userId: string, customerId: string): Promise<void>;
  openCheckoutSession(
    userId: string,
    collectionId: string,
    priceTier: number,
    validUntil: Date,
  ): Promise<CheckoutRow | null>;
  insertCheckoutSession(row: CheckoutRow): Promise<void>;
  checkoutSession(sessionId: string): Promise<CheckoutRow | null>;
  setCheckoutStatus(
    sessionId: string,
    status: "complete" | "expired",
  ): Promise<void>;
  otherOpenCheckoutSessions(
    userId: string,
    collectionId: string,
    exceptSessionId: string,
  ): Promise<CheckoutRow[]>;
}

const PURCHASE_COLUMNS = "*";

function check<T>(result: { data: T; error: unknown }): T {
  if (result.error) throw result.error;
  return result.data;
}

export function supabaseCollectionLedger(
  admin: SupabaseClient,
  now: () => Date = () => new Date(),
): CollectionLedger {
  const rpc = async <T>(fn: string, args: Record<string, unknown>) =>
    check(await admin.rpc(fn, args)) as T;
  return {
    recordPurchase: (row, onOwned) =>
      rpc<RecordResult>("collection_record_purchase", {
        p_row: row,
        p_on_owned: onOwned,
      }),
    openIntent: (input, allowSandboxCredit) =>
      rpc<OpenIntentResult>("collection_open_intent", {
        p_intent: input,
        p_allow_sandbox: allowSandboxCredit,
      }),
    storeReversal: (row, reason) =>
      rpc<StoreReversalResult>("collection_store_reversal", {
        p_row: row,
        p_reason: reason,
      }),
    stripeReversal: (paymentIntent, event, reason, tombstone) =>
      rpc<StripeReversalResult>("collection_stripe_reversal", {
        p_payment_intent: paymentIntent,
        p_event: event,
        p_reason: reason,
        p_row: tombstone,
      }),

    async owns(userId, collectionId) {
      const rows = check(
        await admin.from("user_collection_ownership").select("collection_id")
          .eq("user_id", userId).eq("collection_id", collectionId).limit(1),
      ) as unknown[];
      return rows.length > 0;
    },
    async usableCredit(userId, productId, allowSandbox) {
      let query = admin.from("collection_purchases").select(PURCHASE_COLUMNS)
        .eq("user_id", userId).eq("status", "credit").eq(
          "product_id",
          productId,
        )
        .or(`expires_at.is.null,expires_at.gt."${now().toISOString()}"`)
        .order("granted_at", { ascending: true }).limit(1);
      if (!allowSandbox) query = query.eq("is_sandbox", false);
      const rows = check(await query) as PurchaseRow[];
      return rows[0] ?? null;
    },
    async creditCount(userId, allowSandbox, channel) {
      let query = admin.from("collection_purchases").select("id", {
        count: "exact",
        head: true,
      }).eq("user_id", userId).eq("status", "credit")
        .or(`expires_at.is.null,expires_at.gt."${now().toISOString()}"`);
      if (!allowSandbox) query = query.eq("is_sandbox", false);
      if (channel === "mac_app_store") {
        query = query.like("product_id", "mac_col_%");
      } else if (channel) query = query.not("product_id", "like", "mac_%");
      const { count, error } = await query;
      if (error) throw error;
      return count ?? 0;
    },
    async purchaseByStoreIds(storeTransactionId, rcTransactionId) {
      const filters = [
        storeTransactionId
          ? `store_transaction_id.eq.${JSON.stringify(storeTransactionId)}`
          : null,
        rcTransactionId
          ? `rc_transaction_id.eq.${JSON.stringify(rcTransactionId)}`
          : null,
      ].filter(Boolean);
      if (!filters.length) return null;
      const rows = check(
        await admin.from("collection_purchases").select(PURCHASE_COLUMNS)
          .or(filters.join(",")).order("granted_at").limit(1),
      ) as PurchaseRow[];
      return rows[0] ?? null;
    },
    async purchaseByCheckoutSession(sessionId) {
      const rows = check(
        await admin.from("collection_purchases").select(PURCHASE_COLUMNS)
          .eq("stripe_checkout_session_id", sessionId).limit(1),
      ) as PurchaseRow[];
      return rows[0] ?? null;
    },
    async fillStoreMoney(storeTransactionId, money) {
      check(
        await admin.from("collection_purchases").update(money).eq(
          "store_transaction_id",
          storeTransactionId,
        ),
      );
    },

    async intent(id) {
      const rows = check(
        await admin.from("collection_purchase_intents").select("*").eq("id", id)
          .limit(1),
      ) as IntentRow[];
      return rows[0] ?? null;
    },
    async unclaimedIntents(userId, productId) {
      return check(
        await admin.from("collection_purchase_intents").select("*")
          .eq("user_id", userId).eq("product_id", productId)
          .in("status", ["pending", "expired"]).order("created_at"),
      ) as IntentRow[];
    },

    async premiumEligible(userId) {
      const rows = check(
        await admin.from("subscriptions").select("current_period_end")
          .eq("user_id", userId).eq("status", "active"),
      ) as Array<{ current_period_end: string | null }>;
      const at = now().getTime();
      return rows.some((row) =>
        row.current_period_end === null ||
        Date.parse(row.current_period_end) > at
      );
    },
    async premiumMember(userId) {
      const rows = check(
        await admin.from("user_premium_view").select("is_premium")
          .eq("user_id", userId).limit(1),
      ) as Array<{ is_premium: boolean | null }>;
      return rows[0]?.is_premium === true;
    },
    async userIsPermanent(userId) {
      const { data, error } = await admin.auth.admin.getUserById(userId);
      if (error) {
        const status = (error as { status?: number }).status;
        if (status === 404 || status === 400) return null;
        throw error;
      }
      if (!data?.user) return null;
      return (data.user as { is_anonymous?: boolean }).is_anonymous !== true;
    },

    async stripeCustomerId(userId) {
      const rows = check(
        await admin.from("user_stripe_customers").select("stripe_customer_id")
          .eq("user_id", userId).limit(1),
      ) as Array<{ stripe_customer_id: string | null }>;
      return rows[0]?.stripe_customer_id ?? null;
    },
    async saveStripeCustomer(userId, customerId) {
      const { error } = await admin.from("user_stripe_customers").insert({
        user_id: userId,
        stripe_customer_id: customerId,
      });
      // A concurrent checkout mapped one first; keep theirs.
      if (error && (error as { code?: string }).code !== "23505") throw error;
    },
    async openCheckoutSession(userId, collectionId, priceTier, validUntil) {
      const rows = check(
        await admin.from("collection_checkout_sessions").select("*")
          .eq("user_id", userId).eq("collection_id", collectionId)
          .eq("price_tier", priceTier).eq("status", "open")
          .gt("expires_at", validUntil.toISOString())
          .order("created_at", { ascending: false }).limit(1),
      ) as CheckoutRow[];
      return rows[0] ?? null;
    },
    async insertCheckoutSession(row) {
      check(await admin.from("collection_checkout_sessions").insert(row));
    },
    async checkoutSession(sessionId) {
      const rows = check(
        await admin.from("collection_checkout_sessions").select("*")
          .eq("session_id", sessionId).limit(1),
      ) as CheckoutRow[];
      return rows[0] ?? null;
    },
    async setCheckoutStatus(sessionId, status) {
      check(
        await admin.from("collection_checkout_sessions").update({ status })
          .eq("session_id", sessionId).eq("status", "open"),
      );
    },
    async otherOpenCheckoutSessions(userId, collectionId, exceptSessionId) {
      return check(
        await admin.from("collection_checkout_sessions").select("*")
          .eq("user_id", userId).eq("collection_id", collectionId)
          .eq("status", "open").neq("session_id", exceptSessionId),
      ) as CheckoutRow[];
    },
  };
}
