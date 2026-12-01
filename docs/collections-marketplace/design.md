# ChessEver Collections Marketplace: Design Document

Scope: gamebase (`/Users/berkay/projects/worktrees/gamebase-author-channels`, 1.16.0), the app Supabase project `oelbsuggrzyqwzmvidju`, mobile (`/Users/berkay/projects/chessever-frontend`, `stable`), desktop, web and Mac App Store (`/Users/berkay/projects/chessever_frontend_desktop`, `main`), billing functions (`/Users/berkay/projects/chessever_frontend_desktop_oss`), and the console (`/Users/berkay/projects/worktrees/web-author-channels`, PR #1000).

Nothing was edited. I read the code to confirm the line numbers cited here.

---

## 0. Decisions at a glance

| Topic | Decision |
|---|---|
| Mode storage | The gamebase `collection.access` column is widened to `free \| premium \| paid \| paid_discount`. Two new columns, `price_tier` and `premium_price_tier` (smallint 1-40). |
| Wire compatibility | The public JSON `access` stays `free \| premium`, so old clients never parse a new value. A new additive `offer` object carries the real mode and prices. |
| Old builds | Paid collections exist only for requests that send `offers=1`. Without it they are left out of every list and read as 404 (`update_required`). Old builds can never sell Premium against a paid book. |
| Ownership ledger | One table, `public.collection_purchases`, in the app Supabase project. A `security_invoker` view `public.user_collection_ownership` sits on top. Gamebase reads it as the user (RLS), the same way it reads `user_premium_view` today. |
| Ladder | 40 tiers. Tier *n* costs `999 + (n-1)*1000` cents. Product id is `col_` plus the cents padded to 4 digits: `col_0999` … `col_39999`. The Premium price is also a ladder tier and must be lower than the full tier. |
| Store products | Consumables, one per tier, shared by every collection. iOS, Android and the Stripe lookup keys use the same ids. The Mac App Store uses `mac_col_XXXX`. |
| Stripe | 40 pre-created one-time Prices on one Product, found by `lookup_key` (no `price_data`). |
| Server functions | Two new edge functions in **chessever-frontend**: `collection-purchase` (status, intent, claim, reconcile, checkout, confirm) and `collection-stripe-webhook` (a separate Stripe endpoint). `revenuecat-webhook` gets a collection branch. The remote-less `desktop_oss` billing functions stay untouched. |
| Access rule | Free → open. Superadmin or owning publisher → open. Owned → open in **every** mode. `premium` → subscription or rewarded session. `paid` and `paid_discount` → ownership only. Rewarded ads never unlock a paid mode. |
| Premium discount | Decided on the server when the intent or checkout session is created, from the subscription Premium in `user_premium_view` (rewarded sessions excluded). Ownership survives a later lapse of Premium. |
| Mac App Store | Sells through the IAP ladder (Apple 3.1.1). Until its products exist, the MAS client offers no buy action and has no link out. |

---

## 1. Data model

### 1.1 Gamebase (its own Postgres)

**What exists today**
- `collection.access` is a text column. Its constraint is `collection_access_check CHECK (access IS NULL OR access IN ('free','premium'))` (`sql/collections-bindings.sql:31-37`).
- Readers use `COALESCE(c.access,'premium')` (`src/services/collections.service.ts:452,460`).

**New file `sql/collection-offers.sql`** (additive and idempotent, run with `npm run db:collection-offers`). It also updates the list in `collections-bindings.sql` so a fresh database matches.

```sql
ALTER TABLE public.collection ADD COLUMN IF NOT EXISTS price_tier         smallint;
ALTER TABLE public.collection ADD COLUMN IF NOT EXISTS premium_price_tier smallint;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname='collection_access_check'
             AND conrelid='public.collection'::regclass
             AND pg_get_constraintdef(oid) NOT LIKE '%paid%') THEN
    ALTER TABLE public.collection DROP CONSTRAINT collection_access_check;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='collection_access_check'
                 AND conrelid='public.collection'::regclass) THEN
    ALTER TABLE public.collection ADD CONSTRAINT collection_access_check
      CHECK (access IS NULL OR access IN ('free','premium','paid','paid_discount'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='collection_offer_check') THEN
    ALTER TABLE public.collection ADD CONSTRAINT collection_offer_check CHECK (
      (COALESCE(access,'premium') IN ('paid','paid_discount')) = (price_tier IS NOT NULL)
      AND (COALESCE(access,'premium') = 'paid_discount') = (premium_price_tier IS NOT NULL)
      AND (price_tier IS NULL OR price_tier BETWEEN 1 AND 40)
      AND (premium_price_tier IS NULL OR (premium_price_tier >= 1 AND premium_price_tier < price_tier)));
  END IF;
END $$;
```

**Prisma.** Add `priceTier Int? @map("price_tier") @db.SmallInt` and `premiumPriceTier` to `model Collection` (`prisma/schema.prisma:349-403`), with a comment that points to the SQL file.

**Audit.** Changes to price and mode go through the existing `recordAudit` into `collection_audit`.

### 1.2 App Supabase: purchases ledger

New migration: `chessever-frontend/supabase/migrations/20261202xxxxxx_collection_purchases.sql`.

```sql
create table public.collection_purchase_intents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  collection_id text not null,            -- gamebase collection.id (text uuid)
  collection_slug text not null,
  product_id text not null,               -- col_2999 | mac_col_2999
  price_tier smallint not null check (price_tier between 1 and 40),
  price_kind text not null check (price_kind in ('full','premium')),
  platform text not null check (platform in ('ios','android','macos')),
  status text not null default 'pending'
    check (status in ('pending','claimed','superseded','expired')),
  purchase_id uuid,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '24 hours'
);
create unique index collection_intents_one_pending
  on public.collection_purchase_intents (user_id, product_id) where status = 'pending';

create table public.collection_purchases (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  collection_id text,                     -- null only while status = 'credit'
  collection_slug text, collection_title text,
  author_user_id uuid,                    -- gamebase owner_user_id when owner_auth_project = prod
  author_ref text,                        -- catalog author id (account:/credit:) for payouts
  provider text not null check (provider in ('stripe','app_store','play_store','mac_app_store')),
  product_id text not null,
  price_tier smallint not null check (price_tier between 1 and 40),
  price_kind text not null check (price_kind in ('full','premium')),
  list_usd_cents integer not null,
  paid_amount_minor bigint, paid_currency text, paid_usd_cents integer,
  store_transaction_id text, store_original_transaction_id text, rc_event_id text,
  stripe_checkout_session_id text unique, stripe_payment_intent_id text, stripe_customer_id text,
  intent_id uuid references public.collection_purchase_intents(id),
  status text not null default 'active'
    check (status in ('active','credit','refunded','disputed','revoked','duplicate')),
  is_sandbox boolean not null default false,
  expires_at timestamptz,                 -- set only for sandbox grants (7 days)
  granted_at timestamptz not null default now(),
  revoked_at timestamptz, revoke_reason text,
  raw jsonb not null default '{}'::jsonb,
  check ((status = 'credit') = (collection_id is null))
);
create unique index collection_purchases_store_txn
  on public.collection_purchases (provider, store_transaction_id) where store_transaction_id is not null;
create unique index collection_purchases_one_active
  on public.collection_purchases (user_id, collection_id) where status = 'active';
create index on public.collection_purchases (stripe_payment_intent_id);
create index on public.collection_purchases (author_user_id, granted_at);

create view public.user_collection_ownership with (security_invoker = true) as
  select user_id, collection_id, provider, granted_at
  from public.collection_purchases
  where status = 'active' and collection_id is not null
    and (expires_at is null or expires_at > now());
```

**RLS**
- Enable RLS on both tables.
- One policy per table: `for select to authenticated using (user_id = auth.uid() and coalesce((auth.jwt()->>'is_anonymous')::boolean,false) = false)`.
- No insert, update or delete for clients. Only the service role writes.
- `revoke all on ... from anon, authenticated; grant select on ... to authenticated;` for both tables and the view.

**What each status means**
- `credit`: a paid store transaction that no collection claimed. This happens when the claim was lost, or when the same collection was bought twice on mobile. It is applied automatically to the reader's next intent for the same `product_id`.
- `duplicate`: a Stripe double payment. It is refunded automatically.
- `disputed`: access is suspended. A won dispute sets the row back to `active`.

**Sandbox.** Sandbox grants are allowed, because App Review and TestFlight use sandbox. They expire 7 days after the grant, so a tester never owns a paid book for good. Stripe `livemode=false` events are rejected in production.

---

## 2. Price ladder

**One rule, three copies.** Each copy has the same 40-row table test.
- gamebase `src/services/collection-price-ladder.ts`
- chessever-frontend `supabase/functions/_shared/collection_price_ladder.ts`
- web `src/lib/collection-price-ladder.ts`

Apps never compute prices: the server sends `productId` and `usdCents`.

```ts
export const LADDER_TIERS = 40;
export const tierUsdCents = (t: number) => 999 + (t - 1) * 1000;   // 1 → 999, 40 → 39999
export const tierProductId = (t: number) => `col_${String(tierUsdCents(t)).padStart(4, "0")}`;
export const tierFromProductId = (id: string) => /^(?:mac_)?col_(\d{4,5})$/.exec(id) ... // inverse, null if off-ladder
```

**Store products (consumable)**

| Store | Product ids |
|---|---|
| iOS ASC app 6752567269 | `col_0999` … `col_39999` |
| Android `com.chessEver.app` | same ids, one-time products |
| MAS ASC app 6824524785 | `mac_col_0999` … `mac_col_39999` (prefixed so App Store Connect id uniqueness across apps is never a question) |
| RevenueCat | 120 products (3 apps × 40). Type **Consumable**. Attached to **no entitlement** and **no offering**. |

**Why consumables.** A non-consumable can be bought only once per account, so one shared tier product could unlock only one collection per price. Ownership therefore lives only in the server ledger, and that ledger is how purchases are restored.

**Stripe: pre-created Prices, not `price_data`**
- **Setup.** One Product, "ChessEver collection", with 40 one-time USD Prices whose `lookup_key` equals the product id (`col_2999`). They are found with `stripe.prices.list({lookup_keys:[...]})`, the same pattern as `stripe-checkout/index.ts:169-181`.
- **Why**
  1. Tiers match the store products exactly, which simplifies per-tier reporting and payout reconciliation.
  2. It is the path this codebase already runs with `adaptive_pricing` (`stripe-checkout/index.ts:392`).
  3. `product_data` would create a new Product object on every sale.
  4. Amounts are fixed Stripe objects, never computed at request time.
- **Cost.** Checkout's line item reads "ChessEver collection". The collection title appears through `custom_text.submit.message`, `payment_intent_data.description` and the invoice description.

**Pending verification.** Apple's price grid points at $209.99–$399.99, and Google Play's one-time maximum (around USD 400), need checking in App Store Connect and Play Console before creation. See §9.

---

## 3. Access decision (gamebase, single rule)

### 3.1 The rule

New pure module `src/services/collection-offer.ts`:

```ts
type Mode = "free" | "premium" | "paid" | "paid_discount";
decideAccess({ mode, signedIn, superadmin, ownerPublisher, owned, premiumSub, rewarded }):
  mode === "free"                       → entitled
  !signedIn                             → auth_required
  superadmin || ownerPublisher          → entitled
  owned === true                        → entitled            // every mode: a buyer keeps it after any mode change
  mode === "premium" && (premiumSub || rewarded) → entitled
  any needed input === null (outage)    → entitled:null (503 / contentLocked:null, never a buy button)
  mode === "premium"                    → premium_required (403)
  else                                  → purchase_required (403)
viewerPrice(mode, premiumSub /* subscription only, no rewarded */):
  paid → "full"; paid_discount → premiumSub ? "premium" : "full"
```

### 3.2 Wiring in `src/services/collections-access.ts`

`verdictFor` (`:218-275`) takes a new `collection: {id, mode}` option.
- For `paid` and `paid_discount` it **does not** forward `x-rewarded-session` to `auth.isPremium` (`:241-247`).
- It calls the premium check only to work out `viewerPrice`.
- It adds the ownership read.

**New reader `ownedCollectionIds(user, token, {fresh})` in `supabase-auth.service.ts`**
- Follows the `premiumFromView` pattern (`:679-705`).
- Request: `GET /rest/v1/user_collection_ownership?select=collection_id&user_id=eq.<uid>`, with the anon key and the user's bearer.
- Cache key `auth:owned:v1:<ref>:<uid>`, TTL 60 s. `wantsFresh` (`Cache-Control: no-cache`, `collections-access.ts:117-128`) skips the cache.
- Errors become outage semantics.
- One set per user serves the gate, the catalog and the videos.
- The test project stays untrusted, the same as `SUPABASE_AUTH_TEST_TRUST_PREMIUM`.

### 3.3 Places that compare `access` today (all must move to `mode`)

| Location | Today | Change |
|---|---|---|
| `collections.controller.ts:221` `gate()` | `if (ref.access !== "premium") return false` | Gate when mode is not `free`. |
| `collections.controller.ts:281,286` `getCollection` | premium only | Use the mode. |
| `collections.controller.ts:325` `listStoryGames` | premium only | Paid modes answer an empty list, so Today stories never hand out paid PGNs. The admin portal's story builder (`chessever-admin-portal/worker/today-stories.ts:112-124`) skips them. |
| `collection-catalog.service.ts:52` | `c.access='free'` for non-premium | `(access='free' OR (access='premium' AND :premium) OR c.id = ANY(:owned))`. |
| `collection-game-videos.ts:15,24` and `collection-video-sources.ts:32` | one `entitled` boolean | Take `premium` and `owned`, and apply the same predicate per collection. **Today a stored `paid` value would leak video URLs to any Premium or rewarded caller.** |
| `collections.service.ts:577,1164` (`toSummary`, `findPublished`) | collapse to free/premium | Keep the legacy `access` (`free` stays free, everything else is `premium`). Add `mode`, `priceTier` and `premiumPriceTier` to `PublishedRef` and the summary. |

### 3.4 `offers=1` capability

- New clients add `offers=1` to every collections read. `gamebase-proxy` forwards query params (`chessever_frontend_desktop/supabase/functions/gamebase-proxy/handler.ts:109-110`), so the proxy needs no change, and a distinct query keeps any URL cache separate.
- Without `offers=1`, the following leave paid modes out (`AND COALESCE(c.access,'premium') NOT IN ('paid','paid_discount')`):
  - lists (`/api/collections`, `catalog/books`, `catalog/authors` counts, `for-event`, `for-opening`, `openings`, by-player)
  - catalog games
  - stories
- Without `offers=1`, `requirePublished` answers `404 update_required` for a paid collection.

### 3.5 What a locked caller receives

`GET /api/collections/:slug?offers=1` (viewer route; additive fields):

```json
{ "access": "premium",
  "offer": { "mode": "paid_discount",
             "price":        { "tier": 3, "productId": "col_2999", "usdCents": 2999 },
             "premiumPrice": { "tier": 2, "productId": "col_1999", "usdCents": 1999 } },
  "owned": false, "viewerPrice": "full",
  "contentLocked": true, "lockReason": "purchase_required",
  "sections": [ /* intros nulled, lockSections() */ ] }
```

- **Storefront** (public by design): the cover, About, credits, author channels, the table of contents, and per-game card metadata (players, result, ECO; `GET /:slug/games` without `include`, `/players`).
- **Gated** (`403 purchase_required`, message "This collection is sold separately."): `include=pgn|tags`, `getGamePgn`, and videos.
- `offer` is also in list summaries, so cards can show a price. It is not per user.

### 3.6 Buyers and unpublished books

`requirePublished` gains `requireReadable(slug, viewer)`: an `archived` or unpublished collection still opens for a viewer whose ownership set contains it. The default is that buyers keep access (open question 3).

### 3.7 Commerce routes (server to server)

New router `src/routers/commerce.router.ts`, mounted at `/api/commerce`.
- It is not in `CONTRIBUTOR_SAFE` paths (`api.ts:30-40`) and not in the proxy allowlist.
- It needs `X-Commerce-Key` equal to env `GAMEBASE_COMMERCE_KEY`.
- Routes:
  - `GET /api/commerce/collections/:idOrSlug/offer` returns `{id, slug, title, kind, coverUrl, status, mode, priceTier, premiumPriceTier, owner:{userId, authProject}, authorRef}`.
  - `POST /api/commerce/ownership/invalidate {userId, collectionId}` deletes `auth:owned:v1:*:<uid>`.

**Flag.** `COLLECTIONS_PAID_ENABLED` (default `false`). While off, the console cannot set a paid mode, `/me` leaves out the `offer:edit` capability, and the commerce routes answer 503.

---

## 4. Mobile purchase flow (RevenueCat consumables)

All endpoints are on `collection-purchase` (verify_jwt=false; the function authenticates in its body with `userFromBearer` and refuses anonymous accounts).

### 4.1 Steps

**1. Status.** `GET collection-purchase?collection=<slug>` returns `{mode, owned, viewer_price, product_id, usd_cents, credit_available, sales_enabled}`.
- `product_id` is MAS-mapped when `platform=macos`.
- The server calls the commerce `offer` route and reads `user_premium_view` with the service role.
- In `paid_discount`, when the view says not Premium, it falls back to the `entitlement` function with the caller's bearer, which syncs RevenueCat.

**2. Localized price.** `Purchases.getProducts([productId], productCategory: ProductCategory.nonSubscription)`. The app shows `StoreProduct.priceString` and never the USD value. It never touches `offerings.current` (`revenue_cat_service.dart:337`).

**3. Intent.** `POST {action:'intent', collection, platform}`. The server:
- refuses with `409 already_owned` or `409 not_for_sale`;
- recomputes the required tier, and answers `409 price_changed {product_id}` when it differs from the client's;
- applies a matching `credit` row if one exists and answers `{granted:true, via:'credit', purchase_id}` (no store charge);
- otherwise marks older `pending` intents for the same `(user, product_id)` as `superseded` and inserts a new one, returning `{intent_id, product_id}`.

**4. Purchase.** New `RevenueCatService.purchaseCollectionProduct(StoreProduct)`.
- It reuses `_forCurrentAccount(requirePermanentAccount: true)` (`revenue_cat_service.dart:91-110`) and `BillingAccountQueue`.
- It calls `Purchases.purchase(PurchaseParams.storeProduct(p))` and returns `storeTransaction.transactionIdentifier`.
- It does **not** use `_runPurchase` (`:517`), which treats anything without the Premium entitlement as a failure.
- The transaction id is persisted locally, keyed by intent, before the claim is sent.

**5. Claim.** `POST {action:'claim', intent_id, transaction_id}`.
- The server calls `GET https://api.revenuecat.com/v1/subscribers/{uid}` with `REVENUECAT_API_KEYS`, reusing the client in `revenuecat-sync/index.ts:225-260`.
- The transaction must be in `subscriber.non_subscriptions[intent.product_id]`, matching `store_transaction_id` or `id`. On Android, check in sandbox whether the SDK id is the order id.
- Its `purchase_date` must be at least `intent.created_at - 5 min`.
- The insert is unique on `(provider, store_transaction_id)`.
- If the reader already owns the collection, the row becomes a `credit`.
- On success the server calls the commerce `invalidate` route and returns `{granted:true, collection:{slug,title,cover_url}}`.
- If RevenueCat does not list the transaction yet, the answer is `202 pending`; the client retries at 1, 2, 4, 8 and 16 s.

**6. Confirm.** The dormant `CollectionPremiumConfirm` / `CollectionUnlockPhase` / `kCollectionConfirmBackoff` machine (`lib/screens/collections/collection_bindings.dart:26-215`) is revived as `CollectionPurchaseConfirm`. grep finds no caller under `lib/` or `test/`. It re-reads the detail under `holdFreshAccess` until `contentLocked == false`, then shows the celebration, then resumes the open.

### 4.2 Webhook backstop

In `supabase/functions/revenuecat-webhook/index.ts`, insert a branch before `syncSubscriptionEvent` (`:233-237`): `if (tierFromProductId(productId)) return handleCollectionEvent(event)`. The handler lives in the new `revenuecat-webhook/collection-purchases.ts`.

- **`NON_RENEWING_PURCHASE`**
  - If the transaction is already in the ledger, the event only adds `paid_amount_minor`, `paid_currency` (`price_in_purchased_currency`, `currency`) and `paid_usd_cents` (`price`).
  - Otherwise the newest `pending` intent for `(app_user_id, product_id)` created before `purchased_at_ms` is claimed.
  - With no such intent, the purchase is inserted as a `credit`.
- **`CANCELLATION` with `cancel_reason` in REFUND, CUSTOMER_SUPPORT or FRAUD:** match on `transaction_id`, set `status='refunded'`, `revoked_at`, then call `invalidate`. A refunded credit is just closed.
- **Analytics:** call `recordPaymentAnalytics` with the same `revenuecat:<eventId>` key and payload as today (`:243-279`).
- **Skipped:** affiliate conversions (the branch returns before that code; default: affiliates earn nothing on collections) and subscription sync.

### 4.3 Restore and recovery on other devices

- Ownership is the server ledger, so any device signed in to the same account sees every purchase. No store restore is needed.
- **"Restore purchase"** (text action in the buy popup) and **app start** both call `POST {action:'reconcile', platform}`. It scans RevenueCat `non_subscriptions` for collection product ids that are not in the ledger and matches them to intents, or records them as credits.
- **App start** additionally first re-sends any locally persisted unclaimed `(intent_id, transaction_id)`.
- A RevenueCat TRANSFER moves nothing in the ledger. Ownership stays with the account that claimed it.

### 4.4 Fixes required first

- `lib/widgets/paywall/premium_paywall_sheet.dart:168-169` treats any active entitlement as Premium (`entitlements.active.isNotEmpty`). Change it to `.containsKey(RevenueCatService.premiumEntitlement)`.
- Desktop `lib/revenue_cat_service/subscribe_state.dart:240-247` (`hasAnyEntitlement`, `values.first`) gets the same fix.
- Defensive only: collection products carry no entitlement.

---

## 5. Desktop and app.chessever.com (Stripe Checkout, mode=payment)

### 5.1 Function: new `collection-purchase` action, not an extension of `stripe-checkout`

**Why a new function**
- `stripe-checkout` rejects Premium members on non-lifetime checkouts through `blocksDuplicateCheckout` (`:146-166`).
- It takes only `{tier 1-3, interval}`.
- Its source exists only in the remote-less, dirty `desktop_oss` tree.

**Changes to existing `stripe-webhook`: none.** With collection sessions it:
- upserts `user_stripe_customers`;
- records the `purchase` analytics for every paid payment-mode session (`:1145-1163`);
- grants lifetime only when `metadata.interval==='lifetime'` (`:971`);
- on `charge.refunded`, `revokeLifetimeOnRefund` skips non-lifetime sessions (`:745`), and `markAffiliateInvoiceRefunded` matches no row.

It never mirrors collection sessions to RevenueCat, because the mirroring at `:889` sits inside `grantLifetimeAccess`.

### 5.2 Checkout

`POST {action:'checkout', collection, return_to:'desktop'|'web'}`. The server:
- requires a permanent account;
- refuses `already_owned` or `not_for_sale`;
- computes `viewer_price` from the server entitlement;
- resolves the price by `lookup_key`;
- reuses or creates the customer through `user_stripe_customers` (port `existingCustomerId`, `stripe-checkout/index.ts:55-66,183-200`, using the idempotency key `cust:<uid>`);
- creates the session below.

```
mode:'payment', line_items:[{price, quantity:1}], adaptive_pricing:{enabled:true},
client_reference_id: uid, expires_at: now+30min,
metadata = payment_intent_data.metadata = { purchase_kind:'collection', supabase_user_id, collection_id,
  collection_slug, price_tier, price_kind, author_user_id, author_ref, return_to },
payment_intent_data.description: `ChessEver collection: ${title}`,
invoice_creation:{enabled:true, invoice_data:{description: title}},
custom_text:{submit:{message:`${title}. Yours on phone, desktop and the web.`}},
NO discounts, NO allow_promotion_codes     // the lifetime fence, stripe-checkout :420-433
success_url: desktop chessever://billing/collection-success?session_id={CHECKOUT_SESSION_ID}&collection=<slug>
             web     https://app.chessever.com/<collection route>?purchase=success&session_id={CHECKOUT_SESSION_ID}
cancel_url:  chessever://billing/cancel | the collection route ?purchase=canceled
Idempotency-Key: `col:${uid}:${collection_id}:${tier}:${floor(now/60s)}`
```

All URLs are built on the server, and the client sends only an enum.

**Discount window.** A Premium lapse during the 30-minute session keeps the discount. This is accepted.

### 5.3 Grant

Separate Stripe endpoint `collection-stripe-webhook`, with its own secret `STRIPE_COLLECTION_WEBHOOK_SECRET`. Events:
- `checkout.session.completed`
- `checkout.session.async_payment_succeeded`
- `charge.refunded`
- `charge.dispute.created`
- `charge.dispute.closed`

Rules:
- Act only when `metadata.purchase_kind==='collection'` and `livemode`.
- Grant when `payment_status` is `paid` or `no_payment_required`.
- The insert is idempotent on `stripe_checkout_session_id` and stores the payment intent, `amount_total` and `currency`.
- If the reader already owns the collection, the row is marked `duplicate` and the payment is refunded automatically with `stripe.refunds.create({payment_intent})`.
- Then call `invalidate`.

### 5.4 Refunds and disputes

The row is found by `stripe_payment_intent_id`; no Stripe list call is needed.

| Event | Effect |
|---|---|
| Full refund | `refunded` |
| Partial refund | Nothing; mirrors the lifetime rule at `:795`. |
| `dispute.created` | `disputed` |
| `dispute.closed` with `won` | `active` |

### 5.5 Return and refresh

`GET collection-purchase?session_id=cs_...` checks `client_reference_id` against the caller, like `checkout-confirmation.ts`. It also **pull-grants**: if the session is paid and the webhook has not landed yet, it runs the same idempotent grant. It returns `{state, collection:{slug,title,cover_url}, amount, currency, transaction_id}`.

**Desktop**
- New `DesktopBillingService.createCollectionCheckout(slug)`. It keeps the `checkout.stripe.com` host check (`desktop_billing_service.dart:338-344`) and `launchCheckoutUrl`.
- In `desktop_main.dart:455-490`, add `case '/collection-success'`: confirm, then `holdFreshAccess` re-read, then the celebration.
- Also poll status every 3 s for up to 3 min while the dialog is open, and offer an "I've paid, check again" text action.

**app.chessever.com**
- Create the session in the app, then navigate the same tab (`_self`) to Stripe. A location change after `await` is not blocked by popup blockers.
- Before leaving, store the return location the way `rememberWebAuthReturnLocation` does (`lib/web/auth_return_location_web.dart`).
- On return, read `purchase` and `session_id` from `Uri.base`, strip them, confirm, then celebrate.
- Not checked: that the web build has a routable collection path accepted by `safeWebAuthReturnDestination`. If it has none, use `/?collection=<slug>`.

### 5.6 Mac App Store

Apple 3.1.1 requires IAP for paid digital content there. Stripe already throws in that edition (`desktop_billing_service.dart:139-141`).

**Recommendation**
- MAS sells through `MacAppStoreBilling` with the `mac_col_*` ladder and the same intent/claim/reconcile endpoints (`platform:'macos'`).
- It is the same RevenueCat project, so `GET /v1/subscribers/{uid}` sees MAS transactions.
- Branch order: `kIsWeb` first, then `isMacAppStore` (desktop AGENTS.md:300).
- Until the MAS products are live (server `sales_enabled` per platform), MAS shows the price, and the dialog says "Not available in this edition yet." It has no link and no web mention.
- Owned collections unlock in MAS from the ledger regardless of where they were bought.

---

## 6. Admin console (chessever.com/account superadmin)

Base: land or rebase PR #1000 first, and bump past 0.47.0.

### 6.1 Model (`src/lib/superadmin-collections.ts`)
- Widen `Access` to the four modes (`:29`).
- Add `priceTier` and `premiumPriceTier` to `BookSummary`, `BookDetail`, `BookForm` and `EMPTY_BOOK_FORM`.
- Update `accessOf` (`:710-713`) and `normalizeBook` (`:673-677`).
- `accessText` (`:715`): "Premium" / "Free" / "Sold, $29.99" / "Sold, $29.99 ($19.99 with Premium)".
- `statusExplainer` (`:753-757`).
- Add `PRICE_TIERS` (the ladder plus `formatUsd` from `src/broadcast/lib/premium-pricing.ts:100`) and a new `validateOffer(form)` that returns field errors.
- `bookPatch` (`:1188-1206`) always sends the triple `{access, priceTier, premiumPriceTier}` when any of them changed, with null for unused tiers.
- `FIELD_WORD`: `priceTier: "price"`, `premiumPriceTier: "Premium price"`.

### 6.2 UI (`BookDetails.tsx`)
- Replace the read-only Access block and "Make it Premium" (`:80-84`, `:367-378`, `:559-577`) with an `OfferFields` block:
  - `Choice` (`ui.tsx:245`): Premium · Free · Sold · Sold, less with Premium.
  - `Field` "Price" as a native `<select>` styled with `inputClass`, 40 options, tabular-nums.
  - `Field` "Premium price", listing only tiers below the price.
  - Hint: "Buyers keep it for good. A new price applies to new sales only."
- Leaving a sold mode shows `ConfirmInline`: "Readers who bought it keep it."
- Edit rights: superadmins with the `offer:edit` capability. Publishers see the `accessText` read-only.
- `NewBook.tsx` keeps the Premium default (`:364-366`, `:996-999`).
- The `BookEditor.tsx:382,557` header and the `Console.tsx:513` row use `accessText`.

### 6.3 API
- Same `PATCH collections/:id`; it is already on the allowlist (`src/lib/gamebase-superadmin-core.ts:85`). No new ROUTES entry.
- Gamebase zod (`collections.controller.ts:42,504`):
  - `accessSchema = z.enum(["free","premium","paid","paid_discount"])`
  - `priceTier: z.number().int().min(1).max(40).nullable().optional()`, and the same for `premiumPriceTier`
  - a `superRefine` that mirrors `collection_offer_check`, answering 422 `invalid_offer`.
- Add the two fields to `SUPERADMIN_FIELDS` (`superadmin-collections.controller.ts:356-371`). Publisher creates stay forced to premium (`:329-343`).
- Library publication (`library-publication.service.ts:120-175`) must never write `access`, `price_tier` or `premium_price_tier` on update. The library `inputSchema` stays strict without them.
- **Share page.** `src/lib/collection-share.ts` must send `offers=1`, or paid share pages would 404.

---

## 7. Client UX

### 7.1 Mobile popup: `showCollectionPurchaseChoice`

New file `lib/widgets/paywall/collection_purchase/collection_purchase_choice.dart`.

**Shell (identical to `_AccessChoice`)**
- `showGlassDialog`, `GlassDialog(tone: colors.popup, maxWidth 352, radius 20)`.
- Padding 20/28/20/8.
- `ChoicePlate` and `ChoiceDismissButton` from `rewarded_premium/choice_plate.dart`.

**Hero mark.** The collection cover at 56 pt height, radius 8, with a 1 px self-coloured edge, in place of `PremiumMark`.

**Title.** The collection title in 22/1.25 w700, at most 2 lines.

| Mode, viewer | Subtitle | Plates |
|---|---|---|
| premium | Existing rewarded/Premium popup, unchanged | |
| free | No popup | |
| paid | "Yours to keep, on every device." | upgrade: **Buy for {priceString}** · dismiss **Not now** · text **Restore purchase** |
| paid_discount, not Premium | "Premium members pay {premiumPriceString}." | upgrade: **Buy for {priceString}** · watch: **Get Premium, pay {premiumPriceString}** (opens `showPremiumPaywallSheet(allowRewarded:false)`, then re-enters this popup) · **Not now** |
| paid_discount, Premium | "Your Premium price." plus a 13pt textSecondary line "{fullPriceString} without Premium" | upgrade: **Buy for {premiumPriceString}** |
| credit available | "You have a {priceString} purchase credit." | upgrade: **Use your credit** |
| guest | Buy first goes through `showAuthUpgradeSheet` ("Sign in to buy") | |

**Busy labels:** "Opening…", "Purchasing…", "Confirming…". After 35 s the plate becomes "Retry confirmation".

**Snacks** (`showAppSnack`)
- "Your payment went through. It unlocks as soon as the store confirms it."
- "Could not open the store. Please try again."
- "Sales are paused. Please try again later."

**Gate switch.** In `open_collection_game.dart`, replace `_collectionNeedsPremium` and `_requestCollectionPremium` (`:17-30`) with an `offer.mode` switch. `fetchPlayableGames` stays the authority.

The same switch replaces the hard-coded Premium gates at:
- `feed_collection_page.dart:224` (a paid button reads "{price}", or "Owned")
- `story_viewer.dart:121-146`
- `editorial_link_service.dart:163`

### 7.2 Desktop and web dialog: `showCollectionPurchaseDialog`

New file `lib/desktop/widgets/collections/collection_purchase_dialog.dart`.
- **Shell.** The `WebPremiumPaywall` frame: 520 wide, radius 18, `kDividerColor` edge, `kBlack2Color` surface.
- **Header.** Cover thumbnail plus title at 16/w600.
- **Body.**
  - Price at 46/w600 tabular. In the discount mode for a non-Premium reader, the second line reads "{premium} with Premium. See Premium" as a text link with no animated underline.
  - One white primary button, "Buy for $29.99", with no outlined twin.
  - The line "Prices in USD. Checkout may show your currency."
- **Unlock routing.** `unlockCollection` (`collection_actions.dart:229-251`) routes by mode. `confirmCollectionPremium` (`:190-225`) is generalised to confirm a purchase.
- **Locked fallback.** For paid modes, `isCollectionLocked` (`collections_reader.dart:500-520`) relies only on `contentLocked`. A `null` verdict means retry, never "unlocked".
- **Copy.** `CollectionUnlockButton` / `collectionUnlockLabel` (`collection_text.dart:52`) read "Buy for $X". `DesktopLockGlyph(reason: 'Sold separately')`.

### 7.3 Celebration ("It's yours")

- Mobile: `lib/widgets/paywall/collection_celebration.dart`.
- Desktop and web: `lib/desktop/widgets/collections/collection_celebration.dart`. A separate file, because the mobile overlay pulls in mobile plugins.
- Barrier black at 0.85, dark forced, not auto-dismissed.

**Signature.** The real cover at about 180 pt (mobile) or 200 px (desktop) settles in with a spring: y +16→0 and rotation −2°→0. It is fully visible from frame 0. The four corner squares of the ChessEver mark, borrowed from `PremiumMark`'s assemble motion (`premium_marks.dart:221`), close onto the cover's corners like photo-mount corners, as if the book is being mounted into the reader's library. A tight directional shadow is tinted to the cover's own colour.

**Copy and action**
- Headline "It's yours." at 28 w700 InterDisplay (desktop: house sans).
- The collection title.
- "On your phone, desktop and the web." in textSecondary.
- One action: "Open the collection" (upgrade-tone plate on mobile, white primary on desktop). It resumes the game that triggered the purchase (`resumePremiumAction` pattern).

**Excluded.** No confetti, radial glow, purple, gradient icon or pill. Mobile adds a success haptic, then `ReviewPromptService.maybePrompt` after close.

### 7.4 Owned and price in the catalog

- **Card meta line.** "Owned" in textPrimary w600 for an owned paid collection, and "$29.99" in tabular for an unowned one. Plain text, no chip.
- **About header.** "Sold separately, $29.99" or "Owned".
- **Where the owned ids come from.** The client reads its own owned ids directly from `user_collection_ownership` (Supabase, RLS). List routes stay user-agnostic and cacheable.

---

## 8. Deploy order, compatibility, flags

### 8.1 Deploy order

1. **Supabase migration** (§1.2).
2. **gamebase 1.17.0:**
   - `db:collection-offers`
   - mode, `offers=1`, the rule, catalog, videos and stories
   - commerce router
   - `COLLECTIONS_PAID_ENABLED=false`
   With no paid rows this behaves exactly as today.
3. **Edge functions** (`--no-verify-jwt`):
   - `collection-purchase`, `collection-stripe-webhook`, and `revenuecat-webhook` with the collection branch.
   - The branch must ship before any store product exists.
   - Run `which_repo_owns_function.sh revenuecat-webhook` first. The stale `/Users/berkay/projects/chessever-revenuecat-webhook` maps NON_RENEWING_PURCHASE to Premium.
   - Afterwards, run `check_edge_function_auth.sh`.
4. **Stripe:** Product, 40 Prices, the new webhook endpoint and its secret.
5. **Stores:** 120 products, and the RevenueCat products with no entitlement and no offering.
6. **Clients:**
   - mobile (TestFlight/internal `store: testing`), with the §4.4 fix
   - desktop/web/MAS (desktop `main`, version bump)
   - console, after PR #1000
7. **Flags on:** `COLLECTIONS_PAID_ENABLED=true` and `COLLECTION_SALES_PLATFORMS=stripe,app_store,play_store`, with `mac_app_store` added once its products are approved.
8. **Rehearsal:** price one internal collection, buy it with a non-superadmin account on each platform (sandbox for stores), refund it, and confirm the revoke.

### 8.2 Old builds

Paid collections never appear (no `offers=1`), and a shared link answers 404. No old build can show the Premium paywall for a paid book or open one:
- old mobile reads unknown values as premium;
- old desktop reads unknown event values as free;
- the server enforces in both cases.

A buyer on an old build must update to read. The `update_required` code is ready for a future in-app "update" message.

### 8.3 Flags

| Flag | Where | Default |
|---|---|---|
| `COLLECTIONS_PAID_ENABLED` | gamebase | false |
| `COLLECTION_SALES_ENABLED` | edge env | false |
| `COLLECTION_SALES_PLATFORMS` | edge env | none |

When sales are off, clients show "Sales are paused" and never a dead button.

---

## 9. External setup

**Only the user can do these**
1. App Store Connect, iOS app 6752567269 and MAS app 6824524785:
   - confirm the CI API key has the **App Manager** role;
   - choose the base price points (verify $209.99–$399.99 exist);
   - add a review screenshot and note;
   - submit the first IAPs with an app version (the creation itself can be scripted, below).
2. Play Console: confirm the service account has monetization permission and that $399.99 is within the one-time maximum.
3. RevenueCat dashboard (project `proj61b01fe1`):
   - create a **v2 secret key with write access** for the script;
   - confirm the webhook delivers NON_RENEWING_PURCHASE and CANCELLATION for all three apps, including MAS;
   - confirm the transfer behaviour.
4. Stripe: confirm adaptive pricing applies to one-time prices. Decide on Stripe Tax (open question 5).
5. Set secrets:
   - Supabase: `STRIPE_COLLECTION_WEBHOOK_SECRET`, `GAMEBASE_COMMERCE_KEY`, `COLLECTION_SALES_ENABLED`, `COLLECTION_SALES_PLATFORMS`
   - gamebase host: `GAMEBASE_COMMERCE_KEY`, `COLLECTIONS_PAID_ENABLED`
   - `GAMEBASE_API_BASE` already exists for `gamebase-proxy`.
6. Update the Terms and refund policy for the marketplace.

**Scriptable with existing credentials** (new `chessever-frontend/scripts/billing/`)

| Script | Credentials | Does |
|---|---|---|
| `create_asc_collection_iaps.py` | `APP_STORE_CONNECT_*` | `inAppPurchasesV2` CONSUMABLE, `inAppPurchasePriceSchedules`, localizations, review screenshot. Idempotent on product id. |
| `create_play_collection_products.py` | `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` | Android Publisher one-time products. |
| `create_revenuecat_collection_products.py` | the new v2 key | `POST /v2/projects/{id}/products`, type consumable, no entitlement. |
| `create_stripe_collection_prices.py` | `STRIPE_KEY` | Product plus 40 lookup-key prices (pattern of `scripts/update_stripe_prices.py`), and `webhook_endpoints.create` for the 5 events, printing the secret once. |

---

## 10. Work breakdown

### A. chessever-frontend: Supabase

**A1. Migration (§1.2)**
- Test: `supabase/tests/collection_purchases.sql` inside `begin…rollback`. Covers RLS select-own, the anonymous refusal, the one-active unique index, the credit check, and sandbox expiry in the view.

**A2. `_shared/collection_price_ladder.ts` and `_shared/collection_ledger.ts`**
- Ledger functions: `grantFromStoreTxn`, `grantFromStripeSession`, `revokeBy*`, `applyCredit`, `invalidateGamebase`.
- Test: the 40-row ladder table, plus ledger idempotency with a fake client.

**A3. `functions/collection-purchase/index.ts`** (status, intent, claim, reconcile, checkout, confirm)
- Tests with a fake RevenueCat, Stripe and gamebase:
  - price recompute
  - `already_owned`
  - credit applied
  - claim with an unknown or already-claimed transaction
  - 202 pending
  - checkout metadata has no discounts
  - `return_to` enum
  - confirm pull-grant

**A4. `functions/collection-stripe-webhook/index.ts`**
- Tests: signature check, `livemode` refusal, the `purchase_kind` filter, completed/async grants, duplicate auto-refund, full vs partial refund, dispute open/won/lost.

**A5. `revenuecat-webhook/collection-purchases.ts` and the branch in `index.ts`**
- Tests: claim backstop picks the newest prior intent, credit with no intent, amount enrichment, refund revoke, no affiliate row, no subscription sync.

**A6. Config and docs**
- `supabase/config.toml` blocks `verify_jwt=false` for both new functions.
- The `AGENTS.md` verify_jwt list and a "Collection purchases" section.
- Add both slugs to `chessever_frontend_desktop_oss/scripts/check_edge_function_auth.sh`.

### B. gamebase (1.17.0, `API_CHANGELOG.md`, `openapi.yaml` enums ~8768/9662/9709 plus `offer` and `owned`, `docs/collections.md` Access §263-366 including the stale per-kind lines)

**B1. SQL and data layer**
- `sql/collection-offers.sql`, `package.json` `db:collection-offers`, Prisma fields, `COLLECTION_COLUMNS` and `toSummary`/`findPublished` mode plus offer.
- Test: `collections-bindings.integration.test.ts` constraint cases.

**B2. `collection-offer.ts` and `collection-price-ladder.ts`**
- Test: the `decideAccess` truth table, covering every mode × {signed out, Premium, rewarded, owned, superadmin, owner, outage}. Rewarded never opens a paid mode.

**B3. Ownership reader in `supabase-auth.service.ts` and `verdictFor` changes**
- Tests: `supabase-auth.service.test.ts` (fake fetch, cache TTL, no-cache bypass, outage) and `collections-access.test.ts`.

**B4. Controller**
- `gate`, `getCollection`, `listStoryGames`, `requireReadable`, `purchase_required`, and `offers=1` / `update_required`.
- Test: a controller test per route and mode.

**B5. Catalog, videos and list filters**
- Tests: catalog query predicate tests, and the video leak regression (Premium caller, paid collection, no video).

**B6. Superadmin zod, `SUPERADMIN_FIELDS`, capability `offer:edit`; library publication must not write offers**
- Tests: `superadmin.service.test.ts`, `library.router.test.ts`.

**B7. `commerce.router.ts`**
- Test: key required, not reachable with a contributor or client key.

### C. chessever_web_frontend (after PR #1000)

**C1. Model in `superadmin-collections.ts`** (offer model, `validateOffer`, `bookPatch` triple)
- Test: extend `test/superadmin-collections.test.ts` (`:271-273`, `:819-826`, `:872-876`).

**C2. UI**
- `OfferFields` in `BookDetails.tsx`; `BookEditor.tsx` and `Console.tsx` text.
- Test: `npm run test:superadmin-browser` (mode switch, tier filtering, confirm on leaving a sold mode, publisher read-only).

**C3. `collection-share.ts` sends `offers=1`**
- Test: the share-page unit test.

### D. chessever-frontend: app (minor bump; version in the commit subject)

**D1. Models** (`collections_models.dart`): `CollectionOffer`, `owned`, `viewerPrice`, `isPurchaseGate` (`purchase_required`), `offers=1` on every collections read in `gamebase_repository.dart:939-1160`
- Test: `fromJson` fixtures, including the legacy `access` combined with `offer`.

**D2. RevenueCat purchase path**: `RevenueCatService.purchaseCollectionProduct` and `loadCollectionProduct`; the §4.4 fix
- Test: unit test with a fake `Purchases` wrapper; cancel and error mapping.

**D3. `lib/services/collection_purchase/collection_purchase_client.dart`** (status, intent, claim, reconcile), persisted unclaimed transactions, and reconcile at app start
- Test: client unit tests (backoff, 202, credit).

**D4. Gate switch** in `open_collection_game.dart`, feed, story and editorial; revive `CollectionPurchaseConfirm` in `collection_bindings.dart`
- Test: widget test of the mode routing.

**D5. Purchase popup (§7.1)**
- Test: widget tests per mode and Premium state.

**D6. Celebration (§7.3)**
- Test: widget test that content is visible at frame 0 and the action resumes.

**D7. Owned and price labels**
- Owned ids are read from `user_collection_ownership`.

### E. chessever_frontend_desktop (desktop, web and MAS; version bump on `main`)

**E1. Models and `offers=1`** (`collections_models.dart:33-54`, `gamebase_repository.dart`)
- Tests as in D1.

**E2. `DesktopBillingService.createCollectionCheckout`, status polling, and confirm; deep link `/collection-success` in `desktop_main.dart`**
- Test: deep-link routing test, and the host check.

**E3. Web return handling** (`Uri.base` params and the return-location storage)
- Test: follow the `desktop_website_sign_in_test.dart` pattern.

**E4. MAS: `MacAppStoreBilling.purchaseCollection` (`mac_` ids, intent/claim) and the `kIsWeb` → `isMacAppStore` branching**
- Test: branch-order test.

**E5. Dialog, celebration, unlock routing, locked fallback and labels (§7.2–7.4)**
- Test: widget tests, plus an `isCollectionLocked` test where paid with a null verdict stays locked.

**E6. `subscribe_state.dart:240-247` entitlement-key fix**

### F. chessever-admin-portal

**F1. The Today story builder skips paid collections** (`worker/today-stories.ts:112-124`)
- Test: a worker unit test.

---

## 11. Open product questions

1. Who sets prices in v1? The current default is superadmins only. Should publishers (authors) be able to propose a mode and tier for review?
2. What is the author revenue share and payout mechanism: an internal ledger with manual payouts, or Stripe Connect? Should affiliates earn on collection sales? The default is no.
3. Do buyers keep access when a collection is unpublished or archived? The default is yes. Is there a legal-takedown exception?
4. Should a locked paid collection offer author-chosen free sample games beyond the public card metadata?
5. Tax: `automatic_tax` is disabled today. Should Stripe Tax be enabled for one-time collection sales (EU and UK VAT on digital goods)?
6. Do we accept the App Review risk of shared consumable tiers for permanent unlocks (guideline 3.1.1), or move later to per-collection non-consumables created by script at publish time?