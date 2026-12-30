# Rewarded Premium access

## Ad diagnostics (36.2.1+3583)

Clarity's custom user ID is the Supabase account UUID for both guest and signed-in
accounts. Account changes start a fresh recording session; signed-out sessions
use `signed-out`. Clarity's generated User ID remains separate. Existing
recordings cannot be linked retroactively.

The `Rewarded Ad` Amplitude event records stage outcomes, timing, error codes,
and reward status. These events do not forward to AppsFlyer. Detailed failures
appear as `Rewarded ad failed: <stage>` warnings in Sentry, with `rewarded_stage`
and a `rewarded_ad` context containing the account UUID, flow ID, backend attempt
ID when available, recording URL when available, ad unit, and SDK error details
(domain, code, message, response ID and mediation response information). Session
capability tokens and request bodies are excluded. Clarity also receives custom
events named `rewarded_<stage>_<status>`.

Automatic consent refresh, SDK initialization, backend requests, and SSV option
setup time out after 30 seconds per step. Ad loading has a 45-second deadline
including the platform invocation. Late load callbacks cannot show an abandoned
ad. Human consent prompts and watching an ad have no deadline. Cached valid
consent remains usable when a refresh or form fails. Reward confirmation retries
keep their original attempt and do not require another ad.

Device check after release: as a guest, complete an ad and confirm Premium opens.
Find the recording using the custom account ID. Retry with network unavailable
and check the Sentry failure stage and SDK reason. Restore connectivity and retry.
For a delayed reward, Retry confirmation must not show another ad. Switch
accounts and verify the next recording uses the new account UUID.

Production Android/iOS only. ChessEver Test never requests ads or accepts
rewarded access. Rewarded access is enabled by default in production release builds. Debug and
profile builds require an explicit opt-in.

## Rewarded-interstitial fallback (36.2.1+3583)

When the primary rewarded ad fails to load or times out, the app offers one
rewarded-interstitial alternative. A brief intro explains the ten-minute reward
and offers Watch ad / Skip. Skip or dismissal never grants access. Known SDK
network errors, consent/setup failures, full-screen show failures, and early ad
closure do not trigger this fallback. Both formats still require Google's
signed SSV callback before granting Premium.

The fallback prepares a new backend attempt with the interstitial's own ad unit.
Its reward is confirmed using that new attempt. If SSV is delayed, Retry
confirmation keeps this attempt and never shows another ad. Failed fallback
loads have their own `interstitial_load` diagnostic stage and do not recurse.

Before release, configure both new AdMob units as **Rewarded interstitial**, with
"10 minutes of Premium" and the SSV URL below. Deploy both reward Edge Functions
with the shared four-unit allowlist. If production has `REWARDED_AD_UNIT_IDS`
set, update that override to include all four units before shipping the client.
No migration or change to the ten-minute reward policy is needed.

Device acceptance: force a no-fill failure for the primary rewarded placement
on a registered test device, accept the intro, finish the fallback ad, and
verify Premium opens. Repeat with Skip and early ad dismissal; neither should
grant access. Verify no intro appears after an ordinary successful rewarded ad,
and delayed fallback confirmation retries do not request another ad. The user
performs these live checks; agents must not run or drive the app.

## Configuration

The supplied production IDs are configured as defaults:

| Platform | App ID | Rewarded ad-unit ID | Rewarded-interstitial ad-unit ID |
| --- | --- | --- | --- |
| Android | `ca-app-pub-3681310687796023~4858872090` | `ca-app-pub-3681310687796023/8590975808` | `ca-app-pub-3681310687796023/2102597268` |
| iOS | `ca-app-pub-3681310687796023~5640461560` | `ca-app-pub-3681310687796023/8331032066` | `ca-app-pub-3681310687796023/1181317704` |

Production release builds enable rewarded access by default.
`REWARDED_PREMIUM_ENABLED=false` disables it at build time. Debug/profile
builds require `REWARDED_PREMIUM_ENABLED=true`. For end-to-end reward validation,
use a registered physical test device with:

```bash
flutter run --profile --dart-define-from-file=.env --dart-define=REWARDED_PREMIUM_ENABLED=true
```

