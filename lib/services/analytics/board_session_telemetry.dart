import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

/// What a reader did on one board visit, sent once as `Board Session Ended`.
///
/// The first deliberate gesture gets one early signal even if the OS later
/// kills the app without disposing the board. Repeats only update counters.
class BoardSessionTelemetry {
  BoardSessionTelemetry({
    Map<String, Object?> properties = const {},
    bool foreground = true,
    Stopwatch? clock,
  }) : _properties = Map<String, Object?>.of(properties),
       _foreground = foreground,
       _visibleSince = foreground ? 0 : null,
       _clock = (clock ?? Stopwatch())..start();

  static int _nextVisit = 0;
  final int visitNumber = ++_nextVisit;
  final int _epoch = AnalyticsService.instance.identityEpoch;
  final Map<String, Object?> _properties;
  final Stopwatch _clock;
  final Set<String> _panels = <String>{};
  final Map<String, int> _counts = <String, int>{};
  bool _ended = false;
  bool _foreground;
  bool _uncovered = true;
  int? _visibleSince;
  int _visibleMs = 0;
  int? _firstSwitchMs;
  String? _firstInteraction;

  bool get isActive =>
      !_ended && _epoch == AnalyticsService.instance.identityEpoch;

  int get _foregroundMs =>
      _visibleMs +
      (_visibleSince == null ? 0 : _clock.elapsedMilliseconds - _visibleSince!);

  /// The app may resume underneath a covering route (or vice versa).
  /// Neither signal alone means that this board is back in view.
  void visibility({bool? foreground, bool? uncovered}) {
    if (!isActive) return;
    _foreground = foreground ?? _foreground;
    _uncovered = uncovered ?? _uncovered;
    if (_foreground && _uncovered) {
      _visibleSince ??= _clock.elapsedMilliseconds;
    } else if (_visibleSince != null) {
      _visibleMs = _foregroundMs;
      _visibleSince = null;
    }
  }

  /// Bumps a counter, e.g. `nav_tap`, `nav_swipe`, `games_switched`,
  /// `flips`, `engine_line_taps`, `analysis_moves`, `long_presses`.
  /// Sent as `<name>_count`.
  void count(String name, [int by = 1]) {
    if (!isActive || by <= 0) return;
    _counts[name] = (_counts[name] ?? 0) + by;
    if (name == 'games_switched') _firstSwitchMs ??= _foregroundMs;
    if (_firstInteraction != null) return;
    _firstInteraction = name;
    Telemetry.log(TelemetryEvents.boardInteractionStarted, {
      'board_visit_number': visitNumber,
      'action': name,
      'foreground_ms': _foregroundMs,
      'source': ?_properties['source'],
      'is_live': ?_properties['is_live'],
      'game_kind': ?_properties['game_kind'],
    });
  }

  /// Notes that [panel] opened (`notation`, `explorer`, `engine`, `review`,
  /// `video`, `standings`, `games`, `pgn`...). Logs once per panel per visit.
  void panelOpened(String panel, {String? method}) {
    if (!isActive || !_panels.add(panel)) return;
    Telemetry.log(TelemetryEvents.boardPanelOpened, {
      'board_visit_number': visitNumber,
      'panel': panel,
      'method': ?method,
      ..._properties,
    });
  }

  /// Adds or replaces a property sent with the summary (e.g. `is_live`).
  void set(String key, Object? value) => _properties[key] = value;

  /// Sends `Board Session Ended`. Later calls do nothing.
  void end() {
    if (!isActive) return;
    _ended = true;
    _clock.stop();
    Telemetry.log(TelemetryEvents.boardSessionEnded, {
      ..._properties,
      'board_visit_number': visitNumber,
      'duration_ms': _clock.elapsedMilliseconds,
      'foreground_ms': _foregroundMs,
      'initial_game_foreground_ms': _firstSwitchMs ?? _foregroundMs,
      'interacted': _firstInteraction != null,
      'first_interaction': ?_firstInteraction,
      'panels_opened': _panels.toList(growable: false),
      for (final entry in _counts.entries) '${entry.key}_count': entry.value,
    });
  }
}
