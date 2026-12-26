# Native watch apps

`apple/` is the SwiftUI Apple Watch app. It ships inside the iPhone app: Mobile
release with `watch` on builds, signs and embeds it (`scripts/ci/watch_build.sh`,
`scripts/embed_watch_companion.sh`). It replaced the Flutter one in `lib/watch`,
whose `core` the phone still uses to tell the watch what to show.

- `apple/ChessEverCore`: chess rules, texts, the phone's snapshot, reads and live
  moves. No screens: `swift test` there takes seconds.
- `apple/ChessEverWatch`, `apple/ChessEverWatchWidgets`: the app and its widgets.
  Build with `scripts/build_native_watch.sh simulator|device`. Boards and pieces
  are converted from `third_party/chessground` while building.
- `fixtures/rules.json`: games, clocks, boards and texts that Dart, Swift and
  Kotlin must agree on. `test/watch/watch_replay_test.dart` writes and checks it.
- `tools/stub_server.py`: a live game without any key, for the Simulator.

**No WebSocket, no sockets.** A real watch blocks them for apps like ours and the
Simulator does not ([Apple TN3135](https://developer.apple.com/documentation/technotes/tn3135-low-level-networking-on-watchos)),
so a socket looks fine here and never connects on a wrist. Use URLSession HTTPS.

`wear/` is the Wear OS app (Kotlin, Compose): `core` is the twin of `ChessEverCore`
and is tested with `gradle :core:test`, `app` holds the screens. It builds with
JDK 21 or newer and Android platform 36.

**Open question before the first Play upload:** phone and watch share one Play
listing, so their version codes must never meet. `wear/app/build.gradle.kts`
starts the watch's with 9 (`900000000` + the phone's build number). Play never
lets a code go down again, so the owner confirms this before anything is uploaded.

App and watch face share data in a keychain group, not an app group, so nothing
has to be registered by hand at Apple. The release run creates the two bundle IDs
(`com.chessever.app.watchkitapp` and `.widgets`) and their profiles itself.

## Before a store release, with the owner's yes

- The release run reads the real server once before it builds
  (`RealServerTests.swift`). It is the only place where that is checked.
- Once a version with the watch app is out, every later iPhone release needs
  `watch` on, or the app disappears from people's watches.
- Confirm the Play version codes (above).
- A tester with a real Apple Watch and one with a real Wear OS watch: double
  tap, vibration, battery, wrist movement, live moves without the phone.

## Alert with the position

`onesignal-dispatch` adds `event`, `fen` and `last_move` to the `data` of
`game_started` and `game_finished`, and `ios_category: "game"`
(`board_alert.ts`). The Apple Watch app draws the board for that category
(`BoardAlertView.swift`); phone builds ignore the new fields. Until the function
is deployed, alerts look as they always did.

A round's start push has no position yet: the watch shows the starting position
and asks the feed for the newest one. Test it in the Simulator with `-alerts YES`
once (asks for permission) and `simctl push`; the first push after leaving the
app arrives silently.

Not built: Android watches, where the phone has to draw the picture in a OneSignal
`INotificationServiceExtension`, and an alert for a big slip, which would be a new
kind of push.
