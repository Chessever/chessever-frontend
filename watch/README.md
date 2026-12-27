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
- `fixtures/rules.json`: games, clocks, boards, texts and the order of rounds that
  Dart and Swift must agree on. `test/watch/watch_replay_test.dart` writes and checks it.
- `apple/ChessEverWatchChecks`: goes through the app by hand in the Simulator.
- `tools/stub_server.py`: tournaments and live games without any key, for the Simulator.
- `store/apple`: pictures and texts for the App Store.

**The look** is that of the first watch app, which the owner prefers: tournaments
first, one large green board to a screen, flags, titles, the watch's own typeface
(`Style.swift`, `Look.swift`). Another board chosen on the phone replaces the green
one. Do not redesign it without asking.

**No WebSocket, no sockets.** A real watch blocks them for apps like ours and the
Simulator does not ([Apple TN3135](https://developer.apple.com/documentation/technotes/tn3135-low-level-networking-on-watchos)),
so a socket looks fine here and never connects on a wrist. Use URLSession HTTPS.

App and watch face share data in a keychain group, not an app group, so nothing
has to be registered by hand at Apple. The release run creates the two bundle IDs
(`com.chessever.app.watchkitapp` and `.widgets`) and their profiles itself.

## Before a store release, with the owner's yes

- The release run reads the real server once before it builds
  (`RealServerTests.swift`). It is the only place where that is checked.
- Once a version with the watch app is out, every later iPhone release needs
  `watch` on, or the app disappears from people's watches.
- A tester with a real Apple Watch: vibration, battery, wrist movement, live moves
  without the phone.

## Not in this version

- **Alert with the position.** `BoardAlertView.swift` draws the board of a push with
  the category `game`. The server part that sends position and category is on the
  branch `t3/watch-alert-server`; until it is deployed, alerts look as they always did.
- **Android watches.** The Wear OS app and its phone side are on `t3/wear-os-app`.