Google sample units in debug builds cannot activate production rewards; the
production server accepts only the configured first-party rewarded units.
The `ADMOB_ANDROID_APP_ID`, `ADMOB_ANDROID_REWARDED_ID`,
`ADMOB_IOS_APP_ID`, `ADMOB_IOS_REWARDED_ID`,
`ADMOB_ANDROID_REWARDED_INTERSTITIAL_ID`, and
`ADMOB_IOS_REWARDED_INTERSTITIAL_ID` Dart defines can override these defaults.
An empty or malformed interstitial override disables fallback on that platform. Android's native SDK app ID reads the same override. If overriding
iOS, also create `ios/Flutter/AdMob-production.xcconfig` containing
`ADMOB_APP_ID = <the same ADMOB_IOS_APP_ID>`.
ChessEver Test retains sample native app IDs and cannot obtain rewarded access.
Debug uses Google's sample rewarded units. AdMob identifiers are public
configuration, not API secrets.

In AdMob, configure each rewarded unit with the reward description "10 minutes
of Premium", enable server-side verification, and point it to
`https://oelbsuggrzyqwzmvidju.supabase.co/functions/v1/rewarded-premium-ssv`.
AdMob console URL verification can leave User ID and Custom data blank. Signed
callbacks without a matching app attempt are acknowledged without granting access.
Set up the applicable privacy messages in AdMob Privacy & messaging. UMP runs
before requesting the first ad of each app launch; required ad privacy options
appear in About after consent information is loaded. The existing ATT prompt
runs before requesting iOS ads; denying tracking does not itself deny access.
AdMob chooses the duration and may supply an ad pod; the app never promises
30 seconds or chains ads itself.

Both Edge Functions share the four supplied production rewarded and
rewarded-interstitial unit IDs.
No CLI secret setup is needed for these public identifiers. An optional
`REWARDED_AD_UNIT_IDS` environment variable overrides the defaults with a
comma-separated allowlist. For the supplied production units, its value is:

```text
REWARDED_AD_UNIT_IDS=ca-app-pub-3681310687796023/8590975808,ca-app-pub-3681310687796023/8331032066,ca-app-pub-3681310687796023/2102597268,ca-app-pub-3681310687796023/1181317704
```

The functions refuse other Supabase project hosts. Configure production units only for production. Never enable a bypass
that accepts client claims instead of Google's signed callback.

Debug binaries use Google sample rewarded units; do not expect a production
server allowlist to grant access to them. Offline unit/widget tests and the
AdMob SSV testing tool cover the verification flow. For device acceptance with
real configured units, supply `ADMOB_TEST_DEVICE_IDS` with the comma-separated test-device IDs
before testing; never generate live impressions during development.

## Deployment order (separately authorized)

1. Review/apply `20261001044952_rewarded_premium_sessions.sql` to production
   `oelbsuggrzyqwzmvidju`. It adds private grant storage, service-role-only
   prepare/verify/activate RPCs, a caller-scoped grant predicate, and additive
   report/ranking RPC overloads. Legacy subscription tables, predicates and
   RPC signatures remain intact.
2. Deploy the production Gamebase and chat changes from their reviewed local
   branches. `x-rewarded-session` is a bearer capability and must never be
   logged, persisted, or cached as a subscription. Gamebase requires the
   existing first-party API key and authenticated user; chat retains its
   full-account ownership requirement.
3. Deploy `rewarded-premium` and `rewarded-premium-ssv` with
   `--project-ref oelbsuggrzyqwzmvidju --no-verify-jwt`. Run the repository's
   Edge Function auth audit after deployment. The approved production allowlist is included in the functions. Configure
   the SSV callback before enabling the production app flag.
4. Supply the platform IDs and release the production flavor from `stable`.
   Roll back the app flag to disable new ad grants if needed. Existing grants
   expire naturally within ten minutes. Do not apply this to the test project.

The analysis worker's concurrent-job, global capacity, and per-user safety
ceilings continue to apply to both paid and rewarded callers. Chat uses the
existing premium daily allowance, then restores the free allowance at expiry;
usage is not erased by watching another ad. Existing sign-in requirements for
owned data still apply. Saved games/imports/favorites are never deleted when
a grant expires. The expiry popup retains the current screen and work while
the user renews or upgrades; explicit Go back opens a free screen while keeping the previous route and
drafts alive. Returning to the suspended route requires renewal or upgrade.

Attempts that remain pending can be confirmed for up to 24 hours, only from
the original process token. A successful activation starts ten minutes;
activation retries return the original deadline. Multiple concurrent attempts
cannot stack time. An expired attempt never creates a new window.
Older attempts may be removed by an administrator after seven days; callbacks
older than 24 hours are rejected, and deleting attempts cannot grant access.

