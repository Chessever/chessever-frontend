# ChessEver mobile startup and update reliability

**Local audit · 19 December 2026 UTC · Android and iOS · 40.6.11+4176**

| Review point | Result |
|---|---|
| Repository and baseline | `Chessever/chessever-frontend` · `stable` at `8ddee5a0016bcbca3807ef915c77490fe896cac7` |
| Local review branch | `codex/mobile-startup-reliability` · 15 implementation and test commits through `6879497` |
| Core regression run | **524 passed across 28 files**, including **90 new cases**. Baseline was 434 passed across 21 files. |
| Static analysis | 52 scoped files, zero errors or warnings and 15 informational findings. Project-wide analysis still fails on 23 existing errors. |
| Disposition | **Hold for review and physical-device QA.** No remote writes, build, live policy, store, database, migration, message, purchase or release operations. |

## 1. Assessment

The most serious failure was a destructive response to an ordinary SQLite open error. Other paths could indefinitely retain the native or Flutter splash, strand a forced update, or send a pending game to a screen that a retry would replace. These paths were reproducible with local fakes. The branch removes the automatic deletion, gives optional startup work independent lifetimes, and serializes the two update prompts. Normal startup, recovery, store timing and foreground transitions have automated coverage. An actual patched process exiting and re-entering the intended destination is still unverified.

The audit uses the native entry point and the contracts in `AGENTS.md`, `docs/phone_update_reminder.md`, `docs/ci/github-actions-release.md` and the app's pinned SDK sources. No change was made to a policy value, release configuration, entitlement, authentication requirement or native project. The user's local-only branch and release restrictions supersede the repository's usual stable-push and version-bump workflow. The package version and lockfile are unchanged.

## 2. Launch to the first usable screen

Times below are code limits or elapsed **simulated** time in tests. They cannot predict device launch latency. Independent stages can overlap. A Dart timeout stops waiting for a result and cannot cancel an arbitrary native call.

| Stage | Before and after, dependencies, repetition and failure handling |
|---|---|
| Entry and native splash | `main` sends watchOS to its own entry. Phone startup selects flavor, installs the guarded zone, binding, error handlers and image cache, then preserves the native splash. Debug-only environment loading is separate. A first-frame callback warms the local Memorial catalog. |
| Shell mount | Previously decoded pieces before any mount, then awaited Sentry with a 5 s fallback. An SDK callback could also mount after fallback. Now the bound, guarded entry starts the same two optional initializers in parallel and owns the only mount of `ProviderScope → StartupGate`. No timeout or late callback can mount it again. The native splash still covers core setup. |
| Core, serial | Open SQLite first. Slow opens get 2 × 8 s. Then validate the configured Supabase endpoint, read local preferences (3 s, service backs off for 10 s), sanitize the two possible session entries (3 s per invalid entry), and initialize Supabase. Each SDK attempt has 6 s, with one retry if the client is unavailable. No competing auth refresh. SDK local restoration and later token recovery are distinct. E2E authentication is conditional and was never used. |
| Failure or success | Failure removes the native splash and exposes Retry. Only a non-timeout database failure can offer a separately confirmed destructive reset. Repeated taps share the in-flight attempt. On success install post-start services once, lift the splash, and show `MyApp`. Late results from a disposed gate stop before starting services or touching another splash. |
| Parallel background work | Watch companion, one-time legacy preference cleanup, notification plugins, direct push/Firebase, analytics (5 s) and RevenueCat setup (8 s observation, late success allowed) are independent of the initial page. The cleanup reads preferences for up to 3 s and limits each retired cache removal to 500 ms. Initial audio warm-up is at 6 s. Stockfish warm-up or Android net preparation is at 3 s as applicable. No engines or payment SDKs were exercised live. |
| Widget tree | Auth and guest listeners surround the root navigator. `CustomUpgradeAlert` wraps `ShorebirdPatchGate`. The latter may interrupt Splash. The former waits for a completed safe root page. First frame attaches the notification router before processing universal links. PGN and attribution startup wait 250 ms and a foreground frame, independently. Favorites wait 1.1 s, telemetry context and eligible Clarity setup 2 s. |
| Flutter splash | Guest stamping follows the existing anonymous-account rule. Current-event cache read now has 3 s. A cache hit proceeds while refreshing events. On a miss, the actual Current request gets 15 s. Network loss or timeout exposes Retry, with 300 ms of retry feedback. An unrelated public DNS lookup is no longer required. Server/data errors remain with the Events tab. Upcoming, Past and star warm-up stay off the critical path. |
| Routing | Read onboarding (3 s with the existing fallback). Fresh users go to `/onboarding`. Otherwise read current session presence locally (5 s bound), then choose `/home_screen` for a user or guest, or `/auth_screen`. The splash replaces the root stack and only then signals app readiness. Offline Retry and disposed splash screens do not signal readiness. A transiently expired token with an existing session remains the SDK's responsibility. |
| Incoming destinations | Before attachment the router buffers up to eight taps and consumes the newest. Normal inbound destinations wait for readiness and any necessary session. Home drains pending destinations after onboarding or sign-in. The existing pending lifetime is 30 minutes in memory. Some link paths have their own 30 s waits. A fresh process has no guaranteed copy of this queue. |
| Warm entry | Paused/detached marks the engine backgrounded and tears it down where supported. Inactive alone is not an exit. Resume re-arms store and patch checks, retries push, and schedules engine recovery, existing subscription sync and the app-resumed signal after 1.1 s. Only the SDK refreshes auth. Replacement and disposal cancel outstanding waits, timers and root observers. Active native calls and process singletons have separate lifetimes. |

