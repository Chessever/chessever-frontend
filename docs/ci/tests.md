# Full test suite on GitHub

`.github/workflows/tests.yml` runs every `test/**/*_test.dart` on free standard
Linux runners, with the Flutter version `mobile-release.yml` ships. It runs on
every push to `stable`, and on any branch through the script:

```bash
git push origin HEAD:refs/heads/<your branch>
scripts/ci_tests.sh              # start, wait, print the new failures
scripts/ci_tests.sh --run <id>   # wait again for a run that already exists
```

The script pushes nothing and tests exactly the pushed commit. The branch must
contain the workflow, so rebase older branches on `origin/stable`. A newer run
of the same branch cancels the older one.

| Exit code | Meaning |
|---|---|
| 0 | No new failures |
| 1 | New failures, or an incomplete run |
| 2 | No answer: not pushed, cancelled, or GitHub unreachable |

## How the verdict is made

Four shards each run every fourth test file (`scripts/ci/run_tests.py`). The
Result job (`scripts/ci/merge_test_results.py`) then merges their reports. It is
red when:

- a test that is not in `test/ci/known_failures.txt` fails, never finishes, or
  throws after it finished
- a shard sent no report, or its report has no final total
- a shard's exit code does not fit its report
- a test file in the repo ran no test

So a shard job can be green while tests in it failed: only Result counts.

## Known failures

`test/ci/known_failures.txt` lists what fails on `stable`: `fail` for tests that
always fail, `flaky` for tests that sometimes fail without a code change. When a
`fail` test passes, the report says so; delete its line. A line that a
branch adds excuses nothing until it is on `stable`.

The list was recorded on 2026-12-22 and is the same on macOS and Linux: 33
tests, of 12,074. No test needs a Mac. They fail because the test or the code
is out of date, not because of fonts, sqlite or Stockfish.

## Not covered

- 16 tests that skip themselves: the live Gamebase server, the real Stockfish
  replay, the watch App Store screenshots, a few layouts, and one that needs the
  admin repository next to this one. The report prints the number skipped.
- `integration_test`, `patrol_test`, `supabase`, `workers`, and the tests inside
  `third_party`.
- `flutter analyze`, and anything that needs a device.

## Limits

GitHub's free plan runs 20 standard jobs at once for the whole organization,
so about four runs go at full speed and further ones queue. Release jobs and
the desktop repository share that limit. The script prints when a run is queued. Nothing is cached on purpose: installing Flutter and the packages
takes under a minute, and the repository's cache is full of release caches.
