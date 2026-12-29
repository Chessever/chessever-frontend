import 'dart:async';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/services/live_stream/live_board_reducer.dart';
import 'package:chessever2/services/live_stream/live_ws_client.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/provider/analysis_view_session.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';

import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:chessever2/screens/chessboard/provider/live_board_feed.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// A fake that satisfies the GameRepository type without touching Supabase.
/// getGamePgn() never completes, keeping parseMoves() suspended so we can
/// assert on the initial placeholder state.
class _NeverResolvingGameRepository implements GameRepository {
  @override
  Future<String?> getGamePgn(String gameId) => Completer<String?>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Returns a fixed PGN so a streamed regression can complete its one-shot
/// "upgrade" lookup deterministically instead of waiting on the network.
class _StaticGameRepository implements GameRepository {
  _StaticGameRepository(this.pgn);

  final String pgn;

  @override
  Future<String?> getGamePgn(String gameId) async => pgn;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ControlledGameRepository implements GameRepository {
  final requested = Completer<void>();
  final response = Completer<String?>();

  @override
  Future<String?> getGamePgn(String gameId) {
    if (!requested.isCompleted) requested.complete();
    return response.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// GamebaseRepository whose methods return null / empty by default.
class _FakeGamebaseRepository extends GamebaseRepository {
  _FakeGamebaseRepository()
    : super(Dio(), baseUrl: 'http://localhost', apiKey: 'test');

  @override
  Future<GamebaseGameWithPgn?> getGameWithPgn(String id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// GameStreamRepository that returns empty streams (no Supabase Realtime).
class _FakeGameStreamRepository extends GameStreamRepository {
  _FakeGameStreamRepository([Stream<Map<String, dynamic>?>? updates])
    : _updates = updates ?? const Stream.empty();

  final Stream<Map<String, dynamic>?> _updates;

  /// The game's own row, read when a frame cannot be played from itself.
  LiveGameUpdate? exact;
  int exactReads = 0;

  @override
  Future<List<LiveGameUpdate>> fetchLiveGameRows(List<String> gameIds) async {
    exactReads++;
    return [?exact];
  }

  @override
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) =>
      _updates;

  @override
  Stream<String?> subscribeToPgn(String gameId) => const Stream.empty();

  @override
  Stream<String?> subscribeToLastMove(String gameId) => const Stream.empty();

  @override
  Stream<String?> subscribeToFen(String gameId) => const Stream.empty();

  @override
  Stream<String?> subscribeToStatus(String gameId) => const Stream.empty();
}

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

GamesTourModel _dummyGame({
  String? fen,
  String? pgn,
  String? lastMove,
  GameStatus gameStatus = GameStatus.ongoing,
  PlayerCard? whitePlayer,
  PlayerCard? blackPlayer,
}) {
  final player = PlayerCard(
    name: 'Player',
    federation: 'TR',
    title: '',
    rating: 0,
    countryCode: 'TR',
    team: null,
  );
  return GamesTourModel(
    gameId: 'test-game-1',
    whitePlayer: whitePlayer ?? player,
    blackPlayer: blackPlayer ?? player,
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: gameStatus,
    roundId: 'r1',
    tourId: 't1',
    fen: fen,
    pgn: pgn,
    lastMove: lastMove,
  );
}

ProviderContainer _createContainer({
  Stream<Map<String, dynamic>?>? updates,
  GameRepository? gameRepository,
  bool stubEvaluation = false,
  GameStreamRepository? streamRepository,
  LiveWsClient? live,
}) {
  return ProviderContainer(
    overrides: [
      engineSettingsProviderNew.overrideWith(
        () => _FakeEngineSettingsNotifier(),
      ),
      gameRepositoryProvider.overrideWithValue(
        gameRepository ?? _NeverResolvingGameRepository(),
      ),
      gamebaseRepositoryProvider.overrideWithValue(_FakeGamebaseRepository()),
      gameStreamRepositoryProvider.overrideWithValue(
        streamRepository ?? _FakeGameStreamRepository(updates),
      ),
      // Never the network.
      liveWsClientProvider.overrideWithValue(live ?? _FakeLiveClient()),
      liveRoundFetchProvider.overrideWithValue((_) async => null),
      chessBoardPersistenceEnabledProvider.overrideWithValue(false),
      if (stubEvaluation)
        cascadeEvalProviderForBoard.overrideWith(
          (ref, params) async =>
              CloudEval(fen: params.fen, knodes: 0, depth: 0, pvs: const []),
        ),
    ],
  );
}

/// Frames straight to whoever watches the game.
class _FakeLiveClient implements LiveWsClient {
  final List<LiveFrameListener> listeners = [];
  bool alive = false;
  int seq = 0;

  @override
  final Set<void Function(String, bool)> aliveListeners = {};

  @override
  bool isAlive(String roundId) => alive;

  @override
  VoidCallback watch(String roundId, String gameId, LiveFrameListener onFrame) {
    listeners.add(onFrame);
    return () => listeners.remove(onFrame);
  }

  void say(Map<String, dynamic> board) {
    seq++;
    for (final listener in listeners.toList()) {
      listener(
        LiveIncoming(
          source: LiveSource.stream,
          epoch: 'e1',
          seq: seq,
          at: seq,
          streamAlive: true,
          board: WireBoard({'id': 'test-game-1', 'st': '*', ...board}),
        ),
      );
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _waitFor(
  ProviderContainer container,
  ChessBoardProviderParams params,
  bool Function() condition,
) async {
  for (var i = 0; i < 50; i++) {
    if (condition()) return;
    await Future<void>.delayed(Duration.zero);
  }

  final state = container.read(chessBoardScreenProviderNew(params)).valueOrNull;
  fail('Timed out waiting for board state. Last state: $state');
}

class _FakeEngineSettingsNotifier extends AsyncNotifier<EngineSettings>
    implements EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();

  // Stub remaining methods required by EngineSettingsNotifierNew.
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final ply in [0, 5]) {
    test(
      'an analysis handoff restores exact ply $ply of a repeated position',
      () async {
        const pgn = '1. Nf3 Nf6 2. Ng1 Ng8 3. Nf3 Nf6 *';
        final game = _dummyGame(pgn: pgn);
        final analysis = ChessGame.fromPgn(game.gameId, pgn);
        final pointer = ply == 0 ? <int>[] : [ply - 1];
        final expectedFen = ply == 0
            ? analysis.startingFen
            : analysis.mainline[ply - 1].fen;
        final container = _createContainer(
          gameRepository: _StaticGameRepository(pgn),
          stubEvaluation: true,
        );
        addTearDown(container.dispose);
        container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
        final params = ChessBoardProviderParams(
          game: game,
          index: 0,
          savedAnalysisData: SavedAnalysisData(
            chessGame: analysis,
            variationComments: const {},
            movePointer: pointer,
            isBoardFlipped: false,
            lastViewedPosition: ply - 1,
          ),
        );
        final watch = container.listen(
          chessBoardScreenProviderNew(params),
          (_, __) {},
        );
        addTearDown(watch.close);
        await _waitFor(container, params, () {
          final state = container
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          return state?.analysisState.game != null &&
              state?.analysisState.currentMoveIndex == ply - 1;
        });
        final state = container
            .read(chessBoardScreenProviderNew(params))
            .requireValue;
        expect(state.analysisState.movePointer, pointer);
        expect(state.analysisState.position.fen, expectedFen);
      },
    );
  }

  test(
    'a finished game opens on its initial move index, clamped to the game',
    () async {
      const pgn = '''[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0''';
      final analysis = ChessGame.fromPgn('test-game-1', pgn);
      for (final (asked, shown) in [(2, 2), (40, 5), (-1, -1)]) {
        final game = _dummyGame(pgn: pgn, gameStatus: GameStatus.whiteWins);
        final container = _createContainer(
          gameRepository: _StaticGameRepository(pgn),
          stubEvaluation: true,
        );
        addTearDown(container.dispose);
        container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
        final params = ChessBoardProviderParams(
          game: game,
          index: 0,
          initialMoveIndex: asked,
        );
        final watch = container.listen(
          chessBoardScreenProviderNew(params),
          (_, __) {},
        );
        addTearDown(watch.close);
        await _waitFor(
          container,
          params,
          () =>
              container
                  .read(chessBoardScreenProviderNew(params))
                  .valueOrNull
                  ?.analysisState
                  .game !=
              null,
        );
        final state = container
            .read(chessBoardScreenProviderNew(params))
            .requireValue;
        expect(state.analysisState.currentMoveIndex, shown);
        expect(
          state.analysisState.position.fen,
          shown < 0 ? analysis.startingFen : analysis.mainline[shown].fen,
        );
      }
    },
  );

  test(
    'board arrow holds visit intermediate moves and stop on release',
    () async {
      const pgn = '''[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 5. O-O Be7
6. Re1 b5 7. Bb3 d6 8. c3 O-O 9. h3 Nb8 10. d4 Nbd7 1-0''';
      final game = _dummyGame(pgn: pgn, gameStatus: GameStatus.whiteWins);
      final container = _createContainer(
        gameRepository: _StaticGameRepository(pgn),
        stubEvaluation: true,
      );
      addTearDown(container.dispose);
      // Keep real engine/evaluation IO out of the navigation regression.
      container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
      final params = ChessBoardProviderParams(game: game, index: 0);
      final watch = container.listen(
        chessBoardScreenProviderNew(params),
        (_, __) {},
      );
      addTearDown(watch.close);
      final notifier = container.read(
        chessBoardScreenProviderNew(params).notifier,
      );
      await _waitFor(
        container,
        params,
        () =>
            container
                .read(chessBoardScreenProviderNew(params))
                .valueOrNull
                ?.analysisState
                .game !=
            null,
      );
      int current() => container
          .read(chessBoardScreenProviderNew(params))
          .requireValue
          .analysisState
          .currentMoveIndex;

      for (final forward in [true, false]) {
        final start = forward ? 1 : 15;
        await notifier.goToMove(start);
        expect(current(), start);
        if (forward) {
          notifier.startLongPressForward();
        } else {
          notifier.startLongPressBackward();
        }
        for (var i = 0; i < 40 && current() == start; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        notifier.stopLongPress();
        expect(current(), start + (forward ? 1 : -1));
        final releasedAt = current();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(
          current(),
          releasedAt,
          reason: 'Releasing never queues another step.',
        );
      }
    },
  );

  test(
    'clear analysis deletes custom PGN work without changing engine state',
    () async {
      const pgn = '[Result "*"]\n\n1. e4 e5 2. Nf3 *';
      final game = _dummyGame(pgn: pgn);
      final container = _createContainer(
        gameRepository: _StaticGameRepository(pgn),
      );
      addTearDown(container.dispose);
      final params = ChessBoardProviderParams(game: game, index: 0);
      container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
      final boardWatch = container.listen(
        chessBoardScreenProviderNew(params),
        (_, __) {},
      );
      addTearDown(boardWatch.close);
      final view = analysisViewSessionProvider(game.gameId);
      final viewWatch = container.listen(view, (_, __) {});
      addTearDown(viewWatch.close);
      final notifier = container.read(
        chessBoardScreenProviderNew(params).notifier,
      );
      await _waitFor(
        container,
        params,
        () =>
            container
                .read(chessBoardScreenProviderNew(params))
                .valueOrNull
                ?.analysisState
                .game !=
            null,
      );

      await notifier.goToMove(0);
      notifier.onAnalysisMove(const NormalMove(from: Square.c7, to: Square.c5));
      notifier.updateVariationComment(
        variationId: 'custom-comment',
        comment: 'My idea',
      );
      notifier.toggleMoveNag(pointerId: '0', nag: 2);

      final before = container
          .read(chessBoardScreenProviderNew(params))
          .requireValue;
      expect(before.variationComments, isNotEmpty);
      expect(before.moveNags, isNotEmpty);
      final engineVisibleBefore = before.showEngineAnalysis;
      final principalVariationsBefore = before.principalVariations;
      final engineShapesBefore = before.shapes;
      final mainlineSanBefore = before.analysisState.game!.mainline
          .map((move) => move.san)
          .toList();

      await notifier.clearUserAnalysis();
      // Let the navigator's 120 ms evaluation debounce settle while the
      // provider is still mounted; the game is intentionally non-visible.
      await Future<void>.delayed(const Duration(milliseconds: 150));

      final after = container
          .read(chessBoardScreenProviderNew(params))
          .requireValue;
      expect(after.variationComments, isEmpty);
      expect(after.moveNags, isEmpty);
      expect(after.pgnData?.split('\n\n').last.trim(), '1. e4 e5 2. Nf3 *');
      expect(game.pgn, pgn);
      expect(after.showEngineAnalysis, engineVisibleBefore);
      expect(after.principalVariations, principalVariationsBefore);
      expect(after.shapes, engineShapesBefore);
      expect(container.read(view).cleared, isTrue);

      final tree = NotationTreeBuilder.build(after.analysisState.game!);
      expect(
        tree.mainline.expand((node) => node.variations),
        isEmpty,
        reason: 'The custom 1...c5 branch must be removed.',
      );
      // Only the branch goes. Rebuilding the tree from a PGN string would put
      // the source game at risk (a live board would rewind to a stale PGN),
      // so the mainline must come through move-for-move.
      expect(
        after.analysisState.game!.mainline.map((move) => move.san).toList(),
        mainlineSanBefore,
      );
      // The reader keeps their place on the mainline instead of being thrown
      // to the tail, even though the branch they stood in is gone.
      expect(after.analysisState.movePointer, [0]);
    },
  );

  group('PGN header placeholders never outrank the stored player', () {
    // ChessEver-direct events store the normalised title in `games.players`
    // and relay the feed's `[WhiteTitle "-"]` verbatim. Taking the header as
    // written turned the stored `GM` into `-` on every re-parse while the live
    // card path restored it on every clock tick, so the board rows flipped
    // for the whole game.
    test(
      'a "-" title tag keeps the stored title, a real one still wins',
      () async {
        const pgn =
            '[WhiteTitle "-"]\n[BlackTitle "im"]\n[WhiteFed "-"]\n[BlackFed "?"]\n'
            '[Result "*"]\n\n1. e4 e5 2. Nf3 *';
        final game = _dummyGame(
          pgn: pgn,
          whitePlayer: PlayerCard(
            name: 'Dominguez Perez, Leinier',
            federation: 'USA',
            title: 'GM',
            rating: 2657,
            countryCode: 'USA',
            team: null,
          ),
          blackPlayer: PlayerCard(
            name: 'Mamedyarov, Shakhriyar',
            federation: 'AZE',
            title: 'GM',
            rating: 2664,
            countryCode: 'AZE',
            team: null,
          ),
        );
        final container = _createContainer(
          gameRepository: _StaticGameRepository(pgn),
        );
        addTearDown(container.dispose);
        final params = ChessBoardProviderParams(game: game, index: 0);
        container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
        final boardWatch = container.listen(
          chessBoardScreenProviderNew(params),
          (_, __) {},
        );
        addTearDown(boardWatch.close);
        await _waitFor(
          container,
          params,
          () =>
              container
                  .read(chessBoardScreenProviderNew(params))
                  .valueOrNull
                  ?.pgnData !=
              null,
        );

        // The header merge lands on the notifier's model, which every later
        // stream tick and navigation hydrate copies into the published state;
        // the first parse itself keeps the state's initial model. Read the
        // model the next tick will publish.
        final parsed = container
            .read(chessBoardScreenProviderNew(params).notifier)
            .game;
        expect(parsed.whitePlayer.title, 'GM');
        expect(parsed.whitePlayer.federation, 'USA');
        expect(parsed.whitePlayer.countryCode, 'USA');
        // A header that carries a value still outranks the row, normalised.
        expect(parsed.blackPlayer.title, 'IM');
        expect(parsed.blackPlayer.federation, 'AZE');
      },
    );
  });

  group('Live FEN placeholder initialization', () {
    test('ongoing game with valid FEN seeds analysisState.position', () {
      // Use a mid-game FEN where dartchess won't normalise away the en-passant
      // square (no legal en-passant capture exists after 1.e4, so dartchess
      // strips it). A Sicilian position avoids that ambiguity.
      const fen =
          'rnbqkbnr/pp1ppppp/8/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
      final game = _dummyGame(fen: fen);
      final container = _createContainer();
      addTearDown(container.dispose);

      final params = ChessBoardProviderParams(game: game, index: 0);
      final stateAsync = container.read(chessBoardScreenProviderNew(params));
      final state = stateAsync.value;

      expect(
        state,
        isNotNull,
        reason: 'Initial state should be data, not loading',
      );
      expect(state!.isLoadingMoves, isTrue);

      // The placeholder position should match the FEN we provided.
      expect(state.position, isNotNull);
      expect(state.position!.fen, fen);

      // analysisState should also be seeded.
      expect(state.analysisState.position.fen, fen);
    });

    test('ongoing game with null FEN falls back to Chess.initial', () {
      final game = _dummyGame(fen: null);
      final container = _createContainer();
      addTearDown(container.dispose);

      final params = ChessBoardProviderParams(game: game, index: 0);
      final state = container.read(chessBoardScreenProviderNew(params)).value;

      expect(state, isNotNull);
      expect(state!.position, isNull);
      expect(state.analysisState.position, Chess.initial);
    });

    test('ongoing game with blank FEN falls back to Chess.initial', () {
      final game = _dummyGame(fen: '   ');
      final container = _createContainer();
      addTearDown(container.dispose);

      final params = ChessBoardProviderParams(game: game, index: 0);
      final state = container.read(chessBoardScreenProviderNew(params)).value;

      expect(state, isNotNull);
      expect(state!.position, isNull);
      expect(state.analysisState.position, Chess.initial);
    });

    test('finished game with valid FEN does not seed placeholder', () {
      const fen =
          'rnbqkbnr/pp1ppppp/8/2p5/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
      final game = _dummyGame(fen: fen, gameStatus: GameStatus.whiteWins);
      final container = _createContainer();
      addTearDown(container.dispose);

      final params = ChessBoardProviderParams(game: game, index: 0);
      final state = container.read(chessBoardScreenProviderNew(params)).value;

      expect(state, isNotNull);
      expect(state!.position, isNull);
      expect(state.analysisState.position, Chess.initial);
    });

    test('ongoing game with invalid FEN falls back to Chess.initial', () {
      final game = _dummyGame(fen: 'not-a-valid-fen');
      final container = _createContainer();
      addTearDown(container.dispose);

      final params = ChessBoardProviderParams(game: game, index: 0);
      final state = container.read(chessBoardScreenProviderNew(params)).value;

      expect(state, isNotNull);
      expect(state!.position, isNull);
      expect(state.analysisState.position, Chess.initial);
    });

    test(
      'streamed move does not advance board while viewing an older move',
      () async {
        const afterE4 =
            'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
        const afterE4E5 =
            'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
        const afterNf3 =
            'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
        const pgnAfterE4E5 = '''
[Event "Live Test"]
[Result "*"]

1. e4 e5 *
''';
        const pgnAfterNf3 = '''
[Event "Live Test"]
[Result "*"]

1. e4 e5 2. Nf3 *
''';

        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);

        final game = _dummyGame(
          fen: afterE4E5,
          pgn: pgnAfterE4E5,
          lastMove: 'e7e5',
        );
        final container = _createContainer(updates: controller.stream);

        // Keep evaluation work out of this provider unit test.
        container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;

        final params = ChessBoardProviderParams(game: game, index: 0);
        final subscription = container.listen(
          chessBoardScreenProviderNew(params),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(() async {
          // Work the notifier started without awaiting must end before it goes.
          await Future<void>.delayed(const Duration(milliseconds: 300));
          subscription.close();
          await Future<void>.delayed(Duration.zero);
          container.dispose();
        });

        await _waitFor(container, params, () {
          final state = container
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          return state != null &&
              !state.isLoadingMoves &&
              state.analysisState.game != null &&
              state.analysisState.currentMoveIndex == 1;
        });

        final notifier = container.read(
          chessBoardScreenProviderNew(params).notifier,
        );
        await notifier.moveBackward();

        var state = container
            .read(chessBoardScreenProviderNew(params))
            .valueOrNull!;
        expect(state.analysisState.currentMoveIndex, 0);
        expect(state.analysisState.position.fen, afterE4);
        expect(
          state.currentMoveIndex,
          1,
          reason:
              'The legacy top-level index remains stale after analysis navigation.',
        );

        controller.add({
          'fen': afterNf3,
          'pgn': pgnAfterNf3,
          'last_move': 'g1f3',
          'status': '*',
        });

        await _waitFor(container, params, () {
          final state = container
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          return state?.moveSans.length == 3;
        });

        state = container
            .read(chessBoardScreenProviderNew(params))
            .valueOrNull!;
        expect(state.position!.fen, afterNf3);
        expect(state.moveSans, ['e4', 'e5', 'Nf3']);
        expect(state.analysisState.currentMoveIndex, 0);
        expect(state.analysisState.position.fen, afterE4);
        expect(state.hasUnseenMoves, isTrue);
      },
    );

    test(
      'unchanged PGN FEN update advances navigator on first live ply',
      () async {
        const initialFen =
            'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
        const afterE4 =
            'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
        const headerOnlyPgn = '''
[Event "Live Test"]
[Result "*"]

*
''';

        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);

        final game = _dummyGame(fen: initialFen, pgn: headerOnlyPgn);
        final container = _createContainer(
          updates: controller.stream,
          gameRepository: _StaticGameRepository(headerOnlyPgn),
        );
        container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;

        final params = ChessBoardProviderParams(game: game, index: 0);
        final subscription = container.listen(
          chessBoardScreenProviderNew(params),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(() async {
          // Work the notifier started without awaiting must end before it goes.
          await Future<void>.delayed(const Duration(milliseconds: 300));
          subscription.close();
          await Future<void>.delayed(Duration.zero);
          container.dispose();
          // The notifier's final best-effort persistence is unawaited by
          // production dispose. Keep the test zone alive until its missing
          // platform implementation is caught by the notifier.
          await Future<void>.delayed(Duration.zero);
        });

        await _waitFor(container, params, () {
          final state = container
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          return state != null &&
              !state.isLoadingMoves &&
              state.analysisState.game != null &&
              state.allMoves.isEmpty;
        });

        controller.add({
          'fen': afterE4,
          'pgn': headerOnlyPgn,
          'last_move': 'e2e4',
          'status': '*',
        });

        await _waitFor(container, params, () {
          final state = container
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          return state?.analysisState.game?.mainline.length == 1;
        });

        final state = container
            .read(chessBoardScreenProviderNew(params))
            .valueOrNull!;
        expect(state.pgnData, headerOnlyPgn);
        expect(state.moveSans, ['e4']);
        expect(state.position?.fen, afterE4);
        expect(state.analysisState.currentMoveIndex, 0);
        expect(state.analysisState.position.fen, afterE4);
        expect(
          state.analysisState.game!.mainline.map((move) => move.san),
          ['e4'],
          reason:
              'The unchanged PGN path must still append the first move to the navigator.',
        );
      },
    );

    test(
      'header-only live PGN never resets a populated board and notation',
      () async {
        const afterNf3 =
            'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
        const pgnAfterNf3 = '''
[Event "Live Test"]
[Result "*"]

1. e4 e5 2. Nf3 *
''';
        const headerOnlyPgn = '''
[Event "Live Test"]
[Result "*"]

*
''';

        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);

        final game = _dummyGame(
          fen: afterNf3,
          pgn: pgnAfterNf3,
          lastMove: 'g1f3',
        );
        final container = _createContainer(
          updates: controller.stream,
          gameRepository: _StaticGameRepository(headerOnlyPgn),
        );
        container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;

        final params = ChessBoardProviderParams(game: game, index: 0);
        final subscription = container.listen(
          chessBoardScreenProviderNew(params),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(() async {
          // Work the notifier started without awaiting must end before it goes.
          await Future<void>.delayed(const Duration(milliseconds: 300));
          subscription.close();
          await Future<void>.delayed(Duration.zero);
          container.dispose();
        });

        await _waitFor(container, params, () {
          final state = container
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          return state != null &&
              !state.isLoadingMoves &&
              state.analysisState.game != null &&
              state.moveSans.length == 3;
        });

        controller.add({
          'fen': afterNf3,
          'pgn': headerOnlyPgn,
          'last_move': 'g1f3',
          'last_clock_white': 123,
          'status': '*',
        });

        await _waitFor(container, params, () {
          final state = container
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          return state?.game.whiteClockSeconds == 123;
        });
        // The clock is copied before the asynchronous PGN upgrade attempt.
        // Drain that attempt so assertions observe the settled stream update.
        for (var i = 0; i < 2; i++) {
          await Future<void>.delayed(Duration.zero);
        }

        final state = container
            .read(chessBoardScreenProviderNew(params))
            .valueOrNull!;
        expect(state.game.whiteClockSeconds, 123);
        expect(state.pgnData, pgnAfterNf3);
        expect(state.moveSans, ['e4', 'e5', 'Nf3']);
        expect(
          state.analysisState.position.fen,
          afterNf3,
          reason:
              'A regressive live payload must not jump the board to move 0.',
        );
        expect(
          state.analysisState.game!.mainline.map((move) => move.san),
          ['e4', 'e5', 'Nf3'],
          reason:
              'The notation tree must not become empty for a transient header-only PGN.',
        );
      },
    );

    test(
      'delayed stale parse never overwrites a newer fast-path move',
      () async {
        const afterE4E5 =
            'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
        const afterNf3 =
            'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
        const pgnAfterE4E5 = '''
[Event "Live Test"]
[Result "*"]

1. e4 e5 *
''';
        const pgnAfterNf3 = '''
[Event "Live Test"]
[Result "*"]

1. e4 e5 2. Nf3 *
''';
        const headerOnlyPgn = '''
[Event "Live Test"]
[Result "*"]

*
''';

        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);
        final gameRepository = _ControlledGameRepository();
        final game = _dummyGame(
          fen: afterE4E5,
          pgn: pgnAfterE4E5,
          lastMove: 'e7e5',
        );
        final container = _createContainer(
          updates: controller.stream,
          gameRepository: gameRepository,
        );
        container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;

        final params = ChessBoardProviderParams(game: game, index: 0);
        final subscription = container.listen(
          chessBoardScreenProviderNew(params),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(() async {
          // Work the notifier started without awaiting must end before it goes.
          await Future<void>.delayed(const Duration(milliseconds: 300));
          subscription.close();
          await Future<void>.delayed(Duration.zero);
          container.dispose();
        });

        await _waitFor(container, params, () {
          final state = container
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          return state != null &&
              state.analysisState.game != null &&
              state.moveSans.length == 2;
        });

        controller.add({
          'fen': afterE4E5,
          'pgn': headerOnlyPgn,
          'last_move': 'e7e5',
          'status': '*',
        });
        await gameRepository.requested.future;

        controller.add({
          'fen': afterNf3,
          'pgn': pgnAfterNf3,
          'last_move': 'g1f3',
          'status': '*',
        });
        await _waitFor(container, params, () {
          final state = container
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          return state?.moveSans.length == 3;
        });

        gameRepository.response.complete(headerOnlyPgn);
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(Duration.zero);
        }

        final state = container
            .read(chessBoardScreenProviderNew(params))
            .valueOrNull!;
        expect(state.pgnData, pgnAfterNf3);
        expect(state.moveSans, ['e4', 'e5', 'Nf3']);
        expect(state.analysisState.position.fen, afterNf3);
      },
    );
  });

  group('a streamed round on the open board', () {
    const e4e5 = '[Event "Live"]\n[Result "*"]\n\n1. e4 e5 *';
    const fenE4e5 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    const fenNf3 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
    const fenNc6 =
        'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
    const fenBb5 =
        'r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3';
    const nf3 = {'ply': 3, 'fen': fenNf3, 'lm': 'g1f3', 'cw': 100, 'cb': 90};

    String pgn(String moves) => '[Event "Live"]\n[Result "*"]\n\n$moves *';

    Future<
      (
        ProviderContainer,
        ChessBoardProviderParams,
        _FakeLiveClient,
        _FakeGameStreamRepository,
        StreamController<Map<String, dynamic>?>,
      )
    >
    open() async {
      final feed = StreamController<Map<String, dynamic>?>();
      addTearDown(feed.close);
      final live = _FakeLiveClient();
      final repository = _FakeGameStreamRepository(feed.stream);
      final container = _createContainer(
        gameRepository: _StaticGameRepository(e4e5),
        streamRepository: repository,
        live: live,
        stubEvaluation: true,
      );
      container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
      final params = ChessBoardProviderParams(
        game: _dummyGame(fen: fenE4e5, pgn: e4e5, lastMove: 'e7e5'),
        index: 0,
      );
      final watch = container.listen(
        chessBoardScreenProviderNew(params),
        (_, __) {},
      );
      addTearDown(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        watch.close();
        container.dispose();
      });
      await _waitFor(
        container,
        params,
        () =>
            container
                .read(chessBoardScreenProviderNew(params))
                .valueOrNull
                ?.analysisState
                .game !=
            null,
      );
      return (container, params, live, repository, feed);
    }

    List<String> moves(ProviderContainer container, params) => [
      for (final move
          in container
              .read(chessBoardScreenProviderNew(params))
              .requireValue
              .analysisState
              .game!
              .mainline)
        move.san,
    ];

    Future<void> soon(bool Function() condition) async {
      for (var i = 0; i < 150 && !condition(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(condition(), isTrue);
    }

    test('the next move is played at once and a late row undoes nothing', () async {
      final (container, params, live, repository, feed) = await open();
      live.say(nf3);
      // In the same call, before anything is awaited.
      expect(moves(container, params), ['e4', 'e5', 'Nf3']);
      var board = container
          .read(chessBoardScreenProviderNew(params))
          .requireValue;
      expect(board.analysisState.position.fen, fenNf3);
      expect(board.game.whiteClockSeconds, 100);
      expect(repository.exactReads, 0);

      live.say({'ply': 3, 'st': '1-0'});
      feed.add({
        'pgn': e4e5,
        'fen': fenE4e5,
        'last_move': 'e7e5',
        'last_clock_white': 170,
        'status': '*',
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      board = container.read(chessBoardScreenProviderNew(params)).requireValue;
      expect(moves(container, params), ['e4', 'e5', 'Nf3']);
      expect(board.game.gameStatus, GameStatus.whiteWins);
      expect(board.game.whiteClockSeconds, 100);
    });

    test('the reader stays on their own line while moves come in', () async {
      final (container, params, live, _, _) = await open();
      final notifier = container.read(
        chessBoardScreenProviderNew(params).notifier,
      );
      notifier.goToMovePointer([0]);
      notifier.onAnalysisMove(NormalMove.fromUci('c7c5'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      String shown() => container
          .read(chessBoardScreenProviderNew(params))
          .requireValue
          .analysisState
          .position
          .fen;
      expect(shown(), contains('pp1ppppp'));
      live
        ..say(nf3)
        ..say({'ply': 4, 'fen': fenNc6, 'lm': 'b8c6'});
      expect(moves(container, params), ['e4', 'e5', 'Nf3', 'Nc6']);
      expect(shown(), contains('pp1ppppp'));
    });

    test('a gap reads the exact row once and plays on from it', () async {
      final (container, params, live, repository, _) = await open();
      // The database is one move behind the stream.
      repository.exact = LiveGameUpdate(
        gameId: 'test-game-1',
        pgn: pgn('1. e4 e5 2. Nf3 Nc6'),
        fen: fenNc6,
        lastMove: 'b8c6',
        status: '*',
      );
      final jump = {'ply': 5, 'fen': fenBb5, 'lm': 'f1b5'};
      live
        ..say(jump)
        ..say({...jump, 'cw': 80});
      expect(moves(container, params), ['e4', 'e5']);
      await soon(() => moves(container, params).length == 5);
      expect(moves(container, params).last, 'Bb5');
      expect(repository.exactReads, 1);
    });

    test('a move taken back leaves the board, and its late row too', () async {
      final (container, params, live, repository, feed) = await open();
      live
        ..say(nf3)
        ..say({'ply': 4, 'fen': fenNc6, 'lm': 'b8c6'});
      repository.exact = LiveGameUpdate(
        gameId: 'test-game-1',
        pgn: pgn('1. e4 e5 2. Nf3'),
        fen: fenNf3,
        lastMove: 'g1f3',
        status: '*',
      );
      live.say({...nf3, 'cor': true});
      expect(moves(container, params), hasLength(4));
      await soon(() => moves(container, params).length == 3);
      final board = container
          .read(chessBoardScreenProviderNew(params))
          .requireValue;
      expect(board.analysisState.position.fen, fenNf3);
      expect(board.analysisState.movePointer, [2]);

      feed.add({
        'pgn': pgn('1. e4 e5 2. Nf3 Nc6'),
        'fen': fenNc6,
        'last_move': 'b8c6',
        'status': '*',
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(moves(container, params), hasLength(3));

      const fenNf6 =
          'rnbqkb1r/pppp1ppp/5n2/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
      live.say({'ply': 4, 'fen': fenNf6, 'lm': 'g8f6'});
      expect(moves(container, params).last, 'Nf6');
      expect(
        container
            .read(chessBoardScreenProviderNew(params))
            .requireValue
            .analysisState
            .position
            .fen,
        fenNf6,
        reason: 'still following',
      );
    });

    test('beside the stream a row of the same move changes no clock and no '
        'position', () async {
      final (container, params, live, _, feed) = await open();
      live
        ..alive = true
        ..say(nf3);
      const fenNc3 =
          'rnbqkbnr/pppp1ppp/8/4p3/4P3/2N5/PPPP1PPP/R1BQKBNR b KQkq - 1 2';
      Future<ChessBoardStateNew> after(Map<String, dynamic> row) async {
        feed.add(row);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return container.read(chessBoardScreenProviderNew(params)).requireValue;
      }

      final other = {
        'pgn': pgn('1. e4 e5 2. Nc3'),
        'fen': fenNc3,
        'last_move': 'b1c3',
        'last_clock_white': 60,
        'status': '*',
      };
      var board = await after(other);
      expect(moves(container, params).last, 'Nf3');
      expect(board.game.whiteClockSeconds, 100);
      final same = pgn('1. e4 e5 2. Nf3 {[%clk 0:01:40]}');
      board = await after({
        ...other,
        'pgn': same,
        'fen': fenNf3,
        'last_move': 'g1f3',
      });
      expect(board.pgnData, same);
      expect(board.game.whiteClockSeconds, 100);
      // Without the stream the feed is what there is.
      live.alive = false;
      await after(other);
      expect(moves(container, params).last, 'Nc3');
    });

    test('a move that came while the exact row was read is played after it', () {
      LiveBoardState shown = LiveBoardState.fromPgn('1. e4 *')!;
      LiveBoardState? parsing;
      final feed = LiveBoardFeed(
        shown: () => shown,
        // The board reads its notation later than it is told.
        apply: (row, {required source, required takenBack}) =>
            parsing = LiveBoardState.fromPgn(row['pgn'] as String),
        readRow: () async => LiveGameUpdate(
          gameId: 'test-game-1',
          pgn: pgn('1. e4 e5 2. Nf3'),
          fen: fenNf3,
          status: '*',
        ),
        isStreamed: () => true,
      );
      LiveIncoming frame(int seq, Map<String, dynamic> board) => LiveIncoming(
        source: LiveSource.stream,
        epoch: 'e1',
        seq: seq,
        at: seq,
        streamAlive: true,
        board: WireBoard({'id': 'test-game-1', 'st': '*', ...board}),
      );
      fakeAsync((async) {
        feed.take(frame(1, nf3));
        async.elapse(const Duration(milliseconds: 500));
        expect(parsing!.ply, 3);
        feed.take(frame(2, {'ply': 4, 'fen': fenNc6, 'lm': 'b8c6'}));
        shown = parsing!;
        feed.loaded();
        shown = parsing!;
        expect(shown.ply, 4);
        expect(shown.lastMove, 'b8c6');
        async.elapse(const Duration(minutes: 1));
        expect(async.pendingTimers, isEmpty);
        feed.dispose();
      });
    });

    test('a finished game is let go of after a moment, a resumed one not', () {
      fakeAsync((async) {
        final live = _FakeLiveClient();
        final container = _createContainer(
          gameRepository: _StaticGameRepository(e4e5),
          live: live,
          stubEvaluation: true,
        );
        container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
        final params = ChessBoardProviderParams(
          game: _dummyGame(fen: fenE4e5, pgn: e4e5, lastMove: 'e7e5'),
          index: 0,
        );
        container.listen(chessBoardScreenProviderNew(params), (_, __) {});
        async.elapse(const Duration(seconds: 1));
        expect(live.listeners, hasLength(1));
        live.say({'ply': 2, 'st': '1-0'});
        async.elapse(const Duration(seconds: 10));
        live.say({'ply': 2, 'cor': true});
        live.say({...nf3});
        async.elapse(const Duration(seconds: 30));
        expect(live.listeners, hasLength(1), reason: 'played on');
        live.say({'ply': 3, 'st': '1-0'});
        async.elapse(const Duration(seconds: 14));
        expect(live.listeners, hasLength(1));
        async.elapse(const Duration(seconds: 2));
        expect(live.listeners, isEmpty);
        container.dispose();
      });
    });
  });
}
