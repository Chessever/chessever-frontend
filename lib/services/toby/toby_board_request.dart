/// What Toby reads for a board, and how a Toby reading becomes the board's
/// usual engine output (evaluation bar, engine lines, arrows).
///
/// Shared by every board feature that asks Toby about the position on
/// screen, so they build the same [TobyRequest] and therefore share one
/// reading loop and one cache entry per position ([tobyReadingCache]).
library;

import 'package:flutter/foundation.dart' show immutable;
import 'dart:math' as math;

import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/gamebase/utils/explorer_move_line.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart'
    show GameSource, GamesTourModel, PlayerCard;
import 'package:chessever2/services/toby/toby_game_inputs_switch.dart';
import 'package:chessever2/services/toby/toby_prediction.dart';
import 'package:chessever2/utils/pgn_clock_utils.dart';
import 'package:chessever2/utils/pgn_date.dart';
import 'package:dartchess/dartchess.dart';

final RegExp _uciPattern = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');

/// The request Toby reads for the position [state] shows, or null when Toby
/// cannot read it: threats mode (a null-move position, not a game state), a
/// variant with other rules, a freestyle game in which somebody can still
/// castle ([tobyReadableLine]), or a move line that does not replay to the
/// board.
///
/// [targetFen] is the position to read; it defaults to the board's current
/// position (the analysis position in analysis mode).
///
/// The request carries the raw game facts and Gamebase derives Toby's inputs
/// from them: the players' ratings (the game's, else the PGN `WhiteElo` /
/// `BlackElo`), the PGN `TimeControl`, the event's speed label, and the PGN
/// `Site` and `Event` tags.
///
/// [gameInputs] adds the players' FIDE ids, the game's day, whose ratings the
/// numbers are and the clock running at the live position; it follows [tobyGameInputsEnabled].
TobyRequest? buildTobyRequestFromBoardState(
  ChessBoardStateNew state, {
  String? targetFen,
  bool? gameInputs,
}) {
  final withGameInputs = gameInputs ?? tobyGameInputsEnabled();
  // The board asks for this from several widgets on every rebuild, and each
  // engine update rebuilds them; building it replays the whole line with
  // legality checks. The answer only depends on the inputs in the key.
  final key = _TobyRequestKey(state, targetFen, withGameInputs);
  if (_requestMemo.containsKey(key)) {
    final cached = _requestMemo.remove(key);
    _requestMemo[key] = cached;
    return cached;
  }
  final request = _buildTobyRequest(
    state,
    targetFen: targetFen,
    gameInputs: withGameInputs,
  );
  _requestMemo[key] = request;
  if (_requestMemo.length > _requestMemoSize) {
    _requestMemo.remove(_requestMemo.keys.first);
  }
  return request;
}

/// A few boards (the page in view and its neighbours) at a time.
const _requestMemoSize = 8;
final _requestMemo = <_TobyRequestKey, TobyRequest?>{};

/// What [buildTobyRequestFromBoardState] reads. Games and move lists by
/// identity (the board replaces them when they change), the position, move
/// pointer and move index by value.
@immutable
class _TobyRequestKey {
  _TobyRequestKey(ChessBoardStateNew state, this.targetFen, this.gameInputs)
    : threats = state.isThreatsMode,
      analysisMode = state.isAnalysisMode,
      analysisVariation = state.analysisState.isInAnalysisVariation,
      game = state.game,
      analysisGame = state.analysisState.game,
      allMoves = state.allMoves,
      moveTimes = state.moveTimes,
      startingPosition = state.startingPosition,
      analysisStartingPosition = state.analysisState.startingPosition,
      currentMoveIndex = state.currentMoveIndex,
      analysisFen = state.analysisState.position.fen,
      boardFen = state.position?.fen,
      pointer = state.analysisState.movePointer.join(',');

