import 'package:dartchess/dartchess.dart';

/// A game link can seek by position or by the number of half-moves played.
/// The board expects zero-based move indexes, with -1 for the starting board.
/// Supply just one target because the board gives a move index priority over
/// a FEN while the website gives a valid FEN priority.
({String? fen, int? moveIndex}) gameLinkPosition(Uri uri) {
  final query = uri.queryParameters;
  final fen = query['fen']?.replaceAll(RegExp(r'[_+\s]+'), ' ').trim();
  if (fen != null && fen.isNotEmpty && fen.length <= 200) {
    try {
      // Match the replay's en passant field even when an export recorded
      // a double pawn push without a legal capture.
      final position = Chess.fromSetup(
        Setup.parseFen(fen),
        ignoreImpossibleCheck: true,
      );
      return (fen: position.fen, moveIndex: null);
    } catch (_) {
      // A malformed position must not prevent opening the game.
    }
  }
  return (fen: null, moveIndex: gameLinkMoveIndex(query['ply']));
}

int? gameLinkMoveIndex(String? value) {
  final ply = int.tryParse(value ?? '', radix: 10);
  return ply != null && ply >= 0 && ply <= 100000 ? ply - 1 : null;
}
