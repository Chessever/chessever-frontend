# Review: Collections Marketplace design, cross-repo integration and rollout

I did not edit anything. Line numbers come from the current checkouts: the gamebase worktree `feat/collection-author-channels` at 1.16.0, the console worktree at 0.47.0, mobile on `stable`, desktop on `main`, and the remote-less `desktop_oss`. I also ran read-only SQL against production `oelbsuggrzyqwzmvidju`.

## A. Defects that break the rollout or correctness

**1. `collection_purchases.user_id ... on delete restrict` blocks account deletion.**
- In production every billing table cascades or sets null: `subscriptions`, `user_stripe_customers` and `user_saved_analyses` cascade, `affiliate_conversions` sets null.
- With `restrict`, deleting an auth user who owns one purchase fails. Apple 5.1.1(v) requires that deletion works. The deletion flow is in `chessever_frontend_desktop/supabase/functions/account-data-cleanup/handler.ts` and `delete-account/index.ts`.
- **Fix:** make `user_id` nullable with `on delete set null` and keep the row for author payouts. Add both tables to the deletion inventory (`ACCOUNT_DELETION.md`, referenced at `account-data-cleanup/handler.ts:1`).

**2. Several mobile gates are missing from §7.1 / D4.**
- The JSON `access` stays `"premium"` for paid books, so `Collection.isPremium` (`collections_models.dart:297`) is true for them. Every gate below that the design does not switch will show the rewarded/Premium popup for a paid book. The server then refuses the rewarded session, so the reader loops.
- Gates the design does not list:
  - `lib/screens/collections/open_collection_game.dart:37`: `ensureCollectionPreviewPlayerAccess`, used for player-name taps on a preview.
  - `lib/screens/library/game_tree/library_game_tree_targets.dart:125`: `detail.isPremium && detail.contentLocked != false` before `fetchPlayableGames`.
  - `lib/screens/stories/story_models.dart:381-382`: `storyMovesReadable`.
  - `lib/screens/stories/story_viewer.dart:138-143`: `ensureStoryCollectionAccess`. Feed also calls it, at `feed_collection_page.dart:185`.
  - `lib/screens/collections/collection_bindings.dart:63-80`: `unlockCollection`, which is hard-wired to the Premium unlock provider.
- **Fix:** add a single `collectionGateFor(Collection)` helper that switches on `offer.mode`. Route every site above through it, and add a test that fails if a new `isPremium` gate appears without it.

**3. Desktop/web gates are missing from E5, and `isCollectionLocked` breaks catalog rows.**
- `lib/desktop/services/editorial/editorial_links.dart:157-166` opens the Premium request for any `isPremium` book.
- `isCollectionLocked` (`collections_reader.dart:505-514`) works without a verdict on catalog rows (`collection_catalog_row.dart:811`, `collections_pane.dart:1057`). The design says list routes stay user-agnostic and paid modes rely "only on contentLocked". That leaves the catalog row for an owned paid book either locked or with no way to decide.
- **Fix:** pass the owned-ids set (read from `user_collection_ownership`) into `isCollectionLocked`, and switch `editorial_links.dart` on the mode.

**4. Rolling gamebase back after any paid row exists gives paid books to Premium and rewarded users.**
- Before 1.17, `findPublished` and `toSummary` collapse every value that is not `free` to `"premium"` (`collections.service.ts:577,1164`).
- `catalogGames` filters only on `c.access = 'free'` (`collection-catalog.service.ts:52`).
- Videos check `coalesce(c.access,'premium') = 'free'` (`collection-game-videos.ts:24`).
- The widened constraint survives a code rollback. So a rolled-back server serves paid PGNs and videos to Premium and rewarded callers, and to old builds without `offers=1`.
- **Fix:** add a rollback runbook to §8. Before reverting gamebase below 1.17, set `status='draft'` on paid rows (or move them back to `premium`), or have the revert script refuse while paid rows exist.

