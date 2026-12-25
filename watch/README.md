# Native watch apps

`apple/` is the SwiftUI Apple Watch app that will replace the Flutter one in
`lib/watch`. Until then releases use the Flutter app; `CHESSEVER_WATCH_BUILD=native`
makes `scripts/embed_watch_companion.sh` embed this one.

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

## Before a store release, with the owner's yes

- Register at Apple: the extension's ID `com.chessever.app.watchkitapp.widgets`
  and the group `group.com.chessever.app.watch`, for the watch app and its
  extension. Nothing is registered yet; the Simulator does not need it.
- Confirm the Play version codes (above).
- A tester with a real Apple Watch and one with a real Wear OS watch: double
  tap, vibration, battery, wrist movement, live moves without the phone.

## Alert with the position (drawn, not built)

Sending is a server change and needs its own plan and the owner's yes.

- `onesignal-dispatch` adds `fen`, `last_move`, `status` and both players' names and
  countries to the `data` of `game_started` and `game_finished`, plus
  `ios_category: "game"`. It already reads these fields for the texts. OneSignal
  allows 2048 bytes of `data`. Phone builds without support ignore the new fields.
- No picture is made on the server. Apple Watch draws the board in a
  `WKNotificationScene` for the category `game`. On Android the phone draws it in a
  OneSignal `INotificationServiceExtension` and attaches it, and the system passes
  that notification on to the watch. Both can use the reader's board and pieces.
- Both need a store release of the phone app.
- An alert for a big slip is a new kind of push: something on the server has to
  notice the slip and limit how many go out.
- To prove on real devices: that the extra fields reach the watch with a forwarded
  push, and how Wear OS crops the picture.
