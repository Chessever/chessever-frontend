# Paid collections: the binding contract (Trello #1457, 2026-12-01)

Read `design.md` (same folder) for the reasoning and the code it cites. **This file
overrides it wherever the two differ.** It folds in the three reviews
(`critique_*.md`). Every repo implements exactly these names and shapes, so the
pieces fit without talking to each other.

## 0. Product rules (from the product owner)

A collection has one of four modes, set per collection by a superadmin in the
chessever.com console:

| mode | Who reads it |
|---|---|
| `premium` | Premium members. Others see the existing "watch an ad or subscribe" popup. This is the default. |
| `free` | Everyone, with no popup. |
| `paid` | Buyers only, at one price, Premium members included. |
| `paid_discount` | Buyers only, with a full price and a lower price for Premium members. |

- **Prices** come only from the ladder: tier *n* (1-40) costs `999 + (n-1)*1000` US
  cents, which runs from 9.99 to 399.99.
- **Platforms:** the phone pays through RevenueCat (App Store, Play). Desktop and the
  website (chessever.com, which replaced app.chessever.com) pay through Stripe
  Checkout.
- **Purchases** are bound to the account and open the collection on every
  platform. A buyer keeps a collection through any later change of mode or
  price, and after unpublishing.
- **Rewarded ads** never open a paid mode.
- **Premium discount:** only a *paid, active* subscription earns the Premium price:
  `subscriptions.status = 'active'` with a current period. `trialing` and
  `past_due` pay full price.

## 1. Price ladder (three copies, one table test each)

```
LADDER_TIERS = 40
tierUsdCents(t)   = 999 + (t-1)*1000          // 1 -> 999, 40 -> 39999
tierProductId(t)  = "col_" + pad4(tierUsdCents(t))   // col_0999, col_1999, ..., col_9999, col_10999, ..., col_39999
tierFromProductId("col_2999") = 3 ; anything off the ladder -> null
```

- **Copies:**
  - gamebase `src/services/collection-price-ladder.ts`
  - chessever-frontend `supabase/functions/_shared/collection_price_ladder.ts`
  - chessever_web_frontend `src/lib/collection-price-ladder.ts`
- **Store products:** the same ids, all **consumable**, on iOS `com.chessever.app`
  and Android `com.chessEver.app`. RevenueCat products are type Consumable,
  attached to no entitlement and no offering.
- **Stripe:** one Product, "ChessEver collection", with 40 one-time USD Prices whose
  `lookup_key` equals the product id.
- **Mac App Store:** not sold in v1 (see §3 channels).

## 2. gamebase

### 2.1 Storage

- `collection.access` text accepts `free | premium | paid | paid_discount`. Null still
  means premium.
- New nullable smallint columns: `collection.price_tier` and
  `collection.premium_price_tier`. Constraint:
  - a paid mode requires a price tier;
  - only `paid_discount` has a Premium price tier;
  - tiers are in 1..40;
  - the Premium tier is lower than the price tier.
- New file `sql/collection-offers.sql` holds the idempotent migration, run by
  `npm run db:collection-offers`. `collections-bindings.sql` and Prisma are
  updated to match.

### 2.2 Channels: who may see paid collections

Every collections read from a new client carries the query parameter
`offers=<channel>`.

| channel | sent by |
|---|---|
| `app_store` | iOS app |
| `play_store` | Android app |
| `stripe` | desktop (Windows, Linux, direct macOS) and the chessever.com web app |
| `mac_app_store` | Mac App Store edition |
| `share` | chessever.com share pages and sitemap (read-only storefront, never sells) |

- **Gamebase env** `COLLECTION_SALES_CHANNELS` is a comma list (default empty).
- **"Sold here":** a paid collection (mode `paid` or `paid_discount`) is sold here
  when the channel is in that list or is `share`.
- **Not sold here** means the request has no `offers`, has an unknown channel, or
  has a channel missing from the list. In that case the paid collection is:
  - left out of every list, catalog, count, for-event, for-opening and story
    response;
  - answered with `404 {code:"update_required"}` by detail and game reads when
    `offers` is missing;
  - answered with `404 {code:"not_sold_here"}` otherwise.
- **Exception:** a superadmin whose token is for the primary project, and the
  owning publisher, still see it, so they can proof-read it.
- **Why:** old builds never see a paid book. The Mac App Store edition never
  shows one, because Apple 3.1.1 and 3.1.3(b) forbid both a price and an unlock
  without IAP. A store that is not ready yet is simply left out of the list.

### 2.3 Wire shape (additive)

**Summaries and details**, whenever `offers` is present:

```json
"access": "premium",
"offer": {
  "mode": "paid_discount",
  "price":        { "tier": 3, "productId": "col_2999", "usdCents": 2999 },
  "premiumPrice": { "tier": 2, "productId": "col_1999", "usdCents": 1999 }
}
```

- `access` keeps its legacy meaning: `free` stays `free`, every other mode is
  `premium`.
- `offer.price` is null unless the mode is paid. `premiumPrice` is null unless the
  mode is `paid_discount`.
- `offer` is the same for every viewer. List routes stay user-agnostic.

**The detail additionally carries, per viewer:**
- `"owned": true | false | null`, where null means the ownership check was
  unavailable.
- `"viewerPrice": "full" | "premium" | null`. This is a display hint only: the
  edge function decides the price.
- `contentLocked` and `lockReason`, as today. `lockReason` gains
  `"purchase_required"`.

**Gated reads** for a paid mode without ownership answer
`403 {code:"purchase_required", message:"This collection is sold separately."}`.
They are `include=pgn|tags`, game PGN, stories and videos. The storefront stays
public: cover, About, credits, author channels, sections with the intros nulled,
and game card metadata.

