# Tests

## Before a push: `scripts/quick_tests.sh`

It runs every test file you changed, the tests nearest to your change, and the
core set in `test/ci/core_tests.txt`, which guards payments, sign-in, saved
data, links, startup, forced updates and live games.

```bash
scripts/quick_tests.sh                      # against origin/stable
scripts/quick_tests.sh --list               # only show what would run
scripts/quick_tests.sh --base <commit>      # compare with another commit
scripts/quick_tests.sh test/a_test.dart     # only these files
```

"Nearest" follows the imports, and any test that names a changed file or asset.
Almost every change in `lib/` reaches hundreds of tests through import cycles,
so it stops at 40 plain and 12 widget files and prints how many it left out.
GitHub runs those after the push.

All files compile once and each runs in its own engine
(`flutter test --experimental-faster-testing`), so no state leaks between them.
A file that fails runs again alone, and that decides. That Flutter mode carries
on after a compile error, so `scripts/ci/run_tests.py` deletes the previous
build first and stops at the first compile error.

## The full suite on GitHub

`.github/workflows/tests.yml` runs every `test/**/*_test.dart` on free standard
Linux runners with the Flutter version `mobile-release.yml` ships, after every
push to `stable`. It blocks nothing: push and carry on. Four shards of equal
size (`scripts/ci/run_tests.py`) run in the same one-compile mode, then the
Result job (`scripts/ci/merge_test_results.py`) is red when a test failed, a
shard crashed or sent no complete report, a test file ran no test, or the suite
is over budget. Only Result counts: a shard job can be green while its tests
failed.

To test a branch, for example before a risky change lands:

```bash
git push origin HEAD:refs/heads/<your branch>
scripts/ci_tests.sh              # start, wait, print the failures
scripts/ci_tests.sh --run <id>   # wait again for a run that already exists
```

GitHub's free plan runs 20 standard jobs at once for the whole organization,
and release jobs share them, so do not start full runs you do not need.

### When `stable` is red

Whoever pushed the first red commit fixes it, before their next feature. Run the
failing file with `scripts/quick_tests.sh <file>`, then choose one:

1. The app is wrong: fix it.
2. The test is out of date: correct it, or delete it if it does not guard
   something in the list below.
3. It fails only sometimes: delete it, or make it certain. There is no list of
   known failures, so `stable` is either green or needs a fix.

If the author is not around, whoever notices does the same, or reverts.

### The budget

The limits on test files, files with widget tests and running time are at the
top of `scripts/ci/merge_test_results.py`. Over budget, merge or delete tests.
Only the owner raises a limit.

## What deserves a test

Add one for a real bug that users met, or for logic where a mistake costs money,
access or data: payments, sign-in, saved data and sync, links, startup, forced
updates, live games, scoring. Put it in the existing file for that area.

- Test logic with plain `test()`, without building widgets. `testWidgets` is the
  exception, for a flow that only exists on screen, such as a purchase.
- Check what the user gets, not which method was called.
- Find widgets by key or type, not by wording.
- Use fake time. No real delays and no `runAsync` waits.

Do not test looks, spacing, colours, wording, widget structure, constants, or
source files read as text. No golden or image tests. Coverage is not a goal.
`test/smoke/` opens each main screen once at phone and tablet width; add a
screen there only when the app gets a new main screen.

## Not covered

`flutter analyze`, anything that needs a device, `integration_test`,
`patrol_test`, `supabase`, `workers`, and the tests inside `third_party`.
