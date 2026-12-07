import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_sources_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_watch_star.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _account = PrepAccount(
  source: PrepSource.lichess,
  username: 'ClubHandle',
  gameCount: 12,
  lastSyncAtMs: 1,
);
const _profile = PrepProfile(
  id: 'sources-v6',
  kind: PrepKind.opponent,
  name: 'Club Player',
  fideIdentity: '1234567',
  createdAtMs: 1,
  accounts: [_account],
);

Future<void> _pump(
  WidgetTester tester,
  PrepProfile profile, {
  Size size = const Size(393, 852),
  double textScale = 1,
  bool showKnown = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [prepProfileProvider(profile.id).overrideWithValue(profile)],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return PrepSourcesScreen(
              profileId: profile.id,
              playerDisplayName: showKnown ? 'Magnus Carlsen' : null,
              knownSourceRows: showKnown
                  ? (_) => const [Text('DrNykterstein'), Text('Download games')]
                  : null,
            );
          },
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('profile Sources shows known sources without stored accounts', (tester) async {
    await _pump(tester, _profile.copyWith(accounts: []), showKnown: true);
    expect(find.text('Magnus Carlsen'), findsOneWidget);
    expect(find.text('DrNykterstein'), findsOneWidget);
    expect(find.text('Download games'), findsOneWidget);
    expect(tester.getCenter(find.text('Add source')).dy,
        greaterThan(tester.getCenter(find.text('Download games')).dy));
  });
  testWidgets('Sources header ends in ellipsis; the add row ends the list', (
    tester,
  ) async {
    await _pump(tester, _profile);
    final header = find.byType(AppBar);
    final overflow = find.descendant(
      of: header,
      matching: find.byType(CardMoreButton),
    );
    expect(overflow, findsOneWidget);
    expect(
      tester.getRect(header).right - tester.getRect(overflow).right,
      lessThan(20),
    );
    expect(find.byType(PrepWatchStar), findsNothing);
    final add = find.text('Add source');
    final account = find.text(_account.username);
    expect(add, findsOneWidget);
    expect(tester.getCenter(add).dy, greaterThan(tester.getCenter(account).dy));
    final plus = find.byIcon(Icons.add_rounded);
    expect(plus, findsOneWidget);
    expect(tester.getCenter(plus).dy, closeTo(tester.getCenter(add).dy, 1));
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Lichess'), findsOneWidget);
    expect(find.text('Chess.com'), findsOneWidget);
    expect(find.text('Import PGN'), findsOneWidget);
  });

  testWidgets('empty Sources uses the same Add source row', (tester) async {
    await _pump(tester, _profile.copyWith(accounts: []));
    expect(find.text('Add source'), findsOneWidget);
    expect(find.text('Add a source'), findsNothing);
    await tester.tap(find.text('Add source'));
    await tester.pumpAndSettle();
    expect(find.text('Import PGN'), findsOneWidget);
  });

  testWidgets('source row opens settings and links to the scope editor', (
    tester,
  ) async {
    await _pump(tester, _profile);
    await tester.tap(find.text(_account.username));
    await tester.pumpAndSettle();
    expect(find.text('Account settings'), findsOneWidget);
    expect(find.text('Change username'), findsOneWidget);
    expect(find.text('Open Lichess profile'), findsOneWidget);
    await tester.tap(find.text('Edit download scope'));
    await tester.pumpAndSettle();
    expect(find.text('Time controls'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    final cancel = find.text('Cancel');
    await tester.ensureVisible(cancel);
    await tester.pumpAndSettle();
    await tester.tap(cancel.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Time controls'), findsNothing);
    expect(find.text('Account settings').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Change username').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('prep_source_query')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('account settings fits a narrow phone with large text', (
    tester,
  ) async {
    await _pump(tester, _profile, size: const Size(320, 640), textScale: 2);
    await tester.tap(find.text(_account.username));
    await tester.pumpAndSettle();
    expect(find.text('Account settings'), findsOneWidget);
    expect(find.text('Edit download scope').hitTestable(), findsOneWidget);
    final close = find.text('Close');
    await tester.ensureVisible(close);
    await tester.pumpAndSettle();
    await tester.tap(close.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Account settings'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('source ellipsis contains only its three game actions', (
    tester,
  ) async {
    await _pump(tester, _profile);
    await tester.tap(find.byTooltip('Actions for ClubHandle on Lichess'));
    await tester.pumpAndSettle();
    final entries = find.byWidgetPredicate((widget) => widget is Text);
    final visible = tester.widgetList<Text>(entries).map((text) => text.data);
    expect(
      visible.where(
        (label) => ![
          'Sources',
          'Club Player',
          'ClubHandle',
          '12 games',
          'Add source',
        ].contains(label),
      ),
      ['Refresh games', 'Export PGN', 'Detach source'],
    );
    expect(find.text('Account settings'), findsNothing);
  });
}
