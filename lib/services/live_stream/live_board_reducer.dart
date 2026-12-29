import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';

/// Decides what one live reading of a game changes.
///
/// Pure: no clock, network or widget. Section 5 of the hub's contract
/// `live-durable-objects-v1.md` describes it, and chessever_frontend_desktop
/// has the same rules; both run the same fixtures
/// (`test/fixtures/live_durable_objects_v1_fixtures.json`).

/// Who says it. The names are the contract's.
enum LiveSource {
  /// The round's WebSocket (`chessever-live`).
  stream('do'),

  /// `/api/live-round`.
  liveRound('liveRound'),

  /// The game's own row, read from the database.
  db('db'),

  /// Supabase Realtime.
  realtime('realtime');

  const LiveSource(this.wire);
  final String wire;

  /// Reads that say what the database held at one moment.
  bool get isSnapshot => this == liveRound || this == db;
}

enum LiveAction { ignore, updateMeta, appendMove, fetchExactPgn }

/// One board as the wire has it. A key that is missing means "unchanged",
/// one that is null means "known to be empty", so the map itself is kept.
@immutable
class WireBoard {
  const WireBoard(this.json);

  final Map<String, dynamic> json;

  String get id => json['id'] as String;
  int get ply => (json['ply'] as num).toInt();
  String? get fen => json['fen'] as String?;
  String? get lastMove => json['lm'] as String?;
  int? get movedAt => (json['mt'] as num?)?.toInt();
  double? get clockWhite => (json['cw'] as num?)?.toDouble();
  double? get clockBlack => (json['cb'] as num?)?.toDouble();
  bool get isCorrection => json['cor'] == true;

  /// Null when the frame does not say.
  String? get status => switch ((json['st'] as String?)?.trim()) {
    final String text when _results.contains(text) => text,
    '½-½' => '1/2-1/2',
    '*' => '*',
    _ => null,
  };

  bool assertsNull(String key) => json.containsKey(key) && json[key] == null;

  /// This board with what [next] says over it. A correction is said once.
  WireBoard merge(WireBoard next) => WireBoard({
    ...json,
    'cor': false,
    // The position of another ply is not this one's.
    if (next.ply != ply) ...{'fen': null, 'lm': null},
    ...next.json,
  });

  WireBoard get withoutCorrection => WireBoard({...json, 'cor': false});
}

/// One reading of one game.
@immutable
class LiveIncoming {
  const LiveIncoming({
    required this.source,
    required this.board,
    required this.at,
    this.epoch,
    this.seq,
    this.full = false,
    this.streamAlive = false,
  });

  final LiveSource source;
  final WireBoard board;

  /// When the source read or sent it, in ms. Two readings with the same time
  /// are one cached answer.
  final int at;
  final String? epoch;
  final int? seq;

  /// Part of a whole snapshot.
  final bool full;

  /// Whether the round's WebSocket delivers at the moment.
  final bool streamAlive;

  LiveIncoming withBoard(WireBoard board) => LiveIncoming(
    source: source,
    board: board,
    at: at,
    epoch: epoch,
    seq: seq,
    full: full,
    streamAlive: streamAlive,
  );
}

typedef PendingTakeback = ({
  LiveSource source,
  int at,
  int ply,
  String status,
  String? position,
});
typedef PendingDbFinish = ({int firstAt, String status, int ply});

/// What is known of a game. [ply], [fen] and [lastMove] come out of [pgn]
/// whenever there is one ([LiveBoardState.fromPgn]); nothing is counted beside
/// it. Cards have no notation and hold the position alone.
@immutable
class LiveBoardState {
  const LiveBoardState({
    this.epoch,
    this.seq,
    this.lastSource,
    this.lastSourceAt,
    this.pgn,
    this.ply = 0,
    this.fen,
    this.lastMove,
    this.lastMoveTime,
    this.clockWhite,
    this.clockBlack,
    this.status = '*',
    this.pendingTakeback,
    this.pendingDbFinish,
    this.hasUserVariation = false,
  });

