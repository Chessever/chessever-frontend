#!/usr/bin/env python3
"""Verify the local test toolchain and install exactly the committed packages."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
# Recommended SDK. Only printed as a notice; the hard gates are the
# flutter_test test_api pin vs the lock and bundled Dart vs PATH Dart.
FLUTTER = "3.51.0-0.3.pre"
REVISION = "45805c891c14ffae3c43197b92a43e589014a460"
DART = "3.15.0-118.1.beta"
DEPENDENCY_FILES = (
    "pubspec.yaml",
    "pubspec.lock",
    "packages/chessever_watch_bridge/pubspec.yaml",
    "third_party/chessground/pubspec.yaml",
    "third_party/file_picker/pubspec.yaml",
)
TESTS = (
    "test/phone_update_reminder_test.dart",
    "test/forced_update_policy_test.dart",
    "test/phone_update_prompt_test.dart",
    "test/foreground_task_scheduler_test.dart",
    "test/stockfish_net_test.dart",
    "test/watch/watch_board_labels_test.dart",
)


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def output(*command):
    return subprocess.check_output(command, text=True).strip()


def check_checkout():
    require(
        not Path("pubspec_overrides.yaml").exists(),
        "Local pubspec_overrides.yaml detected. Use a clean checkout.",
    )
    for path in (*DEPENDENCY_FILES, "lib/l10n/app_localizations.dart",
                 "lib/l10n/app_localizations_en.dart"):
        require(Path(path).is_file(), f"Missing {path}. Use a complete checkout.")
    changed = output("git", "diff", "--name-only", "HEAD", "--", *DEPENDENCY_FILES)
    require(not changed, f"Dependency inputs differ from HEAD. Review changes in {changed}")
    lock = Path("pubspec.lock").read_text(encoding="utf-8")
    # Read only Pub's generated test_api stanza. Other packages can share its version.
    match = re.search(r'^  test_api:\n(?:    .*\n)*?    version: "([^"]+)"$', lock, re.M)
    require(match, "Cannot identify test_api in pubspec.lock.")
    return match.group(1)


def check_sdk(locked):
    info = json.loads(output("flutter", "--no-version-check", "--version", "--machine"))
    sdk = Path(info["flutterRoot"])
    manifest = (sdk / "packages/flutter_test/pubspec.yaml").read_text(encoding="utf-8")
    pin = re.search(r"^  test_api: ([0-9.]+)$", manifest, re.M)
    require(pin, "Can't verify the flutter_test pin.")
    print(
        f"Flutter {info['frameworkVersion']} ({info['channel']}) at {sdk}\n"
        f"flutter_test requires test_api {pin.group(1)}, lock has {locked}",
        flush=True,
    )
    # Hard gate: the selected SDK's flutter_test pin must match the lock.
    require(
        pin.group(1) == locked,
        f"This SDK's flutter_test needs test_api {pin.group(1)} but the lock has {locked}. "
        f"Select an SDK whose flutter_test pins test_api {locked} (recommended: Flutter {FLUTTER} beta).",
    )
    if info["frameworkVersion"] != FLUTTER or info["frameworkRevision"] != REVISION:
        print(
            f"Notice: recommended SDK is Flutter {FLUTTER} beta (revision {REVISION}). "
            "This SDK is accepted because its test_api pin matches the lock.",
            flush=True,
        )
    bundled = (sdk / "bin/cache/dart-sdk/version").read_text(encoding="utf-8").strip()
    active = output("dart", "--version")
    # Hard gate: the dart on PATH must be the selected SDK's bundled Dart.
    require(
        active.startswith(f"Dart SDK version: {bundled} "),
        f"Bundled Dart is {bundled} but PATH reports {active}. "
        "Put the selected Flutter bin first on PATH.",
    )
    print(f"Bundled Dart and PATH agree on {bundled}", flush=True)
    if bundled != DART:
        print(f"Notice: recommended Dart is {DART}.", flush=True)
    os.environ["FLUTTER_ROOT"] = str(sdk)
    dart = sdk / "bin/cache/dart-sdk/bin" / ("dart.exe" if os.name == "nt" else "dart")
    return dart, info["frameworkVersion"], bundled


def check_android():
    java_home = os.getenv("JAVA_HOME")
    javac = shutil.which(str(Path(java_home) / "bin/javac") if java_home else "javac")
    require(javac, "Missing javac. Select a full JDK 21 via JAVA_HOME or PATH.")
    require(re.match(r"javac 21\b", output(javac, "-version")), "Select JDK 21 as in mobile CI.")
    sdk = os.getenv("ANDROID_HOME") or os.getenv("ANDROID_SDK_ROOT")
    require(sdk, "Set ANDROID_HOME to the local Android SDK.")
    for item in ("platforms/android-36/android.jar", "ndk/28.2.13676358/source.properties"):
        require((Path(sdk) / item).is_file(), f"Missing Android SDK component {item}")
    print("Found JDK 21, Android platform 36 and the app's NDK 28.2.13676358.")


def check_ios():
    require(sys.platform == "darwin", "iOS checks require a Mac.")
    require(re.match(r"Xcode 27\b", output("xcodebuild", "-version")), "Select Xcode 27.")
    version = output("xcrun", "--sdk", "iphoneos", "--show-sdk-version")
    require(version.startswith("27."), "Select an Xcode with the iOS 27 SDK.")
    print("Found Xcode 27 and the iOS 27 SDK.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--offline", action="store_true", help="Use only cached Pub packages")
    parser.add_argument("--test", action="store_true", help="Run six local Flutter test files")
    parser.add_argument("--android", action="store_true", help="Also check JDK, Android SDK and NDK")
    parser.add_argument("--ios", action="store_true", help="Also check Xcode and the iOS SDK")
    args = parser.parse_args()
    os.chdir(ROOT)
    os.environ.update(FLUTTER_SUPPRESS_ANALYTICS="true", DART_SUPPRESS_ANALYTICS="true")
    locked = check_checkout()
    dart, flutter_version, dart_version = check_sdk(locked)
    if args.android:
        check_android()
    if args.ios:
        check_ios()

    # Flutter's pub wrapper also regenerates tracked lib/l10n files. Use its
    # bundled Dart directly for resolution and never retry without enforcement.
    command = [dart, "pub", "get", "--enforce-lockfile"]
    if args.offline:
        command.append("--offline")
    subprocess.run(command, check=True)
    config = json.loads(Path(".dart_tool/package_config.json").read_text(encoding="utf-8"))
    require(
        config["flutterVersion"] == flutter_version
        and config["generatorVersion"] == dart_version,
        "Generated package configuration uses an unexpected SDK.",
    )
    print(f"Verified locked dependencies, including test_api {locked}.", flush=True)
    if args.test:
        subprocess.run(
            ["flutter", "--no-version-check", "test", "--no-pub", "--concurrency=3",
             "--reporter=expanded", *TESTS],
            check=True,
        )
    check_checkout()


if __name__ == "__main__":
    try:
        main()
    except (KeyError, ValueError, OSError, RuntimeError, subprocess.CalledProcessError) as error:
        sys.exit(f"Environment check failed. {error}\nSee docs/flutter-environment.md for setup.")