  final String? targetFen, analysisFen, boardFen;
  final bool gameInputs, threats, analysisMode, analysisVariation;
  final Object? game, analysisGame, allMoves, moveTimes;
  final Object? startingPosition, analysisStartingPosition;
  final int currentMoveIndex;
  final String pointer;

  @override
  bool operator ==(Object other) =>
      other is _TobyRequestKey &&
      other.targetFen == targetFen &&
      other.gameInputs == gameInputs &&
      other.analysisFen == analysisFen &&
      other.boardFen == boardFen &&
      other.threats == threats &&
      other.analysisMode == analysisMode &&
      other.analysisVariation == analysisVariation &&
      other.currentMoveIndex == currentMoveIndex &&
      other.pointer == pointer &&
      identical(other.game, game) &&
      identical(other.analysisGame, analysisGame) &&
      identical(other.allMoves, allMoves) &&
      identical(other.moveTimes, moveTimes) &&
      identical(other.startingPosition, startingPosition) &&
      identical(other.analysisStartingPosition, analysisStartingPosition);

  @override
  int get hashCode => Object.hash(
    targetFen,
    gameInputs,
    analysisFen,
    boardFen,
    threats,
    analysisMode,
    analysisVariation,
    currentMoveIndex,
    pointer,
    identityHashCode(game),
    identityHashCode(analysisGame),
    identityHashCode(allMoves),
    identityHashCode(moveTimes),
  );
}

