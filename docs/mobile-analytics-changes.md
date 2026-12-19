# Mobile analytics changes for review

**Candidate 40.6.12+4177** · Base `stable` at `8ddee5a0016bcbca3807ef915c77490fe896cac7` · See the [event dictionary](analytics-events.md).

This is a local implementation. All expected effects below are hypotheses or
measurement improvements. Nothing has shipped. The accompanying investigation
uses aggregates from before this change.

## How to read the change

Keep the existing time series. Start analysis of new properties only on versions
carrying this implementation, and verify actual first ingestion separately on
Android and iOS. Missing historical properties are unknown. Never combine a
tap with its follow-up impression to count two visits. Avoid adding together
funnel events, SDK lifecycle events or purchase signals.

### Activation and recovery

| Change | Expected measurable effect and check |
|---|---|
| `onboarding_flow_screen.dart` and `onboarding_telemetry.dart` count the first welcome frame and distinct page transitions, including swipes and returns. Each observation carries the current selection count. | Locate the first step with no subsequent action. Compare unique viewers per step with people who reached the next step. Repeat views after going back are intentional. |
| The flow records an explicit choice of `welcomeSignIn`, `accountSignIn`, `guest` or `signedIn`. `home_screen.dart` consumes one pending choice on a visible Home frame before routing held links. A new flow, page change, failed guest sign-in or identified account change invalidates the pending handoff. | Measure Home arrival per path, then Home to first game. This covers sign-in routes that bypass the old completion helper. `Onboarding Completed` keeps its existing meaning. Choice alone does not establish successful authentication. |
| `Onboarding Continued As Guest` requires an anonymous session returned by auth. Caught failures carry only a reason such as `guestSignIn`, `markSeen`, `favoritesFlush`, `markCompleted` or `playerLoad`. | False guest successes should decline. Measure failures per eligible handoff or list view. A caught error can still be followed by Home. The list signal covers visible errors with no rows. Code that absorbs an error internally remains unobservable. |
| `player_selection_screen.dart` now explains tapping and undoing, announces remaining picks and readiness, and offers retry or clear search without losing picks. `player_providers.dart` initializes country and the empty search in one request. Unchanged controller text no longer reissues the search. | Compare first positive selection per picker visitor, retry to next successful pick and Home arrival. The required count, swipe behavior, favorite limits, auth routes and permissions are unchanged. The observed drop before a first pick does not identify its cause. |
| `Onboarding Player Toggled.selected_count` is the resulting size of the selection set. | Measure reaching three distinct current selections without counting repeated add/remove taps as three players. A selection can still be pending persistence. |

`flow_number` is a process-local ordinal. `elapsed_ms` includes time away for
sign-in or permission dialogs. The handoff is in memory and cannot survive
process death. A welcome shortcut can skip every intermediate step. Use a
separate denominator for each eligible path.

### Tournaments, profiles and follows

| Change | Expected measurable effect and check |
|---|---|
| `tournament_detail_screen.dart` uses `TournamentDetailImpression` to count the first visible frame with loaded data. It coalesces rebuilds and distinguishes the group `tournament_id` from a child `tour_id`. | Compare an existing `Tournament Opened` action with a subsequent loaded impression for the same group. Count detail entries without taps separately. Use distinct group IDs across later competitions. Switching tabs on one page does not add a new route visit. |
| `player_profile_screen.dart` reports profile kind and initial tab after a visible first frame. | Use visible profiles as the denominator for profile-sourced follows. This is entry to the screen, with no claim about loading all sections. No new player name, handle or account identifier is collected here. |
| `favorite_players_provider.dart` compares membership around an explicit save. Contradicted outcomes, already-satisfied requests and missing after-state no longer emit the legacy toggle. It preserves `is_favorited` and `source`, adds `state_change_observed` and `favorite_player_count`, and skips count updates without data. | Fewer duplicate in-app triggers and spurious zeroes. For stricter additions, filter both `is_favorited=true` and `state_change_observed=true`. If only the result is known the flag is false. Older providers and onboarding taps remain separate. |
| `favorite_events_provider.dart` and `tournament_telemetry.dart` require a membership transition through the save path. They exclude Smart Events, collections and authors and omit synthetic aliases from the group ID. | Measure observed adds and removals independent of the initiating surface. Do not add this series to the older `Event Favorite Toggled`. A cached state can be stale. Neither provider event proves that a follow was still present a week later. |
| `star_notifications.dart` distinguishes Notify me, Just star and dismissal by subject. | Measure initial choices separately from a successful save, a later `Star Notifications Toggled`, OS permission and actual delivery. No prompts or preference writes changed. |

