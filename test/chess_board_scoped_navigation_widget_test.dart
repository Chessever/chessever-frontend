import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'dart:async';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/board_engine_lines_visibility_provider.dart';
import 'package:chessever2/providers/gamebase_overlay_settings_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/repository/local_storage/local_eval/local_eval_cache.dart';
import 'package:chessever2/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report_store.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/board_feature_teaching_store.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'swipable_walkthrough_dont_show': true,
    });
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-anon-key',
    );
    GameAnalysisReportStore.debugSetInstance(GameAnalysisReportStore.memory());
  });

  tearDownAll(GameAnalysisReportStore.debugResetInstance);

  testWidgets(
    'delayed player-list refresh keeps the swiped game and dropdown in sync',
    (tester) async {
      final tourOne = <Games>[
        _rawGame(
          id: 'tour-1-round-3',
          tourId: 'tour-1',
          round: 'round-3',
          board: 1,
        ),
        _rawGame(
          id: 'opened-game',
          tourId: 'tour-1',
          round: 'round-2',
          board: 1,
        ),
        _rawGame(
          id: 'tour-1-round-1',
          tourId: 'tour-1',
          round: 'round-1',
          board: 1,
        ),
      ];
      final otherTourGame = _rawGame(
        id: 'swiped-game',
        tourId: 'tour-2',
        round: 'round-4',
        board: 2,
      );
      final scopedPlayerGames = <GamesTourModel>[
        GamesTourModel.fromGame(tourOne[1]),
        GamesTourModel.fromGame(otherTourGame),
      ];

      final hydration = _DelayedGameRepository(
        _rawGame(
          id: 'opened-game',
          tourId: 'tour-1',
          round: 'round-2',
          board: 1,
          event: 'Hydrated event row',
        ),
      );
      final container = ProviderContainer(
        overrides: [
          boardFeatureTeachingTrackerProvider.overrideWith(
            (_) => BoardFeatureTeachingTracker(QuietBoardTeachingStore()),
          ),
          effectiveCountryProvider.overrideWithValue(
            const AsyncValue.loading(),
          ),
          gamesLocalStorage.overrideWith(
            (ref) => _FullCacheGamesLocalStorage(ref, {
              'tour-1': tourOne,
              'tour-2': [otherTourGame],
            }),
          ),
          gameRepositoryProvider.overrideWithValue(hydration),
          gamebaseRepositoryProvider.overrideWithValue(
            _FakeGamebaseRepository(),
          ),
          gameStreamRepositoryProvider.overrideWithValue(
            _FakeGameStreamRepository(),
          ),
          localEvalCacheProvider.overrideWith(_FakeLocalEvalCache.new),
          boardEngineLinesVisibleProvider.overrideWith(_VisibleBoardLines.new),
          engineSettingsProviderNew.overrideWith(
            _FakeEngineSettingsNotifier.new,
          ),
          gamebaseOverlayEnabledProvider.overrideWith(
            _FakeGamebaseOverlayNotifier.new,
          ),
          eventNoSpoilersProvider.overrideWith(
            (ref, tourId) =>
                _FakeEventNoSpoilersController(ref: ref, tourId: tourId),
          ),
          chessBoardPersistenceEnabledProvider.overrideWithValue(false),
        ],
      );
      addTearDown(container.dispose);

      final launch = container
          .read(gameCardWrapperProvider)
          .debugBeginBoardNavigation(
            orderedGames: scopedPlayerGames,
            gameIndex: 0,
            viewSource: ChessboardView.favScorecard,
          );
      final positionSnapshot = SavedAnalysisData(
        chessGame: ChessGame.fromPgn(
          scopedPlayerGames.first.gameId,
          scopedPlayerGames.first.pgn!,
        ),
        variationComments: const {},
        movePointer: const [0],
        isBoardFlipped: false,
        lastViewedPosition: 0,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              extensions: const [AppColors.dark],
            ),
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return expandingChessBoardScreenForTesting(
                  initialGames: launch.immediateGames,
                  initialIndex: launch.immediateIndex,
                  expandedNavigation: launch.expanded,
                  viewSource: ChessboardView.favScorecard,
                  savedAnalysisData: positionSnapshot,
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.runAsync(
        () => hydration.requested.future.timeout(const Duration(seconds: 2)),
      );

      final pages = find.byKey(boardGamesPageViewTestKey);
      expect(pages, findsOneWidget);
      await tester.drag(pages, const Offset(-700, 0));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      PageView pageView = tester.widget<PageView>(pages);
      expect(pageView.controller!.page, 1);
      expect(container.read(currentlyVisiblePageIndexProvider), 1);

      hydration.release.complete();
      await tester.runAsync(
        () => launch.expanded.timeout(const Duration(seconds: 3)),
      );
      await tester.pump();
      await tester.pump();

      final board = tester.widget<ChessBoardScreenNew>(
        find.byType(ChessBoardScreenNew),
      );
      expect(board.games.map((game) => game.gameId), [
        'opened-game',
        'swiped-game',
      ], reason: 'the board must retain the player-scoped swipe collection');
      expect(board.viewSource, ChessboardView.favScorecard);
      expect(
        board.savedAnalysisData,
        isNull,
        reason:
            'the entry position belongs to the opened game, not the sibling',
      );

      pageView = tester.widget<PageView>(pages);
      expect(pageView.controller!.page, 1);
      expect(container.read(currentlyVisiblePageIndexProvider), 1);

      // Not a tap: the first swipe's hint may lie over the selector.
      final selector = find.descendant(
        of: find.byKey(e2eKey(E2eIds.boardGameSelector)).first,
        matching: find.byType(GestureDetector),
      );
      tester.widget<GestureDetector>(selector.first).onTap!();
      await tester.pump(const Duration(milliseconds: 300));

      final dropdown = boardGameDropdownSnapshotForTesting(
        tester.widget(find.byKey(boardGameDropdownContentTestKey)),
      );
      expect(dropdown.gameIds, ['opened-game', 'swiped-game']);
      expect(dropdown.currentIndex, 1);
      expect(dropdown.selectedGameId, 'swiped-game');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
    },
  );
}

