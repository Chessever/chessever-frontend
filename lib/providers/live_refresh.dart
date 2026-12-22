import 'dart:async';
import 'dart:math';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final Random _random = Random();

/// A repeated read that has not answered by now counts as failed. Without
/// it, one request lost in a network change would block every later one.
const Duration kLiveReadTimeout = Duration(seconds: 20);

/// Wait before trying a failed read again: longer after each failure, and
/// randomised so that phones do not all come back at the same moment.
/// Same steps as desktop's `live_refresh.dart`.
Duration liveRetryDelay(int attempt, {Random? random}) {
  const seconds = <int>[2, 5, 15, 30, 60, 120];
  final step = seconds[attempt.clamp(0, seconds.length - 1)];
  final spread = 0.75 + (random ?? _random).nextDouble() * 0.5;
  return Duration(milliseconds: (step * 1000 * spread).round());
}

/// Whether a repeated read may run again after failures.
///
/// Uses the wall clock, so time spent suspended counts as waited.
class LiveRetryGate {
  int _failures = 0;
  DateTime? _until;

  bool get failing => _failures > 0;

  /// What is left of the wait; zero when the read may run.
  Duration remaining(DateTime now) {
    final until = _until;
    if (until == null || !now.isBefore(until)) return Duration.zero;
    return until.difference(now);
  }

  bool isOpen(DateTime now) => remaining(now) == Duration.zero;

  void failed(DateTime now) => _until = now.add(liveRetryDelay(_failures++));

  void reset() {
    _failures = 0;
    _until = null;
  }
}

/// Keeps a Supabase table stream alive for as long as its provider is.
///
/// `SupabaseStreamBuilder` closes for good when one of its reads fails, which
/// includes the read it does after every reconnect, so also on each return to
/// the app. A provider holding such a stream then keeps its last value for the
/// rest of the session. This opens a new stream after any end or error,
/// waiting longer each time ([liveRetryDelay]).
///
/// While the app is in the background nothing is subscribed; on return a new
/// stream reads the current rows. The provider keeps its last value between.
/// Owns its source as `ownedStream` does.
Stream<T> keepLiveStream<T>(Ref ref, Stream<T> Function() open) {
  final controller = StreamController<T>();
  StreamSubscription<T>? source;
  Timer? retry;
  var generation = 0;
  var attempt = 0;
  var hasValue = false;
  var disposed = false;
  var foreground = ref.read(appInForegroundProvider);

  void stop() {
    generation++;
    retry?.cancel();
    retry = null;
    unawaited(source?.cancel());
    source = null;
  }

  late void Function() start;

  void restartLater(DateTime? firstValueAt) {
    stop();
    // Every stream begins with a read, so one value does not mean it is
    // healthy; staying open for a while after it does.
    if (firstValueAt != null &&
        DateTime.now().difference(firstValueAt) > const Duration(seconds: 30)) {
      attempt = 0;
    }
    retry = Timer(liveRetryDelay(attempt++), start);
  }

  start = () {
    stop();
    if (disposed || !foreground) return;
    final mine = generation;
    DateTime? firstValueAt;
    bool current() => !disposed && mine == generation;
    source = open().listen(
      (value) {
        if (!current()) return;
        hasValue = true;
        firstValueAt ??= DateTime.now();
        controller.add(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!current()) return;
        // Listeners keep the last good value; only a stream that never had
        // one reports that it cannot be read.
        if (!hasValue) controller.addError(error, stackTrace);
        restartLater(firstValueAt);
      },
      onDone: () {
        if (current()) restartLater(firstValueAt);
      },
    );
  };

  ref.listen<bool>(appInForegroundProvider, (_, next) {
    if (next == foreground) return;
    foreground = next;
    attempt = 0;
    foreground ? start() : stop();
  });
  ref.onDispose(() {
    disposed = true;
    stop();
    unawaited(controller.close());
  });
  start();
  return controller.stream;
}
