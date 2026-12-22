import 'package:chessever2/screens/for_you/discovery/models/reports_link.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/reports_filter_dialog.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  /// Opens the filter window on [link]; the returned list gets what it applies.
  Future<List<ReportsQuery?>> open(WidgetTester tester, String link) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final applied = <ReportsQuery?>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          builder: (context, child) {
            ResponsiveHelper.init(context);
            return child!;
          },
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => applied.add(
                await showReportsFilterDialog(
                  context: context,
                  currentQuery: reportsQueryFromLink(Uri.parse(link)),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Blitz'));
    await tester.pumpAndSettle();
    return applied;
  }

  testWidgets('a link\'s Unknown time control is shown, and can be switched '
      'off', (tester) async {
    final applied = await open(tester, '/app/reports/all?tc=rapid,unknown');
    expect(find.text('Unknown'), findsOneWidget);
    await tester.tap(find.text('Unknown'));
    await tester.pumpAndSettle();
    // Still there to switch back on.
    expect(find.text('Unknown'), findsOneWidget);
    await tester.tap(find.textContaining('Apply'));
    await tester.pumpAndSettle();
    expect(applied.single!.timeControls, {'rapid'});
  });

  testWidgets('without it the window offers the three as before', (
    tester,
  ) async {
    await open(tester, '/app/reports/all?tc=rapid');
    expect(find.text('Unknown'), findsNothing);
  });
}