### Board visits

`board_telemetry.dart`, `board_session_telemetry.dart` and the telemetry hooks in
`chess_board_screen_new.dart` use the existing board lifecycle and interaction
handlers. The implementation observes the already resolved game. It makes no
changes to game selection, broadcasting, realtime, chess clocks or PGN.

| Change | Expected measurable effect and check |
|---|---|
| `Board Opened`, `Board Panel Opened`, `Board Game Switched`, `Board Interaction Started` and `Board Session Ended` share a process-local `board_visit_number`. | Match opens to first actions and summaries within an ordered visit. Check at most one first action and one end per visit. A second board can open over the first. |
| First counted navigation tap, jump, flip, switch, engine-line use or long press produces one early event. Repeated actions still feed the counters. | Measure first interaction even when disposal is missing. A passive board, automatic panel appearance and navigation action are distinct. Analyze sourced games separately from editor or local analysis boards. |
| The end retains total `duration_ms` and adds `foreground_ms`, `initial_game_foreground_ms`, `interacted` and optional `first_interaction`. | Compare time in view with elapsed time. Active time requires a resumed app and an uncovered board. Initial-game time stops at the first switch. Check initial-game time ≤ foreground time ≤ total duration. This is screen exposure, with no proof of attention or continuous live play. |
| Board opens and summaries keep legacy `event_id`. Public Supabase tour metadata adds `tour_id`. Switches describe the destination `game_kind`, `is_live` and applicable `tour_id`. The one-second throttle is scoped to the visit. | Distinguish the initial game from the destination and avoid suppressing a switch on a second board. Fast switches remain sampled, so use summary counts for totals. Join public tours using the child ID from detail, never the group ID alone. |

Use the existing analytics identity, session, event order and ordinal together.
An ordinal alone is neither globally unique nor persistent. A restart can
reuse it, and a board may span multiple SDK sessions. Leave ambiguous matches
unpaired. A missing summary is censored. It does not establish abandonment.

### Session integrity, identity and privacy

- `telemetry.dart` records the action time at enqueue. `analytics_service.dart`
  passes it to Amplitude's event timestamp. The existing pause/detach callback
  in `main.dart` hands the bounded queue to the SDK before timers can be
  suspended. Check order around short sessions and the proportion of opens
  with first actions. Upload, persistence and receipt remain best effort.
- Short interruptions keep suppression keys. After at least five minutes in
  the background, session keys and throttles reset on resume using the pinned
  mobile SDK constant. Object-specific board and report keys survive. This
  local rule approximates the mobile timeout. Amplitude remains responsible
  for session boundaries. No extra lifecycle or heartbeat events are generated.
- A change away from an identified account invalidates pending actions and
  associated state. Initial anonymous-to-first-sign-in continuity is retained.
  SDK opt-out suppresses event submission, identification and ID lookups.
  The implementation does not change consent prompts or SDK settings.
- A superseded route cannot emit an impression while covered. Check rapid
  navigation and return via Back. `player_screen.dart` ignores focus and
  selection-only notifications for unchanged normalized text.
- Both outbound destinations omit raw `query` on search events. Screen names
  omit nested item paths, queries and fragments. Simple route names and
  aggregate search lengths remain. Local in-app message filters keep their
  original keys. New feature events use the existing queue without attribution
  forwarding. Added selection and favorite fields stay out of AppsFlyer.
- Wrapper events include `build_mode` for debug, profile or release. This
  distinguishes test builds for future comparisons. Native SDK-generated
  events have a different schema. Select release cohorts using a qualifying
  wrapper event before analyzing their lifecycle events.

### Subscription funnel

`paywall_funnel.dart` enriches existing Amplitude payloads in the analytics
wrapper. It only observes the existing event stream. Paywall UI, entitlements,
store operations, restores, pricing and revenue attribution are unchanged.

