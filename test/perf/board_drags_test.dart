import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/widgets/engine_pv_layouts.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/perf/board_drags.dart';
import '../../integration_test/perf/opening.dart';

void main() {
  testWidgets(
    'piece drops and animated replies reach the scripted FEN with PV updates',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final board = DragSession();
      await tester.pumpWidget(board.view());
      final rect = tester.getRect(find.byType(Chessboard));
      board.lines.value = [Pv(moves: 'e2e4 e7e5', cp: 35)];
      await tester.pump();
      expect(
        tester
            .widget<EvaluationBarWidget>(find.byType(EvaluationBarWidget))
            .evaluation,
        .35,
      );
      expect(
        tester.widget<EnginePvListView>(find.byType(EnginePvListView)).items,
        hasLength(1),
      );
      expect(tester.getRect(find.byType(Chessboard)), rect);
      // Rows use the board's own label, so a mate never reads as 0.00.
      board.lines.value = [
        Pv(moves: 'e2e4 e7e5', cp: 0, isMate: true, mate: 3),
      ];
      await tester.pump();
      final mateRow = tester
          .widget<EnginePvListView>(find.byType(EnginePvListView))
          .items
          .single;
      expect(mateRow.evalText, '#+3');
      expect(mateRow.isWhiteWinning, isTrue);
      await board.play(tester);
      expect(board.drops, (opening.length + 1) ~/ 2);
      expect(board.controller.fen, endsWith(' b KQkq - 0 13'));
      await tester.pumpWidget(const SizedBox.shrink());
      board.dispose();
    },
  );
}
