#!/usr/bin/env bash
# The check before a push: the tests nearest to your change against
# origin/stable, plus the core set (test/ci/core_tests.txt), compiled once.
#
#   scripts/quick_tests.sh          run them
#   scripts/quick_tests.sh --list   only show what would run
#   scripts/quick_tests.sh --base <commit>      compare with another commit
#   scripts/quick_tests.sh test/a_test.dart     run only these files
#
# Exit code: 0 passed, 1 failed or did not finish. See docs/ci/tests.md.
exec python3 "$(dirname "$0")/ci/quick_tests.py" "$@"
