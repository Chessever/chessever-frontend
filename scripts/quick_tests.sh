#!/usr/bin/env bash
# Runs the whole test suite, or only the files you name. GitHub runs the same
# script after every push to stable. See docs/ci/tests.md.
#
#   scripts/quick_tests.sh                     everything
#   scripts/quick_tests.sh test/a_test.dart    only these files
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

packages=.dart_tool/package_config.json
if [ ! -f "$packages" ] || [ pubspec.yaml -nt "$packages" ]; then
  flutter pub get >/dev/null || exit 1
fi

# All files run from one entry, in one process. Almost every file imports the
# whole app, so one entry means one compile, and Flutter starts the next
# compile from this one (build/test_cache): only what changed is compiled.
entry=.dart_tool/quick_tests/all_tests.dart
mkdir -p "${entry%/*}"
{
  echo "import 'package:flutter_test/flutter_test.dart';"
  find test -name '*_test.dart' | sort |
    awk -v q="'" '
      { print "import " q "../../" $0 q " as t" NR ";"; files[NR] = $0 }
      END {
        print "void main() {"
        for (i = 1; i <= NR; i++) print "  group(" q files[i] q ", t" i ".main);"
        print "}"
      }'
} >"$entry"

only=()
if [ $# -gt 0 ]; then
  for file in "$@"; do
    grep -qF "group('$file'," "$entry" || { echo "Not a test file: $file" >&2; exit 1; }
  done
  only=(--name "^($(IFS='|'; echo "$*")) ")
fi

log=$(mktemp -d)/output.txt
start=$(date +%s)
# Shown as it happens: waiting for this Mac's shared test queue.
flutter test --no-pub --no-test-assets --reporter=failures-only --file-reporter="json:$log.json" \
  ${only[@]+"${only[@]}"} "$entry" \
  2> >(tee "$log.errors" | grep --line-buffered 'waiting for' >&2) >"$log"
status=$?
took="$(($(date +%s) - start)) s"
if grep -q 'waiting for' "$log.errors" && [ -f "$log.json" ]; then
  began=$(stat -f %B "$log.json") # Flutter opens this file when its turn comes.
  took="$(($(date +%s) - began + 1)) s, after $((began - start - 1)) s in this Mac's test queue"
fi
if [ $status -eq 0 ]; then
  tail -n 1 "$log"
  echo "PASSED, $took."
else
  cat "$log.errors"
  grep -A 25 '\[E\]$' "$log"
  tail -n 3 "$log"
  echo "FAILED, $took. Full output: $log"
fi
exit $status