## Verification

- `flutter analyze --no-pub <changed paths>`; never build/run the app for validation.
- `flutter test --no-pub test/rewarded_premium_session_test.dart` and the
  existing premium/collection regression tests.
- From `supabase/tests`, install its pinned dev dependency and run
  `npm run test:rewarded`. This uses an isolated in-memory PostgreSQL instance
  and synthetic WebCrypto signatures, with no production connection.
- Gamebase: its auth/collection access Node tests; chat: TypeScript check and
  `test/rewarded-access.test.ts`.

On Android and iOS, the user checks:

1. Free account or guest: tap a locked feature, see Watch ad and Upgrade.
   Cancel the chooser; nothing unlocks. Close an ad early; nothing unlocks.
2. Complete a test impression with the configured verification path: after
   confirmation the original action runs once. Access lasts ten minutes without
   an on-screen countdown.
   Check another premium feature, rankings, reports, collections, save/import
   limits, and signed-in chat. Required account ownership prompts still apply.
3. Background the app; return before expiry and verify elapsed time is deducted.
   Return after expiry and verify one popup with three choices.
4. Renew twice and verify each later expiry prompts again. Upgrade and verify
   rewarded expiry prompts stop. Go back and verify a free screen with saved data intact.
5. Kill and relaunch the app before expiry; verify another ad is required.
   Switch accounts and verify the prior reward is unavailable.
6. Test no inventory, network loss during confirmation, and delayed SSV.
   Retry confirmation must not show another ad. Check required privacy options.


## Premium-only reports

As of 35.35.7+3534, generating any report (including the first) and opening a
cached/completed report require paid or active rewarded access. Browsing the
Reports archive is free; opening one of its boards requires access. The existing Watch ad / Upgrade chooser runs before those actions,
including in debug. Interrupted work does not resume without access.

Migration `20261002170755_premium_only_game_reports.sql` removes the server's
free first-report and same-game daily allowances in production. Both paid and
verified rewarded claims remain supported. Existing reports and claim history
are retained. The shared server claim policy also applies to older clients.

Device check: with a fresh free account, tap Generate Report or a board inside
Reports; dismiss the chooser and verify no board opens or report generates. Repeat for a cached
report. Complete an ad and verify both generation and viewing work until expiry;
subscribers should open directly. Saved reports remain after access expires.

## Followed-player limit

Rewarded access keeps the free limit of three followed players, including players
added from Countrymen. Only a paid subscription raises this limit. At the cap,
adding another player opens the subscription paywall without a rewarded option.
Existing follows remain intact, and removing a player is always allowed.

Device check: with three follows and active rewarded access, try to add a fourth
from Countrymen and a player profile. Both must show the subscription paywall
and keep the count at three. Remove one and confirm a replacement can be added.

Discovery → Reports remains browsable without Premium. Report cards look
the same for every tier (no greyscale, no padlock); tapping a card shows Watch
ad or Upgrade before opening the board.

## Premium PGN imports

PGN clipboard and file imports require paid or active rewarded access, including
Board Editor → Paste PGN and files opened/shared from outside the app. The
existing Watch ad / Upgrade chooser appears before importing. Preview board
opening and saving recheck access after expiry; parsed games stay intact.
FEN paste and previously saved library content are unchanged.

Device check: as a free user, try clipboard imports, file selection, Board
Editor PGN paste, and opening a PGN from Files. Dismissing the chooser must
prevent the import; completing an ad or subscribing must resume it. Let access
expire on the preview, then tap a game or Save and verify another prompt.

## One paywall, two ways in (40.10.9)

A locked feature opens the paywall itself: Get Premium, and under it a small
gray button, "Watch an ad for 10 free minutes" (owner, 2026-12-23: the ad must
not dominate, but must look like something to press). The Watch ad / Upgrade popup that used to stand before
it is gone from the way in; it remains for the end of the ten minutes ("Your
Premium time is up"), and "the chooser" elsewhere in this file means the
paywall.

- A guest can watch an ad without an account. Get Premium, Restore and Have a
  code? ask a guest to sign in first, then check that the account has no
  Premium yet, before anything is sold (`_checkBuyer`).
- While an ad loads, plays or is being confirmed nothing else on the paywall
  answers: not the plans, the close button, Back or a swipe.
- What went wrong with an ad is said on the paywall, since a snack would lie
  under it. A reward that is still pending turns the button into Retry
  confirmation.
- The ad is not offered (`allowRewarded: false`) where ten minutes do not help:
  a fourth followed player, one more saved game or database, home
  customization, and buying a plan from Settings.

## Premium chooser design

This is the popup at the end of the ten minutes.

The chooser is a centred popup on the popups' own glass (`GlassDialog`,
`colors.popup`), in the reader's theme, over the popups' scrim. It carries no
close X: Not now and an outside tap dismiss it, as every centred popup. The
ChessEver mark tops it, drawn (`PremiumMark`, `premium_marks.dart`) so its
corner squares assemble round the king as it opens. Title and body are centred.