### 2.4 The rule (`src/services/collection-offer.ts`, pure)

```
free                                   -> entitled
not signed in                          -> auth_required
superadmin (PRIMARY project) | owner   -> entitled
owned                                  -> entitled (every mode)
premium && (premium sub || rewarded)   -> entitled
a needed input unavailable             -> entitled:null (503 / contentLocked:null)
premium                                -> premium_required
paid | paid_discount                   -> purchase_required
```

- **Ownership read:** `GET {supabase}/rest/v1/user_collection_ownership?select=collection_id&user_id=eq.<uid>`,
  sent with the anon key and the caller's bearer, following the `premiumFromView`
  pattern.
- **Ownership cache:**
  - a non-empty set is cached 60 s; an empty set 5 s;
  - `Cache-Control: no-cache` (`wantsFresh`) skips the cache;
  - there is no invalidation route.
- **Rewarded sessions:** for paid modes, `x-rewarded-session` is never counted.
- **Leaks to close:** the catalog-wide games query, the `POST /game-videos` route
  and its services (`collection-game-videos.ts`, `collection-video-sources.ts`),
  and stories must apply the rule per collection. Use
  `COALESCE(c.access,'premium')` everywhere.

### 2.5 Console API (superadmin)

- `PATCH /api/superadmin/collections/:id` accepts:
  - `access` with any of the 4 values;
  - `priceTier` and `premiumPriceTier`, each `int 1..40 | null`.
- A `superRefine` mirrors the database constraint and answers
  `422 {code:"invalid_offer"}`.
- While gamebase env `COLLECTIONS_PAID_ENABLED` is not `true`, paid modes answer
  `422 {code:"paid_disabled"}`.
- Publishers can never set these fields: answer 403, as for the existing
  publisher-forbidden fields.
- Superadmin summaries and details return `mode`, `priceTier`, `premiumPriceTier`
  and `paidEnabled` (whether `COLLECTIONS_PAID_ENABLED` is on). Widen
  `accessOverride` so it also carries the paid modes.
- Mode and price changes are recorded through `recordAudit`.
- Library publication never writes these fields.

### 2.6 Commerce route (server to server)

`GET /api/commerce/collections/:idOrSlug`
- **Headers:** the usual `X-API-Key` (the first-party key) **and**
  `X-Commerce-Key`, which must equal env `GAMEBASE_COMMERCE_KEY`. Compare in
  constant time. When `GAMEBASE_COMMERCE_KEY` is unset, answer 503.
- **Response:** `{id, slug, title, kind, coverUrl, status, mode, priceTier, premiumPriceTier, ownerUserId, ownerAuthProject, authorRef}`.
  `authorRef` is the first catalog author id.
- **Access:** contributor keys and the proxy allowlist never reach it.

### 2.7 Rollback hazard

Gamebase versions before this one fail open on unknown modes. Before rolling
gamebase back, run `sql/collection-offers-rollback.sql`, which sets every paid row
to `access='premium'` and `status='draft'`. `docs/collections.md` states this
rule.

### 2.8 Version