  /// The state after the last move of [pgn]. Null when it cannot be read.
  static LiveBoardState? fromPgn(
    String pgn, {
    String? status,
    int? lastMoveTime,
    double? clockWhite,
    double? clockBlack,
    bool hasUserVariation = false,
  }) {
    final end = livePgnEnd(pgn);
    if (end == null) return null;
    return LiveBoardState(
      pgn: pgn,
      ply: end.ply,
      fen: end.position.fen,
      lastMove: end.lastMove,
      status: status ?? '*',
      lastMoveTime: lastMoveTime,
      clockWhite: clockWhite,
      clockBlack: clockBlack,
      hasUserVariation: hasUserVariation,
    );
  }

  final String? epoch;
  final int? seq;
  final LiveSource? lastSource;
  final int? lastSourceAt;
  final String? pgn;
  final int ply;
  final String? fen;
  final String? lastMove;
  final int? lastMoveTime;
  final double? clockWhite;
  final double? clockBlack;
  final String status;
  final PendingTakeback? pendingTakeback;
  final PendingDbFinish? pendingDbFinish;
  final bool hasUserVariation;

  bool get isFinished => _results.contains(status);

  /// This position with the place in the readings that [other] had reached.
  LiveBoardState withOrderOf(LiveBoardState? other) => other == null
      ? this
      : _with(
          epoch: other.epoch,
          seq: other.seq,
          lastSource: other.lastSource,
          lastSourceAt: other.lastSourceAt,
          pendingTakeback: () => other.pendingTakeback,
          pendingDbFinish: () => other.pendingDbFinish,
        );

  LiveBoardState _with({
    String? epoch,
    int? seq,
    LiveSource? lastSource,
    int? lastSourceAt,
    String? pgn,
    int? ply,
    String? fen,
    String? lastMove,
    int? Function()? lastMoveTime,
    double? Function()? clockWhite,
    double? Function()? clockBlack,
    String? status,
    PendingTakeback? Function()? pendingTakeback,
    PendingDbFinish? Function()? pendingDbFinish,
  }) => LiveBoardState(
    epoch: epoch ?? this.epoch,
    seq: seq ?? this.seq,
    lastSource: lastSource ?? this.lastSource,
    lastSourceAt: lastSourceAt ?? this.lastSourceAt,
    pgn: pgn ?? this.pgn,
    ply: ply ?? this.ply,
    fen: fen ?? this.fen,
    lastMove: lastMove ?? this.lastMove,
    lastMoveTime: lastMoveTime == null ? this.lastMoveTime : lastMoveTime(),
    clockWhite: clockWhite == null ? this.clockWhite : clockWhite(),
    clockBlack: clockBlack == null ? this.clockBlack : clockBlack(),
    status: status ?? this.status,
    pendingTakeback: pendingTakeback == null
        ? this.pendingTakeback
        : pendingTakeback(),
    pendingDbFinish: pendingDbFinish == null
        ? this.pendingDbFinish
        : pendingDbFinish(),
    hasUserVariation: hasUserVariation,
  );
}

@immutable
class LiveBoardResult {
  const LiveBoardResult(this.action, this.state);

  final LiveAction action;
  final LiveBoardState state;

  /// The shown board stays until the notation is read.
  bool get fetchExactPgn => action == LiveAction.fetchExactPgn;

  bool get preserveUserCursor => state.hasUserVariation;
}

const Set<String> _results = {'1-0', '0-1', '1/2-1/2'};

/// A result in the database outweighs a stream that still says "*" once two
/// reads this far apart agree.
const int kDbFinishAfterMs = 5000;

