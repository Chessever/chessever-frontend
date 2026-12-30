# Edge functions, pushes and server-side jobs

Production project ref: `oelbsuggrzyqwzmvidju`.

## verify_jwt is always false

Every ChessEver edge function ships with `verify_jwt = false`. Each function
authenticates its own callers, and the gateway check only makes it
unreachable, silently:

- Stripe, RevenueCat, GitHub and our stream pipeline sign requests their own
  way (HMAC or a shared secret). With the gateway check on, Supabase answers
  `401 UNAUTHORIZED_NO_AUTH_HEADER` before the function runs, so nothing is
  logged and the provider retries forever.
- The project uses ES256 signing keys, and the Functions gateway rejects the
  legacy anon key (`401 UNAUTHORIZED_LEGACY_JWT`), so functions called before
  sign-in break for every new user.

This holds for every function in the project, whichever repo owns it. Not every
owner pins it in `supabase/config.toml` (`fetch-fide-photo` has no pin), so
always pass the flag.

### Deploy

```bash
supabase functions deploy <slug> --project-ref oelbsuggrzyqwzmvidju --no-verify-jwt
```

`supabase/config.toml` pins `verify_jwt = false` per function; keep those
blocks and add one for every new function. Pass the flag anyway: the Supabase
MCP `deploy_edge_function` tool, the dashboard and the Management API ignore
config.toml and default to `true` (the MCP tool's description even says to
enable it).

After any deploy, by any route, confirm the slug you deployed:
`supabase functions list --project-ref oelbsuggrzyqwzmvidju -o json` must show
`verify_jwt` false for it.
`../chessever_frontend_desktop_oss/scripts/check_edge_function_auth.sh` also
probes the Stripe, RevenueCat, dispatcher, GitHub and gift endpoints, but it
does not check most functions in this repo, so exit 0 alone is not proof.

Read the response body, not the status: a healthy `revenuecat-webhook`
answers 401 from its own auth. Only the gateway says
`UNAUTHORIZED_NO_AUTH_HEADER`.

### Ownership

Before deploying a function that exists in more than one repo:

```bash
../chessever_frontend_desktop_oss/scripts/which_repo_owns_function.sh <slug>
```

Deploying a stale copy rolls production back. `onesignal-dispatch`,
`fetch-fide-photo-webp` and `revenuecat-webhook` have stale copies elsewhere;
this repo's are the source. Run the script when a slug is not covered here:

- This repo: the slugs in `supabase/functions/`, except `partner-news-sync`
  (README only).
- `chessever_frontend_desktop`: gamebase-proxy, delete-account,
  account-data-cleanup, apple-*, creator-youtube-avatars, rewarded-web.
- `chessever_frontend_desktop_oss`: the only source of the Stripe subscription,
  entitlement, payment-analytics and revenuecat-sync functions.
- `chessever-admin-portal`: push-token-sync, admin-push-provider,
  streamer-catalog.
- `chessever_web_frontend`: create-news, create-auxnews, partner-news-sync,
  news-websub. Do not add or deploy a mobile copy; their historical SQL
  migrations and DB tests stay here unchanged.

## Stars ask before they notify

A new star on an event, smart event, collection, player or Prep profile asks
"Get notifications for this ...?" (Notify me / Just star,
`lib/widgets/star_notifications.dart`). Dismissing is Just star.

- The choice is written with the first insert: `metadata.starAlertsOptIn` on
  `user_favorite_events` / `user_favorite_players`; collections use
  `metadata.notificationsEnabled`.
- Only an explicit `false` is quiet. Stars from older builds, and event or
  player stars from desktop and chessever.com, carry no choice and still
  notify; a smart event starred there is written as `false`, because those apps
  cannot ask the question. Every server read of stars for pushes
  filters `metadata->'starAlertsOptIn' IS DISTINCT FROM 'false'`
  (`match_notification_favorite_players`, `smart_event_stories_since`,
  `queue_smart_event_digests`, `onesignal-dispatch` REST lookups). A new push
  path that reads stars must apply the same filter.
- An event star turns on `favorite_event_alerts` only through Notify me
  (`activateEventStarNotifications`).
- The account's first "Notify me" for an event also asks what starred events
  send (`askStarredEventAlerts`), once: an answer or a dismissal fills
  `se_start`. Not for the World Rapid & Blitz, nor after "Star and remind me".
- A star's bell changes in the event card's hold menu, the event page's
  three-dot menu (which also mutes the event for favorite players), the
  author's About page and the Smart Event's menu. `starRings` says whether it
  is on, `turnOnEventStarAlerts` lifts whatever holds an event's back.
- "Star and remind me" (an event's Games tab before it starts,
  `event_star_reminder.dart`) is Notify me without the dialog. The row it
  leaves says what still holds the alerts back: the phone, the star, a mute,
  or a time control that is off.

## Each favorite and each star chooses for itself

Settings > Notifications writes a player's own choice into
`metadata.alerts` on its favorites row (`lib/utils/favorite_alerts.dart`): for a
player classical, rapid, blitz, result, news, every_game and reminder (0, 5, 10
or 30 minutes); for an event start, result and reminder. No `alerts`, or null,
follows the account's columns; "Use for all players" writes those (`fp_*`,
`favorite_player_news_alerts`) and clears the rows. The bell is still
`starAlertsOptIn`.

Starred events have one set of choices for all of them: `se_start`,
`se_result`, `se_reminder_minutes` (null: start and result, and the older
heads-up reminder). Changing it clears every event's own `alerts`, which the
app now writes only when one event is turned on while the account's choices
send nothing for it. All off is kept there too, because
`favorite_event_alerts` also silences collections, authors and Smart Events.
The columns come with `20261229170000_starred_event_defaults.sql`; until then
the app only offers `favorite_event_alerts`. `kBellOnlyEvents`
(`admin_portal.day_alert_events`) never follow any of this.

