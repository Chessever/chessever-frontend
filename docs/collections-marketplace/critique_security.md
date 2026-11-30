# Security and entitlement review: collections marketplace design

**Verdict:** the overall shape is sound. The server is the authority, ownership is a ledger only the service role writes, clients send only enums, and every grant checks the provider. A client cannot unlock content by forging a header or by gating on its own side. But the design as written has three ways to get paid content without paying, a rollback hazard that leaks every paid book, and a handful of medium issues. Each one below comes with its fix.

## High

**H1. One store purchase can unlock two collections (transaction-id key).**
- The design matches the claimed transaction on RevenueCat's "`store_transaction_id` or `id`" (§4.1 step 5). Uniqueness is on `(provider, store_transaction_id)`, and the design never says where `provider` comes from. It can only come from the client's `platform` on the intent.
- **Attack A:** claim intent A with the store id. Then, within the 5-minute `purchase_date` window, claim intent B for another collection at the same tier with RevenueCat's own `id` for the same purchase. Two different strings get past the unique index, so two collections are granted.
- **Attack B:** claim with `platform=ios`, then again with `platform=android`. `col_2999` exists on both stores and the claim checks only `non_subscriptions[product_id]`. The provider differs, so the index does not catch it.
- **Fix:**
  - Always store the canonical values from the server-side RevenueCat entry: its `store_transaction_id`, and its `id` in a new `rc_transaction_id` column. Never store the string the client sent.
  - Make `store_transaction_id` unique on its own (no provider) and `rc_transaction_id` unique too.
  - Take `provider` from the entry's `store` field. Refuse when it does not match the intent's platform (`app_store`/`play_store`/`mac_app_store` only).
  - The webhook (`transaction_id`) and reconcile must store ids the same way.

**H2. A refund or dispute that lands before the grant leaves access granted forever.**
- **Mobile:** the CANCELLATION branch "matches on `transaction_id`". With no ledger row yet (claim never sent, the NON_RENEWING webhook dropped or late), it does nothing. A later claim or reconcile then inserts the row as `active`. Whether RevenueCat drops refunded items from `non_subscriptions` is not verified.
- **Stripe:**
  - A Checkout Session's `payment_status` stays `paid` after a refund.
  - The pull-grant in §5.5 (`GET collection-purchase?session_id=`) and a late `checkout.session.completed` will grant a refunded or disputed payment if `charge.refunded` or `dispute.created` was processed first and found no row.
  - If the grant is an upsert that sets `status='active'`, re-calling confirm also re-activates a refunded row.
- **Fix:**
  - A refund, dispute or cancel with no matching row inserts a tombstone row (`status='refunded'`/`'disputed'`) keyed by the transaction, so the unique index blocks any later grant.
  - Grants are `INSERT … ON CONFLICT DO NOTHING`. They never update an existing row back to `active`.
  - Before a Stripe grant, retrieve the PaymentIntent's `latest_charge` and refuse when `amount_refunded > 0` or `disputed`.

**H3. Sandbox grants in production give paid books away.**
- Anyone who can install a TestFlight or internal-track build, or is a Play license tester, can "buy" any tier for free. They get 7 days of access, and because the products are consumables they can re-buy every 7 days indefinitely. Sandbox credits can also be applied.
- There is precedent: production Premium already ignores sandbox. `entitlement/index.ts:51` and `revenuecat-sync/index.ts:20` carry `is_sandbox` but never filter on it. Paid books are author revenue, though, which raises the stakes.
- **Fix:**
  - Accept a sandbox claim only for user ids on an allowlist (App Review demo account, superadmins), e.g. env `COLLECTION_SANDBOX_USER_IDS`.
  - Otherwise record it as `revoked`/`sandbox_rejected`.
  - Never apply a sandbox credit to a live intent.
  - Take `is_sandbox` from the RevenueCat entry or event `environment`, never from the client.

**H4. Rolling gamebase back below 1.17 after the first paid row leaks every paid PGN.**
1.16 code fails open on unknown modes:
- `collections.service.ts:577` and `:1164` turn any non-free value into `premium`, so the existing gate (`collections.controller.ts:221`) admits Premium and rewarded callers.
- `collection-catalog.service.ts:52-58` (`catalogGames`) adds no access filter at all when `premium` is true. With `include=pgn`, every published book's PGN goes to any Premium or rewarded caller (rewarded through `previewEntitlement`, `collections.controller.ts:370`).
- `collection-game-videos.ts:24` is `(${entitled} OR access='free')`, and `collection-video-sources.ts:32` only skips `'premium'`.