TobyRequest? _buildTobyRequest(
  ChessBoardStateNew state, {
  required String? targetFen,
  required bool gameInputs,
}) {
  if (state.isThreatsMode) return null;
  final analysis = state.analysisState;
  final headers = analysis.game?.metadata ?? const <String, dynamic>{};
  String? header(String key) {
    final value = headers[key];
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  if (!tobyReadsVariant(header('Variant'))) return null;

  final boardFen =
      targetFen ??
      (state.isAnalysisMode ? analysis.position.fen : state.position?.fen);
  if (boardFen == null) return null;

  final line = _lineToPosition(
    state,
    boardFen,
    startIsKnown: !tobyIsFreestyle(header('Variant')) || header('FEN') != null,
  );
  if (line == null) return null;
  final clocks = _clocksAtPosition(
    state,
    boardFen,
    line.ply,
    onAnalysisBoard: gameInputs,
  );
  final players = gameInputs
      ? _playersOnRecord(state.game, header('Date'))
      : null;
  final ratings = (
    white: _rating(state.game.whitePlayer.rating, header('WhiteElo')),
    black: _rating(state.game.blackPlayer.rating, header('BlackElo')),
  );
  final known = gameInputs ? _ratingsOnline(state.game, header, ratings) : null;

  return TobyRequest(
    startFen: line.startFen,
    moves: line.moves,
    whiteRating: known?.white?.rating ?? ratings.white,
    blackRating: known?.black?.rating ?? ratings.black,
    timeControl: header('TimeControl'),
    category: state.game.timeControl,
    site: header('Site'),
    event: header('Event'),
    whiteFideId: players?.white,
    blackFideId: players?.black,
    gameDate: players?.date,
    whiteRatingKind: known?.white?.kind,
    blackRatingKind: known?.black?.kind,
    clocks: clocks?.snapshot,
    liveClock: clocks?.live,
  );
}

/// Who plays [game] and on which day, for a broadcast game only: nobody can
/// retype its players, and its ids come from the event itself. Null without an
/// id or a whole date, which keeps the game on screen (and later ones) out of
/// the player's past games.
///
/// [pgnDate] goes first: [GamesTourModel.gameDay] is the UTC day of the last
/// move, which can be the day after the one the game is filed under.
({int? white, int? black, String date})? _playersOnRecord(
  GamesTourModel game,
  String? pgnDate,
) {
  if (game.source != GameSource.supabase) return null;
  // A consultation pair is nobody's past games, whatever id its PGN names.
  int? id(PlayerCard player) {
    final fideId = player.fideId;
    return player.pair != null || fideId == null || fideId <= 0 ? null : fideId;
  }

  final white = id(game.whitePlayer);
  final black = id(game.blackPlayer);
  final day = parsePgnDate(pgnDate) ?? game.gameDay;
  if (day == null || (white == null && black == null)) return null;
  return (
    white: white,
    black: black,
    date: day.toIso8601String().substring(0, 10),
  );
}

typedef _KnownRating = ({int rating, TobyRatingKind kind});

final RegExp _chessComGame = RegExp(
  r'^https?://(?:www\.)?chess\.com/game/(?:live|daily)/\d+',
);
final RegExp _lichessGame = RegExp(
  r'^https?://lichess\.org/(?!analysis\b|training\b|practice\b)'
  r'(?:\w{8}|\w{12})(?:[/#?]|$)',
);

/// The ratings of a game played online whose source says whose they are:
///
/// - a broadcast game: FIDE's, as our cloud holds them. Not the PGN's, which
///   in some chess.com rows is another number.
/// - a game with the tags chess.com or Lichess gives a player's own game: the
///   site's.
///
/// Null for every other game and side. A broadcast saved as a PGN names the
/// same sites, and an archive may have filled in either rating.
({_KnownRating? white, _KnownRating? black})? _ratingsOnline(
  GamesTourModel game,
  String? Function(String) header,
  ({int? white, int? black}) ratings,
) {
  _KnownRating? known(int? rating, TobyRatingKind kind) =>
      rating == null ? null : (rating: rating, kind: kind);
  final site = header('Site');
  switch (game.source) {
    case GameSource.supabase:
      if (!tobyIsPlayedOnline(site: site, event: header('Event'))) return null;
      return (
        white: known(
          tobyRating(game.whitePlayer.cloudRating),
          TobyRatingKind.fide,
        ),
        black: known(
          tobyRating(game.blackPlayer.cloudRating),
          TobyRatingKind.fide,
        ),
      );
    case GameSource.savedAnalysis ||
        GameSource.boardEditor ||
        GameSource.localAnalysis:
      if (header('BroadcastURL') != null ||
          header('BroadcastName') != null ||
          header('SourceGameUrl') != null) {
        return null;
      }
      final kind =
          site == 'Chess.com' && _chessComGame.hasMatch(header('Link') ?? '')
          ? TobyRatingKind.chessCom
          : _lichessGame.hasMatch(site ?? '')
          ? TobyRatingKind.lichess
          : null;
      return kind == null
          ? null
          : (
              white: known(ratings.white, kind),
              black: known(ratings.black, kind),
            );
    case GameSource.gamebase || GameSource.twic || GameSource.openingExplorer:
      return null;
  }
}

/// [onAnalysisBoard] also reads the relay's clocks on a board in analysis
/// mode, which every board on screen is. Without it the live position sends
/// the clocks of the PGN alone, and they do not run down.
({TobyClockSnapshot snapshot, TobyLiveClock? live})? _clocksAtPosition(
  ChessBoardStateNew state,
  String fen,
  int ply, {
  required bool onAnalysisBoard,
}) {
  if (ply == 0) return null;
  final analysis = state.analysisState;
  if (state.isAnalysisMode &&
      (analysis.isInAnalysisVariation || analysis.movePointer.length > 1)) {
    return null;
  }

  final mainline = analysis.game?.mainline;
  final matchesPublishedMove =
      mainline != null &&
      ply <= mainline.length &&
      _samePosition(mainline[ply - 1].fen, fen);
  final matchesBoardMove =
      !state.isAnalysisMode &&
      ply <= state.allMoves.length &&
      state.currentMoveIndex == ply - 1 &&
      _samePosition(state.position?.fen ?? '', fen);
  if (!matchesPublishedMove && !matchesBoardMove) return null;

  // The most recent move by each side gives the clocks at this position.
  // An absent sample stays unknown, even when the display can fill it in.
  int? recorded(int index) {
    if (index < 0) return null;
    final display = index < state.moveTimes.length
        ? parsePgnClockToSeconds(state.moveTimes[index])
        : null;
    return display ??
        (matchesPublishedMove
            ? parsePgnClockToSeconds(mainline[index].clockTime)
            : null);
  }

  final whiteMovedLast = _fenKey(fen).split(' ')[1] == 'b';
  final last = recorded(ply - 1);
  final previous = recorded(ply - 2);
  var white = whiteMovedLast ? last : previous;
  var black = whiteMovedLast ? previous : last;
  final game = state.game;
  final liveFen = game.fen;
  final live =
      (onAnalysisBoard || !state.isAnalysisMode) &&
      ply == state.allMoves.length &&
      !game.gameStatus.isFinished &&
      liveFen != null &&
      _samePosition(liveFen, fen);
  if (live) {
    white = _preferLiveClock(game.whiteClockSeconds, white);
    black = _preferLiveClock(game.blackClockSeconds, black);
  }
  if (white == null ||
      black == null ||
      white < 0 ||
      black < 0 ||
      white > 86400 ||
      black > 86400) {
    return null;
  }
  // Broadcast summaries can fall back to a round or game date. It cannot
  // anchor the countdown for the position that is on screen.
  final moveTime = game.lastMoveTime;
  final at =
      live &&
          game.source == GameSource.supabase &&
          moveTime != game.gameDay &&
          moveTime != game.dateStart
      ? moveTime?.millisecondsSinceEpoch
      : null;
  return (
    snapshot: (whiteMs: white * 1000, blackMs: black * 1000),
    live: at == null ? null : (at: at, whiteToMove: !whiteMovedLast),
  );
}

// Keep the corrected PGN clock when the live relay missed a period bonus.
int? _preferLiveClock(int? snapshot, int? recorded) =>
    snapshot == null || (recorded != null && recorded > snapshot + 60)
    ? recorded
    : snapshot;

int? _rating(int? gameRating, String? pgnElo) =>
    tobyRating(gameRating) ?? tobyRating(int.tryParse(pgnElo ?? ''));

/// The start position and UCI moves that reach [boardFen]: the analysis
/// line first (variations included), then the played mainline up to the
/// current move. Null when neither replays to the board, or while castling
/// keeps Toby out ([tobyReadableLine], which also moves the start of a
/// freestyle game forward). `ply` counts from the game's own start.
({String? startFen, List<String> moves, int ply})? _lineToPosition(
  ChessBoardStateNew state,
  String boardFen, {
  required bool startIsKnown,
}) {
  final analysis = state.analysisState;
  final candidates = <({String startFen, List<String> moves})>[];

  final analysisStart =
      resolveExplorerStartingFen(analysis) ?? Chess.initial.fen;
  candidates.add((
    startFen: analysisStart,
    moves: resolveExplorerMoveLine(analysis),
  ));

  final mainlineStart =
      state.startingPosition?.fen ??
      analysis.startingPosition?.fen ??
      analysisStart;
  final playedCount = math.min(
    state.currentMoveIndex + 1,
    state.allMoves.length,
  );
  if (playedCount >= 0) {
    candidates.add((
      startFen: mainlineStart,
      moves: [
        for (final move in state.allMoves.take(playedCount))
          move.uci.trim().toLowerCase(),
      ],
    ));
  }

  for (final candidate in candidates) {
    // Before the moves are respelled: `d1g1` is no castling to anyone.
    final line = tobyReadableLine(
      startFen: candidate.startFen,
      moves: candidate.moves,
      startIsKnown: startIsKnown,
    );
    if (line == null) continue;
    final moves = replayTobyLine(
      line.startFen ?? kInitialFEN,
      line.moves,
      boardFen,
    );
    if (moves == null) continue;
    return (startFen: line.startFen, moves: moves, ply: candidate.moves.length);
  }
  return null;
}

/// [moves] in Toby's form (castling as king to the g or c file) when they
/// replay from [startFen] to the position of [targetFen] (placement, side,
/// castling rights and en passant); otherwise null.
List<String>? replayTobyLine(
  String startFen,
  List<String> moves,
  String targetFen,
) {
  try {
    var position = Position.setupPosition(Rule.chess, Setup.parseFen(startFen));
    final out = <String>[];
    for (final raw in moves) {
      final uci = raw.trim().toLowerCase();
      if (!_uciPattern.hasMatch(uci)) return null;
      final parsed = Move.parse(uci);
      if (parsed == null) return null;
      final move = parsed is NormalMove
          ? position.normalizeMove(parsed)
          : parsed;
      if (!position.isLegal(move)) return null;
      out.add(tobyStyleUci(position, move));
      position = position.play(move);
    }
    return _samePosition(position.fen, targetFen) ? out : null;
  } catch (_) {
    return null;
  }
}

/// [move] in the UCI form Toby speaks: castling as the king's two-square
/// step (`e1g1`), not dartchess's king-takes-rook form (`e1h1`).
String tobyStyleUci(Position position, Move move) {
  final uci = move.uci;
  if (move is! NormalMove) return uci;
  final piece = position.board.pieceAt(move.from);
  final target = position.board.pieceAt(move.to);
  if (piece == null ||
      piece.role != Role.king ||
      target == null ||
      target.role != Role.rook ||
      target.color != piece.color) {
    return uci;
  }
  final from = uci.substring(0, 2);
  final kingside = uci.codeUnitAt(2) > uci.codeUnitAt(0);
  return '$from${kingside ? 'g' : 'c'}${from[1]}';
}

bool _samePosition(String left, String right) =>
    _fenKey(left) == _fenKey(right);

String _fenKey(String fen) =>
    fen.trim().split(RegExp(r'\s+')).take(4).join(' ');

/// The pseudo evaluation, in pawns from White's side, whose evaluation-bar
/// fill equals White's expected score in [wdl] (win plus half the draws).
/// The bar maps pawns to its fill with a logistic of scale 3, so this is its
/// inverse. Held inside +-9.9 so the bar never takes it for a mate.
double tobyPseudoEvaluation(TobyWdl wdl) {
  const limit = 9.9;
  final expected = (wdl.white + wdl.draw / 2).clamp(0.0, 1.0);
  if (expected <= 0) return -limit;
  if (expected >= 1) return limit;
  final pawns = 3.0 * math.log(expected / (1 - expected));
  return pawns.clamp(-limit, limit).toDouble();
}

/// The chance a move is played as the engine line's badge shows it: a whole
/// percentage ("34%"), "<1%" for a positive chance that rounds to nothing.
String tobyEngineLineChance(double probability) {
  final percent = (probability.clamp(0.0, 1.0) * 100).round();
  if (percent == 0 && probability > 0) return '<1%';
  return '$percent%';
}

/// One engine line from a Toby candidate: the move, its pseudo evaluation in
/// centipawns from White's side (its own outcome in the final reading, the
/// position's in the network stage), and its badge text.
typedef TobyEngineLine = ({String uci, int whiteCp, String label});

/// The engine lines a [reading] fills, most likely first, at most [count].
List<TobyEngineLine> tobyEngineLines(TobyReading reading, int count) {
  final lines = <TobyEngineLine>[];
  for (final candidate in reading.candidates.take(math.max(0, count))) {
    final wdl = candidate.wdl ?? reading.positionWdl;
    final pawns = wdl == null ? 0.0 : tobyPseudoEvaluation(wdl);
    lines.add((
      uci: candidate.uci,
      whiteCp: (pawns * 100).round(),
      label: tobyEngineLineChance(candidate.probability),
    ));
  }
  return lines;
}
