# Chessever Frontend

Flutter phone app (plus tablet and watch companion), its Supabase edge functions and migrations. Sibling repos sit next to this checkout, and cross-repo contracts live in `../_hubs/chessever/contracts/`. chessever.com's front end is `chessever_frontend_desktop`; `chessever_web_frontend` serves its APIs, embeds and pages not yet migrated.

## Verifying

- Do not run `flutter build` or `flutter run` or attach to a running app, even if a hook asks for runtime proof; the owner tests on device, so finish with a clean `flutter analyze` and exact steps for them to check.
- Before a push run `scripts/quick_tests.sh` and nothing else: no full suite, no baseline, no waiting for GitHub. It takes about a minute. Then push; GitHub runs the full suite after every push to `stable`.
- Never run mutation loops or "prove it fails on old code" reruns locally. Reviewers read the diff and run at most one focused file (`scripts/quick_tests.sh <file>`), never full suites locally.
- If your push turns `stable` red, you fix it before your next feature: correct the app, or correct or delete the test. There is no list of known failures.
- Add a test only for a real bug users met, or for logic that costs them money, access or data (payments, sign-in, saved data, links, startup, updates, live games). Put it in an existing file, as plain `test()` without widgets. Never test looks, layout, wording, trivial code or source text. GitHub fails when the suite outgrows its budget; see `docs/ci/tests.md`.
- The `*.sql` files in `supabase/tests` run only in a scratch Postgres, never against a real project.

## Production only

- The test app and its `chessevertest` flavor, `lib/main_test.dart` and test Supabase were retired in October 2026 (leftover files remain; do not use them), so every backend action hits production (`oelbsuggrzyqwzmvidju`); run only what the task asks and ask when a target or destructive step is unclear.
- Deploy edge functions with `supabase functions deploy <slug> --project-ref oelbsuggrzyqwzmvidju --no-verify-jwt` and read `docs/agents/edge-functions.md` first, because the MCP tool, dashboard and Management API default to `verify_jwt = true`, which silently breaks them.
- Rehearse SQL on production inside `begin; ... rollback;` first, because small scratch tables hide bad plans.
- `scripts/billing/` creates real store and Stripe products; run `--apply` only with the owner.
- Older app builds must keep working: stored rows stay readable by them, and rewriting a row never drops a key this build does not know.

## Branches, versions, commits

- This repo is public and the app binary is readable: never commit or compile in a credential, private key or local environment file (dart-defines included); keys with write, send or admin rights live only server-side.
- `stable` is the only working branch, and "main" in the owner's words means `stable`; the git `main` branch is abandoned (its build number is below the stores') and `dev` is only GitHub's stale default PR base.
- Finished work lands on `stable`, with no PR unless asked (a PR targets `stable` explicitly). In a T3 worktree, commit there and push with `git push origin HEAD:stable`. Push only when the owner or the brief asks to push, merge or ship.
- Every commit that changes shipped code bumps `version:` in `pubspec.yaml` by one patch and one build (`40.8.5+4191` to `40.8.6+4192`) and `codeVersion` in `lib/services/code_version.dart` to match, in the same commit, with the version at the end of the subject, e.g. `fix(share): ... (40.8.6).`; docs, tests, CI and tooling commits are exempt.
- `chessever_frontend_desktop` follows the same rule, so logic shared by both repos bumps both.
- Stage explicit paths only (including just the version line of `pubspec.yaml`), because other automation may dirty the tree mid-session.

## Releases

- Shipping: work lands on `stable`, the owner tests it on a phone, then with their yes it goes out as a regular App Store and Google Play release.
- No Shorebird patches, except in an extreme situation or for a fix that is really needed: then with the owner's yes for that exact patch, first on `staging` and tried on a real phone.
- Read `docs/ci/github-actions-release.md` before changing or triggering a release; store builds and Shorebird patches run only from its workflows.
- Dispatching a release, patch, promote or store-products workflow starts it at once with store credentials (there is no approval step), so dispatch one only when the owner asked for it.
- The Apple Watch app ships inside the iPhone app (`watch/README.md`): leave `watch` on in Mobile release, because a public iPhone version without it removes the app from people's watches.
- Never pass `--allow-native-diffs`: a change to `android/`, `ios/`, `watch/apple/`, native plugins or dart-defines ships as a store release.

## Code hazards

- Show transient messages only through `showAppSnack` / `showAppSnackOn`, because a hand-built `SnackBar` with an action never closes on this Flutter and hangs flows awaiting `.closed`.
- Never cache a scaled size (`.f`, `.sp`, `.w`, `.h`, `AppTypography.*`, `ResponsiveHelper.isTablet` and kin) in a static, `late` field or provider, because the window resizes without a restart.
- Local Stockfish is off in debug on purpose; do not flip it or add a bypass (see `docs/agents/stockfish.md`).
- The four core files in `lib/services/import_jobs/` are copied from the hub and pinned by checksum, so never edit or format them here.
- `third_party/chessground` is upstream verbatim plus a marked patch; read its `PATCH.md` before touching it, and its `CLAUDE.md` is upstream's, not ours.

## Area docs

Many of these rules exist in two to four repos; change one copy and you change them all.

- Stockfish, board and card evals: `docs/agents/stockfish.md`
- Edge functions, pushes, stars, live-saved games, gifts: `docs/agents/edge-functions.md`
- Collections, Premium, paid books: `docs/agents/collections.md`
- My Space, Prep profiles, downloads: `docs/agents/my-space-and-prep.md`
- Broadcast clocks and FIDE rating changes: `docs/agents/clocks-and-ratings.md`
- Knockouts, round order, match play, Combined, consultation pairs: `docs/agents/tournament-structure.md`
- Repertoire sync and games by position: `docs/agents/repertoire.md`
- Feed Shorts and nested scroll handoff: `docs/agents/feed-and-scrolling.md`