### Baseline by entry path

These observations combine the stable source, its existing tests and the failure fixtures in sections 3 and 4. The stable suite passed because it did not exercise the failures in those fixtures.

| Entry | Stable behavior and boundary to verify |
|---|---|
| Fresh installation | With no Current cache, a public DNS check preceded the event request. A failure could prevent the first onboarding screen. Verify that only the actual request determines connectivity and Retry retains any pending destination. |
| Existing cold installation | Assets and monitoring preceded the shell. A populated Current cache allowed background refresh and offline use. A stuck read could prevent routing. A missing database marker could trigger broad preference cleanup even with valid current data. |
| Signed out, signed in or guest | Stable sampled the session before the data and onboarding waits. A user who had completed onboarding went to Sign In without a session and Home with a session, including anonymous guests. A change during those waits could choose the wrong branch. Verify the final local state and the existing onboarding priority. |
| Warm or resumed | The current stack normally persisted. Foreground work, store and patch evaluations could overlap across successive resumes. Check one live listener, no stale callback, the correct top route and the deferred store check on return to a safe page. |
| Notification | Early taps were buffered until router attachment. Initial reads could be skipped after a partial plugin failure. Failed startup could also signal readiness prematurely. Verify independent retries and a single game pushed over the correct root after recovery. |
| Shared game or tournament | The initial universal link already ran immediately after attachment. PGN and attribution were sequential. The same premature readiness could lose an intended page. Preserve the immediate link path and verify the deferred services can start independently. |

### Update ordering

1. A silent patch stays entirely with the automatic updater. The required gate reads the platform and exact version plus build at launch, resume and Realtime changes. A missing, invalid or unreadable requirement stays silent. Unsupported engines do no work. A sufficient running patch takes no action.
2. For a known requirement, check current and next patch numbers. A download attempt alone never warrants Restart. Missing or interrupted downloads back off at **15, 30, 60, 120, 300, then 600 seconds** while foregrounded. This intentionally continues at the cap. Metadata and native reads have 5 s bounds, the row read has 10 s, and a download is observed for 15 s while its native lock lasts until actual completion.
3. A sufficient patch on disk outranks either store offer, including on a board or editor. This derives from the documented requirement to cover whatever is open and the store's safe-page restriction. Remove only the store route, without snoozing. A pushed game remains beneath Restart. Stack clearing rechecks after 1 s. Withdrawal or an insufficient superseded patch removes the obsolete prompt. Restart requires a tap. Failure gives manual reopen guidance immediately, or after 5 s if the original process remains. No automatic restart.
4. Store checks require a foreground, completed Home browsing section, group event, calendar, library, favorites or player list. A keyboard, modal, gesture, local history, unnamed page, game, editor or unsafe Home tab defers them. Metadata/preferences have 3 s bounds. Store lookup and launch have 20 s bounds. Remote Config's 10 s fetch setting is covered by a 15 s policy wait. The last policy or existing fallback applies on failure. Policy and store reads overlap. Remote fetch remains once per process with live changes.
5. A valid newer offer can be required by the remote or listing minimum, a critical flag or the existing major-version policy. Required offers bypass snooze, disallow dismissal and stay open after redirect. Optional Later and explicit back/barrier dismissal use **72 hours from choice in UTC**. Newer optional versions respect the same deadline. A redirect does not retire it. Installing the target or newer does. Manual checks bypass cooldown while respecting route safety. A foreground timer rechecks at expiry.

