import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/screens/standings/performance/performance_top.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/score_card_screen.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  PlayerStandingModel player({
    required String name,
    int? fideId,
    String? gamebasePlayerId,
  }) {
    return PlayerStandingModel(
      countryCode: 'AZE',
      name: name,
      score: 2500,
      scoreChange: 0,
      matchScore: '0 / 0',
      fideId: fideId,
      gamebasePlayerId: gamebasePlayerId,
    );
  }

  testWidgets('a headline is never cut by larger text', (tester) async {
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const first = 'Half a point off the lead,';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.3,
              maxScaleFactor: 1.3,
              child: const Align(
                child: SizedBox(
                  // Room for the sentence at the smallest size drawn.
                  width: 450,
                  child: PerformanceHeadlineText(
                    headline: PerformanceHeadline(
                      [first],
                      ['five rounds to go'],
                    ),
                    tone: Colors.white,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    final line = tester.renderObject<RenderParagraph>(find.text(first));
    expect(line.didExceedMaxLines, isFalse);
  });

  group('score card swipe navigation', () {
    test('event player games keep their filtered board navigation list', () {
      final context = scoreCardGameNavigationContext(hasEventContext: true);
      expect(context.viewSource, ChessboardView.tour);
      expect(context.listPolicy, BoardNavigationListPolicy.preserve);
    });

    test('global player games keep their filtered board navigation list', () {
      final context = scoreCardGameNavigationContext(hasEventContext: false);
      expect(context.viewSource, ChessboardView.favScorecard);
      expect(context.listPolicy, BoardNavigationListPolicy.preserve);
    });

    test('selects adjacent players in standings order', () {
      final players = [
        player(name: 'First, Player', fideId: 1),
        player(name: 'Second, Player', fideId: 2),
        player(name: 'Third, Player', fideId: 3),
      ];

      expect(
        adjacentScoreCardPlayerForSwipe(
          players: players,
          selectedPlayer: players[1],
          direction: ScoreCardSwipeDirection.previous,
        ),
        players[0],
      );
      expect(
        adjacentScoreCardPlayerForSwipe(
          players: players,
          selectedPlayer: players[1],
          direction: ScoreCardSwipeDirection.next,
        ),
        players[2],
      );
    });

    test('does not wrap past the first or last player', () {
      final players = [
        player(name: 'First, Player', fideId: 1),
        player(name: 'Second, Player', fideId: 2),
      ];

      expect(
        adjacentScoreCardPlayerForSwipe(
          players: players,
          selectedPlayer: players.first,
          direction: ScoreCardSwipeDirection.previous,
        ),
        isNull,
      );
      expect(
        adjacentScoreCardPlayerForSwipe(
          players: players,
          selectedPlayer: players.last,
          direction: ScoreCardSwipeDirection.next,
        ),
        isNull,
      );
    });

    test('matches equivalent selected player by fide id before name', () {
      final players = [
        player(name: 'Displayed, Name', fideId: 42),
        player(name: 'Other, Player', fideId: 43),
      ];
      final selected = player(name: 'Slightly Different, Name', fideId: 42);

      expect(findScoreCardPlayerIndex(players, selected), 0);
    });

    test('opponent tap reuses the event standings entry', () {
      final players = [
        player(name: 'Pourkashiyan, Atousa', fideId: 12501049),
        player(name: 'Displayed Differently', fideId: 2012782),
      ];

      final target = scoreCardOpponentTarget(
        players: players,
        name: 'Yip, Carissa',
        fideId: 2012782,
        countryCode: 'USA',
        title: 'GM',
        rating: 2504,
      );

      expect(target, same(players[1]));
    });

    test('opponent tap falls back to the game row when off the standings', () {
      final target = scoreCardOpponentTarget(
        players: const [],
        name: 'Pourkashiyan, Atousa',
        fideId: 12501049,
        gamebasePlayerId: 'player-42',
        countryCode: 'USA',
        title: 'WGM',
        rating: 2308,
        team: 'Team A',
      );

      expect(target.name, 'Pourkashiyan, Atousa');
      expect(target.fideId, 12501049);
      expect(target.gamebasePlayerId, 'player-42');
      expect(target.countryCode, 'USA');
      expect(target.title, 'WGM');
      expect(target.score, 2308);
      expect(target.team, 'Team A');
    });

    test('opponent tap matches on name when no fide id is available', () {
      final players = [player(name: 'Carlsen, Magnus')];

      final target = scoreCardOpponentTarget(
        players: players,
        name: '  carlsen, magnus ',
        countryCode: 'NOR',
        title: 'GM',
        rating: 2839,
      );

      expect(target, same(players.first));
    });

    testWidgets('players swiped faster than the headline fades', (
      tester,
    ) async {
      final story = PerformanceStory(
        player: 'Second, Player',
        playerTitle: null,
        federation: 'AZE',
        games: const [],
        event: null,
        score: null,
        scoreGames: null,
        performance: null,
        ratingDiff: null,
        rating: 2500,
      );
      for (final loading in [true, false, true, false, true]) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: ThemeData.dark().copyWith(
                extensions: const [AppColors.dark],
              ),
              home: Builder(
                builder: (context) {
                  ResponsiveHelper.init(context);
                  return Material(
                    child: PerformanceHero(
                      story: story,
                      initials: 'SP',
                      loading: loading,
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
    });
  });
}
