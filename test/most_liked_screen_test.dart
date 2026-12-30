import 'package:flutter/services.dart';
import 'package:chessever2/screens/library/miniatures/miniature_game_launcher.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/my_likes/my_likes_screen.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/repository/liked_games/liked_games_provider.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';
import 'package:chessever2/screens/for_you/discovery/most_liked_screen.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/most_liked_controls.dart'
    show isFreeLikedGame;
import 'package:chessever2/screens/my_likes/provider/my_likes_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/grid_game_card_wrapper_widget.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ---------------------------------------------------------------- doubles

class _Favorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [
    FavoritePlayer(
      id: 'f1',
      userId: 'u1',
      fideId: '1000',
      playerName: 'White0, Player',
      metadata: const {},
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ];

  @override
  Future<void> removeFavorite(
    String playerName, {
    String? fideId,
    String? memorialSourceIdentity,
  }) async {
    state = AsyncData([
      for (final f in state.requireValue)
        if (f.fideId != fideId) f,
    ]);
  }
}

final _savedLike = SavedAnalysis(
  id: 'saved-1',
  userId: 'u1',
  title: 'A saved game',
  chessGame: ChessGame.fromPgn(
    'saved-1',
    '[White "White0, Player"]\n[Black "Black0, Player"]\n[Result "1-0"]\n\n1. e4 e5 1-0',
  ),
  analysisState: const {},
  variationComments: const {},
  lastViewedPosition: -1,
  tags: const [],
  isFavorite: false,
  createdAt: DateTime(2026, 9, 29),
  updatedAt: DateTime(2026, 9, 29),
);

class _EmptyLikes extends LikedGamesNotifier {
  @override
  Future<List<SavedAnalysis>> build() async => const [];
}

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(bool subscribed)
    : super(SubscriptionState(isSubscribed: subscribed));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _EngineSettings extends AsyncNotifier<EngineSettings>
    implements EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _NoSpoilers extends EventNoSpoilersController {
  _NoSpoilers({required super.ref, required super.tourId});

  @override
  Future<void> load() async {
    state = const EventNoSpoilersState(enabled: false, isLoading: false);
  }
}

CloudEval _eval(String fen) => CloudEval(
  fen: fen,
  knodes: 0,
  depth: 20,
  pvs: [Pv(moves: 'e2e4', cp: 40)],
  requestedMultiPv: 1,
);

const _fen = '6k1/5pp1/7p/3P4/1r6/6P1/5PKP/3R4 w - - 0 38';

PlayerCard _player(String name, int fide) => PlayerCard(
  name: name,
  federation: 'NOR',
  title: 'GM',
  rating: 2800,
  countryCode: 'NO',
  team: null,
  fideId: fide,
);

List<MostLikedEntry> _ranking(int n) => [
  for (var i = 0; i < n; i++)
    MostLikedEntry(
      rank: i + 1,
      likes: 500 - i * 10,
      game: GamesTourModel(
        gameId: 'g$i',
        whitePlayer: _player('White$i, Player', 1000 + i),
        blackPlayer: _player('Black$i, Player', 2000 + i),
        whiteTimeDisplay: '--:--',
        blackTimeDisplay: '--:--',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.whiteWins,
        roundId: 'round-1',
        tourId: 'tour-1',
        fen: _fen,
        lastMove: 'e2e4',
      ),
      eventName: 'Sinquefield Cup 2026',
    ),
];

// ---------------------------------------------------------------- pump

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required bool subscribed,
  List<MostLikedQuery>? queries,
  Widget home = const MostLikedScreen(),
  List<Override> extra = const [],
  Size size = const Size(390, 6000),
  double textScale = 1,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(
    overrides: [
      subscriptionProvider.overrideWith((ref) => _Subscription(subscribed)),
      playerPhotoProvider.overrideWith((ref, fideId) async => null),
      boardSettingsProviderNew.overrideWith(_BoardSettings.new),
      engineSettingsProviderNew.overrideWith(_EngineSettings.new),
      eventNoSpoilersProvider.overrideWith(
        (ref, tourId) => _NoSpoilers(ref: ref, tourId: tourId),
      ),
      gameCardEvalWithStockfishFallbackProvider.overrideWith(
        (ref, fen) async => _eval(fen),
      ),
      gameCardEvalCacheOnlyProvider.overrideWith(
        (ref, fen) async => _eval(fen),
      ),
      mostLikedProvider.overrideWith((ref, query) async {
        queries?.add(query);
        return MostLikedResult.ranked(_ranking(12));
      }),
      likedGamesProvider.overrideWith(_EmptyLikes.new),
      favoritePlayersProviderNew.overrideWith(_Favorites.new),
      myLikesViewProvider.overrideWith(
        (ref) async => const MyLikesData(
          sections: [],
          openableAnalyses: [],
          totalLiked: 0,
          visibleCount: 0,
        ),
      ),
      myLikesTagCountsProvider.overrideWith((ref) async => const {}),
      ...extra,
    ],
  );
  addTearDown(container.dispose);
  await _mount(
    tester,
    container,
    home,
    phone: Size(size.width, size.height > 2000 ? 844 : size.height),
    textScale: textScale,
    theme: theme,
  );
  return container;
}