## 3. Critical opening and data-loss defects

| ID and local commit | Reproduce with the named fixture | Observed before | Verified after |
|---|---|---|---|
| C1 · `301ddfa` | In `startup_gate_test.dart` answer the SQLite method channel with a temporary open error, then separately never finish open. Pump two 8 s intervals. | The error trace requested open, delete, then open again. A hung open left deletion waiting behind the same lock and no Retry after 16 s. A transient error could destroy local games. | No automatic delete. Retry appeared after the two timeouts. On an ordinary failure cancel the reset confirmation and verify zero deletes. Reset was never executed. |
| C2 · `917a6ed` | In `mobile_launch_test.dart` hold asset preload or the monitoring SDK, invoke the SDK runner after 6 s, throw just after invoking it, or return without invoking it. | A pending preload blocked the shell indefinitely. A slow SDK delayed mount. Timeout plus callback or callback plus throw counted **two** mounts. No callback on successful return counted zero. | Exactly one mount by the first simulated pump, including when either dependency stays pending. This measured mount calls, not a claim that users saw two app trees. |
| C3 · `94a9888` | In `mobile_splash_routing_test.dart` keep the cache read pending and make the real data source fixture available. Separately block the old unrelated DNS check on a fresh install. | No upper bound for the cache read. DNS failure prevented onboarding even when the event service worked. | Cache fallback after 3 s, successful data request, then Home or onboarding. No public DNS probe in the new path. |

## 4. High, medium and low findings and how to reproduce them

Each row identifies a local commit and the inputs for its tests. Run the named file under `test/` using the commands in section 10. Each row groups cases sharing a cause or recovery path. Severity reflects potential impact, not measured frequency. All fixed rows include regression assertions.

