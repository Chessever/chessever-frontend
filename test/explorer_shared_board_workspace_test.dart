import 'package:chessever2/screens/board_editor/board_editor_screen.dart';
import 'package:chessever2/screens/gamebase/utils/explorer_move_sort.dart';
import 'package:chessever2/screens/gamebase/widgets/board_workspace_controls.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('shared Explorer and Notation board workspace', () {
    test('Board opens in Explorer and teaches both advanced controls', () {
      expect(boardWorkspaceDefaultPage, 0);
      expect(
        boardWorkspaceViewsCoachmarkMessage,
        contains('Explorer and Notation'),
      );
      expect(
        boardWorkspaceEditorCoachmarkMessage,
        contains('Edit any position'),
      );
    });

    test('each column has one useful fixed sort direction', () {
      expect(
        defaultExplorerMoveSort(ExplorerMoveSortField.move).ascending,
        isTrue,
      );
      expect(
        defaultExplorerMoveSort(ExplorerMoveSortField.score).ascending,
        isFalse,
      );
      expect(
        defaultExplorerMoveSort(ExplorerMoveSortField.games).ascending,
        isFalse,
      );
      expect(
        defaultExplorerMoveSort(ExplorerMoveSortField.last).ascending,
        isFalse,
      );
    });

    test('Results alternates highest White then highest Black', () {
      final white = nextExplorerMoveSort(
        defaultExplorerMoveSort(ExplorerMoveSortField.games),
        ExplorerMoveSortField.score,
      );
      expect(white.resultSide, ExplorerResultSortSide.white);
      expect(white.ascending, isFalse);

      final black = nextExplorerMoveSort(white, ExplorerMoveSortField.score);
      expect(black.resultSide, ExplorerResultSortSide.black);
      expect(black.ascending, isFalse);

      final whiteAgain = nextExplorerMoveSort(
        black,
        ExplorerMoveSortField.score,
      );
      expect(whiteAgain.resultSide, ExplorerResultSortSide.white);
    });

    test('overflow menu contains only approved secondary actions', () {
      expect(explorerBoardMenuItems.map((item) => item.label), [
        'Copy PGN',
        'Board Settings',
        'Share',
      ]);
      expect(explorerBoardMenuItems.map((item) => item.action), [
        ExplorerBoardMenuAction.copyPgn,
        ExplorerBoardMenuAction.boardSettings,
        ExplorerBoardMenuAction.share,
      ]);
    });

    test('Board Editor can return an edited position to its caller', () {
      const screen = BoardEditorScreen(
        initialFen: '8/8/8/8/8/8/4K3/7k w - - 0 1',
        returnFenOnDone: true,
      );
      expect(screen.initialFen, contains('4K3'));
      expect(screen.returnFenOnDone, isTrue);
    });
  });
}
