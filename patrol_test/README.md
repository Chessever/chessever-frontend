# End-to-end run

`main_paths_test.dart` drives the real app on a simulator with Patrol: it opens
and signs in, opens a game from Home on the board (a live one while a round is
being played), and shows the Premium screen. It uses the real backend with the test account, writes nothing
and never buys.

Run it once before a release, never on each push:

```bash
dart pub global activate patrol_cli      # once
tool/e2e.sh "iPhone 17 Pro"              # a simulator name
```

It reads `.env.e2e` (template: `.env.e2e.example`), which git ignores. The test
login is described in the hub's `chessever/INFRA.md`; never use a real user's
account.

`E2E=true` switches the app to its E2E start (`lib/e2e/e2e_config.dart`): it
signs in with the test account and shows no prompts. Keys are in
`lib/e2e/e2e_ids.dart`.

Keep it at four paths at most. Everything else is checked by hand on the
simulator or TestFlight.
