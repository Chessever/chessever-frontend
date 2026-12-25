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
