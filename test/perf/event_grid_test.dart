import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/perf/event_grid.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(1024, 1366)]) {
    testWidgets('live grid on $size updates just the changed position', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final feed = EventReplay();
      expect(feed.games.map((g) => g.fen).toSet(), hasLength(200));
      await tester.pumpWidget(feed.grid());
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      final cards = find.byType(GridChessBoardFromFENNew);
      final count = cards.evaluate().length;
      expect(count, inInclusiveRange(2, 199));
      expect(find.byType(StaticChessboard), findsNWidgets(count));
      expect(find.byType(EvaluationBarWidgetForGames), findsNWidgets(count));
      final other = tester.widget(cards.at(1));
      final rect = tester.getRect(cards.first);
      feed.send(0);
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      expect(
        tester.widget<GridChessBoardFromFENNew>(cards.first).gamesTourModel.fen,
        feed.updates.first.fen,
      );
      expect(tester.widget(cards.at(1)), same(other));
      expect(tester.getRect(cards.first), rect);
      await tester.pumpWidget(const SizedBox.shrink());
      await feed.close();
    });
  }
}
