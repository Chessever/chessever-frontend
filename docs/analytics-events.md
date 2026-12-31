# Mobile analytics events (Amplitude + Clarity)

Every event the phone app sends to Amplitude, and where it fires. Use it to
fill Amplitude's data catalogue. The event plan this follows is the hub's
`contracts/telemetry-plan.md`.
`test/analytics/telemetry_test.dart` fails if an event in
`lib/services/analytics/telemetry_events.dart` is missing from this page.

## How to find a feature in Amplitude

- **Names are "Object Verbed"** in Title Case: `Board Opened`, `Engine Line Tapped`, `Story Opened`. Search Amplitude for the object ("Board", "Engine", "Story", "Repertoire") to find the events of a feature.
- **Group by `feature_area`.** Every event added in 40.3.0 carries `feature_area`, one of `board`, `engine`, `review`, `likes`, `live`, `players`, `home`, `stories`, `video`, `news`, `feed`, `prep`, `repertoire`, `library`, `gamebase`, `collections`, `search`, `navigation`, `settings`, `notifications`, `paywall`, `sharing` or `botvinnik`. To chart how many users use each area, and how often: Segmentation on "Any Active Event", grouped by `feature_area`.
- **Group by `screen`.** Each added event also carries:
  - `screen`: the screen it happened on (`chess_board_screen_new`, `home_today`, `event_standings`);
  - `surface` = `mobile`;
  - `form_factor` (`phone` or `tablet`) and `orientation`.

  `Screen Viewed` now carries `screen` (a readable id) and `screen_kind` (`route`, `sheet`, `dialog`, `popup` or `tab`) beside the old `screen_name`.
- **User properties:**
  - `premium_tier` (`premium` / `free`) and `is_premium`;
  - `engine_mode` (`stockfish` / `toby` / `both`);
  - `form_factor_primary`, `platform`, `app_version`, `build_number`;
  - `clarity_last_session_url`, a link to the latest Clarity recording;
  - the favourite counts, which were already set.
- **Amplitude's own events** (autocapture):
  - `[Amplitude] Start Session` and `[Amplitude] End Session`;
  - `[Amplitude] Application Installed`, `Updated`, `Opened` and `Backgrounded`.

  Screen views and deep links are not autocaptured; they are the typed `Screen Viewed` and `Deep Link Opened`. Element-interaction capture stays off.

## SDK setup (40.3.0)

| | |
|---|---|
| `amplitude_flutter` | 4.9.0 (was 4.7.1). Autocapture: `sessions` and `appLifecycles` on; `screenViews`, `deepLinks`, `elementInteractions` and `attribution` off. Uploads every 30 events or 30 s, and when the app closes. |
| `clarity_flutter` | 1.10.1 (was 1.9.0). 1.10.1 fixes heatmaps losing taps on screens with repeated widgets. Masking and the release-only start are unchanged. 1.10.0 also records WebViews, masked by Clarity's defaults. |
| User id | Amplitude gets the Supabase uid even when auth settles before Amplitude is built, so the first events already carry it. Each event also carries a `user_id` property, read per event instead of frozen at startup. `setUserId` and Identify run only when the uid (or its guest flag) changes, not on every token refresh. |
| AppsFlyer | The existing events are still forwarded exactly as before. The new feature-usage events are **not** forwarded: they are product analytics, not attribution. |

## Clarity

- **Screen names.** Clarity uses its default screen names. Custom names started a new replay page on every route and tab change, causing frequent loading transitions. Amplitude still receives the screen IDs that `lib/services/analytics/screen_tracker.dart` derives from these rules.
  - the route name, when it names a screen (`/home_screen`);
  - otherwise the first screen-like widget inside the route (`ChessBoardScreenNew` becomes `chess_board_screen_new`);
  - an item route such as `/news/<slug>` never becomes one screen per item.
- **Tags** (re-applied on every Clarity session):
  - `premium_tier`, `engine_mode`, `form_factor`;
  - `app_version`, `build_number`;
  - `amp_device_id`, `amp_session_id`.
