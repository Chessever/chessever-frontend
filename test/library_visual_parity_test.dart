// Local deterministic fixtures, NOT live/historical games or installed-device proof.
// Run with --dart-define=PARITY_PREVIEW_DIR=<absolute path> to save real Flutter
// RepaintBoundary captures. Only the external contact-sheet labels differ.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/gamebase/collections/collection_search_query.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/liked_games/liked_games_provider.dart';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/collections/collections_screen.dart';
import 'package:chessever2/screens/for_you/discovery/likes_screen.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_game_cards.dart';
import 'package:chessever2/screens/my_likes/provider/my_likes_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dio/dio.dart';
import 'package:chessever2/widgets/quick_list_toggles.dart'
    show BoardViewToggleButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _out = String.fromEnvironment('PARITY_PREVIEW_DIR');
const _platformFonts = String.fromEnvironment('PARITY_PLATFORM_FONTS_DIR');
const _pgn = '''[Event "Local fixture cup"]
[White "Durarbayli, Vasif"]
[Black "Ganguly, S."]
[WhiteTitle "GM"]
[BlackTitle "GM"]
[WhiteElo "2633"]
[BlackElo "2652"]
[WhiteCountry "AZE"]
[BlackCountry "IND"]
[Date "2026.09.28"]
[ECO "C60"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0''';
const _fen =
    'r1bqkbnr/1ppp1ppp/p1n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 0 4';

CollectionGameCard fixtureCard(int n, {String? pgn}) => CollectionGameCard(
  id: 'fixture-game-$n',
  orderIndex: n,
  white: const CollectionPlayerSide(
    name: 'Durarbayli, Vasif',
    key: 'name:durarbayli, vasif',
    title: 'GM',
    fed: 'AZE',
    elo: 2633,
  ),
  black: CollectionPlayerSide(
    name: n == 1 ? 'Ganguly, S.' : 'Jumabayev, R.',
    key: n == 1 ? 'name:ganguly, s.' : 'name:jumabayev, r.',
    title: 'GM',
    fed: n == 1 ? 'IND' : 'KAZ',
    elo: n == 1 ? 2652 : 2621,
  ),
  result: '1-0',
  playedOn: DateTime(2026, 9, 28),
  event: 'Local fixture cup',
  roundTag: '$n',
  eco: 'C60',
  opening: 'Ruy Lopez',
  finalFen: _fen,
  lastMove: 'a7a6',
  hasAnnotations: true,
  pgn: pgn,
);
final _previews = [
  for (var n = 1; n <= 2; n++) CollectionGame.fromPreviewCard(fixtureCard(n))!,
];
final _saved = [
  for (var n = 1; n <= 2; n++)
    SavedAnalysis(
      id: 'fixture-like-$n',
      userId: 'fixture-viewer',
      folderId: 'fixture-likes',
      title: 'Local fixture $n',
      sourceGameId: 'fixture-game-$n',
      chessGame: ChessGame.fromPgn(
        'fixture-game-$n',
        n == 1
            ? _pgn
            : _pgn
                  .replaceAll('Ganguly, S.', 'Jumabayev, R.')
                  .replaceAll('IND', 'KAZ')
                  .replaceAll('2652', '2621'),
      ),
      analysisState: const {},
      variationComments: const {},
      lastViewedPosition: -1,
      tags: const ['Endgame'],
      isFavorite: false,
      createdAt: DateTime(2026, 9, 28),
      updatedAt: DateTime(2026, 9, 28),
    ),
];
const _players = [
  CollectionPlayer(
    key: 'name:durarbayli, vasif',
    name: 'Durarbayli, Vasif',
    title: 'GM',
    fed: 'AZE',
    bestElo: 2633,
    games: 2,
    wins: 2,
  ),
  CollectionPlayer(
    key: 'name:ganguly, s.',
    name: 'Ganguly, S.',
    title: 'GM',
    fed: 'IND',
    bestElo: 2652,
    games: 1,
    losses: 1,
  ),
  CollectionPlayer(
    key: 'name:jumabayev, r.',
    name: 'Jumabayev, R.',
    title: 'GM',
    fed: 'KAZ',
    bestElo: 2621,
    games: 1,
    losses: 1,
  ),
];

