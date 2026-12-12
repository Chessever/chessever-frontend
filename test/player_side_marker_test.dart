import 'package:chessever2/screens/chessboard/widgets/player_side_marker.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The info sheet's side squares use piece colours, not the theme's ink and
/// paper: on the light sheet White once drew dark and Black light.
void main() {
  Color fillOf(WidgetTester tester, Key key) {
    final container = tester.widget<Container>(
      find.descendant(of: find.byKey(key), matching: find.byType(Container)),
    );
    return (container.decoration! as BoxDecoration).color!;
  }

  for (final colors in [AppColors.light, AppColors.dark]) {
    final themeName = identical(colors, AppColors.light) ? 'light' : 'dark';
    testWidgets('White is light and Black dark in the $themeName theme', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: identical(colors, AppColors.light)
                ? Brightness.light
                : Brightness.dark,
            extensions: [colors],
          ),
          home: Scaffold(
            backgroundColor: colors.surface,
            body: const Row(
              children: [
                PlayerSideMarker(key: Key('white'), isWhite: true, size: 8),
                PlayerSideMarker(key: Key('black'), isWhite: false, size: 8),
              ],
            ),
          ),
        ),
      );

      final white = fillOf(tester, const Key('white'));
      final black = fillOf(tester, const Key('black'));
      expect(white.computeLuminance(), greaterThan(0.9));
      expect(black.computeLuminance(), lessThan(0.05));
    });
  }
}
