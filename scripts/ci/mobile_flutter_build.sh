#!/usr/bin/env bash
# Build the production mobile app with its release dart-defines, through
# Shorebird so the binary can take patches.
#
# Called by .github/workflows/mobile-release.yml and mobile-patch.yml. Public
# client settings preserve Codemagic's build arguments. The upstream Gamebase
# credential is deliberately excluded; only the server proxy receives it.
#
#   scripts/ci/mobile_flutter_build.sh appbundle
#   scripts/ci/mobile_flutter_build.sh ipa --export-options-plist "$RUNNER_TEMP/export_options.plist"
#   scripts/ci/mobile_flutter_build.sh patch-android
#   scripts/ci/mobile_flutter_build.sh patch-ios --export-options-plist "$RUNNER_TEMP/export_options.plist"
#
# appbundle / ipa run `shorebird release` with SHOREBIRD_FLUTTER_VERSION and
# need SHOREBIRD_TOKEN. Only CHESSEVER_PLAIN_FLUTTER_BUILD=true (the release
# workflow's `plain_flutter_build` for an emergency, or for Android alone
# `android_without_shorebird`) builds with plain Flutter, and that binary can
# never take a patch. patch-* run `shorebird patch` for
# PATCH_RELEASE_VERSION on PATCH_TRACK with the same defines, flavor and
# target as the release; Shorebird refuses native changes and carries the
# assets of pubspec.yaml.
#
# This repo is public, so its Actions logs are too. GitHub masks a secret's
# literal value only, while Flutter hands every dart-define to Gradle and Xcode
# base64-encoded ("KEY=VALUE" -> base64), and a failing native step can print
# that encoded list. Each encoded define is registered as a mask before the
# build starts.
set -euo pipefail

target="${1:?usage: mobile_flutter_build.sh <appbundle|ipa|patch-android|patch-ios> [build args...]}"
shift

# dart-define name=environment variable holding its value.
defines=(
  SUPABASE_URL=SUPABASE_URL
  SUPABASE_ANON_KEY=SUPABASE_ANON_KEY
  GOOGLE_WEB_CLIENT_ID=GOOGLE_WEB_CLIENT_ID
  GOOGLE_IOS_CLIENT_ID=GOOGLE_IOS_CLIENT_ID
  RevenueCatAPIKey=REVENUECAT_API_KEY
  SENTRY_FLUTTER=SENTRY_FLUTTER
  AMPLITUDE=AMPLITUDE
  CLARITY_PROJECT_ID=CLARITY_PROJECT_ID
  APPSFLYER_DEV_KEY=APPSFLYER_DEV_KEY
  CHESSEVER_CLOUDFLARE_API_BASE=CHESSEVER_CLOUDFLARE_API_BASE
  ANALYSIS_API_BASE=ANALYSIS_API_BASE
  BOARD_FEED_URL=BOARD_FEED_URL
)

args=()
missing=0
for entry in "${defines[@]}"; do
  key="${entry%%=*}"
  var="${entry#*=}"
  value="${!var:-}"
  if [ -z "$value" ]; then
    echo "::error::$var is not set (dart-define $key)"
    missing=1
    continue
  fi
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    printf '::add-mask::%s\n' "$(printf '%s=%s' "$key" "$value" | base64 | tr -d '\n')"
  fi
  args+=("--dart-define=$key=$value")
done
[ "$missing" -eq 0 ] || exit 1
if [[ "$BOARD_FEED_URL" != https://* ]]; then
  echo '::error::BOARD_FEED_URL must use HTTPS for mobile releases.'
  exit 1
fi
python3 "$(dirname "$0")/validate_client_config.py" --mobile

flavor_args=(--flavor production --target lib/main.dart)

if [ "${CHESSEVER_PLAIN_FLUTTER_BUILD:-}" = true ]; then
  case "$target" in
    appbundle | ipa) ;;
    *) echo '::error::A patch always goes through Shorebird.'; exit 1 ;;
  esac
  echo '::warning::Plain Flutter build, without Shorebird: this binary can never receive a Shorebird patch.'
  flutter build "$target" --release "${flavor_args[@]}" "$@" "${args[@]}"
  exit 0
fi

if [ -z "${SHOREBIRD_TOKEN:-}" ]; then
  echo '::error::SHOREBIRD_TOKEN is not set in the release environment. Store builds go through Shorebird (docs/ci/github-actions-release.md).'
  exit 1
fi

case "$target" in
  appbundle | ipa)
    platform=android
    [ "$target" = ipa ] && platform=ios
    flutter_version="${SHOREBIRD_FLUTTER_VERSION:?SHOREBIRD_FLUTTER_VERSION is not set}"
    # Stockfish compiles the date into its libraries. The commit's own date,
    # which the release's tag records, lets its patches repeat it exactly.
    SOURCE_DATE_EPOCH=$(git log -1 --format=%ct HEAD)
    export SOURCE_DATE_EPOCH
    # A failed Shorebird release fails the build; nothing falls back to a
    # binary that cannot be patched.
    shorebird release "$platform" --flutter-version="$flutter_version" \
      "${flavor_args[@]}" "$@" "${args[@]}"
    ;;
  patch-android | patch-ios)
    platform="${target#patch-}"
    release_version="${PATCH_RELEASE_VERSION:?PATCH_RELEASE_VERSION is not set}"
    track="${PATCH_TRACK:?PATCH_TRACK is not set}"
    extra=()
    [ "${PATCH_DRY_RUN:-}" = true ] && extra+=(--dry-run)
    # The date the release's native code carries, or Android's differs and
    # Shorebird refuses the patch. (Shorebird allows for it on iOS itself.)
    SOURCE_DATE_EPOCH=$(python3 "$(dirname "$0")/shorebird_patch_source.py" \
      native-date --release "$release_version")
    export SOURCE_DATE_EPOCH
    echo "Native code is compiled with the release's date: $SOURCE_DATE_EPOCH."
    # Only hides the warning about files a patch cannot carry.
    # Never --allow-native-diffs or --allow-build-flag-diffs: in CI Shorebird
    # then refuses what a patch cannot carry, and the job fails.
    [ "${PATCH_ALLOW_ASSET_DIFFS:-}" = true ] && extra+=(--allow-asset-diffs)
    # iOS runs the code a patch does not share with its release through an
    # interpreter. Below this Shorebird stops, also in a dry run; allowed, its
    # own limit (20%) stays.
    if [ "$platform" = ios ] && [ "${PATCH_ALLOW_SLOW_IOS:-}" != true ]; then
      extra+=("--min-link-percentage=90")
    fi
    # Less than everyone at first (mobile-patch.yml's rollout).
    if [ "${PATCH_ROLLOUT:-100}" != 100 ]; then extra+=("--rollout=$PATCH_ROLLOUT"); fi
    shorebird patch "$platform" --release-version="$release_version" \
      --track="$track" ${extra[@]+"${extra[@]}"} "${flavor_args[@]}" "$@" "${args[@]}"
    ;;
  *)
    echo "::error::Unsupported mobile target: $target"
    exit 1
    ;;
esac