class _NavigationProbe extends NavigatorObserver {
  Route<dynamic>? lastPage;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    lastPage = route;
  }
}

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(bool paid) : super(SubscriptionState(isSubscribed: paid));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Favorites extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

class _Settings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _Engine extends AsyncNotifier<EngineSettings>
    implements EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Likes extends LikedGamesNotifier {
  @override
  Future<List<SavedAnalysis>> build() async => _saved;
}

class _Library extends Fake implements LibraryRepository {
  @override
  Future<void> ensureDefaultFolders() async {}
}

class _NoSpoilers extends EventNoSpoilersController {
  _NoSpoilers({required super.ref, required super.tourId});
  @override
  Future<void> load() async {
    state = const EventNoSpoilersState(enabled: false, isLoading: false);
  }
}

/// Models a SAFE METADATA contract. Current backend source gates this contract
/// for Free; the previews deliberately do not claim live backend readiness.
class _Collections extends CollectionsRepository {
  _Collections({
    required this.paid,
    this.freeCollection = false,
    this.denyMetadata = false,
  }) : super(
         GamebaseRepository(
           Dio(),
           baseUrl: 'http://localhost',
           apiKey: 'fixture-key',
         ),
       );
  final bool paid;
  final bool freeCollection;
  final bool denyMetadata;
  int contentReads = 0;
  Collection get detail => Collection(
    id: 'fixture-collection',
    slug: 'fixture-collection',
    kind: CollectionKind.book,
    title: 'Advanced',
    author: 'Local preview fixtures',
    gameCount: 2,
    access: freeCollection ? CollectionAccess.free : CollectionAccess.premium,
    contentLocked: !freeCollection && !paid,
    about: 'Representative local test data. Not historical games.',
  );
  @override
  Future<Collection> fetchCollection(String slug) async => detail;
  @override
  Future<List<CollectionGame>> fetchGames(String slug) async {
    if (denyMetadata) {
      throw const CollectionsRequestException(
        'Metadata gated',
        code: 'premium_required',
      );
    }
    return _previews;
  }

  @override
  Future<List<CollectionPlayer>> fetchPlayers(String slug) async {
    if (denyMetadata) {
      throw const CollectionsRequestException(
        'Metadata gated',
        code: 'premium_required',
      );
    }
    return _players;
  }

  @override
  Future<List<CollectionGame>> fetchPlayableGames(String slug) async {
    contentReads++;
    if (!paid && !freeCollection) {
      throw const CollectionsRequestException(
        'PGN gated',
        code: 'premium_required',
      );
    }
    return [
      for (var n = 1; n <= 2; n++)
        CollectionGame.fromCard(fixtureCard(n, pgn: _pgn))!,
    ];
  }

