#!/usr/bin/env bash
# Runs the whole test suite, or only the files you name. GitHub runs the same
# script after every push to stable. See docs/ci/tests.md.
#
#   scripts/quick_tests.sh                     everything, under a minute
#   scripts/quick_tests.sh test/a_test.dart    only these files
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

packages=.dart_tool/package_config.json
if [ ! -f "$packages" ] || [ pubspec.yaml -nt "$packages" ]; then
  flutter pub get >/dev/null || exit 1
fi

if [ $# -eq 0 ]; then
  files=()
  while IFS= read -r file; do files+=("$file"); done < <(find test -name '*_test.dart' | sort)
  set -- "${files[@]}"
fi

# One compile for all files, then a separate engine per file. In this mode
# Flutter carries on after a compile error with the previous build, so that
# build goes first and a compile error fails the run.
rm -rf build/isolate_spawning_tester
log=$(mktemp -d)/output.txt
errors=$log.errors
SECONDS=0
flutter test --no-pub --experimental-faster-testing --reporter=failures-only "$@" >"$log" 2>"$errors"
status=$?
if grep -Eq '(^|: )Error: ' "$errors"; then
  echo "The tests do not compile."
  status=1
fi
if [ $status -eq 0 ]; then
  echo "$(tail -n 1 "$log")"
  echo "PASSED: $# files, $SECONDS s."
else
  cat "$errors"
  grep -A 25 '\[E\]$' "$log"
  tail -n 3 "$log"
  echo "FAILED, $SECONDS s. Full output: $log"
fi
exit $status
