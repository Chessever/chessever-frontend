import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

const Duration kForegroundRefreshDelay = Duration(milliseconds: 700);
const Duration kForegroundHeavyRefreshDelay = Duration(milliseconds: 1100);
const Duration kStartupWarmupDelay = Duration(seconds: 2);

/// Delay before warming up the native audio engine on startup.
///
/// Native audio init (engine spin-up + extracting the SFX assets to temp
/// files) briefly stalls the main thread. At the old 2s delay that stall landed
/// on the splash→auth brand-logo *assemble* (splash holds ~3s, the auth logo
/// assembles right after), and because the logo's [AnimationController] is
/// wall-clock driven, the stall made it skip frames — a visible "jump" + FPS
/// dip at the end of the assemble. Audio is one-time and isn't needed until a
/// board move (well past any startup flow), so we push it past the entrance
/// animations; by ~6s the logo is in its idle loop where sub-pixel motion hides
/// any stall.
const Duration kAudioWarmupDelay = Duration(seconds: 6);

/// Defers non-visual foreground work until after the first resumed frame.
///
/// Resume events arrive before the app has painted its first foreground frame.
/// Starting network refreshes, stream invalidations, or native engine recovery
/// in that same window makes the foreground transition feel choppy.
class ForegroundTaskScheduler {
  ForegroundTaskScheduler._();

  // A timer, a resume wait and an already-running task can all outlive the
  // same key. Only the current schedule may run or remove its replacement.
  static final _pending = <String, _ScheduledTask>{};

  /// Runs [task] after [delay] and the next frame, if the app is in the
  /// foreground then. A task due while the app is not resumed is dropped,
  /// unless [runWhenResumed]: then it waits for the next resume and runs
  /// once. Use that for work that must happen once per launch (the startup
  /// intake of a shared file or an attribution link), never for refreshes.
  static void schedule({
    required String key,
    required FutureOr<void> Function() task,
    Duration delay = kForegroundRefreshDelay,
    bool runWhenResumed = false,
  }) {
    cancel(key);
    final entry = _pending[key] = _ScheduledTask();
    entry.timer = Timer(delay, () {
      unawaited(
        _runAfterFrame(key, entry, task, runWhenResumed: runWhenResumed),
      );
    });
  }

  static void cancel(String key) => _pending.remove(key)?.cancel();

  static Future<void> _runAfterFrame(
    String key,
    _ScheduledTask entry,
    FutureOr<void> Function() task, {
    bool runWhenResumed = false,
  }) async {
    try {
      if (_pending[key] != entry) return;
      await WidgetsBinding.instance.endOfFrame;
      if (_pending[key] != entry) return;

      var lifecycleState = WidgetsBinding.instance.lifecycleState;
      while (lifecycleState != null &&
          lifecycleState != AppLifecycleState.resumed) {
        if (!runWhenResumed) return;
        _addBreadcrumb(
          key,
          'foreground task waiting for resume',
          data: {'lifecycle_state': lifecycleState.name},
        );
        await entry.nextResume();
        if (_pending[key] != entry) return;
        await WidgetsBinding.instance.endOfFrame;
        if (_pending[key] != entry) return;
        lifecycleState = WidgetsBinding.instance.lifecycleState;
      }

      _addBreadcrumb(
        key,
        'foreground task started',
        data: {'lifecycle_state': lifecycleState?.name},
      );
      final stopwatch = Stopwatch()..start();
      await task();
      stopwatch.stop();
      _addBreadcrumb(
        key,
        'foreground task completed',
        data: {
          'elapsed_ms': stopwatch.elapsedMilliseconds,
          'lifecycle_state': lifecycleState?.name,
        },
      );
    } catch (error, stackTrace) {
      debugPrint('Foreground task "$key" failed: $error');
      _addBreadcrumb(
        key,
        'foreground task failed',
        data: {'error': error.toString()},
        level: SentryLevel.warning,
      );
      if (kDebugMode) {
        debugPrintStack(stackTrace: stackTrace);
      }
    } finally {
      if (_pending[key] == entry) {
        _pending.remove(key);
      }
    }
  }

  static void _addBreadcrumb(
    String key,
    String message, {
    Map<String, dynamic>? data,
    SentryLevel level = SentryLevel.info,
  }) {
    try {
      Sentry.addBreadcrumb(
        Breadcrumb(
          category: 'foreground_task',
          message: message,
          type: 'debug',
          data: <String, dynamic>{'key': key, ...?data},
          level: level,
        ),
      );
    } catch (_) {
      // Diagnostics must never affect scheduled work.
    }
  }
}

class _ScheduledTask {
  late final Timer timer;
  VoidCallback? _cancelWait;

  void cancel() {
    timer.cancel();
    _cancelWait?.call();
  }

  Future<void> nextResume() {
    final resumed = Completer<void>();
    late final AppLifecycleListener listener;
    void finish() {
      if (resumed.isCompleted) return;
      _cancelWait = null;
      listener.dispose();
      resumed.complete();
    }

    _cancelWait = finish;
    listener = AppLifecycleListener(onResume: finish);
    return resumed.future;
  }
}
