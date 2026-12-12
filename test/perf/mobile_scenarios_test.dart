import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/widgets/atomic_countdown_text.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/mobile_startup.dart' as startup;
import '../../integration_test/perf/event_grid.dart';

void main() {
  test('startup refuses a host test before starting the application', () {
    expect(startup.main, throwsStateError);
  });

  // Use the widget test clock only to check the fixture and the view.
  // No timings from this test belong in a physical device report.
  for (final size in [const Size(390, 844), const Size(1024, 1366)]) {
    testWidgets('scroll all rows then replay every snapshot on $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final replay = EventReplay();
      addTearDown(replay.close);
      await tester.pumpWidget(replay.grid());
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('grid_game_grid-0'));
      final secondRow = find.byKey(const ValueKey('grid_game_grid-2'));
      final pitch =
          tester.getTopLeft(secondRow).dy - tester.getTopLeft(first).dy;
      final scroll = Scrollable.of(tester.element(first)).position;
      final seen = <String>{};
      final boards = find.byType(GridChessBoardFromFENNew);
      void recordPositions() {
        for (final board in tester.widgetList<GridChessBoardFromFENNew>(
          boards,
        )) {
          seen.add(board.gamesTourModel.fen!);
        }
      }

      recordPositions();
      final travel = scroll.animateTo(
        pitch * 99,
        duration: const Duration(seconds: 20),
        curve: Curves.linear,
      );
      await tester.pump();
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        recordPositions();
      }
      await tester.pumpAndSettle();
      await travel;
      expect(seen, hasLength(200));
      expect(
        replay.positions.itemPositions.value.any(
          (item) =>
              item.index == 99 &&
              item.itemLeadingEdge < 1 &&
              item.itemTrailingEdge > 0,
        ),
        isTrue,
      );
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      final clocks = find.descendant(
        of: first,
        matching: find.byType(AtomicCountdownText),
      );
      final bar = find.descendant(
        of: first,
        matching: find.byType(EvaluationBarWidgetForGames),
      );
      final neighbor = find.byKey(const ValueKey('grid_game_grid-1'));
      final unchanged = tester.widget(neighbor);
      expect(replay.updates, hasLength(138));
      var moves = 0;
      for (final (i, update) in replay.updates.indexed) {
        final before = tester.widget<GridChessBoardFromFENNew>(first);
        replay.send(i);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();
        await tester.pump();
        final after = tester.widget<GridChessBoardFromFENNew>(first);
        if (before.gamesTourModel.fen == update.fen) {
          expect(after, same(before), reason: 'Clock-only tick $i');
        } else {
          moves++;
        }
        expect(after.gamesTourModel.fen, update.fen);
        expect(after.gamesTourModel.lastMove, update.lastMove);
        expect(tester.widget<EvaluationBarWidgetForGames>(bar).fen, update.fen);
        expect(
          tester
              .widgetList<AtomicCountdownText>(clocks)
              .map((c) => c.clockSeconds),
          [update.lastClockBlack, update.lastClockWhite],
        );
        expect(tester.widget(neighbor), same(unchanged));
      }
      expect(moves, 23);
      await tester.pumpWidget(const SizedBox.shrink());
    }, timeout: const Timeout(Duration(minutes: 1)));
  }
}
