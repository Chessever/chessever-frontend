import 'package:chessever2/widgets/scroll_drag_handoff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The board's engine lines sit above the notation and explorer, not inside
/// them: a drag the lines cannot use has to go on in the list beside them.
void main() {
  const lines = ValueKey('lines');

  Widget page({
    required double linesHeight,
    required Widget below,
    required GlobalKey belowKey,
  }) => MaterialApp(
    home: Column(
      children: [
        SizedBox(
          height: 200,
          child: ScrollDragHandoff(
            target: () => visibleVerticalScrollableIn(belowKey.currentContext!),
            child: SingleChildScrollView(
              key: lines,
              primary: false,
              physics: const ClampingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              child: SizedBox(height: linesHeight, width: 300),
            ),
          ),
        ),
        Expanded(child: KeyedSubtree(key: belowKey, child: below)),
      ],
    ),
  );

  Widget list(ScrollController controller) => ListView.builder(
    controller: controller,
    physics: const BouncingScrollPhysics(),
    itemExtent: 50,
    itemCount: 60,
    itemBuilder: (context, index) => Text('row $index'),
  );

  ScrollPosition linesPosition(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: find.byKey(lines), matching: find.byType(Scrollable)),
      )
      .position;

  testWidgets('lines that fit pass the drag to the list below', (tester) async {
    final below = ScrollController();
    addTearDown(below.dispose);
    await tester.pumpWidget(
      page(linesHeight: 120, below: list(below), belowKey: GlobalKey()),
    );

    final gesture = await tester.startGesture(tester.getCenter(find.byKey(lines)));
    await gesture.moveBy(const Offset(0, -40));
    await gesture.moveBy(const Offset(0, -100));
    await tester.pump();
    expect(below.offset, closeTo(140, 4));
    await gesture.up();
    await tester.pumpAndSettle();

    // Pulling down with the list at its top is nobody's drag: no bounce.
    below.jumpTo(0);
    final second = await tester.startGesture(tester.getCenter(find.byKey(lines)));
    await second.moveBy(const Offset(0, 40));
    await second.moveBy(const Offset(0, 100));
    await tester.pump();
    expect(below.offset, 0);
    await second.up();
    await tester.pumpAndSettle();
  });

  testWidgets('lines that scroll use the drag first', (tester) async {
    final below = ScrollController();
    addTearDown(below.dispose);
    await tester.pumpWidget(
      page(linesHeight: 260, below: list(below), belowKey: GlobalKey()),
    );

    final gesture = await tester.startGesture(tester.getCenter(find.byKey(lines)));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(linesPosition(tester).pixels, 40);
    expect(below.offset, 0);

    // 20 more for the lines, the other 80 for the list, then all of it.
    await gesture.moveBy(const Offset(0, -100));
    await gesture.moveBy(const Offset(0, -50));
    await tester.pump();
    expect(linesPosition(tester).pixels, 60);
    expect(below.offset, closeTo(130, 4));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the page on screen takes the drag, not its neighbour', (
    tester,
  ) async {
    final notation = ScrollController();
    final explorer = ScrollController();
    final pages = PageController(initialPage: 1);
    addTearDown(notation.dispose);
    addTearDown(explorer.dispose);
    addTearDown(pages.dispose);
    await tester.pumpWidget(
      page(
        linesHeight: 120,
        belowKey: GlobalKey(),
        below: PageView(
          controller: pages,
          // Keeps the notation page laid out beside the explorer.
          allowImplicitScrolling: true,
          children: [list(notation), list(explorer)],
        ),
      ),
    );
    expect(notation.hasClients, isTrue);

    await tester.drag(find.byKey(lines), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(notation.offset, 0);
    expect(explorer.offset, greaterThan(100));
  });
}
