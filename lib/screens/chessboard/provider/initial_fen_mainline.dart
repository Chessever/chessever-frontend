import 'package:dartchess/dartchess.dart';

import 'board_eval_restart_policy.dart' show boardEvalNormalizeFen;

/// Finds the highest-priority candidate actually reached in the mainline.
/// For a repeated board, land on the occurrence whose move counters the first
/// candidate names, else on the first one. -1 is an explicit match at the
/// starting position; null means use normal replay behavior.
int? initialFenMoveIndexForMainline({
  required Position startingPosition,
  required List<Move> moves,
  required List<String> candidates,
}) {
  final ranks = <String, int>{};
  for (var i = 0; i < candidates.length; i++) {
    ranks.putIfAbsent(boardEvalNormalizeFen(candidates[i]), () => i);
  }
  if (ranks.isEmpty) return null;
  final exact = candidates.first.trim();

  var board = startingPosition;
  var bestRank = candidates.length;
  int? bestIndex;
  for (var i = -1; i < moves.length; i++) {
    if (i >= 0) board = board.play(moves[i]);
    if (board.fen == exact) return i;
    final rank = ranks[boardEvalNormalizeFen(board.fen)];
    if (rank != null && rank < bestRank) {
      bestRank = rank;
      bestIndex = i;
    }
  }
  return bestIndex;
}