| ID · severity · commit | Test file and trigger | Before → after |
|---|---|---|
| H1 · High · `8ea7b85` | `startup_storage_test.dart`. Omit the SQLite marker from a synthetic installation containing current reminder, guest, push owner, purchase and game keys. Store an integer where a session string belongs. | Cleanup selected 11 keys, including current state. The wrong type threw before parsing. → Only `current`, `upcoming` and `past` legacy event lists are eligible. An unreadable session entry is isolated. A valid sibling survives. |
| H2 · High · `ae7ea7f` | `phone_update_reminder_test.dart` and `phone_store_upgrader_test.dart`. Supply non-string reminder data, throwing or stalled preferences, malformed legacy alert time, or absent then valid package metadata. | Mandatory/manual checks could fail, stall or stop retrying. → Invalid records are isolated, unavailable storage defers automatic optional offers, mandatory and manual checks remain eligible, save failure is reported, metadata recovers on next entry. |
| H3 · High · `ae7ea7f` | `phone_store_upgrader_test.dart`. Time out lookup A, finish B, then return A. Give iOS an offer without a listing and simulate false native launch results. | A overwrote B, unusable offers could block the phone, failed redirects appeared successful. → Only the bounded read writes state. No unusable listing. Both platform launch contracts are checked with a fake channel, with retry feedback on failure. |
| H4 · High · `64615ab` | `phone_update_prompt_test.dart`, remote forced update group. Lock during a pending Later save, publish a minimum just before dismissal, finish an older read last, hang a fetch, or end the initial Firebase stream and resume. | A stale result could weaken a newer minimum or dismissal could bypass it. A hung fetch suppressed the default major rule and dead subscriptions missed updates. → The latest policy wins, in-flight actions recheck the lock, stalled loads fall back, resume restores a failed stream. |
| H5 · High · `06b2cb2` | `phone_update_prompt_test.dart`, store and patch together. Try optional and mandatory, each with patch first or store first. Push a game over Restart, withdraw the patch, and return Home. Also interrupt a manual check and preserve an editor draft. | Two update routes existed or the game hid the required button. → One Restart, then the still-eligible store offer only on a safe page. One store lookup per checked entry. The game, draft and reminder record survive in-process. |
| H6 · High · `5c89219` | `shorebird_patch_gate_test.dart`. Fail metadata or Realtime subscription, interrupt or hang download, stall a native read, or fail a known requirement's engine read. | Checks could stay disabled or busy indefinitely. → Launch/resume works without Realtime, metadata recovers, a known requirement uses backoff and policy checks can continue with at most one native download. |
| H7 · High · `5c89219` | Same file. With patch 2 ready, withdraw while engine reads fail, or raise the fixture requirement to 3 with only 2 on disk. | Restart remained locked after withdrawal or advertised an insufficient patch. → Withdrawal closes the exact route independently of disk reads. A higher requirement waits for sufficient on-disk evidence. |
| H8 · High · `c4ba2c0` | Same file, restart recovery. Tap twice with the fake returning true but no exit. Repeat with a never-completing call, false response, withdrawal and a 640 × 320 viewport at 200% text. | True accepted two rapid requests. A hung request left no help. The card overflowed by 64 logical pixels. → One immediate request, manual reopen instructions if still alive after 5 s, cancellable timer, reachable scrollable action. Four simulated cold starts with an applied patch gave one explicit restart and no repeat. |
| H9 · High · `94a9888` | `mobile_splash_routing_test.dart`. Change signed-in state during the onboarding read in both directions. Dispose during the read. Fail a fresh fetch with network loss, wrapped socket failure, or 15 s stall while a synthetic game waits. Retry after recovery. | The old auth snapshot won. Failed/disposed splash could release a waiting destination. A best-effort warm-up swallowed transport loss. → Current presence decides the route. Failed or disposed attempts do not release it. Successful Retry opens the queued board once with Home behind it. Cached offline use remains available. |
| H10 · High · `8dc2920` | `phone_update_prompt_test.dart`, sign-out routing. Evaluate the sign-out decision on Splash, Sign In and Onboarding, with and without Restart, then on a board and Home. | Looking up a descendant route from its parent navigator treated all three protected pages as redirectable. → The observer reads the underlying active page. Sign-out routing also rechecks auth and mounted state after cleanup. Identity and subscription actions are unchanged. |
| H11 · High · `cac2c6d` | `startup_intake_test.dart`. Stall or fail PGN setup, remove the host before the first frame, or cancel during a deferred resume. | Attribution initialization was skipped or held behind a file. A stale host could attach or start listeners. → The live host attaches first, registers universal links directly, then starts independent foreground file and attribution tasks. Teardown cancels outstanding root schedules and removes the focus observer. |
| H12 · High · `6879497` | `direct_push_startup_test.dart`. Fail a middle listener registration, the owner read, the remote launch read or the local launch read, then retry. Feed malformed JSON, wrong shapes and a later valid tap. | Retry duplicated earlier listeners or skipped a launch source after registration was marked ready. Bad payloads threw. → Resume at the unfinished step, retain successful reads, ignore malformed data, and let registration sync and incomplete launch reads retry independently. The five-attempt, 5 s registration budget is preserved. |
| M1 · Medium · `6af62ac` | `foreground_task_scheduler_test.dart`. Replace an inactive delayed task twice or complete an old task while its replacement waits. Cancel while waiting, resume then immediately go inactive, and throw in exit/resume callbacks. | Task 1 ran instead of task 3 or erased it on completion. Cancellation left a listener and a momentary resume ran work while inactive. Errors escaped. → Per-schedule identity, immediate listener removal, foreground-frame recheck and isolated callback failures. |
| M2 · Medium · `5c89219` | `shorebird_patch_gate_test.dart`. Leave a missing patch in the background for a simulated minute and send a row change. Dispose before a policy reply. Burst 20 pause/resume transitions during a pending check. | Four checks and downloads including the launch, a post-disposal download, and stale work. → One initial check and attempt while paused, no post-disposal download, two total checks and one subscription for the burst. |
| M3 · Medium · `c9342c0` | `startup_gate_test.dart`. Complete or fail the core callback after disposal, simulate Supabase timeout and double Retry, throw during optional startup, remove the successful host. | A stale gate could release the splash, a listener survived, and a plugin failure appeared as core startup failure. → No stale removal, one recovery attempt, one active host and zero listeners after teardown. Companion game callbacks use the existing ingress buffer instead of a captured gate ref. |
| M4 · Medium · `917a6ed` and `50e15cc` | `mobile_launch_test.dart` and `startup_piece_cache_test.dart`. Fail the asset manifest, share a failed piece read, evict mid-read and repeat. | The caller handled the failure but a second future threw. The failed asset remained cached. → One observed chain, failed entries can be retried and concurrent success shares one image. The narrow vendored patch is recorded in `third_party/chessground/PATCH.md`. |
| M5 · Medium · `301ddfa` | `startup_gate_test.dart`. Force a database failure on 640 × 320 with text scaled to 200%. | The failure page overflowed by 84 logical pixels. → Scroll to a hit-testable Retry button without overflow. |
| L1 · Low · open | `home_screen_link_landing_test.dart` case O17. Run the Home subset in section 10. | Both revisions complete the game assertions then fail on a pending 50 s Realtime disconnect timer. The fixture advances 30 s on teardown. A temporary copy changing only that advance to 61 s passed. The original test stays with the link owner. |


