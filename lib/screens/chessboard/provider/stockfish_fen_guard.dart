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
/// - variant syntax that dartchess reads and writes back: pieces in hand
///   (Crazyhouse, refused here), an empty pocket (`[]`, a trailing `/`),
///   promoted-piece markers (`Q~`) and three-check counters (all dropped, the
///   standard position is kept);
/// - not exactly one king a side, pawns on the first or eighth rank, the side
///   not to move in check: [Chess.fromSetup];
/// - more than 32 pieces, more than 8 pawns a side, or more promoted pieces
///   than missing pawns: [stockfishAcceptsMaterial];
/// - an en passant square on the wrong rank, move counters out of range: the
///   position is sent as dartchess writes it back, which keeps an en passant
///   square only when the capture is legal and clamps the counters to 0-9999
///   and 1-9999 (a counter above 9999 first, [_plainCounters]).
///
/// The result must still have the six plain FEN fields ([_engineFenShape]),
/// so no future dartchess output can carry syntax the engine refuses.
///
/// dartchess's "impossible check" rule is left off: Stockfish evaluates those
/// positions, so they keep their eval. Castling rights that cannot be used are
/// dropped by both dartchess and Stockfish, so they change nothing.
String? stockfishEngineFen(String fen) {
  final Setup parsed;
  try {
    parsed = Setup.parseFen(_plainCounters(fen));
  } catch (_) {
    return null;
  }
  // A standard engine cannot judge a position with pieces in hand.
  final pockets = parsed.pockets;
  if (pockets != null && pockets.size > 0) return null;
  final setup = Setup(
    board: parsed.board.withPromoted(SquareSet.empty),
    turn: parsed.turn,
    castlingRights: parsed.castlingRights,
    epSquare: parsed.epSquare,
    halfmoves: parsed.halfmoves,
    fullmoves: parsed.fullmoves,
  );
  if (!stockfishAcceptsMaterial(setup.board)) return null;
  final String engineFen;
  try {
    engineFen = Chess.fromSetup(setup, ignoreImpossibleCheck: true).fen;
  } catch (_) {
    return null;
  }
  return _engineFenShape.hasMatch(engineFen) ? engineFen : null;
}

/// [fen] with move counters dartchess reads: dartchess refuses a counter
/// above 9999, which Stockfish 18 and 19 both evaluate, so such a counter is
/// clamped to 9999 first. Anything else malformed is left for dartchess to
/// refuse.
String _plainCounters(String fen) {
  final trimmed = fen.trim();
  final fields = trimmed.split(RegExp(r'\s+'));
  if (fields.length != 6) return trimmed;
  String clamp(String counter) {
    if (!RegExp(r'^\d+$').hasMatch(counter)) return counter;
    final value = int.tryParse(counter);
    return value == null || value > 9999 ? '9999' : counter;
  }

  return [...fields.take(4), clamp(fields[4]), clamp(fields[5])].join(' ');
}

/// Board, side to move, castling (standard or Shredder letters), en passant,
/// halfmove and fullmove counters, and nothing else.
final RegExp _engineFenShape = RegExp(
  r'^[pnbrqkPNBRQK1-8]{1,8}(?:/[pnbrqkPNBRQK1-8]{1,8}){7} [wb] '
  r'(?:-|[KQkqA-Ha-h]{1,4}) (?:-|[a-h][36]) \d{1,4} \d{1,4}$',
);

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