Future<void> _mount(
  WidgetTester tester,
  ProviderContainer container,
  Widget home, {
  Size phone = const Size(390, 844),
  double textScale = 1,
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        routes: {
          '/scorecard_screen': (_) =>
              const Scaffold(body: Text('Scorecard destination')),
        },
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(size: phone, textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return home;
          },
        ),
      ),
    ),
  );
  await _settle(tester);
}

/// Long enough for a tab change: the pages ride PageSpring, which parks on
/// the page about half a second after the tap.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// Game cards leave a short timer behind, and the event-video cache they
/// start keeps a periodic one for as long as its container lives.
Future<void> _teardown(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
  container.dispose();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-publishable-key',
    );
  });

  testWidgets('My Likes grid player name uses the game paywall', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      subscribed: false,
      home: const Scaffold(body: MyLikesGamesPage()),
      extra: [
        myLikesViewProvider.overrideWith(
          (ref) async => buildMyLikesData(
            matches: [_savedLike],
            totalLiked: 1,
            window: null,
          ),
        ),
      ],
    );
    final card = find.byType(GridGameCardWrapperWidget).hitTestable().first;
    final name = find.descendant(
      of: card,
      matching: find.textContaining('White0', findRichText: true),
    );
    expect(name, findsOneWidget);
    await tester.tap(name);
    await _settle(tester);
    expect(find.text('Scorecard destination'), findsNothing);
    final prompt = find.text('Sign in to get Premium');
    expect(prompt, findsOneWidget);
    Navigator.of(tester.element(prompt)).pop();
    await _settle(tester);
    expect(find.byType(MyLikesGamesPage), findsOneWidget);
    await _teardown(tester, container);
  });

  testWidgets('Most Liked grid player name uses the game paywall', (
    tester,
  ) async {
    final container = await _pump(tester, subscribed: false);
    final card = find.byType(GridGameCardWrapperWidget).hitTestable().first;
    final name = find.descendant(
      of: card,
      matching: find.textContaining('White0', findRichText: true),
    );
    expect(name, findsOneWidget);
    await tester.tap(name);
    await _settle(tester);
    expect(find.text('Scorecard destination'), findsNothing);
    final prompt = find.text('Sign in to get Premium');
    expect(prompt, findsOneWidget);
    Navigator.of(tester.element(prompt)).pop();
    await _settle(tester);
    expect(find.byType(MostLikedScreen), findsOneWidget);
    await _teardown(tester, container);
  });

  testWidgets("The week's most liked game is free, the next one is not", (
    tester,
  ) async {
    final container = await _pump(tester, subscribed: false);
    final context = tester.element(find.byType(MostLikedScreen));
    final ranking = _ranking(2);
    expect(await isFreeLikedGame(context, ranking[0].game), isTrue);
    if (!context.mounted) return;
    expect(await isFreeLikedGame(context, ranking[1].game), isFalse);
    final second = find.byType(GridGameCardWrapperWidget).hitTestable().at(1);
    await tester.tapAt(tester.getCenter(second));
    await _settle(tester);
    expect(find.text('Sign in to get Premium'), findsOneWidget);
    Navigator.of(tester.element(find.text('Sign in to get Premium'))).pop();
    await _settle(tester);
    await _teardown(tester, container);
  });

  for (final date in [DateTime.now(), DateTime.utc(2020, 1, 1)]) {
    testWidgets('Miniatures requires access for game dated $date', (
      tester,
    ) async {
      final game = _ranking(1).first.game.copyWith(lastMoveTime: date);
      final container = await _pump(
        tester,
        subscribed: false,
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () => openMiniatureGame(
                context: context,
                ref: ref,
                games: [game],
                index: 0,
              ),
              child: const Text('Open miniature'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open miniature'));
      await _settle(tester);
      expect(find.text('Sign in to get Premium'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      Navigator.of(tester.element(find.text('Sign in to get Premium'))).pop();
      await _settle(tester);
      expect(tester.takeException(), isNull);
      await _teardown(tester, container);
    });
  }
}