**5. The 60 s ownership cache cannot really be invalidated.**
- `KeyValueCache` has only `get` and `set` (`supabase-auth.service.ts:133-136`). The cache layers a per-process memory map over Redis (`:255-300`).
- So `POST /api/commerce/ownership/invalidate` cannot delete keys, a wildcard `auth:owned:v1:*:<uid>` is impossible, and other replicas' memory copies stay stale.
- Premium already caches "no" for only 5 s (`PREMIUM_FALSE_SECONDS`, `:150`).
- **Fix:** cache a non-empty owned set for 60 s and an empty or not-containing set for at most 5 s. If invalidation is kept, add `del` to `KeyValueCache`, use the exact key `auth:owned:v1:<prodRef>:<uid>`, and accept that it only clears Redis and the receiving process. Otherwise drop the route and rely on `no-cache` reads (`wantsFresh`, `collections-access.ts:117-128`).

**6. The new edge functions depend on helpers that do not exist in `chessever-frontend/supabase/functions/_shared`.** That folder has only `fide_photo_guard.ts`, `payment-analytics.ts` and `rewarded_ad_units.ts`.
- `userFromBearer`, `stripeClient`, `corsHeaders` and `jsonResponse` live in `chessever_frontend_desktop_oss/supabase/functions/_shared/stripe.ts:58-110,524-550`. That repo has no remote.
- `fetchRevenueCatSubscriber` is at `revenuecat-sync/index.ts:216-259`, not `:225-260`. `revenueCatApiKeys` reads `REVENUECAT_API_KEYS` or `REVENUECAT_API_KEY` (`entitlement/index.ts:17-18`).
- The Stripe key secret is `STRIPE_SECRET_KEY` (`_shared/stripe.ts:191`), not `STRIPE_KEY`. The Python script accepts both.
- app.chessever.com calls `collection-purchase` from the browser, so it needs CORS and an OPTIONS preflight. The design never mentions this.
- **Fix:** add A2 items that port `userFromBearer`, `stripeClient` (keep its pinned `apiVersion`), `corsHeaders` with an app.chessever.com origin allowlist, and the RevenueCat subscriber client into `chessever-frontend/_shared`, each with a test.

**7. Gamebase rejects any request without `X-API-Key` (`api.ts`, the middleware after line 75).**
- The commerce routes need the first-party `GAMEBASE_API_KEY` in addition to `X-Commerce-Key`. §3.7 omits it.
- `GAMEBASE_API_BASE` "already exists" is unverified. `gamebase-proxy/handler.ts:104-105` falls back to `https://service.chessever.com`, so the secret may never have been set.
- **Fix:** send both keys. Use the same fallback, or set `GAMEBASE_API_BASE` explicitly in §9.5.

**8. Production sales are impossible until review submissions are made explicitly.**
- First IAPs go live only with an app version approved in review. Step 6 of §8.1 ships mobile with `store: testing` only. AGENTS.md says a review submission is never the default and needs `store: review` with `--release-type MANUAL`, plus Play Managed publishing checked.
- MAS reviews always go through the MAS workflow with `releaseType=MANUAL` (desktop AGENTS.md around line 352).
- **Fix:** add a step between 6 and 7: an explicit `store: review` run for iOS, Android and MAS, wait for approval, release manually, and only then add each platform to `COLLECTION_SALES_PLATFORMS`.

**9. The sandbox expiry conflicts with `collection_purchases_one_active`.**
- An expired sandbox grant keeps `status='active'`. The view treats it as not owned, but the partial unique index `(user_id, collection_id) where status='active'` still blocks a re-buy. The claim insert fails, or the purchase turns into a stray credit. App Review and TestFlight testers hit this after 7 days.
- **Fix:** run a cron (or an update at claim time) that sets expired sandbox rows to `revoked`, or add `and not is_sandbox` to the index and dedupe sandbox rows separately. Cover it in `supabase/tests/collection_purchases.sql`.

