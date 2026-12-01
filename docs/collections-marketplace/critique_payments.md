# Collections marketplace design: payments and store correctness review

I checked the design against the code in chessever-frontend, chessever_frontend_desktop and chessever_frontend_desktop_oss, plus read-only SQL on `oelbsuggrzyqwzmvidju`. Most of the line numbers the design cites are correct. The defects below are ordered by severity, and each one ends with its fix.

## Blocking defects

### 1. `collection_purchases.user_id ... on delete restrict` breaks in-app account deletion (Apple 5.1.1(v))
- **Code:** `delete_user_account()` (`/Users/berkay/projects/chessever-frontend/supabase/migrations/005_create_delete_user_account_function.sql`) just runs `DELETE FROM auth.users` and relies on every user table cascading. `AuthRepository.deleteAccount` calls it (`lib/repository/authentication/auth_repository.dart:969-983`).
- **Production today:** the only non-cascading foreign key to `auth.users` is `admin_portal.email_campaigns.created_by`.
- **Effect:** with `restrict`, every buyer's deletion fails with a foreign-key error.
- **Second instance:** `collection_purchases.intent_id references collection_purchase_intents(id)` uses the default NO ACTION. Intents cascade on user delete, so the intent delete is blocked too.
- **Fix:**
  - Drop the foreign key on `collection_purchases.user_id`, or make it `on delete set null` with the column nullable. Keep the row as an accounting record.
  - Make `intent_id` `on delete set null`.
  - Add a test that deletes a user who has purchase rows.

### 2. The ledger constraint rejects the design's own "refunded credit is just closed"
- `check ((status = 'credit') = (collection_id is null))` means a credit with a null `collection_id` can never move to `refunded`. The RevenueCat CANCELLATION branch fails the constraint, returns 500, and RevenueCat retries for days.
- **Fix:** replace it with two checks:
  - `check (status <> 'credit' or collection_id is null)`
  - `check (status not in ('active','disputed','duplicate') or collection_id is not null)`

### 3. The Stripe idempotency key collides with a parameter that changes every second
- **Problem:** the key is `col:${uid}:${collection_id}:${tier}:${floor(now/60s)}`, but the body carries `expires_at: now+30min`, which is computed per request. Stripe rejects a reused key whose parameters differ (`idempotency_error`, 400). So a client retry or double-click inside the same minute gets an error instead of the original session.
- **Fix:** either derive `expires_at` from the same minute bucket, or drop the key and keep an `open_checkout_sessions(user_id, collection_id, session_id, url, expires_at)` row: return the open session if one exists, otherwise create one.

### 4. `expires_at: now+30min` is at Stripe's minimum
- Stripe requires `expires_at` to be at least 30 minutes after session creation. Clock skew and request latency make exactly 1800 s fail intermittently.
- **Fix:** use 31–35 minutes.

### 5. A refund that arrives before the grant, or a later reconcile, can bring a refunded purchase back
- **RevenueCat:** CANCELLATION "matches on `transaction_id`". If the claim never landed (the client died and the webhook backstop failed), there is no row, so the refund is a no-op. A later `reconcile` or claim then inserts the transaction from `non_subscriptions` as active or credit. I am not sure whether RevenueCat v1 removes or marks refunded non-subscriptions, so this cannot be ruled out.
- **Stripe:** the same thing happens when `charge.refunded` or `charge.dispute.created` is delivered before `checkout.session.completed`. Stripe does not guarantee event order.
- **Fix:**
  - On an unmatched refund or dispute, insert a tombstone row (`status='refunded'`, `collection_id null`, `store_transaction_id` or `stripe_payment_intent_id` set). The unique index then blocks a later grant.
  - In the Stripe grant and pull-grant, retrieve the PaymentIntent with `latest_charge` and refuse to grant when `amount_refunded == amount` or the charge is `disputed`.

### 6. Mac App Store gap breaks guideline 3.1.3(b) and 3.1.1
- **The rule:** 3.1.3(b) (multiplatform) lets an app unlock content bought elsewhere only if those items are also available as in-app purchases in the app.
- **The design (§5.6, §8.1 step 7):**
  - It starts sales with `COLLECTION_SALES_PLATFORMS=stripe,app_store,play_store` and adds `mac_app_store` later.
  - Meanwhile the Mac App Store build unlocks collections bought on the web and shows a price with "Not available in this edition yet."
