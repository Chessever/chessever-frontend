import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;

import 'package:amplitude_flutter/constants.dart' show Constants;
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/screen_tracker.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Fire-and-forget feature-usage events (docs/analytics-events.md).
///
/// Why nothing here can cost a frame:
/// - [log] only appends a small record to an in-memory queue and arms one
///   [Timer]. No await, no platform channel, no JSON, no I/O at the call site.
/// - The queue is drained later from a timer, and the drain waits while an
///   animation, scroll or drag is running (`transientCallbackCount > 0`), up to
///   [_maxDeferral]. A drain never runs inside a frame.
/// - Every step is wrapped in try/catch: analytics can never throw into the
///   caller. A full queue drops its oldest events instead of growing.
///
/// Call it from gesture and action handlers, never from `build`, animation
/// listeners or per-tick callbacks. Use [logOnce] for "first use per app
/// session" and [logThrottled] for gestures that can repeat quickly.
///
/// Events logged here are not forwarded to AppsFlyer (the legacy events keep
/// their forwarding). They do reach the in-app messaging trigger stream, like
/// every other event.
abstract final class Telemetry {
  static const int _maxQueue = 500;
  static const int _maxPerDrain = 40;
  static const Duration _drainDelay = Duration(milliseconds: 800);
  static const Duration _busyRetry = Duration(milliseconds: 500);
  static const Duration _maxDeferral = Duration(seconds: 6);

  static final Queue<TelemetryEvent> _queue = Queue<TelemetryEvent>();
  static final Set<String> _once = <String>{};
  // Board and report keys refer to a specific object that can survive
  // multiple sessions. A long pause does not mean the visit ended.
  static final Set<String> _oncePerObject = <String>{};
  static int _keyEpoch = 0;
  static final Map<String, int> _lastLoggedAt = <String, int>{};
  static Timer? _timer;
  static int? _backgroundedAt;

  /// Busy retries since the queue was last emptied; bounded by
  /// [_maxDeferral] / [_busyRetry] so events are never held forever.
  static int _deferrals = 0;

  /// Replaces the Amplitude call in tests. Null in the app.
  @visibleForTesting
  static void Function(TelemetryEvent event)? debugSink;

  /// Forces "no animation running" in tests.
  @visibleForTesting
  static bool Function()? debugIsBusy;

  /// Under `flutter test` the queue drains on a microtask, so no widget test
  /// ends with a pending telemetry timer. Set true to test the app's timer.
  @visibleForTesting
  static bool debugUseTimers = false;

  static final bool _inFlutterTest = _detectFlutterTest();
  static bool _microtaskScheduled = false;

  static bool _detectFlutterTest() {
    if (kIsWeb) return false;
    try {
      return Platform.environment['FLUTTER_TEST'] == 'true';
    } catch (_) {
      return false;
    }
  }

  /// Queue one event. Returns at once; never throws.
  static void log(String event, [Map<String, Object?>? properties]) {
    try {
      if (event.isEmpty || AnalyticsService.instance.optedOut) return;
      _queue.add(
        TelemetryEvent(
          name: event,
          occurredAtMillis: DateTime.now().millisecondsSinceEpoch,
          identityEpoch: AnalyticsService.instance.identityEpoch,
          properties: properties == null
              ? const <String, Object?>{}
              : Map<String, Object?>.of(properties),
          screen: ScreenTracker.instance.current,
        ),
      );
      while (_queue.length > _maxQueue) {
        _queue.removeFirst();
      }
      _arm(_drainDelay);
    } catch (error) {
      if (kDebugMode) debugPrint('[Telemetry] log($event) failed: $error');
    }
  }

  /// A tab, pager page or section inside the current route became the
  /// visible screen (`home_today`, `event_standings`). Logs `Screen Viewed`
  /// with `screen_kind: tab` when it changes. [method] records how it changed.
  static void screenTab(
    BuildContext context,
    String screen, {
    String? method,
    Map<String, Object?>? properties,
  }) {
    try {
      final previous = ScreenTracker.instance.setTab(context, screen);
      if (previous == null || previous == screen) return;
      log(TelemetryEvents.screenViewed, {
        'screen_name': screen,
        'screen': screen,
        'screen_kind': 'tab',
        'previous_screen_id': previous,
        'method': ?method,
        ...?properties,
      });
    } catch (_) {}
  }

  static void _checkIdentity() {
    final epoch = AnalyticsService.instance.identityEpoch;
    if (_keyEpoch == epoch) return;
    _keyEpoch = epoch;
    _once.clear();
    _oncePerObject.clear();
    _lastLoggedAt.clear();
  }

  /// Once per app session, except for explicit board and report keys.
  static void logOnce(
    String key,
    String event, [
    Map<String, Object?>? properties,
  ]) {
    try {
      _checkIdentity();
      final keys =
          event == TelemetryEvents.tobyPredictionViewed ||
              event == TelemetryEvents.gameReportInteracted
          ? _oncePerObject
          : _once;
      if (!keys.add(key)) return;
    } catch (_) {
      return;
    }
    log(event, properties);
  }

  /// Queue [event] at most once per [interval] for the same [key].
  static void logThrottled(
    String key,
    Duration interval,
    String event, [
    Map<String, Object?>? properties,
  ]) {
    try {
      _checkIdentity();
      final now = DateTime.now().millisecondsSinceEpoch;
      final last = _lastLoggedAt[key];
      if (last != null && now - last < interval.inMilliseconds) return;
      _lastLoggedAt[key] = now;
      if (_lastLoggedAt.length > 256) _lastLoggedAt.clear();
    } catch (_) {
      return;
    }
    log(event, properties);
  }

