# Releases on GitHub Actions

GitHub Actions replacement for Codemagic, which is too expensive now that
both apps are public open source (standard GitHub-hosted runners are free for
public repositories).

| Repository | Workflow file | Replaces (Codemagic) |
|---|---|---|
| `chessever-frontend` | `.github/workflows/mobile-release.yml` | app `chessever-frontend-mobile`, workflow "Flutter-Default Workflow" |
| `chessever_frontend_desktop` | `.github/workflows/desktop-release.yml` | `macos-desktop-release-arm64`, `macos-desktop-release-x64`, `windows-desktop-release`, `linux-desktop-release` in `codemagic.yaml` |
| `chessever_frontend_desktop` | `.github/workflows/desktop-macos-flutter-master.yml` | `macos-desktop-master` in `codemagic.yaml` |
| `chessever_frontend_desktop` | `.github/workflows/desktop-app-store.yml` | Separate universal Mac App Store package and manual App Review submission |

This file covers both repositories (the desktop repo keeps its markdown
docs local, so the shared guide lives here).

## How a mobile version ships

The owner's rule since 2026-12-26: phone changes ship as regular App Store and
Google Play releases. A Shorebird patch is only for an extreme situation, or for
a fix that is really needed.

1. Finished work lands on `stable` with its version bump.
2. The owner tests it on a phone (a local install or a `store: testing` build).
3. With their yes for the submission, that version goes to store review.
4. With their yes for the release, it goes out to everyone.

**The exception: a patch.** It needs the owner's yes for that exact patch.

