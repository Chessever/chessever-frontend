import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/analytics/board_session_telemetry.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_context.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/utils/responsive_helper.dart';

/// Board-side helpers for feature-usage telemetry (docs/analytics-events.md).
///
/// One [BoardSessionTelemetry] per open board screen. Boards can be pushed
/// over boards, so the open sessions are a stack and [current] is the top
/// one. Widgets deep in the board bump its counters with [count]. The first
/// counted action produces one signal before the final summary.
abstract final class BoardTelemetry {
  static final List<BoardSessionTelemetry> _open = <BoardSessionTelemetry>[];

  /// The visible board's session, if a board is open.
  static BoardSessionTelemetry? get current =>
      _open.isEmpty ? null : _open.last;

  /// Logs `Board Opened` and starts the visit's summary.
  static BoardSessionTelemetry open({
    required GamesTourModel game,
    required ChessboardView source,
    required int gamesCount,
    bool foreground = true,
  }) {
    final properties = gameProperties(game);
    final session = BoardSessionTelemetry(
      properties: {...properties, 'source': source.name},
      foreground: foreground,
    );
    Telemetry.log(TelemetryEvents.boardOpened, {
      ...properties,
      'board_visit_number': session.visitNumber,
      'source': source.name,
      'layout': _layout(),
      'games_count_bucket': TelemetryValues.countBucket(gamesCount),
    });
    _open.add(session);
    return session;
  }

  /// Ends [session] (sends `Board Session Ended`).
  static void close(BoardSessionTelemetry? session) {
    if (session == null) return;
    _open.remove(session);
    session.end();
  }

  /// Bumps a counter on the visible board's summary.
  static void count(String name) => current?.count(name);

  /// The summary keeps the initial game. The switch describes the actual
  /// destination, after the page handler has resolved it.
  static void switched(
    BoardSessionTelemetry? session,
    GamesTourModel game, {
    required bool deliberate,
    required bool forward,
  }) {
    if (session == null || !session.isActive) return;
    session.count('games_switched');
    Telemetry.logThrottled(
      'board_game_switched_${session.visitNumber}',
      const Duration(seconds: 1),
      TelemetryEvents.boardGameSwitched,
      {
        'board_visit_number': session.visitNumber,
        'method': deliberate ? 'list_tap' : 'swipe',
        'direction': forward ? 'next' : 'prev',
        'game_kind': game.source.name,
        'is_live': game.gameStatus == GameStatus.ongoing,
        if (game.source == GameSource.supabase && game.tourId.isNotEmpty)
          'tour_id': game.tourId,
      },
    );
  }

  /// Notes a panel opening on the visible board (once per visit).
  static void panel(String panel, {String? method}) =>
      current?.panelOpened(panel, method: method);

  /// The reader flipped the board (`button`, `menu`, `vertical_drag`).
  static void flipped(String method) {
    count('flips');
    Telemetry.log(TelemetryEvents.boardFlipped, {'method': method});
  }

  /// An engine line was used (`tap`, `long_press`, `drag_preview`, `toby`).
  /// Counted on the summary every time; logged at most once per 2 s.
  static void engineLine(int rank, String method, {String? engine}) {
    count('engine_line_taps');
    Telemetry.logThrottled(
      'engine_line_tapped',
      const Duration(seconds: 2),
      TelemetryEvents.engineLineTapped,
      {'line_rank': rank, 'method': method, 'engine_source': ?engine},
    );
  }

  /// A board menu (long-press, the 3-dots) opened.
  static void menuOpened(String target, {required String method}) {
    if (method == 'long_press') count('long_presses');
    Telemetry.log(TelemetryEvents.contextMenuOpened, {
      'target': target,
      'method': method,
    });
  }

  /// An item in a board menu was chosen. [action] is the menu's own key.
  static void menuAction(String target, String action) {
    Telemetry.log(TelemetryEvents.contextMenuActionSelected, {
      'target': target,
      'action': action,
    });
  }

  /// Ids and enums describing [game]. No names.
  static Map<String, Object?> gameProperties(GamesTourModel game) {
    return {
      'game_id': game.gameId,
      if (game.tourId.isNotEmpty) 'event_id': game.tourId,
      if (game.source == GameSource.supabase && game.tourId.isNotEmpty)
        'tour_id': game.tourId,
      if (game.roundId.isNotEmpty) 'round_id': game.roundId,
      'is_live': game.gameStatus == GameStatus.ongoing,
      'game_kind': game.source.name,
    };
  }

  /// `stockfish`, `toby` or `both` for [settings]; also records it as the
  /// reader's engine mode (Clarity tag, user property).
  static String engineMode(EngineSettings settings) {
    final mode = engineModeFor(settings);
    noteEngineMode(mode);
    return mode;
  }

  static String _layout() {
    try {
      return ResponsiveHelper.isTablet ? 'tablet' : 'phone';
    } catch (_) {
      return 'phone';
    }
  }
}