  static void _arm(Duration delay) {
    if (_inFlutterTest && !debugUseTimers) {
      if (_microtaskScheduled) return;
      _microtaskScheduled = true;
      scheduleMicrotask(() {
        _microtaskScheduled = false;
        _flushAll();
      });
      return;
    }
    if (_timer != null) return;
    _timer = Timer(delay, _drain);
  }

  static bool _isBusy() {
    final override = debugIsBusy;
    if (override != null) return override();
    try {
      return SchedulerBinding.instance.transientCallbackCount > 0;
    } catch (_) {
      return false;
    }
  }

  static void _drain() {
    _timer = null;
    try {
      final maxDeferrals =
          _maxDeferral.inMilliseconds ~/ _busyRetry.inMilliseconds;
      if (_isBusy() && _deferrals < maxDeferrals) {
        _deferrals++;
        _arm(_busyRetry);
        return;
      }
      _deferrals = 0;
      var sent = 0;
      while (_queue.isNotEmpty && sent < _maxPerDrain) {
        _send(_queue.removeFirst());
        sent++;
      }
      if (_queue.isNotEmpty) _arm(_busyRetry);
    } catch (error) {
      if (kDebugMode) debugPrint('[Telemetry] drain failed: $error');
    }
  }

  static void _send(TelemetryEvent event) {
    try {
      if (AnalyticsService.instance.optedOut ||
          event.identityEpoch != AnalyticsService.instance.identityEpoch) {
        return;
      }
      final area = TelemetryEvents.featureArea[event.name];
      if (area == null && kDebugMode) {
        debugPrint('[Telemetry] "${event.name}" is not in TelemetryEvents');
      }
      final properties = <String, Object?>{
        'surface': 'mobile',
        'feature_area': ?area,
        'screen': ?event.screen,
        'form_factor': _formFactor(),
        'orientation': _orientation(),
        ...event.properties,
      };
      final sink = debugSink;
      if (sink != null) {
        sink(event.withProperties(properties));
        return;
      }
      AnalyticsService.instance.trackEventDetached(
        event.name,
        properties: properties,
        occurredAtMillis: event.occurredAtMillis,
        forwardToAppsFlyer: false,
      );
    } catch (error) {
      if (kDebugMode) debugPrint('[Telemetry] send ${event.name}: $error');
    }
  }

  static String? _formFactor() {
    try {
      return ResponsiveHelper.isTablet ? 'tablet' : 'phone';
    } catch (_) {
      return null;
    }
  }

  static String? _orientation() {
    try {
      return ResponsiveHelper.isLandscape ? 'landscape' : 'portrait';
    } catch (_) {
      return null;
    }
  }

  /// Handoff before Dart timers can be suspended. Use the SDK's own session
  /// events and upload policy. This creates neither an end nor a new launch.
  static void backgrounded({int? nowMillis}) {
    _backgroundedAt ??= nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    _flushAll();
  }

  /// Match the mobile SDK's inactivity window for local once-only keys.
  /// A permission sheet or a second resume must not re-arm a prompt event.
  static void resumed({int? nowMillis}) {
    final last = _backgroundedAt;
    _backgroundedAt = null;
    if (last == null) return;
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    if (now - last >= Constants.minTimeBetweenSessionsMillisForMobile) {
      _once.clear();
      _lastLoggedAt.clear();
    }
  }

  /// Sends everything queued now, ignoring the animation check. Tests only.
  @visibleForTesting
  static void debugFlush() => _flushAll();

  static void _flushAll() {
    _timer?.cancel();
    _timer = null;
    _deferrals = 0;
    while (_queue.isNotEmpty) {
      _send(_queue.removeFirst());
    }
  }

  @visibleForTesting
  static int get debugQueueLength => _queue.length;

  @visibleForTesting
  static void debugReset() {
    _timer?.cancel();
    _timer = null;
    _deferrals = 0;
    _backgroundedAt = null;
    _queue.clear();
    _once.clear();
    _oncePerObject.clear();
    _lastLoggedAt.clear();
    debugSink = null;
    debugIsBusy = null;
    debugUseTimers = false;
  }
}

/// One queued event.
@immutable
class TelemetryEvent {
  const TelemetryEvent({
    required this.name,
    required this.properties,
    required this.occurredAtMillis,
    required this.identityEpoch,
    this.screen,
  });

  final String name;
  final Map<String, Object?> properties;
  final int occurredAtMillis;
  final int identityEpoch;

  /// The canonical screen when the event was logged.
  final String? screen;

  TelemetryEvent withProperties(Map<String, Object?> next) => TelemetryEvent(
    name: name,
    properties: next,
    screen: screen,
    occurredAtMillis: occurredAtMillis,
    identityEpoch: identityEpoch,
  );

  @override
  String toString() => 'TelemetryEvent($name, $properties)';
}

/// Small helpers for property values.
abstract final class TelemetryValues {
  /// `0`, `1`, `2-5`, `6-20`, `21-100`, `101-500`, `500+`.
  static String countBucket(int count) {
    if (count <= 0) return '0';
    if (count == 1) return '1';
    if (count <= 5) return '2-5';
    if (count <= 20) return '6-20';
    if (count <= 100) return '21-100';
    if (count <= 500) return '101-500';
    return '500+';
  }
}