| Existing signal | Added interpretation |
|---|---|
| `paywall_shown` | New process-local `paywall_view_number` for a trigger |
| `paywall_plan_selected` | `selection_number` counts explicit taps. An unchanged default can be purchased without this event |
| `paywall_purchase_started` | `attempt_count`, `is_retry`, and `selected_before_attempt` identify first and repeat attempts, with or without a prior selection |
| `paywall_purchase_succeeded` | Pair only with a matching trigger and latest attempted plan, then close the context |
| `paywall_dismissed` | `dismiss_stage` is `before_selection`, `after_selection` or `after_attempt`. A dismissal alone cannot distinguish a store cancellation or error |

Subsequent matched steps include `since_shown_ms`, `selection_count` and
`attempt_count`. Time includes time in the store or background. A replacement
display, terminal event or account change clears the old context. A late
response from an overlapping sheet with identical trigger and plan can still
be ambiguous. Keep unpaired legacy events in the raw series.

Compare unique viewers → starters → UI successes with plan selection optional.
Then break out attempts per view and dismissals after a start. Never sum UI
successes with `Subscription Purchased`. Revenue reconciliation and explicit
store failure reasons remain outside this change.

## Verification on the local branch

The release workflow pins Flutter 3.50.3. The local SDK ran Dart 3.14.3.
The SDK requires `test_api` 0.7.14 while the repository lockfile pins 0.7.15.
Enforced resolution failed. Both baseline and candidate used 0.7.14 in the
local package configuration and `--no-pub`. The tracked lockfile and package
constraints are unchanged. Exact locked dependency resolution remains open.

| Check | Outcome |
|---|---|
| Original targeted tests before editing | 75 passed |
| Supplemental checks on the unmodified base | 62 passed. Home sign-in case O17 failed with a pending 50-second repertoire disconnect timer. The failure reproduced on the branch before isolating the worker |
| Final branch, 19 test files | 168 passed, including O17. The Home fixture now overrides the background repertoire runner alongside its existing sync fakes. No app realtime implementation or navigation assertion was changed |
| Scoped Flutter analysis | No errors or warnings. Same 15 informational notices by file and rule on the base and candidate, comprising 14 Material import deprecations and one constructor style notice |
| Formatting and whitespace | All 29 changed Dart files passed formatting. Git whitespace check passed |

The test suite uses a mocked Amplitude method channel, a recording telemetry
sink, fake time, in-memory providers and synthetic identities. It covers
ordering, opt-out, redaction, identity changes, route supersession, backtracking,
failed guest auth, held links, picker recovery, dialog choice, duplicate saves,
board timing and purchase-sheet sequences. It did not exercise a live device,
store, SDK delivery or production analytics.

Reproduce with a compatible local package configuration from the repository root.

```sh
flutter test --no-pub --reporter expanded --concurrency 1 \
  test/analytics \
  test/onboarding_notification_permission_test.dart \
  test/duo_onboarding_matrix_test.dart \
  test/player_favorite_modal_trigger_test.dart \
  test/in_app_message_test.dart \
  test/favorite_player_notification_prefs_contract_test.dart \
  test/event_starring_notification_id_contract_test.dart \
  test/premium_paywall_view_test.dart \
  test/premium_paywall_open_entitlement_test.dart \
  test/returning_sign_in_notification_permission_test.dart \
  test/home_screen_link_landing_test.dart \
  test/collection_star_notifications_test.dart \
  test/tour_detail_tab_layout_test.dart \
  test/player_profile_accounts_test.dart
```

## Release review

1. With a mocked SDK, check guest failure, direct sign-in and guest success
   with a held link. Verify one Home signal after a valid handoff and no
   unearned legacy guest success.
2. Check the picker with large text, keyboard open, an empty search and a
   failed list request. Existing selections and the Continue rule must survive.
3. Verify a direct game, a tournament route, two stacked boards, a switch and
   a pause. Inspect the order, shared ordinals and time bounds above.
4. With a fake purchase provider, compare the default plan with selecting a
   plan, a retry and a dismissal. Verify no additional sale events.
5. After an independently approved rollout, check field coverage and
   duplicate rates on each platform. Compare first-day activation and new
   user D1, D7 and D30 in matched weekday windows. Freeze exposure before the
   outcome, allow the full return day, and stratify by tournament intensity
   and starting version. Compare with a launch-only return definition.