## 5. Before and after verification

Tests ran locally on Flutter 3.50.3 and Dart 3.14.3 with normal bundled assets. The SDK was obtained from the official archive and its SHA-256 was checked. Enforcing the repository lock failed because this SDK pins `test_api` 0.7.14 while the tracked lock has 0.7.15. Local offline dependency resolution used 0.7.14. The tracked lock and generated unrelated changes were restored before baseline. Both comparisons used that same resolution and `--no-pub`. A preliminary run without assets produced fixture errors and was replaced by an assets-enabled baseline.

| Check | Stable | Local branch |
|---|---|---|
| Relevant tests | 434 of 434 · 21 files · 41 s | 524 of 524 · 28 files · 37 s. Second machine-readable run 524 successes · 38 s |
| Selected analysis | 42 files · 0 errors, 1 warning, 17 info | 52 files · 0 errors, 0 warnings, 15 info |
| Full Flutter analysis | 1,471 diagnostics · 23 errors, 58 warnings, 1,390 info | 1,468 diagnostics · 23 errors, 57 warnings, 1,388 info |
| Supplemental service fixtures | Separate from baseline | 10 of 10, covering expired restored sessions, mock SDK refresh, offline cached inbox and Remote Config failures |
| Additional Home landing and popup subset | 5 of 6, O17 pending timer | Same 5 of 6. With only the temporary teardown advance changed, O17 passed. No edit to the shared test. |

Test-runner durations are wall time for suites. They are **not app performance measurements**. Full analyzer comparison grouped severity, file, rule and message while ignoring line shifts. All 23 errors predate the work, with 15 in vendored chessground tests, six in its example, and two missing Watch replay references in `tool/watch_live_audit.dart`. One unused splash import and three existing deprecation notices disappeared. A new test's Flutter Material import added one SDK deprecation notice. Scoped info items are import deprecations. The vendored formatter also warns that the vendor's development-only `package:lint/package.yaml` is absent from app resolution. Formatting checked unchanged at its declared 100-column width and on all app/test files. `git diff --check` passed.

The failure-first cases used the original control flow with injected callbacks, fake platform channels, in-memory preferences, fake clocks, Riverpod overrides and synthetic navigator stacks. Where the app embedded the operation, the test seam was extracted before changing behavior. The public DNS call was replaced by a fake for the reproduction and removed from the final path. The matrix covers relevant interactions and boundaries, not an exhaustive Cartesian product. No release engine, real application launch, customer session, real notification or live service was used.

## 6. Automated coverage and evidence

| Area | Cases passing in final core run | What was exercised |
|---|---:|---|
| Store policy, adapter, reminder and combined prompts | 109 | No offer, unsupported iOS, malformed responses, optional and minimum/major/critical policies, manual checks, before/exactly/after 72 hours including one microsecond boundaries, new offer during snooze, late responses, simultaneous updates, sheets, games and unsaved text |
| Patch decisions and widget | 36 | Disabled or unavailable engine, absent and unreadable rows, silent and required, propagation, failure, interrupt, withdrawal, higher requirement, navigation, restart feedback, cold starts and lifecycle bursts |
| Launch, storage, splash, intake, guest and foreground | 70 | Fresh, existing, signed out, signed in, auth changes, offline cache, network loss, retries, disposal, scheduler replacement, Stockfish lifecycle and stalled plugins |
| Notification startup, permissions, payloads and inbox | 79 | Retry, deduplication, early and warm callbacks, malformed local taps, permission deferral, guest and owner transitions |
| Existing deep-link notification, route and event regressions | 230 | Shared tournament and game destinations, delayed readiness, auth handoff, newest tap, stack preservation, duplicate and failure cases |

Seven new test files and five extended suites add 90 cases. `test/support/patch_fakes.dart` shares the fake updater and policy between the real gate and combined prompt tests. The primary result excludes the 10 service and six additional Home/popup cases to keep the baseline comparison clear.

Local machine evidence is in `/workspace/scratch/audit`. `runs` records invocation, status and elapsed time. `baseline-assets.log`, `final-tests-run.log` and `replay-final.log` cover the two revisions. `test-counts.json` holds per-file totals. Compare `baseline-project.log` with `final-project.log`. These workspace logs are untracked. The cases, conditions, commits and commands in this report are the review record.

