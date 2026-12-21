import 'dart:async';
import 'dart:io';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/services/app_package_info.dart';
import 'package:chessever2/services/shorebird_patch_policy.dart';
import 'package:chessever2/widgets/custom_upgrade_alert.dart';
import 'package:chessever2/widgets/glass_dialog_route.dart';
import 'package:chessever2/widgets/shorebird_update_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:terminate_restart/terminate_restart.dart';

/// Restarts the process into the downloaded patch. False when it could not.
typedef PatchRestart = Future<bool> Function();

/// Silent patches stay with Shorebird's own updater (`auto_update: true`):
/// downloaded in the background, run on the next cold start, no UI. This
/// gate only acts when `app_patch_policy` requires a patch this launch does
/// not run: it downloads that patch at once and then shows a blocking
/// Restart dialog over whatever is open (a required patch is urgent by
/// definition, so it does not wait for a safe page).
///
/// Checked at launch, on every resume and on a Realtime change to the row.
/// Anything unreadable (no Shorebird engine, offline, no table yet) is silent.
class ShorebirdPatchGate extends StatefulWidget {
  const ShorebirdPatchGate({
    super.key,
    required this.child,
    required this.navigatorKey,
    this.updater,
    this.policySource,
    this.releaseVersion,
    this.platform,
    this.restart,
    this.preferences,
    this.enabled,
    this.startAfter,
  });

  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  final ShorebirdUpdater? updater;
  final AppPatchPolicySource? policySource;

  /// `<versionName>+<buildNumber>` of this binary; from the package info by
  /// default.
  final Future<String?> Function()? releaseVersion;

  /// `android` or `ios`; from the running platform by default.
  final String? platform;
  final PatchRestart? restart;
  final Future<SharedPreferences?> Function()? preferences;
  final bool? enabled;

  /// What the first check waits for. The app passes Today's first page (at
  /// most a few seconds), so the policy read and the Realtime subscription
  /// stay off the first feed request; Shorebird's own updater is native and
  /// unaffected. Null starts at once.
  final Future<void> Function()? startAfter;

  /// The last patch number this release ran, to report a newly applied one.
  static const lastPatchKey = 'shorebird_last_patch_v1';

  @override
  State<ShorebirdPatchGate> createState() => _ShorebirdPatchGateState();
}