- **Session link.** The Clarity custom session id is Amplitude's session id. The recording URL is stored on the Amplitude user as `clarity_last_session_url`.
- **User id.**
  - Signed in, guests included: the Supabase uid, as before.
  - Signed out: a random id stored once per install (`anon-<hex>`, SharedPreferences key `analytics.clarity_anonymous_id.v1`). It replaces the shared `signed-out` constant that merged every guest into one Clarity user.

## Why none of this costs a frame

1. **Logging is a queue append.** `Telemetry.log` (`lib/services/analytics/telemetry.dart`) copies a small map onto an in-memory queue and arms one timer. It does no `await`, no platform-channel call, no JSON and no I/O at the call site. A test logs 20,000 events well inside a frame budget and checks the queue stays bounded at 500.
2. **Sending waits for animations.** The queue drains from that timer about 0.8 s later. While an animation, scroll or drag is running (`SchedulerBinding.transientCallbackCount > 0`), the drain waits in 0.5 s steps, for at most 6 s. It never runs inside a frame. It does not use `scheduleTask(Priority.idle)`: that re-posts a timer on every event-loop turn while animations run.
3. **Gestures are counters.** Board navigation, flips, engine-line taps and long-presses increment counters in `BoardSessionTelemetry`. The first counted action also produces one early signal. The totals are sent once in `Board Session Ended`. Events that can repeat quickly are throttled:
   - `Board Game Switched`: at most once per second;
   - `Engine Line Tapped`: at most once per 2 s;
   - `Explorer Move Played`: at most once per second;
   - `Toby Prediction Viewed`: once per board visit.
4. **No sending in build.** Screens defer appearance and load-error signals until after the frame. Other signals run in action handlers, page callbacks, lifecycle hooks and notifiers.
5. **Screen naming runs once per navigation, after the first frame.** It walks at most 400 elements.
6. **Nothing can throw into the app.** Every step catches its own errors. Clarity calls go through `ClarityBridge`, which buffers values until Clarity starts (release builds only) and catches every call.
7. **Startup is unchanged.** Amplitude still starts in the deferred `Future.wait`, off the first frame. The premium-tier and app-version context starts with the Clarity task, after `kStartupWarmupDelay`. It only reads a provider the app has already built (`subscriptionProvider`). The engine mode is recorded from the board, not by building the engine settings provider early.

## Proposed for 40.6.12

These names and properties have no historical coverage before a build carrying
them reaches users. See [measurement notes](mobile-analytics-changes.md) for
cohort definitions, limitations, changed legacy properties and verification.

| Event | What it measures | Properties and location |
|---|---|---|
| `Onboarding Step Viewed` | Welcome frame and page changes, including swipes back | `step`, `step_number`, `direction`, optional `previous_step`, `selected_count`, `elapsed_ms`, `flow_number` in `onboarding_flow_screen.dart` |
| `Onboarding Path Chosen` | An explicit handoff to guest, existing session or sign-in | Step context and `path` in `onboarding_telemetry.dart` |
| `Onboarding Step Failed` | A caught handoff, persistence or visible list-loading failure | Categorical `reason` and step context in the onboarding screens. No error strings |
| `Onboarding Home Reached` | First Home frame after a pending onboarding choice | Choice context in `home_screen.dart` |
| `Onboarding Players Retried` | Retry after a failed or empty list | `reason`, `search_active`, `selected_count` in `player_selection_screen.dart` |
| `Tournament Detail Viewed` | First visible frame with resolved tournament data per route | Group `tournament_id`, child `tour_id`, `initial_tab` in `tournament_detail_screen.dart` |
| `Tournament Follow Changed` | Observed membership change after the save flow, excluding other kinds of stars | `is_favorited`, `from_alias`, optional canonical `tournament_id` in `favorite_events_provider.dart` |
| `Event Bar Button Tapped` | A tap on the event page's bottom bar | `button` (live_first, alerts, rounds, watch_stream, hide_stream, add_stream, no_spoilers, share, search, botvinnik), `tab`, and for a switch `is_on` after the tap, in `tournament_detail_screen.dart` |
| `Player Profile Viewed` | Visible profile route on first frame | `profile_kind`, `initial_tab` in `player_profile_screen.dart`. No profile identifier |
| `Star Alert Choice Resolved` | Result of the initial star dialog, or of a button that answers it ("Star and remind me", `method: button`) | `subject`, `choice` (notify, just_star, dismissed), `method` in `star_notifications.dart`. This precedes saving and OS permission |
| `Board Interaction Started` | First counted action on one board visit | `board_visit_number`, `action`, `foreground_ms`, initial `source`, `is_live`, `game_kind` in `board_session_telemetry.dart` |

