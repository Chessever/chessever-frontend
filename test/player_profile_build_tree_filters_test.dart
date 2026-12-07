import 'dart:ui' show Tristate;

import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_trees_tab.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/game_tree/build_tree_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _UnusedPrepRepository extends Fake implements PrepRepository {}

const _profile = PrepProfile(
  id: 'tree-filters',
  kind: PrepKind.opponent,
  name: 'Club Player',
  createdAtMs: 1,
  accounts: [
    PrepAccount(
      source: PrepSource.lichess,
      username: 'ClubHandle',
      gameCount: 12,
    ),
  ],
);

Future<void> pumpTrees(
  WidgetTester tester, {
  required bool downloadedOnly,
  PrepProfile? profile,
  void Function(GamebasePlayerColor?, TimeControl?)? onDatabase,
}) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        prepRepositoryProvider.overrideWithValue(_UnusedPrepRepository()),
        gameTreeBuiltProvider.overrideWith((ref, scope) => true),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: PrepTreesTab(
                profile: profile,
                onSources: () {},
                downloadedOnly: downloadedOnly,
                onDatabase: onDatabase,
                databaseGameCount: 100,
              ),
            );
          },
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('profile Build Tree has five inline filter controls', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpTrees(tester, downloadedOnly: true);
      expect(find.text('Opening trees'), findsNothing);
      expect(find.byTooltip('Filter opening trees'), findsNothing);
      for (final label in [
        'Classical',
        'Rapid',
        'Blitz',
        'As White',
        'As Black',
      ]) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'one toggle per group routes to both tree actions and can clear',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final requests = <(GamebasePlayerColor?, TimeControl?)>[];
        await pumpTrees(
          tester,
          downloadedOnly: true,
          profile: _profile,
          onDatabase: (side, clock) => requests.add((side, clock)),
        );
        expect(find.text('100 games'), findsOneWidget);
        final dbButton = find.byTooltip('Build tree from ChessEver database');
        final local = find.byType(BuildTreeButton);
        Future<void> tapFilter(String label) async {
          await tester.tap(find.byTooltip(label));
          await tester.pump();
        }

        await tester.tap(dbButton);
        expect(requests.last, (null, null));
        await tapFilter('Classical');
        await tapFilter('Rapid');
        await tapFilter('As White');
        await tapFilter('As Black');
        for (final label in ['Rapid', 'As Black']) {
          final data = tester
              .getSemantics(find.bySemanticsLabel(label))
              .getSemanticsData();
          expect(data.flagsCollection.isToggled, Tristate.isTrue);
        }
        for (final label in ['Classical', 'As White']) {
          final data = tester
              .getSemantics(find.bySemanticsLabel(label))
              .getSemanticsData();
          expect(data.flagsCollection.isToggled, Tristate.isFalse);
        }
        await tester.tap(find.text('ChessEver database'));
        expect(requests.last, (GamebasePlayerColor.black, TimeControl.rapid));
        final selected = tester.widget<BuildTreeButton>(local);
        expect(selected.color, GamebasePlayerColor.black);
        expect(selected.timeControl, TimeControl.rapid);

        await tapFilter('Rapid');
        await tapFilter('As Black');
        await tester.tap(dbButton);
        expect(requests.last, (null, null));
        final cleared = tester.widget<BuildTreeButton>(local);
        expect(cleared.color, isNull);
        expect(cleared.timeControl, isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('normal Prep keeps its Opening trees filter dialog', (
    tester,
  ) async {
    await pumpTrees(tester, downloadedOnly: false);
    expect(find.text('Opening trees'), findsOneWidget);
    await tester.tap(find.byTooltip('Filter opening trees'));
    await tester.pumpAndSettle();
    expect(find.text('Tree filters'), findsOneWidget);
  });
}
