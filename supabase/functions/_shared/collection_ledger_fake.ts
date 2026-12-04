// In-memory CollectionLedger for the handler tests. It mirrors the SQL
// functions of 20261202120000_collection_purchases.sql statement for
// statement; supabase/tests/collection_purchases.sql pins the SQL itself.
// Test-only: no function imports this file.

import type {
  CheckoutRow,
  CollectionLedger,
  IntentRow,
  OpenIntentResult,
  PurchaseInput,
  PurchaseRow,
  RecordResult,
  StripeReversalEvent,
  StripeReversalResult,
} from "./collection_ledger.ts";
import type { RevenueCatChannel } from "./collection_commerce.ts";

export type FakeSubscription = {
  user_id: string;
  status: string;
  current_period_end: string | null;
};

export class FakeLedger implements CollectionLedger {
  purchases: PurchaseRow[] = [];
  intents: IntentRow[] = [];
  sessions: CheckoutRow[] = [];
  subscriptions: FakeSubscription[] = [];
  customers = new Map<string, string>();
  /** uid -> is_anonymous; a missing uid is no such user. */
  users = new Map<string, boolean>();
  calls: string[] = [];
  private seq = 0;

  constructor(public now: () => Date = () => new Date()) {}

  private id(prefix: string) {
    this.seq += 1;
    const n = String(this.seq).padStart(12, "0");
    return prefix === "intent"
      ? `10000000-0000-4000-8000-${n}`
      : `20000000-0000-4000-8000-${n}`;
  }

  private iso(offsetMs = 0) {
    return new Date(this.now().getTime() + offsetMs).toISOString();
  }

  purchase(input: Partial<PurchaseRow>): PurchaseRow {
    // Like jsonb_populate_record plus column defaults: absent means default.
    const fields = Object.fromEntries(
      Object.entries(input).filter(([, value]) => value !== undefined),
    ) as Partial<PurchaseRow>;
    const row: PurchaseRow = {
      id: this.id("purchase"),
      user_id: null,
      user_ref: fields.user_id ?? "unknown",
      collection_id: null,
      collection_slug: null,
      collection_title: null,
      author_user_id: null,
      author_ref: null,
      provider: "app_store",
      product_id: null,
      price_tier: null,
      price_kind: null,
      list_usd_cents: null,
      paid_amount_minor: null,
      paid_currency: null,
      paid_usd_cents: null,
      store_commission_pct: null,
      tax_pct: null,
      net_usd_cents: null,
      store_transaction_id: null,
      rc_transaction_id: null,
      rc_event_id: null,
      stripe_checkout_session_id: null,
      stripe_payment_intent_id: null,
      stripe_customer_id: null,
      intent_id: null,
      status: "active",
      is_sandbox: false,
      expires_at: null,
      granted_at: this.iso(),
      revoked_at: null,
      revoke_reason: null,
      raw: {},
      ...fields,
    } as PurchaseRow;
    this.validate(row);
    return row;
  }

  private validate(row: PurchaseRow) {
    if (row.status === "credit" && row.collection_id !== null) {
      throw new Error("check: credit with a collection");
    }
    if (
      ["active", "disputed", "duplicate"].includes(row.status) &&
      row.collection_id === null
    ) throw new Error("check: owned row without a collection");
    if (
      !["refunded", "revoked", "disputed"].includes(row.status) &&
      (row.product_id === null || row.price_tier === null ||
        row.list_usd_cents === null)
    ) throw new Error("check: unpriced row");
  }

  private unique(row: PurchaseRow): boolean {
    return !this.purchases.some((p) =>
      (row.store_transaction_id !== null &&
        p.store_transaction_id === row.store_transaction_id) ||
      (row.rc_transaction_id !== null &&
        p.rc_transaction_id === row.rc_transaction_id) ||
      (row.stripe_checkout_session_id !== null &&
        p.stripe_checkout_session_id === row.stripe_checkout_session_id) ||
      (row.status === "active" && p.status === "active" &&
        p.user_id === row.user_id && p.collection_id === row.collection_id)
    );
  }

