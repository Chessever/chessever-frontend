import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart'
    show exportGameToPgn;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/pgn_export_utils.dart';

/// The board's moves-only copies (contract section 10, copy level `moves`),
/// all built on the one helper, [movesOnlyPgn].

/// [game] with its PGN reduced to [movesOnlyPgn]: what a like of it saves.
GamesTourModel movesOnlyGameModel(GamesTourModel game) {
  final pgn = game.pgn;
  if (pgn == null || pgn.trim().isEmpty) return game;
  return game.copyWith(pgn: movesOnlyPgn(pgn));
}

/// [game] as its moves-only PGN reads back: the main line with no
/// comments, clocks, evals, variations or NAGs, and no analysis backup. Its
/// metadata is kept, less ChessEver's report headers, which [movesOnlyPgn]
/// leaves out too. What Save to Library stores at copy level `moves`.
ChessGame movesOnlyChessGame(ChessGame game) {
  final moves = ChessGame.fromPgn(
    game.gameId,
    movesOnlyPgn(exportGameToPgn(game)),
  );
  return moves.copyWith(
    metadata: {
      for (final entry in game.metadata.entries)
        if (!isPgnAnalysisHeader(entry.key)) entry.key: entry.value,
    },
  );
}

/// What a saved Library row receives from the board: what Save to Library
/// wrote first, auto-save and Update after it. A row saved at copy level
/// `moves` ([movesOnly]) keeps receiving the moves-only copy
/// ([movesOnlyChessGame]) with no comments or NAGs beside it, and a
/// position on the main line (a pointer into a variation would point at
/// nothing); otherwise the board's analysis as it stands.
({
  ChessGame chessGame,
  Map<String, String> variationComments,
  Map<String, List<int>> moveNags,
  List<int> movePointer,
  int lastViewedPosition,
})
savedAnalysisWrite({
  required ChessGame game,
  required Map<String, String> variationComments,
  required Map<String, List<int>> moveNags,
  required List<int> movePointer,
  required int currentMoveIndex,
  required bool movesOnly,
}) {
  if (!movesOnly) {
    return (
      chessGame: game,
      variationComments: variationComments,
      moveNags: moveNags,
      movePointer: movePointer,
      lastViewedPosition: currentMoveIndex,
    );
  }
  final keepPosition = movePointer.length <= 1;
  return (
    chessGame: movesOnlyChessGame(game),
    variationComments: const <String, String>{},
    moveNags: const <String, List<int>>{},
    movePointer: keepPosition ? movePointer : const <int>[],
    lastViewedPosition: keepPosition ? currentMoveIndex : -1,
  );
}
