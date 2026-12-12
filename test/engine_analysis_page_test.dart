import 'package:chessever2/screens/chessboard/widgets/engine_analysis_page.dart';
import 'package:chessever2/widgets/scroll_drag_handoff.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The board's engine lines and the explorer under them scroll as one page.
void main() {
  const lineRow = ValueKey('line-row');
  const tobyRows = ValueKey('toby-rows');
  final listKey = GlobalKey();

  Widget page({
    required ScrollController list,
    required ScrollController line,
    required List<int> taps,
  }) => MaterialApp(
    // iOS physics: the explorer list bounces at its bottom edge.
    theme: ThemeData(platform: TargetPlatform.iOS),
    home: Material(
      child: Column(
        children: [
          const SizedBox(height: 300, child: Placeholder()),
          Expanded(
            child: EngineAnalysisPage(
              engineCap: 400,
              analysisScrollable: () =>
                  visibleVerticalScrollableIn(listKey.currentContext!),
              engine: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // A long engine line scrolls sideways on its own.
                  SizedBox(
                    key: lineRow,
                    height: 40,
                    child: SingleChildScrollView(
                      controller: line,
                      scrollDirection: Axis.horizontal,
                      child: const SizedBox(width: 2000, height: 40),
                    ),
                  ),
                  Column(
                    key: tobyRows,
                    children: [
                      for (var i = 0; i < 3; i++)
                        SizedBox(
                          height: 40,
                          child: InkWell(
                            onTap: () => taps.add(i),
                            child: Text('row $i'),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              analysis: KeyedSubtree(
                key: listKey,
                child: Builder(
                  builder: (context) => ScrollDragHandoff(
                    leadingEdgeOnly: true,
                    child: ListView.builder(
                      controller: list,
                      physics: const LeadingEdgeClampingScrollPhysics(),
                      itemExtent: 50,
                      itemCount: 60,
                      itemBuilder: (context, index) => Text('move $index'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  ScrollPosition pagePosition(WidgetTester tester) => tester
      .state<ScrollableState>(find.byKey(const ValueKey('board-engine-scroll')))
      .position;

  testWidgets('a drag on the rows moves the page, then the list', (
    tester,
  ) async {
    final list = ScrollController();
    final line = ScrollController();
    addTearDown(list.dispose);
    addTearDown(line.dispose);
    final taps = <int>[];
    await tester.pumpWidget(page(list: list, line: line, taps: taps));

    final listTop = tester.getTopLeft(find.text('move 0')).dy;
    expect(listTop, 300 + 160);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('row 1')),
    );
    // The first 20 px only cross the touch slop.
    await gesture.moveBy(const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(pagePosition(tester).pixels, 60);
    expect(list.offset, 0);
    expect(tester.getTopLeft(find.text('move 0')).dy, listTop - 60);

    // The lines are 160 tall: 100 more puts them away, the rest is the list's.
    await gesture.moveBy(const Offset(0, -100));
    await gesture.moveBy(const Offset(0, -50));
    await tester.pump();
    expect(pagePosition(tester).pixels, 160);
    expect(list.offset, closeTo(50, 2));
    expect(tester.getTopLeft(find.byType(ListView)).dy, 300);
    await gesture.up();
    await tester.pumpAndSettle();

    // A pull-down at the top of the list brings the lines back.
    list.jumpTo(0);
    await tester.pump();
    await tester.drag(find.text('move 2'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(pagePosition(tester).pixels, 0);
    expect(list.offset, 0);
    expect(tester.getTopLeft(find.text('move 0')).dy, listTop);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rows still take taps, lines still scroll sideways', (
    tester,
  ) async {
    final list = ScrollController();
    final line = ScrollController();
    addTearDown(list.dispose);
    addTearDown(line.dispose);
    final taps = <int>[];
    await tester.pumpWidget(page(list: list, line: line, taps: taps));

    await tester.tap(find.text('row 2'));
    await tester.pumpAndSettle();
    expect(taps, [2]);

    await tester.drag(find.byKey(lineRow), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(line.offset, greaterThan(200));
    expect(pagePosition(tester).pixels, 0);

    // A vertical drag on the long line is the page's.
    await tester.drag(find.byKey(lineRow), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(pagePosition(tester).pixels, greaterThan(90));
    expect(tester.takeException(), isNull);
  });
}
