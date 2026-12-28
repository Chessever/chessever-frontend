#!/usr/bin/env bash
# The Gradle that watch/wear/gradle/wrapper names, checked against $GRADLE_SHA256.
# The repository keeps no wrapper jar, so the release run fetches it itself.
set -euo pipefail
version=$(sed -n 's/.*gradle-\(.*\)-all\.zip/\1/p' watch/wear/gradle/wrapper/gradle-wrapper.properties)
curl -fsSL --retry 3 -o "$RUNNER_TEMP/gradle.zip" "https://services.gradle.org/distributions/gradle-$version-bin.zip"
echo "$GRADLE_SHA256  $RUNNER_TEMP/gradle.zip" | sha256sum --check --quiet
unzip -q "$RUNNER_TEMP/gradle.zip" -d "$RUNNER_TEMP"
echo "$RUNNER_TEMP/gradle-$version/bin" >> "$GITHUB_PATH"
