import 'package:dartchess/dartchess.dart';

/// The FEN to send to the local Stockfish for [fen], or null when the engine
/// must not see this position at all.
///
/// Stockfish runs inside the app's own process. From Stockfish 19 on, a
/// `position` command it refuses ends in `std::exit(1)`, which closes the
/// whole app (`terminate_on_critical_error`, `uci.cpp`). Stockfish 18 already
/// crashed on some of those positions (no king, the side not to move in
/// check). This gate turns every one of them into "no eval" instead.
///
/// What Stockfish 19 refuses (`Position::set`, `position.cpp`), and where it
/// is caught here:
/// - a FEN that does not parse: [Setup.parseFen];
/// - not exactly one king a side, pawns on the first or eighth rank, the side
///   not to move in check: [Chess.fromSetup];
/// - more than 32 pieces, more than 8 pawns a side, or more promoted pieces
///   than missing pawns: [stockfishAcceptsMaterial];
/// - an en passant square on the wrong rank, move counters out of range: the
///   position is sent as dartchess writes it back, which keeps an en passant
///   square only when the capture is legal and clamps the counters to 0-9999
///   and 1-9999.
///
/// dartchess's "impossible check" rule is left off: Stockfish evaluates those
/// positions, so they keep their eval. Castling rights that cannot be used are
/// dropped by both dartchess and Stockfish, so they change nothing.
String? stockfishEngineFen(String fen) {
  final Setup setup;
  try {
    setup = Setup.parseFen(fen.trim());
  } catch (_) {
    return null;
  }
  if (!stockfishAcceptsMaterial(setup.board)) return null;
  try {
    return Chess.fromSetup(setup, ignoreImpossibleCheck: true).fen;
  } catch (_) {
    return null;
  }
}

/// Stockfish 19's material limits (`Position::set`): at most 32 pieces, at
/// most 8 pawns a side, and no more pieces beyond the starting set
/// (knights, bishops and rooks past two, queens past one) than that side has
/// pawns missing.
bool stockfishAcceptsMaterial(Board board) {
  if (board.occupied.size > 32) return false;
  for (final side in Side.values) {
    int count(Role role) => board.piecesOf(side, role).size;
    final pawns = count(Role.pawn);
    if (pawns > 8) return false;
    final additional =
        _beyond(count(Role.knight), 2) +
        _beyond(count(Role.bishop), 2) +
        _beyond(count(Role.rook), 2) +
        _beyond(count(Role.queen), 1);
    if (additional > 8 - pawns) return false;
  }
  return true;
}

int _beyond(int count, int limit) => count > limit ? count - limit : 0;
