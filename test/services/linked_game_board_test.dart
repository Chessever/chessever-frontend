import 'dart:async';

import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/game_link_position.dart';
import 'package:chessever2/services/linked_game_board.dart';
import 'package:dartchess/dartchess.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// Returns a fixed PGN so a streamed regression can complete its one-shot
/// "upgrade" lookup deterministically instead of waiting on the network.
class _StaticGameRepository implements GameRepository {
  _StaticGameRepository(this.pgn);

  final String pgn;
  Completer<void>? hold;

  @override
  Future<String?> getGamePgn(String gameId) async {
    await hold?.future;
    return pgn;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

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
  required GameRepository gameRepository,
  bool stubEvaluation = false,
}) {
  return ProviderContainer(
    overrides: [
      subscriptionProvider.overrideWith((ref) => _BoardSubscription(false)),
      engineSettingsProviderNew.overrideWith(
        () => _FakeEngineSettingsNotifier(),
      ),
      gameRepositoryProvider.overrideWithValue(gameRepository),
      gamebaseRepositoryProvider.overrideWithValue(_FakeGamebaseRepository()),
      gameStreamRepositoryProvider.overrideWithValue(
        _FakeGameStreamRepository(updates),
      ),
      chessBoardPersistenceEnabledProvider.overrideWithValue(false),
      if (stubEvaluation)
        cascadeEvalProviderForBoard.overrideWith(
          (ref, params) async =>
              CloudEval(fen: params.fen, knodes: 0, depth: 0, pvs: const []),
        ),
    ],
  );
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
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineAnalysis: false, showEngineGauge: false);

  // Stub remaining methods required by EngineSettingsNotifierNew.
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

