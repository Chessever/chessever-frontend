import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_link.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/screens/for_you/discovery/reports_share.dart';
import 'package:chessever2/services/app_destination.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/report_type_chips.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('dev.fluttercommunity.plus/share');
  final shares = <String>[];
  setUp(() {
    shares.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          shares.add((call.arguments as Map)['text'] as String);
          return 'success';
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.darkTheme,
    home: Builder(
      builder: (context) {
        ResponsiveHelper.init(context);
        return Scaffold(body: child);
      },
    ),
  );

  testWidgets(
    'every Reports type shares its own tab without changing selection',
    (tester) async {
      var selections = 0;
      await tester.pumpWidget(
        host(
          ReportTypeChips(
            selected: {ReportGameType.comeback},
            onSelected: (_) => selections++,
            onLongPress: (context, type) =>
                showReportsShareMenu(context, ReportsQuery(types: {?type})),
          ),
        ),
      );
      for (final type in <ReportGameType?>[null, ...ReportGameType.values]) {
        final chip = find.byKey(ValueKey('report_type_${type?.key ?? 'all'}'));
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.longPress(chip);
        await tester.pumpAndSettle();
        expect(find.text('Share'), findsOneWidget);
        expect(selections, 0);
        await tester.tap(find.text('Share'));
        await tester.pumpAndSettle();
        expect(
          shares.last,
          reportsLinkUri(ReportsQuery(types: {?type})).toString(),
        );
        expect(
          shares.last,
          type == null
              ? 'https://chessever.com/app/reports'
              : 'https://chessever.com/app/reports/${type.key}',
        );
      }
      final chip = find.byKey(const ValueKey('report_type_comeback'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      expect(selections, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a date heading shares the selected Reports type and day without collapsing',
    (tester) async {
      var toggles = 0;
      await tester.pumpWidget(
        host(
          ReportsDateShareHeader(
            date: '2026-10-28',
            query: const ReportsQuery(types: {ReportGameType.comeback}),
            dateLabel: 'Oct 28',
            isExpanded: true,
            onToggle: () => toggles++,
          ),
        ),
      );
      await tester.tap(find.text('Oct 28'));
      expect(toggles, 1);
      await tester.longPress(find.text('Oct 28'));
      await tester.pumpAndSettle();
      expect(toggles, 1);
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(shares, [
        'https://chessever.com/app/reports/comeback?date=2026-10-28',
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a date heading shares the whole query, narrowed to its day', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        ReportsDateShareHeader(
          date: '2026-10-28',
          query: ReportsQuery(
            types: const {ReportGameType.brilliant, ReportGameType.comeback},
            searchText: 'carlsen',
            fideId: 1503014,
            color: 'black',
            timeControls: const {'blitz'},
            ratingMin: 2600,
            feds: const {'NOR'},
            dateFrom: DateTime.utc(2026, 10, 1),
            dateTo: DateTime.utc(2026, 10, 31),
          ),
          dateLabel: 'Oct 28',
          isExpanded: true,
        ),
      ),
    );
    await tester.longPress(find.text('Oct 28'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(shares, [
      'https://chessever.com/app/reports/all?q=carlsen'
          '&types=brilliant%2Ccomeback&player=1503014&color=black&tc=blitz'
          '&elo=2600-&date=2026-10-28&fed=NOR',
    ]);
    // The shared link opens the same list in the app.
    final opened = parseAppDestination(shares.single);
    expect(opened?.kind, AppDestinationKind.reports);
    final query = reportsQueryFromLink(opened!.uri);
    expect(query.searchText, 'carlsen');
    expect(query.types, {ReportGameType.brilliant, ReportGameType.comeback});
    expect(query.fideId, 1503014);
    expect(query.color, 'black');
    expect(query.timeControls, {'blitz'});
    expect(query.ratingMin, 2600);
    expect(query.feds, {'NOR'});
    expect(query.dateFrom, DateTime.utc(2026, 10, 28));
    expect(query.dateTo, DateTime.utc(2026, 10, 28));
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown report dates offer no fake date link', (tester) async {
    await tester.pumpWidget(
      host(
        const ReportsDateShareHeader(
          date: null,
          query: ReportsQuery(),
          dateLabel: 'Unknown date',
          isExpanded: true,
        ),
      ),
    );
    await tester.longPress(find.text('Unknown date'));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsNothing);
    expect(shares, isEmpty);
  });
}
