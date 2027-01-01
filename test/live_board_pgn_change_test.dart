import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/country_dropdown_provider.dart';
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
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report_store.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/services/linked_game_board.dart';
import 'package:chessever2/services/pip_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/board_feature_teaching_store.dart';

const _moves = ['1. e4 e5', '1. d4 d5', '1. c4 c5'];
const _lastUci = ['e7e5', 'd7d5', 'c7c5'];
const _fens = [
  'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq e6 0 2',
  'rnbqkbnr/ppp1pppp/8/3p4/3P4/8/PPP1PPPP/RNBQKBNR w KQkq d6 0 2',
  'rnbqkbnr/pp1ppppp/8/2p5/2P5/8/PP1PPPPP/RNBQKBNR w KQkq c6 0 2',
];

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

  Future<(ProviderContainer, _FakeGameStreamRepository, List<GamesTourModel>)>
  boot(
    WidgetTester tester, {
    int? linkedMove,
    Completer<void>? movesHeld,
    Completer<CloudEval>? evalHeld,
  }) async {
    final raws = List<Games>.generate(
      3,
      (i) => _rawGame(id: 'game-$i', tourId: 'tour-1', board: i),
    );
    final games = [
      for (final raw in raws)
        // Without its moves the board reads them (held) itself. Finished: only
        // such a game is sent back to its start.
        movesHeld == null
            ? GamesTourModel.fromGame(raw)
            : GamesTourModel.fromGame(
                raw,
              ).copyWith(pgn: '', gameStatus: GameStatus.whiteWins),
    ];
    final stream = _FakeGameStreamRepository();
    final container = ProviderContainer(
      overrides: [
        boardFeatureTeachingTrackerProvider.overrideWith(
          (_) => BoardFeatureTeachingTracker(QuietBoardTeachingStore()),
        ),
        effectiveCountryProvider.overrideWithValue(const AsyncValue.loading()),
        gamesLocalStorage.overrideWith(
          (ref) => _FullCacheGamesLocalStorage(ref, {'tour-1': raws}),
        ),
        gameRepositoryProvider.overrideWithValue(
          _ImmediateGameRepository({
            for (final g in raws) g.id: g,
          }, hold: movesHeld),
        ),
        gamebaseRepositoryProvider.overrideWithValue(_FakeGamebaseRepository()),
        gameStreamRepositoryProvider.overrideWithValue(stream),
        localEvalCacheProvider.overrideWith(_FakeLocalEvalCache.new),
        if (evalHeld != null)
          cascadeEvalProviderForBoard.overrideWith((_, _) => evalHeld.future),
        engineSettingsProviderNew.overrideWith(_FakeEngineSettingsNotifier.new),
        boardEngineLinesVisibleProvider.overrideWith(_VisibleBoardLines.new),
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
    container.read(liveStreamHoldsProvider.notifier).hold(streams: false);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(extensions: const [AppColors.dark]),
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return ChessBoardScreenNew(
                currentIndex: 0,
                games: games,
                initialMoveIndexByGameId: linkedMove == null
                    ? null
                    : {'game-0': linkedMove},
                viewSource: ChessboardView.tour,
              );
            },
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return (container, stream, games);
  }

  List<String> mainline(ProviderContainer c, ChessBoardProviderParams params) =>
      [
        for (final move
            in c
                .read(chessBoardScreenProviderNew(params))
                .requireValue
                .analysisState
                .game!
                .mainline)
          move.san,
      ];

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> live(
    WidgetTester tester,
    _FakeGameStreamRepository stream,
    String movesText,
    String lastUci, {
    String result = '*',
  }) async {
    stream.controllers['game-0']?.add({
      'id': 'game-0',
      'pgn':
          '[Event "Live PGN change"]\n[Result "$result"]\n\n'
          '$movesText $result',
      'fen': null,
      'last_move': lastUci,
      'status': result,
    });
    await settle(tester);
  }

  testWidgets(
    'a live row that moves before its PGN leaves board moves and notation working',
    (tester) async {
      final (c, stream, games) = await boot(tester);
      final params = ChessBoardProviderParams(game: games[0], index: 0);
      final notifier = c.read(chessBoardScreenProviderNew(params).notifier);

      // FEN/last_move reach the next ply while the PGN column is unchanged.
      stream.controllers['game-0']!.add({
        'id': 'game-0',
        'pgn': games[0].pgn,
        'fen': 'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2',
        'last_move': 'g1f3',
        'status': '*',
      });
      await settle(tester);
      expect(mainline(c, params), ['e4', 'e5', 'Nf3']);

      // The reader branches off move 1...e5. This used to land on a detached
      // navigator parked on the start position and be dropped as out of sync.
      notifier.goToMovePointer([1]);
      notifier.onAnalysisMove(NormalMove.fromUci('b1c3'));
      await tester.pump(const Duration(milliseconds: 50));
      final afterMove = c
          .read(chessBoardScreenProviderNew(params))
          .requireValue;
      expect(afterMove.analysisState.position.fen, contains('2N5'));
      expect(
        afterMove.analysisState.game!.mainline[1].variations?.single.single.san,
        'Nc3',
      );

      // The next broadcast move still reaches the notation.
      await live(tester, stream, '1. e4 e5 2. Nf3 Nc6', 'b8c6');
      expect(mainline(c, params), ['e4', 'e5', 'Nf3', 'Nc6']);
      expect(
        c
            .read(chessBoardScreenProviderNew(params))
            .requireValue
            .analysisState
            .position
            .fen,
        contains('2N5'),
        reason: 'the reader stays on their own branch',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      c.dispose();
    },
  );

  testWidgets('a live game opened on a linked move is live again after a swipe '
      'away and back', (tester) async {
    final (c, stream, games) = await boot(tester, linkedMove: 0);
    final params = ChessBoardProviderParams(game: games[0], index: 0);
    int? shown() => c
        .read(chessBoardScreenProviderNew(params))
        .valueOrNull
        ?.analysisState
        .currentMoveIndex;
    expect(shown(), 0, reason: 'the link');

    final pages = find.byKey(boardGamesPageViewTestKey);
    Future<void> show(int page) async {
      tester.widget<PageView>(pages).controller!.jumpToPage(page);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    // The neighbour stays loaded; two boards away this one is disposed.
    await show(2);
    expect(c.exists(chessBoardScreenProviderNew(params)), isFalse);
    await show(0);
    expect(shown(), 1);
    await live(tester, stream, '1. e4 e5 2. Nf3', 'g1f3');
    expect(shown(), 2, reason: 'following');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
    c.dispose();
  });

  testWidgets('the board a link replaces does not move the game off the linked '
      'move when its moves land late', (tester) async {
    final hold = Completer<void>();
    final (c, _, games) = await boot(tester, movesHeld: hold);
    final linked = ChessBoardProviderParams(
      game: games[0],
      index: 0,
      initialMoveIndex: 0,
    );
    await seekRetainedLinkedGame(c, linked);
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    unawaited(
      navigator.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => ChessBoardScreenNew(
            currentIndex: 0,
            games: [games[0]],
            initialMoveIndexByGameId: const {'game-0': 0},
            viewSource: ChessboardView.tour,
          ),
        ),
        (_) => false,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(ChessBoardScreenNew), findsNWidgets(2));
    hold.complete();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(find.byType(ChessBoardScreenNew), findsOneWidget);
    expect(
      c
          .read(chessBoardScreenProviderNew(linked))
          .requireValue
          .analysisState
          .currentMoveIndex,
      0,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
    c.dispose();
  });

  testWidgets('a reader who went back stays there when the game ends', (
    tester,
  ) async {
    for (final (pointer, index) in [
      (const [1], 1),
      (const <int>[], -1),
    ]) {
      final (c, stream, games) = await boot(tester);
      final params = ChessBoardProviderParams(game: games[0], index: 0);
      ChessBoardStateNew board() =>
          c.read(chessBoardScreenProviderNew(params)).requireValue;
      await live(tester, stream, '1. e4 e5 2. Nf3 Nc6', 'b8c6');
      expect(board().analysisState.currentMoveIndex, 3, reason: 'following');

      c.read(chessBoardScreenProviderNew(params).notifier).goToMovePointer(
        pointer,
      );
      await settle(tester);
      await live(tester, stream, '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6', 'a7a6');
      expect(board().analysisState.currentMoveIndex, index);
      await live(
        tester,
        stream,
        '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4',
        'b5a4',
        result: '1-0',
      );
      expect(board().game.gameStatus, GameStatus.whiteWins);
      expect(mainline(c, params), hasLength(7));
      expect(board().analysisState.currentMoveIndex, index);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      c.dispose();
    }
  });

  testWidgets(
    'a broadcast correction swaps the move instead of resetting the board',
    (tester) async {
      final (c, stream, games) = await boot(tester);
      final params = ChessBoardProviderParams(game: games[0], index: 0);

      await live(tester, stream, '1. e4 e5 2. Nf3', 'g1f3');
      await live(tester, stream, '1. e4 e5 2. Nc3', 'b1c3');
      var board = c.read(chessBoardScreenProviderNew(params)).requireValue;
      expect(mainline(c, params), ['e4', 'e5', 'Nc3']);
      expect(board.analysisState.movePointer, [2]);
      expect(board.analysisState.position.fen, contains('2N5'));

      await live(tester, stream, '1. e4 e5 2. Nc3 Nf6', 'g8f6');
      board = c.read(chessBoardScreenProviderNew(params)).requireValue;
      expect(mainline(c, params), ['e4', 'e5', 'Nc3', 'Nf6']);
      expect(board.analysisState.movePointer, [3], reason: 'still following');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      c.dispose();
    },
  );

  testWidgets('an evaluation that answers after the board was left is dropped', (
    tester,
  ) async {
    final held = Completer<CloudEval>();
    final (c, _, _) = await boot(tester, evalHeld: held);

    await tester.pumpWidget(const SizedBox.shrink());
    c.dispose();
    held.complete(
      CloudEval(fen: _fens.first, knodes: 1, depth: 20, pvs: const []),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  // Last: it leaves a reader signed in.
  test('the floating board asks for its game without the reader\'s login, which '
      'ends after an hour with nothing to renew it', () async {
    await Supabase.instance.client.auth.recoverSession(
      jsonEncode(
        Session(
          accessToken: 'login-of-an-hour',
          tokenType: 'bearer',
          expiresIn: 3600,
          user: const User(
            id: 'reader',
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-01-01T00:00:00Z',
          ),
        ).toJson(),
      ),
    );
    dotenv.testLoad(
      fileInput: 'SUPABASE_URL=https://live\nSUPABASE_ANON_KEY=guest',
    );
    final sent = <Object?>[];
    const channel = MethodChannel('com.chessever/pip');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await PipService.instance.setActiveGame({'gameId': 'live'});
    await PipService.instance.updatePosition({'gameId': 'live'});

    expect(sent, hasLength(2));
    expect('$sent', contains('supabaseAnonKey: guest'));
    expect('$sent', isNot(contains('login-of-an-hour')));
  });
}

Games _rawGame({
  required String id,
  required String tourId,
  required int board,
}) {
  return Games(
    id: id,
    roundId: 'round-1',
    roundSlug: 'round-1',
    tourId: tourId,
    tourSlug: tourId,
    players: [
      _player(name: 'White $id', fideId: board * 2 + 1),
      _player(name: 'Black $id', fideId: board * 2 + 2),
    ],
    boardNr: board,
    status: '*',
    lastMove: _lastUci[board % 3],
    fen: _fens[board % 3],
    pgn:
        '''
[Event "Live PGN change"]
[White "White $id"]
[Black "Black $id"]
[Result "*"]

${_moves[board % 3]} *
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

class _ImmediateGameRepository extends GameRepository {
  _ImmediateGameRepository(this.games, {this.hold});

  final Completer<void>? hold;

  final Map<String, Games> games;

  @override
  Future<Games> getGameWithPGN(String gameId) async {
    await hold?.future;
    return games[gameId]!;
  }

  @override
  Future<String?> getGamePgn(String gameId) async {
    await hold?.future;
    return games[gameId]?.pgn;
  }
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
  final controllers = <String, StreamController<Map<String, dynamic>?>>{};

  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) =>
      const Stream.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) => const Stream.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) => const Stream.empty();

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) => const Stream.empty();

  @override
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) =>
      (controllers[gameId] ??= StreamController.broadcast()).stream;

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