Two 56 pt plates follow, Upgrade first (Trello #1416): a deep brand teal plate
wearing the mark's squares, then a neutral plate wearing a play triangle
(`ChoiceGlyph`). The two marks are one family, 16 pt tall, drawn to their own
ink boxes, each 9 pt of air from its label, and each pair centred on its plate
by ink.
Under a finger Upgrade's squares close in 2.4 pt; as the tap lands they burst a
point past rest and settle back together. A running choice keeps its mark and
label for 600 ms; only if it is still running then, with nothing opened over
the popup, does a spinner and Opening… / Loading ad… / Confirming… take their
place, so a checkout that opens at once never flashes a spinner.

The expiry dialog keeps Watch ad again / Upgrade / Go back and cannot be dismissed
from outside or with platform Back. All dismissal and secondary actions are
disabled while an ad, confirmation, or upgrade is in progress. Text wraps and the
dialog scrolls on narrow screens or large accessibility text. The app typeface is
retained.

## Subscription-only home customization

Rewarded access does not unlock Settings → Customization → Start section /
Home page, or holding a phone bottom tab / tablet rail item to set the start
screen. Those actions require a paid subscription and show Upgrade without a
Watch ad option. Previously saved defaults are preserved.

Device check: during rewarded access, try both customization rows and hold a
navigation tab. None may open its picker/confirmation without a subscription.
Paid users should still be able to change and persist their defaults.

## Subscription-only database allowances

Ad-unlocked access keeps the free limits of three owned databases and ten saved
game rows across all databases. This includes nested database creation and
saving/bulk-saving imported PGNs. At either cap, only subscribing raises the
limit; the paywall does not offer Watch ad. PGN import itself still supports
rewarded access. Existing databases and saved games are preserved.

Device check: during rewarded access, try creating a fourth database from
Library, My Space, a folder, and the save/import pickers; each must be blocked.
With ten saved games, a new single or bulk save must request a subscription.

## Feed scrolling

Feed is open to every viewer: no Watch ad / Upgrade chooser stands between
posts, and free visits restore the last post like any other. Viewers without
a paid subscription see non-rewarded ads at positions 3, 8, 13… instead
(see `docs/feed-ads.md`). Feed features that need Premium inside a post keep
their own gates.

Device check: on a free account, swipe through ten posts; no chooser opens and
ads appear at positions 3 and 8. Temporary rewarded access keeps Feed ads.
Subscribe and verify the ad pages leave without moving the post on screen.

## Smart Events and My Likes game access

Both lists stay browsable, but opening any of their games requires paid or
active rewarded access. This includes the latest twenty My Likes games, every
card layout, context-menu Open, and Smart Event games reached through a player
scorecard. My Likes cards show a lock whenever game access is unavailable.
The existing archive window, search, removal, and stored likes remain intact.

Device check: on a free account, tap a recent like and Smart Event games in
list/board/grid modes, including the scorecard route. Dismiss Watch ad / Upgrade
and verify no board opens. Complete an ad and verify the selected game opens;
paid subscribers should bypass the popup.

## Past events and PGN copying (36.8.12)

Past events stay browsable in every list, but opening one requires paid or
active rewarded access: a card on Events → Past, a past result in Search or a
completed event in Smart Event, and past events from Countrymen, Calendar,
Favorites, For You, My Space, collections and a player profile. Current and
Upcoming cards open as before. Games inside a past event are gated however
the event was reached (favourite, My Space,
link): list, board, grid and match cards, team rounds, the knockout bracket,
and a standings score card. Membership in `group_broadcasts_current`, the
SQL view behind Events → Current, overrides local past dates: those events
and their games open freely on every surface. A failed membership lookup
does not classify an event as past. Outside Current, past detection retains
the final-day grace period and the week-after-start fallback for unknown ends.
Database-only events use their event metadata dates too.

Mixed Games tabs in Favorites, Player Profile and For You resolve
the tapped game's own event. A free board stays within that event so its game
switcher cannot bypass access by crossing into a past event. Other event games
remain visible in the source list and raise the chooser when tapped. Paid and
rewarded viewers retain the complete navigation list. Collection content
entitlements and bulk/save allowances keep their existing rules.

Every Copy PGN requires the same access, including in debug: the board menu,
the Explorer menu, saved and archive game menus, and an event card's Copy PGN
(the whole event). Copy FEN is unchanged.

Device check: on a free account, tap a Past card, a game inside a past event
opened from Search, and each Copy PGN. Dismiss Watch ad / Upgrade and verify
nothing opens or copies. Complete an ad and verify each action runs once.
Current-view events and every one of their games must open without the popup,
including events whose stored dates look old. Check all game-card layouts and
try a mixed history list from a player profile, Favorites and Countrymen.

## Countrymen games (37.0.19)

Countrymen is a Premium feature. Its Games tab stays browsable, but opening any
game, Current or past, in list, board or grid layout requires paid or active
rewarded access and raises the same Watch ad / Upgrade chooser. 36.8.12 had
narrowed this to past events only, which left Current Countrymen games free.
Paid and rewarded viewers open directly and keep the full navigation list.

Favorites games asked the same way from 37.6.8 to 40.18.4. Since 40.18.5 they
follow the event like everywhere else (owner, 2026-12-29): a game of a running
event opens for everyone, one of a finished event asks. Following more than
three players stays Premium.

Players are free for everyone (owner, 2026-12-24): a tap on a player in
Countrymen or Favorites, in the list, its menu or the search, opens the profile
without asking. Only games ask.

Device check: on a free account, open Countrymen, tap a live and a finished
game in each layout, dismiss the chooser and verify no board opens. Complete an
ad and verify the game opens; a subscriber should see no popup.

## Today stories (owner + PM, 2026-11-23)

Guests, free readers and Premium readers watch identical stories: the same
games, positions, moves, words, arrows, evaluations, puzzles and circles,
Premium books included. The stories read their games from gamebase's story
read (`GET /api/collections/:slug/games?include=story&day=`, gamebase PR
#118), which hands every reader the same picks with their PGNs. The read
needs no account: the proxy adds the app's first-party key, and gamebase
ignores whatever session the request carries. A guest (an anonymous session)
or a reader signed out gets the same answer as a subscriber. No reader sees a
locked or still-frame stand-in for a story.

The chooser (Watch ad / Upgrade) comes up only when a story opens something:

- Open game: the collection's own game gate (`resolvePlayableCollectionGames`
  through `storyPremiumChooserProvider`), then the past-game rule. Missed
  chances keeps the Reports gate (`ensureGameReportAccess`).
- View collection, a story's header, and an event collection's Go to event:
  `ensureStoryCollectionAccess`. A Premium collection asks a reader without
  Premium, and a free collection opens for everyone. Missed chances' header
  opens Reports, which anyone may browse.
- Missed chances' Go to event: the in-app event shortcut, which asks the
  past-event gate. Current events open for everyone, as they do on every
  other surface.

A watched ad or a purchase lets the open continue, and the reader is asked
once: the past-game rule after it sees Premium and passes. A subscriber opens
directly. Turning the chooser down opens nothing, and the story plays on.

A guest meets the same chooser as everywhere else in the app
(`showPremiumPaywallSheet`). Watch ad works on the guest session. Upgrade
asks the guest to sign in first, then shows the paywall; where ads are not
offered, sign-in and the paywall are the whole gate. A guest whose account is
made permanent keeps its id, so the open continues. A guest who signs in to a
different account opens nothing on the old session's behalf, as a
collection's own game does; the story plays on and the reader taps again.

Until gamebase ships the story read, the server answers 400 and the app falls
back to its old path. On that path a guest or free reader still sees a
Premium book's latest game as one final position, because the old server
keeps the moves from them.

Device check: as a guest and on a free account, open a Premium book's circle
on Today. Its stories must match a subscriber's: the same number of bars,
moves and words. Tap Open game, View collection and the header, dismiss the
chooser each time, and verify nothing opens and the story resumes. Watch an
ad and verify each action opens, with no second chooser. As a guest, tap
Upgrade and verify sign-in comes before the paywall. A subscriber should see
no popup.
