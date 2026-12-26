import 'dart:async';
import 'dart:io';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/services/app_package_info.dart';
import 'package:chessever2/services/background_grace.dart';
import 'package:chessever2/services/code_version.dart';
import 'package:chessever2/services/device_lock.dart';
import 'package:chessever2/services/process_exit.dart';
import 'package:chessever2/services/restart_place.dart';
import 'package:chessever2/services/restart_safety.dart';
import 'package:chessever2/services/shorebird_patch_policy.dart';
import 'package:chessever2/widgets/custom_upgrade_alert.dart';
import 'package:chessever2/widgets/glass_dialog_route.dart';
import 'package:chessever2/widgets/phone_update_route_observer.dart';
import 'package:chessever2/widgets/shorebird_update_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:terminate_restart/terminate_restart.dart';

/// Restarts the process into the downloaded patch. False when it could not.
typedef PatchRestart = Future<bool> Function();

/// Brings patches to phones with as little friction as each platform allows.
///
/// Silent (the default): Shorebird's own updater downloads at launch, and this
/// gate asks again on a resume an hour later, since that updater never runs
/// twice in one process. The next cold start runs the patch.
///
/// A rule in `app_patch_policy` ([PatchRule]) asks for more, always at a safe
/// moment ([PhoneUpdateRouteObserver.canRestart], [RestartSafety]):
/// - gentle and forced: once the app has been off screen for [leaveDelay] the
///   process ends, so the next open starts on the patch where it was left;
/// - forced, Android: a short countdown restarts the app where it was. iOS
///   lets no app reopen itself, so there it waits for the app to be left;
/// - past the rule's deadline: a live game no longer holds it back, and iOS
///   shows one Restart prompt.
///
/// Checked at launch, on every resume and on a Realtime change. Anything
/// unreadable (no Shorebird engine, offline, no table) is silent, and
/// [PatchRestartLog] caps restarts whatever the server says.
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
    this.routeObserver,
    this.safety,
    this.track,
    this.capturePlace,
    this.endApp,
    this.locked,
    this.now,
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

  /// What is on screen. Null (tests) counts every page as safe.
  final PhoneUpdateRouteObserver? routeObserver;
  final RestartSafety? safety;

  /// The Shorebird track of a tester; null for everyone else (stable).
  final String? Function()? track;

  /// Where to come back to after a restart.
  final RestartPlace? Function()? capturePlace;

  /// Ends the process while the app is off screen.
  final void Function()? endApp;

  /// Whether the phone was locked rather than the app left. Unlocking an
  /// iPhone brings back the app it was locked on, so ending it there would
  /// look like a crash.
  final bool Function()? locked;
  final DateTime Function()? now;

  /// How long the app must be off screen before it ends itself: past a quick
  /// switch to another app and back, within the 30 s or so iOS lends a leaving
  /// app, and late enough for a locked iPhone to say that it is locked.
  static const leaveDelay = Duration(seconds: 20);

  /// How long a page must have been up before anything opens over it.
  static const settle = Duration(seconds: 5);

  /// The countdown before an automatic restart on Android.
  static const countdownSeconds = 5;

  /// How often an open or resumed app asks for patches again.
  static const checkEvery = Duration(hours: 1);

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
  static const _nativeReadTimeout = Duration(seconds: 5);
  GlassDialogRoute<void>? _dialogRoute;

  /// The rule waiting for a safe moment, and the patch it leads to.
  PatchRule? _pending;
  String _target = '';

  /// The running patch was taken back: the next launch runs an older one.
  bool _rolledBack = false;
  PatchRestartLog _log = const PatchRestartLog();

  /// The patch a restart did not reach: not shown again in this process.
  String? _givenUp;
  DateTime? _safeSince;
  late DateTime _lastCheck;
  PatchRule? _asked;
  bool _rowChanged = false;

  /// An acting rule could not be read again.
  bool _lostRule = false;
  Timer? _tick;
  Timer? _countdown;
  Timer? _settling;
  Timer? _leaving;
  DateTime? _leftAt;
  final _secondsLeft = ValueNotifier<int?>(null);

  DateTime get _now => (widget.now ?? DateTime.now)();
  RestartSafety get _safety => widget.safety ?? RestartSafety.instance;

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
    _lastCheck = _now; // Shorebird's updater asks at launch.
    WidgetsBinding.instance.addObserver(this);
    widget.routeObserver?.safeToPrompt.addListener(_applySoon);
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
    widget.routeObserver?.safeToPrompt.removeListener(_applySoon);
    _retry?.cancel();
    _tick?.cancel();
    _countdown?.cancel();
    _settling?.cancel();
    _leaving?.cancel();
    _secondsLeft.dispose();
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
            (_) {
              _rowChanged = true;
              unawaited(_evaluate());
            },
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
    if (state != AppLifecycleState.resumed) _safeSince = null;
    if (state == AppLifecycleState.paused) _leave();
    if (state != AppLifecycleState.resumed) return;
    _stay();
    _attempt = 0;
    unawaited(_evaluate());
  }

  Future<int?> _patchNumber(Future<Patch?> Function() read) async {
    final patch = await read().timeout(_nativeReadTimeout);
    return patch?.number;
  }

  // A newer signal invalidates a pending decision. Keep at most one follow-up.
  bool get _current => mounted && _foreground && !_again;

  Future<PatchPolicyDecision> _decision(PatchRule rule) async {
    final current = await _patchNumber(_updater.readCurrentPatch) ?? 0;
    if (!_current) return PatchPolicyDecision.silent;
    final next = await _patchNumber(_updater.readNextPatch) ?? 0;
    _target = '$_release#$next';
    _rolledBack = next < current;
    final required = rule.minPatch;
    if (required == null) {
      // The newest patch, or the one below it once that was rolled back.
      return next != current
          ? PatchPolicyDecision.restart
          : PatchPolicyDecision.silent;
    }
    return decidePatchPolicy(
      requiredPatch: required,
      currentPatch: current,
      nextPatch: next,
    );
  }

  bool get _checkDue =>
      widget.track?.call() != null ||
      _now.difference(_lastCheck) >= ShorebirdPatchGate.checkEvery;

  Future<void> _download() async {
    if (_downloading) return;
    _downloading = true;
    _lastCheck = _now;
    try {
      final track = widget.track?.call();
      await _updater.update(track: track == null ? null : UpdateTrack(track));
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
      final rule = await _source
          .rule(platform: platform, releaseVersion: release)
          .timeout(const Duration(seconds: 10), onTimeout: () => null);
      if (!_current) return;
      if (rule == null) {
        // Unreadable: the reader carries on as normal, even with a prompt
        // up, because nothing says it still stands. A rule that was acting is
        // read again with backoff, so a dropped connection only delays it.
        _lostRule = _lostRule || _pending != null;
        _setPending(null);
        if (_checkDue) unawaited(_download());
        if (_lostRule) {
          _retry = Timer(patchRetryDelay(_attempt++), _evaluate);
        }
        return;
      }
      _lostRule = false;
      // Withdrawal is independent of the engine's availability.
      if (!rule.acts) {
        _attempt = 0;
        _rowChanged = false;
        _setPending(null);
        if (_checkDue) unawaited(_download());
        return;
      }
      patchRequired = true;
      if (_pending != null && _pending != rule) _setPending(null);
      var decision = await _decision(rule);
      if (!_current) return;
      final newest = rule.minPatch == null;
      if (decision == PatchPolicyDecision.download ||
          (decision == PatchPolicyDecision.silent &&
              (_rowChanged || _checkDue || (newest && _asked != rule)))) {
        if (decision == PatchPolicyDecision.download) _setPending(null);
        _rowChanged = false;
        _asked = rule;
        // A timeout frees policy checks. The native work is not cancellable,
        // so keep the lock until the underlying call actually finishes.
        await _download().timeout(patchRetryDelay(0), onTimeout: () {});
        if (!_current) return;
        decision = await _decision(rule);
        if (decision == PatchPolicyDecision.download && _rolledBack) {
          decision = PatchPolicyDecision.restart;
        }
      }
      if (!_current) return;
      switch (decision) {
        case PatchPolicyDecision.silent:
          _setPending(null);
          // The newest patch may still be on its way (the launch updater
          // holds the download, or it was only just published).
          if (newest && _attempt < 3) {
            _asked = null;
            _retry = Timer(patchRetryDelay(_attempt++), _evaluate);
          }
        case PatchPolicyDecision.restart:
          _attempt = 0;
          _log = await _readLog();
          if (!_current) return;
          _setPending(rule);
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

  // -- Applying a downloaded patch ----------------------------------------

  Future<SharedPreferences?> _preferences() =>
      (widget.preferences ??
      SharedPreferencesService.instance.ensureInitialized)();

  Future<PatchRestartLog> _readLog() async => PatchRestartLog.parse(
    (await _preferences())?.getString(PatchRestartLog.key),
  );

  /// Written before the restart; without it there is no restart.
  Future<bool> _recordRestart({required bool automatic}) async {
    final prefs = await _preferences();
    if (prefs == null) return false;
    final log = _log.record(_target, _now, automatic: automatic);
    if (!await prefs.setString(PatchRestartLog.key, '$log')) return false;
    _log = log;
    try {
      await widget.capturePlace?.call()?.save(prefs, _now);
    } catch (_) {}
    return true;
  }

  void _setPending(PatchRule? rule) {
    _pending = rule;
    if (rule == null) {
      _safeSince = null;
      _tick?.cancel();
      _tick = null;
      _closeDialog();
      return;
    }
    // Purchases, downloads and deadlines announce nothing when they end.
    _tick ??= Timer.periodic(const Duration(seconds: 15), (_) => _apply());
    _apply();
  }

  bool _safeFor(PatchRule rule) {
    if (_safety.busy) return false;
    final observer = widget.routeObserver;
    return observer == null ||
        observer.canRestart(
          prompt: _dialogRoute,
          urgent: rule.isUrgent(_now),
          allows: (page) => _safety.board(page) != null,
        );
  }

  /// For route changes, which are announced while the navigator is still
  /// locked: nothing can be pushed until the frame is done.
  void _applySoon() {
    if (_pending == null || !_foreground) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _apply())
      ..ensureVisualUpdate();
  }

  /// Shows the countdown (Android) or the prompt (past the deadline) once
  /// that is allowed, and takes it away when it no longer is.
  void _apply() {
    final rule = _pending;
    if (!mounted || !_foreground || rule == null) return;
    // A tapped or started restart is on its way out: leave it alone.
    if (_secondsLeft.value == 0 || _givenUp == _target) return;
    final urgent = rule.isUrgent(_now);
    final automatic =
        _platform == 'android' &&
        (rule.mode == PatchMode.forced || urgent) &&
        // Five seconds are too few with a screen reader or a switch: the
        // patch waits for the app to be left, or for an urgent tap.
        // (MediaQuery's flag: on Android the raw one is on for others too.)
        !MediaQuery.accessibleNavigationOf(context) &&
        _log.allowsAutomatic(_target, _now);
    final prompt = urgent && _log.allowsPrompt(_target);
    if (!(automatic || prompt) || !_safeFor(rule)) {
      _safeSince = null;
      _closeDialog();
      return;
    }
    // Not the moment onboarding, a page or the store dialog closes.
    if (widget.routeObserver != null && _dialogRoute == null) {
      final since = _safeSince ??= _now;
      final wait = ShorebirdPatchGate.settle - _now.difference(since);
      if (wait > Duration.zero) {
        _settling?.cancel();
        _settling = Timer(wait, _apply);
        return;
      }
    }
    _showRestart(rule, countdown: automatic);
  }

  void _showRestart(PatchRule rule, {required bool countdown}) {
    final existing = _dialogRoute;
    if (existing != null) {
      if (existing.isCurrent) return;
      _closeDialog();
    }
    final navigatorContext = widget.navigatorKey.currentContext;
    if (navigatorContext == null || !navigatorContext.mounted) return;
    context
        .findAncestorStateOfType<CustomUpgradeAlertState>()
        ?.deferForRequiredPatch();
    Sentry.addBreadcrumb(
      Breadcrumb(
        category: 'shorebird',
        message: 'patch $_target ready; ${countdown ? 'countdown' : 'prompt'}',
      ),
    );
    // Own the route from the push, even before its first build. A deep link
    // can push a new page without clearing the stack. Keep that destination
    // and ask again above it, if it is a safe one.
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
            _apply();
          });
        }
        return ShorebirdUpdateDialog(
          forced: true,
          initialStatus: UpdateStatus.restartRequired,
          message: rule.message,
          reopensItself: _platform != 'ios',
          secondsLeft: countdown ? _secondsLeft : null,
          onRestart: () => _restart(rule, automatic: countdown),
          onFailed: () {
            // Never hold the app behind a restart that does not work.
            _givenUp = _target;
            _secondsLeft.value = null;
            if (countdown) _closeDialog();
          },
          onDismiss: _closeDialog,
        );
      },
    );
    _dialogRoute = route;
    _countdown?.cancel();
    _secondsLeft.value = countdown ? ShorebirdPatchGate.countdownSeconds : null;
    if (countdown) {
      _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
        final left = _secondsLeft.value;
        if (!mounted || left == null || left <= 0) return timer.cancel();
        // A notification shade or a system dialog: start over afterwards.
        if (!_foreground || !_safeFor(rule)) return _closeDialog();
        _secondsLeft.value = left - 1;
      });
    }
    unawaited(
      Navigator.of(
        navigatorContext,
        rootNavigator: true,
      ).push(route).whenComplete(() {
        if (_dialogRoute != route) return;
        _dialogRoute = null;
        _countdown?.cancel();
        _secondsLeft.value = null;
        // Stack reset: re-read the policy before showing it again.
        if (mounted && _foreground) {
          _retry?.cancel();
          _retry = Timer(const Duration(seconds: 1), _evaluate);
        }
      }),
    );
  }

  void _closeDialog() {
    _countdown?.cancel();
    final route = _dialogRoute;
    _dialogRoute = null;
    if (route == null) return;
    _secondsLeft.value = null;
    if (route.isActive) route.navigator?.removeRoute(route);
  }

  Future<bool> _restart(PatchRule rule, {required bool automatic}) async {
    Telemetry.log(TelemetryEvents.updatePromptResolved, {
      'prompt_kind': 'patch',
      'action': automatic ? 'automatic' : 'accepted',
      'required_patch': rule.minPatch ?? 0,
    });
    // Only a process that is still here afterwards ever reads this.
    _givenUp = _target;
    try {
      if (await _recordRestart(automatic: automatic) &&
          (!automatic || (_foreground && _safeFor(rule))) &&
          await (widget.restart ?? _terminateRestart)()) {
        return true;
      }
    } catch (_) {}
    unawaited(_forgetPlace());
    return false;
  }

  /// No restart after all: the next launch starts as any other.
  Future<void> _forgetPlace() async {
    try {
      await (await _preferences())?.remove(RestartPlace.key);
    } catch (_) {}
  }

  /// The app left the screen with a patch waiting: end it there, unless the
  /// reader is back first.
  void _leave() {
    final rule = _pending;
    if (rule == null ||
        !_log.allowsAutomatic(_target, _now) ||
        !_safeFor(rule)) {
      return;
    }
    _leftAt = _now;
    // iOS suspends a leaving app within seconds unless asked for more.
    if (_platform == 'ios') unawaited(BackgroundGrace.instance.begin());
    _leaving?.cancel();
    _leaving = Timer(ShorebirdPatchGate.leaveDelay, () => _endApp(rule));
  }

  void _stay() {
    if (_leaving == null) return;
    _leaving?.cancel();
    _leaving = null;
    if (_platform == 'ios') unawaited(BackgroundGrace.instance.end());
  }

  Future<void> _endApp(PatchRule rule) async {
    bool stillAway() {
      final left = _leftAt;
      return mounted &&
          _leaving != null &&
          _pending == rule &&
          left != null &&
          // A frozen process wakes up as the reader comes back: not then.
          _now.difference(left) <
              ShorebirdPatchGate.leaveDelay + const Duration(seconds: 1) &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused &&
          _safeFor(rule);
    }

    try {
      if (!stillAway() || (widget.locked ?? deviceLocked)()) return;
      if (!await _recordRestart(automatic: true)) return;
      Telemetry.log(TelemetryEvents.updatePromptResolved, {
        'prompt_kind': 'patch',
        'action': 'background',
        'required_patch': rule.minPatch ?? 0,
      });
      if (!stillAway()) return await _forgetPlace();
      (widget.endApp ?? endProcess)();
    } catch (_) {
      // Applied by the next cold start instead.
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
        (scope) => scope
          ..setTag('shorebird_patch', '$current')
          ..setTag('code_version', codeVersion),
      );
      if (!mounted) return;
      final prefs = await _preferences();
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
