import 'package:chessever2/screens/chessboard/widgets/notation_scroll.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a drag past the top of notation continues onto the page', (
    tester,
  ) async {
    final page = ScrollController();
    final notation = ScrollController();
    const notationKey = ValueKey('notation');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: SingleChildScrollView(
            controller: page,
            child: Column(
              children: [
                const SizedBox(height: 650),
                SizedBox(
                  height: 300,
                  child: PageView(
                    children: [
                      NotationScrollView(
                        key: notationKey,
                        controller: notation,
                        padding: EdgeInsets.zero,
                        child: const SizedBox(height: 1000),
                      ),
                      const SizedBox(),
                    ],
                  ),
                ),
                const SizedBox(height: 500),
              ],
            ),
          ),
        ),
      ),
    );

    page.jumpTo(550);
    notation.jumpTo(120);
    await tester.pump();

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(notationKey)),
    );
    await gesture.moveBy(const Offset(0, 30));
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(notation.offset, lessThan(120));
    expect(notation.offset, greaterThan(0));
    expect(page.offset, 550);

    await gesture.moveBy(const Offset(0, 120));
    await tester.pump();
    expect(notation.offset, 0);
    expect(page.offset, lessThan(550));
    final pageOffset = page.offset;

    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    expect(page.offset, closeTo(pageOffset - 30, 0.01));
    await gesture.cancel();
    await tester.pumpAndSettle();

    page.jumpTo(550);
    notation.jumpTo(notation.position.maxScrollExtent);
    await tester.pump();
    await tester.drag(find.byKey(notationKey), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(page.offset, 550);

    await tester.pumpWidget(const SizedBox());
    page.dispose();
    notation.dispose();
  });

  for (final axis in Axis.values) {
    testWidgets('move following preserves board offset with $axis notation', (
      tester,
    ) async {
      final board = ScrollController();
      final notation = ScrollController();
      final move = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: board,
              child: Column(
                children: [
                  const SizedBox(height: 700, child: Text('Board and video')),
                  SizedBox(
                    height: 150,
                    child: SingleChildScrollView(
                      controller: notation,
                      scrollDirection: axis,
                      child: Flex(
                        direction: axis,
                        children: [
                          const SizedBox(width: 1000, height: 1000),
                          SizedBox(
                            key: move,
                            width: 60,
                            height: 40,
                            child: const Text('Latest move'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 500),
                ],
              ),
            ),
          ),
        ),
      );
      for (final offset in [0.0, 180.0]) {
        board.jumpTo(offset);
        notation.jumpTo(0);
        scrollNotationToMove(notation, move.currentContext!);
        await tester.pumpAndSettle();
        expect(notation.offset, greaterThan(0));
        expect(board.offset, offset);
      }
      await tester.pumpWidget(const SizedBox());
      board.dispose();
      notation.dispose();
    });
  }
}
