# Physical-device profiling

`tool/mobile_perf.py` profiles the mobile app on one physical phone or tablet
in `--profile` mode. It refuses emulators, simulators and desktop targets, and
the Dart entry points refuse to run anywhere else.

## What it measures

- `scroll200`: a 20 s linear scroll through 100 rows of the event grid, 200
  distinct positions.
- `broadcast`: 23 moves replayed into that grid, six complete snapshots each.
- `dragEngine`: 13 piece drags and 12 replies on a board component, with live
  Stockfish MultiPV lines. The full analysis route does more PV work than this.
- `startup`: Dart entry to first raster, to visible Today content, and to the
  first visible game card of the chosen event, through production navigation.

Each frame row reports build, raster and build-plus-raster p50/p90/p99, frames
over the 120 Hz and device budgets, the display rate and process RSS at both
ends. The 8.33 ms budget is a target: a frame over it is not proof of a missed
presentation.

## Host checks

These need no device:

```sh
flutter test --no-pub test/perf test/live_game_card_provider_test.dart
python3 -m unittest discover -s tool
```

## Device run

Use a dedicated QA device with no personal or store install of ChessEver:
`flutter drive` can replace the app and its data. Place the matching production
Firebase files locally (they are gitignored). Run timing and trace separately,
with other heavy jobs idle, each into a new private directory outside the
checkout.

```sh
flutter pub get --enforce-lockfile
python3 tool/mobile_perf.py check --device "$DEVICE_ID"
python3 tool/mobile_perf.py timing --device "$DEVICE_ID" --dedicated --output "$OUT/timing-1"
python3 tool/mobile_perf.py trace --device "$DEVICE_ID" --dedicated --output "$OUT/trace-1"
```

Then complete onboarding on the device so Today shows events, and run startup
with a define file of the production client configuration (kept outside the
checkout) and an event visible on Today:

```sh
python3 tool/mobile_perf.py startup --device "$DEVICE_ID" --dedicated \
  --output "$OUT/startup-1" --defines "$CLIENT_DEFINES" --event "$EVENT_ID"
```

Startup quits the app by itself once it prints its result, so each repeat
starts from a terminated process.

- Run at least three clean repeats per revision on the same hardware and
  settings. Keep the first launch after install apart from later cold starts.
- Discard incomplete runs and runs where the display rate changed; the
  launcher rejects the ones it can detect.
- Each output directory holds `run.json` (revision, dirty flag, Flutter
  revision, platform). Timing and trace add `integration_response_data.json`;
  startup adds `startup.json`.
- `startup.json` includes `observerUs` and `observerFrames`: the time the
  harness spent finding cards on the UI thread inside the measured window.
  Compare it across revisions before reading a startup change as an app change.

## Caveats

- **Profile mode keeps logging that release strips.** Engine `[SFTRACE]` lines,
  talker console logs, `debugPrint` output and Sentry print breadcrumbs are all
  on (each is keyed on `kReleaseMode`). Numbers are close to release, not equal.
- **Startup runs are real production sessions.** The app starts Amplitude,
  Clarity, AppsFlyer and Sentry with production defines, and `App Launched` is
  sent with `build_mode: release`. Filter the QA device out of analytics.
- **`--event` must be a normal, non-team event.** Team and group events render
  match cards outside `GamesListView`, so startup never finds a game card and
  prints `incomplete` after 60 s.
- Never commit the define file, Firebase files or raw captures.