## Events added in 40.3.0

`Screen Viewed` with `screen_kind: tab` is the existing event name, now also sent for tabs and pager pages. The other events below are new.

### Navigation and search

| Event | Properties | Fires when | Where |
|---|---|---|---|
| `Screen Viewed` (tab) | `screen`, `screen_name`, `screen_kind: tab`, `previous_screen_id`, `method` (tap, swipe, nav, launch, nav_retap, link) | Home pages (`home_my_space`, `home_today`, `home_discovery`), bottom-nav sections (`section_*`), event tabs (`event_*`), the events list (`events_*`), smart event tabs, player profile tabs (`player_*`), Prep profile tabs (`prep_*`), favourites, countrymen and miniatures tabs, and every `EventViewShell` tab | `for_you/for_you_screen.dart`, `home/home_screen.dart`, `tour_detail/tournament_detail_screen.dart`, `group_event/group_event_screen.dart`, `smart_event_screen.dart`, `player_profile_screen.dart`, `prep_profile_screen.dart`, `favorites_tab_screen.dart`, `countrymen_tab_screen.dart`, `miniatures_screen.dart`, `collections/event_view_shell.dart` |
| `Context Menu Opened` | `target` (card, event_card, game_card, game_menu), `method` (long_press, more_button, accessibility), `action_count` | A long-press or "more" menu opens | `widgets/card_context_menu.dart` (all card focus menus), `widgets/event_card/event_context_menu.dart`, the board hold and overflow menus, `feed/widgets/feed_clip.dart` |
| `Context Menu Action Selected` | `target`, `action`, `position`, `is_destructive` | A menu row is chosen | same places |
| `List Filter Changed` | `list` (event_games, events_directory, collections, collection_games, explorer, prep_games, player_games, repertoire, likes), `filter_key`, `filter_value`, plus counts and `has_*` flags | A filter, category or tag is applied or reset | `category_dropdown.dart`, `group_event_screen.dart`, `collection_search_filters.dart`, `gamebase_explorer_screen.dart`, `prep_games_tab.dart`, `player_profile_screen.dart`, `my_repertoire_provider.dart`, `my_likes_provider.dart` |
| `List View Changed` | `list` (games_list, collection_games), `view_mode`, `previous_view_mode` | The card, grid or board layout toggle | `games_list_view_mode_provider.dart`, `collections_screen.dart` |
| `Search Performed` | `search_surface` (global, library, library_fallback when no database held a match, collections, collection_games, likes...), `query_length`, `results_count` and per-type counts where known. Never the query text | A search settles (debounced) | `search/search_page_results.dart`, `library/widgets/library_search_page.dart`, `collections/event_view_shell.dart`, `my_likes_provider.dart` |
| `Search Result Selected` | `search_surface`, `result_type` (event, player, opening, smart_event, collection, news), `from_results`, `query_length` | A search result is picked | `search/search_tab_screen.dart` |

### Board, engine, review, likes

