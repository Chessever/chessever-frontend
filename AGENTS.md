# Chessever Frontend — Agent Rules

> One file for every agent: `CLAUDE.md` is the one-line import `@AGENTS.md`;
> edit only this file. (`third_party/chessground/CLAUDE.md` belongs to the
> vendored package and is separate.)

## Fast checks — run these first

| What | Fast (use while iterating) | Reference / gate |
|---|---|---|
| Dart analyze | `dartr analyze <paths>` when `dartr` is on PATH (`brew install orestesgaolin/tap/dartr`) | `flutter analyze` (or `flutter analyze --no-pub <paths>`) — once before you finish |
| Dart format | `dartr format <paths>` | `dart format <paths>` |
| Dart fixes | `dartr fix --dry-run` | `dart fix --dry-run` |
| Rewarded edge-function tests (`supabase/tests`) | `npm run test:rewarded` there when the change affects rewarded access | same |

- dartr is a preview Rust port of the Dart 3.13.3 analyzer and we run Dart 3.14
  beta, so it is a fast first pass only: run `flutter analyze` once before
  finishing, and if the two disagree, `flutter analyze` wins.
- Run only the tests relevant to the change. Run the full test suite only when
  the user explicitly asks for it.
- No Oxlint/Bun here on purpose: the repo has no JS lint, and its only JS test
  suite (`supabase/tests`, 9 tests) already finishes in ~0.2 s on Node.

## Production app and environment selection

This repository targets the **production ChessEver app** by default. Berkay
retired the ChessEver Test app on 2026-10-06. Do not select the `chessevertest`
flavor, `lib/main_test.dart`, test Supabase, or a test release workflow unless
the user explicitly requests historical test-environment work.

- Mobile releases use `stable`, the production flavor/entrypoint (`lib/main.dart`),
  and GitHub Actions `.github/workflows/mobile-release.yml`. Codemagic is retired.
- The workflow's default `store: testing` uploads to TestFlight and Google Play
  internal testing and submits nothing for review (product decision,
  2026-10-23). Never make review submission the default again. When a review is
  explicitly requested (`store: review`), hold both stores for manual release:
  iOS must use `--release-type MANUAL`, and before each Android production
  submission verify Google Play Managed publishing is ON; the publishing API
  cannot read it. Read `docs/ci/github-actions-release.md` before changing or
  triggering releases.
- App, Supabase, and companion broadcasting work at `../chessever-broadcasting`
  targets the intended production configuration when that work is in scope.
- Verify the exact project, URL, credentials, topic, migration target, and release
  workflow before every backend-affecting or external command. Do not infer an
  environment from a similar name or fall back to test configuration.
- Production is the default target, not permission to make unrelated changes.
  Perform only the operations authorized by the user's task; ask when the actual
  target or a destructive operation is ambiguous.
- Never use the abandoned `main` branch for development, merging, or releases.
  Keep credentials and local environment files out of commits and published assets.

## Branches: work directly on `stable`

**`stable` is the main branch: development, integration, and release all happen
on it.** The local checkout stays on `stable`. Edit, commit, and push there
directly. Production GitHub Actions builds target `stable` (`--ref stable`).
ChessEver Test workflows are retired and are not release targets.

- When the user says "main", "the main branch", or "latest main", they mean
  `stable`. Fast-forward it first (`git pull --ff-only origin stable`).
- **Do not create feature branches, PRs, or extra worktrees** unless the user
  deliberately asks for a PR. If the checkout is on another branch, get back to
  `stable` (tree clean) before editing.
- Commit on `stable` and push to `origin stable`. Stage explicit paths only;
  other automation may dirty the tree mid-session.
- Only when the user explicitly asks for a PR: branch from `stable`, set the
  PR base to `stable` explicitly (never GitHub's default), and delete the branch
  and any worktree once it merges.

`main` is an **abandoned branch**, not a release line. As of 2026-08-11 it sits
at `36a466da` (2026-06-16, `pubspec` version `21.0.0+2100`) — **383 commits
behind `stable` and 0 ahead**. Building it would produce build number `2100`
against the `3305`+ already published, which the stores reject outright. Nothing
is merged into it, nothing is built from it, nothing is shipped off it. Treat
its GitHub "default branch" badge as a leftover, not a signal.

`dev` is likewise stale (167 behind `stable`, 12 ahead) but is still the base
GitHub picks for contributor PRs. Override that default with `stable`. Work
already merged into `dev` must be ported onto `stable` (cherry-pick) before it
can ship.

When a request says "**the main production app**", that means the **production
flavor** — the counterpart to the test-flavored app — and never the `main`
branch. Read it that way and work on `stable`.

## Validation

- **Never run `flutter build`** (any flavor: apk, ios, ipa, web, macos, etc.). Builds are slow and unnecessary for validation.
- `flutter analyze` is the canonical correctness check. If it passes for changed files, the change is validated.
- Use `flutter analyze --no-pub <paths>` to scope output to touched files when the whole-repo report is noisy.
- Static type errors, missing imports, and API misuse are caught by `flutter analyze`. Trust it.
- For runtime behavior verification, ask the user to test on device — do not invoke `flutter run` or `flutter build` proactively.
- **Never run the app to test things — always delegate runtime/on-screen testing to the user.** Do not start/`flutter run` the app, do not attach to or drive a running app (Marionette, VM Service, DevTools), and do not hunt for a debug instance to connect to. Your job ends at: code change + `flutter analyze` clean + (when useful) unit/widget tests. The user does all live-app/UI verification. Hand them the exact steps to check; don't try to observe it yourself even if a Stop hook or goal asks for runtime confirmation.

## Versioning: every commit bumps `pubspec.yaml`

Every commit that changes shipped code bumps `version:` in `pubspec.yaml`. Patch
segment and build number move together, both by one: `34.1.15+3288` →
`34.1.16+3289`. Never bump one without the other.

- **The bump rides with the change that earned it.** Do not land a fix and then
  follow it with a separate `chore: bump patch version` commit — that pattern is
  what this rule replaces.
- **Put the resulting version in the commit subject**, in parentheses at the end:
  `fix(share): map PGN Lichess URLs to working chessever.com routes (34.1.16).`
- **A squash-merged PR is one commit, so the PR branch must carry the bump.** If a
  PR lands without one, bump immediately in a follow-up PR rather than letting
  it ride to the next unrelated change.
- **Exempt:** docs-only, test-only, CI-only and tooling-only commits.
- `pubspec.yaml` often carries unrelated local edits (a `.env` asset line
  uncommented for local dev). Stage the version line alone; never sweep those in.

The same rule holds in `chessever_frontend_desktop` (`20.27.7+277`). Shared logic
ported to both repos — the Game Report classifier above all — bumps both.

## Shorebird: releases, patches, forced patches (40.6.11)

Every store build is a `shorebird release` (`mobile-release.yml`, CLI and
Flutter pinned there); it fails without `SHOREBIRD_TOKEN` and tags its commit
`shorebird/<version+build>`. Guide: `docs/ci/github-actions-release.md`.

- **A patch belongs to one release** and is built from that release's tag
  plus the fix commits (`mobile-patch.yml`, `scripts/ci/shorebird_patch_source.py`),
  never from the head of `stable`. Never pass `--allow-native-diffs`; a fix
  touching `android/`, `ios/`, `watchos/`, native plugins or dart-defines is
  a store release.
- **Silent by default** (`auto_update: true`). A patch is required only
  through `public.app_patch_policy.required_patch` for one platform and
  release (`ShorebirdPatchGate`, `shorebird_patch_policy.dart`); null is
  silent, and an unreadable row is silent. Never add a global patch number.
- Phones a patch cannot reach get the store minimum, Firebase Remote Config
  `min_app_version`. Do not add a second store-minimum system.

## Stockfish in debug (DO NOT "fix")

We **purposefully deactivate local Stockfish in debug mode** because its native FFI isolates hang Flutter **hot restart / hot reload** ("Performing hot restart…" never finishes).

- Source of truth: `lib/screens/chessboard/provider/stockfish_singleton.dart`
  - `kEnableStockfishInDebug` is **false** (intentional): it reads the
    `CHESSEVER_STOCKFISH_IN_DEBUG` dart-define, which nobody sets by default
  - `evaluatePosition` / `warmUp` take `allowInDebug` (default **false**)
- **Board analysis / eval bar / MultiPV must never pass `allowInDebug: true`.** Empty board PVs in a debug session are expected.
- Only explicit workflows like **Game Review** may opt in with `allowInDebug: true`.
- **Never** add a bypass such as `_allowBoardStockfishInDebug = true`, flip `kEnableStockfishInDebug` to "make engine lines work while coding", or rewire restart policy to start the real engine in debug. That has already broken hot restart for the team.
- To test real board Stockfish: use profile/release, or flip the kill switch yourself knowing hot restart will hang until a full stop+relaunch — do not change the default for everyone.

## Stockfish 19 output: one burst at a time

The phone runs Stockfish 19 from lichess.org's `multistockfish` (40.3.2;
before that, the `devberkay/Stockfish` fork). Its engine is official `sf_19`
with upstream's `std::exit(1)` on a `position` or `go` it refuses, which
closes the app: our fork's patch against that is gone, so the two guards
below are the only defence. Its `StockfishFlavor.latestNoNNUE` has no net in
the binary, and Stockfish also exits when it searches without the net it was
told to load:

- The net is `assets/engine/nn-1a298aa575a0.nnue`. `StockfishNet`
  (`stockfish_net.dart`) gives the engine its path only after checking its
  length, and for a copy its SHA-256; with no such file the engine does not
  start. iOS reads the asset in place inside the app; Android copies it once
  out of the APK (`androidResources.noCompress`, started at launch).
- A new engine version means a new net file and new constants there, and
  `stockfish_net_test.dart` / `stockfish_version_test.dart` pin all of it to
  the engine source (`EvalFileDefaultName`).
- One engine per flavor may be live: a new one is created only after the old
  one's `dispose()` completes (`_engineShutdown`).
- Loading the net from a file costs about 65 ms more per engine start than
  the fork's embedded net (Mac). The board therefore starts the engine at its
  eval request (`warmUp` in `_updateEvaluation`), overlapping the debounce
  and the lookup. A new engine is ready only after the `readyok` that follows
  the net load (`_awaitNetLoaded`), so no search's stall detector counts it.
- Hot reload and hot restart no longer hang with the engine running (iOS
  simulator and Android emulator, 40.3.2). `kEnableStockfishInDebug` still
  defaults to off until Berkay decides otherwise.