class _BoardSubscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _BoardSubscription(bool paid)
    : super(SubscriptionState(isSubscribed: paid, isLoading: false));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  for (final status in [GameStatus.whiteWins, GameStatus.ongoing]) {
    for (final source in [GameSource.supabase, GameSource.gamebase]) {
      test('position routing $source $status', () async {
        final pgn =
            '[Result "${status == GameStatus.whiteWins ? '1-0' : '*'}"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 ${status == GameStatus.whiteWins ? '1-0' : '*'}';
        final analysis = ChessGame.fromPgn('test-game-1', pgn);
        final target = analysis.mainline[2].fen;
        for (final params in [
          {'ply': '3'},
          {'fen': target.replaceAll(' ', '_')},
        ]) {
          final game = _dummyGame(
            pgn: pgn,
            gameStatus: status,
          ).copyWith(source: source);
          final container = _createContainer(
            gameRepository: _StaticGameRepository(pgn),
            stubEvaluation: true,
          );
          container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
          final result = gameLinkPosition(
            Uri.https('chessever.com', '/games/ABCDEFGH', params),
          );
          final boardParams = ChessBoardProviderParams(
            game: game,
            index: 0,
            initialMoveIndex: result.moveIndex,
            initialFen: result.fen,
          );
          final provider = chessBoardScreenProviderNew(boardParams);
          await seekRetainedLinkedGame(container, boardParams);
          expect(container.exists(provider), isFalse);
          final watch = container.listen(provider, (_, __) {});
          addTearDown(container.dispose);
          addTearDown(watch.close);
          await _waitFor(
            container,
            boardParams,
            () =>
                container.read(provider).valueOrNull?.analysisState.game !=
                null,
          );
          final state = container.read(provider).requireValue;
          expect(
            state.analysisState.currentMoveIndex,
            2,
            reason: params.keys.single,
          );
          expect(
            state.analysisState.position.fen,
            target,
            reason: params.keys.single,
          );
          // A second route is built before the outgoing one is released.
          // The provider family keys by game ID, even with a new position.
          final next = ChessBoardProviderParams(
            game: game,
            index: 0,
            initialMoveIndex: params.containsKey('fen') ? 0 : null,
            initialFen: params.containsKey('ply')
                ? analysis.mainline.first.fen
                : null,
          );
          final retained = chessBoardScreenProviderNew(next);
          expect(container.exists(retained), isTrue);
          await seekRetainedLinkedGame(container, next);
          final followUp = container.read(retained).requireValue;
          expect(followUp.analysisState.currentMoveIndex, 0);
          expect(
            followUp.analysisState.position.fen,
            analysis.mainline.first.fen,
          );
          // Forward again: a later move than the one on screen.
          await seekRetainedLinkedGame(container, boardParams);
          expect(
            container
                .read(provider)
                .requireValue
                .analysisState
                .currentMoveIndex,
            2,
          );
          await seekRetainedLinkedGame(container, next);
          // An unrelated position cannot change the reader's active move.
          await seekRetainedLinkedGame(
            container,
            ChessBoardProviderParams(
              game: game,
              index: 0,
              initialFen: Chess.initial.play(NormalMove.fromUci('d2d4')).fen,
            ),
          );
          expect(
            container
                .read(provider)
                .requireValue
                .analysisState
                .currentMoveIndex,
            0,
          );
          await Future<void>.delayed(Duration.zero);
        }
      });
    }
  }

  for (final newerTap in [false, true]) {
    test('a retained board still loading its moves is sought once they land '
        '(newer tap: $newerTap)', () async {
      const pgn = '[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0';
      final repository = _StaticGameRepository(pgn)..hold = Completer<void>();
      final container = _createContainer(
        gameRepository: repository,
        stubEvaluation: true,
      );
      addTearDown(container.dispose);
      container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
      final game = _dummyGame(gameStatus: GameStatus.whiteWins);
      final outgoing = ChessBoardProviderParams(game: game, index: 0);
      final provider = chessBoardScreenProviderNew(outgoing);
      final watch = container.listen(provider, (_, __) {});
      addTearDown(watch.close);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(provider).valueOrNull?.analysisState.game,
        isNull,
        reason: 'still loading',
      );

      // Returns at once: the page opens without waiting for the moves.
      await seekRetainedLinkedGame(
        container,
        ChessBoardProviderParams(game: game, index: 0, initialMoveIndex: 2),
        superseded: () => newerTap,
      );
      repository.hold!.complete();
      await _waitFor(
        container,
        outgoing,
        () => container.read(provider).valueOrNull?.analysisState.game != null,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        container.read(provider).requireValue.analysisState.currentMoveIndex,
        newerTap ? -1 : 2,
      );
    });
  }

  test('a link leaves an engine line being previewed', () async {
    const pgn = '[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0';
    final container = _createContainer(
      gameRepository: _StaticGameRepository(pgn),
      stubEvaluation: true,
    );
    addTearDown(container.dispose);
    container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
    final params = ChessBoardProviderParams(
      game: _dummyGame(pgn: pgn, gameStatus: GameStatus.whiteWins),
      index: 0,
      initialMoveIndex: 0,
    );
    final provider = chessBoardScreenProviderNew(params);
    final watch = container.listen(provider, (_, __) {});
    addTearDown(watch.close);
    await _waitFor(
      container,
      params,
      () => container.read(provider).valueOrNull?.analysisState.game != null,
    );
    final notifier = container.read(provider.notifier);
    // ignore: invalid_use_of_protected_member
    notifier.state = AsyncValue.data(
      container.read(provider).requireValue.copyWith(isPvPreviewActive: true),
    );
    await seekRetainedLinkedGame(
      container,
      ChessBoardProviderParams(
        game: params.game,
        index: 0,
        initialMoveIndex: 3,
      ),
    );
    final state = container.read(provider).requireValue;
    expect(state.isPvPreviewActive, isFalse);
    expect(state.analysisState.currentMoveIndex, 3);
  });

  for (final params in [(ply: 4, fen: false), (ply: 4, fen: true)]) {
    test('a live board that slept through moves catches up to the link '
        '(fen: ${params.fen})', () async {
      const short = '[Result "*"]\n\n1. e4 e5 *';
      const long = '[Result "*"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 *';
      final container = _createContainer(
        gameRepository: _StaticGameRepository(short),
        stubEvaluation: true,
      );
      addTearDown(container.dispose);
      container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
      final open = ChessBoardProviderParams(
        game: _dummyGame(pgn: short),
        index: 0,
      );
      final provider = chessBoardScreenProviderNew(open);
      final watch = container.listen(provider, (_, __) {});
      addTearDown(watch.close);
      await _waitFor(
        container,
        open,
        () => container.read(provider).valueOrNull?.analysisState.game != null,
      );
      final target = ChessGame.fromPgn('test-game-1', long).mainline[4].fen;
      await seekRetainedLinkedGame(
        container,
        ChessBoardProviderParams(
          game: _dummyGame(pgn: long),
          index: 0,
          initialMoveIndex: params.fen ? null : 4,
          initialFen: params.fen ? target : null,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final analysis = container.read(provider).requireValue.analysisState;
      expect(analysis.currentMoveIndex, 4);
      expect(analysis.position.fen, target);
    });
  }

  test(
    'a move that arrives during an engine preview can be linked to',
    () async {
      const pgn = '[Result "*"]\n\n1. e4 e5 *';
      final updates = StreamController<Map<String, dynamic>?>();
      addTearDown(updates.close);
      final container = _createContainer(
        updates: updates.stream,
        gameRepository: _StaticGameRepository(pgn),
        stubEvaluation: true,
      );
      addTearDown(container.dispose);
      container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
      final params = ChessBoardProviderParams(
        game: _dummyGame(pgn: pgn),
        index: 0,
      );
      final provider = chessBoardScreenProviderNew(params);
      final watch = container.listen(provider, (_, __) {});
      addTearDown(watch.close);
      await _waitFor(
        container,
        params,
        () => container.read(provider).valueOrNull?.analysisState.game != null,
      );
      const next = '[Result "*"]\n\n1. e4 e5 2. Nf3 *';
      final line = ChessGame.fromPgn('test-game-1', next).mainline;
      container
          .read(provider.notifier)
          .previewPrincipalVariationMoveAt(
            AnalysisLine(moves: [Move.parse('d2d4')!], sanMoves: const ['d4']),
            0,
            0,
          );
      expect(container.read(provider).requireValue.isPvPreviewActive, isTrue);
      container
          .read(provider.notifier)
          .applyNavigationGameSnapshot(
            _dummyGame(pgn: next, fen: line.last.fen, lastMove: 'g1f3'),
          );
      await Future<void>.delayed(Duration.zero);
      await seekRetainedLinkedGame(
        container,
        ChessBoardProviderParams(
          game: params.game,
          index: 0,
          initialMoveIndex: 2,
        ),
      );
      final state = container.read(provider).requireValue;
      expect(state.isPvPreviewActive, isFalse);
      expect(state.analysisState.currentMoveIndex, 2);
    },
  );

  for (final byFen in [false, true]) {
    test('a link finds the game\'s own move after the reader promoted a line '
        '(fen: $byFen)', () async {
      const pgn = '[Result "1-0"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0';
      // The same game with 2. d4 on top and the moves played as a side line.
      const edited =
          '[Result "1-0"]\n\n1. e4 e5 2. d4 (2. Nf3 Nc6 3. Bb5 a6) exd4 3. c3 dxc3 1-0';
      final container = _createContainer(
        gameRepository: _StaticGameRepository(edited),
        stubEvaluation: true,
      );
      addTearDown(container.dispose);
      container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
      final open = ChessBoardProviderParams(
        game: _dummyGame(pgn: edited, gameStatus: GameStatus.whiteWins),
        index: 0,
      );
      final provider = chessBoardScreenProviderNew(open);
      final watch = container.listen(provider, (_, __) {});
      addTearDown(watch.close);
      await _waitFor(
        container,
        open,
        () => container.read(provider).valueOrNull?.analysisState.game != null,
      );
      // 2... Nc6, where the edited line plays 2... exd4.
      final target = ChessGame.fromPgn('test-game-1', pgn).mainline[3].fen;
      await seekRetainedLinkedGame(
        container,
        ChessBoardProviderParams(
          game: _dummyGame(pgn: pgn, gameStatus: GameStatus.whiteWins),
          index: 0,
          initialMoveIndex: byFen ? null : 3,
          initialFen: byFen ? target : null,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        container.read(provider).requireValue.analysisState.position.fen,
        target,
      );
    });
  }

  test('own moves at the end of a live game opened by a position are a side '
      'line, and the game goes on', () async {
    const pgn = '[Result "*"]\n\n1. e4 e5 2. Nf3 *';
    final fen = ChessGame.fromPgn('test-game-1', pgn).mainline.last.fen;
    final container = _createContainer(
      gameRepository: _StaticGameRepository(pgn),
      stubEvaluation: true,
    );
    addTearDown(container.dispose);
    container.read(currentlyVisiblePageIndexProvider.notifier).state = 99;
    final params = ChessBoardProviderParams(
      game: _dummyGame(pgn: pgn),
      index: 0,
      initialFen: fen,
    );
    final provider = chessBoardScreenProviderNew(params);
    final watch = container.listen(provider, (_, __) {});
    addTearDown(watch.close);
    await _waitFor(
      container,
      params,
      () => container.read(provider).valueOrNull?.analysisState.game != null,
    );
    container.read(provider.notifier).onAnalysisMove(Move.parse('d7d6')!);
    await Future<void>.delayed(Duration.zero);
    final game = container.read(provider).requireValue.analysisState.game!;
    expect(game.mainline, hasLength(3));
    expect(game.mainline.last.variations, hasLength(1));
  });
}