## 7. Local commits and reproducible failure checkpoints

The labels below identify representative local logs with the `.log` suffix omitted. Earlier failed fixtures or exploratory runs are superseded by the listed reproductions. The same scenario assertions are in the final regression run.

| Commit | Work | Failing fixture → passing check |
|---|---|---|
| `ae7ea7f` | Store lookup, listing, metadata and reminder storage | `red-store`, `red-metadata3` → `green-store`, `green-store-url` |
| `64615ab` | Live mandatory policy races | `red-policy-all` → `green-policy` |
| `301ddfa` | SQLite recovery and accessible failure UI | `red-startup-db2`, `red-db-manual`, `red-retry-layout` → `green-db-layout` |
| `8ea7b85` | Preference cleanup and corrupt sessions | `red-storage-types` → `green-storage` |
| `06b2cb2` | Patch and store serialization | `red-combined` → `green-combined2` |
| `5c89219` | Patch recovery, stale replies and lifecycle | `red-gate-replay` → `green-gate-replay` |
| `c4ba2c0` | Restart feedback and accessibility | `red-restart` → `green-restart-final` |
| `917a6ed` | One shell mount and shared preload completion | `red-launch` → `green-launch2` |
| `50e15cc` | Vendored cache recovery | `red-piece` → `green-piece2` |
| `6af62ac` | Keyed task and listener lifetime | `red-foreground` → `green-foreground` |
| `c9342c0` | Gate ownership and optional initialization | `red-gate-lifetime2` → `green-lifetime` |
| `cac2c6d` | File and attribution startup isolation | `red-intake2` → `green-intake` |
| `94a9888` | Readiness, cache fallback and auth snapshot | `red-splash2`, `red-wrapped-splash` → `green-splash2` |
| `8dc2920` | Sign-out route protection | `red-auth-route` → `green-auth-route` |
| `6879497` | Push startup retries and payload handling | `red-push`, `red-push-sync` → `green-push-final` |

## 8. Remaining risks and decisions

- **High · Process death.** The in-memory link queue and editor state do not guarantee continuity through a real OS kill, a patch relaunch, or store installation. A failed patch that repeatedly rolls back may offer Restart again. There is no new automatic restart loop. Agree on account scoping, expiry, one-time consumption, privacy, draft recovery and rollback handling before adding persistent replay or changing enforcement.
- **High · Store availability.** A required offer stays locked when its valid listing cannot actually open or the store account, region, rollout or device cannot install it. The user gets retry feedback. No exemption or fallback distribution channel was introduced. Check actual eligibility and the operational withdrawal path before authorizing rollout.
- **Medium · External dependencies.** Initialization of native Firebase, sharing or notification plugins can still hang at the platform boundary. Store policy waiting and core startup are independent. A never-returning native download remains single-flight even though policy checks continue. A foreground signal or a new process may be necessary. The shared Firebase initializer and individual third-party stream lifetimes were not redesigned.
- **Medium · Session restoration.** The SDK can publish a client before its asynchronous initialization finishes. The existing 6 s recovery checks client presence. It does not prove that a usable session or remote token refresh has completed. The injected core failure tests and mock expired-session tests cover different layers. Offline guest creation, account changes during user-specific onboarding and process death need device QA. No second refresh authority was added.
- **Medium · Manual recovery.** Confirmed local reset remains destructive by design and may take as long as the OS storage operation. It was not executed. Consider a backup/export or support recovery policy separately. The legacy retired-key allowlist is intentionally conservative.
- **Medium · Startup timing and coordination.** Starting monitoring and decoding in parallel can reduce early telemetry or leave a first board waiting on its own image loader. File and attribution callbacks may arrive in either order. Link-specific timeout and replay handling remain with the independent audit. The 72-hour clock follows local UTC, so manual clock changes affect expiry.
- **Low · Tooling.** The baseline analyzer failures, missing vendor lint include, package pin mismatch and O17 teardown remain visible. Reconcile SDK/lockfile in a separate reviewed change. The home fixture should override its unrelated Realtime sync runner or explicitly settle that deferred disconnect.


## 9. Physical-device QA still required

No device tests have been performed. This is a future checklist for a separately authorized, private, nonproduction QA setup with synthetic data. Keep forced-update scenarios in mocked tests only. Do not target devices or people with forced updates, use live settings, deliver real pushes or make a transaction.

