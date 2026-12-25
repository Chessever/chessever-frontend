#!/usr/bin/env bash
# Build the native Apple Watch app (watch/apple) with its widget extension.
#
#   scripts/build_native_watch.sh simulator   Debug, for the watch Simulator
#   scripts/build_native_watch.sh device      Release, unsigned
#
# The app lands in build/native-watch/<config>/ChessEverWatch.app. It carries
# the phone's version, which the embed phase and App Store Connect require.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  simulator) config=Debug sdk=watchsimulator ;;
  device) config=Release sdk=watchos ;;
  *) echo 'usage: build_native_watch.sh <simulator|device>' >&2; exit 1 ;;
esac
version=$(sed -n 's/^version: //p' pubspec.yaml)
xcodebuild -project watch/apple/ChessEverWatch.xcodeproj -target ChessEverWatch \
  -configuration "$config" -sdk "$sdk" -quiet \
  SYMROOT="$PWD/build/native-watch" OBJROOT="$PWD/build/native-watch/obj-$sdk" \
  MARKETING_VERSION="${version%%+*}" CURRENT_PROJECT_VERSION="${version#*+}" \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED="$([ "$1" = simulator ] && echo YES || echo NO)" \
  COMPILER_INDEX_STORE_ENABLE=NO build
app="build/native-watch/$config-$sdk/ChessEverWatch.app"
test -d "$app/PlugIns/ChessEverWatchWidgets.appex"
echo "$app $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist") ($(du -sh "$app" | cut -f1 | tr -d ' '))"