Games _rawGame({
  required String id,
  required String tourId,
  required String round,
  required int board,
  String event = 'Scoped games',
}) {
  return Games(
    id: id,
    roundId: round,
    roundSlug: round,
    tourId: tourId,
    tourSlug: tourId,
    players: [
      _player(name: 'White $id', fideId: board * 2 + 1),
      _player(name: 'Black $id', fideId: board * 2 + 2),
    ],
    boardNr: board,
    status: '1-0',
    lastMove: 'e7e5',
    pgn:
        '''
[Event "$event"]
[White "White $id"]
[Black "Black $id"]
[Result "1-0"]

1. e4 e5 1-0
''',
  );
}

Player _player({required String name, required int fideId}) {
  return Player(
    name: name,
    title: 'GM',
    rating: 2700,
    fideId: fideId,
    fed: 'USA',
    clock: 0,
    team: '',
  );
}

class _DelayedGameRepository extends GameRepository {
  _DelayedGameRepository(this.latest);

  final Games latest;
  final requested = Completer<void>();
  final release = Completer<void>();

  @override
  Future<Games> getGameWithPGN(String gameId) async {
    if (!requested.isCompleted) requested.complete();
    await release.future;
    return latest;
  }

  @override
  Future<String?> getGamePgn(String gameId) async => latest.pgn;
}

class _FullCacheGamesLocalStorage extends GamesLocalStorage {
  _FullCacheGamesLocalStorage(super.ref, this.byTour);

  final Map<String, List<Games>> byTour;

  @override
  Future<List<Games>> getCachedGames(String tourId) async =>
      byTour[tourId] ?? const [];

  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
    bool rethrowErrors = false,
  }) async => byTour[tourId] ?? const [];
}

class _FakeGamebaseRepository extends GamebaseRepository {
  _FakeGamebaseRepository()
    : super(Dio(), baseUrl: 'http://localhost', apiKey: 'test');

  @override
  Future<GamebaseGameWithPgn?> getGameWithPgn(String id) async => null;

  @override
  Future<CloudEval?> getEvalByFen(String fen) async => null;

  @override
  Future<GamebaseResponse> getMoveAggregates({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) async => const GamebaseResponse(
    status: 'success',
    data: GamebaseData(moves: []),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeGameStreamRepository extends GameStreamRepository {
  @override
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) =>
      const Stream.empty();

  @override
  Stream<String?> subscribeToPgn(String gameId) => const Stream.empty();

  @override
  Stream<String?> subscribeToLastMove(String gameId) => const Stream.empty();

  @override
  Stream<String?> subscribeToFen(String gameId) => const Stream.empty();

  @override
  Stream<String?> subscribeToStatus(String gameId) => const Stream.empty();
}

class _VisibleBoardLines extends BoardEngineLinesVisibleNotifier {
  @override
  Future<bool> build() async => true;
}

class _FakeEngineSettingsNotifier extends AsyncNotifier<EngineSettings>
    implements EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineAnalysis: false, showEngineGauge: false);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeGamebaseOverlayNotifier extends GamebaseOverlayEnabledNotifier {
  @override
  Future<bool> build() async => false;

  @override
  Future<void> setEnabled(bool enabled) async {
    state = AsyncValue.data(enabled);
  }

  @override
  Future<void> toggle() => setEnabled(!(state.valueOrNull ?? false));
}

class _FakeEventNoSpoilersController extends EventNoSpoilersController {
  _FakeEventNoSpoilersController({required super.ref, required super.tourId});

  @override
  Future<void> load() async {
    state = const EventNoSpoilersState(enabled: false, isLoading: false);
  }
}

class _FakeLocalEvalCache extends LocalEvalCache {
  _FakeLocalEvalCache(super.ref);

  @override
  Future<CloudEval?> fetch(
    String fen, {
    int? multiPV,
    int minDepth = 0,
  }) async => null;

  @override
  Future<void> save(String fen, CloudEval eval, {int? multiPV}) async {}
}
