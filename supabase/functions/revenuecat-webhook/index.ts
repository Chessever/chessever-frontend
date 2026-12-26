import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.39.0";
import {
  type PaymentAnalyticsEvent,
  recordPaymentAnalytics,
} from "../_shared/payment-analytics.ts";
import {
  affectedAccounts,
  syncSubscriptionEvent,
} from "./subscription-sync.ts";
import {
  collectionWebhookDeps,
  handleCollectionEvent,
  isCollectionEvent,
} from "./collection-purchases.ts";

console.log("RevenueCat Webhook Function Started!");

const ATTRIBUTION_WINDOW_MS = 14 * 24 * 60 * 60 * 1000;

type Platform = "ios" | "android" | "web" | "unknown";
type AttributionSource = "install" | "stamp" | "offer_code";

type SubscriberAttributes = Record<string, { value?: string }>;

type ReferralRow = {
  affiliate_code: string;
  is_sandbox: boolean;
  created_at: string | null;
  install_at: string | null;
  appsflyer_data: Record<string, unknown> | null;
  platform: Platform | null;
};

type AffiliateRow = {
  code: string;
  commission_rate: number | string;
  is_active: boolean;
};

function storeToPlatform(store: string | undefined): Platform {
  if (!store) return "unknown";
  const s = store.toLowerCase();
  if (s === "app_store" || s === "mac_app_store" || s === "apple") {
    return "ios";
  }
  if (
    s === "play_store" ||
    s === "amazon" ||
    s === "google" ||
    s === "google_play"
  ) {
    return "android";
  }
  if (s === "stripe" || s === "rc_billing" || s === "web") return "web";
  return "unknown";
}

function nonEmpty(value: unknown): string | null {
  if (value === null || value === undefined) return null;
  const str = String(value).trim();
  return str.length === 0 || str === "null" ? null : str;
}

function attrValue(attrs: SubscriberAttributes, key: string): string | null {
  return nonEmpty(attrs[key]?.value);
}

function isNonOrganicStatus(value: unknown): boolean {
  const status = nonEmpty(value)?.toLowerCase();
  return status === "non-organic" || status === "nonorganic";
}

