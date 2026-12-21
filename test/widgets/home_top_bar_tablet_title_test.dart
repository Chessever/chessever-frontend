import 'package:chessever2/screens/for_you/for_you_screen.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/home_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The roots' title voice steps up on a tablet only; the phone keeps the
/// type scale's medium size exactly (and Home's tab indicator its 3pt).
void main() {
  Future<TextStyle> titleAt(WidgetTester tester, Size size) async {
    ResponsiveHelper.initFromSize(size);
    late TextStyle style;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            style = HomeTopBarMetrics.titleStyle(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return style;
  }

  testWidgets('phone keeps the medium title size', (tester) async {
    final style = await titleAt(tester, const Size(393, 852));
    expect(ResponsiveHelper.isTablet, isFalse);
    expect(style.fontSize, AppTypography.textMdMedium.fontSize);
    expect(style.height, AppTypography.textMdMedium.height);
    expect(style.fontWeight, FontWeight.w700);
  });

  testWidgets('unfolded iPhone Duo sets the larger tablet title', (
    tester,
  ) async {
    final style = await titleAt(tester, const Size(669, 951));
    expect(ResponsiveHelper.isTablet, isTrue);
    expect(style.fontSize, HomeTopBarMetrics.tabletTitleSize);
    // 21.f on the Duo's content area: about 22.7.
    expect(style.fontSize, closeTo(22.7, 0.1));
    expect(style.fontWeight, FontWeight.w700);
  });

  testWidgets('Home tabs draw the larger title and a 4pt bar on a tablet', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view
      ..devicePixelRatio = 3
      ..physicalSize = const Size(669, 951) * 3;
    ResponsiveHelper.initFromSize(const Size(669, 951));
    final controller = PageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Column(
            children: [
              ForYouPageTabs(
                pageController: controller,
                selectedIndex: 1,
                labels: const ['My Space', 'Today', 'Discovery'],
                onSelected: (_) {},
              ),
              Expanded(
                child: PageView(
                  controller: controller,
                  children: const [SizedBox(), SizedBox(), SizedBox()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final today = tester.widget<Text>(find.text('Today'));
    expect(today.style?.fontSize, HomeTopBarMetrics.tabletTitleSize);
    final bar = find.byWidgetPredicate(
      (widget) => widget is Positioned && widget.height == 4,
    );
    expect(bar, findsOneWidget);
  });
}