- **Why that fails:** a visible price for something not sold in the app is a call to buy elsewhere under 3.1.1. Unlocking web purchases without an in-app option breaks 3.1.3(b).
- **Same risk elsewhere:** any per-platform kill switch that turns off `app_store` while `stripe` stays on.
- **Fix:** paid collections must be invisible in an edition whose store products are not live: treat them like the old-build `offers=1`-absent path, with no price and no listing. Or do not turn on paid modes until the `mac_col_*` products are approved. A pause must hide the price, not only disable the buy button.

### 7. Intent superseding and the webhook backstop can attach money to the wrong collection
- **What the design does:**
  - It keeps one pending intent per `(user, product_id)` and marks older ones `superseded`.
  - The webhook claims "the newest pending intent before purchased_at".
- **Scenario:**
  1. Phone creates an intent for book A ($29.99), and the sheet stays open.
  2. iPad or desktop creates an intent for book B ($29.99), and A is superseded.
  3. The phone's purchase completes. The webhook gives it to B, and the client's claim for A hits a superseded intent (the design leaves this case undefined).
  4. The iPad purchase for B then becomes a "credit".
- **Same failure for pending payments:** Ask to Buy, Play pending payments and slow cash methods take longer than the 24 h intent life.
- **Fix:**
  - Allow several open intents. The client claim, which names its `intent_id`, is authoritative for any unclaimed intent of that user and product (pending, superseded or expired).
  - The webhook backstop assigns only when exactly one unclaimed intent exists in the window; otherwise it records a credit.
  - Handle `PurchasesErrorCode.paymentPendingError` in `purchaseCollectionProduct` as "payment pending", not as a failure, and persist the intent so it can be claimed later.
  - Credits must be shown (account screen and the popup). Today a credit is offered only when the reader reopens a collection at exactly the same `product_id`; a reprice strands it with no refund path on Apple.

## Important defects

### 8. Concurrent writes are not specified as idempotent
- **Claim and webhook racing on one transaction:** the `(provider, store_transaction_id)` insert hits `23505`. The loser must re-read the row and answer `granted`, not 500.
- **Two transactions for the same collection** (two devices): `collection_purchases_one_active` hits `23505`. The loser must become a `credit` (mobile) or `duplicate` plus refund (Stripe) inside the same handler. Otherwise RevenueCat or Stripe retries forever.
- **Dispute won after a re-buy:** reactivating the disputed row violates `one_active`. Mark it `duplicate` and refund instead.
- **Auto-refund retries:** a webhook retry re-calls `stripe.refunds.create`. Pass `idempotencyKey: refund:<payment_intent>`.
- **Concurrent intent inserts:** "supersede, then insert" is not atomic under the partial unique index. Retry once on `23505`.
- **Credit application:** must update the credit row itself (set `collection_id`, `status='active'`, keep `store_transaction_id`), never insert a new row. Otherwise a later Apple or Google refund of that transaction cannot find and revoke the collection.

### 9. Premium discount is available to trials and billing-grace users
- `user_premium_view.is_premium` is true for `status in ('active','trialing')` and for `past_due` within the period (checked by SQL on production).
- `revenuecat-sync` writes `trialing` for RevenueCat trials (`/Users/berkay/projects/chessever_frontend_desktop_oss/supabase/functions/revenuecat-sync/index.ts:~297-301`).
- **Exploit:** start a free trial, buy every `paid_discount` book at the Premium tier, then cancel the trial. Ownership survives the lapse by design.
- **Fix:** the `viewerPrice` eligibility should require `status='active'`, or `trialing` only after the first paid invoice. Read `status`, not `is_premium`, in both `collection-purchase` and gamebase.

### 10. Stripe dispute outcomes are incomplete
- The §5.4 table maps only `won → active`.
- **Fix:** `charge.dispute.closed` with `lost` or `warning_closed` must set the row to `revoked`, with `revoke_reason` set to the dispute status. This mirrors `stripe-webhook/index.ts:1241-1252`, where everything except `won` keeps access off.
- **Recommended:** handle `radar.early_fraud_warning.created` by refunding proactively, which avoids the $15 dispute fee on a $9.99–$399.99 digital good.

