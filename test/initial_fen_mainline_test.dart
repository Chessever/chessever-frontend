import 'package:chessever2/screens/chessboard/provider/initial_fen_mainline.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

(Position, List<Move>) line(List<String> san) {
  Position board = Chess.initial;
  final moves = <Move>[];
  for (final token in san) {
    final move = board.parseSan(token)!;
    moves.add(move);
    board = board.play(move);
  }
  return (board, moves);
}

void main() {
  test('prioritizes the saved board over an earlier opening match', () {
    final (exact, _) = line(['c4', 'Nf6', 'd4', 'e6']);
    final (opening, _) = line(['d4', 'Nf6']);
    final (_, replay) = line(['d4', 'Nf6', 'c4', 'e6', 'Nc3']);
    expect(
      initialFenMoveIndexForMainline(
        startingPosition: Chess.initial,
        moves: replay,
        candidates: [exact.fen, opening.fen],
      ),
      3,
    );
  });

  test(
    'falls back to the first ranked candidate the game actually reached',
    () {
      final (unrelated, _) = line(['e4', 'e5', 'Nf3', 'Nc6', 'Bb5']);
      final (deep, _) = line(['e4', 'e5', 'Nf3', 'Nf6']);
      final (shallow, _) = line(['e4', 'e5']);
      final (_, replay) = line(['e4', 'e5', 'Nf3', 'Nf6', 'Nxe5']);
      expect(
        initialFenMoveIndexForMainline(
          startingPosition: Chess.initial,
          moves: replay,
          candidates: [unrelated.fen, deep.fen, shallow.fen],
        ),
        3,
      );
      expect(
        initialFenMoveIndexForMainline(
          startingPosition: Chess.initial,
          moves: replay,
          candidates: [unrelated.fen],
        ),
        isNull,
      );
    },
  );

  test('distinguishes an actual match at the start from no match', () {
    final (_, replay) = line(['Nf3', 'Nf6', 'Ng1', 'Ng8']);
    expect(
      initialFenMoveIndexForMainline(
        startingPosition: Chess.initial,
        moves: replay,
        candidates: [Chess.initial.fen],
      ),
      -1,
    );
  });

  test('a repeated position is the occurrence the counters name', () {
    final (_, replay) = line([
      'Nf3', 'Nf6', 'Ng1', 'Ng8', 'Nf3', 'Nf6', 'Ng1', 'Ng8', //
    ]);
    int? find(int length) {
      var board = Chess.initial as Position;
      for (final move in replay.take(length)) {
        board = board.play(move);
      }
      return initialFenMoveIndexForMainline(
        startingPosition: Chess.initial,
        moves: replay,
        candidates: [board.fen],
      );
    }

    expect(find(8), 7);
    expect(find(4), 3);
    expect(find(0), -1);
    // Counters the game never had: the first occurrence, as before.
    expect(
      initialFenMoveIndexForMainline(
        startingPosition: Chess.initial,
        moves: replay,
        candidates: [
          'rnbqkb1r/pppppppp/5n2/8/8/5N2/PPPPPPPP/RNBQKB1R w KQkq - 0 1',
        ],
      ),
      1,
    );
  });
}