**10. Desktop return URLs are hard-coded to `chessever://`.**
- The desktop listener matches `DesktopBuildIdentity.current.urlScheme`, which is `chessever-development` for non-release builds (`desktop_build_identity.dart:21`, `desktop_main.dart:460`). Stripe can never return to a dev build, so desktop rehearsal on dev builds fails.
- Today `stripe-checkout` accepts a client `success_url` (`stripe-checkout/index.ts:42-53,202-207`).
- **Fix:** add a `return_to` enum value `desktop-dev`, mapped server-side to `chessever-development://`.

## B. Missing call sites and surfaces in the work breakdown

**11. Gamebase video route.** `collections.router.ts:74-82` (`POST /game-videos`) calls `previewEntitlement(c)` and passes a single `verdict.entitled === true` into `gameAnalysisVideos`. That call site has to change too: pass the premium value and the owned set separately, and do not let a rewarded session count for paid modes. B5 names only the service files.

**12. Console reads collapsed values.**
- The console's `accessOf` reads summary `access` (`web-author-channels/src/lib/superadmin-collections.ts:710-713`). §3.3 keeps `toSummary.access` collapsed, so §6.1 must read the new `mode`.
- `toSummary.accessOverride` (`collections.service.ts:585-587`) also maps any value other than `free`/`premium` to `null`. Widen it, or the console sees a paid book as having no override.

**13. chessever.com pieces beyond the share fetch.**
- `src/lib/collection-share-model.ts:149` sets `premium: row.access === "premium"`, so a paid share page would advertise "Premium" (`offers=1` alone does not fix it).
- `src/lib/collection-sitemap.ts:25` lists `/api/collections` without `offers=1`, so paid books drop out of the sitemap. That works against a marketplace.
- **Fix:** add both to C3, with tests next to `test/collection-share.test.ts`.

**14. Feed Worker.**
- Feed items are built from feed Worker JSON (`board_feed_client.dart:93` → `FeedCollection.fromJson` → `Collection.fromJson`). The Worker is `BOARD_FEED_URL`, `https://feed.chessever.com`. I could not find its source repo locally.
- Without `offer` in those rows, a paid book in Feed reads as Premium, and old builds get Feed cards for books that answer 404.
- **Fix:** add a work item: the Worker excludes paid rows or forwards `offer`, based on a client capability.

**15. Pushes reach old builds.**
- Gamebase 1.16.0 queues `collection_author_published` on first publish. There are also collection pushes (`onesignal-dispatch/collection_copy.ts`, `collection_subscribers.ts`).
- Old builds receiving a push for a paid book open a 404.
- **Fix:** gate these pushes for paid modes on a minimum build (the dispatcher already does build gating for smart events), or accept and document it.

**16. Turning an existing Premium book into paid strands old clients.**
- My Space pins, Library game-tree sources and Likes on old builds start answering 404.
- Premium subscribers who were reading the book lose it. The "owned in every mode" rule does not cover them.
- **Fix:** either forbid the change on published books in v1 (console validation plus gamebase 422), or document it with a confirm step. My Space AGENTS rules say removal preserves the source, so a dead pinned card is a regression.

**17. Reconcile at every app start calls RevenueCat for every user.** `GET /v1/subscribers` once per user per launch puts rate-limit and latency risk on the whole install base.
- **Fix:** run reconcile only when local `CustomerInfo.nonSubscriptionTransactions` contains a `col_` id with no local claim receipt, or when a persisted unclaimed `(intent, txn)` exists.

**18. Client analytics are undefined.**
- The server records revenue through `payment-analytics` (revenuecat-webhook `finally` at `:628-629`; stripe-webhook `:1153-1163`).
- The mobile client also fires AppsFlyer revenue for subscriptions (`subscribe_state.dart:775-785`).
- **Fix:** state that the client sends only an Amplitude event such as `Collection Purchased` (product, tier, price_kind, slug) and no AppsFlyer revenue event, or revenue is counted twice. Add funnel events too (popup shown, buy, credit used, restore).
- The revenuecat-webhook branch must set `analyticsEvent` before it returns. Recording happens in `finally` (`:629`), and the existing assignment is at `:258`, after the planned branch point (`syncSubscriptionEvent` is at `:238`, not `:233`).