The `offers=1` scheme protects old *clients*, not old *servers*. The deploy plan has no rollback rule.

**Fix:** either:
- make a paid book invisible to old code, e.g. a distinct `status` value such as `published_sold` that 1.16's `status='published'` filters treat as not published (fail closed, 404); or
- write a hard runbook rule ("no gamebase rollback below 1.17 once a paid row exists") plus a script that sets paid rows to `premium`+archived before any rollback.

## Medium

**M1. Free-trial users lock in the Premium price permanently.**
- `user_premium_view` sets `is_premium` for `status IN ('active','trialing')` and for `past_due` inside the grace window (live view definition). The design reads that view to pick the discount at intent or checkout time.
- So a free Premium trial can buy every `paid_discount` book at the Premium price, then cancel the trial. Ownership survives by design.
- **Fix:** the discount requires `status='active'` and not `trialing`, read from `subscriptions`; or make it an explicit product decision.

**M2. Race conditions in credits and intents.**
- "Applies a matching credit row" and "claim" must be single conditional statements:
  - `UPDATE … SET status='active', collection_id=… WHERE id=(SELECT … FOR UPDATE SKIP LOCKED) AND status='credit' RETURNING`
  - `UPDATE intents SET status='claimed' WHERE id=$1 AND user_id=$caller AND status='pending' AND expires_at>now()`
- Otherwise two devices calling `intent` at the same moment spend one credit on two different collections. The `one_active` index only stops a double grant of the *same* collection.
- The claim also has to check `intent.user_id = caller` explicitly; the design does not say so.

