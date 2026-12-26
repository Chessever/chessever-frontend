#!/usr/bin/env bash
# Build the native Apple Watch app (watch/apple) with its widget extension.
#
#   scripts/build_native_watch.sh simulator   Debug, for the watch Simulator
#   scripts/build_native_watch.sh device      Release, unsigned
#   scripts/build_native_watch.sh signed      Release, with the profiles assigned
#                                             to the project (scripts/ci/watch_build.sh)
#
# The app lands in build/native-watch/<config>/ChessEverWatch.app. It carries
# the phone's version, which the embed phase and App Store Connect require.
# SUPABASE_ANON_KEY, the public key, lets it read the feed before the phone has
# sent one. Without it the watch waits for the phone.
set -euo pipefail
cd "$(dirname "$0")/.."
config=Release sdk=watchos signing=(CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO)
case "${1:-}" in
  simulator) config=Debug sdk=watchsimulator signing=(CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO) ;;
  device) ;;
  signed) signing=() ;;
  *) echo 'usage: build_native_watch.sh <simulator|device|signed>' >&2; exit 1 ;;
esac
if [ -n "${SUPABASE_ANON_KEY:-}" ]; then
  # A file, so the key is never part of a command line.
  XCODE_XCCONFIG_FILE="$(mktemp -d)/key.xcconfig"
  export XCODE_XCCONFIG_FILE
  trap 'rm -rf "$(dirname "$XCODE_XCCONFIG_FILE")"' EXIT
  printf 'SUPABASE_ANON_KEY = %s\n' "$SUPABASE_ANON_KEY" > "$XCODE_XCCONFIG_FILE"
fi
version=$(sed -n 's/^version: //p' pubspec.yaml)
xcodebuild -project watch/apple/ChessEverWatch.xcodeproj -target ChessEverWatch \
  -configuration "$config" -sdk "$sdk" -quiet \
  SYMROOT="$PWD/build/native-watch" OBJROOT="$PWD/build/native-watch/obj-$sdk" \
  MARKETING_VERSION="${version%%+*}" CURRENT_PROJECT_VERSION="${version#*+}" \
  COMPILER_INDEX_STORE_ENABLE=NO ${signing[@]+"${signing[@]}"} build
app="build/native-watch/$config-$sdk/ChessEverWatch.app"
test -d "$app/PlugIns/ChessEverWatchWidgets.appex"
echo "$app $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist") ($(du -sh "$app" | cut -f1 | tr -d ' '))"
