#!/bin/sh
# A build phase of watch/apple: the phone's boards, pieces, flags and font.
# watchOS cannot read WebP, and a square there is about 50 pixels, so they are
# converted and made smaller once and kept until the originals change.
#   watch_pictures.sh <resources folder> <cache folder> [face]
# `face` leaves out boards and pieces, which a watch face does not show.
set -eu
from="$(cd "$(dirname "$0")/../third_party/chessground/assets" && pwd)"
out="$1" cache="$2/pictures"
if [ "${3:-}" = face ]; then
  rsync -a --delete "$from/../../../watch/flags" "$out/"
  rsync -a "$from/../../../assets/fonts/"Inter-*.otf "$out/"
  exit 0
fi
stamp=$(find "$from" -name '*.0x' -prune -o -type f -print0 | sort -z | xargs -0 shasum | cat - "$0" | shasum | cut -c1-40)
if [ "$(cat "$cache/stamp" 2>/dev/null)" != "$stamp" ]; then
  rm -rf "$cache"
  mkdir -p "$cache/boards"
  for set in "$from"/piece_sets/*/; do
    dir="$cache/piece_sets/$(basename "$set")"
    mkdir -p "$dir"
    sips -s format png -Z 96 "$set"*.webp --out "$dir" >/dev/null
  done
  sips -s format jpeg -s formatOptions 90 -Z 480 "$from"/boards/* --out "$cache/boards" >/dev/null
  rm -f "$cache"/boards/horsey.*.* "$cache/boards/ncf-board.jpg"
  echo "$stamp" > "$cache/stamp"
fi
rsync -a --delete "$cache/piece_sets" "$cache/boards" "$from/../../../watch/flags" "$out/"
rsync -a "$from/../../../assets/fonts/"Inter-*.otf "$out/"
mkdir -p "$out/time"
for mark in classical rapid blitz bullet; do cp "$from/../../../assets/pngs/$mark.png" "$out/time/"; done
