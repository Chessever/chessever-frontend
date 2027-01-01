import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Everything that tells us a phone froze or crashed. Sessions and freezes were
/// off on Android from February 2026 to January 2027 to save overhead, and for
/// those months nobody could see that the app froze. Measure before switching
/// one off, and say what goes dark:
void turnOnCrashReports(SentryFlutterOptions options) {
  options
    // Without it some errors never arrive, so a rare crash looks like none.
    ..sampleRate = 1.0
    // Without it there is no crash-free rate, so no way to tell a bad version.
    ..enableAutoSessionTracking = true
    // Without it no native crash arrives, and no Android freeze either.
    ..enableNativeCrashHandling = true
    // Android freezes. On Android 11+ the system's record of the last death is
    // read at the next start, off the main thread; older ones get a small
    // watchdog thread.
    ..anrEnabled = true
    // Android 12+: native deaths the in-process handler missed.
    ..enableTombstone = true
    // iOS freezes, and iOS memory kills. Safe only while `options.debug` is
    // off, see main.dart.
    ..enableAppHangTracking = true
    ..enableWatchdogTerminationTracking = true
    // Without it freezes and native crashes do not say where the reader was.
    ..enableNdkScopeSync = true;
}

/// What the reader was doing, for reports of crashes, freezes and kills.
///
/// Only screen ids and action names, never what was on the screen: no names,
/// searches or game ids.
abstract final class ReaderTrail {
  /// `AppExitBridge.kt`.
  static const _channel = MethodChannel('com.chessever/app_exit');

  /// Newest first. Android keeps 128 bytes of it, which is about five.
  static final List<String> _steps = [];
  static String _screen = '';
  static Timer? _noteTimer;

  /// The reader is now on [screen], an id of `ScreenTracker`.
  static void screen(String screen) {
    _screen = screen;
    Sentry.configureScope((scope) => scope.setTag('screen', screen));
    _step(screen, 'screen');
  }

  /// The reader did [name], the name of an analytics event.
  static void action(String name) => _step(name, 'action');

  static void _step(String step, String category) {
    Sentry.addBreadcrumb(Breadcrumb(message: step, category: category));
    if (!Platform.isAndroid) return;
    _steps.insert(0, step);
    if (_steps.length > 8) _steps.removeLast();
    // Once a second at most: some actions come in bursts.
    _noteTimer ??= Timer(const Duration(seconds: 1), () {
      _noteTimer = null;
      unawaited(
        _channel
            .invokeMethod<void>(
              'note',
              [if (_steps.first != _screen) _screen, ..._steps].join('<'),
            )
            .catchError((Object _) {}),
      );
    });
  }

  /// Tells Sentry, once, that Android killed the app last time while it was on
  /// screen. Freezes and native crashes come from Sentry itself.
  static Future<void> reportLastExit() async {
    if (!Platform.isAndroid) return;
    try {
      final exit = await _channel.invokeMapMethod<String, Object?>('lastExit');
      if (exit == null) return;
      final reason = exit['reason'] as String;
      final at = DateTime.fromMillisecondsSinceEpoch(
        exit['timestamp'] as int,
        isUtc: true,
      );
      final note = (exit.remove('note') as String? ?? '').split('<');
      await Sentry.captureEvent(
        SentryEvent(
          message: SentryMessage('Android killed the app on screen: $reason'),
          level: SentryLevel.fatal,
          timestamp: at,
          fingerprint: ['android-exit', reason],
          tags: {
            exitReasonTag: reason,
            'screen': note.first.isEmpty ? 'unknown' : note.first,
          },
          // That run's steps, in place of this run's.
          breadcrumbs: [
            for (final step in note.skip(1).toList().reversed)
              Breadcrumb(message: step, category: 'before_exit', timestamp: at),
            Breadcrumb(message: reason, category: 'exit', timestamp: at),
          ],
          contexts: Contexts()..['last_exit'] = exit,
        ),
      );
    } catch (_) {}
  }

  /// On the events of [reportLastExit] only.
  static const exitReasonTag = 'exit.reason';
}
