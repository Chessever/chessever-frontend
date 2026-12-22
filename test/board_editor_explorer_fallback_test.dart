import 'package:chessever2/screens/board_editor/board_editor_state.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Board Editor FEN counters', () {
    test('editing pieces keeps the fullmove counter, resets the rest', () {
      final notifier = BoardEditorNotifier();
      notifier.loadFen('8/8/8/4k3/8/4K3/4P3/8 w - - 7 42');

      notifier.onDroppedPiece(
        null,
        Square.a1,
        const Piece(color: Side.white, role: Role.rook),
      );

      final fen = notifier.state.fullFen;
      expect(fen.endsWith(' 0 42'), isTrue, reason: 'got $fen');
    });

    test('the starting position still reads as move 1 after edits', () {
      final notifier = BoardEditorNotifier();
      notifier.onDroppedPiece(
        null,
        Square.a4,
        const Piece(color: Side.white, role: Role.queen),
      );
      expect(notifier.state.fullFen.endsWith(' 0 1'), isTrue);
    });
  });
}