**19. `check_edge_function_auth.sh` will not cover `collection-purchase`.**
- The script reads `desktop_oss/supabase/config.toml` (line 28), not the `chessever-frontend` config.
- Only names in `CRITICAL` (lines 34-40) are enforced regardless of repo, and editing it means changing an unversioned, dirty, remote-less tree. §5.1 also says `desktop_oss` "stays untouched", which contradicts A6.
- **Fix:** add both slugs to `CRITICAL`, and note that this edit is unversioned. Or move the check into `chessever-frontend/scripts/`.

**20. The flag list is inconsistent.** §8.3 defines `COLLECTION_SALES_ENABLED`, but step 7 of §8.1 never turns it on.

**21. app.chessever.com.**
- The open question in §5.5 can be closed: the browser has `/collections/<slug>` (`docs/web_build_feature_parity.md:176`).
- Still to verify: that `WebUrlSync` keeps `?purchase=&session_id=` until the handler reads them.
- Desktop AGENTS lines 326-336 require a separate `scripts/build_web.sh` + `deploy_web.sh` run from the same revision, then a `/version.json` check. A push to `main` does not ship web; step 6 must list it.
- Desktop AGENTS line 142 lists `if (kIsWeb)` feature branches as an anti-pattern. E3/E4 should use a browser adapter, not a feature branch.

**22. Branch and version prerequisites.**
- Gamebase 1.16.0 exists only on `feat/collection-author-channels`. Local `origin/main` is 1.15.2.
- The web repo's `main` is already 0.47.0, the same version as PR #1000.
- **Fix:** step 0 is to merge gamebase 1.16.0 (dispatcher first, per AGENTS.md) and PR #1000, then version 1.17.0 and 0.48.0. The design should not assume the 1.16.0 code is live.

**23. Stripe rehearsal (step 8) needs a real charge.** Production functions use the live `STRIPE_SECRET_KEY`, and the design rejects `livemode=false`. A sandbox Stripe test is impossible in production, so the runbook should say: real card, then refund.

**24. Small citation errors.**
- `desktop_main.dart` is `lib/desktop/desktop_main.dart`.
- The checkout host check is at `desktop_billing_service.dart:360`, not `:338-344`.
- The MAS throw is not at `:139-141`; that is the `createCheckoutSession` signature. Routing is `_usesAppStore` at `:61`.
- `update_stripe_prices.py` lives in `desktop_oss/scripts/`, not in `chessever-frontend`.

## C. Checked and correct
- **Mobile files:**
  - `revenue_cat_service.dart`: `_forCurrentAccount` at :91, `offerings.current` at :337, `_runPurchase` at :517.
  - `premium_paywall_sheet.dart:168-169` and desktop `subscribe_state.dart:240-247` really do treat any active entitlement as Premium.
  - The dormant confirm machine in `collection_bindings.dart` has no outside caller.
- **Billing functions:**
  - `revenuecat-sync` and `entitlement` key Premium on `"Chessever Subscription"` only (`_shared/revenuecat-entitlement.ts`), and nothing reads `non_subscriptions`. Consumables cannot grant Premium through them.
  - `stripe-webhook` grants lifetime only when `metadata.interval==='lifetime'` (:971). Its `invoice.paid` path needs a subscription id (:1186), so `invoice_creation` on collection sessions creates no affiliate row.
- **Gamebase:**
  - Constraint at `sql/collections-bindings.sql:31-37`.
  - Controller lines `:42`, `:221`, `:281`, `:286`, `:325` and `:504`.
  - `SUPERADMIN_FIELDS` at `:356`; publisher create forced to Premium at `:336-341`.
  - `gamebase-proxy` copies query params through (`handler.ts:109-111`).
- **Supabase:** `user_premium_view` is `security_invoker`, reads `subscriptions` only, and has no rewarded component.