class _ShorebirdPatchGateState extends State<ShorebirdPatchGate>
    with WidgetsBindingObserver {
  late final ShorebirdUpdater _updater;
  late final AppPatchPolicySource _source;
  String? _release;
  String? _platform;
  StreamSubscription<void>? _changes;
  Timer? _retry;
  int _attempt = 0;
  bool _busy = false;
  bool _again = false;
  bool _downloading = false;
  int? _dialogRequirement;
  static const _nativeReadTimeout = Duration(seconds: 5);
  GlassDialogRoute<void>? _dialogRoute;

  /// False until [_start] has waited for [ShorebirdPatchGate.startAfter].
  bool _started = false;

  bool get _foreground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  @override
  void initState() {
    super.initState();
    _updater = widget.updater ?? ShorebirdUpdater();
    _source = widget.policySource ?? const SupabaseAppPatchPolicySource();
    final enabled =
        widget.enabled ??
        (!kIsWeb &&
            !kDebugMode &&
            (Platform.isAndroid || Platform.isIOS) &&
            _updater.isAvailable);
    if (!enabled) return;
    WidgetsBinding.instance.addObserver(this);
    _platform =
        widget.platform ??
        (Platform.isIOS
            ? 'ios'
            : Platform.isAndroid
            ? 'android'
            : null);
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    _changes?.cancel().ignore();
    super.dispose();
  }

  /// Waits for [ShorebirdPatchGate.startAfter] (Today's first page) before
  /// the first policy read; launch, resume and Realtime checks follow.
  Future<void> _start() async {
    final startAfter = widget.startAfter;
    if (startAfter != null) {
      try {
        await startAfter();
      } catch (_) {}
      if (!mounted) return;
    }
    _started = true;
    unawaited(_evaluate());
  }

  void _listen(String release, String platform) {
    if (_changes != null) return;
    try {
      _changes = _source
          .changes(platform: platform, releaseVersion: release)
          .listen(
            (_) => _evaluate(),
            onDone: () => _changes = null,
            onError: (Object _) {},
          );
    } catch (_) {
      // Realtime is an extra signal. Still check the row on launch/resume.
    }
  }

  static Future<String?> _packageRelease() async {
    final info = await appPackageInfo();
    return shorebirdReleaseVersion(info.version, info.buildNumber);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _retry?.cancel();
    if (state != AppLifecycleState.resumed) return;
    _attempt = 0;
    unawaited(_evaluate());
  }

  Future<int?> _patchNumber(Future<Patch?> Function() read) async {
    final patch = await read().timeout(_nativeReadTimeout);
    return patch?.number;
  }

  // A newer signal invalidates a pending decision. Keep at most one follow-up.
  bool get _current => mounted && _foreground && !_again;

  Future<PatchPolicyDecision> _decision(int required) async {
    final current = await _patchNumber(_updater.readCurrentPatch);
    return decidePatchPolicy(
      requiredPatch: required,
      currentPatch: current,
      nextPatch: _current && (current ?? 0) < required
          ? await _patchNumber(_updater.readNextPatch)
          : null,
    );
  }

  Future<void> _download() async {
    if (_downloading) return;
    _downloading = true;
    try {
      await _updater.update();
    } catch (_) {
      // Not published yet, interrupted, or held by the automatic updater.
      // Only the numbers on disk determine whether we can offer Restart.
    } finally {
      _downloading = false;
    }
  }

  Future<void> _evaluate() async {
    final platform = _platform;
    if (!mounted || !_started || !_foreground || platform == null) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    _retry?.cancel();
    var patchRequired = false;
    try {
      if (_release == null) {
        final release = await (widget.releaseVersion ?? _packageRelease)()
            .timeout(_nativeReadTimeout);
        if (!mounted || release == null || release.isEmpty) return;
        _release = release;
        unawaited(_recordAppliedPatch(release, platform));
      }
      if (!_current) return;
      final release = _release!;
      _listen(release, platform);
      final required = await _source
          .requiredPatch(platform: platform, releaseVersion: release)
          .timeout(const Duration(seconds: 10), onTimeout: () => null);
      if (!_current) return;
      // Withdrawal is independent of the engine's availability.
      if (required == null || required <= 0) {
        _attempt = 0;
        _closeDialog();
        return;
      }
      patchRequired = true;
      if (_dialogRequirement != null && _dialogRequirement != required) {
        _closeDialog();
      }
      var decision = await _decision(required);
      if (!_current) return;
      if (decision == PatchPolicyDecision.download) {
        _closeDialog();
        // A timeout frees policy checks. The native work is not cancellable,
        // so keep the lock until the underlying call actually finishes.
        await _download().timeout(patchRetryDelay(0), onTimeout: () {});
        if (!_current) return;
        decision = await _decision(required);
      }
      if (!_current) return;
      switch (decision) {
        case PatchPolicyDecision.silent:
          _attempt = 0;
          _closeDialog();
        case PatchPolicyDecision.restart:
          _attempt = 0;
          _showRestart(required);
        case PatchPolicyDecision.download:
          _retry = Timer(patchRetryDelay(_attempt++), _evaluate);
      }
    } catch (_) {
      // Back off on a transient engine failure only after the server has
      // confirmed a requirement, never for a silent patch or missing row.
      if (_current && patchRequired) {
        _retry = Timer(patchRetryDelay(_attempt++), _evaluate);
      }
      if (kDebugMode) debugPrint('[PatchPolicy] check unavailable');
    } finally {
      _busy = false;
      if (_again && mounted) {
        _again = false;
        unawaited(_evaluate());
      }
    }
  }

  void _showRestart(int requiredPatch) {
    final existing = _dialogRoute;
    if (existing != null) {
      if (existing.isCurrent || !_foreground) return;
      _closeDialog();
    }
    final navigatorContext = widget.navigatorKey.currentContext;
    if (!_foreground || navigatorContext == null || !navigatorContext.mounted) {
      // A resume evaluates again; a navigator not built yet is a moment away.
      if (_foreground) {
        _retry = Timer(const Duration(seconds: 1), _evaluate);
      }
      return;
    }
    context
        .findAncestorStateOfType<CustomUpgradeAlertState>()
        ?.deferForRequiredPatch();
    Sentry.addBreadcrumb(
      Breadcrumb(
        category: 'shorebird',
        message: 'required patch $requiredPatch ready; restart shown',
      ),
    );
    // Own the route from the push, even before its first build. A deep link
    // can push a new page without clearing the stack. Keep that destination
    // and move only our blocking prompt above it after navigation settles.
    late final GlassDialogRoute<void> route;
    route = GlassDialogRoute<void>(
      context: navigatorContext,
      barrierDismissible: false,
      builder: (dialogContext) {
        if (ModalRoute.isCurrentOf(dialogContext) == false) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                !_foreground ||
                _dialogRoute != route ||
                !route.isActive ||
                route.isCurrent) {
              return;
            }
            _closeDialog();
            _showRestart(requiredPatch);
          });
        }
        return ShorebirdUpdateDialog(
          forced: true,
          initialStatus: UpdateStatus.restartRequired,
          onRestart: () => _restart(requiredPatch),
        );
      },
    );
    _dialogRequirement = requiredPatch;
    _dialogRoute = route;
    unawaited(
      Navigator.of(
        navigatorContext,
        rootNavigator: true,
      ).push(route).whenComplete(() {
        if (_dialogRoute != route) return;
        _dialogRequirement = null;
        _dialogRoute = null;
        // Stack reset: re-read the policy before showing it again.
        if (mounted && _foreground) {
          _retry?.cancel();
          _retry = Timer(const Duration(seconds: 1), _evaluate);
        }
      }),
    );
  }

  void _closeDialog() {
    final route = _dialogRoute;
    _dialogRequirement = null;
    _dialogRoute = null;
    if (route == null || !route.isActive) return;
    route.navigator?.removeRoute(route);
  }

  Future<bool> _restart(int requiredPatch) async {
    Telemetry.log(TelemetryEvents.updatePromptResolved, {
      'prompt_kind': 'patch',
      'action': 'accepted',
      'required_patch': requiredPatch,
    });
    try {
      final restart = widget.restart ?? _terminateRestart;
      return await restart();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _terminateRestart() => TerminateRestart.instance
      .restartApp(options: const TerminateRestartOptions(terminate: true));

  /// One `App Patch Applied` event (and a Sentry tag on every launch) when
  /// this launch runs a patch the last launch of the same release did not.
  Future<void> _recordAppliedPatch(String release, String platform) async {
    try {
      final current = await _patchNumber(_updater.readCurrentPatch) ?? 0;
      if (!mounted) return;
      await Sentry.configureScope(
        (scope) => scope.setTag('shorebird_patch', '$current'),
      );
      if (!mounted) return;
      final prefs =
          await (widget.preferences ??
              SharedPreferencesService.instance.ensureInitialized)();
      if (!mounted || prefs == null) return;
      final stored = prefs.getString(ShorebirdPatchGate.lastPatchKey);
      final value = '$release#$current';
      if (stored == value) return;
      final previous = stored != null && stored.startsWith('$release#')
          ? int.tryParse(stored.substring(release.length + 1))
          : null;
      await prefs.setString(ShorebirdPatchGate.lastPatchKey, value);
      // A fresh store install or update runs no patch: nothing to report.
      if (!mounted || (current == 0 && previous == null)) return;
      Telemetry.log(TelemetryEvents.appPatchApplied, {
        'patch_number': current,
        'previous_patch': previous ?? 0,
        'release_version': release,
        'platform': platform,
      });
      Sentry.addBreadcrumb(
        Breadcrumb(
          category: 'shorebird',
          message: 'patch $current applied (was ${previous ?? 0})',
        ),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
