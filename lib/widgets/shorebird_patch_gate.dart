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
  GlassDialogRoute<void>? _dialogRoute;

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
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    unawaited(_changes?.cancel());
    super.dispose();
  }

  Future<void> _start() async {
    final startAfter = widget.startAfter;
    if (startAfter != null) {
      try {
        await startAfter();
      } catch (_) {}
      if (!mounted) return;
    }
    try {
      _platform =
          widget.platform ??
          (Platform.isIOS
              ? 'ios'
              : Platform.isAndroid
              ? 'android'
              : null);
      _release = await (widget.releaseVersion ?? _packageRelease)();
    } catch (_) {
      _release = null;
    }
    final release = _release;
    final platform = _platform;
    if (!mounted || release == null || platform == null) return;
    unawaited(_recordAppliedPatch(release, platform));
    _changes = _source
        .changes(platform: platform, releaseVersion: release)
        .listen((_) => _evaluate(), onError: (Object _) {});
    unawaited(_evaluate());
  }

  static Future<String?> _packageRelease() async {
    final info = await appPackageInfo();
    return shorebirdReleaseVersion(info.version, info.buildNumber);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _retry?.cancel();
    _attempt = 0;
    unawaited(_evaluate());
  }

  Future<int?> _patchNumber(Future<Patch?> Function() read) async {
    final patch = await read();
    return patch?.number;
  }

  Future<void> _evaluate() async {
    final release = _release;
    final platform = _platform;
    if (!mounted || release == null || platform == null) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    _retry?.cancel();
    try {
      final required = await _source.requiredPatch(
        platform: platform,
        releaseVersion: release,
      );
      var decision = decidePatchPolicy(
        requiredPatch: required,
        currentPatch: await _patchNumber(_updater.readCurrentPatch),
        nextPatch: await _patchNumber(_updater.readNextPatch),
      );
      if (decision == PatchPolicyDecision.download) {
        try {
          // Returns at once when the automatic updater is already
          // downloading (no second download); throws when nothing newer is
          // published yet.
          await _updater.update();
        } catch (_) {}
        decision = decidePatchPolicy(
          requiredPatch: required,
          currentPatch: await _patchNumber(_updater.readCurrentPatch),
          nextPatch: await _patchNumber(_updater.readNextPatch),
        );
      }
      if (!mounted) return;
      switch (decision) {
        case PatchPolicyDecision.silent:
          _attempt = 0;
          // Un-forced while the dialog is up: the patch still applies on the
          // next cold start, as every silent one does.
          _closeDialog();
        case PatchPolicyDecision.restart:
          _attempt = 0;
          _showRestart(required!);
        case PatchPolicyDecision.download:
          _retry = Timer(patchRetryDelay(_attempt++), _evaluate);
      }
    } catch (error) {
      if (kDebugMode) debugPrint('[PatchPolicy] check failed: $error');
    } finally {
      _busy = false;
      if (_again && mounted) {
        _again = false;
        unawaited(_evaluate());
      }
    }
  }

  void _showRestart(int requiredPatch) {
    if (_dialogRoute != null) return;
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
    _dialogRoute = route;
    unawaited(
      Navigator.of(
        navigatorContext,
        rootNavigator: true,
      ).push(route).whenComplete(() {
        if (_dialogRoute != route) return;
        _dialogRoute = null;
        // Stack reset: re-read the policy before showing it again.
        if (mounted) _retry = Timer(const Duration(seconds: 1), _evaluate);
      }),
    );
  }

  void _closeDialog() {
    final route = _dialogRoute;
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
      await Sentry.configureScope(
        (scope) => scope.setTag('shorebird_patch', '$current'),
      );
      final prefs =
          await (widget.preferences ??
              SharedPreferencesService.instance.ensureInitialized)();
      if (prefs == null) return;
      final stored = prefs.getString(ShorebirdPatchGate.lastPatchKey);
      final value = '$release#$current';
      if (stored == value) return;
      final previous = stored != null && stored.startsWith('$release#')
          ? int.tryParse(stored.substring(release.length + 1))
          : null;
      await prefs.setString(ShorebirdPatchGate.lastPatchKey, value);
      // A fresh store install or update runs no patch: nothing to report.
      if (current == 0 && previous == null) return;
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