| Event | Properties | Fires when | Where |
|---|---|---|---|
| `Board Opened` | `game_id`, `event_id`, `round_id`, `is_live`, `game_kind`, `source`, `layout`, `games_count_bucket` | A board opens | `chessboard/chess_board_screen_new.dart` `initState`, via `chessboard/board_telemetry.dart` |
| `Board Session Ended` | the open properties + `duration_ms`, `panels_opened`, `nav_tap_count`, `nav_jump_count`, `games_switched_count`, `flips_count`, `engine_line_taps_count`, `long_presses_count` | The board closes | `chess_board_screen_new.dart` `dispose` |
| `Board Game Switched` | `method` (swipe, list_tap), `direction`; at most 1 per second | Swipe to the next game, or pick from the list | `_handlePageChange` |
| `Board Flipped` | `method` (button, menu, vertical_drag, editor) | Board flip | bottom bar, board menu, flip drag, board editor |
| `Board Panel Opened` | `panel` (games, event_info, explorer, notation, video, review, engine_settings), `method`; once per panel per visit | A panel opens | board screen |
| `Board Layout Changed` | `layout_key: board_size`, `value` (larger, smaller), `method: pinch` | A pinch resize ends | `_endTouch` |
| `Board Editor Opened` | `has_initial_position` | The board editor opens | `board_editor/board_editor_screen.dart` |
| `PGN Exported` | `object` (game, prep_games, prep_source, prep_profile, folder), `method` (copy, share), counts, `result` | PGN copied or shared | `copyPgnBtnClicked`, `prep_games_tab.dart`, `prep_source_actions.dart`, `folder_contents_screen.dart` |
| `Picture In Picture Started` | `pip_kind: os`, `source: board` | The OS confirms PiP | `services/pip_service.dart` |
| `Engine Toggled` | `is_enabled`, `method` (button, explorer) | Engine on or off | board engine icon, `engine_settings_provider.dart` |
| `Engine Source Changed` | `from_source`, `to_source` (stockfish, toby, both), `method` | The engine segment is switched | `settings/widgets/engine_settings_body.dart` (Settings and the board's engine sheet) |
| `Engine Setting Changed` | `setting`, `value`, `method` (settings, board_sheet); sliders at most 1 per second | Any engine option | `engine_settings_body.dart` |
| `Engine Line Tapped` | `line_rank`, `method` (tap, long_press, move_preview, swipe, live_prediction), `engine_source`; at most 1 per 2 s | An engine line or Toby prediction is used | engine line widgets, `engine_pv_layouts.dart`, `toby_live_prediction.dart` |
| `Toby Prediction Viewed` | `is_live`; once per board visit | Toby's live prediction appears | `toby_live_prediction.dart` |
| `Game Report Requested` / `Game Report Completed` / `Game Report Failed` | `game_id`, `trigger`, `cache_hit`, `duration_ms` (request to report shown), `prepare_ms` (tap to request), `server_ms` (request until the server finished or failed), `load_ms` (download and show), `engine` (server, phone), `server_error` (why the phone took over) | Game Report run | `game_review_provider.dart` |
| `Game Report Interacted` | `action` (classification_tapped, graph_scrubbed); once per report | First use inside a report | `game_review_sheet.dart` |
| `Game Like Toggled` | `is_liked`, `game_id`, `game_kind`, `method` (double_tap, button, nudge, save_sheet), `source` | Like or unlike, only when the state changed | `liked_games_provider.dart` `toggle` |
| `Like Prompt Shown` / `Like Prompt Answered` | `prompt` (nudge, tag_offer), `is_accepted`, `tags_count` | Like nudge and tag offer | board like nudge, `like_tag_chip.dart` |

### Home, content, feed

| Event | Properties | Fires when | Where |
|---|---|---|---|
| `Content Card Opened` | `card_type` (tile, game, collection, a My Space kind), `list` (discovery, my_space, feed, story), `position`, ids; for a Discovery `tile` also `source` (title: its name was tapped, content: its picture, which also logs the section's own screen, opened under it so Back lands there; count taps here, not by that screen; from 40.18.3) | A card is opened | `discovery_hub.dart`, `discovery_game_cards.dart`, `space_shortcut_navigator.dart`, `feed_clip.dart`, `feed_screen.dart`, `feed_collection_page.dart` |
| `My Space Edited` | `action` (add, remove, reorder, resize, edit_mode_entered), `tile_type`, `count` | Each My Space edit | `my_space/actions/space_telemetry.dart` and its callers |
| `Story Opened` | `story_kind`, `collection_id`, `source` (story_row, link), `position`, `collections_count` | The story viewer opens | `stories/story_viewer.dart` `initState` |
| `Story Session Ended` | `duration_ms`, `stories_viewed_count`, `tap_skip_count`, `tap_back_count`, `swipe_skip_count`, `exit_method` | The viewer closes | `story_viewer.dart` `dispose` |
| `Video Played` | `video_kind: short`, `provider: youtube`, `source: feed`, `video_id` | A Short has played 4 s in view (the existing hook) | `feed/feed_screen.dart` |
| `Article Opened` | `article_id`, `method` (tap, swipe), `source` (story, related_articles) | A news article opens | `news_reader_pager.dart`, `story_viewer.dart`, `news_related_articles.dart` |
| `Race Started` / `Race Finished` | `mode`, `is_multiplayer`, `method`; `score`, `best_streak` | Puzzle race | `feed/race/race_controller.dart` |
| `Puzzle Solved` | `puzzle_id`, `result` (solved, revealed), `is_assisted`, `source: feed`; once per puzzle | A feed puzzle ends | `feed/puzzles/feed_puzzle.dart` |

### Events, collections, prep, repertoire, library, gamebase

| Event | Properties | Fires when | Where |
|---|---|---|---|
| `Round Changed` | `round_id`, `round_status`, `is_live_round`, `method: dropdown` | A round is picked | `category_dropdown.dart` |
| `Collection Opened` | `collection_id`, `collection_slug`, `collection_kind`, `initial_tab`, `has_opening` | A collection page opens | `collections_screen.dart` |
| `Prep Profile Created` | `profile_kind`, `sources`, `sources_count`, `from_favorite` | A Prep profile is added | `my_prep/prep_providers.dart` |
| `Chess Account Linked` | `provider` (lichess, chesscom), `result`, `source: profile`, or `flow: prep_source` with `profile_kind` | A Lichess or Chess.com account is linked on My Profile, or a source is added to a Prep profile | `my_profile/chess_accounts.dart`, `prep_providers.dart` |
| `Games Imported` | `import_source`, `profile_kind`, `result` (success, waiting, failed, failed_permanent), `is_refresh`, `games_count_bucket`, `duration_ms`, `folders_count` | A Prep download, or a PGN import to the Library | `prep_providers.dart`, `import_pgn_to_folder_sheet.dart` |
| `Repertoire Edited` | `action` (add_opening, replace_opening, remove_opening, add_position, remove_position), `openings_count`, `positions_count`, `is_guest` | A repertoire change is saved | `my_repertoire_provider.dart`, `repertoire_positions_provider.dart` |
| `Repertoire Star Toggled` | `is_starred`, `star_choice` | The repertoire star is saved | `repertoire_star.dart` |
| `Game Saved` | `destination`, `source` (add_to_folder, bulk_add), `games_count`, `folders_count` | Games saved to folders | `library/utils/library_telemetry.dart` |
| `Folder Created` | `folder_kind`, `source`, `has_parent` | A folder or database is created | `library_telemetry.dart` |
| `Explorer Move Played` | `method` (board, engine_line, stats_row); at most 1 per second | A move in the Gamebase explorer | `gamebase_explorer_screen.dart`, `move_statistics_panel.dart` |

### App: links, notifications, settings, sharing, Botvinnik, paywall views

| Event | Properties | Fires when | Where |
|---|---|---|---|
| `Deep Link Opened` | `link_type` (game, event, player, book, folder, collection, news, streak, app_destination, inbox, gift, premium, learn, repertoire, prep, webview, file, home, other), `link_source` (universal_link, custom_scheme, file, onelink), `is_deferred`, `result`. Never the URL | Each handled outside link | `services/deep_link_service.dart`, `appsflyer_service.dart` |
| `Notification Opened` | `notification_type`, `source: push`, `has_route`, `has_inbox_message` | A push is tapped | `services/direct_push_service.dart` |
| `Inbox Item Opened` | `inbox_id`, `kind`, `was_unread`, `has_action` | An inbox row is opened | `inbox/inbox_screen.dart` |
| `Email Choice Prompt Shown` | `surface` (onboarding, in_app_sheet), `trigger` (onboarding_step, route_return, tab_return) | The question about emails is in view; once per onboarding | `onboarding_telemetry.dart`, `email_consent_prompt.dart` |
| `Email Choice Resolved` | `surface`, `trigger` as above, `choice` (yes, no, dismissed) | The full-screen question on Home (`in_app_sheet`, once a sheet) closes, or onboarding ends with the answer it had by then (`dismissed`: the step was passed without one) | `onboarding_telemetry.dart`, `email_consent_prompt.dart` |
| `Permission Answered` | `permission` (push, att), `prompt_kind: system`, `result` | A system prompt is answered | `push_notifications_service.dart`, `att_prompt_service.dart` |
| `Review Prompt Shown` | `trigger`, `result`, `rating`, `has_feedback` | The review flow closes | `review_prompt_service.dart` |
| `Feedback Submitted` | `channel: in_app`, `has_screenshot`, `source` | Direct feedback is sent | `review_prompt_service.dart` |
| `Update Prompt Resolved` | `prompt_kind` (forced, soft, patch), `action` (accepted, later, dismissed; patch only: automatic, background), `required_patch` (patch only) | The update dialog is answered; `patch` is the required-patch Restart | `widgets/custom_upgrade_alert.dart`, `widgets/shorebird_patch_gate.dart` |
| `App Patch Applied` | `patch_number`, `previous_patch`, `release_version`, `platform` | The first launch that runs a Shorebird patch the last launch of the same release did not (also Sentry tag `shorebird_patch` on every launch) | `widgets/shorebird_patch_gate.dart` |
| `Setting Changed` | `setting_key`, `value`, `method: settings` | Any persisted setting: board, notifications (each category), Botvinnik, start screen, home page, story row, theme | `settings/widgets/settings_primitives.dart` `settingChanged` and the settings bodies |
| `Content Shared` | `object` (game, game_gif, position, standings, team_standings, bracket, scorecard, team_scorecard, player, report, most_liked, space, space_tile, folder, article, race_result, race_invite, streak, collection, image), `method`, `content_kind` (image, link), `picture` (an event's `standings` only: podium, top, country, favorites), `result` (completed, dismissed, unknown) | The share sheet closes or a link is copied | `utils/share_card.dart` (`shareFilesWithText`, `logContentShared`), `utils/share_standings.dart` and the share sites listed in the commit |
| `Botvinnik Opened` | `source`, `has_board_context` | The chat opens | `chat/chat_screen.dart` |
| `Botvinnik Message Sent` | `conversation_turn`, `has_board_context`, `method` (button, suggestion, resend), `is_new_conversation`. Never the text | A message is sent | `chat_screen.dart` |
| `Botvinnik Response Rated` | `rating` (up, down, cleared) | Thumbs on a reply | `chat_screen.dart` |
| `Paywall Viewed` | `paywall_kind` (rewarded_choice, sign_in_gate), `trigger` (settings, favorites, countrymen, database, pastEvent; favoriteGames until 40.18.5), `feature_id`, `is_expired` | A Premium gate the existing `paywall_shown` did not report | `widgets/paywall/premium_paywall_sheet.dart`, `rewarded_premium/rewarded_access_ui.dart` |

## Events added with the Trophy Shelf

| Event | Properties | Fires when | Where |
|---|---|---|---|
| `Trophy Opened` | `kind` (cup, medal), `tier` (gold, silver, bronze), `place` (1, 2, 3, or 0 when unknown), `featured`, `has_event`, `from` (shelf, all) | A trophy on a player's profile opens | `screens/player_profile/widgets/trophy_shelf/trophy_detail.dart` |
| `Trophy Event Opened` | `kind`, `tier`, `target` (broadcast, tour, url) | "Open event" is pressed on an opened trophy | `screens/player_profile/widgets/trophy_shelf/trophy_detail.dart` |

## Existing event names

These names are triggers for in-app message publications. Never rename them.

| Event | Where |
|---|---|
| `App Launched`, `Screen Viewed`, `Auth Event` | `services/analytics/analytics_service.dart`, `repository/authentication/auth_repository.dart` |
| `Bottom Nav Changed` | `home/widget/bottom_nav_bar.dart` |
| `Onboarding Started`, `Onboarding Continued As Guest`, `Onboarding Player Toggled`, `Onboarding Completed` | `onboarding/` |
| `Guest Upgrade Prompt Shown`, `Guest Upgrade Forced` | `widgets/guest_session_gate_listener.dart` |
| `Tournament Opened`, `Tournament Search` | `group_event/providers/group_event_screen_provider.dart` |
| `Calendar Opened`, `Calendar Search`, `Calendar Year Changed`, `Calendar Month Opened`, `Calendar Time Control Selected`, `Calendar Filter Changed` | `calendar/calendar_screen.dart` |
| `Event Favorite Toggled`, `Event Shared`, `Event PGN Copied`, `Event PGN Exported` | `widgets/event_card/event_context_menu.dart`, `calendar/calendar_event_detail_screen.dart` |
| `Smart Event Favorite Toggled`, `Star Notifications Toggled` | `widgets/event_card/smart_event_star.dart`, `widgets/star_notifications.dart` |
| `Player Favorite Toggled`, `Player Search` | `providers/favorite_players_provider.dart`, `favorites/favorite_players_provider.dart`, `players/player_screen.dart` |
| `Prep Profile Star Toggled` | `my_prep/widgets/prep_watch_star.dart` |
| `Collection Favorite Toggled`, `Collection Shared`, `Collection Author Star Toggled`, `Collection Author Channel Opened` | `collections/` |
| `Learn Opened`, `Learn Lesson Opened`, `Learn Show Me` | `learn/learn_screen.dart` |
| `In-app Message <action>` (`picture: true` for a full-screen picture) | `services/in_app_messaging/host.dart` |
| `Contest Ad Shown`, `Contest Ad Invite Tapped`, `Contest Ad Rules Opened`, `Contest Ad Closed` | `home/widget/contest_ad.dart` |
| `paywall_shown`, `paywall_dismissed`, `paywall_plan_selected`, `paywall_purchase_started`, `paywall_purchase_succeeded` | Existing calls in `widgets/paywall/`. Amplitude-only context in `services/analytics/paywall_funnel.dart`. From 40.10.9 `paywall_shown` also counts locked features that offer an ad (`with_ad: true`), which used to show a popup first, so compare it with older builds by `with_ad: false` |
| `Subscription Purchased` (paid at once), `Subscription Trial Started` (free trial, `renewal_price`, nothing paid yet), `Collection Purchase Popup Shown`, `Collection Purchase Started`, `Collection Purchase Completed`, `Collection Purchase Failed`, `Collection Purchased`, `Rewarded Ad` | `revenue_cat_service/`, `services/collection_purchase/`, `services/rewarded_premium/` |

## Adding an event

1. Add the name and its `feature_area` to `TelemetryEvents`.
2. Call `Telemetry.log(TelemetryEvents.x, {...})` from the action's handler. Use ids and enums only, never names, typed text or URLs.
3. Add a row to this page. The test fails until you do.
