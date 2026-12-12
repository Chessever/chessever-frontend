import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/player_first_row_detail_widget.dart';
import 'package:chessever2/widgets/atomic_countdown_text.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/perf/event_grid.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(1024, 1366)]) {
    testWidgets('rapid live snapshots stay on their card at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final feed = EventReplay();
      addTearDown(feed.close);
      await tester.pumpWidget(feed.grid());
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      final card = find.byKey(const ValueKey('grid_game_grid-0'));
      Finder inside(Type type) =>
          find.descendant(of: card, matching: find.byType(type));
      final board = inside(StaticChessboard);
      final bar = inside(EvaluationBarWidgetForGames);
      final clocks = inside(AtomicCountdownText);
      final bounds = tester.getRect(card);
      expect(
        find.byType(GridChessBoardFromFENNew).evaluate().length,
        greaterThan(1),
      );

      final cardBuilds = <String>[];
      final rowBuilds = <String>[];
      final previous = debugOnRebuildDirtyWidget;
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        final widget = element.widget;
        if (widget is GridChessBoardFromFENNew) {
          cardBuilds.add(widget.gamesTourModel.gameId);
        } else if (widget is PlayerFirstRowDetailWidget) {
          rowBuilds.add(widget.gamesTourModel.gameId);
        }
      };

      var next = 0;
      Future<void> replayThrough(
        int index,
        String score, {
        bool clockOnly = false,
      }) async {
        cardBuilds.clear();
        rowBuilds.clear();
        // Deliver whole batches before a frame, including intermediate plies.
        while (next <= index) {
          feed.send(next++);
        }
        for (var i = 0; i < 5; i++) {
          await tester.pump();
        }
        final update = feed.updates[index];
        expect(cardBuilds, clockOnly ? <String>[] : ['grid-0']);
        expect(rowBuilds, ['grid-0', 'grid-0']);
        expect(tester.getRect(card), bounds);
        expect(tester.widget<StaticChessboard>(board).fen, update.fen);
        expect(
          tester.widget<StaticChessboard>(board).lastMove?.uci,
          update.lastMove,
        );
        expect(tester.widget<EvaluationBarWidgetForGames>(bar).fen, update.fen);
        expect(
          find.descendant(of: bar, matching: find.text(score)),
          findsOneWidget,
        );
        // The unflipped fixture puts Black above the board and White below.
        expect(
          tester
              .widgetList<AtomicCountdownText>(clocks)
              .map((w) => w.clockSeconds),
          [update.lastClockBlack, update.lastClockWhite],
        );
      }

      // Fixed scores from the replay's FEN evaluations, from White's side.
      await replayThrough(0, '-1.0'); // Nf3
      final unchangedBoard = tester.widget(board);
      final unchangedBar = tester.widget(bar);
      await replayThrough(4, '-1.0', clockOnly: true);
      expect(tester.widget(board), same(unchangedBoard));
      expect(tester.widget(bar), same(unchangedBar));
      await replayThrough(6, '+0.2'); // Nc6
      await replayThrough(20, '-0.8'); // Bb5 and a6 in one burst
      await replayThrough(feed.updates.length - 1, '+1.0'); // dxe4
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
