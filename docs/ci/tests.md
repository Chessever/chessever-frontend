# Tests

The phone app has a small core of fast logic tests and nothing else. The owner
decided this on January 2, 2027: the old suite cost too much time and machine.
Looks and behaviour are checked on the simulator or TestFlight.

```bash
scripts/quick_tests.sh                      # everything
scripts/quick_tests.sh test/a_test.dart     # only these files
```

The goal is under 15 seconds on the owner's Mac. Almost every file imports the
whole app, so the compile is the cost: all files run from one entry, in one
process, and each compile starts from the one before (`build/test_cache`). Only
the first run in a new checkout compiles everything, which takes longer. The
script also says how long it waited in the Mac's shared test queue.

One process means test files share the app's singletons. Leave them as you found
them: `tearDownAll(() => Supabase.instance.dispose())` after
`Supabase.initialize`, and `phonePrefs()` (`test/support/phone_prefs.dart`) for
preferences. A list of cases is one test with a loop, not a test per case.

Run it before a push. `.github/workflows/tests.yml` runs the same script after
every push to `stable` and blocks nothing. Another branch:
`gh workflow run tests.yml --ref <branch>`.

When `stable` is red, whoever pushed fixes it before their next feature: correct
the app, or correct or delete the test. A test that fails only sometimes is
deleted.

## What the core covers

Only what would seriously hurt and is hard to see on a simulator:

- payments and Premium access
- sign-in, and what a guest made moving to the account
- losing or mixing up saved data, and sync between devices
- links and push taps
- live games, their clocks and results
- what servers, other apps and older app versions depend on
- the shared chess rules: clocks, FIDE rating change, knockout brackets

Add a test only for a real bug in one of these. Put it in the existing file for
that area, as plain `test()` with fake time. When in doubt, do not add it.

Never add: `testWidgets`, golden, layout, wording or animation tests, real
waits, tests of trivial code or mocks, tests that read source as text, or a
second test of the same rule.

## Before a release

`tool/e2e.sh` opens the app on a simulator and goes through its main paths
(`patrol_test/README.md`). Never on each push.

## Not covered

`flutter analyze`, `supabase`, `workers`, the native watch apps, and the tests
inside `third_party`.
