# Native watch apps

`apple/` is the SwiftUI Apple Watch app. It ships inside the iPhone app: Mobile
release with `watch` on builds, signs and embeds it (`scripts/ci/watch_build.sh`,
`scripts/embed_watch_companion.sh`). It replaced the Flutter one in `lib/watch`,
whose `core` the phone still uses to tell the watch what to show.

- `wear/`: the Wear OS app, the same for Android watches, with its own release
  (`wear/README.md`).
- `apple/ChessEverCore`: chess rules, texts, the phone's snapshot, reads and live
  moves. No screens: `swift test` there takes seconds.
- `apple/ChessEverWatch`, `apple/ChessEverWatchWidgets`: the app and its widgets.
  Build with `scripts/build_native_watch.sh simulator|device`. Boards and pieces
  are converted from `third_party/chessground` while building.
- `fixtures/rules.json`: games, clocks, boards, texts and the order of rounds that
  Dart, Swift and Kotlin must agree on. `test/watch/watch_replay_test.dart` writes and checks it.
- `apple/ChessEverWatchChecks`: goes through the app by hand in the Simulator.
- `tools/stub_server.py`: tournaments and live games without any key, for the Simulator.
- `store/apple`, `store/wear`: pictures and texts for the stores.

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
- `watch` is on by default in Mobile release. Leave it on: a public iPhone version
  without it removes the app from people's watches.
- A tester with a real Apple Watch: vibration, battery, wrist movement, live moves
  without the phone.

## Not in this version

- **Alert with the position.** `BoardAlertView.swift` draws the board of a push with
  the category `game`. The server part that sends position and category is on the
  branch `t3/watch-alert-server`; until it is deployed, alerts look as they always did.
