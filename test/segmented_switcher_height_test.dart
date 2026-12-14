import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pumps a [Builder] at [size] and [textScale], and hands back its context.
Future<BuildContext> _context(
  WidgetTester tester, {
  Size size = const Size(393, 852),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late BuildContext captured;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Builder(
        builder: (context) {
          ResponsiveHelper.init(context);
          captured = context;
          return const SizedBox();
        },
      ),
    ),
  );
  return captured;
}

void main() {
  testWidgets('the standard switch is 40 on the app scale, grown with text', (
    tester,
  ) async {
    expect(SegmentedSwitcher.standardHeight(await _context(tester)), 40);
    expect(
      SegmentedSwitcher.standardHeight(
        await _context(tester, size: const Size(841, 701)),
      ),
      moreOrLessEquals(40 * 701 / 852),
    );
    expect(
      SegmentedSwitcher.standardHeight(await _context(tester, textScale: 1.5)),
      60,
    );
  });

  testWidgets('Prep profile tabs are the standard height until labels wrap', (
    tester,
  ) async {
    for (final size in const [Size(393, 852), Size(841, 701)]) {
      final context = await _context(tester, size: size);
      expect(
        prepSegmentHeight(context, wrapLabels: true),
        SegmentedSwitcher.standardHeight(context),
      );
      expect(
        prepSegmentHeight(context),
        SegmentedSwitcher.standardHeight(context),
      );
    }
    // Large text wraps the labels onto two lines: room for both.
    final large = await _context(tester, textScale: 2);
    expect(
      prepSegmentHeight(large, wrapLabels: true),
      greaterThan(SegmentedSwitcher.standardHeight(large)),
    );
  });
}
