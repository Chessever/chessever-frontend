# Flutter setup for local development and Codex Cloud

This is an optional setup for local tests and Codex Cloud; the normal setup step is still `flutter pub get`. The recommended SDK is **Flutter 3.51.0-0.3.pre** from the beta archive with **Dart 3.15.0-118.1.beta** (framework revision `45805c891c14ffae3c43197b92a43e589014a460`). The verifier only requires that the selected SDK's `flutter_test` pins the same `test_api` as the lock and that `dart` on `PATH` is that SDK's bundled Dart; a different version prints a notice. A floating `beta` channel can move past the compatible release. Keep this SDK separate from the one used for mobile releases.

## Quick start

Use a full Git checkout with Python 3, Git and the [official Flutter SDK archive](https://docs.flutter.dev/install/archive) for your platform. Select the exact version above, verify its archive digest, then put its `bin` directory first on `PATH`. Use its bundled Dart. Start in the repository root.

```bash
python3 scripts/verify_flutter_environment.py --test
git status --short
```

The first run needs access to Pub, GitHub for the locked `flutter-watchos` package, and Google storage for any missing Flutter artifacts. No app environment file, account, signing key, backend connection, emulator or native build is needed. The six test files cover reminder timing, mandatory update policy, prompt widgets, foreground scheduling, the bundled engine asset and Watch board labels. The verifier leaves dependency metadata under `.dart_tool`. Tests also write ignored build caches.

## New Linux x64 Cloud workspace

The following commands install into a new private directory under the selected workspace. Run them in one Bash session from the repository root. They need `curl`, `tar`, `xz` and `sha256sum`. The archive is about 1.5 GiB. Allow several more GiB for extraction, packages and test caches. The SHA-256 below comes from the [Flutter Linux release index](https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json).

```bash
set -eu
tools_dir="$(mktemp -d /workspace/flutter-local.XXXXXXXX)"
archive="$tools_dir/flutter.tar.xz"
curl -fSL --retry 3 -o "$archive" \
  https://storage.googleapis.com/flutter_infra_release/releases/beta/linux/flutter_linux_3.51.0-0.3.pre-beta.tar.xz
echo "fc95c1a7dea918239fcbf05f1b68481276c28690c766b6bfb511f7ec3051473f  $archive" | sha256sum -c -
tar -xJf "$archive" -C "$tools_dir"
export FLUTTER_ROOT="$tools_dir/flutter"
export PATH="$FLUTTER_ROOT/bin:$PATH"
export PUB_CACHE="$tools_dir/pub-cache"
export CI=true
python3 scripts/verify_flutter_environment.py --test
git status --short
```

Keep the printed SDK path. In a later shell set the same `FLUTTER_ROOT`, prepend its `bin` again and point `PUB_CACHE` to the sibling `pub-cache` directory. The first line printed by the verifier reports which Flutter it actually used. On macOS use the matching x64 or arm64 archive and its own checksum.

## Daily use

| Command or flag | Scope |
|---|---|
| `python3 scripts/verify_flutter_environment.py` | Verify the SDK, manifests, lock and path packages. Install exactly the locked dependencies. |
| `--offline` | Resolve from the current Pub cache. Reuse it after one successful install. This flag applies to Pub alone. Flutter itself may need SDK artifacts. |
| `--test` | Run the six local test files with `--no-pub`. Combine with `--offline` for a warm cache. |
| `--android` | Also require JDK 21, `ANDROID_HOME` or `ANDROID_SDK_ROOT`, platform 36 and the app's NDK 28.2.13676358. Mobile CI additionally provisions NDK 27.0.12077973. |
| `--ios` | On macOS also check the selected Xcode 27 and iPhoneOS 27 SDK. The app uses Swift Package Manager. |

Native options are prerequisite checks only. They do not install native tooling, prepare signing, validate a complete build or exercise release automation. For individual tests and analysis after setup, keep automatic resolution disabled.

```bash
flutter --no-version-check test --no-pub test/phone_update_reminder_test.dart
flutter --no-version-check analyze --no-pub test/phone_update_reminder_test.dart
```

## Why use this resolver

The app takes `flutter_test` from the SDK. It requires an exact `test_api` because it depends on internal test APIs. The committed `pubspec.lock` records `0.7.15`. The public Flutter 3.50.3 SDK requires `0.7.14`, while the 3.52 betas checked during this investigation require `0.7.16`. Both the root SDK ranges and the lock's minimum SDK versions are too broad to select the right toolchain.

The verifier calls the selected Flutter SDK's bundled `dart pub get --enforce-lockfile` with `FLUTTER_ROOT` set. Pub checks the entire graph. The Flutter wrapper adds code generation that can rewrite tracked `lib/l10n/app_localizations.dart` even when the lock matches. This setup intentionally uses the existing generated sources for local tests. Regeneration and native plugin preparation are separate development tasks.

The mobile release workflow pins Flutter 3.50.3. Its patch workflow follows the original release. Leave those workflows and release SDKs alone. This local setup resolves the checked-in graph without changing a dependency or overriding the SDK pin.

## If verification fails

- **SDK mismatch** — Check `flutter --version --machine` and `dart --version`. Put the exact archive first on `PATH` and start a new shell if a version manager still selects another SDK.
- **Different inputs** — Inspect `git diff HEAD -- pubspec.yaml pubspec.lock packages third_party` and any local `pubspec_overrides.yaml`. Keep your changes and verify in a clean checkout. The script does not reset files.
- **Missing package or Git revision** — Check access to `pub.dev` and `github.com/flutterwatch/flutter-watchos`. Retry online with the same verifier. Preserve `--enforce-lockfile`.
- **Future SDK or lock change** — Recheck the SDK's `packages/flutter_test/pubspec.yaml` and repeat a fresh forced-lock install and the representative tests. Review any new SDK pin, archive digest and dependency diff explicitly. Avoid a blanket Pub upgrade or a `test_api` override.
