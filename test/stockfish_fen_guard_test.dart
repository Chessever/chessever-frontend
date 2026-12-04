import 'package:chessever2/screens/chessboard/provider/stockfish_fen_guard.dart';
import 'package:flutter_test/flutter_test.dart';

// Stockfish 19 closes the app (std::exit) on every position it refuses. Each
// "refused" case below was run against the SF19 engine through the plugin's
// FFI and exited it; each "accepted" case was evaluated by both SF18 and SF19.
void main() {
  group('refused: the engine never sees these', () {
    const refused = <String, String>{
      'no black king': '8/8/8/8/8/8/8/4K3 w - - 0 1',
      'empty board': '8/8/8/8/8/8/8/8 w - - 0 1',
      'two white kings': '4k3/8/8/8/8/8/8/3KK3 w - - 0 1',
      'pawn on the eighth rank': 'P3k3/8/8/8/8/8/8/4K3 w - - 0 1',
      'pawn on the first rank': '4k3/8/8/8/8/8/8/p3K3 w - - 0 1',
      'side not to move in check': '4k3/8/8/8/8/8/4R3/4K3 w - - 0 1',
      // Board Editor: a second queen for the b1 knight, all pawns on.
      'two queens with eight pawns':
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RQBQKBNR w KQkq - 0 1',
      // An imported study setup.
      'study setup over the limit': '4k3/8/8/8/8/8/PPPPPPPP/QQ2K3 w - - 0 1',
      'nine pawns': '4k3/8/8/8/8/P7/PPPPPPPP/4K3 w - - 0 1',
      'ten queens and no pawns': 'QQQQQQQQ/QQ6/8/8/8/8/8/K6k w - - 0 1',
      'more than 32 pieces':
          'rnbqkbnr/pppppppp/8/8/3Q4/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      'not a FEN': 'hello world foo bar',
      'bad side to move':
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR x KQkq - 0 1',
      // Crazyhouse (a PGN tagged `[Variant "Crazyhouse"]`): a standard engine
      // cannot judge pieces in hand, and 19 exits on the pocket syntax.
      'pieces in hand':
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR[Pp] w KQkq - 0 1',
      'pieces in hand after a slash':
          'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR/Pp w KQkq - 0 1',
      'a queen in hand': 'r3k3/8/8/8/8/8/8/4K3[Q] w - - 0 1',
    };
    refused.forEach((name, fen) {
      test(name, () => expect(stockfishEngineFen(fen), isNull));
    });
  });

  group('variant syntax dropped: the standard position is sent', () {
    // Stockfish 19 exits on each of these inputs as dartchess writes them
    // back; the guard used to pass them on.
    const start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    const cleaned = <String, (String, String)>{
      'an empty pocket': (
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR[] w KQkq - 0 1',
        start,
      ),
      'a trailing slash': (
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR/ w KQkq - 0 1',
        start,
      ),
      'a promoted white queen': (
        '4k3/8/8/8/8/8/8/Q~3K3 w - - 0 1',
        '4k3/8/8/8/8/8/8/Q3K3 w - - 0 1',
      ),
      'a promoted black knight': (
        '4k3/8/8/8/8/8/8/n~3K3 w - - 0 1',
        '4k3/8/8/8/8/8/8/n3K3 w - - 0 1',
      ),
      'three-check counters': (
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 3+3 0 1',
        start,
      ),
    };
    cleaned.forEach((name, io) {
      test(name, () => expect(stockfishEngineFen(io.$1), io.$2));
    });
  });

  test('every FEN the guard admits has the six plain fields', () {
    final shape = RegExp(
      r'^[pnbrqkPNBRQK1-8]{1,8}(?:/[pnbrqkPNBRQK1-8]{1,8}){7} [wb] '
      r'(?:-|[KQkqA-Ha-h]{1,4}) (?:-|[a-h][36]) \d{1,4} \d{1,4}$',
    );
    for (final fen in [
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR[] w KQkq - 0 1',
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR/ w KQkq - 0 1',
      '4k3/8/8/8/8/8/8/Q~3K3 w - - 0 1',
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 3+3 0 1',
      'rnbqkbnr/ppp1p1pp/3p4/4Pp2/8/8/PPPP1PPP/RNBQKBNR w KQkq f6 0 3',
      'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 99999',
      // Chess960: Shredder castling letters.
      'bqnbrkrn/pppppppp/8/8/8/8/PPPPPPPP/BQNBRKRN w GEge - 0 1',
    ]) {
      final admitted = stockfishEngineFen(fen);
      expect(admitted, isNotNull, reason: fen);
      expect(shape.hasMatch(admitted!), true, reason: admitted);
    }
  });

  group('cleaned: sent as dartchess writes it back', () {
    test('en passant square on the wrong rank is dropped', () {
      // Board Editor: paste the FEN after 1.e4, then flip to White to move.
      expect(
        stockfishEngineFen(
          'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR w KQkq e3 0 1',
        ),
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 1',
      );
    });

    test('a legal en passant square is kept', () {
      const fen =
          'rnbqkbnr/ppp1p1pp/3p4/4Pp2/8/8/PPPP1PPP/RNBQKBNR w KQkq f6 0 3';
      expect(stockfishEngineFen(fen), fen);
    });

    test('fullmove 0 and missing counters become valid counters', () {
      expect(
        stockfishEngineFen(
          'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 0',
        ),
        'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 1',
      );
      expect(
        stockfishEngineFen(
          'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq -',
        ),
        'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 1',
      );
    });

    test('a counter above 9999 is clamped, as both engines read it', () {
      // dartchess refuses these, so the guard took away an eval Stockfish 18
      // and 19 both give.
      const board =
          'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq -';
      expect(stockfishEngineFen('$board 2 99999'), '$board 2 9999');
      expect(stockfishEngineFen('$board 10000 1'), '$board 9999 1');
      expect(
        stockfishEngineFen('$board 0 99999999999999999999999'),
        '$board 0 9999',
      );
      // Other malformed counters are still refused, not guessed at.
      expect(stockfishEngineFen('$board x 3'), isNull);
      expect(stockfishEngineFen('$board 0 1 moves e2e4'), isNull);
    });

    test('castling rights with no rooks are dropped', () {
      expect(
        stockfishEngineFen('4k3/8/8/8/8/8/8/4K3 w KQkq - 0 1'),
        '4k3/8/8/8/8/8/8/4K3 w - - 0 1',
      );
    });
  });

  group('accepted unchanged: no regression for real positions', () {
    const unchanged = <String>[
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3',
      'r1bq1rk1/pp2bppp/2n1pn2/2pp4/3P4/2PBPN2/PP1N1PPP/R1BQ1RK1 w - - 0 8',
      '8/5pk1/6p1/3R4/5P2/6PK/r7/8 w - - 0 45',
      // Black to move in check.
      'rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3',
      'rnbqkbnr/ppppp2p/5p2/6pQ/4P3/8/PPPP1PPP/RNB1KBNR b KQkq - 1 3',
      // Promoted material inside the limit: two queens with seven pawns.
      '4k3/8/8/8/8/8/PPPPPPP1/QQ2K3 w - - 0 1',
      // Nine queens and no pawns: exactly at the limit (Black to move, in
      // check from h8).
      'QQQQQQQQ/Q7/8/8/8/8/8/K6k b - - 0 1',
      // Checkmate and stalemate still reach the engine as before.
      'rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3',
      '7k/5Q2/6K1/8/8/8/8/8 b - - 0 1',
      // A check dartchess calls impossible (two rooks giving check, which no
      // single move can do): Stockfish evaluates it.
      'R3k2R/8/8/8/8/8/8/4K3 b - - 0 1',
    ];
    for (final fen in unchanged) {
      test(fen, () => expect(stockfishEngineFen(fen), fen));
    }

    test('surrounding whitespace is trimmed', () {
      expect(
        stockfishEngineFen(
          '  rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1 ',
        ),
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
    });
  });
}