**M3. The reused RevenueCat client tries several keys.**
- `revenuecat-sync/index.ts:44-53` builds a list from `REVENUECAT_API_KEYS` plus `REVENUECAT_API_KEY`. `fetchRevenueCatSubscriber` (`:215-256`) returns the first 200.
- If any key belongs to another RevenueCat project (for example the retired test app's), its transactions would satisfy a production claim. I did not see the key values.
- **Fix:** the claim and reconcile use one pinned secret key for project `proj61b01fe1`, and check the entry's `store` and `is_sandbox` (see H1 and H3).

**M4. The webhook backstop can pick the wrong account.**
- `revenuecat-webhook/index.ts:200-201` sets `appUserId = affectedAccounts(event)[0]`, which mixes in `original_app_user_id`, `aliases` and `transferred_*` (`subscription-sync.ts:4-16`).
- The collection branch must use `event.app_user_id` only, require it to be the UUID of an existing non-anonymous `auth.users` row, and otherwise skip rather than create a credit.
- Also check `event.store` and `event.environment` (H3).

**M5. Superadmins of the retired test project read paid books for free.**
- `collections-access.ts:258` resolves the actor with `primary=false` for test-project tokens. The file header (lines 9-12) says test-project superadmins proof-read books, so they are `ENTITLED`.
- For `paid` and `paid_discount`, require `auth.projectFor(token)?.primary` before the superadmin or publisher bypass, or remove the test-project config.

**M6. `on delete restrict` breaks account deletion for every buyer.**
- Account deletion runs `DELETE FROM auth.users` (`chessever_frontend_desktop/supabase/migrations/20261029113000_account_deletion_cleanup.sql:306,338`). With `collection_purchases.user_id … on delete restrict`, that delete fails for any account that bought a book.
- **Fix:** make `user_id` nullable with `on delete set null` and keep a hashed id for refund and payout audit, or handle it in the deletion trigger.

## Low

- **L1. Stripe grant: defence in depth.**
  - Record each session id when `collection-purchase` creates it, and grant only sessions on that list.
  - Check that the line item's price `lookup_key` equals the metadata tier's product id.
  - Drop `no_payment_required`: with no discounts allowed it can only come from a misconfiguration. Require `amount_total > 0`.
  - Existing `stripe-checkout` cannot be used to inject `purchase_kind` into metadata (`stripe-checkout/index.ts:381-401`, fixed keys only). Note, though, that its `body.success_url` / `body.cancel_url` (`:202-209`) are client-controlled (a pre-existing open redirect). Do not copy that.
- **L2. Admin-only editing must be enforced in gamebase, not the console.**
  - With `COLLECTIONS_PAID_ENABLED=false`, the gamebase PATCH zod refine must reject paid modes. The design is ambiguous on this; hiding `offer:edit` in the UI is not enough.
  - Add `priceTier` and `premiumPriceTier` to the publisher forbidden list (`superadmin-collections.controller.ts:333-337`) and to `SUPERADMIN_FIELDS` (`:356`). Today the DB constraint would reject them with a 500 rather than a 403.
- **L3. Ownership cache invalidation does not reach other instances.**
  - `KeyValueCache` has only `get`/`set` (`supabase-auth.service.ts:136-139`). `createLayeredCache` keeps a memory layer per process (`:252`).
  - The `invalidate` route therefore needs a new `delete`. It should use the exact key (the ref is known; no `*` wildcard). It still cannot clear other instances' memory, so revocation can lag by up to the TTL.
  - Keep the ownership TTL short, or skip the memory layer for ownership.
- **L4. Constant-time secret checks.** The RevenueCat webhook compares its auth header with `!==` (`index.ts:171`). Use a constant-time compare there and for `X-Commerce-Key`.
- **L5. Narrow what clients can read.** Clients get SELECT on the base table, which exposes `raw` (RevenueCat or Stripe payloads), `author_ref` and paid amounts.
  - Use column-level grants, or move `raw` into a service-only table.
  - The explicit `revoke all` is necessary. Supabase's default grants give anon and authenticated INSERT/UPDATE/DELETE/TRUNCATE, as verified on `subscriptions` and `user_premium_view`.
- **L6. Refund-and-keep.** A buyer can copy games into Library / `user_saved_analyses` or a game tree (`lib/screens/library/game_tree/library_game_tree_targets.dart:125`) before refunding; revocation only stops gamebase reads. Either accept this as residual risk or limit saving and liking of paid games.
- **L7. Android refunds of one-time products are unverified.** I am not sure RevenueCat emits CANCELLATION for these. Rehearse it, and fall back to the Play Voided Purchases API if it does not.
- **L8. Desktop deep link.** `chessever://billing/collection-success?…&collection=` can be opened by any app. Celebrate and route only from the server's confirm answer, never from the `collection` parameter.

## Correctness notes

- **Catalog predicate (§3.3).** `(access='premium' AND :premium)` drops `NULL` access, which is the default Premium. That would lock Premium readers out of default books. Use `COALESCE(c.access,'premium')`.
- **"First-party" is not authentication.**
  - `gamebase-proxy` injects the server key for anyone holding the public anon key (`request_headers.ts:21-25`).
  - So `requireFirstParty` (`collections.controller.ts:327`) protects nothing for stories. The design's empty story list for paid books is therefore mandatory, not optional.
  - The Feed also reads story PGNs (`lib/screens/feed/widgets/feed_collection_page.dart:84-91`).
- **Wrong citation in §3.3 / F1.** `chessever-admin-portal/worker/today-stories.ts:112-124` is the news and `gamebaseRead` helpers; the collection slide is at `:150-176`. It already resolves `/api/collections/:slug` without `offers=1` (`:154`), so paid books will 404 there automatically.

## Design claims I verified as correct

- The video leak and the `catalogGames` leak described in §3.3.
- `x-rewarded-session` is forwarded both by `verdictFor` (`collections-access.ts:249-250`) and by the proxy (`request_headers.ts:31-35`), so §3.2's change is needed.
- The proxy allowlist (`allowed_routes.ts:105-148`) has no commerce route, and `/api/commerce` is not under the contributor `/api/collections` prefix (`api.ts:26-40`).
- The existing `stripe-webhook` ignores collection sessions apart from analytics (`:971`, `:1145-1163`; invoices with no subscription skip `:1189`). It checks signatures (`:1127-1140`).
- The RevenueCat webhook auth check is at `index.ts:163-179`.
- The client "any entitlement" checks are where §4.4 says (`lib/widgets/paywall/premium_paywall_sheet.dart:168-169`; desktop `lib/revenue_cat_service/subscribe_state.dart:240-247`).
- The proposed RLS mirrors the live `subscriptions` policy.

`userFromBearer` exists only in `chessever_frontend_desktop_oss/supabase/functions/_shared/stripe.ts:99-106` and does not check `is_anonymous`. Port it into chessever-frontend's `_shared` and add that check.