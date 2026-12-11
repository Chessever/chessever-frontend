import 'package:flutter/foundation.dart';

/// Timeline of the board's engine path, printed as `[SFTRACE ...]` lines in
/// debug and profile builds (nothing in release).
///
/// Every mark carries the time since the app started and, after a board
/// position was asked for ([request]), the time since that request: one move
/// reads as request → cascade → engine job → `go` → first line → on screen.
/// Engine starts, restarts and probes are counted so a session's log says how
/// often the engine was rebuilt.
class EngineTrace {
  EngineTrace._();

  static const bool enabled = !kReleaseMode;

  static final Stopwatch _clock = Stopwatch()..start();
  static int? _requestAt;
  static int engineStarts = 0;
  static int engineRestarts = 0;
  static int inputProbes = 0;

  static int get nowMs => _clock.elapsedMilliseconds;

  /// A board position was asked for (a move landed, the board opened).
  static void request(String what) {
    if (!enabled) return;
    _requestAt = _clock.elapsedMilliseconds;
    mark('request $what');
  }

  static void mark(String event) {
    if (!enabled) return;
    final now = _clock.elapsedMilliseconds;
    final since = _requestAt == null ? '' : ' +${now - _requestAt!}';
    debugPrint('[SFTRACE ${now}ms$since] $event');
  }
}
