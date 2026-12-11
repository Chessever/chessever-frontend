import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

/// What a reader did on one board visit, sent once as `Board Session Ended`.
///
/// Gestures that can repeat quickly (move taps and swipes, flips, line taps)
/// only bump an `int` here; nothing is sent per gesture. [panelOpened] logs
/// `Board Panel Opened` the first time each panel opens in the visit.
class BoardSessionTelemetry {
  BoardSessionTelemetry({Map<String, Object?> properties = const {}})
    : _properties = Map<String, Object?>.of(properties),
      _clock = Stopwatch()..start();

  final Map<String, Object?> _properties;
  final Stopwatch _clock;
  final Set<String> _panels = <String>{};
  final Map<String, int> _counts = <String, int>{};
  bool _ended = false;

  /// Bumps a counter, e.g. `nav_tap`, `nav_swipe`, `games_switched`,
  /// `flips`, `engine_line_taps`, `analysis_moves`, `long_presses`.
  /// Sent as `<name>_count`.
  void count(String name, [int by = 1]) {
    if (_ended) return;
    _counts[name] = (_counts[name] ?? 0) + by;
  }

  /// Notes that [panel] opened (`notation`, `explorer`, `engine`, `review`,
  /// `video`, `standings`, `games`, `pgn`...). Logs once per panel per visit.
  void panelOpened(String panel, {String? method}) {
    if (_ended || !_panels.add(panel)) return;
    Telemetry.log(TelemetryEvents.boardPanelOpened, {
      'panel': panel,
      'method': ?method,
      ..._properties,
    });
  }

  /// Adds or replaces a property sent with the summary (e.g. `is_live`).
  void set(String key, Object? value) => _properties[key] = value;

  /// Sends `Board Session Ended`. Later calls do nothing.
  void end() {
    if (_ended) return;
    _ended = true;
    _clock.stop();
    Telemetry.log(TelemetryEvents.boardSessionEnded, {
      ..._properties,
      'duration_ms': _clock.elapsedMilliseconds,
      'panels_opened': _panels.toList(growable: false),
      for (final entry in _counts.entries) '${entry.key}_count': entry.value,
    });
  }
}
