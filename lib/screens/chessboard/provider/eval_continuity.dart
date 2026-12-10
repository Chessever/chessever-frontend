import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/provider/board_eval_restart_policy.dart';
import 'package:dartchess/dartchess.dart';

/// The continuity seed for a child position (live-eval contract section 4.2):
/// when the move just played was the first move of a line the previous
/// position's search already analysed, the child starts from that line —
/// its score at parent depth minus one, its PV without the played move —
/// until a search of the child itself passes that depth.
///
/// [parent] is the evaluation shown for [parentFen] (any producer; lines are
/// normalised to White's perspective here). Returns null when no line of
/// [parent] starts with the move that reaches [childFen], so unpredicted
/// moves keep searching from depth 0 exactly as before.
CloudEval? continuitySeedEval({
  required CloudEval parent,
  required String parentFen,
  required String childFen,
}) {
  if (parent.depth <= 0 || parent.pvs.isEmpty) return null;
  if (boardEvalNormalizeFen(parentFen) == boardEvalNormalizeFen(childFen)) {
    return null;
  }
  final Position parentPosition;
  try {
    parentPosition = Position.setupPosition(
      Rule.chess,
      Setup.parseFen(parentFen.trim()),
      ignoreImpossibleCheck: true,
    );
  } catch (_) {
    return null;
  }
  final moverIsWhite = parentPosition.turn == Side.white;
  final childKey = boardEvalNormalizeFen(childFen);

  for (final rawPv in parent.pvs) {
    final whitePv = pvInWhitePerspective(rawPv, parentFen);
    final tokens = whitePv.moves
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty);
    if (tokens.isEmpty) continue;
    final firstUci = tokens.first;
    final move = Move.parse(firstUci);
    if (move == null) continue;
    try {
      final normalized = move is NormalMove
          ? parentPosition.normalizeMove(move)
          : move;
      if (!parentPosition.isLegal(normalized)) continue;
      final childPosition = parentPosition.play(normalized);
      if (boardEvalNormalizeFen(childPosition.fen) != childKey) continue;
      final remainder = tokens.skip(1).join(' ');
      return CloudEval(
        fen: childFen,
        knodes: parent.knodes,
        depth: parent.depth - 1,
        pvs: [_seedPv(whitePv, remainder, moverIsWhite)],
        requestedMultiPv: 1,
      );
    } catch (_) {
      continue;
    }
  }
  return null;
}

/// The seeded line for the child: same score, one ply closer to a mate it was
/// already counting down when the mating side just moved. A mate distance
/// never seeds as 0 — 0 names a finished mated position, which the board
/// handles before any evaluation runs.
Pv _seedPv(Pv whitePv, String remainderMoves, bool moverIsWhite) {
  var mate = whitePv.mate;
  if (mate != null && mate != 0) {
    final moverIsMatingSide = moverIsWhite == (mate > 0);
    if (moverIsMatingSide) {
      final magnitude = mate.abs() - 1;
      mate = (magnitude < 1 ? 1 : magnitude) * mate.sign;
    }
  }
  return Pv(
    moves: remainderMoves,
    cp: whitePv.cp,
    isMate: whitePv.isMate,
    mate: mate,
  );
}