LiveBoardResult reduceLiveBoard(LiveBoardState state, LiveIncoming incoming) {
  final board = incoming.board;
  final source = incoming.source;
  var next = state;
  var restarted = false;
  if (source == LiveSource.stream) {
    final seq = incoming.seq;
    if (incoming.epoch == state.epoch &&
        seq != null &&
        state.seq != null &&
        seq <= state.seq!) {
      return LiveBoardResult(LiveAction.ignore, state);
    }
    restarted =
        incoming.full && state.epoch != null && incoming.epoch != state.epoch;
    next = next._with(epoch: incoming.epoch, seq: seq);
  }

  LiveBoardResult fetch(LiveBoardState state) => LiveBoardResult(
    LiveAction.fetchExactPgn,
    state._with(pendingTakeback: () => null, pendingDbFinish: () => null),
  );

  if (board.ply > state.ply) {
    final appended = _append(next, incoming);
    if (appended != null) {
      return LiveBoardResult(LiveAction.appendMove, appended);
    }
    return fetch(next);
  }

  if (board.isCorrection) return fetch(next);

  if (board.ply < state.ply) {
    if (source == LiveSource.stream) {
      return restarted ? fetch(next) : LiveBoardResult(LiveAction.ignore, next);
    }
    // Another source that lags is never a move taken back.
    if (source.isSnapshot && source == state.lastSource) {
      return _secondRead(next, incoming, fetch);
    }
    return LiveBoardResult(LiveAction.ignore, next);
  }

  // The same number of moves, but another position: a move was corrected.
  final position = livePositionKey(board.fen);
  final shown = livePositionKey(state.fen);
  if (position != null && shown != null && position != shown) {
    if (source == LiveSource.stream) return fetch(next);
    // Beside a stream the stream decides. Without one the table does, also
    // after a stream that ended; a single Realtime row never does.
    if (source.isSnapshot &&
        !incoming.streamAlive &&
        (source == state.lastSource || state.lastSource == LiveSource.stream)) {
      return _secondRead(next, incoming, fetch);
    }
    return LiveBoardResult(LiveAction.ignore, next);
  }
  return _sameMoves(next, incoming, fetch);
}

/// What a card draws of a reading that needs the notation first: a card has
/// none, and the wire's position is whole.
LiveBoardState adoptLivePosition(LiveBoardState state, LiveIncoming incoming) {
  final board = incoming.board;
  if (livePositionKey(board.fen) == null) return state;
  return LiveBoardState(
    epoch: state.epoch,
    seq: state.seq,
    lastSource: incoming.source,
    lastSourceAt: incoming.at,
    ply: board.ply,
    fen: board.fen,
    lastMove: board.lastMove,
    lastMoveTime: board.movedAt ?? state.lastMoveTime,
    clockWhite: board.clockWhite ?? state.clockWhite,
    clockBlack: board.clockBlack ?? state.clockBlack,
    status: board.status ?? state.status,
  );
}

LiveBoardState? _append(LiveBoardState state, LiveIncoming incoming) {
  final board = incoming.board;
  final uci = board.lastMove?.trim().toLowerCase();
  final wanted = livePositionKey(board.fen);
  if (board.ply != state.ply + 1 || uci == null || wanted == null) return null;
  final pgn = state.pgn;
  final before = pgn != null
      ? livePgnEnd(pgn)?.position
      : _positionOf(state.fen);
  if (before == null) return null;
  final status = board.status ?? state.status;
  String? extended;
  try {
    final move = Move.parse(uci);
    if (move == null || !before.isLegal(move)) return null;
    final (after, san) = before.makeSan(move);
    if (livePositionKey(after.fen) != wanted) return null;
    if (pgn != null) {
      extended = _pgnWithMove(
        pgn,
        before: before,
        san: san,
        clock: before.turn == Side.white ? board.clockWhite : board.clockBlack,
        result: status,
      );
      // The text is what everything else is read from, so it has to say it.
      final end = livePgnEnd(extended);
      if (end?.ply != board.ply ||
          livePositionKey(end?.position.fen) != wanted) {
        return null;
      }
    }
  } catch (_) {
    return null;
  }
  return _withClocks(state, incoming, force: true)._with(
    pgn: extended,
    ply: board.ply,
    fen: board.fen,
    lastMove: board.lastMove,
    status: status,
    lastSource: incoming.source,
    lastSourceAt: incoming.at,
    pendingTakeback: () => null,
    pendingDbFinish: () => null,
  );
}