| Environment | Procedure and acceptance criteria |
|---|---|
| Both platforms, cold and warm | Record process start, native splash removal, first Flutter frame, first usable route and destination arrival separately. Compare clean and existing installations on a low-memory and current device. Check stable frame, one shell and one root page after repeated close, background, resume and foreground bursts. Preserve a synthetic saved game and user preferences. |
| Offline and restoration | Compare airplane mode with cache, no cache and a connection lost mid-load. Expect cached access where applicable, a usable Retry otherwise, then recovery on reconnection and retry. Exercise slow or unavailable fake auth, messaging, monitoring and configuration. Verify guest, signed out, signed in, expired session and sign-out during startup. Ensure the last valid identity owns the screen. |
| Destinations and interruptions | Inject a synthetic tap or local game/tournament URL before readiness, then again through a warm start, onboarding, sign-in and offline Retry. Verify exactly one intended destination, correct Back behavior, no re-entry after dismissal and no duplicate listeners after recreation. Repeat on a board, in analysis, in a modal and while editing a draft. Record any loss at actual process death separately. |
| UI and timing | On an optional-only fake store, return from a canceled or failed handoff and retry. Check Later, process reopen, a new release during snooze and simulated UTC before, at and after 72 h. Exercise portrait and landscape with 200% text, VoiceOver or TalkBack and keyboard. Verify reachable actions and a preserved route stack. Keep competing mandatory offers, patch withdrawal, missing builds, eligibility and rollback in local simulations. |
| Android | Check activity recreation, process eviction, intent delivery at cold start and via `onNewIntent`, predictive Back, launcher restrictions and return from an external activity. A non-enforcing restart harness should show one replacement task, or manual recovery if the original process survives. |
| iOS | Verify Universal Links, simulated notification response delivery, background suspension, scene restoration and a canceled external navigation. In a non-enforcing harness verify the self-URL opens the intended bundle and cannot be misrouted as an auth callback. Check both a cold relaunch and an OS refusal. Review the resolved URL scheme for each flavor. |

Source inspection of `terminate_restart` 1.1.0 shows that Android and iOS can acknowledge a request before the old process exits. The acknowledgement cannot establish a successful restart. Verify process identity, running version and first usable route on re-entry. No real patch is needed for the non-enforcing harness.

## 10. Local review and reproduction

The branch is `codex/mobile-startup-reliability`. Review the immutable base and the individual commits locally. The last commit adds this document.

```bash
cd /workspace/chessever-frontend
base=8ddee5a0016bcbca3807ef915c77490fe896cac7
git status --short --branch
git log --reverse --oneline "$base"..HEAD
git diff --check "$base"..HEAD
git diff --stat "$base"..HEAD
git show --stat 301ddfa
git diff "$base"..HEAD -- lib/widgets/custom_upgrade_alert.dart lib/widgets/shorebird_patch_gate.dart
```

For example, use `flutter --no-version-check test --no-pub test/shorebird_patch_gate_test.dart` for the focused patch tests. The following Bash commands reproduce the local comparison scope from the repository root with the already resolved Cloud SDK. Use a subshell to keep the temporary environment local. Run each check independently. The last two commands reproduce the known failures.

