import 'dart:async';

import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/library/widgets/gamebase_search_game_card.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/screens/player_profile/tabs/player_events_tab.dart';
import 'package:chessever2/screens/player_profile/widgets/player_games_toolbar.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _EmptyFavoriteEvents extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => [];
}

class _RouteRecorder extends NavigatorObserver {
  final pushes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) pushes.add(route);
  }
}

class _FixtureArchive extends PrepAnalysis {
  const _FixtureArchive({required super.profileId, required super.games});

  @override
  String pgnOf(PrepGame game) =>
      '''[Event "${game.event}"]
[White "${game.white}"]
[Black "${game.black}"]
[Result "1-0"]

1. e4 e5 1-0''';
}

void main() {
  testWidgets(
    'a known account can open download options directly from Events',
    (tester) async {
      ResponsiveHelper.initFromSize(const Size(800, 600));
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PlayerEventsTab(
                fideId: 1503014,
                playerName: 'Magnus Carlsen',
                sourcePicker: Text('Mock source picker'),
                pool: PlayerPrepPool(
                  id: 'lichess:example',
                  account: PrepAccount(
                    source: PrepSource.lichess,
                    username: 'example',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Mock source picker'), findsOneWidget);
      expect(find.text('No games downloaded for this source'), findsOneWidget);
      expect(find.textContaining('Games tab'), findsNothing);
      expect(find.text('Tournament Statistics'), findsNothing);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Download'));
      await tester.pumpAndSettle();
      expect(find.text('example on Lichess'), findsOneWidget);
      expect(find.text('Time controls'), findsOneWidget);
      expect(find.text('Download').hitTestable(), findsOneWidget);

      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('No games downloaded for this source'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Download'), findsOneWidget);
    },
  );

  testWidgets('switches between a single account, an import and Combined', (
    tester,
  ) async {
    ResponsiveHelper.initFromSize(const Size(800, 600));
    const online = PrepAccount(
      source: PrepSource.lichess,
      username: 'example',
      gameCount: 1,
    );
    const imported = PrepAccount(
      source: PrepSource.manual,
      username: 'archive',
      gameCount: 1,
    );
    const profile = PrepProfile(
      id: 'profile-fixture',
      kind: PrepKind.opponent,
      name: 'Example',
      createdAtMs: 0,
      accounts: [online, imported],
    );
    final onlineGame = PrepGame(
      index: 1,
      source: PrepSource.lichess,
      white: 'A',
      black: 'B',
      result: '1-0',
      plies: 20,
      event: 'Rated blitz game',
      date: DateTime.utc(2026, 10, 4),
    );
    final importedGame = PrepGame(
      index: 2,
      source: PrepSource.manual,
      white: 'A',
      black: 'C',
      result: '1-0',
      plies: 20,
      event: 'City Open',
      eventDate: DateTime.utc(2026, 10, 3),
    );
    final pools = [
      PlayerPrepPool(id: online.key, account: online, profile: profile),
      PlayerPrepPool(id: imported.key, account: imported, profile: profile),
      const PlayerPrepPool(id: profileCombinedSource, profile: profile),
    ];
    final selection = ValueNotifier(pools.first);
    addTearDown(selection.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prepSourceAnalysisProvider.overrideWith(
            (ref, scope) async => _FixtureArchive(
              profileId: scope.profileId,
              games: switch (scope.accountKey) {
                final k? when k == online.key => [onlineGame],
                final k? when k == imported.key => [importedGame],
                null => [onlineGame, importedGame],
                _ => throw StateError('Unexpected account selection'),
              },
            ),
          ),
          gamebaseRepositoryProvider.overrideWith(
            (ref) =>
                throw StateError('Archive Events must not query ChessEver'),
          ),
          premiumAccessProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: selection,
              builder: (_, pool, _) => PlayerEventsTab(
                playerName: 'Example',
                pool: pool,
                sourcePicker: const Text('Source picker'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Play days'), findsOneWidget);
    expect(find.text('City Open'), findsNothing);
    final day = find.textContaining('October 4, 2026');
    final cards = find.byType(GamebaseSearchGameCard);
    await tester.tap(day);
    await tester.pumpAndSettle();
    expect(cards, findsOneWidget);

    selection.value = pools[1];
    await tester.pumpAndSettle();
    expect(find.text('City Open'), findsOneWidget);
    expect(find.text('Play days'), findsNothing);
    expect(cards, findsNothing);

    selection.value = pools[2];
    await tester.pumpAndSettle();
    expect(find.text('Source picker'), findsOneWidget);
    expect(find.text('Tournaments (1)'), findsOneWidget);
    expect(find.text('City Open'), findsOneWidget);
    expect(find.text('Play days'), findsOneWidget);
    expect(cards, findsNothing);
  });

  testWidgets('a play day expands and collapses inside Events', (tester) async {
    ResponsiveHelper.initFromSize(const Size(800, 600));
    const account = PrepAccount(
      source: PrepSource.lichess,
      username: 'example',
      gameCount: 3,
    );
    const profile = PrepProfile(
      id: 'play-days',
      kind: PrepKind.opponent,
      name: 'Example',
      createdAtMs: 0,
      accounts: [account],
    );
    final games = [
      for (final (i, day) in [4, 4, 3].indexed)
        PrepGame(
          index: i,
          rowId: i + 1,
          source: PrepSource.lichess,
          white: 'Example',
          black: 'Opponent $i',
          result: '1-0',
          plies: 2,
          event: 'Rated blitz game',
          date: DateTime.utc(2026, 10, day),
        ),
    ];
    final accessRequests = <String>[];
    final routes = _RouteRecorder();
    var grantAccess = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prepSourceAnalysisProvider.overrideWith(
            (ref, scope) async =>
                _FixtureArchive(profileId: scope.profileId, games: games),
          ),
          premiumAccessProvider.overrideWithValue(false),
          prepPremiumPromptProvider.overrideWithValue((
            context,
            feature, {
            required rewarded,
          }) async {
            accessRequests.add(feature);
            return grantAccess;
          }),
        ],
        child: MaterialApp(
          navigatorObservers: [routes],
          home: Scaffold(
            body: PlayerEventsTab(
              playerName: 'Example',
              pool: PlayerPrepPool(
                id: account.key,
                account: account,
                profile: profile,
              ),
              sourcePicker: const Text('Source picker'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final day = find.textContaining('October 4, 2026');
    final cards = find.byType(GamebaseSearchGameCard);
    expect(day, findsOneWidget);
    expect(cards, findsNothing);

    await tester.tap(day);
    await tester.pumpAndSettle();
    expect(cards, findsNothing);
    expect(accessRequests, ['prep_games']);

    grantAccess = true;
    await tester.tap(day);
    await tester.pumpAndSettle();
    expect(find.text('Source picker'), findsOneWidget);
    expect(
      tester
          .widgetList<GamebaseSearchGameCard>(cards)
          .map((c) => c.game.gameId),
      ['prep:play-days:1', 'prep:play-days:2'],
    );
    expect(routes.pushes, isEmpty);
    expect(find.textContaining('From downloaded games ·'), findsNothing);

    grantAccess = false;
    await tester.tap(cards.first);
    await tester.pumpAndSettle();
    expect(accessRequests, ['prep_games', 'prep_games', 'prep_games']);
    expect(find.text('Source picker'), findsOneWidget);

    await tester.tap(day);
    await tester.pumpAndSettle();
    expect(cards, findsNothing);

    grantAccess = true;
    await tester.tap(day);
    await tester.pumpAndSettle();
    final secondCard = cards.last;
    await tester.ensureVisible(secondCard);
    final routeContext = tester.element(secondCard);
    await tester.tap(secondCard);
    // Read the route's contract without mounting the full board.
    await tester.idle();
    final route = routes.pushes.single as MaterialPageRoute<void>;
    final board = route.builder(routeContext) as ChessBoardScreenNew;
    expect(board.currentIndex, 1);
    expect(board.games.map((game) => game.gameId), [
      'prep:play-days:1',
      'prep:play-days:2',
    ]);
    expect(board.showGamebaseButton, isFalse);
    expect(board.disableGamebaseOverlayByDefault, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'paginated ChessEver counts distinct loaded events, not raw server rows',
    (tester) async {
      ResponsiveHelper.initFromSize(const Size(800, 600));
      final lastPage = Completer<void>();
      final archiveStats = Completer<PlayerAnalytics?>();
      final requests = <int>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              if (!request.path.endsWith('/events')) {
                handler.resolve(
                  Response(
                    requestOptions: request,
                    statusCode: 200,
                    data: {
                      'status': 'ok',
                      'data': {
                        'games': <Object>[],
                        'metadata': {'hasMore': false},
                      },
                    },
                  ),
                );
                return;
              }
              final page = request.queryParameters['pageNumber'] as int;
              requests.add(page);
              if (page == 1) await lastPage.future;
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 200,
                  data: {
                    'status': 'ok',
                    'data': {
                      'events': [
                        {
                          'id': 'round-$page-1',
                          'event': 'Round 1: A - B',
                          'canonicalKey': 'example-cup',
                          'gameCount': 1,
                        },
                        {
                          'id': 'round-$page-2',
                          'event': 'Round 2: A - C',
                          'canonicalKey': 'example-cup',
                          'gameCount': 1,
                        },
                      ],
                      'metadata': {
                        'pageNumber': page,
                        'pageSize': 24,
                        'totalCount': 70,
                        'hasMore': page == 0,
                      },
                    },
                  },
                ),
              );
            },
          ),
        );
      addTearDown(dio.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            gamebaseRepositoryProvider.overrideWithValue(
              GamebaseRepository(
                dio,
                baseUrl: 'https://example.invalid',
                apiKey: 'test-only',
              ),
            ),
            twicPlayerIdProvider.overrideWith(
              (ref, key) async => 'player-fixture',
            ),
            twicPlayerStatsProvider.overrideWith(
              (ref, request) => archiveStats.future,
            ),
            playerEventCardProvider.overrideWith((ref, request) async => null),
            favoriteEventsProvider.overrideWith(_EmptyFavoriteEvents.new),
            eventFavoritePlayersProvider.overrideWith(
              (ref, eventId) async => const EventFavoritePlayers.empty(),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: PlayerEventsTab(
                playerName: 'Test Player',
                fideId: 1503014,
                dataSource: PlayerProfileDataSource.twic,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(requests, [0, 1]);
      expect(find.text('Events loaded'), findsOneWidget);
      expect(find.text('Games in list'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('70'), findsNothing);
      archiveStats.complete(
        const PlayerAnalytics(
          openingStats: [],
          colorStats: ColorStatistics(
            whiteGames: 10,
            whiteWins: 7,
            whiteDraws: 0,
            whiteLosses: 3,
            blackGames: 10,
            blackWins: 7,
            blackDraws: 0,
            blackLosses: 3,
          ),
          resultStats: ResultStatistics(
            totalGames: 20,
            wins: 14,
            draws: 0,
            losses: 6,
          ),
          recentForm: [],
          avgOpponentRating: 2500,
        ),
      );
      lastPage.complete();
      await tester.pumpAndSettle();
      expect(find.text('Events listed'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Games'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
      expect(find.text('Score'), findsOneWidget);
      expect(find.text('70.0%'), findsOneWidget);
      expect(find.text('Games in list'), findsNothing);
    },
  );

  testWidgets(
    "a downloaded source's Games list searches from the profile's header",
    (tester) async {
      ResponsiveHelper.initFromSize(const Size(800, 600));
      const online = PrepAccount(
        source: PrepSource.lichess,
        username: 'example',
        gameCount: 1,
      );
      const profile = PrepProfile(
        id: 'profile-fixture',
        kind: PrepKind.opponent,
        name: 'Example',
        createdAtMs: 0,
        accounts: [online],
      );
      final query = ValueNotifier('');
      addTearDown(query.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prepSourceAnalysisProvider.overrideWith(
              (ref, scope) async => _FixtureArchive(
                profileId: scope.profileId,
                games: [
                  PrepGame(
                    index: 1,
                    source: PrepSource.lichess,
                    white: 'A',
                    black: 'B',
                    result: '1-0',
                    plies: 20,
                    event: 'Rated blitz game',
                    date: DateTime.utc(2026, 10, 4),
                  ),
                ],
              ),
            ),
            premiumAccessProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PlayerPrepPoolBody(
                pool: PlayerPrepPool(
                  id: online.key,
                  account: online,
                  profile: profile,
                ),
                filter: const PrepFilter(),
                onFilterChanged: (_) {},
                fideId: 1,
                playerName: 'Example',
                games: true,
                search: query,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tab = tester.widget<PrepGamesTab>(find.byType(PrepGamesTab));
      expect(tab.search, same(query));
      // No second search row under the profile's: its floating button opens
      // the search in the header.
      expect(find.byType(PlayerGamesSearchBar), findsNothing);
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets('source tabs end in an Add segment, never a filter button', (tester) async {
    ResponsiveHelper.initFromSize(const Size(800, 600));
    var added = 0;
    int? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrepSourceTabs(
            tabs: const [
              (source: null, label: 'All sources'),
              (source: PrepSource.chessever, label: 'ChessEver'),
              (source: PrepSource.chesscom, label: 'Chess.com'),
            ],
            current: 0,
            onSelect: (i) => picked = i,
            onAdd: () => added++,
          ),
        ),
      ),
    );
    expect(find.text('All'), findsOneWidget);
    expect(find.byIcon(Icons.tune), findsNothing);
    await tester.tap(find.byTooltip('Add source'));
    await tester.pumpAndSettle();
    expect(added, 1);
    // Add runs, never selects.
    expect(picked, isNull);
    await tester.tap(find.byTooltip('Chess.com'));
    await tester.pumpAndSettle();
    expect(picked, 2);
  });
}