  private byIds(row: Partial<PurchaseRow>): PurchaseRow | null {
    return this.purchases.find((p) =>
      (row.store_transaction_id && p.store_transaction_id ===
          row.store_transaction_id) ||
      (row.rc_transaction_id && p.rc_transaction_id ===
          row.rc_transaction_id) ||
      (row.stripe_checkout_session_id && p.stripe_checkout_session_id ===
          row.stripe_checkout_session_id)
    ) ?? null;
  }

  private ownsActive(userId: string | null, collectionId: string | null) {
    return this.purchases.some((p) =>
      p.status === "active" && p.user_id === userId &&
      p.collection_id === collectionId
    );
  }

  private expireSandbox(userId: string | null) {
    if (!userId) return;
    for (const p of this.purchases) {
      if (
        p.user_id === userId && p.status === "active" && p.is_sandbox &&
        p.expires_at !== null &&
        Date.parse(p.expires_at) <= this.now().getTime()
      ) {
        p.status = "revoked";
        p.revoked_at = this.iso();
        p.revoke_reason = "sandbox_expired";
      }
    }
  }

  recordPurchase(
    input: PurchaseInput,
    onOwned: "credit" | "duplicate",
  ): Promise<RecordResult> {
    this.calls.push(`recordPurchase:${input.status}`);
    const rec = this.purchase({ ...input, id: undefined } as Partial<
      PurchaseRow
    >);
    if (rec.status === "credit") rec.collection_id = null;
    if (rec.status === "revoked") rec.intent_id = null;
    if (rec.user_id !== null && !this.users.has(rec.user_id)) {
      rec.user_id = null;
    }
    const pi = rec.stripe_payment_intent_id;
    if (pi) {
      const tomb = this.purchases.find((p) =>
        p.stripe_payment_intent_id === pi &&
        p.stripe_checkout_session_id === null &&
        (p.status === "refunded" || p.status === "disputed" ||
          (p.status === "revoked" && p.revoke_reason !== "dispute_won"))
      );
      if (tomb) {
        return Promise.resolve({ outcome: "refused", purchase: { ...tomb } });
      }
    }
    let intent: IntentRow | null = null;
    if (rec.intent_id) {
      intent = this.intents.find((i) => i.id === rec.intent_id) ?? null;
      if (!intent || intent.user_id !== rec.user_id) {
        throw new Error("intent does not belong to this user");
      }
    }
    this.expireSandbox(rec.user_id);
    const existing = this.byIds(rec);
    if (existing) {
      if (
        rec.status === "active" && intent && intent.status !== "claimed" &&
        existing.status === "credit" && existing.intent_id === null &&
        existing.user_id === rec.user_id &&
        existing.product_id === rec.product_id &&
        !this.ownsActive(rec.user_id, rec.collection_id)
      ) {
        Object.assign(existing, {
          collection_id: rec.collection_id,
          collection_slug: rec.collection_slug,
          collection_title: rec.collection_title,
          author_user_id: rec.author_user_id,
          author_ref: rec.author_ref,
          price_kind: rec.price_kind,
          intent_id: rec.intent_id,
          expires_at: existing.expires_at ?? rec.expires_at,
          status: "active",
        });
        intent.status = "claimed";
        intent.purchase_id = existing.id;
        return Promise.resolve({
          outcome: "credit_applied",
          purchase: { ...existing },
        });
      }
      return Promise.resolve({ outcome: "exists", purchase: { ...existing } });
    }
    let outcome: RecordResult["outcome"] = "inserted";
    if (rec.status === "active" && intent && intent.status === "claimed") {
      rec.status = "credit";
      rec.collection_id = null;
      rec.intent_id = null;
      intent = null;
      outcome = "intent_taken";
    }
    if (
      rec.status === "active" && this.ownsActive(rec.user_id, rec.collection_id)
    ) {
      outcome = "owned";
      rec.status = onOwned;
      if (onOwned === "credit") rec.collection_id = null;
    }
    this.validate(rec);
    if (!this.unique(rec)) throw new Error("unexpected conflict in fake");
    this.purchases.push(rec);
    if (intent) {
      intent.status = "claimed";
      intent.purchase_id = rec.id;
    }
    return Promise.resolve({ outcome, purchase: { ...rec } });
  }