  @override
  Future<List<CollectionGame>> searchGames(
    String slug,
    CollectionSearchQuery query, {
    String? playerKey,
  }) async => [
    for (final g in await fetchGames(slug))
      if ((playerKey == null || g.card.involves(playerKey)) &&
          (query.text.isEmpty ||
              '${g.card.white.name} ${g.card.black.name}'
                  .toLowerCase()
                  .contains(query.text.toLowerCase())) &&
          (query.eco.isEmpty || g.card.eco == query.eco) &&
          (query.result.isEmpty || g.card.result == query.result))
        g,
  ];
  @override
  Future<List<CollectionOpening>> fetchOpenings({String? slug}) async =>
      const [];
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget screen,
  bool paid, {
  bool light = false,
  GamesListViewMode mode = GamesListViewMode.gamesCard,
  _Collections? repo,
  NavigatorObserver? observer,
  // Whether the My Likes view was derived with every like past the free
  // window. Defaults to the tier; set apart from it to stand in for a view
  // read before the entitlement has re-derived it.
  bool? likesLocked,
  bool? premium,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  final likes = buildMyLikesData(
    matches: _saved,
    totalLiked: 2,
    window: (likesLocked ?? !paid) ? <String>{} : null,
  );
  final container = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWithValue(null),
      favoriteEventsProvider.overrideWith(_Favorites.new),
      subscriptionProvider.overrideWith((ref) => _Subscription(paid)),
      if (premium != null) premiumAccessProvider.overrideWithValue(premium),
      collectionsRepositoryProvider.overrideWithValue(
        repo ?? _Collections(paid: paid),
      ),
      libraryRepositoryProvider.overrideWithValue(_Library()),
      boardSettingsProviderNew.overrideWith(_Settings.new),
      engineSettingsProviderNew.overrideWith(_Engine.new),
      gamesListViewModeProvider.overrideWithValue(mode),
      eventNoSpoilersProvider.overrideWith(
        (ref, id) => _NoSpoilers(ref: ref, tourId: id),
      ),
      gameCardEvalCacheOnlyProvider.overrideWith(
        (ref, fen) async => CloudEval(
          fen: fen,
          knodes: 0,
          depth: 0,
          pvs: const [],
          requestedMultiPv: 1,
        ),
      ),
      likedGamesProvider.overrideWith(_Likes.new),
      myLikesViewProvider.overrideWith((ref) async => likes),
      myLikesTagCountsProvider.overrideWith(
        (ref) async => const {'Endgame': 2},
      ),
      playerPhotoProvider.overrideWith((ref, id) async => null),
      mostLikedProvider.overrideWith(
        (ref, query) async => MostLikedResult.ranked([
          for (var n = 0; n < _previews.length; n++)
            MostLikedEntry(
              rank: n + 1,
              likes: 12 - n * 3,
              game: _previews[n].game,
              eventName: 'Local fixture cup',
            ),
        ]),
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: const ValueKey('capture'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorObservers: [if (observer != null) observer],
          theme: (light ? AppTheme.lightTheme : AppTheme.darkTheme).copyWith(
            textTheme: (light ? AppTheme.lightTheme : AppTheme.darkTheme)
                .textTheme
                .apply(fontFamily: 'InterDisplay'),
            primaryTextTheme: (light ? AppTheme.lightTheme : AppTheme.darkTheme)
                .primaryTextTheme
                .apply(fontFamily: 'InterDisplay'),
          ),
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return screen;
            },
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  if (screen is CollectionScreen) {
    for (var n = 0; n < mode.index; n++) {
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == BoardViewToggleButton.label,
        ),
      );
      await _settle(tester);
    }
    final list = find.byType(DiscoveryGameList);
    if (list.evaluate().isNotEmpty) {
      expect(tester.widget<DiscoveryGameList>(list.first).viewMode, mode);
    }
  }
  return container;
}

Future<void> _settle(WidgetTester tester) async {
  for (var n = 0; n < 6; n++) {
    // Asset/image codecs use the real event loop, not FakeAsync's clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 160));
  }
}

Future<void> _selectWeek(WidgetTester tester) async {
  tester
      .widget<DiscoverySegments<MostLikedPeriod>>(
        find.byType(DiscoverySegments<MostLikedPeriod>),
      )
      .onSelect(MostLikedPeriod.week);
  await _settle(tester);
  final c = ProviderScope.containerOf(tester.element(find.byType(LikesScreen)));
  expect(c.read(mostLikedPeriodProvider), MostLikedPeriod.week);
}

Future<void> _close(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
  container.dispose();
}



Future<Uint8List> _capture(WidgetTester tester, String name) async {
  final render = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  final bytes = await tester.runAsync(() async {
    final image = await render.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final bytes = data!.buffer.asUint8List();
    if (_out.isNotEmpty) {
      await Directory(_out).create(recursive: true);
      await File('$_out/$name.png').writeAsBytes(bytes);
    }
    return bytes;
  });
  return bytes!;
}