```bash
(
source /workspace/scratch/audit/env
core=(
  test/phone_update_reminder_test.dart
  test/phone_update_prompt_test.dart
  test/phone_store_upgrader_test.dart
  test/forced_update_policy_test.dart
  test/shorebird_patch_policy_test.dart
  test/shorebird_patch_gate_test.dart
  test/foreground_task_scheduler_test.dart
  test/for_you_startup_test.dart
  test/stockfish_lifecycle_test.dart
  test/guest_session_gate_test.dart
  test/native_push_permission_test.dart
  test/notification_permission_not_ready_test.dart
  test/returning_sign_in_notification_permission_test.dart
  test/onboarding_notification_permission_test.dart
  test/direct_push_tap_router_test.dart
  test/push_token_sync_retry_state_test.dart
  test/onesignal_push_payload_test.dart
  test/inbox_push_navigation_test.dart
  test/deep_link_notification_router_test.dart
  test/deep_link_routing_regressions_test.dart
  test/deep_link_event_page_target_test.dart
  test/mobile_launch_test.dart
  test/mobile_splash_routing_test.dart
  test/startup_gate_test.dart
  test/startup_intake_test.dart
  test/startup_piece_cache_test.dart
  test/startup_storage_test.dart
  test/direct_push_startup_test.dart
)
additional_analysis=(
  lib/main.dart
  lib/screens/splash/splash_screen.dart
  lib/screens/splash/splash_screen_provider.dart
  lib/utils/lifecycle_event_handler.dart
  lib/utils/foreground_task_scheduler.dart
  lib/widgets/auth_state_listener.dart
  lib/services/direct_push_service.dart
  lib/services/direct_push_tap_router.dart
  lib/services/firebase_app.dart
  lib/services/forced_update_policy.dart
  lib/services/phone_store_upgrader.dart
  lib/services/phone_update_reminder.dart
  lib/services/shorebird_patch_policy.dart
  lib/widgets/phone_update_route_observer.dart
  lib/widgets/custom_upgrade_alert.dart
  lib/widgets/shorebird_patch_gate.dart
  lib/widgets/shorebird_update_dialog.dart
  lib/repository/sqlite/app_database.dart
  lib/repository/local_storage/supabase_safe_storage.dart
  lib/repository/local_storage/sesions_manager/session_manager.dart
  lib/widgets/event_card/starred_provider.dart
  lib/utils/chessground_image_cache.dart
  test/support/patch_fakes.dart
  third_party/chessground/lib/src/images.dart
)
flutter --no-version-check test --no-pub --concurrency=3 -r expanded "${core[@]}"
flutter --no-version-check analyze --no-pub --no-fatal-infos "${core[@]}" "${additional_analysis[@]}"
flutter --no-version-check test --no-pub -r expanded \
  test/inbox_recovery_regression_test.dart test/home_ad_remote_config_test.dart
flutter --no-version-check analyze --no-pub
flutter --no-version-check test --no-pub -r expanded \
  test/home_screen_link_landing_test.dart test/popup_glass_test.dart \
  --name 'a game push|an event push|update prompt sits on the glass panel'
)
```

The Cloud environment file and dependency cache are workspace-local. Outside this workspace use an already prepared Flutter environment matching section 5. Avoid changing the tracked dependency resolution as part of a review.

## 11. Deep-link ownership and integration review

| Files | Boundary for review |
|---|---|
| `lib/main.dart`, `lib/utils/foreground_task_scheduler.dart`, `lib/utils/lifecycle_event_handler.dart` | This branch owns root lifecycle, cancellation, `registerStartupIntake`, and forwarding the Watch game through the existing `ingestNotificationData` path. Preserve router attachment before initial links, then independent foreground PGN and attribution work after 250 ms. |
| `lib/screens/splash/splash_screen.dart` and `splash_screen_provider.dart` | This branch owns the readiness signal, Retry and current session selection. Verify no release on failure, cancellation or disposal. Check link-specific waits beyond 30 s separately with the link owner. |
| `lib/widgets/auth_state_listener.dart`, `phone_update_route_observer.dart`, `custom_upgrade_alert.dart` and `shorebird_patch_gate.dart` | This branch protects sign-out navigation, observes the underlying page and coordinates the update routes. Preserve the actual destination and any unrelated modal when removing an obsolete update route. |
| `lib/services/direct_push_service.dart` | This branch covers listener installation, retry, initial reads and JSON validation. Payload interpretation, destination selection and deduplication across sources remain with the link owner. |
| `test/startup_intake_test.dart`, `test/mobile_splash_routing_test.dart`, `test/direct_push_startup_test.dart` and `test/phone_update_prompt_test.dart` | Recheck cold and warm delivery, duplicate events, newest tap, auth handoff, teardown and the underlying game after any combined integration. |

Left unchanged for the independent task are `lib/services/deep_link_service.dart`, `direct_push_tap_router.dart`, `pgn_file_intake_service.dart`, `appsflyer_service.dart`, Home, destination parsing, the existing `test/deep_link_*` suites and `test/home_screen_link_landing_test.dart`. Review O17, long waits, cross-source replay and cancellation with that owner. No other branch or worktree was changed.

## 12. Approval boundary

These local changes require no production configuration edit. The branch preserves the existing minimum, reminder duration, mandatory criteria, silent behavior, auth and subscription rules. Review the interpretation of competing offers in section 2 before integration. Any different priority, persistent destination or draft storage, rollback exception, data recovery policy or native scheme change needs separate design approval.

**Stop here for explicit approval.** Device work, integration, remote publication, release workflows, builds, store activity, live policy or configuration changes and deployments are outside this audit. No release or patch command was run. No production access or change is needed to review the diff or run the local fixtures.