  openIntent(
    input: Parameters<CollectionLedger["openIntent"]>[0],
    allowSandboxCredit: boolean,
  ): Promise<OpenIntentResult> {
    this.calls.push("openIntent");
    this.expireSandbox(input.user_id);
    if (this.ownsActive(input.user_id, input.collection_id)) {
      return Promise.resolve({ outcome: "owned" });
    }
    const at = this.now().getTime();
    const credit =
      this.purchases.filter((p) =>
        p.user_id === input.user_id && p.status === "credit" &&
        p.product_id === input.product_id &&
        (allowSandboxCredit || !p.is_sandbox) &&
        (p.expires_at === null || Date.parse(p.expires_at) > at)
      ).sort((a, b) => a.granted_at.localeCompare(b.granted_at))[0];
    if (credit) {
      const intent = this.newIntent(input, "claimed", credit.id);
      Object.assign(credit, {
        collection_id: input.collection_id,
        collection_slug: input.collection_slug,
        collection_title: input.collection_title,
        author_user_id: input.author_user_id,
        author_ref: input.author_ref,
        price_kind: input.price_kind,
        intent_id: intent.id,
        status: "active",
      });
      return Promise.resolve({
        outcome: "credit",
        purchase: { ...credit },
        intent: { ...intent },
      });
    }
    for (const i of this.intents) {
      if (
        i.user_id === input.user_id && i.status === "pending" &&
        Date.parse(i.expires_at) <= at
      ) i.status = "expired";
    }
    const intent = this.newIntent(input, "pending", null);
    return Promise.resolve({ outcome: "intent", intent: { ...intent } });
  }

  newIntent(
    input: Parameters<CollectionLedger["openIntent"]>[0],
    status: IntentRow["status"],
    purchaseId: string | null,
    createdAt = this.iso(),
  ): IntentRow {
    const intent: IntentRow = {
      id: this.id("intent"),
      user_id: input.user_id,
      collection_id: input.collection_id,
      collection_slug: input.collection_slug,
      product_id: input.product_id,
      price_tier: input.price_tier,
      price_kind: input.price_kind,
      channel: input.channel,
      status,
      purchase_id: purchaseId,
      created_at: createdAt,
      expires_at: new Date(Date.parse(createdAt) + 7 * 86_400_000)
        .toISOString(),
    };
    this.intents.push(intent);
    return intent;
  }

  storeReversal(
    row: Partial<PurchaseRow> & { store_transaction_id: string },
    reason: string,
  ) {
    this.calls.push("storeReversal");
    const existing = this.purchases.find((p) =>
      p.store_transaction_id === row.store_transaction_id
    );
    if (existing) {
      if (["active", "credit", "disputed"].includes(existing.status)) {
        Object.assign(existing, {
          status: "refunded",
          revoked_at: this.iso(),
          revoke_reason: reason,
        });
        return Promise.resolve({
          outcome: "refunded" as const,
          purchase: { ...existing },
        });
      }
      return Promise.resolve({
        outcome: "unchanged" as const,
        purchase: { ...existing },
      });
    }
    const tomb = this.purchase({
      ...row,
      id: undefined,
      user_ref: row.user_ref ?? row.user_id ?? "unknown",
      collection_id: null,
      status: "refunded",
      revoked_at: this.iso(),
      revoke_reason: reason,
    } as Partial<PurchaseRow>);
    this.purchases.push(tomb);
    return Promise.resolve({
      outcome: "tombstone" as const,
      purchase: { ...tomb },
    });
  }