- iOS builds it through Swift Package Manager: its release flags (`-O3`,
  NEON, LTO) apply to our `Release-*`/`Profile-*` configs, Debug is
  unoptimised. Native code changed, so 40.3.2 ships as a store release,
  never as a Shorebird patch onto an older build.

- Engine lines are applied one complete burst (ranks 1..N) at a time by
  `StockfishLineAssembler` (`stockfish_search_info.dart`). Never keep a slot
  per rank across bursts: the engine re-sorts its ranks, and a rank whose new
  line is skipped then shows another rank's move (the 39.17.4 to 39.30
  duplicate row). A burst whose rank 1 is a bound is dropped; a bound line on
  a lower rank is shown as printed.
- The report adopts only one exact burst at one depth
  (`StockfishReportIteration`), never the trailing burst of a search that
  ended on its clock or node limit.
- `stockfishEngineFen` is the only gate to `position fen`, and
  `stockfishGoCommand` writes only integers in the engine's range.
- Stay fully backwards compatible (Berkay, 2026-12-05): no previous, current
  or future frontend may break. An engine change never bumps
  `gameAnalysisReportSchemaVersion` or `LocalEvalCache`'s version. Stored
  reports and evals stay readable, and older app versions must read what this
  one writes; skip a bad entry where it is read instead. Report schema 11 is
  taken (39.31.0 test builds wrote v10's format under it), so a bump that is
  ever unavoidable goes to 12.
- Builds before 40.3.2 pinned the `devberkay/Stockfish` fork by commit.
  Desktop and watch use pub.dev `stockfish` 1.8.1 through their lockfiles;
  never force-push the fork's `sf19` branch, every pinned commit must stay
  reachable so old commits still build.
- Replay changes against the recorded engine output in
  `test/fixtures/stockfish_transcripts` (`stockfish_search_info_test.dart`).

## The board's engine never waits on the network (40.2.1)

Stepping through moves fast (`chess_board_screen_new.dart`) asked Gamebase
for every position and started Stockfish only once that lookup answered
(180-600 ms), by which time the reader had moved on: every search ran for a
position already left and preempted the previous one. The engine itself was
never the slow part (go to first line under 1 ms, no restarts).

- A request that is no longer the board's (`_evalApplyStillValid`) never
  starts the engine.
- The board waits at most `_boardCascadeEngineGrace` (150 ms) for the lookup;
  a later answer is applied by `applyLateEval` under deepest-wins, the path
  the live re-query ladder uses. While it is still out, bursts below depth 8
  are not drawn. Debug without a local engine waits for the lookup as before.
- The first burst of a search is drawn at once; later ones every 90 ms.
- `[SFTRACE]` lines (`engine_trace.dart`, debug and profile only) time each
  step from request to lines on screen and count engine starts, restarts and
  `isready` probes. Run with `CHESSEVER_STOCKFISH_IN_DEBUG=true` to see them.

## Card evals: the PGN first, the engine last

The analysis Worker (`chessever_cloudflare/apps/analysis`) writes `[%eval]`
on every move of the games it reports: 93.6% of finished broadcast games on
2026-12-07, and the live games of the events in `live_report_events`. A card's
eval bar reads that score for its position first (`recordedEvalAt`), then the
local cache and Gamebase (a Lichess-dump lookup that answers about 4% of card
positions), and local Stockfish last. Cards look exactly as before; the
engine only runs for positions nothing has scored.

- Keep the engine as the last resort; never drop it to save work. To cut
  engine work further, extend the Worker's coverage (prewarm lookback, failed
  reports, `live_report_events`).
- Tour lists defer finished games' PGN; a card on screen gets it through
  `tourGameSnapshotProvider`, and waits for it before starting the engine
  (`waitsForCardPgn`).
- Desktop and app.chessever.com follow the same rule
  (`chessever_frontend_desktop` 22.64.9).

## Sizes follow the window, never the launch (40.6.15)

The iPhone Duo folds and opens, iPads split, phones rotate, all without a
restart. `ResponsiveHelper` is re-measured by `AdaptiveWindowScope` on every
size change, and its `revision` moves only when a scale actually changes
(never for the keyboard); the scope then rebuilds the tree below it.

- **Never cache a scaled size** (`.f`, `.sp`, `.w`, `.h`, `.ic`, `.br`,
  `AppTypography.*`, `ResponsiveHelper.isTablet`) in a `static final`,
  top-level `final`, `late` field or provider. Use a getter, or read it in
  `build`. `AppTypography` is getters over a scale rebuilt per `revision`;
  as static fields it kept the first window's size (unfolded Duo after a
  folded launch: tabs at 12.7 next to 17.3 titles).
- **The type scale has its own reference** (`typeReferenceSize`): a
  tablet-class window is itself (equal to a fresh launch there); a phone on
  its side is measured upright, so landscape text is its portrait size; a
  phone split-screen window is measured as its screen. Spacing, icons,
  radii, `.w` and `.h` read the content area as before. Phone portrait is
  bit-identical to before (`test/window_scale_follows_resize_test.dart`).

## Snacks: use `showAppSnack`, never a raw `SnackBar`

`lib/widgets/app_snack.dart` is the only sanctioned way to raise a transient message. `showAppSnack(context, message, tone:, actionLabel:, onAction:)`, or `showAppSnackOn(messenger, …)` when the messenger was captured before an `await`.

