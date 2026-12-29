import 'dart:async';
import 'dart:math';

import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart'
    show plyFromFen;
import 'package:chessever2/services/live_stream/live_board_reducer.dart';

/// Applies a row to the board. [takenBack] allows it to end earlier than what
/// is shown.
typedef ApplyLiveRow =
    void Function(
      Map<String, dynamic> row, {
      required String source,
      required bool takenBack,
    });

/// Brings the round's stream and `/api/live-round` to one open board.
///
/// The next move is played at once, from the frame alone. Anything else (a
/// gap, a correction, a move taken back) reads the game's exact row, once for
/// however many frames ask for it, while the board stays as it is. Supabase
/// Realtime goes through [admit], so that a late row takes nothing back.
///
/// What the board shows is asked for every time ([_shown]), never counted
/// here.
class LiveBoardFeed {
  LiveBoardFeed({
    required this._shown,
    required this._apply,
    required this._readRow,
    required this._isStreamed,
    Random? random,
  }) : _random = random ?? Random();

  /// The broadcast's own game on the board; null while its moves load.
  final LiveBoardState? Function() _shown;
  final ApplyLiveRow _apply;
  final Future<LiveGameUpdate?> Function() _readRow;

  /// Whether the round's stream delivers at the moment.
  final bool Function() _isStreamed;
  final Random _random;

  /// The stream speaks before the database is written, so the first reads can
  /// come too early.
  static const List<Duration> _waits = [
    Duration(milliseconds: 100),
    Duration(milliseconds: 700),
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
  ];
  static const Duration _readLimit = Duration(seconds: 8);

  LiveBoardState? _order;

  /// What came before the moves had loaded, by source.
  final Map<LiveSource, LiveIncoming> _waiting = {};

  /// Positions that were taken back. A slower source can still bring them.
  final Set<String> _withdrawn = {};

  /// All the stream has said of the game so far.
  LiveIncoming? _latest;

  LiveIncoming? _wanted;
  Timer? _timer;
  int _attempt = 0;
  bool _reading = false;
  bool _takingExact = false;
  bool _disposed = false;

  /// Answers whether the board changes.
  bool take(LiveIncoming incoming) {
    if (_disposed) return false;
    if (incoming.source == LiveSource.stream) {
      final latest = _latest;
      _latest = latest == null
          ? incoming
          : incoming.withBoard(latest.board.merge(incoming.board));
    }
    final shown = _shown();
    if (shown == null) {
      final earlier = _waiting[incoming.source];
      _waiting[incoming.source] = earlier == null
          ? incoming
          : incoming.withBoard(earlier.board.merge(incoming.board));
      return false;
    }
    final position = livePositionKey(incoming.board.fen);
    if (incoming.source != LiveSource.stream &&
        incoming.streamAlive &&
        _withdrawn.contains(position)) {
      return false;
    }
    final before = shown.withOrderOf(_order);
    final result = reduceLiveBoard(before, incoming);
    _order = result.state;
    switch (result.action) {
      case LiveAction.ignore:
        return false;
      case LiveAction.updateMeta:
        if (!_changesBoard(before, result.state)) return false;
        _applyState(result.state, incoming.source);
        return true;
      case LiveAction.appendMove:
        _withdrawn.remove(position);
        _stopReading();
        _applyState(result.state, incoming.source);
        return true;
      case LiveAction.fetchExactPgn:
        _want(incoming);
        return false;
    }
  }

  /// The board has read its moves, the first ones or an exact row's.
  void loaded() {
    if (_disposed || _shown() == null) return;
    final waiting = _waiting.values.toList();
    _waiting.clear();
    waiting.forEach(take);
    // [_read] goes on by itself.
    if (!_takingExact) _catchUp();
  }

  /// Plays on to what the stream had said while the board was still reading,
  /// or reads again when that is further off.
  void _catchUp() {
    final latest = _latest;
    final shown = _shown();
    if (_disposed ||
        latest == null ||
        shown == null ||
        latest.board.ply <= shown.ply ||
        _withdrawn.contains(livePositionKey(latest.board.fen))) {
      return;
    }
    // Its number was counted when it came, so it goes by its position alone.
    final result = reduceLiveBoard(
      shown,
      latest.withBoard(latest.board.withoutCorrection),
    );
    if (result.action == LiveAction.appendMove) {
      _order = result.state;
      _stopReading();
      _applyState(result.state, latest.source);
    } else if (_wanted == null) {
      _want(latest);
    }
  }

  /// A Realtime row as far as it still says something, or null. Until another
  /// source has spoken it passes as it is. Beside a running stream a row that
  /// is not later brings the notation and the result, but no other position
  /// and no clocks.
  Map<String, dynamic>? admit(Map<String, dynamic> row) {
    final shown = _order == null ? null : _shown();
    if (shown == null) return row;
    final pgn = row['pgn'] as String?;
    final end = pgn == null ? null : livePgnEnd(pgn);
    var ply = end?.ply;
    var position = livePositionKey(end?.position.fen);
    final fen = row['fen'] as String?;
    final fenPly = plyFromFen(fen);
    final isPgnBehind = fenPly != null && (ply == null || fenPly > ply);
    if (isPgnBehind) {
      ply = fenPly;
      position = livePositionKey(fen);
    }
    if (ply == null) return row;
    if (ply < shown.ply || _withdrawn.contains(position)) return null;
    if (ply > shown.ply) return row;
    final movedAt = _ms(row['last_move_time'] as String?);
    final known = shown.lastMoveTime;
    final isStreamed = _isStreamed();
    var isOlder = known != null && movedAt != null && movedAt < known;
    if (position != livePositionKey(shown.fen)) {
      return isStreamed || isOlder ? null : row;
    }
    if (isStreamed) {
      isOlder = movedAt == null || (known != null && movedAt <= known);
    }
    return {
      ...row,
      if (isPgnBehind) 'pgn': null,
      if (shown.isFinished && row['status'] == '*') 'status': shown.status,
      if (isOlder) ...{
        if (known != null) 'last_move_time': null,
        if (shown.clockWhite != null) 'last_clock_white': null,
        if (shown.clockBlack != null) 'last_clock_black': null,
      },
    };
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _waiting.clear();
  }