  stripeReversal(
    paymentIntent: string,
    event: StripeReversalEvent,
    reason: string,
    tombstone: Partial<PurchaseRow>,
  ): Promise<StripeReversalResult> {
    this.calls.push(`stripeReversal:${event}`);
    const rows = this.purchases.filter((p) =>
      p.stripe_payment_intent_id === paymentIntent
    );
    const changed: PurchaseRow[] = [];
    const refund: string[] = [];
    for (const row of rows) {
      if (event === "refunded" && ["active", "disputed"].includes(row.status)) {
        Object.assign(row, {
          status: "refunded",
          revoked_at: this.iso(),
          revoke_reason: reason,
        });
        changed.push({ ...row });
      } else if (event === "disputed" && row.status === "active") {
        Object.assign(row, {
          status: "disputed",
          revoked_at: this.iso(),
          revoke_reason: reason,
        });
        changed.push({ ...row });
      } else if (event === "dispute_won" && row.status === "disputed") {
        if (row.stripe_checkout_session_id === null) {
          Object.assign(row, {
            status: "revoked",
            revoke_reason: "dispute_won",
          });
        } else if (
          this.purchases.some((o) =>
            o.id !== row.id && o.status === "active" &&
            o.user_id === row.user_id && o.collection_id === row.collection_id
          )
        ) {
          Object.assign(row, {
            status: "duplicate",
            revoke_reason: "dispute_won_rebought",
          });
          refund.push(row.id);
        } else {
          Object.assign(row, {
            status: "active",
            revoked_at: null,
            revoke_reason: null,
          });
        }
        changed.push({ ...row });
      } else if (event === "dispute_lost" && row.status === "disputed") {
        Object.assign(row, {
          status: "revoked",
          revoked_at: this.iso(),
          revoke_reason: reason,
        });
        changed.push({ ...row });
      }
    }
    if (changed.length) {
      return Promise.resolve({
        outcome: "changed",
        purchases: changed,
        refund_needed: refund,
      });
    }
    if ((event === "refunded" || event === "disputed") && rows.length === 0) {
      const tomb = this.purchase({
        ...tombstone,
        id: undefined,
        user_ref: tombstone.user_ref ?? tombstone.user_id ?? "unknown",
        provider: "stripe",
        stripe_payment_intent_id: paymentIntent,
        stripe_checkout_session_id: null,
        collection_id: event === "refunded"
          ? null
          : tombstone.collection_id ?? null,
        status: event,
        revoked_at: this.iso(),
        revoke_reason: reason,
      });
      this.purchases.push(tomb);
      return Promise.resolve({
        outcome: "tombstone",
        purchases: [{ ...tomb }],
        refund_needed: [],
      });
    }
    return Promise.resolve({
      outcome: "unchanged",
      purchases: [],
      refund_needed: [],
    });
  }

  owns(userId: string, collectionId: string) {
    const at = this.now().getTime();
    return Promise.resolve(
      this.purchases.some((p) =>
        p.user_id === userId && p.collection_id === collectionId &&
        p.status === "active" &&
        (p.expires_at === null || Date.parse(p.expires_at) > at)
      ),
    );
  }

  private credits(userId: string, allowSandbox: boolean) {
    const at = this.now().getTime();
    return this.purchases.filter((p) =>
      p.user_id === userId && p.status === "credit" &&
      (allowSandbox || !p.is_sandbox) &&
      (p.expires_at === null || Date.parse(p.expires_at) > at)
    );
  }

  usableCredit(userId: string, productId: string, allowSandbox: boolean) {
    return Promise.resolve(
      this.credits(userId, allowSandbox).find((p) =>
        p.product_id === productId
      ) ?? null,
    );
  }

  creditCount(
    userId: string,
    allowSandbox: boolean,
    channel?: RevenueCatChannel,
  ) {
    return Promise.resolve(
      this.credits(userId, allowSandbox).filter((p) =>
        !channel ||
        (p.product_id ?? "").startsWith("mac_") ===
          (channel === "mac_app_store")
      ).length,
    );
  }

