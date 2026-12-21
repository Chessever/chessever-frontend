import 'dart:async';

import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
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
  if (pgn != null && pgn.isNotEmpty) {
    final fetched = _mainlineOf(ChessGame.fromPgn(target.game.gameId, pgn));
    if (fetched.length > moves.length) {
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
  if (index == null) return;
  await notifier.goToMove(index);
}

List<Move> _mainlineOf(ChessGame game) => [
  for (final move in game.mainline)
    if (Move.parse(move.uci) case final parsed?) parsed,
];