Gamebase 1.17.0, stacked on `feat/collection-author-channels` (1.16.0, PR #123).
Update `API_CHANGELOG.md` and `openapi.yaml`.

## 3. App Supabase (`chessever-frontend/supabase`)

### 3.1 Tables (migration `20261202120000_collection_purchases.sql`)

**`collection_purchase_intents`**
- `user_id uuid not null references auth.users on delete cascade`
- `collection_id`, `collection_slug`, `product_id`
- `price_tier`, `price_kind` (`'full'|'premium'`)
- `channel` (`'app_store'|'play_store'`)
- `status` (`pending|claimed|expired`)
- `purchase_id`, `created_at`
- `expires_at`, defaulting to `now()+7 days` so pending payments such as Ask to Buy
  have time to settle
- Several open intents per user and product are allowed.

**`collection_purchases`**
- **Identity:**
  - `user_id uuid null references auth.users on delete set null`, nullable so
    account deletion keeps working
  - `user_ref text`: the uid as text, kept for audit after deletion
- **What was bought:**
  - `collection_id` (null only for `credit` and tombstones), `collection_slug`,
    `collection_title`
  - `author_user_id`, `author_ref`
  - `provider` (`app_store|play_store|mac_app_store|stripe`)
  - `product_id`, `price_tier`, `price_kind`, `list_usd_cents`
- **Money:** `paid_amount_minor`, `paid_currency`, `paid_usd_cents`,
  `store_commission_pct`, `tax_pct`, `net_usd_cents`.
- **Store ids:**
  - `store_transaction_id text unique` (global, not per provider)
  - `rc_transaction_id text unique`, `rc_event_id`
- **Stripe ids:** `stripe_checkout_session_id unique`, `stripe_payment_intent_id`
  (indexed), `stripe_customer_id`.
- `intent_id references collection_purchase_intents on delete set null`
- **State:**
  - `status` is `active|credit|refunded|disputed|revoked|duplicate`
  - `is_sandbox`, `expires_at`, `granted_at`, `revoked_at`, `revoke_reason`
  - `raw jsonb`
- **Checks:**
  - `status <> 'credit' OR collection_id IS NULL`
  - `status NOT IN ('active','disputed','duplicate') OR collection_id IS NOT NULL`
- **Unique partial index** on `(user_id, collection_id) WHERE status='active'`.
  Before inserting, set the reader's expired sandbox `active` rows to `revoked`.

**`collection_checkout_sessions`**
- Columns: `user_id` (cascade), `collection_id`, `collection_slug`,
  `session_id unique`, `url`, `price_tier`, `price_kind`, `expires_at`, and
  `status` (`open|complete|expired`).
- An open, unexpired session for the same user, collection and tier is returned
  again instead of creating a new one.
- A Stripe grant is accepted only for a session in this table.

**View `user_collection_ownership`** (`security_invoker`) selects `user_id`,
`collection_id`, `provider`, `granted_at`, where `status='active'`,
`collection_id` is not null, and `expires_at` is null or in the future.

**Grants and RLS**
- RLS is on for all three tables.
- `revoke all` from `anon` and `authenticated`.
- `authenticated` gets select on own rows (`user_id = auth.uid()` and not
  anonymous), as **column grants** that leave out `raw`, the money columns and
  `author_*`.
- Select on the view is granted to `authenticated`.
- Only the service role writes.

**Tests:** `supabase/tests/collection_purchases.sql`, run in `begin...rollback`.

### 3.2 `collection-purchase` edge function

- `verify_jwt=false`, with a block in `supabase/config.toml`.
- **Auth:** the body itself authenticates `Authorization: Bearer <user jwt>` and
  refuses anonymous accounts with `401 {code:"sign_in_required"}`.
- **CORS:** exactly `https://chessever.com`, any `https://*.chessever.com` and
  `http://localhost:*`, plus the OPTIONS preflight.
- **Requests:** every request is `POST` JSON `{action, ...}`.

| action | body | answer |
|---|---|---|
| `status` | `{collection, channel}` | `{mode, owned, sales_open, premium_eligible, viewer_price, product_id, usd_cents, full:{product_id,usd_cents}, premium:{product_id,usd_cents}\|null, credit:{purchase_id,product_id}\|null, collection:{id,slug,title,cover_url}}` |
| `intent` | `{collection, channel}` (`app_store\|play_store`) | `{intent_id, product_id}`, or `{granted:true, via:"credit", collection}`, or 409 `already_owned\|not_for_sale\|sales_closed` |
| `claim` | `{intent_id, transaction_id}` | `{granted:true, collection}`, or 202 `{pending:true}`, or 4xx `{code}` |
| `reconcile` | `{channel}` | `{granted:[collection], credits:n}` |
| `checkout` | `{collection, return_to}` (`desktop\|desktop-dev\|web`) | `{url, session_id}`, or 409 as for intent |
| `confirm` | `{session_id}` | `{state:"granted"\|"processing"\|"open"\|"expired"\|"refunded", collection, amount_minor, currency}` |

`collection` in answers is `{id, slug, title, cover_url}`.

**Offer lookup.** The function calls gamebase §2.6 with env `GAMEBASE_API_BASE`
(default `https://service.chessever.com`), `GAMEBASE_API_KEY` and
`GAMEBASE_COMMERCE_KEY`.
- `sales_open` requires env `COLLECTION_SALES_CHANNELS` to contain the channel and
  the collection to be published.
- Owned in any mode means 409 `already_owned`.
- Any mode other than paid means `not_for_sale`.

**`claim`**
- **Intent check:** `intent.user_id` must be the caller. Any unclaimed intent
  (pending or expired) of the caller may be claimed.
- **RevenueCat lookup:** call `GET https://api.revenuecat.com/v1/subscribers/{uid}`
  with the pinned key: env `REVENUECAT_SECRET_KEY`, else the first entry of
  `REVENUECAT_API_KEYS`, else `REVENUECAT_API_KEY`.
- **Matching:** find the entry in `non_subscriptions[intent.product_id]` whose
  `store_transaction_id` or `id` equals the client value. Then store **its**
  `store_transaction_id` and `id`, and never the client's string.
- **Store check:** `store` must match the intent channel.
- **Sandbox:** sandbox entries are accepted only for uids listed in
  `COLLECTION_SANDBOX_USER_IDS`. Those grants expire 7 days later. Other sandbox
  entries become a `revoked` tombstone with `revoke_reason='sandbox_rejected'`.
- **Timing:** `purchase_date` must be no earlier than `intent.created_at - 5 min`.
  Before RevenueCat lists the transaction, answer 202.
- **Already owned:** if the reader owns the collection already, record the purchase
  as a `credit`.

**`intent`.** The price kind is `premium` only for `paid_discount` with
`premium_eligible`. A matching `credit` (same `product_id`, not sandbox for normal
users) is spent by **updating that row**: set `collection_id`, `status='active'`
and `intent_id`, with `... WHERE status='credit' ... FOR UPDATE SKIP LOCKED`.
No new row is inserted.

**`reconcile`.** Scan `non_subscriptions` for ladder products not yet in the
ledger. Assign each one to the caller's single unclaimed intent for that product
when exactly one exists. Otherwise record it as a credit.

**`checkout`**
- **Session parameters:**
  - `mode:'payment'`
  - the price looked up by `lookup_key`
  - `adaptive_pricing.enabled=true`
  - `client_reference_id=uid`
  - `expires_at = now + 35 min`
  - no discounts and no promotion codes
- **Metadata**, also copied to `payment_intent_data.metadata`: `purchase_kind:"collection"`,
  `supabase_user_id`, `collection_id`, `collection_slug`, `price_tier`,
  `price_kind`, `author_user_id`, `author_ref`.
- **Descriptions:** `payment_intent_data.description` is `ChessEver collection: <title>`,
  `invoice_creation` is enabled, and `custom_text.submit.message` is
  `<title>. Yours on phone, desktop and the web.`
- **Withdrawal waiver:** when env `COLLECTION_CHECKOUT_TOS_CONSENT=true`, also send
  `consent_collection.terms_of_service='required'` with the waiver text "You ask
  for immediate access and lose the 14-day withdrawal right."
- **Customer:** reuse it from `user_stripe_customers`, or create one without an
  idempotency key.
- **Return URLs:** built on the server only.

| return_to | success | cancel |
|---|---|---|
| `desktop` | `chessever://billing/collection-success?session_id={CHECKOUT_SESSION_ID}` | `chessever://billing/collection-cancel` |
| `desktop-dev` | `chessever-development://billing/collection-success?session_id={CHECKOUT_SESSION_ID}` | `chessever-development://billing/collection-cancel` |
| `web` | `https://app.chessever.com/collections/<slug>?purchase=success&session_id={CHECKOUT_SESSION_ID}` | `https://app.chessever.com/collections/<slug>?purchase=canceled` |

**`confirm`**
- `client_reference_id` must equal the caller.
- It pull-grants with the same checks as the webhook (§3.3). It answers
  `processing` when the session is complete but `payment_status` is `unpaid`.

**Writes are idempotent.**
- Inserts use `ON CONFLICT DO NOTHING`, then re-read; a lost race answers
  `granted`.
- A grant never moves an existing row back to `active`.
- A second grant of an owned collection becomes a credit (stores) or a
  `duplicate` plus an automatic refund (Stripe, idempotency key
  `refund:<payment_intent>`).

### 3.3 `collection-stripe-webhook` edge function

- Its own endpoint and secret, `STRIPE_COLLECTION_WEBHOOK_SECRET`. Verify the
  signature. Refuse `livemode=false`. Act only on
  `metadata.purchase_kind === 'collection'`.
- **Events:** `checkout.session.completed` and `checkout.session.async_payment_succeeded`.
  - Grant when `payment_status==='paid'` and `amount_total>0`.
  - The session must be in `collection_checkout_sessions`, and the line item's
    price `lookup_key` must match the metadata tier.
  - Retrieve the PaymentIntent's `latest_charge`, and refuse when it is refunded
    or disputed.
  - Store `balance_transaction` fee and net when available.
  - Then call `checkout.sessions.expire` on the user's other open sessions for
    that collection.
- **`charge.refunded`** (full only): `refunded`.
- **`charge.dispute.created`:** `disputed`.
- **`charge.dispute.closed`:** `won` sets the row back to `active` (or `duplicate`
  plus a refund if the reader has re-bought it). Any other outcome sets
  `revoked`.
- **Refund or dispute with no matching row:** insert a tombstone keyed by
  `stripe_payment_intent_id`, with `collection_id` null and status `refunded` or
  `disputed`. A later grant of that payment intent is then refused.

- **Tester promotion codes (2026-12-02).** A Checkout Session for a reader in
  `COLLECTION_SANDBOX_USER_IDS` sets `allow_promotion_codes`; nobody else's
  does. A completed session with `amount_total` 0, `payment_status`
  `paid` (what Stripe sends for a fully discounted session) or
  `no_payment_required`, and a discount (`total_details.amount_discount` > 0),
  for such a reader, is granted as a sandbox purchase (`is_sandbox`, expires
  after 7 days), with no payment intent (`isStripeTestGrant`). Every other $0
  session is still refused. Testers use a 100% promotion code restricted to
  their Stripe customer.

### 3.4 `revenuecat-webhook`: the collection branch

- **Entry point:** a branch placed before `syncSubscriptionEvent`. When the
  product id is on the ladder, hand the event to `collection-purchases.ts` and
  return.
- **Analytics:** set `analyticsEvent` the way the subscription path does, so the
  `finally` records it once.
- **Who:** use `event.app_user_id` only. It must be the UUID of an existing,
  non-anonymous user; otherwise skip the event.
- **`NON_RENEWING_PURCHASE`**
  - A known transaction gets its money fields filled in: price, currency,
    `commission_percentage`, `tax_percentage`.
  - Otherwise, when exactly one unclaimed intent of that user exists for the
    product, claim it.
  - Otherwise record a credit.
  - The sandbox rules of §3.2 apply.
- **`CANCELLATION`** with `cancel_reason` in REFUND, CUSTOMER_SUPPORT or FRAUD:
  set `refunded`, or insert a tombstone when there is no row.
- No affiliate commission and no subscription sync for collection products.

### 3.5 Shared helpers and scripts

- **Helpers ported** into `chessever-frontend/supabase/functions/_shared/`, each
  with Deno tests:
  - `userFromBearer` (refuses anonymous accounts)
  - `stripeClient` (pinned API version)
  - `cors`
  - the RevenueCat subscriber client
  - the ladder
  - the ledger
- **Scripts in `scripts/billing/`.** They are written and dry-run only: never run
  against production without the owner.
  - `create_asc_collection_iaps.py`
  - `create_play_collection_products.py`
  - `create_revenuecat_collection_products.py`
  - `create_stripe_collection_prices.py`: creates the Product, the 40 prices and
    the webhook endpoint for the §3.3 events, printing the secret once. It reads
    `STRIPE_SECRET_KEY` from the environment and never from a file.
- **`AGENTS.md`:** add the new slugs to the `verify_jwt=false` list, plus a "Paid
  collections" section.

## 4. Phone app (`chessever-frontend`, `stable`)

- **Models.** `CollectionOffer {mode, price, premiumPrice}` with
  `CollectionMode {free, premium, paid, paidDiscount}` and
  `CollectionPrice {tier, productId, usdCents}`. `Collection` gains `offer`
  (nullable), `owned` and `viewerPrice`. `CollectionsRequestException` gains
  `isPurchaseGate` for `purchase_required`.
- **The mode** is `offer?.mode`, else derived from `access`. A
  `purchase_required` error from the server always routes to the buy popup, even
  when the row had no `offer` (Feed rows).
- **The `offers` channel:** `app_store` on iOS and `play_store` on Android, sent on
  every gamebase collections read.
- **One gate**, `collectionGateFor(collection)`, used by:
  - `open_collection_game.dart` (both gates)
  - `feed_collection_page.dart`
  - `story_viewer.dart` and `story_models.dart` (`storyMovesReadable`)
  - `editorial_link_service.dart`
  - `library_game_tree_targets.dart`
  - `collection_bindings.dart` `unlockCollection`
- **Purchase:**
  1. `status`
  2. `Purchases.getProducts([productId], productCategory: nonSubscription)`, showing
     `priceString`
  3. `intent`
  4. `RevenueCatService.purchaseCollectionProduct`, which does not use
     `_runPurchase`
  5. persist `(intent_id, transaction_id)`
  6. `claim`, retried at 1, 2, 4, 8 and 16 s
  7. re-read with `holdFreshAccess` until `contentLocked == false`
  8. the celebration
- **Purchase errors:**
  - `paymentPendingError` means "Your payment is pending. It unlocks when the
    store approves it."
  - `productAlreadyPurchasedError` means `syncPurchases`, then `reconcile`, then
    retry once.
- **Reconcile at start** only when a persisted unclaimed pair exists, or when
  `CustomerInfo.nonSubscriptionTransactions` holds a `col_` transaction not
  confirmed locally.
- **Fix:** `premium_paywall_sheet.dart:168-169` checks the Premium entitlement key,
  not any entitlement.
- **Owned ids** for card labels are read from `user_collection_ownership`.
- **UI** (follows design §7.1, §7.3 and §7.4):
  - The buy popup reuses the `_AccessChoice` shell, plates and type.
  - The celebration is titled "It's yours."
  - Catalog meta shows "Owned" or the price as plain text.
- **Analytics:** Amplitude `Collection Purchase Popup Shown`,
  `Collection Purchase Started`, `Collection Purchased` and
  `Collection Purchase Failed`. **No** AppsFlyer revenue event, because revenue is
  counted on the server.
- **Version:** a minor bump with the version in the commit subject.

## 5. Desktop and app.chessever.com (`chessever_frontend_desktop`, `main`)

- **Models:** the same `offer`, `owned` and `viewerPrice` fields, sent with the
  `offers` channel:
  - `stripe` on Windows, Linux, direct-download macOS and the web;
  - `mac_app_store` in the Mac App Store edition, which therefore never sees a
    paid book.
  - Check `kIsWeb` before `isMacAppStore`.
- **Buy dialog:** `showCollectionPurchaseDialog`, in the `WebPremiumPaywall` frame
  (design §7.2), then `checkout` and the next step for the platform.
- **Desktop:** launch the URL after the `checkout.stripe.com` host check.
  - Handle `/collection-success` and `/collection-cancel` in the deep-link router,
    matching `DesktopBuildIdentity.current.urlScheme`.
  - Send `return_to` as `desktop` for release builds and `desktop-dev` otherwise.
  - While the dialog is open, poll `confirm` every 3 s for up to 3 min, and offer
    "I've paid, check again".
  - Route and celebrate only from the server's `confirm` answer, never from URL
    parameters.
- **Web:** after `checkout`, navigate the same tab to the URL.
  - On return, read `purchase` and `session_id` from the URL on
    `/collections/<slug>`, strip them, call `confirm`, then celebrate.
  - Use the browser adapter pattern, not a new `kIsWeb` feature branch.
- **Locking:** `isCollectionLocked` takes the owned-id set. For a paid mode a
  `null` verdict stays locked. Switch `editorial_links.dart` on the mode as well.
- **Fix:** `subscribe_state.dart:240-247` uses the Premium entitlement key only.
- **Version:** a version bump, with the version in the subject. The web build ships
  through `scripts/build_web.sh` + `deploy_web.sh`, which only the owner runs.

## 6. Console (`chessever_web_frontend`, stacked on PR #1000, 0.48.0)

- **Data:** `Access` is widened to the four modes. `priceTier` and
  `premiumPriceTier` are in the summary, detail and form. `accessOf` reads `mode`.
- **Display text** (`accessText`): "Premium", "Free", "Sold, $29.99", and
  "Sold, $29.99 ($19.99 with Premium)".
- **`OfferFields`:**
  - mode choice: Premium · Free · Sold · Sold, less with Premium;
  - a Price select with the 40 tiers in tabular figures;
  - a Premium price select listing only lower tiers;
  - the hint "Buyers keep it for good. A new price applies to new sales only.";
  - a ConfirmInline when a published collection becomes sold ("Readers on older
    app versions and Premium members without a purchase lose access") or stops
    being sold ("Readers who bought it keep it").
- **Who sees it:** editable only by superadmins when `paidEnabled`; publishers see
  the text read-only.
- **`bookPatch`** sends the triple `{access, priceTier, premiumPriceTier}` whenever
  any of the three changed.
- **chessever.com share pages and sitemap** send `offers=share`. The share model
  shows "Sold separately" with the price instead of "Premium".

## 7. Not in v1 (said plainly to the owner)

- Mac App Store sales (IAP ladder `mac_col_*`).
- Author payout UI or Stripe Connect. The ledger records the author and net
  amounts for manual payouts.
- Play Voided Purchases job.
- Stripe Tax.
- Per-collection copy and save rules (added after v1: §8 and §10).
- The Feed worker (source not in reach). It gets `purchase_required` from gamebase
  and routes to the popup.

## 8. Copy and save rules (addendum, 2026-12-01; Trello #1457 item 5)

Today a collection's board has no save button (no like, no save to Library)
and no Copy PGN (`allowGameExport: false` on phone, the same on desktop).
Each collection may now choose who can **copy** its games (Copy PGN, share
or export the PGN) and who can **save** them (like, save to Library).

- **Storage.** gamebase `collection.metadata.copyRules`, written as
  `{"copy": {"free": bool, "premium": bool, "buyers": bool}, "save": {...same}}`.
  When it is missing, the defaults keep today's behaviour and let buyers keep
  what they paid for:
  - copy is `{free:false, premium:false, buyers:true}`;
  - save is `{free:false, premium:false, buyers:true}`.
- **Groups.** One viewer may be in several groups; any group that allows the
  action allows it.
  - A superadmin on the primary project, and the owning publisher, may always
    do both.
  - **buyers:** the viewer owns the collection (it is in their
    `user_collection_ownership`).
  - **premium:** the viewer has a Premium subscription. A rewarded session
    counts as free here.
  - **free:** every other signed-in reader who can read the collection.
  - A reader who cannot read the games can never copy or save them.
- **Wire.** The detail response always carries these fields, whether or not
  `offers` is sent:
  - `copyRules`: the rules with defaults filled in;
  - `canCopy` and `canSave` for this viewer: true, false, or null when the
    check was unavailable.
  - Clients treat null or a missing field as false, which is today's behaviour.
- **Console API.** `PATCH /api/superadmin/collections/:id` accepts `copyRules`,
  which must be a whole object with both sub-objects and all six booleans.
  Only superadmins may set it; publishers get 403 `forbidden_field`. Changes go
  through the audit log. Superadmin summaries and details return `copyRules`.
  Library publication never writes it.
- **Console UI.** A "Copy and save" block in the book details, with two rows:
  - Copy games
  - Save to Library

  Each row has three checkboxes: Free readers, Premium members, Buyers. Plain
  labels, the console's own components, no chips. Buyers carries the hint
  "Only for sold collections". Publishers see the rules as read-only text.
- **Phone and desktop.** A board opened from a collection (games, stories,
  Feed, editorial links) passes `canCopy` and `canSave`. The board
  splits `allowGameExport` into `allowGameCopy` and `allowGameSave`. Both
  default to `allowGameExport`, so every existing caller is unchanged. The
  collection callers pass the server's answers. These are client affordances;
  the server already decides who can read the PGN.

## 9. Mac App Store sales (addendum, 2026-12-01)

The Mac App Store edition sells through Apple IAP; Stripe is never shown there.
It stays off until `mac_app_store` is added to `COLLECTION_SALES_CHANNELS` in
both gamebase and the edge functions. Until then, paid books stay hidden in
that edition, as in §2.2.

- **Ladder.** `tierMacProductId(t) = "mac_" + tierProductId(t)`, from
  `mac_col_0999` to `mac_col_39999`. `tierFromProductId` accepts an optional
  `mac_` prefix in the edge-function copy. The gamebase copy stays as it is,
  because gamebase always sends the `col_` id and the client maps it.
- **Edge functions.** `status`, `intent`, `claim` and `reconcile` accept
  channel `mac_app_store`:
  - its product id is `mac_` plus the `col_` id;
  - the RevenueCat entry's store must be `MAC_APP_STORE`, or `APP_STORE` for a
    `mac_col_` product: RevenueCat keeps the Mac edition (com.chessever.desktop)
    as an App Store app, and only that app sells `mac_col_` ids;
  - the ledger provider is `mac_app_store`.
  - A new additive migration lets `collection_purchase_intents.channel` include
    `mac_app_store`. The `revenuecat-webhook` branch also accepts `mac_` ladder
    products.
- **Desktop.** In the Mac App Store edition (`isMacAppStore`), the buy dialog is
  the same frame without any Stripe or web mention.
  - The price shown is the store's `priceString`.
  - The purchase follows the phone's path: `status`, then `intent`, then the
    purchase through `MacAppStoreBilling` (purchases_flutter, the MAS app key,
    a permanent account), then the persisted pair, then `claim` with backoff,
    then the celebration. Recovery at start uses the same guard as the phone.
  - Map pending and already-purchased the same way the phone does.
- **Scripts.** `create_asc_collection_iaps.py --app mas` (ASC app 6824524785,
  `mac_` ids) and `create_revenuecat_collection_products.py --app mas`.

## 10. What a copy holds, per collection and per game (addendum, 2026-12-02)

§8 decides **who** may copy or save a collection's games. Authors also want to
decide **what** leaves the board, for the whole collection or game by game:
some books keep their analysis in the app, some keep one game back, some let
everything go. One value, the **copy level**, says it:

| level | What Copy PGN, share, export, save to Library and like carry |
|---|---|
| `full` | The game as published: moves, comments, variations, NAGs. Today's behaviour. |
| `moves` | The headers and the main line only. No comments (command comments such as `[%clk]` and `[%eval]` included), no variations, no NAGs, and no `ChessEverReport` or `ChessEverClassification` header (analysis written as a header). |
| `none` | Nothing. Copy and save are off for this game for every reader. |

- **Collection level.** `copyRules.analysis`, `"full"` or `"moves"`, default
  `"full"`. Stored in `collection.metadata.copyRules.analysis` beside the §8
  groups. `none` is not a collection level: turning the groups off says that.
- **Game level.** `collection.metadata.gameCopy`, a map from
  `collection_game.id` to `"full" | "moves" | "none"`. A game with no entry
  follows the collection's `analysis`. A game entry may widen (`full` in a
  `moves` book) or narrow; it never changes **who** (§8 groups stay per
  collection). Entries for deleted games are ignored and dropped on the next
  write.
- **Effective level of a game** = `gameCopy[id] ?? copyRules.analysis ?? "full"`.
  It is the same for every viewer.

### 10.1 Wire (gamebase, additive)

- **Every game card** gamebase returns (`/:slug/games`, the catalog-wide
  `/games`, stories, for-opening, search, Feed reads) carries
  `"copy": "full" | "moves" | "none"`, the effective level.
- **`GET /:slug/games/:id/pgn`** answers with the header
  `X-Collection-Copy: full | moves | none`, listed in the CORS
  `Access-Control-Expose-Headers` so browser builds can read it.
- **The detail's `copyRules`** gains `analysis` (defaults filled in).
- An old server sends none of these. Clients then use `full`, and §8's
  `canCopy` / `canSave` still gate, which is today's behaviour.

### 10.2 Who sets it

- **Authors set their own rules.** The owning publisher (primary project) may
  now set `copyRules` (all of §8 and `analysis`) and `gameCopy` on their own
  collections; a superadmin on any. This replaces §8's "Only superadmins may
  set it": the product owner wants authors in control of their PGN. Every
  change goes through the audit log. Library publication never writes either.
- **A copy-only edit keeps the book published.** Any other publisher edit
  sends a book back to draft; a body holding only `copyRules` and/or
  `gameCopy` keeps its status and review place (gamebase 1.19.0).
- **`PATCH /api/superadmin/collections/:id`** (the route publishers already
  use for their own books) accepts:
  - `copyRules`: the §8 whole object, plus optional `analysis`
    (`"full" | "moves"`). Leaving `analysis` out keeps the stored value, so
    the 0.48.0 console's six-boolean body still works.
  - `gameCopy`: an object of at most 500 entries, `collection_game.id` to
    `"full" | "moves" | "none"` or `null` (null removes the entry). It is
    merged into the stored map. An id that is not a game of this collection
    is a 400 `validation` error and nothing is written.
- **Console reads.** Admin summaries and details return `copyRules` with
  `analysis`. The admin games list returns, per game, `copy` (effective) and
  `copyOverride` (`"full" | "moves" | "none"` or null).

### 10.3 Console (chessever.com)

- The "Copy and save" block gains a third row, **A copy includes**, with two
  options: "Moves and analysis" and "Moves only".
- The book's games list gains a per-game **Copy** control: "Book default
  (…)", "Moves and analysis", "Moves only", "Not copyable". It writes
  `gameCopy` for that one game. A bulk action applies one choice to the
  selected games.
- Publishers now edit both for their own books. Plain labels, the console's
  own components.

### 10.4 Phone, desktop and app.chessever.com

- A board opened from a collection resolves the level **per game** (from the
  card's `copy`, else the PGN route's header, else `full`):
  - Copy is offered when `canCopy` and the level is not `none`.
  - Save to Library and like are offered when `canSave` and the level is not
    `none`.
  - At `moves`, everything that leaves the board carries the moves-only PGN
    (one shared helper per codebase, `movesOnlyPgn`): Copy PGN, share,
    export, the saved or liked copy. The board itself still shows the full
    analysis.
- Swiping to another game of the collection re-reads its level; one game's
  answer never applies to another.
- Phone and desktop read the level from the cards (`include=pgn`) and never
  call the PGN route, so they do not read `X-Collection-Copy`. A browser
  client that does must have the gamebase proxy forward that header.
- A list mixing games of many collections (the phone's published games list)
  has no reader's `canCopy` / `canSave`, so copy and save stay off there.
- These are client affordances, like §8. The board needs the full PGN to show
  the analysis, so a determined reader with network tools can still read it.
  Say so to authors who ask.

## 11. Every way to offer a book, set by its author, approved by us (addendum, 2026-12-04)

The product owner wants every combination of who reads, who pays and who may
copy the PGN, set comfortably by the author on every publishing surface, with
a superadmin approving before readers see it. Affiliates publish too, and see
their sales.

### 11.1 Modes (five)

| mode | Free readers | Premium members |
|---|---|---|
| `free` | read | read |
| `premium` | Premium popup (ad or subscribe) | read |
| `premium_or_paid` (new) | buy at `priceTier`, or subscribe | read, nothing to pay |
| `paid` | buy at `priceTier` | buy at `priceTier` |
| `paid_discount` | buy at `priceTier` | buy at `premiumPriceTier` (the exclusive Premium price) |

- `premium_or_paid` needs `priceTier` and no `premiumPriceTier`. Gamebase's
  `collection_access_check` and `collection_offer_check` widen to allow it
  (additive SQL, `sql/collection-offers-premium-or-paid.sql`). It is a paid
  mode for ownership (a buyer keeps it), for `offer.price` and for the sales
  switches; the rule (§2.4) adds `premium_or_paid && premium sub → entitled`
  before `purchase_required`. Rewarded ads never open it.
- `access` keeps its legacy meaning: every mode but `free` reads `premium`,
  so an older app shows the Premium popup for it (a Premium member reads it,
  nobody can buy it there).
- Edge functions: `collection_commerce.ts` MODES gains it; `sellable` refuses
  a Premium subscriber with `409 {code:"premium_included"}` (the popup then
  opens the book); `viewer_price` is always `full`.
- Clients: `CollectionMode.premiumOrPaid` (`premium_or_paid`). The popup for
  a non-Premium reader offers "Buy for $X" and "Get Premium, read free";
  a Premium reader never sees it. Price labels read
  "$X, free with Premium".

### 11.2 Copy rules stay as §8 and §10

Who may copy or save (free / premium / buyers, each on or off, buyers may be
off even for paid books) and what a copy holds (full / moves / none, per book
and per game) are already the PGN protection; nothing new here. Every
publishing surface below exposes them next to the mode.

### 11.3 Who sets what

- **The owning publisher may now set `access`, `priceTier` and
  `premiumPriceTier`** on their own book (superadmins on any). `sortOrder`,
  `kind` and `owner` stay superadmin-only.
- **Any change by a publisher to mode or price** of a published book sends it
  back to review, like other content edits (copy-only edits still keep it
  published, §10.2). A publisher can never publish; only a superadmin's
  `POST .../publish` does, with mode, prices and copy rules shown in the
  review queue item. `COLLECTIONS_PAID_ENABLED` still gates paid modes.
- Audit: every mode, price and copy change, by whom.

### 11.4 Affiliates publish

- An affiliate whose `public.affiliates.status` is active in the app Supabase
  is a publisher. gamebase answers `/api/superadmin/me` with
  `role: "publisher", via: "affiliate"` for a caller the app Supabase RPC
  `public.my_publisher_eligibility()` (security definer, caller's own row,
  returns `{affiliate: bool, affiliateCode: text|null}`) says is an active
  affiliate, cached 60 s. No Google/Apple binding needed: the caller's user id
  is the identity. An existing `collection_publisher` row still works.
- Books created this way carry `ownerUserId` = the affiliate's user id, so
  `collection_purchases.author_user_id` is theirs.
- partner.chessever.com gets a **Collections** area that reuses the console's
  book UI (create, import PGN, sections, cover, About, credits, channels,
  mode and price, copy rules, per-game copy, submit for review), calling
  gamebase through a server-side proxy with the first-party key and the
  affiliate's bearer, exactly as chessever.com's console does.

### 11.5 Sales and attribution, counted on every surface

- `collection_purchases` gains `referral_code text` (migration
  `20261204120000_collection_purchase_attribution.sql`): the buyer's
  `affiliate_referrals.affiliate_code` at grant time, written by
  `collection_record_purchase` itself (one place for App Store, Play, Mac App
  Store and Stripe), never by a client.
- RPC `public.affiliate_collection_stats(p_from timestamptz, p_to timestamptz)`
  (security definer, the caller's own data only), returns per collection the
  caller authored and, separately, for purchases by readers they referred:
  `purchases`, `refunds`, `gross_usd_cents`, `net_usd_cents`, by `provider`
  (app_store, play_store, mac_app_store, stripe) and by day; plus views
  (gamebase `collection_view`) through gamebase `GET /api/superadmin/collections/:id/stats`
  for the owner. Sandbox rows are excluded.
- The partner dashboard shows these beside the existing subscription
  referrals. Amplitude events (`Collection Purchase Started/Completed/Failed`,
  with `collection_id`, `price_tier`, `price_kind`, `provider`, `surface`)
  are sent by every client; revenue stays server-side.

### 11.6 The web and desktop buy popup

Redesigned to match the phone's: cover mark, title, author, the price large,
the Premium line ("$9.99 with Premium" or "Free with Premium"), the Buy plate
in the app's accent, Get Premium as the second plate, Restore and Not now as
quiet links, the copy rule in one line ("You can copy the PGN" / "Moves only"
/ "PGN stays in ChessEver"), and the USD note. Same dark surfaces, radii and
type as the rest of the desktop shell.

## 12. PGN restricted by default: the collection switch over per-game access (addendum, 2026-12-09)

Every collection now starts restricted: no reader copies, exports, shares or
saves its PGN until the owner (or a ChessEver superadmin) opens it. Price and
PGN access are independent axes: every combination (paid with no PGN even for
buyers, paid with some games for buyers, free with everything open, and so
on) is configurable and honoured.

- **Top switch, `copyRules.access`:** `"restricted"` or `"open"`. Missing,
  null or unknown reads as `"restricted"` everywhere (server and clients), so
  nothing fails open. While restricted, every game's effective level is
  `none` and `canCopy`/`canSave` are false for everyone but proof readers
  (primary-project superadmin, owning publisher). Per-game settings stay
  stored and come back when the owner reopens the collection.
- **Who decides when open, `copyRules.scope`:** `"collection"` (the §8 copy
  and save groups decide, for the whole book) or `"perGame"` (each game's own
  access decides). Missing or unknown reads as `"collection"`.
- **Per game, `metadata.gameAccess`:** a map from `collection_game.id` to
  `"restricted"`, `"buyers"` or `"everyone"`, used only under
  `scope: "perGame"`; a game with no entry is `"restricted"`. `"buyers"`
  means readers who own the collection; `"everyone"` means any signed-in
  reader who can read it. What a copy holds still comes from §10
  (`metadata.gameCopy`, else `copyRules.analysis`).
- **Save never exceeds copy.** A reader saves (like, Library) only when the
  server allows saving and allows copying that game. The server enforces it
  in `canSave`; clients clamp likewise.
- **Wire.** Detail `canCopy`/`canSave` stay the collection-level verdicts (in
  per-game scope, over the games the viewer may copy). Every game card gains
  `pgnAccess` (effective who: `"restricted" | "buyers" | "everyone"`, with the
  alias `access`) and admin rows `pgnAccessOverride` (alias
  `accessOverride`); a card's `copy` is `"none"` whenever this viewer may not
  copy that game (always, under a restricted collection), so clients on
  older builds stay restricted too. The PGN route's `X-Collection-Copy`
  follows the same rule. The board still receives the full PGN to render
  (§10.4); these rules govern leaving the board.
- **Who sets it.** The owning publisher on their own book, or a superadmin on
  any book, through `PATCH /api/superadmin/collections/:id` (`copyRules`
  whole, `gameAccess` as a merged map like `gameCopy`, at most 500 entries).
  Omitting `access` or `scope` keeps the stored value, so older consoles
  never flip a book by accident. A copy-only edit (now including
  `gameAccess`) keeps a published book published. Every surface (console,
  partner dashboard, phone and desktop Library) writes these same fields.
- **Republish** carries `gameAccess` through the `game_key` remap beside
  `gameCopy` (gamebase 1.26.1). Library publication never writes any of §12.
- **Existing books.** Production collections were set restricted on
  2026-12-09 (copy and save groups all false, analysis and per-game levels
  preserved; backup `collection-metadata-before-restricted-20261209.txt`).
  The fail-closed server default ships with gamebase 1.26.1.