  purchaseByStoreIds(store: string | null, rc: string | null) {
    return Promise.resolve(
      this.purchases.find((p) =>
        (store !== null && p.store_transaction_id === store) ||
        (rc !== null && p.rc_transaction_id === rc)
      ) ?? null,
    );
  }

  purchaseByCheckoutSession(sessionId: string) {
    return Promise.resolve(
      this.purchases.find((p) => p.stripe_checkout_session_id === sessionId) ??
        null,
    );
  }

  fillStoreMoney(storeTransactionId: string, money: Partial<PurchaseRow>) {
    this.calls.push("fillStoreMoney");
    for (const p of this.purchases) {
      if (p.store_transaction_id === storeTransactionId) {
        Object.assign(p, money);
      }
    }
    return Promise.resolve();
  }

  intent(id: string) {
    const found = this.intents.find((i) => i.id === id);
    return Promise.resolve(found ? { ...found } : null);
  }

  unclaimedIntents(userId: string, productId: string) {
    return Promise.resolve(
      this.intents.filter((i) =>
        i.user_id === userId && i.product_id === productId &&
        i.status !== "claimed"
      ).map((i) => ({ ...i })),
    );
  }

  premiumEligible(userId: string) {
    const at = this.now().getTime();
    return Promise.resolve(
      this.subscriptions.some((s) =>
        s.user_id === userId && s.status === "active" &&
        (s.current_period_end === null ||
          Date.parse(s.current_period_end) > at)
      ),
    );
  }

  /** user_premium_view.is_premium, roughly: active, trialing or past_due in period. */
  premiumMember(userId: string) {
    const at = this.now().getTime();
    return Promise.resolve(
      this.subscriptions.some((s) =>
        s.user_id === userId &&
        ["active", "trialing", "past_due"].includes(s.status) &&
        (s.current_period_end === null
          ? s.status !== "past_due"
          : Date.parse(s.current_period_end) > at)
      ),
    );
  }

  userIsPermanent(userId: string) {
    return Promise.resolve(
      this.users.has(userId) ? this.users.get(userId) === false : null,
    );
  }

  stripeCustomerId(userId: string) {
    return Promise.resolve(this.customers.get(userId) ?? null);
  }

  saveStripeCustomer(userId: string, customerId: string) {
    if (!this.customers.has(userId)) this.customers.set(userId, customerId);
    return Promise.resolve();
  }

  openCheckoutSession(
    userId: string,
    collectionId: string,
    priceTier: number,
    validUntil: Date,
  ) {
    return Promise.resolve(
      this.sessions.filter((s) =>
        s.user_id === userId && s.collection_id === collectionId &&
        s.price_tier === priceTier && s.status === "open" &&
        Date.parse(s.expires_at) > validUntil.getTime()
      ).at(-1) ?? null,
    );
  }

  insertCheckoutSession(row: CheckoutRow) {
    if (this.sessions.some((s) => s.session_id === row.session_id)) {
      throw new Error("duplicate session");
    }
    this.sessions.push({ ...row });
    return Promise.resolve();
  }

  checkoutSession(sessionId: string) {
    const found = this.sessions.find((s) => s.session_id === sessionId);
    return Promise.resolve(found ? { ...found } : null);
  }

  setCheckoutStatus(sessionId: string, status: "complete" | "expired") {
    for (const s of this.sessions) {
      if (s.session_id === sessionId && s.status === "open") s.status = status;
    }
    return Promise.resolve();
  }

  otherOpenCheckoutSessions(
    userId: string,
    collectionId: string,
    exceptSessionId: string,
  ) {
    return Promise.resolve(
      this.sessions.filter((s) =>
        s.user_id === userId && s.collection_id === collectionId &&
        s.status === "open" && s.session_id !== exceptSessionId
      ).map((s) => ({ ...s })),
    );
  }
}