/// Only what two readings in a row say, each of its own moment, is a move or
/// a result taken back.
LiveBoardResult _secondRead(
  LiveBoardState state,
  LiveIncoming incoming,
  LiveBoardResult Function(LiveBoardState state) accept,
) {
  // Another source's time says nothing about this one's.
  final last = state.lastSource == incoming.source ? state.lastSourceAt : null;
  final before = state.pendingTakeback;
  if ((last != null && incoming.at <= last) ||
      (before != null &&
          before.source == incoming.source &&
          incoming.at <= before.at)) {
    return LiveBoardResult(LiveAction.ignore, state);
  }
  final read = (
    source: incoming.source,
    at: incoming.at,
    ply: incoming.board.ply,
    status: incoming.board.status ?? state.status,
    position: livePositionKey(incoming.board.fen),
  );
  final agrees =
      before != null &&
      before.source == read.source &&
      before.ply == read.ply &&
      before.status == read.status &&
      before.position == read.position;
  return agrees
      ? accept(
          state._with(lastSource: incoming.source, lastSourceAt: incoming.at),
        )
      : LiveBoardResult(
          LiveAction.ignore,
          state._with(pendingTakeback: () => read),
        );
}

LiveBoardResult _sameMoves(
  LiveBoardState state,
  LiveIncoming incoming,
  LiveBoardResult Function(LiveBoardState state) fetch,
) {
  final board = incoming.board;
  final source = incoming.source;
  final said = board.status ?? state.status;
  final besideStream = source.isSnapshot && incoming.streamAlive;
  var next = state;
  var status = state.status;

  if (said != state.status) {
    if (said == '*') {
      // A result stays, whoever forgets it. Only the table can take it back,
      // and not while a stream, which is ahead of it, still has it.
      if (source.isSnapshot && !incoming.streamAlive) {
        return _secondRead(
          next,
          incoming,
          (next) => LiveBoardResult(
            LiveAction.updateMeta,
            _withStatus(next, '*')._with(pendingTakeback: () => null),
          ),
        );
      }
    } else if (besideStream) {
      final first = state.pendingDbFinish;
      if (first == null || first.status != said || first.ply != board.ply) {
        return LiveBoardResult(
          LiveAction.ignore,
          next._with(
            pendingDbFinish: () =>
                (firstAt: incoming.at, status: said, ply: board.ply),
          ),
        );
      }
      if (incoming.at - first.firstAt < kDbFinishAfterMs) {
        return LiveBoardResult(LiveAction.ignore, next);
      }
      status = said;
    } else {
      status = said;
    }
  } else if (source != LiveSource.stream) {
    // Withdrawn, so an earlier read of a result counts for nothing. A clock
    // tick of the stream does not refute the table.
    next = next._with(pendingDbFinish: () => null);
  }

  next = _withClocks(next, incoming, force: !besideStream);
  if (status != state.status) {
    next = _withStatus(next, status)._with(pendingDbFinish: () => null);
  }
  if (next.fen == null && board.fen != null) {
    next = next._with(fen: board.fen, lastMove: board.lastMove);
  }
  final changed =
      next.status != state.status ||
      next.fen != state.fen ||
      next.lastMoveTime != state.lastMoveTime ||
      next.clockWhite != state.clockWhite ||
      next.clockBlack != state.clockBlack;
  // Reads beside a running stream confirm nothing about the stream's own
  // position, so the game stays the stream's.
  if (!besideStream || status != state.status) {
    next = next._with(
      lastSource: source,
      lastSourceAt: incoming.at,
      pendingTakeback: () => null,
    );
  }
  return LiveBoardResult(
    changed ? LiveAction.updateMeta : LiveAction.ignore,
    next,
  );
}

LiveBoardState _withStatus(LiveBoardState state, String status) {
  final pgn = state.pgn;
  return state._with(
    status: status,
    pgn: pgn == null ? null : _pgnWithResult(pgn, status),
  );
}

