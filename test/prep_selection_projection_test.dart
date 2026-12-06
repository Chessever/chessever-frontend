import 'dart:collection';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:chessever2/screens/player_profile/widgets/player_games_selection.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _MeasuredGames extends ListBase<PrepGame> {
  _MeasuredGames(this.games);
  final List<PrepGame> games;
  int reads = 0;

  @override
  int get length => games.length;
  @override
  PrepGame operator [](int i) {
    reads++;
    return games[i];
  }

  @override
  set length(int value) => throw UnsupportedError('read-only fixture');
  @override
  void operator []=(int i, PrepGame value) =>
      throw UnsupportedError('read-only fixture');
}

class _Analysis extends PrepAnalysis {
  const _Analysis(List<PrepGame> games) : super(profileId: 'test', games: games);

  @override
  String? pgnOf(PrepGame game) => game.index == 0
      ? null
      : '''
[Event "Rated blitz game"]
[Date "2026.11.10"]
[White "${game.white}"]
[Black "${game.black}"]
[Result "1-0"]

1. e4 e5 1-0
''';
}

void main() {
  testWidgets('toggling a game does not rescan the full visible archive', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393 * 3, 852 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final games = _MeasuredGames([
      for (var i = 0; i < 3000; i++)
        PrepGame(
          index: i,
          rowId: i + 1,
          source: PrepSource.lichess,
          white: 'Prepared Player',
          black: 'Opponent $i',
          result: '1-0',
          plies: 2,
          event: 'Rated blitz game',
        ),
    ]);
    final analysis = _Analysis(games);
    final controller = PrepGamesController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gamesListViewModeProvider.overrideWithValue(
            GamesListViewMode.gamesCard,
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: PrepGamesTab(
                  analysis: analysis,
                  games: games,
                  filter: const PrepFilter(),
                  onFilterChanged: (_) {},
                  controller: controller,
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(games.reads, greaterThanOrEqualTo(games.length));
    final game = find.byKey(const ValueKey('prep_card_2'));
    expect(game, findsOneWidget);

    controller.chooseGames();
    await tester.pumpAndSettle();
    final neighbor = find.descendant(
      of: find.byKey(const ValueKey('prep_card_3')),
      matching: find.byType(PlayerGamesSelectableCard),
    );
    games.reads = 0;
    await tester.tap(game);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(games.reads, 0, reason: 'a selection-only frame reuses the list');
    final selectCircle = find.descendant(
      of: neighbor,
      matching: find.byTooltip('Select game'),
    );
    expect(selectCircle.hitTestable(), findsOneWidget);
    final target = tester.getRect(selectCircle);
    expect(target.width, greaterThanOrEqualTo(48));
    expect(target.height, greaterThanOrEqualTo(48));
    await tester.tapAt(target.topRight + const Offset(-7, 7));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    final deselectCircle = find.descendant(
      of: neighbor,
      matching: find.byTooltip('Deselect game'),
    );
    await tester.tapAt(
      tester.getTopRight(deselectCircle) + const Offset(-7, 7),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
  });
}
