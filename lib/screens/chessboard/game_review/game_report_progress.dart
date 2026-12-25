import 'dart:math' as math;

/// The progress a running report approaches but never reaches.
/// Completion is reserved for the final report payload.
const double kRunningGameReportProgressCeiling = 0.97;

/// The highest value a progress callback can claim while a report runs. Just
/// under the ceiling, so there is always room left to keep creeping.
const double kReportedGameReportProgressLimit = 0.96;

/// Keeps the report progress bar moving between sparse progress callbacks.
///
/// Two modes, because the two report paths have different problems:
///
/// * **Local (engine) passes** call back once per analysed position, which is
///   already a truthful, evenly-spaced bar. Left [start]ed-less, this only
///   clamps and enforces monotonicity — the local path keeps the progress it
///   always had.
/// * **The server path** answers once per poll, and the job spends most of its
///   life inside one phase, so the raw fraction sits still long enough to read
///   as a hang. [start] arms a time curve that carries the bar between polls.
///
/// The curve is a quick start (the web and desktop apps use the same numbers,
/// in `lib/utils/report_progress_pace.dart`; change both together), then a
/// steady pace to [_expectedMark] at [expectedSeconds], then an ever
/// slower creep. A real callback ahead of it moves the curve's own clock
/// forward, so the bar goes on from there instead of waiting to be caught up.
/// It never moves backwards and cannot reach 1: completion belongs to the
/// arrival of the report itself.
class GameReportProgressSimulator {
  GameReportProgressSimulator({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  DateTime? _startedAt;
  double _expected = 0;

  /// Seconds the curve was moved forward by callbacks that were ahead of it.
  double _skipped = 0;
  double _value = 0;

  double get value => _value;

  /// How long the server usually needs for a game of [plies] half-moves, of
  /// which [evaluatedPlies] already carry an evaluation.
  ///
  /// Measured on 2026-12-24: 5 s (fast machine) to 20 s (slow one) for about
  /// 50 moves, and 3 s with existing evaluations.
  static double expectedSeconds({required int plies, int evaluatedPlies = 0}) {
    if (plies > 0 && evaluatedPlies >= plies * 0.9) return 4;
    final moves = (plies + 1) ~/ 2;
    return (3 + 0.2 * moves).clamp(5.0, 25.0).toDouble();
  }

  /// Arms the time curve. Called when a run that needs it begins.
  void start({required int plies, int evaluatedPlies = 0}) {
    _startedAt = _now();
    _expected = expectedSeconds(plies: plies, evaluatedPlies: evaluatedPlies);
    _skipped = 0;
    _value = 0;
  }

  /// Disarms the curve and forgets the run.
  void reset() {
    _startedAt = null;
    _skipped = 0;
    _value = 0;
  }

  /// Accepts a real progress callback and returns the value to display.
  double observe(double reportedProgress) {
    final reported = reportedProgress.isFinite
        ? reportedProgress.clamp(0.0, kReportedGameReportProgressLimit)
        : 0.0;
    if (_startedAt == null) {
      // No curve armed: pass the real fraction through, monotonically.
      _value = math.max(_value, reported.toDouble());
      return _value;
    }
    final ahead = _secondsAt(reported.toDouble()) - _curveSeconds;
    if (ahead > 0) _skipped += ahead;
    return tick();
  }

  /// Advances the display while the server is between polling callbacks.
  double tick() {
    if (_startedAt == null) return _value;
    final gap = _progressAt(_curveSeconds) - _value;
    // Ease toward the curve instead of jumping when a callback moved it.
    if (gap > 0) _value += gap < _snap ? gap : gap * _easing;
    return _value;
  }

  double get _curveSeconds {
    final elapsed = _now().difference(_startedAt!).inMilliseconds / 1000;
    return math.max(0, elapsed) + _skipped;
  }

  double _progressAt(double seconds) {
    if (seconds <= _quickSeconds) return _quickMark * seconds / _quickSeconds;
    if (seconds <= _expected) {
      return _quickMark +
          (_expectedMark - _quickMark) *
              (seconds - _quickSeconds) /
              (_expected - _quickSeconds);
    }
    final over = seconds - _expected;
    return _expectedMark +
        (kRunningGameReportProgressCeiling - _expectedMark) *
            over /
            (over + _expected / 2);
  }

  /// The inverse of [_progressAt], for a [progress] below the ceiling.
  double _secondsAt(double progress) {
    if (progress <= _quickMark) return _quickSeconds * progress / _quickMark;
    if (progress <= _expectedMark) {
      return _quickSeconds +
          (_expected - _quickSeconds) *
              (progress - _quickMark) /
              (_expectedMark - _quickMark);
    }
    return _expected +
        (_expected / 2) *
            (progress - _expectedMark) /
            (kRunningGameReportProgressCeiling - progress);
  }

  /// The quick start: [_quickMark] is reached after [_quickSeconds].
  static const double _quickSeconds = 0.6;
  static const double _quickMark = 0.10;

  /// Where the steady pace ends, at the expected time.
  static const double _expectedMark = 0.87;

  /// The share of the gap to the curve closed per tick, and the gap small
  /// enough to close at once.
  static const double _easing = 0.35;
  static const double _snap = 0.002;
}
