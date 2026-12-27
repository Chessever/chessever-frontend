#!/usr/bin/env bash
# The Apple Watch app (watch/apple) inside a release of the iPhone app. Called
# by .github/workflows/mobile-release.yml; scripts/build_native_watch.sh builds.
#
#   scripts/ci/watch_build.sh ids              the bundle IDs that need an App Store profile
#   scripts/ci/watch_build.sh release          build and sign with the profiles that
#                                              `xcode-project use-profiles` assigned
#   scripts/ci/watch_build.sh check-ipa <ipa>  the IPA carries the signed watch app
set -euo pipefail

WATCH_BUNDLE_ID=com.chessever.app.watchkitapp
WIDGETS_BUNDLE_ID=$WATCH_BUNDLE_ID.widgets

fail() { echo "::error::$1"; exit 1; }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist"; }

# The watch face reads what the app keeps in the keychain group both are signed
# for, so a wrong entitlement would leave faces empty without any error.
check_signed() {
  local bundle="$1" id="$2" profile app_id
  [ -d "$bundle" ] || fail "$(basename "$bundle") is missing."
  [ "$(plist "$bundle" CFBundleIdentifier)" = "$id" ] || fail "$bundle is not $id."
  codesign --verify --strict --deep "$bundle"
  profile="$(mktemp)"
  security cms -D -i "$bundle/embedded.mobileprovision" > "$profile"
  app_id="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$profile")"
  rm -f "$profile"
  case "$app_id" in *."$id") ;; *) fail "$id is signed for '$app_id'." ;; esac
  codesign -d --entitlements - --xml "$bundle" 2>/dev/null | plutil -convert json -o - - |
    grep -q "\"[A-Z0-9]*\\.$WATCH_BUNDLE_ID\"" || fail "$id lacks the shared keychain group."
  echo "$app_id $(plist "$bundle" CFBundleVersion)"
}

case "${1:-}" in
  ids) printf '%s\n' "$WATCH_BUNDLE_ID" "$WIDGETS_BUNDLE_ID" ;;

  release)
    [ -n "${SUPABASE_ANON_KEY:-}" ] || fail 'SUPABASE_ANON_KEY is not set.'
    [ "$(grep -c 'PROVISIONING_PROFILE_SPECIFIER' watch/apple/ChessEverWatch.xcodeproj/project.pbxproj)" -ge 2 ] ||
      fail 'The watch app or its widgets got no App Store profile. Check that both bundle IDs are registered.'
    # The only place with the key: does the real server serve a watch at all? A
    # server that is slow just now must not stop an iPhone release.
    swift test --package-path watch/apple/ChessEverCore --filter theRealServerAnswersTheWatch ||
      echo '::warning title=Apple Watch::The real server did not answer the watch app as expected; see this step before releasing.'
    bash scripts/build_native_watch.sh signed
    app=build/native-watch/Release-watchos/ChessEverWatch.app
    check_signed "$app" "$WATCH_BUNDLE_ID"
    check_signed "$app/PlugIns/ChessEverWatchWidgets.appex" "$WIDGETS_BUNDLE_ID"
    for bundle in "$app" "$app/PlugIns/ChessEverWatchWidgets.appex"; do
      [ -n "$(plist "$bundle" SupabaseKey)" ] || fail 'The watch app has no public key.'
    done
    ;;

  check-ipa)
    ipa="${2:?usage: watch_build.sh check-ipa <ipa>}"
    check_dir="$(mktemp -d)"
    trap 'rm -rf "$check_dir"' EXIT
    unzip -q "$ipa" -d "$check_dir"
    phone="$check_dir/Payload/Runner.app"
    watch="$phone/Watch/ChessEverWatch.app"
    check_signed "$watch" "$WATCH_BUNDLE_ID"
    check_signed "$watch/PlugIns/ChessEverWatchWidgets.appex" "$WIDGETS_BUNDLE_ID"
    [ "$(plist "$watch" WKCompanionAppBundleIdentifier)" = com.chessever.app ] || fail 'The watch app belongs to another iPhone app.'
    for key in CFBundleShortVersionString CFBundleVersion; do
      for bundle in "$watch" "$watch/PlugIns/ChessEverWatchWidgets.appex"; do
        [ "$(plist "$phone" "$key")" = "$(plist "$bundle" "$key")" ] || fail "$key differs between iPhone and watch."
      done
    done
    ;;

  *) echo 'usage: watch_build.sh <ids|release|check-ipa <ipa>>' >&2; exit 1 ;;
esac