### 11. Duplicate Stripe purchases are fixed by refunding instead of prevented
- The design creates a new session on every click across minutes, tabs and desktop plus web. Every duplicate costs the non-returned Stripe fee plus the adaptive-pricing FX fee.
- **Fix:** reuse the open session (see #3). When a grant succeeds, call `stripe.checkout.sessions.expire` on that user's other open sessions for the same collection. Keep the auto-refund as the last resort.

### 12. EU/UK withdrawal right and tax on Stripe
- **Withdrawal right:** a one-time digital-content sale to an EU or UK consumer keeps the 14-day withdrawal right unless the buyer expressly consents to immediate delivery and acknowledges losing it (CRD art. 16(m)).
  - Fix: add `consent_collection: { terms_of_service: 'required' }` and `custom_text.terms_of_service_acceptance` with that waiver, plus the marketplace Terms (§9 item 6).
- **Tax:** `automatic_tax` is off (`stripe-checkout/index.ts:393`). On Stripe, ChessEver is the merchant of record and owes VAT/OSS from the first euro on B2C digital sales. Apple and Google remit this tax themselves.
  - Fix: decide open question 5 before launch, not after.
- **Author payouts:** must be computed on net amounts.
  - Stripe: read `charge.balance_transaction` (fee, net, settlement currency). With adaptive pricing, `amount_total` is in the buyer's currency, not USD.
  - RevenueCat: store the event's `commission_percentage` and `tax_percentage`, not only `price` and `price_in_purchased_currency`. Today `paid_usd_cents` is gross, including the estimated VAT.

### 13. Google Play refund detection is unverified
- RevenueCat sends CANCELLATION (`cancel_reason CUSTOMER_SUPPORT`) for refunded App Store non-subscriptions. I am not certain it reliably detects Play one-time refunds or voids made outside its own refund API.
- **Fix:** add a daily job on Play's Voided Purchases API (`purchases.voidedpurchases.list`, type 0), matching on order id, and add a Play refund to the §8.1 rehearsal.
- **Apple:** turn on RevenueCat's Apple refund-request handling (CONSUMPTION_REQUEST responses). Consumables that were already delivered are otherwise refunded easily.

### 14. Android rejects a second purchase of the same tier until consumption finishes
- RevenueCat consumes a Play consumable only after posting it. If the reader buys two $29.99 books back to back, or consumption failed earlier, Play returns `ITEM_ALREADY_OWNED` (`productAlreadyPurchasedError`).
- **Fix:** map that error to a "Finishing your previous purchase" state, run `Purchases.syncPurchases` and then `reconcile`, and retry.
- **Fix:** the RevenueCat product type must be Consumable for all 120 products. A product set to non-consumable is acknowledged rather than consumed, which permanently blocks that tier on Android.

### 15. Data exposure through RLS
- The design grants `select` on the whole `collection_purchases` table to authenticated users. That exposes `raw`, `stripe_customer_id`, `author_ref`, `revoke_reason` and `rc_event_id`.
- A `security_invoker` view still needs table privileges, so grant columns instead:
  - `grant select (id, user_id, collection_id, collection_slug, collection_title, provider, price_tier, status, granted_at, expires_at) on public.collection_purchases to authenticated;`
- Do the same for the intents table.

### 16. A RevenueCat-mirrored Stripe sale could pay affiliate commission (unverified)
- **Existing behaviour:** `stripe-webhook` mirrors only subscriptions and lifetime into RevenueCat, through `/v1/receipts` (`stripe-webhook/index.ts:157-180, 288, 889`).
- **The open question:** whether the RevenueCat dashboard's Stripe app has automatic Checkout tracking on. If it does, collection sessions (`client_reference_id = uid`) arrive as `NON_RENEWING_PURCHASE store=STRIPE`.
- **Why that matters:** `revenuecat-webhook/index.ts:289` does not early-return for Stripe non-renewing purchases, and the product id would be `prod_…`, not `col_…`. So the new branch would not catch it, and the event would fall through to the affiliate conversion insert (`:575-593`).
- **Fix:** confirm auto-tracking is off. Also make the branch return early for any event whose RevenueCat `product_id` is the collection Stripe product.

## Smaller defects and corrections

### 17. Line numbers in the RevenueCat webhook
- `syncSubscriptionEvent` is at `/Users/berkay/projects/chessever-frontend/supabase/functions/revenuecat-webhook/index.ts:238-242`, not 233-237.
- Analytics is assigned at `:252-279` and only written in `finally` (`:629`).
- An early-returning collection branch placed before line 238 must set `analyticsEvent` itself; it must not call `recordPaymentAnalytics` directly as well, or the analytics are written twice.

### 18. Ledger values must come from RevenueCat, not the client
- Store RevenueCat's `store_transaction_id` and `store` (APP_STORE / PLAY_STORE / MAC_APP_STORE → `provider`) from the REST record, never the client-sent id or the intent's `platform`. This keeps the refund match in #5 working whichever account the event's `app_user_id` names after a transfer.
- Derive `is_sandbox` from RevenueCat as well.
- Apple offer codes and Play promo codes produce 0-priced transactions, which become credits. The payout and `paid_usd_cents` logic must allow 0.

### 19. Reconcile on every app start
- Calling `reconcile` on every launch means one RevenueCat REST call per user per launch.
- **Fix:** call it only when a locally persisted unclaimed transaction exists, or when `CustomerInfo.nonSubscriptionTransactions` (free, from the SDK cache) contains a `col_` transaction id the client has not seen confirmed.
- Note: `RevenueCatService.syncPurchases` already avoids transfers (`revenue_cat_service.dart:590-603`); keep it that way.

### 20. Confirm pull-grant needs the same checks as the webhook
- The pull-grant on `GET collection-purchase?session_id=` must also check `session.livemode`, `metadata.purchase_kind === 'collection'`, `status === 'complete'` and the refund/dispute state from #5.
- It should return `processing` for `payment_status === 'unpaid'` (delayed methods), so the desktop poll does not give up silently after 3 minutes.
- Either restrict the session to instant payment methods or tell the reader that bank payments unlock later.

### 21. Stripe customer creation key
- The idempotency key `cust:<uid>` fails with 400 within 24 h if the email parameter differs.
- **Fix:** look up `user_stripe_customers` first and create without a key, as the existing code does.

### 22. Store setup checks
- **App Review:** 40 identically described consumables ("ChessEver collection $X") invite questions under 3.1.1, and the consumable-for-permanent-unlock choice is open question 6.
  - Fix: in the review note, say that ownership is account-bound and restored from the server ledger on every device.
  - Alternative to evaluate: Apple's Advanced Commerce API, which is meant for large catalogs of one-time items. I am not certain RevenueCat supports it.
- **Google Play:** Play's newer one-time product model is managed through `monetization.onetimeproducts`. Verify which API `create_play_collection_products.py` must use; the legacy `inappproducts` may not apply.
- **Prices:** the $399.99 Play maximum and Apple's $209.99–$399.99 points are still unverified, as the design itself says.

### 23. Receipts
- Apple and Google email their own receipts.
- For Stripe, confirm the dashboard settings "Successful payments" and "invoice emails" are on. `invoice_creation` alone does not guarantee an email.

## Claims I verified as correct
- `stripe-webhook` does nothing harmful with collection sessions:
  - it upserts the customer and returns (`handleCheckoutCompleted`, `:950-993`);
  - it records purchase analytics for paid payment-mode sessions (`:1153-1162`);
  - lifetime is gated on `metadata.interval==='lifetime'` (`:971`, `:745`).
- Desktop success URLs already use `chessever://billing/...` (`stripe-checkout/index.ts:51-53`).
- `premium_paywall_sheet.dart:168-169` and `subscribe_state.dart:240-247` do treat any active entitlement as Premium.
- The Mac App Store edition uses RevenueCat via `purchases_flutter` (`lib/desktop/services/billing/mac_app_store_billing.dart`), so `/v1/subscribers` will see its transactions.
- `CollectionPremiumConfirm` (`collection_bindings.dart:148`) has no callers.
- The stale `/Users/berkay/projects/chessever-revenuecat-webhook` does map `NON_RENEWING_PURCHASE` (`index.ts:48`).