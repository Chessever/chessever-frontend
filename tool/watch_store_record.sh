#!/bin/bash
# Records the public production responses the watch store screenshots ask for
# (test/watch/watch_store_screenshots_test.dart). Read-only GETs with the
# public anon key; nothing is written to the backend.
set -euo pipefail
cd "$(dirname "$0")/.."
key=$(sed -n 's/^SUPABASE_ANON_KEY=//p' .env | tr -d '"' | head -1)
[[ -n "$key" ]] || { echo 'SUPABASE_ANON_KEY is not in .env' >&2; exit 1; }
missing=build/watch-store/missing.tsv
mkdir -p build/watch-store/fixtures
[[ -s "$missing" ]] || { echo 'Nothing missing.'; exit 0; }
while IFS=$'\t' read -r hash url; do
  [[ -n "$url" ]] || continue
  case "$url" in
    https://oelbsuggrzyqwzmvidju.supabase.co/*)
      curl -fsS -H "apikey: $key" -H "Authorization: Bearer $key" "$url" \
        -o "build/watch-store/fixtures/$hash" || { echo "failed $url" >&2; continue; } ;;
    https://*)
      curl -fsSL -A 'Mozilla/5.0 (Macintosh) ChessEver store screenshots' \
        "$url" -o "build/watch-store/fixtures/$hash" || { echo "failed $url" >&2; continue; } ;;
    *) echo "skip $url" >&2 ;;
  esac
  echo "recorded $url"
done < "$missing"
