# Collections: authors, Premium and paid books

The binding contract is `docs/collections-marketplace/CONTRACT.md`. Gamebase,
desktop, chessever.com and the console implement the same names, shapes
and codes.

## Access

- Every collection is Premium unless the server stores it free
  (`CollectionAccess.parse`). Access modes: `premium` (default), `free`,
  `paid`, `paid_discount`, `premium_or_paid`.
- Prices come only from the 40-tier ladder (`col_0999` to `col_39999`,
  `_shared/collection_price_ladder.ts`, one table test in each of the three
  copies).
- `premium_or_paid` (CONTRACT §11.1): sold at `priceTier` to free readers; a
  Premium member (`user_premium_view.is_premium`, trials included) reads it
  free, and `intent`/`checkout` answer 409 `premium_included`.
- The Premium discount applies only to `subscriptions.status = 'active'` with
  a current period; trials and `past_due` pay full price. Rewarded ads never
  open a paid mode.

## Ownership ledger

- `public.collection_purchases` is the one ledger. Only the service role
  writes. Clients and gamebase read the caller's own rows through
  `user_collection_ownership`; column grants keep money, author and `raw` out
  of client reach. Account deletion nulls `user_id` and keeps the row for
  payouts.
- Writes go through the SQL functions, never ad-hoc inserts:
  `collection_record_purchase`, `collection_open_intent`,
  `collection_store_reversal`, `collection_stripe_reversal`. A refund with no
  row leaves a tombstone that refuses the later grant. Only a won dispute
  moves a row back to `active`.
- Attribution (§11.5): `collection_record_purchase` writes `referral_code`
  from the buyer's `affiliate_referrals` row (sandbox only with sandbox).
  Clients never read it; partners use `affiliate_collection_stats`. Gamebase
  asks `my_publisher_eligibility` (an active affiliates row matched by
  confirmed account email) before treating an affiliate as a publisher.

## Purchase paths

- Phone (`collection-purchase`: status, intent, claim, reconcile): the store
  transaction must be in RevenueCat's `non_subscriptions` for the intent's
  product. The ledger stores RevenueCat ids, never the client's string. A
  second purchase of an owned book, or one not tied to exactly one open
  intent, becomes a `credit` spent on the next intent at that price.
- Desktop and chessever.com use Stripe (`checkout`, `confirm`,
  `collection-stripe-webhook` with `STRIPE_COLLECTION_WEBHOOK_SECRET`). Return
  URLs are built on the server, a session is granted only if
  `collection-purchase` created it, test-mode events are refused, and a double
  payment becomes `duplicate` plus a refund keyed `refund:<payment_intent>`.
  `_shared/cors.ts` allows exactly `https://chessever.com`, any
  `https://*.chessever.com` and localhost. The `web` return URL is still on the
  retired `app.chessever.com`, whose 301 to chessever.com keeps the path and
  query; that redirect must stay, or buyers do not come back to a confirmed
  purchase.
- Mac App Store (§9): RevenueCat, channel `mac_app_store`, ids `mac_col_*`.
  Off until `mac_app_store` is in both sales lists. Mac credits spend only on
  Mac intents.
- `revenuecat-webhook` routes ladder products to `collection-purchases.ts`
  before the subscription sync, with no affiliate commission.

## In the app

- Every gamebase collections read sends `offers=app_store|play_store`
  (`collection_sales_channel.dart`). A gamebase older than 1.17.0 answers 400;
  the read retries once without it and drops `offers` for the session.
- Every way into a collection's games goes through `collectionGateFor` /
  `requestCollectionAccess` (`collection_gate.dart`). `purchase_required`
  opens the buy popup even on a row with no `offer`.
- Buy with `RevenueCatService.purchaseCollectionProduct`, never `_runPurchase`.
  The unclaimed (intent, transaction) pair stays in SharedPreferences until
  claimed.
- Never unlock on the client. Revenue is counted on the server; send Amplitude
  events only, no AppsFlyer revenue.

## Switches and sandbox

- `COLLECTION_SALES_CHANNELS` (comma list of `app_store`, `play_store`,
  `stripe`, `mac_app_store`) on the edge functions, beside gamebase's own
  list. Empty means nothing is sold.
- Sandbox purchases count only for `COLLECTION_SANDBOX_USER_IDS` and expire
  after 7 days. `COLLECTION_STORE_SANDBOX_OPEN=true` lets any account's store
  sandbox purchase count while App Review tests (the reviewer uses their own
  account); unset it once Apple approves. Stripe test grants and promotion
  codes stay on the allowlist either way.

## Products, tests, deploy

- Store and Stripe products come from `scripts/billing/` (dry run by default;
  `--apply` creates only what is missing). Run them only with the owner. For
  Mac: `create_asc_collection_iaps.py` / `create_revenuecat_collection_products.py`
  with `--app mas`.
- Tests: `deno test --allow-env --allow-read` on `supabase/functions/collection-*`,
  `_shared/` and `revenuecat-webhook/`; `supabase/tests/collection_purchases.sql`
  and `collection_purchase_attribution.sql` in a scratch Postgres only;
  `python3 -m unittest test_collection_billing` in `scripts/billing`.
- Ship server first: migration, then gamebase, then edge functions with
  `--no-verify-jwt`, then clients, because an older server rejects parameters
  and routes a new client uses. Do not unset gamebase's
  `COLLECTION_SALES_CHANNELS` (paid books disappear from every list and stop
  opening) or `COLLECTIONS_PAID_ENABLED` (no paid mode can be set). Before
  rolling gamebase back below 1.17.0, run
  `npm run db:collection-offers-rollback`.

## Collection authors

- An author star is a `user_favorite_events` row keyed
  `collection_author:<catalog author id>` (`account:`/`credit:` id; legacy
  name credits have none). `isNonEventFavoriteId` keeps it out of tournament
  paths. The list star and the About page's Subscribe share
  `toggleCollectionAuthorStar`.
- Gamebase queues `collection_author_published` on a collection's first
  publish (one per collection, ever); `onesignal-dispatch` sends it
  (`collection_author_copy.ts`) behind the same `favorite_event_alerts` switch
  the collection push uses. Deploy
  the dispatcher before gamebase, because an older dispatcher sends an unknown
  type down the round path.
- Author channels (`AuthorChannel`): YouTube, Twitch, X, Instagram, TikTok,
  Lichess, Chess.com, website; https only, each on its own site. Same rule in
  gamebase and the console. Brand marks are Simple Icons SVGs in
  `assets/svgs/brand_*.svg`, because `font_awesome_flutter` does not compile
  on this Flutter beta.