- Only the database decides: `favorite_alert_wanted` and
  `starred_event_alert_wanted` (chessever-admin-portal,
  `20261227120000_notification_choices.sql`). The dispatcher asks through
  `match_alert_favorites` and `match_alert_stars`. When they fail the row is
  tried again; only a database without them is asked the old way, by the
  account's columns, and an every-game row never is. A new push path about a
  favorite or a star must ask them too.
- `patchFavoriteMetadata` is the only way the app changes a favorite's
  `metadata`: it merges into the account's row, so a phone with an older list
  cannot undo another device's choice.
- Rapid and blitz send one start and one score a day. A single game's row
  passes only with `payload.every_game_only`, and only to Every game.
- Order for a release: both portal migrations (`..._notification_choices.sql`,
  `..._email_topics.sql`), this function, then the app.

## Starred smart event pushes

At most two pushes per local day per reader, never while they sleep, at least
four hours apart, one smart event per push. Queue: `queue_smart_event_digests`
(cron `0 */4 * * *`); copy: `supabase/functions/onesignal-dispatch/smart_event_copy.ts`.

- 12:00-18:59 local (`smart_event_live`): the strongest live board, with
  titles and the move.
- 19:00-22:59 local (`smart_event_digest`): the day's story. An upset (winner
  150-450 below, both 1600+; wider gaps are usually bad relay ratings)
  outranks a decisive strongest game, which outranks a count title.
- Both push `type: smart_event_games`, which builds since 37.0.4 route to the
  smart event's Games tab (the queue gates on build). The queue also refuses a
  push within 3h50m of the last.
- Deploy `onesignal-dispatch` before a migration that adds a type, because an
  older dispatcher does not know it. Rehearse queue changes in
  `begin; ... rollback;` and read the queued payloads.

## Notifications in match-play knockout rounds

Gate: `supabase/functions/onesignal-dispatch/match_play.ts` (tests in
`match_play_test.ts`). A match-play round is a player-knockout round where one
unordered pair (FIDE ids, else names without titles; "TBD" and "Winner of ..."
never pair) has 2+ games. Other rounds behave as before.

- Knockout as the app decides it: never a team event (`resolveIsTeamEvent`
  precedence), never Swiss/round-robin/league; then a knockout/elimination
  format, or an elimination stage in the round or tour name.
- `round_started` announces only boards with a move that are not finished.
  Each later board gets its own `game_started` at its first move. A 0-move
  board is never announced as live.
- `round_heads_up` names every favorite when the round holds one match. With
  several, it names only matches `tours.info.matchSchedule` lists at this
  start; nobody when shells were published 2+ days ahead.
- Known limit: a stage published with only game 1 of each match is not match
  play until a game 2 appears (pinned in `match_play_test.ts`).

## Games liked or saved while live finish on the server

A like or save copies the game into `user_saved_analyses.chess_game` with
`Result "*"` if still live. No client updates it afterwards; the edge function
`finish-live-saved-games` (pg_cron every two minutes while there is work) adds
later moves and the result once `games.status` has one.

- Do not add client-side finishing in any repo. Every app reads the server
  row, so old builds benefit too.
- The reader's work is kept: moves, variations, marks and comments stay, and
  the game's moves are added after them. A saved line that left the game
  becomes a variation. Saved moves give way only when all carry the relay's
  clock, nothing of the reader's is in the row and it links by
  `source_game_id` (desktop puts a reader's own moves on the main line, with
  no clock). Rows with `variation_comments` or `move_nags` only gain moves at
  the end. A row a client writes back with `Result "*"` is finished again on
  the next run. A row sharing no move with the game is left alone.
- Shared moves take the broadcast's evals, codes and command comments (never
  over the reader's), and `[ChessEverReport]` is copied.
- Moves match by FEN, never by `u` or `t` (navigator and parsed PGN store them
  differently). Placed moves are renumbered (`t`, `n`) like the line they join.
- Each changed row's prior `chess_game` is in
  `user_saved_analysis_live_finishes` with a hash of the job's write; a row
  still equal to that write is refinished when its game changes. After
  changing merge rules, run body `{"reprocess":true,"limit":100}`, with
  `"dryRun":true` first.
- Rows link by `source_game_id` or `chess_game.id`, because desktop board
  saves leave `source_game_id` empty (`local_`, `imported_`, `desktop-` ids
  never link). Max 100 rows per call (more runs out of CPU).
  Draws appear as `1/2-1/2` and `½-½`.
- The trigger `usa_set_filter_columns` stores the tournament as `md.Event` when
  Event is a pairing label ("Round 4: A - B") and the headers name one, so
  `finish_live_saved_game` normalizes its input before hashing. The label rule
  has copies here (`library_game_event.dart`), in desktop and in the Gamebase.

## Gift subscriptions (chessever.com/gift)

A year of Premium bought for someone else. This repo owns the `gift` function
(self-contained, no `_shared` Stripe helper) and its migrations.

- Price is the buyer's tier annual price (`web_tier{n}_annual`), one-off
  Checkout. No promotion-code box, because Checkout's box accepts any active
  code, 100% ones included. The first active code in `GIFT_PROMOTION_CODES`
  (default `CYBER,NEWYEAR`) applies automatically.
- Own Stripe endpoint (`/gift/webhook`, `GIFT_STRIPE_WEBHOOK_SECRET`);
  `stripe-webhook` ignores gift sessions. `gift_fulfil()` is locked and
  idempotent; `/gift/status` also fulfils when the webhook is late.
- Emails go through the admin portal's SES queue (`gift_queue_email`). Never
  add a Supabase Auth email here: the project mailer sends 2 emails an hour.