- **Never construct a `SnackBar` by hand.** Flutter ≥3.38 (PR #173084) defaults `SnackBar.persist` to `action != null`, so any hand-rolled snack with an action never times out — it survives route pushes and stays pinned over whatever screen the user walks to next. That shipped as a bug. The helper always passes `persist: false`.
- The gotcha is worst where logic awaits `ScaffoldFeatureController.closed` (the My Likes export gate): with `persist: true` that future never completes and the flow hangs silently.
- Tone carries the meaning: `neutral` for confirmations, `danger` for genuine failures, `success` for completed work. The capsule is black in both themes — do not recolour the surface per message.
- Regression cover lives in `test/app_snack_test.dart` (auto-dismiss, action close, 44dp tap target).

## News function ownership

`create-news` and `partner-news-sync` are maintained and deployed from sibling
`chessever-web-frontend/supabase/functions/`. Do not add or deploy a mobile copy.
Historical partner-news SQL migrations and their database tests remain here;
keep deployed migration history unchanged. Runtime/parser tests run from the web
repository with `npm run test:partner-news`. The production function URL, cron
schedule, secrets, own stream-token auth and `verify_jwt=false` are unchanged.

## Edge Functions: NEVER deploy with `verify_jwt` enabled

**Rule: every ChessEver Edge Function ships with `verify_jwt = false`. No exceptions on the list below.** Gateway JWT verification is not our auth boundary and never was — each function authenticates its own callers, and turning the gateway check on does not add security, it only makes the function unreachable.

Two independent reasons it breaks things, both silent:

1. **Third-party callers have no Supabase JWT.** Stripe, RevenueCat, GitHub and our own stream pipeline sign their requests their own way (HMAC signature, or a shared secret in a header). With the gateway check on, Supabase answers `401 UNAUTHORIZED_NO_AUTH_HEADER` **before the function body runs**, so nothing is logged and the provider just queues retries.
2. **Our own apps' keys are rejected too.** This project migrated to ES256 JWT signing keys on 2026-08-04. The Functions gateway now rejects the legacy anon key with `401 UNAUTHORIZED_LEGACY_JWT` (the REST API still accepts it, which is why this hid for weeks). Any function called before sign-in — onboarding photos, annotations — became unreachable for every new user.

These must be `false`, whichever repo owns them:

```
stripe-webhook             revenuecat-webhook        revenuecat-sync
onesignal-dispatch         github-webhook            fetch-fide-photo-webp
fetch-lichess-annotations  stripe-checkout           stripe-portal
entitlement                prep-games-check          finish-live-saved-games
collection-purchase        collection-stripe-webhook gift
index-game-positions
```

### How to deploy

```bash
supabase functions deploy <slug> --project-ref oelbsuggrzyqwzmvidju --no-verify-jwt
```

`supabase/config.toml` in this repo already pins `verify_jwt = false` per function and the CLI honours it (precedence: `--flag` > config > remote). Do not delete those blocks; add one for every new function.

**The `--no-verify-jwt` flag matters because config.toml does not cover every deploy path.** The Supabase MCP `deploy_edge_function` tool, the dashboard, and the Management API all ignore this file and send `verify_jwt` explicitly, **defaulting to `true`**. The MCP tool's own description even instructs the agent to enable it. If you deploy by any of those routes, you will silently re-create the outage.

### After ANY deploy, by any route

```bash
chessever_frontend_desktop_oss/scripts/check_edge_function_auth.sh    # must exit 0
```

It asserts every flag against intent and probes each endpoint from outside. Read the **body**, not the status code: a healthy `revenuecat-webhook` answers 401 from its own auth check, identical to a gateway rejection. Only the gateway says `UNAUTHORIZED_NO_AUTH_HEADER`.

### Before deploying a function that exists in more than one repo

```bash
chessever_frontend_desktop_oss/scripts/which_repo_owns_function.sh <slug>
```

`onesignal-dispatch`, `fetch-fide-photo-webp` and `revenuecat-webhook` have stale copies in other repos. Deploying from the wrong one rolls production back — it happened on 2026-08-26 and reverted an auth check to a version that accepted any request with no token header. This repo is the source of truth for the notification, RevenueCat and photo functions.

## Notifications in match-play knockout rounds

A match-play round is a round of a player knockout in which one unordered pair (FIDE ids, else names with titles stripped; "TBD" and "Winner of ..." never pair) has 2+ games. Speed Chess Championship puts every match of a stage in one round and plays one match a day, with 0-move `*` shells for games not played yet. The gate is `supabase/functions/onesignal-dispatch/match_play.ts`, tests in `match_play_test.ts`; every other round behaves as before.

- **Knockout, as the app decides it.** Never a team event (`resolveIsTeamEvent` precedence: `teamTable`, an official team table, a `team` token, or with no `player` token a teamed roster or team matches; boards that only pair teammates are never team). Never a Swiss, round-robin or league format. Then a format that says knockout or elimination, or, unless the format names a match, a round or tour name with an elimination stage (EWC Play-in, China Chess King: format null).
- **`round_started`** announces only boards with a move that are not finished. A favorite counts only through such a board, or one whose start push already reached the reader (they stay on the board path, which skips it); the rest are event stars (event-level copy) or nobody, never the event-template fallback. Each later board gets its own `game_started` at its first move.
- **`round_heads_up`** names every favorite when the round holds one match (EWC Grand Final, Dutch final tiebreak). With several matches it names only the matches `tours.info.matchSchedule` lists at this start, nobody when the shells were published two or more days ahead (2+ matches), and every favorite otherwise (same-day stages).
- **Known limit, by the rule:** a stage published with game 1 of each match only is not match-play until a game 2 is in the round, so `round_started` keeps the old fan-out for it. Pinned in `match_play_test.ts`.

## Games liked or saved while live finish on the server

A like, or a save to a database, copies the game into
`user_saved_analyses.chess_game` as it stands, with `Result "*"` when it is
still being played. Phone, desktop and chessever.com all do this, and none of
them updates the row afterwards. The edge function `finish-live-saved-games`
does (pg_cron, every two minutes while there is work): once `games.status`
is a result, it adds the moves played after the save and the result.
Trello #1387.

- **One place, every app.** Every app reads the row from the server, so old
  builds show the finished game too. Do not add client-side finishing in any
  of the three repos.
- **The reader's work is kept.** Moves, variations, marks and comment text
  stay; the rest of the game is added after them. A saved line that left the
  game becomes a variation beside the real move. Saved moves give way only
  when every one of them carries the relay's clock, nothing of the reader's
  is in the row and it is linked by `source_game_id` (desktop puts a reader's
  own moves on the main line, with no clock). A row with notes in
  `variation_comments` or `move_nags` (keyed by move position) only ever gains
  moves on the end. A row that shares no move with the game is left as saved.
- **Finished rows read like a like made after the game.** Shared moves take
  the broadcast's evals, ChessEver codes and command comments (never over the
  reader's marks or comment text), and `[ChessEverReport]` is copied, so the
  Game Report is adopted when the stamp verifies.
- **Moves match by FEN, never by `u` or `t`.** Moves the board's navigator
  wrote store `t` as the side to move next and castling as `e1g1`; parsed PGN
  stores the mover and `e1h1`. Every move the job places is renumbered (`t`,
  `n`) like the line it joins: chessever.com and desktop 20.28.24+ tell a
  replacing variation from a following one by comparing `t`.
- **Undo, and later changes.** Each changed row's saved `chess_game` is in
  `user_saved_analysis_live_finishes`, with a hash of the job's write. A row
  still exactly the job's write is finished again (from the saved copy) when
  its game changes afterwards; one the reader changed is theirs. A row a
  client writes back with `Result "*"` is finished again on the next run.
  After changing the merge rules, rerun every untouched row with body
  `{"reprocess":true,"limit":100}` (dry run first with `"dryRun":true`).
- Rows link by `source_game_id`, or by `chess_game.id` (desktop board saves
  leave `source_game_id` empty; `local_`, `imported_` and `desktop-` ids never
  link). A game is still once its own last move is five minutes old.
  `games.status` writes draws as `1/2-1/2` and `½-½`. At most 100 rows per
  call: 555 in one call ran out of edge-worker CPU.
- The merge is `supabase/functions/finish-live-saved-games/finish.ts`, a port
  of `ChessGame.fromPgn` on chessops. Its tests:
  `deno test --allow-read --allow-env --allow-net=registry.npmjs.org supabase/functions/finish-live-saved-games/finish_test.ts`.

## My Space: removal preserves the source

- Removing anything from My Space changes only its shortcut or My Space
  visibility, including bulk removal and automatic cards. Preserve the original
  favorite, event, prep profile, downloaded games, database, liked game, and
  subscription. Undo restores only My Space state.
- Keep deletion, unfavoriting, unliking, and unsubscribe actions on their source
  screens. My Space cards offer `Remove from My Space` instead.
- Nothing in My Space adds or removes a favorite of players, events or
  collections (product decision, 2026-11-12). Collection and event cards in My
  Space end in a chevron; favoriting them stays on the source screens.
- **The other way round is allowed (39.37.7): unfollowing a player takes
  their face out of My Space's portrait row**, even when a Prep opponent
  profile with the same FIDE id draws it (`spaceForgetUnfollowedPlayer`,
  called from `removeFavorite`). The profile is hidden there and its pin
  removed, exactly as its own Remove from My Space does; it stays in Prep.
  A portrait's hold menu always ends in a working `Remove from My Space`,
  pin or no pin, and falls back to Open plus Remove if its rows cannot be
  built, so a held face never does nothing.
- **Smart event cards end in their star (Trello #1411, 2026-11-17,
  reversing 38.4.0 for smart events only).** A smart event's star is its push
  subscription unless the reader chose Just star (see "Stars ask before they
  notify" below): its favorites row is what `queue_smart_event_digests` reads,
  so a smart event with no star in My Space can never notify, and with the
  star gone 72 My Space smart event cards had 4 stars and no new star in five
  days. Starring and unstarring there go through `toggleSmartEventFavorite`,
  the one path behind every smart event star; unstarring stops its pushes and
  keeps the card. Edit mode hides it, on the home too: the star fades out in
  its place (`SpaceEditFade`), so the card never reflows. Do not remove it
  again as "a favorite".
- Prep player cards end in the Prep star, which is not a favorite: it turns
  that profile's new-game pushes on or off (`PrepProfile.watching`), or, after
  Just star, keeps the profile starred and pinned with no pushes and no server
  watch (`PrepProfile.starredWithoutAlerts`, device only: Prep cloud sync does
  not carry it).
  It never follows, favorites or unfavorites the player; the heart does
  that. Unstarring a Prep card in My Space stops the pushes and takes the card
  out of My Space (one Undo restores both); the profile stays in Prep. Edit
  hides the Prep star the same way as a smart event's.
- **A My Space card holds and taps like the same thing elsewhere.** Every
  card long-presses into the shared focus menu (`CardContextMenu`) and fires
  the card-tap haptic on a tap. Saved cards and Likes press as an event card
  does (`TappableScale`, 0.96), a Prep profile too (its Prep page card has
  no press); the page's Prep and Library tiles press as every hub tile does
  (`HubTilePress`, 0.97). A database holds into Library's
  `FolderCard` rows (`spaceLibraryFolderActions`) and a Prep profile into the
  Prep page's `prepProfileMenu` (`spacePrepProfileMenu`), in that page's
  order, with `Remove from My Space` in place of the My Space row, nothing
  destructive and no Open row the source card lacks. Open rows My Space
  builds say what they open (`spaceOpenLabel`, the event card's "Open
  event"). The page's own cards (Prep, Library, Likes) offer Open and Share.
  A collection card is the catalog's own `CollectionCard`, menu and haptics
  included.
- **A saved event opens as the Events lists open it** when its card holds
  the broadcast (`openTournament` from that broadcast, never read again,
  'Tournament Opened' labelled `forYouMySpace`). The server decides Past
  (`group_broadcasts_past`), the card only knows its dates, so
  `spaceEventOpenCategory` gates it as a Current card only when live, as a
  Past card when its dates are over, and as a search hit otherwise (the
  server's Past list first). Never gate a running-by-dates event as Current:
  a free reader would open a past event with no paywall. A pin saved
  on a category (`tourId`), one keyed by a tour id (a player profile's
  fallback event card) and one whose broadcast is not read yet go through
  the shared-link resolver (`DeepLinkService.openEventForShortcut`), which
  reopens the saved category and logs no 'Tournament Opened'.
- **The hub tiles wear Discovery's art (39.37.0).** My Games, Repertoire,
  Prep and Library show pictures from the Discovery tiles' family through
  `HubSeatedSceneBackdrop`, never the reader's photo and no chessboard floor:
  a graphite object with one silver detail, as Feed, News and Collections
  draw theirs. The light picture is the dark one recoloured onto Discovery's
  light tones, so both themes show one drawing in one place, and the light
  tile shows it as drawn (`HubPaperArtwork`), as it shows Discovery's.
  Codex image generation, then `tool/my_space_hub_art/`;
  `docs/hub-my-space-artwork.md` has the prompts, the numbers and the
  rejected tries (hand-drawn SVG in 39.35.2, bright full-height glyphs).
- Opens are recorded (`markOpened`) through `openSpaceShortcut`. A
  collection opens itself and reports every open (a direct tap, a screen
  reader's tap, its menu's Open row, a tap on its lifted copy) through
  `CollectionCard.onOpened`, which My Space records (`space_database.dart`).
- Prep profiles are stored on the device (`prep/profiles.json`); pins and
  stars are on the account. A Prep pin therefore carries the profile's
  sources (`params.profile`, `prepPinRecipe`), and `prepSpaceSyncProvider`
  keeps the two in step: the device holding a profile fills in pins saved
  before 38.5.10, a device without it rebuilds it under the same id (from the
  pin, or from `prep_profile_watches` when it is starred) and downloads its
  games. The reader has one own (`mine`) profile per device, so another
  device's own profile joins it instead of adding a second. Never change a
  profile's id or drop `params.profile`: other devices
  and older pins depend on both. Deleting a profile in Prep removes its pin,
  or the pin would rebuild it. Stars follow the server across devices
  (`_reconcileWatches`).

## Stars ask before they notify (PR #425, 39.2.19)

A new star on an event, a Smart Event, a collection, a player or a Prep
profile asks "Get notifications for this ...?" with Notify me / Just star
(`lib/widgets/star_notifications.dart`). Dismissing it is Just star. Notify
me runs the onboarding permission flow and turns the matching alerts
category on.

- The choice is written with the first insert: `metadata.starAlertsOptIn` on
  `user_favorite_events` and `user_favorite_players`; collections keep
  `metadata.notificationsEnabled`.
- **Only an explicit `false` is quiet.** A star with no choice (rows from
  before, desktop, web, older builds) notifies as before. Every server read
  of stars for pushes filters `metadata->'starAlertsOptIn' IS DISTINCT FROM
  'false'`: `match_notification_favorite_players`,
  `smart_event_stories_since`, `queue_smart_event_digests` (migration
  `20261122200000_star_alert_choices.sql`) and `onesignal-dispatch`'s REST
  favorite lookups. A new push path that reads stars must apply the same
  filter.
- An event star no longer turns `favorite_event_alerts` on by itself; only
  Notify me does (`activateEventStarNotifications`).

## Collection authors: stars, channels, Premium by default (Trello #1457)

- **An author star** is a `user_favorite_events` row keyed
  `collection_author:<catalog author id>` (the gamebase catalog's
  `account:`/`credit:` id; legacy name credits have none and keep their book
  count instead of a star). It asks like every star and writes
  `starAlertsOptIn`. `isNonEventFavoriteId` keeps it out of every
  tournament path. The author list's star and the About page's Subscribe
  are one path: `toggleCollectionAuthorStar`.
- **The push.** gamebase 1.16.0 queues `collection_author_published` on a
  collection's first publish (one per collection, ever). `onesignal-dispatch`
  sends it to starred readers (`collection_author_copy.ts`), with the
  `favorite_event_alerts` switch the collection push uses. **Deploy the
  dispatcher before gamebase**: an older dispatcher sends an unknown type
  down the round path.
- **Channels** (`AuthorChannel`): YouTube, Twitch, X, Instagram, TikTok,
  Lichess, Chess.com, website; https only, each on its own site, the same
  rule in gamebase, chessever.com's console and here. The marks are Simple
  Icons (CC0) SVGs in `assets/svgs/brand_*.svg`; `font_awesome_flutter` does
  not compile on this Flutter beta.
- **Every collection is Premium** unless the server stores it free
  (`CollectionAccess.parse`); events no longer default to free.

## Paid collections (Trello #1457)

The binding contract is `docs/collections-marketplace/CONTRACT.md`; gamebase,
desktop, app.chessever.com and the console implement the same names, shapes
and codes. A collection is `premium` (default), `free`, `paid` or
`paid_discount`; prices come only from the 40-tier ladder (`col_0999` to
`col_39999`, `_shared/collection_price_ladder.ts`, one table test in each of
the three copies).

- **Ownership is one ledger**, `public.collection_purchases` (migration
  `20261202120000_collection_purchases.sql`). Only the service role writes.
  Clients and gamebase read the caller's own rows through
  `user_collection_ownership` (active, unexpired). Column grants keep money,
  author and `raw` out of client reach. Account deletion sets `user_id` null
  and keeps the row (`user_ref`) for payouts.
- **Writes go through the SQL functions**, never ad-hoc inserts:
  `collection_record_purchase` (ON CONFLICT DO NOTHING, then re-read),
  `collection_open_intent` (spends a credit FOR UPDATE SKIP LOCKED),
  `collection_store_reversal` and `collection_stripe_reversal` (a refund or
  dispute with no row leaves a tombstone that refuses the later grant). No
  grant moves a row back to `active`; only a won dispute does.
- **Phone** (`collection-purchase`: status, intent, claim, reconcile): the
  store transaction must be in RevenueCat's `non_subscriptions` for the
  intent's product, read with one pinned key; the ledger stores RevenueCat's
  ids, never the client's string. A second purchase of an owned book, or one
  the webhook cannot tie to exactly one open intent, becomes a `credit`,
  spent on the next intent at that price.
- **Desktop and app.chessever.com** (`checkout`, `confirm`, and
  `collection-stripe-webhook` with its own `STRIPE_COLLECTION_WEBHOOK_SECRET`):
  return URLs are built on the server, a session is granted only if
  `collection-purchase` created it, test-mode events are refused, and a
  double payment becomes `duplicate` plus a refund keyed `refund:<payment_intent>`.
- **`revenuecat-webhook`** sends ladder products to
  `collection-purchases.ts` before the subscription sync: `app_user_id` only,
  no affiliate commission, analytics once through the `finally`.
- **Premium price**: only `subscriptions.status = 'active'` with a current
  period. Trials and `past_due` pay full price. Rewarded ads never open a paid
  mode.
- **`premium_or_paid`** (CONTRACT §11.1): sold at `priceTier` to free
  readers; a Premium member (`user_premium_view.is_premium`, trials
  included, unlike the discount rule above) reads it without buying, and
  `intent`/`checkout` answer 409 `premium_included`.
- **Attribution** (§11.5): `collection_record_purchase` writes
  `collection_purchases.referral_code` from the buyer's
  `affiliate_referrals` row (sandbox only with sandbox). Clients never read
  it. Partners read their sales through `affiliate_collection_stats`, and
  gamebase asks `my_publisher_eligibility` (an `is_active` affiliates row
  matched by confirmed account email) before treating an affiliate as a
  publisher. Tests: `supabase/tests/collection_purchase_attribution.sql`.
- **Sandbox** purchases count only for `COLLECTION_SANDBOX_USER_IDS` and
  expire after 7 days; others are kept as `sandbox_rejected` tombstones.
  While App Review tests collection purchases (the reviewer signs in with
  their own account), `COLLECTION_STORE_SANDBOX_OPEN=true` lets every
  account's store sandbox purchase count. Stripe test grants and promotion
  codes stay on the allowlist. Unset it once Apple approves.
- **Sales switch**: `COLLECTION_SALES_CHANNELS` (comma list of `app_store`,
  `play_store`, `stripe`, `mac_app_store`) on the edge functions, beside
  gamebase's own list.
  Empty means nothing is sold.
- **Mac App Store** (CONTRACT §9): RevenueCat like the phone, channel and
  provider `mac_app_store`, ids `mac_col_*` from the App Store or Mac App
  Store label (RevenueCat keeps the Mac edition as an App Store app; only it
  sells `mac_col_*`, `collectionProviderFor`), never Play
  (migration 20261202130000). Off until `mac_app_store` is in both sales
  lists; Mac credits spend only on Mac intents. Products:
  `create_asc_collection_iaps.py` and `create_revenuecat_collection_products.py`
  with `--app mas`.
- **Store and Stripe products** come from `scripts/billing/` (dry run by
  default; `--apply` creates only what is missing). Run them only with the
  owner. Tests: `deno test --allow-env --allow-read` on
  `supabase/functions/collection-*`, `_shared/` and `revenuecat-webhook/`;
  `supabase/tests/collection_purchases.sql` in a scratch Postgres only;
  `python3 -m unittest test_collection_billing` in `scripts/billing`.
- **The app (39.14.0)**: every gamebase collections read carries
  `offers=app_store|play_store` (`collection_sales_channel.dart`). A gamebase
  before 1.17.0 validates some reads strictly and answers 400 to it; the read
  is asked again once without it, and `offers` is dropped for the session.
  Every way into a collection's games goes through `collectionGateFor` /
  `requestCollectionAccess` (`collection_gate.dart`); `purchase_required`
  opens the buy popup even on a row with no `offer`. Collection products are
  bought with `RevenueCatService.purchaseCollectionProduct`, never
  `_runPurchase`. The unclaimed (intent, transaction) pair stays in
  SharedPreferences until the claim is granted; `reconcile` runs only for
  such a pair or an unconfirmed `col_` transaction. Revenue is counted on the
  server: Amplitude events only, no AppsFlyer revenue. Never unlock on the
  client.
- **Deploy order, all additive**: the migration, then gamebase 1.17.0
  (`npm run db:collection-offers` first) with `COLLECTIONS_PAID_ENABLED` and
  `COLLECTION_SALES_CHANNELS` unset, then the edge functions with
  `--no-verify-jwt` (`revenuecat-webhook` from this repo only), then Stripe and
  store products, then the clients. With nothing switched on, every app reads
  every collection exactly as before. Before rolling gamebase back below
  1.17.0, run `npm run db:collection-offers-rollback`.

## Gift subscriptions (chessever.com/gift)

A year of Premium bought on chessever.com for someone else. The Edge
Function `gift` (`supabase/functions/gift`, self-contained: it imports no
`_shared` Stripe helper) and migrations `20261206160000_gift_subscriptions.sql`
and `20261206170000_gift_email_token.sql` are owned by this repository.

- **Price**: the annual price of the buyer's tier (`web_tier{n}_annual`),
  charged once (Checkout `mode: payment`). There is no promotion-code box on
  purpose: Checkout's box takes any active code, 100% ones included. The
  first active code in `GIFT_PROMOTION_CODES` (default `CYBER,NEWYEAR`) is
  applied automatically, so a gift is charged what chessever.com advertises.
- **Webhook**: its own Stripe endpoint (`/gift/webhook`,
  `GIFT_STRIPE_WEBHOOK_SECRET`). `stripe-webhook` ignores gift sessions.
  Fulfilment is `gift_fulfil()`, locked and idempotent; the buyer's success
  page (`/gift/status`) fulfils too when the webhook is late.
- **Emails** go through the admin portal's SES queue (`gift_queue_email`):
  the gift to the recipient at the buyer's time, the link and code to the
  buyer at once. Never add a Supabase Auth email to this flow: the project
  mailer sends 2 emails an hour.
- **Claim**: `gift_claim()` writes one `subscriptions` row (provider
  `stripe`, interval `year`, id `gift_<uuid>`), from now or from the end of
  current Premium. The entitlement function, so every app, reads it. Only
  the recipient's email carries `email_token`, which signs them in with one
  click (`/gift/email-sign-in`); the buyer's link needs Google or Apple.
- Refunds and disputes run `gift_reverse()`. Tests:
  `deno test --allow-env supabase/functions/gift/lib_test.ts`.

## Starred smart event pushes (Trello #1411)

A starred smart event (not a Just star one) sends at most two pushes a local
day, on the rules the
Prep star proved: never while the reader sleeps, at least four hours apart,
one smart event per push with the reader's others counted. The queue is
`queue_smart_event_digests` (cron `0 */4 * * *`, migration
`20261117200000_smart_event_push_stories.sql`); the words are
`supabase/functions/onesignal-dispatch/smart_event_copy.ts`.

- **Afternoon, 12:00-18:59 local (`smart_event_live`)**: the first run that
  finds one of the reader's smart events live names its strongest board in
  play, with titles and the move ("GM Firouzja vs GM Caruana, live now" /
  "Move 7 in the Sicilian, 2770 avg. 6 more Sicilian boards live.").
- **Evening, 19:00-22:59 local (`smart_event_digest`)**: the day's story
  leads. An upset (winner 150-450 below the loser, both 1600+; wider gaps
  are usually a relay's wrong rating) outranks everything ("Upset in the
  Najdorf: 2390 beat 2610"); else a decisive strongest game ("GM Firouzja
  beat GM Caruana in 37 moves"); else the count title. The count is in the
  body.
- Both push `type: smart_event_games`, which every build since 37.0.4
  routes to the smart event's Games tab (the build gate in the queue).
- The four-hour UTC grid puts a run in every reader's afternoon and exactly
  one in their evening, so the two are four hours apart by construction;
  the queue also refuses a push within 3h50m of the last one.
- Deploy `onesignal-dispatch` before the migration: an older dispatcher
  does not know `smart_event_live`. Rehearse a change to the queue inside
  `begin; ... rollback;` on the linked project and read the queued payloads.

## Prep profiles sync between devices and with the desktop app

Prep profiles and their games are stored on the device
(`prep/profiles.json`). What makes a profile (name, own or opponent, its
Lichess / Chess.com / ChessEver database sources and their download options)
is also kept in `public.prep_profiles`, one row per profile, so every phone
and the desktop app's Players workspace hold the same profiles. Games are
never sent; each device downloads them. Imported PGN files stay local.

- **The rules live in one file shared byte for byte with the desktop app:**
  `lib/screens/my_prep/services/prep_cloud_sync.dart` here,
  `lib/desktop/services/prep_cloud_sync.dart` in `chessever_frontend_desktop`.
  Change one, copy it to the other, and run `test/prep_cloud_sync_test.dart`
  in both. The row's JSON shape is documented at the top of that file.
- This app's side is `lib/screens/my_prep/prep_profiles_cloud.dart`
  (`prepCloudSyncProvider`, watched from the home shell). What it remembers
  is in `prep/cloud.json`, apart from `profiles.json`.
- **Never drop a key you do not understand when writing a row**, and never
  change a profile's id: the other app, older builds, My Space pins and
  stars all depend on both.
- A deleted profile keeps its row with `deleted_at` set. Never delete rows.
- A profile holding imported PGN files is never removed by a deletion made
  on another device.
- A profile holding only imported PGN files has no row and is never written
  as an empty one. When its row already exists (the same id, or the reader's
  own profile made on another device) it takes that row's sources and keeps
  its id and its files.
- A source's download options keep the keys this app does not know when the
  reader changes them here.
- The sync of the account that was signed in is stopped
  (`PrepCloudSync.stop`) before the next one starts: a read still in flight
  claims no profile and applies no row.
- `PrepKind.favorite` profiles (players opened from Players) have no row.
- The table is additive: builds before 38.5.11 never read or write it.

## Broadcast clocks: the event's time control is only a guess for a game

`lib/utils/time_control_bonus.dart` adds a classical event's second period
("+30 min after move 40") to clocks the relay has not credited yet. It reads
the period from `tours.info->>'tc'`, the EVENT's main control, and applies it
to every game of the event.

**What broke (2026-10-22).** The U.S. Championship's 15+10 rapid playoff ran
under the same tour as the classical rounds. From move 40 the app, chessever.com
and the spectator site showed **30:48 for a player with 0:48**. The broadcast
delay was not the cause.

- **The guard.** `secondaryPeriodFitsGame` gates both clock paths:
  `applySecondaryBonusToLiveClocks` (cards and countdowns) and
  `applySecondaryBonusToMoveClocks` (move lists and shares). Take each side's
  earliest reading in its first 10 moves. When every side that has one is
  under half the parsed base (or under the bonus when no base is named), the
  game is a shorter control and keeps its raw clocks. One low side is a late arrival
  and still gets the bonus.
- **Three copies, one rule.** The same logic lives in chessever-broadcasting
  `packages/domain/src/clockRule.ts` (ingest) and chessever_web_frontend
  `src/broadcast/lib/clock-rule.ts` (chessever.com). Change one, change all
  three, each with a test in `test/time_control_bonus_test.dart`.
- **A new clock surface must go through one of the two helpers.** Calling
  `secondaryBonusOffsetSeconds` directly skips the fit check.
- **Clock off by exactly one period** (30:00, 15:00, 50:00): the cause is this
  rule, not delay. Compare the organizer file and Lichess for the same board
  before changing anything.
- **Old builds stay wrong until users update.** The emergency fix is data:
  rewrite `tours.info.tc` into a form the parser declines, e.g.
  `Rounds 1-11: … | Playoff: 15+10 …`, since a `|` or `Round N-M` is rejected.

## Rating changes: the section decides the list, never the event label alone

The scorecard, the standings fallback and the team average all need the FIDE
list a game belongs to (`standard`, `rapid`, `blitz`): it picks the K-factor
and the rating. `ratingPoolForGame`
(`lib/screens/standings/utils/fide_rating_change.dart`) decides it for a game
and `teamRatingPool` for a team; both end in `resolveTourFidePool`
(`lib/utils/fide_time_control_pool.dart`). Nothing else may decide it.

**What broke (2026-11-29).** Croatian Team Championship 2026, IM Atilla Kuru
(2523 classical, K 10; 2201 rapid, K 40): the card showed **+11 where FIDE,
Lichess and chess-results have -3**. The event row said `rapid` for a
classical event, a forfeit was rated, and both were multiplied by K 40.

- **Order.** The round's name, the game's own `[TimeControl]` tag, the
  stage's name, then the game's section: its clock (`tours.info.tc`), then
  `tours.info.fideTC` when it says rapid or blitz, and only then
  `group_broadcasts.time_control`.
- **`fideTC: standard` is not a statement.** Lichess pre-fills it, so 300+
  rapid and blitz sections carry it. It never outranks a fast clock, and
  never the event label by itself. Read both spellings (`fideTC`, older
  `fideTc`): `Games.fideTimeControl`.
- **The event label is one value for every section**, written by the data
  hub as the slowest section, from a reader that takes the `40` of
  `90/40 + 30 min` for minutes. It stays what `Games.timeControl` means,
  because filters, cards, likes and Toby match the server on it. Never use it
  alone for rating math.
- **The clock reader answers or declines.** `fidePoolFromTimeControlText`
  returns null for several controls in one text, for a number it cannot
  place, and for ten minutes with no increment. The tables in
  `test/utils/fide_time_control_pool_test.dart` are production strings, plus
  one list of shapes it must decline; a new shape goes in there first, and
  the whole of `tours.info.tc` is cheap to run through it (the file is pure
  Dart).
- **A cloned section keeps the other section's clock.** When a section's
  name spells out one list that its clock contradicts, the name is read
  instead (`Games.sectionName`), provided the word stands in the section's
  own part of the name, after a `|` or `:` (`... | Standard`,
  `...: Super Rapidplay`, `World Rapid & Blitz | Blitz`), or a rapid/blitz
  `fideTC` says the same. A rapid/blitz `fideTC` on the clock's side keeps
  the clock. Eight of the 1,820 production sections whose name spells a
  list: Biel 2026 Triathlon and London Chess Classic 2026 among them. A list
  in the event's part of the name is not read against a clock ("Blitz Fuel
  Invitational | GM-A" is classical), and the event label never decides
  between a name and a clock: the data hub rewrites it, and London's read
  both `standard` and `rapid` within an hour.
- **With no clock to read, the name comes before the event label**: the
  section's own part first, then a rapid/blitz `fideTC`, then a list
  anywhere in the name ("... Open Rapid FIDE Rated ... 2026", "Rapidas").
  About thirty production sections with games were on the wrong list by the
  label alone.
- **A PGN tag under 300 is usually minutes** (`90+30`, `10+5`); 180 and 240
  are seconds; 60 and 120 are both and are left to the section, as are a
  lone number under 60 (an increment that lost its base) and ten minutes
  flat (rapid or blitz as the section has it, never classical). Read as
  seconds, `90+30` made every classical row that carries PGN rapid.
- **A game Black never moved in is not rated** (`isUnplayedGame`). It scores
  in the event and stays out of the rating change and the performance. With
  a move on the board it is read from the position: a result with Black to
  move on move 1. With no move, only the PGN tells a no-show
  (`[Termination "Unplayed"]`, or chess.com's `timeout` with no movetext)
  from a board that was not relayed. The tournament list therefore loads the
  PGN of both kinds of row (`tourIndexNeedsPgn`), which also shows a played
  game whose stored position never left move 1. `Time forfeit` is a loss on
  the clock, and a game both sides moved in is rated whatever its
  termination says.
- **A row can outlive its position.** The list patches the result into a row
  it loaded live and keeps that row's position and PGN, so a row whose PGN is
  still open (`[Result "*"]`) is never read as a forfeit.
- **Only broadcast rows describe a section.** An imported PGN keeps its own
  header in `timeControlText`, in seconds.
- **The section fields are not part of `GamesTourModel ==`.** The board
  keeps whichever of two equal rows it holds, and a Today preview row has no
  section fields. Three checks over the list's rows name them instead: the
  screen's change check (`games_tour_screen_provider.dart`), Combined's
  `_hasSameListInputs`, and `standingsGamesSignature`. A fourth check over
  the same rows needs them too, or a list cached by an older build keeps its
  old answer for a visit.
- The fixture is in `test/standings/fide_rating_change_test.dart`: nine
  games, rows -3.71, none, -3.51, +0.04, +0.88, 0, +1.73, -3.80, +5.62,
  total -3.
- **Known limits.** `get_for_you_top_games` rows and the row the board
  hydrates (`getGameWithPGN`) carry no section fields, so a card that falls
  back to them rates with the event label, or with none. A section whose own
  text is simply wrong and whose name says nothing (ten-minute games under
  `45 min + 30 sec`) follows its text, and one cloned with its clock,
  `fideTC` and PGN tag together (Bangkok Summer Open 2026 | Rapid, played at
  10+2 under `3+2`) follows them. A walkover with no move and no
  `Termination` is rated, and the Combined and mixed-format totals still
  leave every no-move result out (`isScorecardRatedGame`) while the rows of a
  single-format card rate it.
- **Three copies, one rule.** Desktop and app.chessever.com
  (`chessever_frontend_desktop` 22.59.0) carry `fide_time_control_pool.dart`
  byte for byte and their own `fide_rating_change.dart`; chessever.com
  (`chessever_web_frontend` 0.46.0) ports both to
  `src/broadcast/lib/fide-time-control-pool.ts` and `fide-rating-change.ts`,
  with test tables twinned case for case. Change one, change all three.
  Builds older than these (phone before 39.11.0) still read the event label,
  and are right only once the data hub
  (`chessever_data_hub_monorepo/models/group_broadcast.py`) stops misreading
  the clock and the stored labels are corrected.

## Games tab round order: newest real round on top (40.5.8)

Turkish Championship 2026 (tour `iSldnVU7`, 13 Dec): the Games tab opened on
an "Other pairings" row of old tiebreaks with the live Final below it. Its
tiebreaks were named "<Stage> | Eşitlik Bozma Maçları", the parser did not
read them, and that row took the Final's empty 16:00 tiebreak slot as its time.
The contract, in `round_ordering.dart` (`sortRoundsForDisplay`), which the
Games tab, the round picker and Combined all go through:

- **Newest real round on top.** Started rounds sort newest first by start;
  the next round is pinned above them only once everything started is played.
- **A knockout stage row's time is `knockoutStageSortTime`:** the latest of
  its rounds that has games, else its first scheduled round. Never the latest
  slot of the stage, the tour's last day, or a creation time.
- **Every round comparison is `compareRoundsByStart`** (Games tab, round
  picker, For You, Combined; the watch mirrors it): a live round leads, and a
  round with no time sorts last in both directions. Never flip a whole
  comparison for newest-first; that lifted undated rounds to the top. A
  round with games but no start takes its boards' time first.
- **A round with no games and no start never moves a real round.** It sorts
  last whatever its status; the round picker drops the `created_at` fallback
  for it (`roundEventDate`). A live round keeps the top before its boards load.
- **A known stage before a pipe is the stage**, whatever the leg after it is
  called, in any language (`resolveLogicalKnockoutStage`). Never add a word
  list per language. A bare leg before the pipe ("Tiebreak 1 | Game 2")
  is no stage, and a round with no stage, no games and no start opens no row
  or bracket column. Named future stages without games stay (SCC).
- **The knockout rule is one rule with desktop and app.chessever.com**
  (`chessever_frontend_desktop` 23.6.14, 0bf8ce8c): the stage parser, the
  bracket's Final / Third place split, the untangled bracket columns, the
  fit-to-width opening camera (never below 0.72x) and the game order inside a
  match. Change one, change both, each with
  `test/screens/tour_detail/bracket/turkish_championship_2026_test.dart`.
- The regression is `test/tour_detail_knockout_stage_order_test.dart`, with
  this event's rounds and the four stray null-start rounds it carried.

## Knockout round names: every language, one corpus (40.5.11)

The shared contract is `_hubs/chessever/contracts/knockout-round-names-contract.md`;
desktop/app.chessever.com and chessever.com implement it too. The parser is
`lib/screens/tour_detail/bracket/utils/knockout_round_name.dart` (pure Dart);
`resolveLogicalKnockoutStage` reads it first.

- **Never English-only.** Names are folded (diacritics, `ё`, case) and split at
  `|`, `:`, a spaced dash, an en/em dash and a `.` before a word. Stage and leg
  words cover EN/TR/ES/PT/FR/DE/IT/RU and abbreviations (QF, SF, R1, 1/4).
  Extend the vocabulary there, never with a per-event special case.
- **Never "Other pairings".** An unknown prefix before a separator is a stage
  of its own, labelled as written. A bare leg ("Armageddon", "Tiebreak 1 |
  Game 2") joins a stage: in the bracket the one its players met in, else
  (and in the Games tab) the one whose time window holds it. A round with no
  stage, no games and no start opens nothing.
- **Double elimination** (Upper/Lower, Winners/Losers, Grand Final Reset) is
  one stage per lane, and the Bracket tab shows a stage list
  (`KnockoutBracket.isStageList`), never a broken tree.
- **Game order in a match** (`[Round "A.B"]`, contract §5): within one
  match, when A varies across its games, A is the game: it orders and labels
  them ("Game 6 · Tiebreak"). Only when A is the same for all of them is B
  the game (chess.com match files: SCC `04.01` ... `04.21`, Women's SCC `2.1`
  ... `2.14`). This holds in the bracket, the match sheet, the Games tab and
  match play.
- **The corpus** `test/fixtures/knockout_round_names_corpus.json` (111 cases,
  the `semantics` block defines every field) is byte-identical in all three
  repos and in the hub's contracts folder. A grand final reset is the leg
  kind `reset` (a stage of its own, `reset:finals`); a custom stage's key is
  its folded prefix (`group-a`); `legIndex` is the game number first. Change
  it everywhere at once; `test/knockout_round_names_corpus_test.dart` runs the
  real parser, stage resolution, ordering and Games-tab grouping over it.

## Combined categories: three copies, one rule

Combined (every category of an event in one Games list) lives in three repos:
here (`lib/screens/tour_detail/combined/combined_round_sections.dart`), in
`chessever_frontend_desktop` (`lib/desktop/combined/combined_round_sections.dart`,
which is also app.chessever.com) and in `chessever_web_frontend`
(`src/broadcast/lib/combined-event.ts`). Change one, change all three, each
with its tests.

- **Combined never invents a round order.** Each category's rounds go through
  that platform's own single-category order (here
  `selectGamesTourDisplayRounds`): the next round on top once the latest one
  is fully played, played rounds latest first, the other future rounds below.
- **One round card** is the same round name on the same UTC day across
  categories (`combinedRoundKey`), strongest category first inside it.
- **Blocks never interleave.** Categories that share no round are separate
  blocks: in play first, then finished, then not started.
- **No dialog asks to combine** on entering an event. It was removed twice
  (38.6.15, 38.10.1); do not bring it back.
- Check any change against real data: Total Chess World Championship Tour
  Pilot 2026 has Groups A-D, a Blitz Tiebreak that reuses "Round 1-9" the day
  before, and an organizer "Combined" mirror section.

### Combined standings (phone only so far)

Combined also changes the Standings tab, and a team event's Players tab
(38.11.7, `combined/combined_standings.dart`). Desktop and chessever.com do
not have this yet; when they get it, the rules below are the rule.

- **Tables are never added up across categories.** Groups, Open/Women and
  knockout stages are separate competitions, and a rapid plus blitz total
  needs weights the feed does not carry. Each category keeps its own table,
  ranked on its own, under a pinned header that folds it.
- **Sections follow the picker's order** (`CombinedCategory.order`), not the
  Games list's strongest-first order: Group A reads before Group B.
- **Pages of one board-paginated tournament are one table** ("Boards 1-100",
  "Boards 101-200"), as in the single-category tab. A team category shows its
  team table on Standings and its players on Players. An organizer's mirror
  section and a category with nothing to rank are left out.
- **A row of a category other than the selected one must name its own.**
  Most standings providers describe the selected tour. The Combined list
  reads the `category*` families (`categoryStandingsProvider`,
  `categoryTeamStandingsProvider`, `categoryTeamMatchesProvider`,
  `categoryGamesProvider`) and wraps each section in `StandingsCategoryScope`,
  which `openPlayerScoreCard` and `TeamStandingRow` look up. Anything new
  opened from a standings row goes through them, or it comes up empty for
  every category but one.
- **A team opened from another category is scoped by identity**
  (`selectedTeamCategoryProvider` holds the exact team it was set for). Open
  and Women both field "India"; never match that scope by team name.

## Match-play knockouts: three copies, one rule

Home previews in mobile Today and desktop/app.chessever.com For You share
`public.get_for_you_top_games`, maintained by this repository's migrations.
It locks one category and round, then ranks actively played games before
board number and applies the preview limit. A stage can accumulate dozens of
finished games before its next live game; never take the first board numbers
and try to sort them in the client. Regression fixtures are in
`supabase/tests/for_you_live_board_preview.sql` (temporary tables, rolled back).

Speed Chess Championship (tour `fqCjSUpE`) puts every match of a stage in one
round file. Game 1 of each match exists from the start as a 0-move `*` shell,
games are appended for a month, one match a day. The same rule holds on phone
(here), web (`src/broadcast/components/knockout.ts` in chessever_web_frontend),
desktop (`lib/desktop/knockout/match_play.dart` in chessever_frontend_desktop,
also app.chessever.com) and notifications. Change one, change all.

- **The gate is per match.** A source round is match play when it belongs to a
  knockout event and one unordered player pair has 2+ games in it
  (`KnockoutMatchDetector.isMatchPlayRound`). A match gets the match-play
  presentation when every one of its games sits in such a round
  (`matchPlayMatchKeys`): every match of an SCC round file, every match of
  Women's SCC (`QfveGZSJ`, a round per match). A match with legs in rounds of
  their own stays legacy even when its tiebreak games share one Lichess
  `Round N.Tiebreaks` round, and so does the rest of that stage (Dutch
  Championship `weYdpnGl`). A stage with no match-play match, and Swiss, team,
  Combined and player views, render byte for byte as before.
- **Identity.** A match is the unordered pair of FIDE ids, else the
  order-independent name key. A game's place in its match comes from the PGN
  `[Round]` tag (`S.NN` → NN, `S.SET.G` → (SET, G)), then `board_nr`
  ascending, then game id. The tag is trusted only when every indexed game of
  the match shares one stage S and no two claim one game: Lichess writes
  round.board in the same shape (`5.3`, `9.1`). `board_nr` alone never
  identifies a game: the ingest renumbers it every cycle and chess.com inserts
  games mid-file. Ignore `[Board]`. Lean rows defer finished games' PGN; then
  finished games come first (by last move time), the game in play, then
  shells.
- **Side A** is White of the match's first game (the higher seed). A stays
  left on every card, on top in the header and at the bottom of every board,
  whatever the score. Cards therefore mark each player's colour.
- **Full round.** Gate, side A, score and order read the whole round, never a
  filtered or paged subset: in search mode `gamesTourGroupedProvider` also
  groups the whole tour (`fullGamesByRound`) and the hits only pick the rows.
- **Live** means a game with a move that is not finished. A match of 0-move
  shells is not started: no live accent. A played match's activity time is
  the later of its latest move and the `starts_at` of a source round that
  holds that match alone (Women's SCC games carry only their game day); a
  round shared by several matches is never a match's time.
- **Order.** Live matches first in bracket order (they must not swap on every
  move), then played matches by latest activity, then unstarted matches by
  published kickoff with unknown dates last, breaking ties in bracket order
  (game-1 board, then a round of its own's start). Inside a
  match: the game in play, finished games newest first, shells last in game
  order.
- **Match header dates are kickoffs, not recency.** Read the exact round and
  unordered FIDE pair from `tours.info.matchSchedule`, otherwise a source
  round that holds that match alone. Shared stage dates and last-move stamps
  never become kickoff labels. Unknown dates stay unset. Future match cards
  follow all played matches, dated kickoffs first in ascending order; bracket
  order breaks ties. Activity still orders matches that have been played.
- **A completed stage row** (24 hours after the round file's start) stays
  open only while a match-play match in it is unplayed or being played, and
  then merges only those matches' boards; a stale shell beside a decided match
  stays hidden (`namedPairingPolicyForKnockoutStage`).
- **Notifications** follow the same rule in `onesignal-dispatch`: see
  "Notifications in match-play knockout rounds" below (`match_play.ts`). A
  0-move board is never announced as live.
- **Time-control segments** (SCC 5+1, then 3+1, then 1+1; any match that
  changes clocks between games, 40.6.6). The rule is
  `lib/utils/match_time_control_segments.dart`, pure Dart with no imports and
  byte for byte the desktop copy (`chessever_frontend_desktop` 23.14.11): a
  match's played games, game 1 first, cut into runs by their PGN
  `TimeControl` tag, each scored for side A and side B. It is active only with
  2+ runs and no clock coming back; a played game with an unknown clock turns
  it off, and shells are skipped. There is no clock column and lean rows defer
  PGN, so `games_tour/utils/match_time_controls.dart` reads the tag from a
  row's inline PGN, else once per played game of a match on screen (one
  request per match), and keeps it for the session. The match header adds one
  line of segments; card rows open each run with a quiet divider (icon,
  clock, segment score), newest run first. The two-board grid shows only the
  header line (a grid row can straddle two runs). No Spoilers keeps the
  clocks and drops the scores. Nothing changes for a one-clock match.
  Fixture `test/fixtures/scc_2026_r16_caruana_sindarov.json` (3/3/2.5 vs
  4/5/4.5), shared with desktop; tests `test/utils/match_time_control_segments_test.dart`
  and `test/match_time_control_segments_view_test.dart`.
- **Segment scorecard typography (40.8.3, same spec as desktop).** One type
  scale, InterDisplay, tabular figures: main score `textSmBold` 14/w700
  (`matchScoreTextStyle`), segment score `textXsBold` 12/w700
  (`matchSegmentScoreTextStyle`), clock label `textXxsMedium` 11/w500 in
  `textSecondary` with the tempo icon at the label size on its baseline. Each
  side of a segment score uses `matchScoreColor` (leader `accentText`, trailer
  `danger`, level `textPrimary`), the dash `textSecondary`; the header's main
  and set scores use the same helper. No pill: segments sit 6 pt inset with a
  1 px `divider` hairline and 6 pt either side; only the live segment gets a
  `textPrimary` wash (8% dark, 6% light). Each line is exactly the 40.6.6
  caption line (`matchSegmentStripHeight`), so the header keeps its
  pre-redesign height; segments that do not fit wrap into even columns. The
  game-list divider uses the same label and score styles. Proofs and the
  height assertion: `test/match_time_control_segments_preview_test.dart`.

## Consultation pairs: four copies, one rule

Written 2026-11-30 for London Chess Classic 2026: Pro Biz Cup (tour
`y4zMp0Kj`). Each side of each board is a PAIR (a pro and a business partner)
playing one board together. The feed gives one string per side
(`GM Nihal Sarin & Etan IIfeld`) with no FIDE id, title, federation or rating;
`tours.info.consultationPairs` names the members.

- **Additive only.** Every pair behaviour is gated on one thing: the tour's
  `info.consultationPairs` holds a valid entry whose `side` equals the side's
  name (trimmed, case-insensitive). No map, no match or a malformed map
  renders and behaves exactly as before. Never split a name on " & " by
  itself: team names like `BOSNIA & HERZEGOVINA1` exist.
- **The side string stays the identity** everywhere: standings rows,
  scorecard ids and share links, favourites, score lookups, search, My Space
  pins. `PlayerCard.pair` is optional display data; never put a member's FIDE
  id on the side's `PlayerCard`/`PlayerStandingModel`.
- **Parsing** (`lib/utils/consultation_pairs.dart`, pure Dart so desktop
  carries a byte-identical copy): a list, else no pairs; an entry needs a
  non-empty `side` and 2+ members with a non-empty `name`; invalid entries are
  skipped; the first valid entry for a key wins. Member `title` upper-cased
  (empty is null), `fideId` a positive integer (number or numeric string),
  `fed` three upper-case letters, `short` an optional short-name override.
  Short name: `short`, else the last token of `name`. Short label
  "Sarin & Ilfeld"; full label "GM Nihal Sarin & Etan Ilfeld".
- **How a game finds its pair.** `Tour.fromJson` records each tour's pairs in
  `ConsultationPairRegistry` (`lib/utils/consultation_pair_registry.dart`).
  Game lists build `GamesTourModel`s in a background isolate where that
  registry is empty, so widgets resolve the pair at render time
  (`watchConsultationPair` / `resolveConsultationPair`, by the game's
  `tourId`) and rebuild through `consultationPairsRevisionProvider` when the
  tour arrives later. A tour without pairs never bumps it.
- **Display.** Every member is shown with their own title (the surface's
  title style) and flag: `ConsultationPairLine` / `ConsultationPairAvatar` in
  `lib/widgets/consultation_pair_label.dart`. Cards and rows: "GM Sarin &
  Ilfeld", and only the last member gives way (the surface's own fade or
  ellipsis). Focused board bar and scorecard header: full names when they fit.
  List card and standings row: one member per line. Avatar: first member's
  photo by FIDE id, the second set into its corner; initials per member.
- **Taps.** A member name opens the PAIR's scorecard, exactly as the side's
  name does today. Profiles are per member, by that member's FIDE id: the
  name long-press menu and the scorecard's profile buttons. A member without a
  FIDE id gets no profile action.
- **No by-name lookups for a pair side**, gated on the side's OWN tour: the
  scorecard resolves the pair for its tour (`_scorecardConsultationPair`),
  then skips `backfilledStandingPlayerProvider`
  (`watchBackfilledStandingPlayer`) and asks `allRatingsProvider` with
  `searchByName: false`. The providers themselves read no registry, so the
  same string in a tour without pairs is looked up exactly as before.
  `ConsultationPairRegistry.isPairSide` is not tour-scoped: a pre-check only,
  never a gate on its own.
- **Ratings:** the side's own rating shows where a side rating shows today.
  Never invent a pair rating from member ratings.
- **Surname slots that know the game's tour** read the pair short label
  ("Sarin & Ilfeld"): the game chip and game pin title, the Feed hub caption
  (`hubFeedCaption`), the Feed result line (`feedResultDetail`), the Feed
  favourite/streak signal header (full label roomy, short label compact) and
  the streak game pin title.
- **Known gaps (contract not met yet):** these run the side string through a
  last-word surname helper, so a pair side shows only the partner's last
  word, with the feed's spelling ("IIfeld"), and the pro is hidden:
  - any surface above for a tour this app has not parsed yet (the registry
    is filled only by `Tour.fromJson`), e.g. For You / Feed cards of a pair
    tour that was never opened;
  - a pair side pinned as a PLAYER (`spaceSurname` in the My Space player
    strip and Search recents `SearchRecentTile`): a player pin carries no
    tour id.
  The My Space streak tile (`space_tile_content._surname`) keeps the stored
  name whole; a pair side has no FIDE id, so it has no streak row.

Copies of one rule: here `lib/utils/consultation_pairs.dart` (+ tests
`test/utils/consultation_pairs_test.dart`,
`test/widgets/consultation_pair_rendering_test.dart`, fixture
`test/fixtures/consultation_pairs_y4zMp0Kj.json`), desktop and
app.chessever.com `chessever_frontend_desktop/lib/utils/consultation_pairs.dart`,
web `chessever_web_frontend/src/broadcast/lib/consultation-pairs.ts`. The data
hub preserves `consultationPairs` across feed writes and never writes it.
Change one, change all, each with the Pro Biz Cup fixture.

## Feed Shorts: warm players, never a web view per page

A Short in Feed plays in one of at most three YouTube players the Feed screen
holds (`FeedShortPlayers`, `lib/screens/feed/widgets/feed_short_player.dart`).
Its page (`FeedShortPage`) owns no web view. Before 39.9.0 each page made its
own and dropped it the moment it was left, so every Short opened black and
loaded again on the way back up.

- **Which Shorts hold a player** is `feedShortsNear`: the page in view, the
  next, the last, then further on. Only the Short in view plays, and only
  while Feed is seen (`FeedShortPlayers.seen`, set in `_syncSeen` without
  waiting for a frame: in the background there is none).
- **One page, many Shorts.** A player's page takes one Short after another
  (`window.chessShort(id, on, sound)`). Never load a page per Short.
- **An order is given once.** The same order again would start a Short the
  viewer paused; the player and its page both drop a repeat.
- **The player is visible before autoplay.** Incoming Shorts show their
  unaltered previews and source links. When the swipe settles, mount the
  uncovered player and check its visible area after paint before sending the
  play order. Cued neighbours keep their controllers without mounting
  platform views. The outgoing player stays mounted briefly as it slides away.
- **YouTube handles the player UI.** Use its documented `controls=0` option.
  Keep the dock, app gestures, and loading UI out of the player. Taps go to the
  embed and YouTube links retain their destination. The WebView referrer uses
  the installed app's package or bundle ID.
- **Autoplay is the page's own job.** Its script asks again when a play is not
  taken, plays muted when sound is refused, then asks for the sound back.
  `test/feed_short_page_script_test.dart` runs that script under Node against
  a stand-in for YouTube's player; change the script and that test together.
- **Feed's record of Shorts is unchanged:** `noteShortVisible` on reaching the
  page, `noteShortOpened` after four seconds of playing in view, once per
  page. Which cards come and in what order is the server's; nothing here
  touches it.
- Covers are `i.ytimg.com/vi/<id>/oar2.jpg` (upright), `hqdefault.jpg` when
  that is missing. The feed's own `thumbnailUrl` is empty today: YouTube's RSS
  names `i1`-`i4.ytimg.com`, which the ingest (`chessever-admin-portal`
  `worker/youtube-shorts.ts`) and `FeedShort.fromJson` both refuse.

## A scroll inside a Feed page hands its drag to the pages

A scrollable inside a Feed page wins every vertical drag that starts on it,
so one with nowhere to go holds the finger and the Feed does not turn. Wrap
it in `ScrollDragHandoff` (`lib/widgets/scroll_drag_handoff.dart`):
the same drag carries on on the PageView. A short window's post
(`FeedPageViewport`) and the collection card's annotation use it. Until
39.9.0 the collection card's lower half, the annotation's room down to the
two buttons, did not turn the Feed.

## The engine lines and the panel under them are one page (40.4.2)

Whenever engine lines show (Stockfish, Toby or Both, every layout), they and
the notation or explorer under them scroll as one page
(`EngineAnalysisPage`, `lib/screens/chessboard/widgets/engine_analysis_page.dart`,
key `board-engine-scroll`). A vertical drag on the lines slides them up out
of the way, the panel grows into their room, and the rest of the drag goes on
in the panel's list (`ScrollDragHandoff.target`, `visibleVerticalScrollableIn`).
Lines taller than their room (`engineCap`) scroll inside it first. A pull-down
at the top of the notation or explorer list brings the lines back: both lists
hand their leading edge to the page when they sit inside one (notation:
`NotationScrollView`; explorer: `LeadingEdgeClampingScrollPhysics` plus
`ScrollDragHandoff(leadingEdgeOnly: true)`, which keeps the iOS bounce at the
bottom). The board never moves.

- 39.35.1 to 40.4.1 kept the lines in their own scroll that passed every drag
  to the list beside it. The explorer runs under the bottom bar, so a drag on
  the Toby rows moved rows nobody could see and the lines never made way.
- A new vertical scroll inside the lines must pass on what it cannot use, or
  it swallows the page's drag: line cards use `_CardNotationScroll`.
- The page's offset is not kept (`keepScrollOffset: false`): a game opened
  again shows its lines.
- Tests: `test/engine_analysis_page_test.dart`, and "a drag on the Toby rows
  scrolls the page" in `test/board_toby_compact_widget_test.dart`.

## Prep and My Games downloads are import jobs (40.5.15)

Contract: `_hubs/chessever/contracts/import-progress-contract.md`; desktop and
app.chessever.com implement the same.

- **The four core files in `lib/services/import_jobs/`** (`import_job_model`,
  `import_progress_copy`, `import_eta`, `pgn_stream_splitter`) and their tests
  in `test/import_jobs/core/` are copied verbatim from the hub's
  `import-progress-core/`. Never edit them here and never run `dart format`
  on them: `shared_core_checksum_test.dart` pins `SHA256SUMS`. A change goes
  to the hub folder first.
- `importJobsProvider` (`import_jobs_provider.dart`) owns every visible
  download, persisted to `prep/jobs.json`; `PrepSyncController` reports to it.
  Background freshness refreshes stay invisible (no job).
- Online downloads stream (`openExternalPlayerGamesPgn`) into a long-lived
  writer isolate (`PrepStreamWriter`): batches of 1,000 games, each flushed
  before the cursor is written. A resume with the same ETag skips by count;
  another ETag reads again and dedupe drops what is stored. A changed
  selection is staged (`<file>.next.pgn`). The opening index never reads past
  a streaming file's last batch (`PrepCommittedLengths`, `maxBytes`).
- `finish_prep_download` waits for its row's `register`; its `false` means the
  server push is queued, so the phone posts no notification of its own.
- iOS background grace: `com.chessever/background_grace` in `AppDelegate`,
  `BackgroundGrace` in Dart, gated on the native build number
  (`kBackgroundGraceFirstBuild`) so a Shorebird patch on an older binary never
  calls it. Off with `CHESSEVER_BACKGROUND_GRACE=false`.
- **S1 is live (2026-12-14):** `20261214120000_prep_download_lease.sql` is
  applied to production (lease, months columns, `games_known`, and the fix for
  `finish_prep_download`, which had failed every call with 42883 since
  20261209120000), and `onesignal-dispatch` v159 sends "ready to download" /
  "No games matched". Rollback SQL:
  `docs/import-progress/prep_download_lease_rollback.sql`. `prep-download-check`
  with months is committed but not deployed yet; the live one keeps working
  against the new `touch_prep_download_progress` (its 3 named arguments
  resolve to the 5-argument form).

## Repertoire syncs on the account (40.3.1)

Saved openings, positions, the star and the feed filters are kept per
account in `public.repertoire_entries` and `public.repertoire_settings`
(migration `20261211120000_repertoire_sync.sql`), in step with desktop and
app.chessever.com. Contract:
`_hubs/chessever/contracts/repertoire-sync-contract.md`.

- **Last write wins per row** by the client's `updated_at`; the triggers skip
  an update that is not newer (a tie keeps the stored row) and clamp clocks
  more than 5 minutes ahead. A removal is a tombstone (`deleted_at`); clients
  have no delete grant.
- **The push subscription is derived**, not written: `repertoire_sync_alerts`
  rebuilds `repertoire_alerts` from the live rows after every change, once the
  account has a settings row. A synced account never calls
  `set_repertoire_alerts` (older builds still do; the next synced change
  replaces their write).
- **Phone side**: rules in `repertoire_sync_ledger.dart` (pure), engine in
  `repertoire_sync.dart`, run from the home shell. The local lists stay in
  `my_repertoire_v1:<uid>` / `my_repertoire_positions_v1:<uid>`; sync state
  in `my_repertoire_sync_v1:<uid>`. Sync is on only for a non-anonymous
  account with Supabase initialised, so tests without an override keep the
  legacy alert path.
- **First sync of an account on a device never removes anything**: local and
  guest entries join the server's, the stronger star stays. Guest scopes
  (signed out, anonymous) are listed in `my_repertoire_guest_scopes_v1` and
  adopted by the first account signed in.
- Tests: `test/repertoire_sync_test.dart` (two devices over a fake server
  with the migration's rules).

## Repertoire: games by position (39.35.0)

A saved position, or a saved named line, matches a game when the game's
mainline passes through that position. A family (an ECO range) matches by its
codes. A position key is the first four FEN fields, with the en passant square
only when an en passant capture is legal. Two sources, one rule:

- **Cloud, live and the last 90 days**: `public.game_position_index`, one row
  per `games` row (migrations `20261208120000`, `20261208120100`,
  `20261208120200`). Settled games keep their keys in `position_keys` (GIN,
  with `game_day`); a game in play keeps them in `live_keys`, which no index
  covers, so a move is a HOT update. The edge function `index-game-positions`
  writes it; three pg_cron jobs start it through `kick_index_game_positions`
  (live every minute, backfill every two, sweep every ten) only when there is
  work.
- **Gamebase, history**: `GET /api/game-position/fen/games` with no date, or
  with `onDate` / `dateFrom` / `dateTo` (gamebase 1.25.0). Builds 39.31.7 to
  39.34.1 send `onDate` and require `status: 'success'`, `metadata.onDate`
  equal to the day sent, `metadata.pageNumber` and a boolean
  `metadata.hasMore`. Never change those.

Rules:

- **The app reads `repertoire_games` and `repertoire_newest_day`** through
  `_applyCurrentSmartEventPredicates`, the chain every smart event uses. Every
  column a request filters or orders on must also be in its `select=`:
  PostgREST builds the result of a function from the selected columns only and
  answers 42703 otherwise.
- **No build may be worse than 39.34.1.** When the server rejects the reads
  (`repertoireRpcRejected`: `PGRST202`, `PGRST100`, `PGRST200`, `PGRST203`,
  `42703`, or a `42883` naming one of the two functions), the feed reads by
  ECO code alone and asks again after ten minutes. A named line also sends its
  codes as `p_unindexed_eco_codes`, so a game with no `ok` index row is found
  as before. The off switch is in the header of `20261208120200`: replace both
  bodies with one that raises `42883`. Never `REVOKE`: 42501 is shown as an
  error.
- **Keys must be the same in three libraries**: dartchess (the app,
  `repertoirePositionKey`), chessops (the edge function, `positions.ts`) and
  chess.js (gamebase). `fixtures/dartchess_keys.json` pins the first two
  (`positions_test.ts`, `test/repertoire_position_keys_fixture_test.dart`).
  When the keys a PGN produces change, raise `INDEX_VERSION` in `positions.ts`
  and `game_position_index_version()` together, in a new migration.
- **A function that reads `games` by its arguments is never `language sql`.**
  A SQL function is planned without the argument values: "moved in the last 30
  minutes" was taken for a third of `games`, and the read did not finish in
  45 s on production. Use plpgsql with `set plan_cache_mode =
  force_custom_plan`, or `EXECUTE ... USING` (38 ms for the same read).
  A value behind a sub-select (`= any(array(select ...))`) is hidden from the
  planner the same way: put it in a variable first. On the GIN index a day
  list is a filter the planner may leave out of the index condition, so
  `repertoire_games` joins each day as an equality.
- **Rehearse SQL on production inside `begin; ... rollback;`** before applying
  it (that is how the 45 s plan was found; scratch PostgreSQL 16 with small
  tables passed). End the script with `raise exception` carrying the results:
  nothing persists.
- **Never hold a pg_net request open.** pg_net reads no further request until
  its batch has answered, so one slow answer delays every push. The function
  answers 202 and works in `EdgeRuntime.waitUntil`; the kick's timeout is 5 s.
- Nothing on `public.games` changes (no column, index, trigger or foreign
  key), and nothing is deleted: the row of a deleted game is overwritten as
  an `orphan`.
- Pause the indexer with `select cron.alter_job(jobid, active := false) from
  cron.job where jobname like 'index-game-positions-%';`. After more than two
  days paused, post `{"mode":"sweep","floorDays":30}` once.
- **Gamebase day windows** read 21 partial date indexes on `game_position`
  kept right by the trigger `game_position_date_sync`
  (`sql/repertoire-position-window-indexes.sql` in gamebase, run by hand). Do
  not drop either. Kill switches: `EXPLORER_GAMES_WINDOW_DATE_INDEX=false`,
  `EXPLORER_GAMES_WINDOW_WALK=false`. A gamebase deploy answers 503 for about
  a minute while its containers swap.
- Tests: `deno test --allow-read --allow-env --allow-net=registry.npmjs.org
  supabase/functions/index-game-positions/`;
  `supabase/tests/game_position_index.sql` in a scratch PostgreSQL only (it
  applies the three migrations itself); `flutter test --no-pub` on
  `test/repertoire_*_test.dart`, `test/my_repertoire_flow_test.dart` and
  `test/smart_event_loading_test.dart`.

## Commits and delivery

- Commit completed changes on `stable` after validation, including the required
  version bump when shipped code changes.
- Push `stable` when the user asks to push, merge, or ship. Open a PR only when
  the user deliberately asks for one; it must target `stable`.
- Exclude credentials and local environment configuration, and preserve unrelated working-tree changes.


### Confirmed match finals before the next pairing exists

`tours.info.matchPlayBracket` carries `seeds` (one `roundId` plus `fideIds`,
an ordered array of player pairs) and `results` (one `roundId`, `fideIds`,
`scores` in that identity order, `gameCount`, `winnerFideId`, and source audit
fields `sourceUrl`/`finishedAt`). A confirmed final must match the entire
loaded match's identities, terminal game count and aggregate score. Duplicate
records, partial reads, new games or corrected results invalidate it. A pause
between games is never a finalization signal. This metadata is written only
from a confirmed organizer result, not inferred from a score lead.

A validated complete seed order reserves the entire future tree immediately,
with TBD opponents and pale arrows. Published pairings fill their reserved
slots without shifting the tree; conflicting pairings are never guessed into
a slot. Planned routes are separate from winner evidence. Semifinals feed the
final directly; third place sits below the final and takes semifinal losers
through dashed arrows. Projected cards are view-only: no fake game rows,
scores, live status or board navigation. Match finals are independent of the
rest of a shared stage. Keep this contract and its SCC 12–8 regression fixture
in all three apps.
