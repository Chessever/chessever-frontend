#!/usr/bin/env bash
# Makes the newest stable patch of one release required on one platform
# (public.app_patch_policy, migration 20261218120000). Called by
# .github/workflows/mobile-patch.yml after `shorebird patch` with
# force_update; by hand, see docs/ci/github-actions-release.md.
#
#   scripts/ci/set_patch_policy.sh <android|ios> <version+build> [patch number]
#
# Needs SHOREBIRD_TOKEN (to look up the patch number when none is given),
# APP_PATCH_POLICY_TOKEN, SUPABASE_URL and SUPABASE_ANON_KEY.
set -euo pipefail

platform="${1:?usage: set_patch_policy.sh <android|ios> <version+build> [patch]}"
release="${2:?usage: set_patch_policy.sh <android|ios> <version+build> [patch]}"
patch="${3:-}"
here="$(cd "$(dirname "$0")" && pwd)"
app_id="${SHOREBIRD_APP_ID:-b14b4d03-902e-48ec-96be-f138b5e7d02e}"

for name in APP_PATCH_POLICY_TOKEN SUPABASE_URL SUPABASE_ANON_KEY; do
  if [ -z "${!name:-}" ]; then
    echo "::error::$name is not set."
    exit 1
  fi
done

if [ -z "$patch" ]; then
  patch=$(shorebird patches list --app-id "$app_id" --release-version "$release" --json |
    python3 "$here/shorebird_patch_source.py" patch-number --platform "$platform" --track stable)
fi
if ! [[ "$patch" =~ ^[1-9][0-9]*$ ]]; then
  echo "::error::'$patch' is not a patch number."
  exit 1
fi

# The token travels in the request body only, never on a command line.
response=$(PLATFORM="$platform" RELEASE="$release" PATCH="$patch" \
  NOTE="mobile-patch ${GITHUB_RUN_ID:-manual}" python3 -I -c '
import json, os
print(json.dumps({
    "p_token": os.environ["APP_PATCH_POLICY_TOKEN"],
    "p_platform": os.environ["PLATFORM"],
    "p_release_version": os.environ["RELEASE"],
    "p_required_patch": int(os.environ["PATCH"]),
    "p_note": os.environ["NOTE"],
}))' | curl -fsS --retry 3 -X POST "${SUPABASE_URL%/}/rest/v1/rpc/set_app_patch_policy" \
  -H "apikey: $SUPABASE_ANON_KEY" -H 'Content-Type: application/json' --data-binary @-)

echo "Required patch for $platform $release is now $patch."
echo "$response" | python3 -I -c 'import json, sys; row = json.load(sys.stdin); print("Row:", row["platform"], row["release_version"], row["required_patch"], row["updated_by"])'
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  echo "- **Required**: $platform $release must run patch $patch (un-force: docs/ci/github-actions-release.md)." >> "$GITHUB_STEP_SUMMARY"
fi
