# ChessEver for Wear OS

The Android twin of `watch/apple`: the same look, pages, texts and order. `core` holds
chess rules, reads and live moves in plain Kotlin, `app` the screens. Both watches and the
phone are held to `watch/fixtures/rules.json`.

It works without a phone and without a sign-in. Followed players, the board chosen on the
phone, a tile and watch-face data are not in this version, because the Android phone app
sends nothing to a watch yet. An earlier form of all of them is in the history before
fcd49327d.

## Build and try

Needs Gradle 9.5 (`gradle/wrapper`) and Android Studio's Java; the repo keeps no wrapper jar.

    cd watch/wear && gradle :core:test :app:assembleTrial
    python3 -I watch/tools/stub_server.py 9 20 port=8123
    adb shell am start -n com.chessEver.app/com.chessever.watch.app.MainActivity --es feed http://10.0.2.2:8123

`trial` is the release as it ships, able to read the test server. Look at every change on
the small (192 dp) and the large (227 dp) round emulator, and with the largest text.

## Version codes

The watch's code is 100,000,000 plus the build number in `pubspec.yaml`. Watch and phone
share one listing, where no code can be used twice and none can ever go down. Google's limit
is 2,100,000,000. Phone codes must stay below 100,000,000; the build checks that.

## Release

`Wear release` on GitHub, by hand and from `stable` only. It signs with the phone app's
upload key, as Google demands for a shared listing. `play` is `nothing` by default:

1. `dry-run`: reads the listing and says what an upload would do.
2. `upload`: puts the bundle on one of the watch's own tracks (`wear:...`) as a draft.

Everything after that is a person's click in the Play Console. Two traps:

- Google's default for an upload is to cancel a running review and send everything.
  `scripts/ci/wear_play_upload.py` asks Google to refuse instead. Never swap it for the
  phone's upload tool, which cannot.
- A phone release that is approved and waits is not "in review" for Google. So the script
  does nothing while a phone release is anything but a draft or public, and the run stops
  while a phone release workflow is running or waiting.
- The other way round, a phone upload would cancel a running watch review. Both phone
  workflows ask first and stop.
- With Managed publishing on, "Publish changes" publishes everything that is approved, also a
  phone release that waits there.

Pictures and texts for the store: `watch/store/wear`.