  void _applyState(
    LiveBoardState state,
    LiveSource source, {
    bool takenBack = false,
  }) {
    final pgn = state.pgn;
    _apply(
      {
        'pgn': pgn,
        // The board compares castling rights and en passant too.
        'fen':
            (pgn == null ? null : livePgnEnd(pgn))?.position.fen ?? state.fen,
        'last_move': state.lastMove,
        'last_move_time': liveTimeText(state.lastMoveTime),
        'last_clock_white': state.clockWhite,
        'last_clock_black': state.clockBlack,
        'status': state.status,
      },
      source: source.wire,
      takenBack: takenBack,
    );
  }

  /// The board keeps whole seconds.
  static bool _changesBoard(LiveBoardState a, LiveBoardState b) =>
      a.status != b.status ||
      a.pgn != b.pgn ||
      a.lastMoveTime != b.lastMoveTime ||
      a.clockWhite?.round() != b.clockWhite?.round() ||
      a.clockBlack?.round() != b.clockBlack?.round();

  void _want(LiveIncoming incoming) {
    _wanted = incoming;
    if (_reading) return;
    if (_timer == null) {
      _attempt = 0;
    } else if (_attempt > 1) {
      _attempt = 1;
    } else {
      return;
    }
    _plan();
  }

  void _stopReading() {
    _wanted = null;
    _timer?.cancel();
    _timer = null;
  }

  void _plan() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || _wanted == null || _attempt >= _waits.length) {
      _wanted = null;
      return;
    }
    // Everybody at this board asks for the same row.
    final wait =
        _waits[_attempt++] + Duration(milliseconds: _random.nextInt(300));
    _timer = Timer(wait, () => unawaited(_read()));
  }

  Future<void> _read() async {
    _timer = null;
    _reading = true;
    LiveGameUpdate? row;
    try {
      row = await _readRow().timeout(_readLimit);
    } catch (_) {
      // The next one tries again.
    }
    _reading = false;
    final wanted = _wanted;
    if (_disposed || wanted == null) return;
    _takingExact = true;
    try {
      if (row != null && _takeExact(row, wanted)) _stopReading();
    } finally {
      _takingExact = false;
    }
    _catchUp();
    if (_wanted != null && _timer == null) _plan();
  }

  /// Whether [row] is, or is past, what [wanted] announced.
  bool _takeExact(LiveGameUpdate row, LiveIncoming wanted) {
    final shown = _shown();
    final pgn = row.pgn;
    final end = pgn == null ? null : livePgnEnd(pgn);
    if (shown == null || end == null) return false;
    final board = wanted.board;
    final position = livePositionKey(end.position.fen)!;
    final was = livePositionKey(shown.fen);
    final wantedPosition = livePositionKey(board.fen);
    final isReached =
        end.ply == board.ply &&
        (wantedPosition == null || wantedPosition == position);
    final goesBack = board.isCorrection || board.ply <= shown.ply;

    if (goesBack) {
      final isPast = end.ply > board.ply && position != was;
      if (!isReached && !isPast) return false;
      final said = board.status;
      final isStatusOld =
          isReached &&
          said != null &&
          LiveBoardState(status: said).isFinished !=
              const {'1-0', '0-1', '1/2-1/2', '½-½'}.contains(row.status);
      if (isStatusOld && _attempt < _waits.length) return false;
    } else if (end.ply <= shown.ply) {
      return false;
    }

    final takesBack = end.ply <= shown.ply && position != was;
    if (takesBack && was != null) _withdrawn.add(was);
    _withdrawn.remove(position);
    _apply(
      {
        ...row.toLegacyMap(),
        'fen': end.position.fen,
        'last_move': end.lastMove ?? row.lastMove,
        if (isReached) ...{
          'last_move_time': ?liveTimeText(board.movedAt),
          'last_clock_white': ?board.clockWhite,
          'last_clock_black': ?board.clockBlack,
          'status': ?board.status,
        },
      },
      source: 'exact',
      takenBack: takesBack,
    );
    if (isReached || goesBack || end.ply >= board.ply) return true;

    // The database was a move short, and that move is the one announced.
    final now = _shown();
    if (now == null) return false;
    final result = reduceLiveBoard(
      now,
      wanted.withBoard(board.withoutCorrection),
    );
    if (result.action != LiveAction.appendMove) return false;
    _order = result.state;
    _applyState(result.state, wanted.source);
    return true;
  }

  static int? _ms(String? text) =>
      text == null ? null : DateTime.tryParse(text)?.millisecondsSinceEpoch;
}