1. Keep it small: only the fix, not a whole version ([why](#slow-ios-patches)).
2. Publish it on the `staging` track ([how](#shorebird-patches-mobile-patchyml))
   and try it on a real phone, on an iPhone too when it is for iOS.
3. With the owner's yes again, give it to everyone: **Mobile update control**,
   `promote`, moves the very patch that was tested.
4. The fix also goes into the next store release, so new installs get it.

**If a whole version ever goes out as a patch**, the store gets the exact
`version:` the patch was made from, best the very build testers had: a patch made
from `40.12.0+4294` is followed by build 4294 as 40.12.0 in the stores. Phones
that have the patch then see no update dialog, because they already run that
version ([docs/phone_update_reminder.md](../phone_update_reminder.md)). A higher
store version is a new version to patched phones, and they are offered it.

**What cannot be a patch** (see the table below) goes to the store only.
Patched phones are then offered it by themselves: the patch tool refuses native
changes, so no patch can name that version. To make people take it, raise
`min_app_version`; it looks at the store build, not at the patch.

## Mobile release

Actions -> **Mobile release** -> Run workflow, on `stable`.

GitHub Actions is the production mobile build service. Do not trigger Codemagic.
GitHub cancels a job that finds no free Mac within 15 minutes ("not acquired by
Runner"): nothing was built, so re-run the failed job, and keep other `xcode-27`
jobs (Watch companion check, iOS patches) out of its way.
By default a run uploads to **TestFlight** and **Google Play internal testing**
and submits nothing for review. Submitting for review is a deliberate choice
(`store: review`), usually made instead in the store consoles by promoting a
build that testers have already checked. Store submission and public release
stay separate: every submitted version must wait for a person to release it.

| Input | Default | Effect |
|---|---|---|
| `android` | on | Build the App Bundle on `ubuntu-24.04` |
| `ios` | on | Build the IPA on the `xcode-27` image (newest Xcode 27: App Store Connect requires the iOS 27 SDK; `macos-26` has only Xcode 26.x) |
| `watch` | on | Include the Apple Watch app (`watch/apple`) in the IPA. Only matters with `ios`; Android-only runs ignore it. Leave it on: a public iPhone version without it removes the app from people's watches |
| `store` | `testing` | `testing`: upload the IPA to TestFlight and the AAB to the Play `internal` track, no review. `review`: submit Google Play `production` and App Store versions for review, held for manual release. `build-only`: upload nothing and keep the AAB/IPA as run artifacts |
| `managed_publishing_confirmed` | off | `review` only. Confirm Managed publishing is ON in the production app's Play Console; required for Android submissions on every run |
| `android_draft` | off | `review` only. Upload Android to Play production as a draft, without review or rollout; does not require Managed publishing confirmation |
| `replace_pending_ios_review` | off | `review` only. Explicitly replace an earlier review or approved manual hold with this version; release remains MANUAL |
| `source_run` | empty | Reuse the AAB/IPA from a successful Mobile release run instead of compiling again |
| `source_sha` | empty | Full reviewed source commit SHA; required with `source_run` |
| `upload_symbols` | off | Keep R8 `mapping.txt` and dSYMs as run artifacts for 7 days |
| `plain_flutter_build` | off | Emergency only (Shorebird down): build with plain Flutter; that binary can never take a patch |
| `android_without_shorebird` | off | Android only: build with plain Flutter of the same version, to tell a fault of Shorebird's engine from our own. Signing, defines and Play upload stay the same and iOS still goes through Shorebird. That binary can never take a patch and gets no `shorebird/*` tag, so give it a version and build number of its own |

Codemagic built both platforms one after the other on a single Mac. Here they
run in parallel, each on its own free runner. Independent setup steps also use
GitHub's native `background: true` with `wait-all` barriers before consuming
their tools or environment changes. Failures at a barrier stop the build.
The release commands explicitly select the production flavor and `lib/main.dart`.
`BOARD_FEED_URL`, the HTTPS origin of the deployed feed Worker, comes from the
organization secret of that name (shared with this repository only), with the
repository variable as a fallback. Without it the mobile build stops. For local
builds add `BOARD_FEED_URL=https://feed.chessever.com` to `.env`.
Build-only runs retain the AAB and IPA for seven days. The remaining commands run
in the same order:

To upload an already validated build, set `source_run` and `source_sha` to
the successful build-only run and its exact commit, with `store` set to
`testing` or `review`.
The downloader requires a successful manual `stable` run of this workflow in
this repository and verifies the complete version plus build number against
the current `pubspec.yaml`. Pull-request, fork, failed, and mismatched-version
artifacts are rejected before download. Signing and compilation are skipped;
the protected store steps upload the original validated binaries.

When Android's Managed publishing hold is not yet verified, `android_draft`
allows uploading its binary without sending it for review or changing rollout.
After the hold is verified, promote the uploaded draft and send it for review
in Play Console. Do not upload the same Android version code twice.
Each platform's job has its own concurrency group, so a slow iOS submission
does not block Android; two submissions for the same platform stay serialized.

| Codemagic step | GitHub step |
|---|---|
| Flutter `stable`, Xcode 27 (newest on the image; ITMS-90725 requires the iOS 27 SDK), Java 17 | `subosito/flutter-action` (stable), `xcode-select` newest `Xcode_27*`, `setup-java` 17 |
| Post-clone: decode `GOOGLE_SERVICES_JSON`, `GOOGLE_SERVICE_INFO_PLIST` | "Write Firebase config ..." steps |
| Code signing: `app-store-connect fetch-signing-files com.chessever.app --type IOS_APP_STORE --create`, keystore | "Set up code signing" (same `codemagic-cli-tools` 0.70.0 command); keystore is written to the git-ignored `android/key.properties` that `build.gradle.kts` already reads |
| Pre-build: NDK 27.0.12077973 + 28.2.13676358, required-variable check, `aps-environment` check, `xcode-project use-profiles` | "Install Android NDKs", the checks in each step, "Set up code signing" |
| `flutter build appbundle --release <defines>` | `scripts/ci/mobile_flutter_build.sh appbundle`: `shorebird release android` (public client defines; upstream Gamebase key excluded) |
| `flutter build ipa --release --export-options-plist ... <defines>` | `scripts/ci/mobile_flutter_build.sh ipa --export-options-plist ...`: `shorebird release ios` |
| Post-build: embedded profile must carry production APNs | "Check IPA signing" |
| Store upload | `scripts/ci/mobile_store_submit.sh <platform> <testing\|review>`: `testing` uploads Android to the `internal` track and iOS to TestFlight (`scripts/ci/testflight_upload.py`); `review` submits Android production with Managed publishing confirmed and iOS App Store review with explicit `--release-type MANUAL` |
| Email to info@, brky29cn@, flutterdev77@ | Not ported. GitHub emails the person who started a failed run. |

### Shorebird: every store build can take patches

Store builds go through `shorebird release` (Shorebird CLI pinned in
`SHOREBIRD_CLI_VERSION`, Flutter in `SHOREBIRD_FLUTTER_VERSION`, both at the
top of `mobile-release.yml`; 1.6.159 and 3.50.3, the Flutter stable the
store builds shipped on). Same flavor (`production`), entrypoint, dart-defines,
signing and watch embedding as before. A store build without Shorebird can
never be patched, so:

- **No token, no build.** `SHOREBIRD_TOKEN` (a Shorebird API key) is a secret
  of the `release` environment; a local copy for CLI checks is in
  `~/.chessever-secrets/shorebird.env` (mode 0600; source it, never print it).
  Without it the job fails. `plain_flutter_build` is the one way round, for a
  Shorebird outage only: that binary never takes a patch.
- **Bumping Flutter**: change `SHOREBIRD_FLUTTER_VERSION` only to a version in
  `shorebird flutter versions list` for the pinned CLI, and bump the CLI with
  it when needed. Older releases keep being patched with their own Flutter.
- **Every release is tagged.** After a successful Shorebird release (not with
  `source_run`, `plain_flutter_build`, or for Android `android_without_shorebird`) the `Tag Shorebird release` job pushes
  `shorebird/<version+build>` (e.g. `shorebird/40.6.11+4176`) on the commit it
  built, annotated with its platforms and whether the IPA carried the watch.
  Patches for that release are built from this tag.
- Reusing artifacts (`source_run`) uploads the binaries of a run that already
  made the Shorebird release; it does not make another.

### Shorebird patches (`mobile-patch.yml`)

> **No patch without the owner's explicit yes for that specific patch**, silent
> or forced, to any version (standing rule, 2026-12-23). A yes to a fix, a push
> or an earlier patch is not a yes to publish. Say what it changes, which
> versions and platforms get it, and whether it is silent or forced, then wait.
> A `dry_run` publishes nothing and needs no yes.

A patch replaces the app's Dart code on phones without a store review. It
belongs to exactly one release (version+build); patch numbers start at 1 for
each release, and a phone only ever gets patches of its own release.

Only for the exception described [above](#how-a-mobile-version-ships): phone
changes normally ship as store releases.

**Can this fix be a patch?**

| The fix changes | Ship it as |
|---|---|
| Dart code in `lib/` only | Patch |
| Dart code plus a pure-Dart package bump in `pubspec.lock` | Patch, with `allow_dependency_changes` after checking the package has no native code |
| Assets listed in `pubspec.yaml` (images, JSON, an icon used for the first time) | Patch: Shorebird carries them for releases built with Flutter 3.50.2 or later (40.10.0 on), up to 100 MB and 500 files. A phone installs code and assets together or not at all |
| A new font family or weight, launcher icons, splash screens | **Store release** |
| Anything in `android/`, `ios/`, `watchos/`, the native folders of `third_party/`, a plugin with native code, Info.plist, entitlements, Gradle, Pods, the Stockfish net or other native libraries | **Store release** |
| A `--dart-define` value (a rotated client key) | Store release: a patch must use the release's exact defines |

The workflow enforces the table: it fails with "needs a store release" when
the fix touches native code (`android/`, `ios/`, `watchos/`, or those folders
under `third_party/` and `packages/`) or `pubspec.lock` (without the override)
since the release's tag, and Shorebird itself refuses native, asset (without
the override) and dart-define differences (it keeps a hash of every define with
the release). A patch builds with the Xcode named in its release's tag when the
runner still has it, and warns when Xcode or the build script changed since.
Never pass `--allow-native-diffs`.

#### Slow iOS patches

On iOS only the code a patch shares with its release runs at full speed; the
rest goes through an interpreter. Android has no such limit. Try every iOS patch
from `staging` on a real iPhone, with Low Power Mode off, before the public gets
it. A whole version shares less than a small fix: all of 40.12.9 on 40.10.0+4258
shared 80.5%, the seven files of its section fix alone 90% or more.

- The iOS job says the share in a **Shared code** step, also in a `dry_run`. It
  stops below 90% and publishes nothing.
- `allow_slow_ios` lets a lower share through, for a try on `staging`. It is not
  a yes to publish.
- 90% is no promise: what counts is which code is left out. Compare the start,
  scrolling Home, stepping through a long game with the engine, and the opening
  tree with the store build on the same phone. No emulator, simulator or
  TestFlight build shows this.
- To share more, patch less: `fix_commits`, or one commit made from the
  release's tag with only the fix.

**Patch silently (the default).** Land the fix on `stable` as usual (with its
version bump). Then Actions -> **Mobile patch** -> Run workflow on `stable`:

| Input | Default | Effect |
|---|---|---|
| `android`, `ios` | on | Platforms to patch |
| `releases` | `latest` | `latest` (the newest `shorebird/*` tag) or a list, `40.6.11+4176,40.6.12+4177`: one job per release and platform |
| `fix_commits` | empty | Fix commit SHAs on `stable`, applied in order to each release's tag. Empty: build from the `release/<version+build>` branch, which starts at the tag |
| `track` | `stable` | `staging` / `beta` reach only builds that ask for that track; `stable` reaches every phone on the release |
| `rollout` | `100` | Share of phones that get it at first; raise it later with **Mobile update control** (`rollout`). It can only go up |
| `allow_asset_changes` | off | Leave it off. Shorebird carries `pubspec.yaml` assets by itself; this only hides the warning about files it can not carry, which are then missing on the phone |
| `allow_dependency_changes` | off | Accept `pubspec.lock` changes you checked are Dart-only |
| `allow_slow_ios` | off | iOS: go on below 90% shared code ([why not](#slow-ios-patches)) |
| `dry_run` | off | Build and verify the patch, publish nothing |

**A whole version as a patch** (not the routine, see [above](#how-a-mobile-version-ships)). Point the release's branch
at the commit of `stable` that was tested, and leave `fix_commits` empty:

```bash
git push origin '<commit>:refs/heads/release/40.10.0+4258'
```

**What version a patched phone runs.** `pubspec.yaml` keeps the release's own
version, which Shorebird compares. `codeVersion`
(`lib/services/code_version.dart`) is what the store dialog and the profile page
show, and it moves on only with a whole version: from a release branch, or when
the picked commits add up to one. A phone with a few picked fixes is still
offered the store's version.

The plan job tries the fix on every requested release first. A release whose
source the fix does not apply to is **skipped** and listed in the run summary
(patch it from its own `release/<version+build>` branch); a fix that needs a
store release fails the run. Each patch job runs in the `release`
environment (deploys from `stable` only). A patch is always published silently.

**How a silent patch arrives.** Shorebird downloads it at launch, and an app
that stays open asks again when it is resumed an hour or more later (40.10.0).
The next cold start runs it; nothing is shown. A patch that crashes while
booting is marked bad on that phone and never tried again.

### Update control (`mobile-update-control.yml`)

> **No `gentle` or `force` for the public until one iPhone and one Android have
> shown the whole flow**: the app ending itself off screen, the Android
> restart, the iPhone prompt, and the return to the same place. Remove this
> note, and the one in the workflow's `action` input, once they have.
>
> On Android also check: open the app from a push or link, go back to Home,
> leave for a minute and return (the old game must not open again); lock the
> phone for a minute (it starts afresh after unlocking); read a page in the
> in-app browser tab for a minute and go back.

Actions -> **Mobile update control** -> Run workflow on `stable`. It builds
nothing. Phones with the app open react within about 15 seconds (Realtime),
others at the next launch or resume.

| To do this | `action` | Other inputs |
|---|---|---|
| See rules, patches and adoption | `status` | |
| Force a published patch | `force` | `releases` (default `latest`), `patch` |
| Force it, live games included | `force` | the same, and `urgent` |
| Apply quietly when people leave the app | `gentle` | `releases`, `patch` (optional) |
| Force the newest patch of every release | `force` | `releases`: `all`, `confirm`: `ALL` |
| The same for some builds | `force` | `releases`: `4231-4260` or `4231-`, `confirm`: `ALL` |
| Stop forcing | `clear` | the same `releases` and `platform` as the force |
| Leave one release out of a wider rule | `silent` | `releases` |
| Stop everything at once | `off` (`on` undoes it) | |
| Take a bad patch back | `rollback` | `releases`: one version, `patch` |
| Undo that | `rollforward` | the same |
| Offer a staged patch to more phones | `rollout` | `releases`, `patch`, `percentage` |
| Give everyone the patch testers have on `staging` | `promote` | `releases`: one version, `patch`, `percentage` (optional), `dry_run` off |

An urgent fix, step by step: the owner's yes, **Mobile patch** (silent), check
it on a phone, the owner's yes to force it, then `force` that patch number. `force` refuses a number that is not live on
`stable`. `rollback` removes the force first, rolls the patch back, and leaves
a rule that moves phones off it quietly; `clear` that rule some days later, and
before the next patch, which would not be silent otherwise. A patch that is only
on `staging` or `beta` is rolled back without a rule.

`promote` publishes: it needs the owner's yes like **Mobile patch** does. It
builds nothing, so it needs no Mac. It only checks until `dry_run` is off, and
it refuses a number that is not the newest live one on `staging`, and a release
that a `gentle` or `force` rule still covers.

**What people notice** (40.10.0 and later):

| | Android | iPhone |
|---|---|---|
| `gentle` | No message. Twenty seconds after the app is left or the phone locked, it ends itself; the next open is a fresh start on the patch, in the same section for half an hour | The same, not while the phone is locked |
| `force` | The same, or a five-second countdown while browsing, then the app restarts where it was | The same as `gentle`: iOS lets no app reopen itself |
| `urgent` | The countdown also comes over a live game, the Feed or a Botvinnik chat | One prompt, "Close and Update"; the reader opens the app again |

With a screen reader on, Android shows no countdown: the patch waits for the app
to be left, or, when urgent, for a tap on Restart.

None of it happens during a purchase, a sign-in, a system file picker, a
download or import, picture-in-picture or typing, while a link is opening, on
pages other than the main lists, or on a board with the reader's own moves or
notes, urgent or not. Whatever the server says, a phone restarts itself once
per patch and twice a day at most, and a restart that fails leaves the app
usable.

**The table.** `public.app_patch_policy` (migrations `20261218120000` and
`20261222180000`), one row per `platform` (`android`, `ios`, `all`) and
`release_version` (`40.10.0+4260`, a build range `4231-4260`, or `*`). `off`
beats every row; otherwise the closest row counts: exact, range, `*`, then a
platform over `all`, then the newest. A missing, wrong or unreadable row means
silent, and so does a release without a patch. Every change is kept in
`app_patch_private.audit`. Builds 40.6.11 to 40.9.1 obey only `required_patch`
of their exact release, which none of these actions sets; force them by hand:

```sql
select public.set_app_patch_policy('<token>', 'ios', '40.9.1+4232', 2, 'why');
```

**Testers.** `staging` and `beta` patches reach only accounts whose
`auth.users.raw_app_meta_data` has `patch_track` set to that track. Only the
server can write it; the account signs in again to pick it up.

**Phones a patch cannot reach** (an older release the fix does not apply to,
a fix that needs native code, builds without Shorebird, which is everything
before 40.7.0): raise the store
minimum, Firebase Remote Config `min_app_version` (semver, e.g. `40.6.12`).
Every build since 39.x reads it live and blocks below it with the store
update dialog (`docs/phone_update_reminder.md`). For an urgent fix: patch and
force the releases that can take it, then raise `min_app_version` for the
rest once the new store version is live.

**Checking a patch on a device.** Install the TestFlight / internal build of
that release, open it online, wait a minute, fully quit and reopen. The foot of
the profile page then names the new version over "Build 4258 of 40.10.0, patch
1". A build installed from a Mac cannot take patches. Sentry tags every event
with `shorebird_patch` and `code_version`, and Amplitude gets `App Patch
Applied` on the first launch that runs a new patch. `app_version` and the crash
release stay the store build's.

### Testing builds (the default)

- **Android:** the bundle goes to the `internal` track as a completed release.
  Internal testing is not covered by Managed publishing and skips review, so
  testers on the internal list get it within minutes (Google reviews only the
  first internal release, or the next one after a rejection). To ship it,
  promote that release to production in Play Console and send it for review
  there; do not upload the same version code again.
- **iOS:** `testflight_upload.py` verifies the production package identity and
  full source version, uploads only when that build is absent, and stops. It
  never adds `--app-store` or `--testflight` (external beta review). Internal
  testers see the build once Apple finishes processing, usually 5 to 15
  minutes; `ITSAppUsesNonExemptEncryption` is `false` in `Info.plist`, so no
  export-compliance question blocks it. To ship it, pick that build for the
  next version in App Store Connect and submit it with manual release.

### Apple Watch app (`watch`)

The native watch app (`watch/README.md`) ships inside the IPA. With `watch` on,
the iOS job also:

1. registers `com.chessever.app.watchkitapp` and its `.widgets` extension if they
   are missing, so `fetch-signing-files` creates their App Store profiles and
   `use-profiles` assigns them and adds them to the export options;
2. reads the real server once the way a watch does (only a warning when that fails),
   then builds the watch app, signed with those profiles;
3. builds the IPA with `CHESSEVER_WATCH=require`, so the embed phase refuses a
   missing or mismatched watch app, and checks the watch app inside the IPA.

With `watch` off the embed phase is told `CHESSEVER_WATCH=skip` and the IPA is
iPhone-only; the run warns about it. The watch app is part of the iPhone app since
40.13.1, so an iPhone update without it removes the app from users' watches: turn
`watch` off only when the owner asked for it.
App Store review (not TestFlight) also needs Apple Watch screenshots.

The **Watch companion check** workflow builds the watch app for the Simulator and,
unsigned, for a watch, and a Simulator iPhone app without and with it, on every
push that touches the watch code. It needs no secrets and signs or uploads nothing.

### Review without automatic release

Applies only to `store: review`.

- **Android:** Before starting a submission, open production ChessEver in Google
  Play Console -> Publishing overview and verify **Managed publishing is on**.
  Only then select `managed_publishing_confirmed`. Google does not expose this
  setting in the publishing API; a successful upload cannot prove the hold is on.
  The preflight and submission script both refuse Android submission without
  this per-run confirmation. A production release is sent for review; after
  approval it must stay in Changes ready to publish until a person publishes it.
  Internal-track upload does not provide this review-and-hold behavior.
- **iOS:** The upload command includes `--app-store --release-type MANUAL`, waits
  for build processing, and submits for App Review. Approval must leave the
  version in Pending Developer Release. There is no automatic-release option
  in the submission script. Replacing an existing review requires the separate,
  explicit `replace_pending_ios_review` input.

Apple can approve the previous version while the next binary is building.
The shared `scripts/ci/app_store_review.py` controller handles that race on iOS
and Mac: it verifies the production package identity and full source version,
uploads only when that build is absent, and waits for a VALID build before
replacing anything. Explicit replacement withdraws the older unreleased version
and updates its existing version slot, preserving screenshots and review details.
It never releases a version. A retry of the same submitted build leaves its
review intact. Apple documents withdrawal from
[Pending Developer Release](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/remove-a-submission-from-review/).

The publisher runs silently with its stdout/stderr captured in memory. Public
logs contain a selected receipt (app, platform, version, build, review state and
MANUAL release), rather than App Store resource dumps containing callback URLs
or review-account metadata. Failed commands expose only numeric error codes.

### Promote a build testers already have (no rebuild)

A `store: testing` run keeps no artifacts, so `source_run` cannot reuse it,
and a new run would make another binary and another Shorebird release.
Send that exact build to review instead:

- **Android:** Actions -> **Mobile store promote** (`mobile-store-promote.yml`)
  on `stable`, `version_code` = the build number in `pubspec.yaml`. It checks
  the version code is on the `internal` track, then sets the production
  release to it (`google-play tracks set-release`: full rollout, priority 5,
  `mobile_release_notes.json`). Nothing is uploaded. Same rules as `review`:
  `managed_publishing_confirmed` after checking Publishing overview, or
  `draft` to put it on production without review.
- **iOS:** no workflow needed. In App Store Connect (or `asc`), create the
  version with release type MANUAL, attach the VALID build, set What's New
  from `mobile_release_notes.txt`, and submit. Stop if another version is
  waiting for review or for developer release.

- Release notes live in `scripts/ci/mobile_release_notes.txt` and the matching
  Play JSON file. Update them when preparing the next store submission.
- Both jobs use the protected `release` environment and start as soon as the
  run is dispatched, so inspect the exact `stable` commit before dispatching.
  Dispatching allows building and submitting; it does not authorize public
  store release.
- `codemagic-cli-tools` is a pinned open-source signing/upload utility running
  on GitHub's runners. Using it does not start a Codemagic build or use its
  hosted service.

See [GitHub's parallel-step syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idstepsbackground)
and [Google's Managed publishing requirements](https://support.google.com/googleplay/android-developer/answer/9859654).

## Desktop release

In `chessever_frontend_desktop`: Actions -> **Desktop release** -> Run
workflow, on `main`. The release scripts under `scripts/` run unchanged; the
workflow gives them the `CM_*` variables they read (`CM_BUILD_DIR`,
`CM_BRANCH`, `CM_BUILD_URL`, ...).

| Input | Default | Runner | Replaces |
|---|---|---|---|
| `macos_arm64` | on | `macos-26`, Xcode 26.6 | `macos-desktop-release-arm64` |
| `macos_x64` | on | `macos-26`, Xcode 26.6 | `macos-desktop-release-x64` |
| `windows` | on | `windows-2022` (Visual Studio 2022, Inno Setup 6) | `windows-desktop-release` |
| `linux` | on | `ubuntu-24.04` (same glibc floor as Codemagic's `linux_x2`) | `linux-desktop-release` |
| `publish` | on | | Off passes `--skip-upload` / `-SkipUpload`: still builds, signs and notarizes, uploads nothing to R2 |

Each job runs Codemagic's steps in Codemagic's order: Telegram "started",
verify environment, `flutter pub get`, the same pre-flight tests, build,
publish, success marker, then Telegram "finished" (always, read from the
marker). Runs with `publish` off keep the installers (`.dmg`, `.exe`,
`.deb`) as run artifacts for 7 days so they can be tried by hand, and their
Telegram messages say "(dry run)". Published runs keep none; the installers
are on R2.

- **macOS.** Both architectures build on Apple Silicon, as on Codemagic
  (`MACOS_ENGINE_ARCH` selects the slice). The frozen names hold: Apple
  Silicon publishes as updater platform `macos` with `Chessever.dmg`, Intel
  as `macos-x64` with `Chessever-intel.dmg`, and
  `scripts/codemagic_publish_macos.sh` still decides them. The Developer ID
  `.p12` goes into a temporary keychain using the same `keychain`,
  `app-store-connect profiles get SUW9J8GQ8V` and `xcode-project use-profiles`
  commands Codemagic ran.
- **Concurrency.** The four jobs publish in parallel, as on Codemagic;
  `r2_publish_release.py` updates the manifests with ETag compare-and-swap.
  Whole runs are queued (`concurrency: desktop-release`) so two versions never
  prune each other.
- **Runner sizes.** Free macOS runners have 3 vCPUs and 7 GB of memory, far
  less than Codemagic's `mac_mini_m4`. Every platform job has a 30-minute hard limit, an iOS store review 100; build steps stop after 20 minutes.
- **Linux.** `codemagic_publish_linux.sh` launches the built app with
  `--verify-release-env`, and the GTK runner opens a window first. Hosted
  Ubuntu has no display, so the publish step runs under `xvfb-run`.

**macOS desktop (Flutter master)** ports `macos-desktop-master`: unsigned,
ad-hoc signed, never published, zipped `.app` kept for 7 days. It reads only
the app-config organization secrets, so it needs no `release` environment and
no approval.

**Mac App Store review** builds the separate universal store edition with
`MAC_APP_STORE=true`, Apple purchases, sandboxed engines and App Store updates.
It uses its own application/installer identities and provisioning profile;
direct downloads keep their existing Stripe and updater behavior. The default
`submit_review` input uploads and submits with `--release-type MANUAL`.
Unchecked, it uploads to App Store Connect only. Replacing an existing pending
review requires the separate `replace_pending_review` input. Its signing job
receives no R2 publisher or Telegram credentials.

## Telegram run updates

Release runs post to the General topic of the ChessEver team group through
`@chesseverfeedbackbot`. `scripts/ci/telegram_run_updates.py` (copied verbatim
into the desktop repository) does the posting:

- **Release workflows** (Mobile release; Desktop release, Mac App Store review
  and macOS Flutter master on desktop) have a `Telegram updates` job with no
  `needs` and no environment. It posts one message when the run starts, edits
  it as each job is queued, runs (with the current step), succeeds or fails
  (with the failed step), then sends one reply with the result. Edits don't
  notify phones; the reply does.
- **Watch companion check** runs on pushes, so it posts only when it fails.

That job is the only one that writes to the chat, so parallel jobs never
overwrite each other's lines. It reads job results with `actions: read` and
never sees signing material. Every Telegram step is `continue-on-error`:
an outage or missing secret never fails a release.

`TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHAT_ID` are organization secrets visible to
all repositories. The desktop `release` environment still holds its own pair
for the Codemagic-parity per-platform notices, which go to the desktop release
chat; environment secrets override organization ones of the same name, which
is why the update job runs outside that environment. The token is used only
inside request URLs and errors never print them. Never echo it or pass it on a
command line.

## Store review messages

`store-status.yml` reads the review state of the iPhone, Mac and Android apps
every 15 minutes, and after each Mobile release or promote run, and hands it to
the `chessever-feedback` Worker (`apps/feedback` in `chessever_cloudflare`, whose
README explains the rest). The Worker posts to the team group only when a state
changed, in the same group as the run updates above (this job hands it the
group's id). It also gets Apple's webhook, so iPhone and Mac changes usually arrive
at once; Android waits for this job. Both stores are only read. The logs are
public, so `scripts/ci/store_status_reading.py` prints counts, never states.

GitHub does not start the schedule reliably, so each run starts the next one:
its `next` job waits 15 minutes in the `store-status-timer` environment (a wait
timer, no runner and no secrets) and then dispatches the workflow with the run's
own token. One run is therefore always shown as waiting. To stop it, disable the
workflow; after enabling it again, start it once by hand.

`STORE_READING_SECRET` in the `release` environment signs the reading and must
equal the Worker's secret of the same name. A store that cannot be read is a
warning on the run, not a failure: the Worker tells the group after six hours
without a reading.

## How the secrets are protected

Both repositories are public, so their Actions logs and artifacts are public
too. The setup splits values by what a leak would cost.

1. **Organization secrets and variables** (Settings -> Secrets and variables ->
   Actions, at the organization) hold the values compiled into the apps:
   Supabase anon key, Sentry DSN, analytics IDs, Firebase config, and so on.
   Anyone can already pull these out of a store build. Each one is visible
   only to the repositories that use it ("Selected repositories").
2. **`release` environment secrets** (per repository) hold everything that
   signs or publishes: keystore, store API keys, distribution certificates, R2
   credentials. A job gets them only if it runs on the release branch
   (`stable` here, `main` on desktop). The environment has no required
   reviewer, so a dispatched run starts at once: dispatching it is the
   approval.

The workflows add:

- Manual trigger only. No `pull_request` or `pull_request_target`, so a
  fork's pull request can never reach a secret.
- `GITHUB_TOKEN` limited to `contents: read` and `actions: read` for verified
  artifact downloads; checkout does not persist it.
- Every action pinned to a full commit SHA, and the Python tools
  (`codemagic-cli-tools`, `boto3`) installed with `--require-hashes` from a
  lock file covering every dependency (`scripts/ci/release-tools.txt`;
  regenerate with the `uv` command in its header).
- Secrets are passed only to the steps that use them, never job-wide, so
  setup actions never see them.
- Flutter passes dart-defines to Gradle and Xcode base64-encoded, and GitHub
  masks only the literal secret. The build scripts also mask each encoded
  define, so a failing native step cannot print them.
- Anyone signed in to GitHub can download a public repository's artifacts.
  Mobile retains AAB/IPA files only for build-only runs, and symbols are opt-in. Desktop keeps
  only installers, and only from dry runs. No job uploads build logs.
- Keystore, `key.properties`, Firebase files, keychain and certificates are
  deleted at the end of every job, pass or fail.

## Secret catalogue

Codemagic never reveals a secure value, so each one has to come from its
original source. Where a credential can be issued twice, create a new one for
GitHub (a new Play service-account key, App Store Connect API key, R2 token).
Then Codemagic's copies can be revoked on their own when it is switched off.

### Organization variables (public)

Set by the setup script with values that already ship in the apps.

| Name | Repositories |
|---|---|
| `CHESSEVER_CLOUDFLARE_API_BASE` | both |
| `GOOGLE_WEB_CLIENT_ID` | mobile |
| `GOOGLE_IOS_CLIENT_ID` | mobile |

### Organization secrets: `org-shared/` (both repositories)

Identical in both Codemagic apps today.

| Name | Source |
|---|---|
| `SUPABASE_URL` | Production Supabase project -> Settings -> API |
| `SUPABASE_ANON_KEY` | Same page (anon key) |
| `SENTRY_FLUTTER` | Sentry project DSN |

### Organization secrets: `org-mobile/` (chessever-frontend)

| Name | Codemagic name | Source |
|---|---|---|
| `REVENUECAT_API_KEY` | `RevenueCatAPIKey` | RevenueCat -> API keys |
| `AMPLITUDE` | same | Amplitude project API key |
| `CLARITY_PROJECT_ID` | same | Microsoft Clarity project |
| `ONESIGNAL_APP_ID` | same | OneSignal app settings |
| `APPSFLYER_DEV_KEY` | same | AppsFlyer dev key |
| `GOOGLE_SERVICES_JSON_B64` | `GOOGLE_SERVICES_JSON` | Firebase -> Android app `com.chessEver.app` -> `google-services.json` (raw file) |
| `GOOGLE_SERVICE_INFO_PLIST_B64` | `GOOGLE_SERVICE_INFO_PLIST` | Firebase -> iOS app `com.chessever.app` -> `GoogleService-Info.plist` (raw file) |

Most of these also sit in the local git-ignored `.env`. Check they are the
production values before using them.

### Organization secrets: `org-desktop/` (chessever_frontend_desktop)

| Name | Source |
|---|---|
| `GOOGLE_DESKTOP_CLIENT_ID` | Google Cloud -> OAuth desktop client |
| `GOOGLE_DESKTOP_CLIENT_SECRET` | Same client |

### `release` environment: `release-mobile/` (chessever-frontend)

| Name | Source |
|---|---|
| `ANDROID_KEYSTORE_B64` | Upload keystore `my-release-key.jks`, alias `my-key-alias` (raw file) |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_PASSWORD` | Key password |
| `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` | Google Cloud -> the service account Codemagic publishes with -> new JSON key |
| `APP_STORE_CONNECT_ISSUER_ID` | App Store Connect -> Users and Access -> Integrations |
| `APP_STORE_CONNECT_KEY_IDENTIFIER` | Same page (key ID) |
| `APP_STORE_CONNECT_PRIVATE_KEY` | The key's `AuthKey_<id>.p8` (downloadable once; create a new App Manager key if it is gone) |
| `IOS_DISTRIBUTION_CERTIFICATE_KEY` | PEM private key of the Apple Distribution certificate (below) |
| `SHOREBIRD_TOKEN` | Shorebird console -> API keys (a key with release and patch rights for the ChessEver app). Required for every store build and patch |
| `APP_PATCH_POLICY_TOKEN` | Random token for patch rules (every run of Mobile update control checks that the database accepts it) (`openssl rand -hex 32`); only its SHA-256 is stored, in `app_patch_private.writers` (below). Only `force_update` patch runs read it |

**`IOS_DISTRIBUTION_CERTIFICATE_KEY`.** `fetch-signing-files` reuses the
Apple Distribution certificate whose private key you give it, and with
`--create` it issues a new one when none matches. Either:

- export the existing certificate's key from its `.p12`:
  `openssl pkcs12 -in distribution.p12 -nocerts -nodes -legacy | openssl rsa -out IOS_DISTRIBUTION_CERTIFICATE_KEY`
  (drop `-legacy` if OpenSSL rejects it), or
- create a fresh key with `openssl genrsa -out IOS_DISTRIBUTION_CERTIFICATE_KEY 2048`.
  The first run then creates a new Apple Distribution certificate and
  matching App Store profiles. Apple caps distribution certificates per team,
  so revoke an unused one first if the cap is reached. Codemagic keeps
  working with its own certificate.

### `release` environment: `release-desktop/` (chessever_frontend_desktop)

| Name | Codemagic name | Source |
|---|---|---|
| `APP_STORE_CONNECT_ISSUER_ID` | same | As above (notarization and profile download) |
| `APP_STORE_CONNECT_KEY_IDENTIFIER` | same | As above |
| `APP_STORE_CONNECT_PRIVATE_KEY` | same | As above |
| `MACOS_DEVELOPER_ID_P12_B64` | `CM_CERTIFICATE` | "Developer ID Application: ChessEver LLC" exported from Keychain Access as `.p12` (raw file) |
| `MACOS_DEVELOPER_ID_P12_PASSWORD` | `CM_CERTIFICATE_PASSWORD` | Password chosen at export |
| `R2_ACCOUNT_ID` | same | Cloudflare account ID |
| `R2_ACCESS_KEY_ID` | same | Cloudflare -> R2 -> API token, Object Read and Write on the releases bucket only |
| `R2_SECRET_ACCESS_KEY` | same | Same token |
| `TELEGRAM_BOT_TOKEN` | same | Release-notification bot |
| `TELEGRAM_CHAT_ID` | same | Release-notification destination (CI only) |
| `R2_BUCKET` (optional) | same | Defaults to `chessever-releases` |
| `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT` (optional) | not set | Windows symbol upload; skipped when absent, as on Codemagic |

Not carried over: `CODEMAGIC_PUBLISHER_KEY` and `CODEMAGIC_PUBLISH_REMOTE`
(the old droplet upload; nothing reads them since the move to R2),
`GAMEBASE_API_KEY` in either frontend (both use the server proxy), and the
Codemagic-era mobile `TELEGRAM_BOT_TOKEN` / `TELEGRAM_CHAT_ID` (run updates
now use the organization pair; see "Telegram run updates").

Gamebase requests carry only the public Supabase project key and the caller's
session. The upstream Gamebase key belongs in the production `gamebase-proxy`
function's server secrets. Never add it to Dart defines, app assets, or either
frontend repository's Actions secrets.

Flutter setup is vendored under `.github/actions/setup-flutter` from the pinned
upstream release. Its two nested cache actions also use full commit pins, so
repository-wide SHA enforcement remains enabled without mutable nested actions.

## One-time setup

Run on a Mac (the script uses `plutil` to check the plist).

1. Put every value in a private directory outside all git checkouts, one file
   per value, file name = secret name. Raw files go under the `*_B64` names
   and the script encodes them.

   ```text
   ~/.chessever-ci/
     org-shared/SUPABASE_URL
     org-mobile/GOOGLE_SERVICES_JSON_B64        <- raw google-services.json
     release-mobile/ANDROID_KEYSTORE_B64        <- raw my-release-key.jks
     release-desktop/MACOS_DEVELOPER_ID_P12_B64 <- raw .p12
     ...
   ```

   `chmod -R go-rwx ~/.chessever-ci`

2. Give `gh` access to organization secrets:
   `gh auth refresh -h github.com -s admin:org`
3. Check the plan, then apply it:

   ```bash
   scripts/ci/setup_github_release.sh ~/.chessever-ci          # lists ok / MISSING / INVALID
   scripts/ci/setup_github_release.sh ~/.chessever-ci --apply
   ```

   The script sets the organization variables and secrets, creates the
   `release` environment in both repositories (deploys from `stable` and
   `main` only, approval by `devberkay`; set `RELEASE_REVIEWERS="a b"` to
   change), switches off admin bypass and fills the environment secrets. It
   is safe to run again. Before writing anything it stops if an organization
   secret or variable of the same name already exists with another scope,
   because setting it would replace that value for everything that uses it.

   The reviewer and the admin-bypass block were removed on 2026-10-23; running
   the script again with `--apply` puts both back.
4. If the script ends with "GitHub kept admin bypass on", untick **Allow
   administrators to bypass configured protection rules** under Settings ->
   Environments -> `release` in the repositories it names.
5. Recommended: protect `stable` in the phone repo (desktop `main` already
   is). The environment checks only the branch name, so anyone who can push
   to `stable` can change a workflow there. Check the commit before
   dispatching.
6. Optional: Organization -> Settings -> Actions -> General -> enable
   **Require actions to be pinned to a full-length commit SHA**. These
   workflows already comply; confirm Copilot code review and Dependabot still
   run afterwards.
7. When the GitHub runs are trusted, delete the values directory, switch off
   the Codemagic workflows and revoke the credentials only Codemagic used.
8. Forced patches (done 2026-12-18: migrations `20261218120000` and
   `20261218120100` applied, writer `github-mobile-patch` registered, secret
   set; repeat only to rotate): make a writer token, store its hash in the database and the
   token as the `release` environment secret. The token never touches a
   file in git or a log:

   ```bash
   token=$(openssl rand -hex 32)
   hash=$(printf '%s' "$token" | shasum -a 256 | cut -d' ' -f1)
   printf '%s' "$token" | gh secret set APP_PATCH_POLICY_TOKEN --env release -R Chessever/chessever-frontend
   sql=$(mktemp)   # the hash is not a secret
   echo "insert into app_patch_private.writers (token_sha256, label) values ('$hash', 'github-mobile-patch');" > "$sql"
   supabase db query --linked -f "$sql"
   rm -f "$sql"; unset token
   ```

   Rotate by inserting a new hash, replacing the secret, then
   `update app_patch_private.writers set revoked_at = now() where label = 'github-mobile-patch' and token_sha256 = '<old>'`.

## First runs

1. Run **Mobile release** and **Desktop release** with `publish` off. This
   signs, notarizes and builds everything without uploading, so it checks
   every secret except the upload-only ones (Play service account, R2).
   Mobile AAB/IPA files and desktop installers are available as run artifacts.
   An App Store IPA still requires store distribution or suitable provisioning to install.
2. Run them again with `publish` on for a real release. Google Play and App
   Store Connect reject a build number they have already seen, and R2 refuses
   to overwrite an archive with different bytes, so bump `pubspec.yaml` as
   usual and do not release the same version from Codemagic too.

## Device checks after the first build

- Android Botvinnik: long-press Paste inserts once with focus retained; a tap
  outside dismisses the keyboard. On iOS, native Copy/Paste still works.
- Standings: search a non-Latin and an accented name, leave missing ratings
  blank, and confirm official A/B squads never share each other's boards.
- Stream coaching: two separate downward drags trigger it; OK clears the demo
  and ends the camera pulse after two seconds. Check large text, reduced motion,
  both themes and persistent Don't show again.
- Long annotations start expanded and still support collapse and editing.
- Mobile and desktop feedback: submit text and a picture; confirm receipt in
  the feedback destination. On mobile, offline delivery must show failure.

## Operational limits

- Feedback bot credentials are intentionally excluded from both apps. Feedback
  goes through the production `chessever-feedback` Worker (`workers/feedback`) with bounded payloads,
  per-address and aggregate rate limits, and server-configured destinations.
  CI must never compile a bot token into a public app. Existing organization copies are not read by these workflows.
  Desktop build notifications still use CI-only release environment secrets.
- Free hosted macOS runners have 3 vCPUs and 7 GB of memory, so the iOS
  build is slower than on Codemagic's M2. The job has a 30-minute hard limit
  (100 for a store review) and a 40-minute limit on the build step.
- The Android job keeps Codemagic's `JAVA_TOOL_OPTIONS=-Xmx10g`, which applies
  to every JVM including the Kotlin daemon. The runner has 16 GB. If a build
  is killed for memory, drop that line first.

Platform jobs stop after 30 minutes, including setup, packaging and upload. The
mobile iOS job has 100 for `store: review`, 45 of them for the submission, which
waits for Apple to process the build. Cut off, it reads "cancelled" although
Apple may have the version: look in App Store Connect before running it again.
Build steps stop after 20 minutes; mobile and Mac App Store upload/review steps
stop after 10 minutes. Apple processing is external: a timeout is a failed run,
not proof of submission. An already uploaded build is reused on a submission retry.