/// What is missing stays, and so does what is null: only a whole database row
/// can say that there is no clock. Without [force] only a later move's clocks
/// replace known ones.
LiveBoardState _withClocks(
  LiveBoardState state,
  LiveIncoming incoming, {
  required bool force,
}) {
  final board = incoming.board;
  final movedAt = board.movedAt;
  final known = state.lastMoveTime;
  if (movedAt != null && known != null && movedAt < known) return state;
  final later = movedAt != null && (known == null || movedAt > known);
  final wholeRow = incoming.source == LiveSource.db && incoming.full;

  T? pick<T>(String key, T? said, T? held) {
    if (said != null) return force || later || held == null ? said : held;
    return wholeRow && board.assertsNull(key) ? null : held;
  }

  return state._with(
    lastMoveTime: () => pick('mt', movedAt, known),
    clockWhite: () => pick('cw', board.clockWhite, state.clockWhite),
    clockBlack: () => pick('cb', board.clockBlack, state.clockBlack),
  );
}

/// Pieces and side to move. Sources write castling rights and en passant
/// squares differently.
String? livePositionKey(String? fen) {
  final parts = fen?.trim().split(RegExp(r'\s+'));
  if (parts == null || parts.length < 2) return null;
  return '${parts[0]} ${parts[1]}';
}

Position? _positionOf(String? fen) {
  if (fen == null) return null;
  try {
    return Chess.fromSetup(Setup.parseFen(fen.trim()));
  } catch (_) {
    return null;
  }
}

typedef LivePgnEnd = ({int ply, Position position, String? lastMove});

/// A few boards are open at once, each asking about its own text again and
/// again.
final Map<String, LivePgnEnd> _ends = {};

/// Where the main line of [pgn] ends, counted from its own starting position.
LivePgnEnd? livePgnEnd(String pgn) {
  final known = _ends.remove(pgn);
  if (known != null) return _ends[pgn] = known;
  try {
    final game = PgnGame.parsePgn(pgn);
    var position = PgnGame.startingPosition(game.headers);
    var ply =
        (position.fullmoves - 1) * 2 + (position.turn == Side.white ? 0 : 1);
    Move? last;
    for (final node in game.moves.mainline()) {
      final move = position.parseSan(node.san);
      if (move == null) break;
      position = position.play(move);
      last = move;
      ply++;
    }
    if (_ends.length >= 12) _ends.remove(_ends.keys.first);
    return _ends[pgn] = (ply: ply, position: position, lastMove: last?.uci);
  } catch (_) {
    return null;
  }
}

final RegExp _resultToken = RegExp(r'(^|\s)(\*|1-0|0-1|1/2-1/2|½-½)\s*$');
final RegExp _resultTag = RegExp(r'\[Result\s+"[^"]*"\]');

String _pgnWithMove(
  String pgn, {
  required Position before,
  required String san,
  required double? clock,
  required String result,
}) {
  final text = pgn.trimRight().replaceFirst(_resultToken, '').trimRight();
  final number =
      '${before.fullmoves}${before.turn == Side.white ? '.' : '...'}';
  final gap = text.isEmpty ? '' : (text.endsWith(']') ? '\n\n' : ' ');
  final time = clock == null ? '' : ' {[%clk ${_clockText(clock)}]}';
  return _withResultTag('$text$gap$number $san$time $result', result);
}

String _pgnWithResult(String pgn, String result) {
  final text = pgn.trimRight().replaceFirst(_resultToken, '').trimRight();
  final gap = text.isEmpty ? '' : (text.endsWith(']') ? '\n\n' : ' ');
  return _withResultTag('$text$gap$result', result);
}

String _withResultTag(String pgn, String result) =>
    pgn.replaceFirst(_resultTag, '[Result "$result"]');

String _clockText(double seconds) {
  final whole = seconds < 0 ? 0 : seconds.round();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${whole ~/ 3600}:${two(whole ~/ 60 % 60)}:${two(whole % 60)}';
}
