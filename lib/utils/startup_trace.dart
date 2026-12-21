import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// Cold-start phase timing that also works in store builds.
///
/// One process-wide [Stopwatch] starts at the top of `main()`
/// ([StartupTrace.start]); every [mark] prints one line
///
/// ```
/// [startup +412ms] supabase:done
/// ```
///
/// through the ROOT zone's `print`, so [ReleaseConsole] (which swallows
/// `print` and `debugPrint` in release builds) does not hide it: it reaches
/// logcat (`adb logcat -s flutter`) and the iOS device console. Each phase
/// also lands as a `startup:<phase>` instant event on the Dart timeline, for
/// DevTools and Perfetto traces of profile builds.
///
/// Each phase is printed once per process (the first time it is reached),
/// so a later refresh, a second Home or a retried step never prints again.
/// The lines stop once the phases are all reached; about fifteen per launch.
///
/// Off with `--dart-define=CHESSEVER_STARTUP_TRACE=false`.
abstract final class StartupTrace {
  static const bool enabled = bool.fromEnvironment(
    'CHESSEVER_STARTUP_TRACE',
    defaultValue: true,
  );

  static final Stopwatch _clock = Stopwatch();
  static final Map<String, int> _marks = <String, int>{};
  static final Map<String, Completer<void>> _waiters =
      <String, Completer<void>>{};

  /// Starts the process clock. Call first thing in `main()`; later calls do
  /// nothing.
  static void start() {
    if (!_clock.isRunning && _clock.elapsedTicks == 0) _clock.start();
  }

  /// Milliseconds since [start].
  static int get elapsedMs => _clock.elapsedMilliseconds;

  /// Every phase reached so far, with its time since [start] in ms.
  static Map<String, int> get marks => Map.unmodifiable(_marks);

  /// Completes once [phase] is reached, or at once if it already was. With
  /// the trace switched off it never completes: always race it against a
  /// timeout.
  static Future<void> reached(String phase) {
    if (_marks.containsKey(phase)) return Future<void>.value();
    return (_waiters[phase] ??= Completer<void>()).future;
  }

  /// Records [phase] the first time it is reached. Cheap: one map lookup
  /// once a phase is known.
  static void mark(String phase) {
    if (!enabled || _marks.containsKey(phase)) return;
    start();
    final ms = _clock.elapsedMilliseconds;
    _marks[phase] = ms;
    _waiters.remove(phase)?.complete();
    try {
      developer.Timeline.instantSync('startup:$phase');
    } catch (_) {}
    final line = '[startup +${ms}ms] $phase';
    if (_sink != null) {
      _sink!(line);
      return;
    }
    Zone.root.print(line);
  }

  static void Function(String line)? _sink;

  @visibleForTesting
  static void debugReset({void Function(String line)? sink}) {
    _marks.clear();
    _waiters.clear();
    _clock
      ..stop()
      ..reset();
    _sink = sink;
  }
}
