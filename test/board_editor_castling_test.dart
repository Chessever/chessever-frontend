import 'package:chessever2/screens/board_editor/board_editor_screen.dart';
import 'package:chessever2/screens/board_editor/board_editor_state.dart';
import 'package:chessever2/screens/chessboard/provider/stockfish_fen_guard.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

const _whiteKing = Piece(color: Side.white, role: Role.king);
const _blackKing = Piece(color: Side.black, role: Role.king);
const _whiteRook = Piece(color: Side.white, role: Role.rook);
const _blackRook = Piece(color: Side.black, role: Role.rook);
const _whiteKnight = Piece(color: Side.white, role: Role.knight);

const _allRights = 'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1';
const _noRights = 'r3k2r/8/8/8/8/8/8/R3K2R w - - 0 1';

String _rights(BoardEditorNotifier n) => n.state.fullFen.split(' ')[2];

void main() {
  group('automatic castling rights', () {
    test('placing king and rooks at home turns each right on', () {
      final n = BoardEditorNotifier()..clear();
      expect(_rights(n), '-');
      n.onDroppedPiece(null, Square.e1, _whiteKing);
      expect(_rights(n), '-');
      n.onDroppedPiece(null, Square.h1, _whiteRook);
      expect(_rights(n), 'K');
      n.onDroppedPiece(null, Square.a1, _whiteRook);
      expect(_rights(n), 'KQ');
      n.onDroppedPiece(null, Square.a8, _blackRook);
      n.onDroppedPiece(null, Square.h8, _blackRook);
      expect(_rights(n), 'KQ');
      n.onDroppedPiece(null, Square.e8, _blackKing);
      expect(_rights(n), 'KQkq');
    });

    test('the tray tap and the eraser follow the same rule', () {
      final n = BoardEditorNotifier(_allRights)..toggleDeleteMode();
      n.onEditedSquare(Square.h8);
      expect(_rights(n), 'KQq');
      n.selectPiece(_blackRook);
      n.onEditedSquare(Square.h8);
      expect(_rights(n), 'KQkq');
    });

    test('a rook of the other colour gives nothing', () {
      final n = BoardEditorNotifier(_allRights);
      n.onDroppedPiece(null, Square.h1, _blackRook);
      expect(_rights(n), 'Qkq');
    });

    test('moving a king or rook away and back, both colours', () {
      final n = BoardEditorNotifier(_allRights);
      n.onDroppedPiece(Square.e1, Square.e2, _whiteKing);
      expect(_rights(n), 'kq');
      n.onDroppedPiece(Square.e2, Square.e1, _whiteKing);
      expect(_rights(n), 'KQkq');
      n
        ..onTapSquare(Square.e8)
        ..onTapSquare(Square.d8);
      expect(_rights(n), 'KQ');
      n
        ..onTapSquare(Square.d8)
        ..onTapSquare(Square.e8);
      expect(_rights(n), 'KQkq');
      n.onDiscardedPiece(Square.a8);
      expect(_rights(n), 'KQk');
    });

    test('Clear, Reset and flipping the board', () {
      final n = BoardEditorNotifier(_noRights);
      n.flipBoard();
      expect(_rights(n), '-');
      n.reset();
      expect(_rights(n), 'KQkq');
      n.flipBoard();
      expect(_rights(n), 'KQkq');
      n.clear();
      expect(_rights(n), '-');
    });
  });

  group('switching a right off', () {
    test('is kept through other edits, until its rook leaves', () {
      final n = BoardEditorNotifier()..toggleCastling(whiteKingside: false);
      n.onDroppedPiece(null, Square.e4, _whiteKnight);
      n.onDroppedPiece(Square.a1, Square.a3, _whiteRook);
      expect(_rights(n), 'kq');
      // The same piece on its own square is not a change.
      n.onDroppedPiece(null, Square.h1, _whiteRook);
      expect(_rights(n), 'kq');
      n.onDroppedPiece(Square.h1, Square.h3, _whiteRook);
      n.onDroppedPiece(Square.h3, Square.h1, _whiteRook);
      expect(_rights(n), 'Kkq');
    });

    test('can be undone by hand while the right is available', () {
      final n = BoardEditorNotifier()..toggleCastling(blackQueenside: false);
      expect(_rights(n), 'KQk');
      n.toggleCastling(blackQueenside: true);
      expect(_rights(n), 'KQkq');
    });

    test('an unavailable right cannot be switched on', () {
      final n = BoardEditorNotifier(_allRights)..onDiscardedPiece(Square.h1);
      expect(n.state.canCastle((Side.white, CastlingSide.king)), isFalse);
      n.toggleCastling(whiteKingside: true);
      expect(_rights(n), 'Qkq');
    });
  });

  group('loaded positions', () {
    test('keep their own rights through edits elsewhere', () {
      final n = BoardEditorNotifier(_noRights);
      expect(_rights(n), '-');
      n.onDroppedPiece(null, Square.d4, _whiteKnight);
      expect(_rights(n), '-');
      // Only the right whose rook was touched turns on.
      n.onDroppedPiece(Square.h1, Square.g1, _whiteRook);
      n.onDroppedPiece(Square.g1, Square.h1, _whiteRook);
      expect(_rights(n), 'K');
      n.loadFen('r3k2r/8/8/8/8/8/8/R3K2R b Kq - 0 1');
      expect(_rights(n), 'Kq');
    });

    test('a right without its rook loads as off', () {
      final n = BoardEditorNotifier('4k3/8/8/8/8/8/8/4K2R w KQkq - 0 1');
      expect(_rights(n), 'K');
    });

    test('Chess960 rights are kept, and never invented', () {
      final n = BoardEditorNotifier('1r3kr1/8/8/8/8/8/8/1R3KR1 w KQkq - 0 1');
      expect(_rights(n), 'KQkq');
      n.onDroppedPiece(null, Square.e1, _whiteKnight);
      expect(_rights(n), 'KQkq');
      n.toggleCastling(whiteKingside: false);
      expect(_rights(n), 'Qkq');
      n.toggleCastling(whiteKingside: true);
      expect(_rights(n), 'KQkq');
      n.onDroppedPiece(Square.f8, Square.f7, _blackKing);
      n.onDroppedPiece(Square.f7, Square.f8, _blackKing);
      expect(_rights(n), 'KQ');
      expect(n.state.canCastle((Side.black, CastlingSide.king)), isFalse);
    });
  });

  test('FEN, legality check and engine agree with the shown rights', () {
    final n = BoardEditorNotifier()..clear();
    n.onDroppedPiece(null, Square.e1, _whiteKing);
    n.onDroppedPiece(null, Square.h1, _whiteRook);
    n.onDroppedPiece(null, Square.e8, _blackKing);
    n.onDroppedPiece(null, Square.a8, _blackRook);
    for (final expected in ['Kq', 'q']) {
      final fen = n.state.fullFen;
      expect(_rights(n), expected);
      expect(boardEditorValidationError(n.state), isNull);
      expect(Chess.fromSetup(Setup.parseFen(fen)).fen, fen);
      expect(stockfishEngineFen(fen), fen);
      n.toggleCastling(whiteKingside: false);
    }
  });

  test('pasted text that is no game leaves the position alone', () {
    expect(
      readPastedPgn(
        'Well, Prince, so Genoa and Lucca are now just family estates. '
        '(But I warn you, if you do not tell me that this means war...) *',
      ),
      isNull,
    );
    expect(readPastedPgn('1. e4 e5 *')?.hasMoves, isTrue);
    final position = readPastedPgn('[FEN "8/8/8/8/8/4k3/8/4K2R w K - 0 1"]\n\n*');
    expect(position?.hasMoves, isFalse);
    expect(position?.finalFen, startsWith('8/8/8/8/8/4k3/8/4K2R'));
  });
}