function parseDate(value: unknown): Date | null {
  const raw = nonEmpty(value);
  if (!raw) return null;

  if (/^\d{10}$/.test(raw)) return new Date(Number(raw) * 1000);
  if (/^\d{13}$/.test(raw)) return new Date(Number(raw));

  const normalized = raw.includes("T") ? raw : raw.replace(" ", "T");
  const withZone = /(?:Z|[+-]\d{2}:?\d{2})$/.test(normalized)
    ? normalized
    : `${normalized}Z`;
  const parsed = new Date(withZone);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

function dateFromMillis(value: unknown): Date | null {
  if (typeof value !== "number" || !Number.isFinite(value)) return null;
  return new Date(value);
}

function eventDate(event: Record<string, unknown>): Date {
  return (
    dateFromMillis(event.purchased_at_ms) ??
      dateFromMillis(event.event_timestamp_ms) ??
      new Date()
  );
}

function referralInstallDate(referral: ReferralRow): Date | null {
  return (
    parseDate(referral.install_at) ??
      parseDate(referral.appsflyer_data?.install_time) ??
      parseDate(referral.created_at)
  );
}

function installDateFromAttributes(attrs: SubscriberAttributes): Date | null {
  return (
    parseDate(attrValue(attrs, "appsflyer_attribution_at")) ??
      parseDate(attrValue(attrs, "redemption_attribution_at")) ??
      parseDate(attrValue(attrs, "appsflyer_install_at")) ??
      parseDate(attrValue(attrs, "redemption_install_at")) ??
      parseDate(attrValue(attrs, "install_at"))
  );
}

function referralIsNonOrganic(referral: ReferralRow): boolean {
  return isNonOrganicStatus(referral.appsflyer_data?.af_status);
}

function attributesAreNonOrganic(attrs: SubscriberAttributes): boolean {
  return (
    isNonOrganicStatus(attrValue(attrs, "appsflyer_af_status")) ||
    isNonOrganicStatus(attrValue(attrs, "redemption_af_status"))
  );
}

function withinAttributionWindow(
  installAt: Date | null,
  convertedAt: Date,
): boolean {
  if (!installAt) return false;
  const ageMs = convertedAt.getTime() - installAt.getTime();
  return ageMs >= 0 && ageMs <= ATTRIBUTION_WINDOW_MS;
}

async function findActiveAffiliate(
  supabase: ReturnType<typeof createClient>,
  code: string,
): Promise<AffiliateRow | null> {
  const variants = Array.from(
    new Set([code, code.toLowerCase(), code.toUpperCase()]),
  );
  const { data, error } = await supabase
    .from("affiliates")
    .select("code, commission_rate, is_active")
    .in("code", variants)
    .eq("is_active", true)
    .limit(1)
    .maybeSingle();
  if (error) throw error;
  return data as AffiliateRow | null;
}

type CommissionRow = {
  id: string;
  status: string;
  rc_event_id: string;
  purchase_metadata: Record<string, unknown> | null;
};

/** Reverses the commission of the one refunded store transaction. Every renewal
 * has its own transaction, and the partner keeps the other months. A refund
 * that names no commission for sure changes nothing: the log and the answer
 * (RevenueCat keeps it with the event) say that a person has to look. */
async function refundCommission(
  supabase: ReturnType<typeof createClient>,
  refund: {
    eventId: string;
    userId: string;
    transactionId: string | null;
    refundedAt: string;
    isSandbox: boolean;
    lifetimeOnly: boolean;
  },
): Promise<string> {
  let query = supabase
    .from("affiliate_conversions")
    .select("id, status, rc_event_id, purchase_metadata")
    .eq("referred_user_id", refund.userId)
    .eq("is_sandbox", refund.isSandbox)
    .eq("is_trial_period", false)
    .not("rc_event_id", "is", null);
  if (refund.lifetimeOnly) {
    query = query.eq("event_type", "NON_RENEWING_PURCHASE");
  }
  const { data, error } = await query;
  if (error) throw error;
  const rows = (data ?? []) as CommissionRow[];
  if (!rows.length) return "No commission for this customer";

  const { transactionId } = refund;
  let matched: CommissionRow[] = [];
  if (transactionId) {
    matched = rows.filter((row) =>
      (row.purchase_metadata?.revenuecat as
        | { transaction_id?: unknown }
        | undefined)?.transaction_id === transactionId
    );
    if (!matched.length) {
      // Commissions from before the row kept its transaction: the payment
      // report of the same purchase event has it.
      const { data: reports, error: reportError } = await supabase
        .from("payment_analytics_outbox")
        .select("event_key")
        .in("event_key", rows.map((row) => `revenuecat:${row.rc_event_id}`))
        .eq("event_name", "purchase")
        .eq("transaction_id", transactionId);
      if (reportError) throw reportError;
      const keys = new Set(
        (reports as { event_key: string }[] ?? []).map((report) =>
          report.event_key
        ),
      );
      matched = rows.filter((row) => keys.has(`revenuecat:${row.rc_event_id}`));
    }
  }

  if (!matched.length) {
    if (rows.every((row) => row.status === "refunded")) {
      return "No open commission for this refund";
    }
    console.error(
      `REFUND NEEDS REVIEW: event ${refund.eventId}, transaction ${transactionId} matches none of the customer's ${rows.length} commissions. Nothing was changed.`,
    );
    return "Refund needs review: no commission matched, nothing changed";
  }

  let needsReview = false;
  for (const row of matched) {
    if (row.status === "refunded") continue;
    const paid = row.status === "paid";
    const { data: updated, error: updateError } = await supabase
      .from("affiliate_conversions")
      .update(
        paid
          ? {
            purchase_metadata: {
              ...row.purchase_metadata,
              refund_after_payout: {
                rc_event_id: refund.eventId,
                transaction_id: transactionId,
                refunded_at: refund.refundedAt,
              },
            },
          }
          : { status: "refunded" },
      )
      .eq("id", row.id)
      .eq("status", row.status)
      .select("id");
    if (updateError) throw updateError;
    // Paid out or cleared in this moment: RevenueCat's retry reads it again.
    if (!updated?.length) throw new Error("Commission changed during refund");
    if (paid) {
      needsReview = true;
      console.error(
        `REFUND NEEDS REVIEW: event ${refund.eventId}, commission ${row.id} was already paid out. It stays paid, with a note.`,
      );
    }
  }
  return needsReview
    ? "Refund needs review: the commission was already paid out"
    : "Refund processed";
}

Deno.serve(async (req) => {
  let analyticsEvent: PaymentAnalyticsEvent | null = null;
  try {
    if (req.method !== "POST") {
      return new Response(JSON.stringify({ error: "Method not allowed" }), {
        status: 405,
        headers: { "Content-Type": "application/json" },
      });
    }

    // Only authenticated provider events may change subscription access.
    const expectedAuth = Deno.env.get("REVENUECAT_WEBHOOK_AUTH");
    if (!expectedAuth) {
      return new Response("Webhook authentication is not configured", {
        status: 503,
      });
    }
    {
      const provided = req.headers.get("authorization") ?? "";
      if (provided !== expectedAuth) {
        console.warn("Rejected webhook: bad Authorization header");
        return new Response(JSON.stringify({ error: "Unauthorized" }), {
          status: 401,
          headers: { "Content-Type": "application/json" },
        });
      }
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const supabaseKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const supabase = createClient(supabaseUrl, supabaseKey);

    const body = await req.json();
    const event = body.event as Record<string, unknown> | undefined;

    if (!event) {
      return new Response(
        JSON.stringify({ error: "No event object found in payload" }),
        {
          status: 400,
          headers: { "Content-Type": "application/json" },
        },
      );
    }

    const isSandbox = event.environment === "SANDBOX";
    const eventType = String(event.type ?? "");
    const appUserId = affectedAccounts(event)[0] ??
      String(event.app_user_id ?? "");
    const eventId = String(event.id ?? "");
    const productId = nonEmpty(event.product_id);
    const price = typeof event.price === "number" ? event.price : 0;
    const currency = nonEmpty(event.currency) ?? "USD";
    const cancelReason = nonEmpty(event.cancel_reason);
    const isStripe = nonEmpty(event.store)?.toUpperCase() === "STRIPE";
    const platform = storeToPlatform(nonEmpty(event.store) ?? undefined);
    const periodType = nonEmpty(event.period_type);
    const convertedAt = eventDate(event);

    const isInitial = eventType === "INITIAL_PURCHASE";
    const isRenewal = eventType === "RENEWAL";
    const isNonRenew = eventType === "NON_RENEWING_PURCHASE";
    const isTrialPeriod = event.is_trial_period === true ||
      periodType === "TRIAL";
    const isTrialStarted = eventType === "TRIAL_STARTED" ||
      (isInitial && isTrialPeriod);
    const isTrialConverted = eventType === "TRIAL_CONVERTED" ||
      (isRenewal && event.is_trial_conversion === true);
    const isTrialCancelled = eventType === "TRIAL_CANCELLED";
    const isPurchase = (isInitial && !isTrialPeriod) ||
      isRenewal ||
      isNonRenew ||
      isTrialConverted;
    const isRefund = eventType === "CANCELLATION" &&
      (cancelReason === "CUSTOMER_SUPPORT" ||
        cancelReason === "FRAUD" ||
        cancelReason === "REFUND");

    console.log(
      `Event: ${eventType} env=${event.environment} user=${appUserId} store=${event.store} period=${periodType}`,
    );

    // Paid collections (product ids on the col_ ladder) are consumables with
    // no entitlement: record them in the collection ledger and stop. They
    // never sync subscriptions and never earn affiliate commission. The
    // branch sets analyticsEvent itself so the finally records it once.
    if (isCollectionEvent(event)) {
      const outcome = await handleCollectionEvent(
        event,
        collectionWebhookDeps(supabase),
      );
      analyticsEvent = outcome.analyticsEvent;
      return Response.json(outcome.body, { status: outcome.status });
    }

    // Transfers have no app_user_id or product_id. The shared reconciler reads
    // current receipts for both accounts; stale deliveries cannot restore an
    // expired or transferred purchase. A failed sync returns 500 for RC retry.
    await syncSubscriptionEvent(
      event,
      supabaseUrl,
      Deno.env.get("REVENUECAT_SYNC_TOKEN") ?? "",
    );

    // Native receipts, including refunds, are recorded independently of affiliate
    // eligibility. Stripe owns every web revenue postback, including Lifetime.
    if (
      !isStripe && affectedAccounts(event).length &&
      ((isPurchase && !isTrialPeriod) || isRefund)
    ) {
      const paid = typeof event.price_in_purchased_currency === "number"
        ? event.price_in_purchased_currency
        : price;
      const nativeAppId = String(event.store).toUpperCase() === "PLAY_STORE"
        ? "com.chessEver.app"
        : String(event.store).toUpperCase() === "APP_STORE"
        ? "id6752567269"
        : Deno.env.get("APPSFLYER_MAC_APP_ID") ?? null;
      analyticsEvent = {
        event_key: `revenuecat:${eventId}`,
        channel: "mobile",
        provider: "revenuecat",
        user_id: appUserId,
        appsflyer_id: attrValue(
          (event.subscriber_attributes ?? {}) as SubscriberAttributes,
          "$appsflyerId",
        ),
        app_id: nativeAppId,
        event_name: isRefund ? "refund" : "purchase",
        transaction_id: String(event.transaction_id ?? eventId),
        amount: isRefund ? -Math.abs(paid) : paid,
        currency: (typeof event.price_in_purchased_currency === "number"
          ? currency
          : "USD").toUpperCase(),
        occurred_at: (isRefund
          ? dateFromMillis(event.event_timestamp_ms) ?? convertedAt
          : convertedAt).toISOString(),
        is_sandbox: isSandbox,
      };
    }

    // Stripe mirrors receipts into RevenueCat, but stripe-webhook already owns
    // subscription commissions, trials and invoice refunds. Synchronize access
    // above, then leave that ledger to Stripe. Lifetime commissions still live
    // here: Stripe grants access for one-time payments without crediting them.
    if (isStripe && !isNonRenew && !(isRefund && productId)) {
      return new Response(
        JSON.stringify({ message: "Affiliate event handled by Stripe" }),
        {
          status: 200,
          headers: { "Content-Type": "application/json" },
        },
      );
    }

    // EXPIRATION fires when the user's entitlement actually ends (auto-renew
    // off + period_end reached, or revoked). The subscription row above is
    // all that changes: nothing the user saved, liked or followed is removed.
    // A free account keeps everything it has and the client guards only stop
    // *new* adds past the free limits.
    if (eventType === "EXPIRATION") {
      return new Response(
        JSON.stringify({ message: "Subscription expiry recorded" }),
        {
          status: 200,
          headers: { "Content-Type": "application/json" },
        },
      );
    }

    if (!isPurchase && !isRefund && !isTrialStarted && !isTrialCancelled) {
      return new Response(
        JSON.stringify({ message: "Subscription state synchronized" }),
        {
          status: 200,
          headers: { "Content-Type": "application/json" },
        },
      );
    }

    if (isRefund) {
      const message = await refundCommission(supabase, {
        eventId,
        userId: appUserId,
        transactionId: nonEmpty(event.transaction_id),
        refundedAt: (dateFromMillis(event.event_timestamp_ms) ?? new Date())
          .toISOString(),
        isSandbox,
        // A Stripe subscription refund belongs to its invoice handler. Only
        // RevenueCat's lifetime purchase is reversed here.
        lifetimeOnly: isStripe,
      });
      return new Response(JSON.stringify({ message }), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    }

    if (isTrialCancelled) {
      let query = supabase
        .from("affiliate_conversions")
        .update({ status: "refunded" })
        .eq("referred_user_id", appUserId)
        .eq("is_sandbox", isSandbox)
        .eq("status", "trial");
      if (productId) query = query.eq("product_id", productId);
      const { error } = await query;
      if (error) throw error;

      return new Response(JSON.stringify({ message: "Trial cancelled" }), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    }

    const subAttrs = (event.subscriber_attributes ??
      {}) as SubscriberAttributes;
    // Flutter writes `appsflyer_affiliate_code` via Purchases.setAttributes()
    // when forwarding cached install metadata; `redemption_affiliate_code` is
    // the older key reserved for promo-code flows. Accept either so the
    // anonymous-RC → identified-Supabase race (trial fires before logIn) has
    // a recovery path when affiliate_referrals can't be joined by user id.
    const stampedAffiliateCode =
      attrValue(subAttrs, "redemption_affiliate_code") ??
        attrValue(subAttrs, "appsflyer_affiliate_code");

    let affiliateCode: string | null = null;
    let attributionSource: AttributionSource = "install";
    let installAt: Date | null = null;
    let referralPlatform: Platform | null = null;

    const { data: referral, error: referralReadError } = await supabase
      .from("affiliate_referrals")
      .select(
        "affiliate_code, install_at, created_at, appsflyer_data, platform, is_sandbox",
      )
      .eq("referred_user_id", appUserId)
      .maybeSingle();

    if (referralReadError) throw referralReadError;
    if (referral) {
      const referralRow = referral as ReferralRow;
      if (referralRow.is_sandbox !== isSandbox) {
        return Response.json({
          message: "Referral belongs to another environment",
        });
      }
      if (referralIsNonOrganic(referralRow)) {
        affiliateCode = referralRow.affiliate_code;
        installAt = referralInstallDate(referralRow);
        referralPlatform = referralRow.platform;
      } else {
        console.log(`Referral for ${appUserId} is not non-organic. Ignoring.`);
      }
    }

    if (
      !referral && !affiliateCode &&
      stampedAffiliateCode &&
      attributesAreNonOrganic(subAttrs)
    ) {
      const affiliate = await findActiveAffiliate(
        supabase,
        stampedAffiliateCode,
      );
      if (affiliate) {
        affiliateCode = affiliate.code;
        installAt = installDateFromAttributes(subAttrs);
        attributionSource = "stamp";
      }
    }

    // Only a store-confirmed code may establish code-only native attribution.
    // Client redemption attributes are informational and cannot grant commission.
    if (
      !referral && !affiliateCode && (isInitial || isNonRenew || isTrialStarted)
    ) {
      const offerCode = nonEmpty(event.offer_code)?.toLowerCase();
      if (offerCode && platform !== "web" && productId) {
        const { data: mapping, error: mappingError } = await supabase.from(
          "affiliate_native_offer_codes",
        )
          .select("affiliate_id, product_ids, expires_at, created_at")
          .eq("code", offerCode).eq("store", String(event.store).toUpperCase())
          .eq("is_active", true).maybeSingle();
        if (mappingError) throw mappingError;
        if (
          mapping && mapping.product_ids.includes(productId) &&
          (!mapping.expires_at ||
            convertedAt <= new Date(mapping.expires_at)) &&
          convertedAt >= new Date(mapping.created_at)
        ) {
          const { data: owner, error: ownerError } = await supabase.from(
            "affiliates",
          )
            .select("code, commission_rate, is_active").eq(
              "id",
              mapping.affiliate_id,
            ).eq("is_active", true).maybeSingle();
          if (ownerError) throw ownerError;
          if (owner) {
            affiliateCode = owner.code;
            installAt = convertedAt;
            attributionSource = "offer_code";
          }
        }
      }
    }

    if (!affiliateCode) {
      console.log(`User ${appUserId} has no eligible affiliate attribution.`);
      return new Response(
        JSON.stringify({ message: "User not referred by affiliate" }),
        {
          status: 200,
          headers: { "Content-Type": "application/json" },
        },
      );
    }

    let hasPriorPaidConversion = false;
    if (isRenewal && !isTrialConverted) {
      const { data: priorConversion, error: priorReadError } = await supabase
        .from("affiliate_conversions")
        .select("id")
        .eq("referred_user_id", appUserId)
        .eq("affiliate_code", affiliateCode)
        .eq("is_trial_period", false)
        .eq("is_sandbox", isSandbox)
        .in("status", ["pending", "cleared", "paid"])
        .limit(1)
        .maybeSingle();
      if (priorReadError) throw priorReadError;
      hasPriorPaidConversion = !!priorConversion;
    }

    if (
      !hasPriorPaidConversion &&
      !withinAttributionWindow(installAt, convertedAt)
    ) {
      console.log(
        `Affiliate attribution expired for ${appUserId}: install=${
          installAt?.toISOString() ?? "unknown"
        } conversion=${convertedAt.toISOString()}`,
      );
      return new Response(
        JSON.stringify({ message: "Affiliate attribution window expired" }),
        {
          status: 200,
          headers: { "Content-Type": "application/json" },
        },
      );
    }

    if (attributionSource !== "install") {
      const { error: backfillErr } = await supabase
        .from("affiliate_referrals")
        .insert({
          referred_user_id: appUserId,
          affiliate_code: affiliateCode,
          appsflyer_data: {
            source: attributionSource,
            via: "redemption",
            af_status: "Non-organic",
            ...(attributionSource === "offer_code"
              ? { offer_code: event.offer_code, verified_store: event.store }
              : {}),
          },
          install_at: installAt?.toISOString(),
          is_sandbox: isSandbox,
          platform,
        });
      if (backfillErr && backfillErr.code !== "23505") {
        throw backfillErr;
      } else if (backfillErr?.code === "23505") {
        // Re-evaluate the winning referral and its original timestamp on retry.
        // Continuing with the losing stamp could reset the qualifying window.
        throw new Error(
          "Referral established concurrently; retry to evaluate first attribution",
        );
      } else {
        console.log(
          `Back-filled affiliate_referrals via ${attributionSource} for ${appUserId} -> ${affiliateCode}`,
        );
      }
    }

    if (isTrialStarted) {
      const { error } = await supabase
        .from("affiliate_conversions")
        .insert({
          referred_user_id: appUserId,
          affiliate_code: affiliateCode,
          event_type: eventType || "TRIAL_STARTED",
          revenue_usd: 0,
          currency,
          commission_usd: 0,
          product_id: productId,
          rc_event_id: eventId,
          status: "trial",
          is_trial_period: true,
          is_sandbox: isSandbox,
          platform: referralPlatform ?? platform,
        });
      if (error && error.code !== "23505") throw error;

      return new Response(JSON.stringify({ message: "Trial recorded" }), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    }

    if (isPurchase) {
      const affiliate = await findActiveAffiliate(supabase, affiliateCode);

      if (!affiliate) {
        console.log(`Affiliate ${affiliateCode} missing/inactive`);
        return new Response(
          JSON.stringify({ message: "Affiliate not found or inactive" }),
          {
            status: 200,
            headers: { "Content-Type": "application/json" },
          },
        );
      }

      const commissionAmount = price * Number(affiliate.commission_rate);

      const { error } = await supabase
        .from("affiliate_conversions")
        .insert({
          referred_user_id: appUserId,
          affiliate_code: affiliate.code,
          event_type: eventType,
          revenue_usd: price,
          currency,
          commission_usd: commissionAmount,
          product_id: productId,
          rc_event_id: eventId,
          // A refund names this and not the event: see refundCommission.
          purchase_metadata: {
            revenuecat: { transaction_id: nonEmpty(event.transaction_id) },
          },
          status: "pending",
          is_trial_period: false,
          is_sandbox: isSandbox,
          platform: referralPlatform ?? platform,
        });

      if (error) {
        if (error.code === "23505") {
          console.log(`Duplicate event ${eventId} ignored.`);
          return new Response(
            JSON.stringify({ message: "Event already processed" }),
            {
              status: 200,
              headers: { "Content-Type": "application/json" },
            },
          );
        }
        throw error;
      }

      if (isTrialConverted && productId) {
        await supabase
          .from("affiliate_conversions")
          .update({ status: "cleared" })
          .eq("referred_user_id", appUserId)
          .eq("product_id", productId)
          .eq("is_sandbox", isSandbox)
          .eq("status", "trial");
      }

      return new Response(JSON.stringify({ message: "Conversion recorded" }), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    }

    return new Response(JSON.stringify({ message: "No-op" }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (err) {
    analyticsEvent = null;
    console.error("Critical Function Error:", err);
    return new Response(JSON.stringify({ error: "Internal Server Error" }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  } finally {
    if (analyticsEvent) await recordPaymentAnalytics(analyticsEvent);
  }
});
