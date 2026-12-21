# My Space, Prep profiles and downloads

## My Space: removal preserves the source

- Removing anything from My Space (single, bulk, automatic cards) changes only
  its shortcut or visibility. The favorite, event, Prep profile, downloads,
  database, liked game or subscription stays. Undo restores only My Space
  state.
- Delete, unfavorite, unlike and unsubscribe stay on their source screens. My
  Space cards offer `Remove from My Space`.
- Nothing in My Space adds or removes a favorite of players, events or
  collections (product decision). Collection and event cards end in a
  chevron.
- The reverse is allowed: unfollowing a player removes their portrait from My
  Space even when a Prep opponent profile draws it
  (`spaceForgetUnfollowedPlayer`, from `removeFavorite`). The profile stays in
  Prep. A portrait's hold menu always ends in a working Remove, and falls back
  to Open plus Remove if its rows cannot be built.
- Smart event cards end in their star. That star is the push subscription
  (its favorites row feeds `queue_smart_event_digests`), so without it a smart
  event in My Space can never notify. Star changes go through
  `toggleSmartEventFavorite`; unstarring stops pushes and keeps the card. Edit
  mode fades the star in place (`SpaceEditFade`) so the card never reflows.
  Do not remove it as "a favorite".
- Prep player cards end in the Prep star, which is not a favorite: it toggles
  that profile's new-game pushes (`PrepProfile.watching`), or after Just star
  keeps it starred with no pushes (`PrepProfile.starredWithoutAlerts`, device
  only). It never follows the player; the heart does that. Unstarring a Prep
  card in My Space stops pushes and removes the card (one Undo restores both).
- A saved event opens as the Events lists open it (`openTournament`,
  'Tournament Opened' labelled `forYouMySpace`). `spaceEventOpenCategory`
  gates it as Current only when live, as Past when its dates are over, else as
  a search hit. Never gate a running-by-dates event as Current: a free reader
  would open a past event with no paywall. Pins on a category, a tour id, or
  an unread broadcast go through `DeepLinkService.openEventForShortcut`.
- Hub tiles (My Games, Repertoire, Prep, Library) use Discovery's art family
  through `HubSeatedSceneBackdrop`, never the reader's photo. Art pipeline:
  `tool/my_space_hub_art/`, prompts in `docs/hub-my-space-artwork.md`.

## Prep profiles sync between devices and desktop

Profiles and games are stored on the device (`prep/profiles.json`). The
profile definition (name, kind, sources and download options) is also in
`public.prep_profiles`, one row per profile, shared with the desktop Players
workspace. Games are never synced; each device downloads them. Imported PGN
files stay local.

- The rules are one file shared byte for byte with desktop:
  `lib/screens/my_prep/services/prep_cloud_sync.dart` here,
  `lib/desktop/services/prep_cloud_sync.dart` there. Change one, copy it, and
  run `test/prep_cloud_sync_test.dart` in both. The row JSON shape is at the
  top of that file.
- Never drop an unknown key when writing a row, and never change a profile's
  id: desktop, older builds, My Space pins and stars depend on both. A
  source's download options also keep keys this app does not know when the
  reader edits them here.
- The table is additive: builds before 38.5.11 never read or write it.
- Deleting keeps the row with `deleted_at`. Never delete rows.
- A profile holding imported PGN files is never removed by another device's
  deletion. A profile with only imported files has no row and is never written
  as an empty one.
- Stop the previous account's sync (`PrepCloudSync.stop`) before the next
  starts.
- `PrepKind.favorite` profiles have no row.

### Prep pins in My Space

Pins and stars live on the account, profiles on the device. A Prep pin
carries the profile's sources (`params.profile`, `prepPinRecipe`), and
`prepSpaceSyncProvider` rebuilds a missing profile under the same id (from
the pin, or `prep_profile_watches` when starred) and downloads its games. One
own (`mine`) profile per device: another device's own profile joins it.
Deleting a profile in Prep removes its pin, or the pin would rebuild it.
Stars follow the server (`_reconcileWatches`).

## Prep and My Games downloads are import jobs

Contract: `../_hubs/chessever/contracts/import-progress-contract.md`; desktop
implements the same.

- The four core files in `lib/services/import_jobs/` (`import_job_model`,
  `import_progress_copy`, `import_eta`, `pgn_stream_splitter`) and
  `test/import_jobs/core/` are copied from the hub's `import-progress-core/`.
  Never edit or `dart format` them here; `shared_core_checksum_test.dart` pins
  `SHA256SUMS`. Change the hub folder first.
- `finish_prep_download` waits for its row's `register`. Its `false` means
  the server push is queued, so the phone posts no notification of its own.
- iOS background grace (`com.chessever/background_grace` in `AppDelegate`,
  `BackgroundGrace` in Dart) is gated on the native build number
  (`kBackgroundGraceFirstBuild`) so a Shorebird patch on an older binary never
  calls it. Off with `CHESSEVER_BACKGROUND_GRACE=false`.
- Server side: migration `20261214120000_prep_download_lease.sql` is applied
  to production; rollback in `docs/import-progress/prep_download_lease_rollback.sql`.
  Check whether the months-aware `prep-download-check` is deployed before
  relying on it. The older deployed one still works against the new
  `touch_prep_download_progress` (its 3 named arguments resolve to the
  5-argument form), so keep that signature compatible.
