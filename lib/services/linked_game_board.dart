import 'dart:async';

import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game_navigator.dart'
    show ChessMovePointer;
import 'package:chessever2/screens/chessboard/provider/board_eval_restart_policy.dart'
    show boardEvalNormalizeFen;
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/initial_fen_mainline.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:dartchess/dartchess.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How long a retained board may take to load its moves and still be sought.
const _retainedBoardLoadTimeout = Duration(seconds: 15);

/// The board family is keyed by game ID. A second link can reuse the
/// outgoing route's notifier, which only reads its initial position once.
/// Seek its existing mainline without resetting the board or its analysis.
/// Newly created boards receive the same target in their constructor.
///
/// A retained board still loading its moves is sought once they land, without
/// holding up the caller's navigation; [superseded] (a newer destination)
/// calls that off.
Future<void> seekRetainedLinkedGame(
  ProviderContainer container,
  ChessBoardProviderParams target, {
  bool Function()? superseded,
}) async {
  final provider = chessBoardScreenProviderNew(target);
  if (!container.exists(provider)) return;
  if (_movesReady(container.read(provider).valueOrNull)) {
    await _seek(container, target);
    return;
  }
  unawaited(_seekOnceLoaded(container, target, superseded));
}

bool _movesReady(ChessBoardStateNew? state) =>
    state != null && !state.isLoadingMoves && state.analysisState.game != null;

Future<void> _seekOnceLoaded(
  ProviderContainer container,
  ChessBoardProviderParams target,
  bool Function()? superseded,
) async {
  final loaded = Completer<bool>();
  void finish(bool ready) {
    if (!loaded.isCompleted) loaded.complete(ready);
  }

  final timer = Timer(_retainedBoardLoadTimeout, () => finish(false));
  final watch = container.listen(chessBoardScreenProviderNew(target), (
    _,
    next,
  ) {
    if (_movesReady(next.valueOrNull)) finish(true);
  });
  try {
    if (!await loaded.future || (superseded?.call() ?? false)) return;
    await _seek(container, target);
  } finally {
    timer.cancel();
    watch.close();
  }
}

Future<void> _seek(
  ProviderContainer container,
  ChessBoardProviderParams target,
) async {
  final provider = chessBoardScreenProviderNew(target);
  final notifier = container.read(provider.notifier);
  // Read before the preview closes: closing it restores the game as it was
  // when the preview opened, without the live moves since.
  final live = container.read(provider).valueOrNull?.analysisState.game;
  if (live == null) return;
  // An engine line being previewed stands over the game's own moves: leave
  // it, or the link's move would not show.
  notifier.clearPvPreview();
  // The whole game: the board's own move list ends at the move on screen, so
  // a link to a later move would find nothing there.
  var moves = _mainlineOf(live);
  // The link just read the game: a board the phone slept on may be behind.
  final pgn = target.game.pgn;
  final played = pgn == null || pgn.isEmpty
      ? null
      : ChessGame.fromPgn(target.game.gameId, pgn);
  if (played != null) {
    if (_mainlineOf(played).length > moves.length) {
      notifier.applyNavigationGameSnapshot(target.game);
      final updated = container.read(provider).valueOrNull?.analysisState.game;
      if (updated != null) moves = _mainlineOf(updated);
    }
  }
  final analysis = container.read(provider).valueOrNull?.analysisState;
  if (analysis == null) return;
  final start = analysis.startingPosition;
  final fen = target.initialFen;
  final index = fen != null && start != null
      ? initialFenMoveIndexForMainline(
          startingPosition: start,
          moves: moves,
          candidates: [fen],
        )
      : target.initialMoveIndex?.clamp(-1, moves.length - 1);
  // The reader may have edited the mainline (a promoted line, a cut): the
  // game's own move then sits elsewhere in the tree, or nowhere.
  final linked = fen != null && index != null || played == null
      ? null
      : _linkedMoveIndex(played, target);
  if (played != null && linked != null) {
    final tree = analysis.game?.mainline ?? const <ChessMove>[];
    if (!_samePath(tree, played.mainline, linked)) {
      final pointer = _pointerTo(tree, played.mainline[linked].fen);
      if (pointer != null) notifier.goToMovePointer(pointer);
      return;
    }
  }
  if (index == null) return;
  await notifier.goToMove(index);
}

/// The index of the linked move in the game as [played]. Null for the starting
/// position, a move past the ones read with the link, or a position the game
/// never reached.
int? _linkedMoveIndex(ChessGame played, ChessBoardProviderParams target) {
  final moves = played.mainline;
  final fen = target.initialFen;
  if (fen == null) {
    final index = target.initialMoveIndex;
    return index != null && index >= 0 && index < moves.length ? index : null;
  }
  final exact = moves.indexWhere((move) => move.fen == fen);
  if (exact >= 0) return exact;
  final board = boardEvalNormalizeFen(fen);
  final same = moves.indexWhere(
    (move) => boardEvalNormalizeFen(move.fen) == board,
  );
  return same < 0 ? null : same;
}

bool _samePath(ChessLine a, ChessLine b, int last) {
  if (a.length <= last || b.length <= last) return false;
  for (var i = 0; i <= last; i++) {
    if (a[i].uci != b[i].uci) return false;
  }
  return true;
}

/// Where the position [fen] stands in the tree, side lines included.
ChessMovePointer? _pointerTo(ChessLine line, String fen) {
  for (var i = 0; i < line.length; i++) {
    if (line[i].fen == fen) return [i];
    final variations = line[i].variations ?? const <ChessLine>[];
    for (var v = 0; v < variations.length; v++) {
      final inside = _pointerTo(variations[v], fen);
      if (inside != null) return [i, v, ...inside];
    }
  }
  return null;
}

List<Move> _mainlineOf(ChessGame game) => [
  for (final move in game.mainline)
    if (Move.parse(move.uci) case final parsed?) parsed,
];
