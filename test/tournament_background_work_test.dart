import 'dart:async';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';

import 'package:chessever2/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Storage extends GamesLocalStorage {
  _Storage(super.ref);
  Future<List<Games>>? cached;
  Future<List<Games>>? fresh;
  List<Games>? preview;

  @override
  Future<List<Games>> getCachedGames(String tourId) async =>
      cached == null ? <Games>[] : await cached!;
  @override
  Future<Map<String, DateTime?>> getRoundStarts(String tourId) async =>
      const {};
  @override
  Future<void> saveRoundStarts(
    String tourId,
    Map<String, DateTime?> starts,
  ) async {}
  @override
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
    bool rethrowErrors = false,
  }) async {
    if (preview != null) onPriorityRound?.call(preview!);
    return fresh == null
        ? [
          Games(
            id: 'g',
            roundId: 'r',
            roundSlug: 'r',
            tourId: tourId,
            tourSlug: tourId,
            status: '*',
          ),
        ]
        : await fresh!;
  }
}

class _Rounds extends RoundRepository {
  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async => [];
  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async => null;
}

class _Repository extends GameRepository {
  List<Games> snapshots = [];
  final snapshotRequests = <List<String>>[];
  @override
  Future<List<Games>> getGamesByIds(List<String> ids) async {
    snapshotRequests.add(ids);
    return snapshots.where((game) => ids.contains(game.id)).toList();
  }

  int polls = 0;
  bool hasOldRound = false;
  bool failsWhole = false;
  final asked = <Set<String>?>[];
  String status = '*';
  Future<List<TourGameSafetyNetSnapshot>>? pending;
  final updates = StreamController<TourGameSafetyNetSnapshot?>.broadcast();
  List<Player>? players;
  int subscriptions = 0;
  @override
  Stream<TourGameSafetyNetSnapshot?> watchTourStandingsChanges(String tourId) {
    subscriptions++;
    return updates.stream;
  }

  @override
  Future<List<TourGameSafetyNetSnapshot>> getTourGamesSafetyNet(
    String tourId, {
    Set<String>? roundIds,
  }) async {
    polls++;
    asked.add(roundIds);
    if (failsWhole && roundIds == null) throw StateError('offline');
    if (pending != null) return pending!;
    return [
      if (roundIds == null && hasOldRound)
        const TourGameSafetyNetSnapshot(
          id: 'old',
          roundId: 'done',
          roundSlug: 'r',
          status: '1-0',
        ),
      TourGameSafetyNetSnapshot(
        id: 'g',
        roundId: 'r',
        roundSlug: 'r',
        status: status,
        players: players,
      ),
    ];
  }
}

final _selectedTour = tourDetailScreenProviderOverride(
  TourDetailViewModel(
    aboutTourModel: const AboutTourModel(
      id: 'tour',
      slug: 'tour',
      name: 'Tour',
      description: '',
      imageUrl: '',
      players: [],
      timeControl: '',
      date: '',
      location: '',
      websiteUrl: '',
      standingsUrl: '',
      tourUrl: '',
      groupBroadcastId: 'event',
    ),
    liveTourIds: const [],
    tours: const [],
  ),
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder',
    );
  });

  Games game(String id) => Games(
    id: id,
    roundId: 'r',
    roundSlug: 'r',
    tourId: 'tour',
    tourSlug: 'tour',
    status: '*',
  );

  for (final failBackground in [false, true]) {
    testWidgets(
      'round preview stays usable with complete catalog pending: failure=$failBackground',
      (tester) async {
        final fresh = Completer<List<Games>>();
        final container = ProviderContainer(
          overrides: [
            roundRepositoryProvider.overrideWithValue(_Rounds()),
            gamesLocalStorage.overrideWith(
              (ref) =>
                  _Storage(ref)
                    ..preview = [game('current')]
                    ..fresh = fresh.future,
            ),
          ],
        );
        final subscription = container.listen(
          completeGamesTourProvider('tour'),
          (_, __) {},
        );
        final futureSubscription = container.listen(
          completeGamesTourFutureProvider('tour'),
          (_, __) {},
        );
        await tester.pump();
        expect(
          container.read(gamesTourProvider('tour')).valueOrNull?.single.id,
          'current',
        );
        expect(
          container.read(completeGamesTourProvider('tour')).isLoading,
          isTrue,
        );
        expect(
          container.read(completeGamesTourFutureProvider('tour')).isLoading,
          isTrue,
        );
        if (failBackground) {
          fresh.completeError(StateError('offline'));
        } else {
          fresh.complete([game('current'), game('older')]);
        }
        await tester.pump();
        expect(
          container.read(gamesTourProvider('tour')).valueOrNull?.first.id,
          'current',
        );
        final complete = container.read(completeGamesTourProvider('tour'));
        expect(complete.hasError, failBackground);
        expect(
          container.read(completeGamesTourFutureProvider('tour')).hasError,
          failBackground,
        );
        if (!failBackground) expect(complete.valueOrNull?.length, 2);
        futureSubscription.close();
        subscription.close();
        container.dispose();
        await tester.pump(const Duration(milliseconds: 1));
      },
    );
  }

  testWidgets('saved roster paints before a slow fresh load', (tester) async {
    final fresh = Completer<List<Games>>();
    final container = ProviderContainer(
      overrides: [
        roundRepositoryProvider.overrideWithValue(_Rounds()),
        gamesLocalStorage.overrideWith(
          (ref) =>
              _Storage(ref)
                ..cached = Future.value([game('cached')])
                ..fresh = fresh.future,
        ),
      ],
    );
    final subscription = container.listen(
      gamesTourProvider('tour'),
      (_, __) {},
    );
    await tester.pump();
    expect(
      container.read(gamesTourProvider('tour')).valueOrNull?.single.id,
      'cached',
    );
    fresh.complete([game('fresh')]);
    await tester.pump();
    expect(
      container.read(gamesTourProvider('tour')).valueOrNull?.single.id,
      'fresh',
    );
    expect(container.read(completeGamesTourProvider('tour')).hasValue, isTrue);
    subscription.close();
    container.dispose();
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('late disk cache cannot overwrite the fresh roster', (
    tester,
  ) async {
    final cached = Completer<List<Games>>();
    final container = ProviderContainer(
      overrides: [
        roundRepositoryProvider.overrideWithValue(_Rounds()),
        gamesLocalStorage.overrideWith(
          (ref) =>
              _Storage(ref)
                ..cached = cached.future
                ..fresh = Future.value([game('fresh')]),
        ),
      ],
    );
    final subscription = container.listen(
      gamesTourProvider('tour'),
      (_, __) {},
    );
    await tester.pump();
    cached.complete([game('stale')]);
    await tester.pump();
    expect(
      container.read(gamesTourProvider('tour')).valueOrNull?.single.id,
      'fresh',
    );
    subscription.close();
    container.dispose();
    await tester.pump(const Duration(milliseconds: 1));
  });

  for (final streamedResult in [false, true]) {
    testWidgets(
      'a result-only poll keeps the played board (streamed result: $streamedResult)',
      (tester) async {
        const start =
            'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
        // Board 1 in round 11 of the December 3, 2026 3+0 Thursday.
        const live = '8/5p2/1Pb2BkP/4K1P1/8/8/8/8 w - - 9 71';
        const end = '8/5p2/1PbK1BkP/6P1/8/8/8/8 b - - 10 71';
        final pairing = game('g').copyWith(
          fen: start,
          isPgnDeferred: streamedResult,
          players: [
            for (final name in ['White', 'Black'])
              Player.fromJson({'name': name}),
          ],
        );
        final finished = pairing.copyWith(
          status: '1-0',
          fen: end,
          lastMove: 'e5d6',
          isPgnDeferred: false,
          lastMoveTime: DateTime.utc(2026, 12, 3, 17, 21, 51),
        );
        final repository = _Repository()
          ..snapshots = [pairing.copyWith(isPgnDeferred: false)];
        final moves = StreamController<Map<String, LiveGameUpdate>>.broadcast();
        final batch = LiveGamesBatchKey(scopeId: 'round', gameIds: ['g']);
        final container = ProviderContainer(
          overrides: [
            roundRepositoryProvider.overrideWithValue(_Rounds()),
            gameRepositoryProvider.overrideWithValue(repository),
            gamesLocalStorage.overrideWith(
              (ref) => _Storage(ref)..fresh = Future.value([pairing]),
            ),
            tournamentDetailVisibleProvider.overrideWith((ref) => true),
            gameUpdatesBatchStreamProvider.overrideWith(
              (ref, key) => moves.stream,
            ),
          ],
        );
        final roster = container.listen(gamesTourProvider('tour'), (_, __) {});
        final rendered = <GamesTourModel>[];
        final card = UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (_, ref, __) {
              final row = ref
                  .watch(gamesTourProvider('tour'))
                  .valueOrNull
                  ?.single;
              if (row != null) {
                rendered.add(
                  watchLiveGamePosition(
                    ref,
                    GamesTourModel.fromGameIndex(row),
                    batchKey: batch,
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),
        );
        try {
          await tester.pumpWidget(card);
          await tester.pumpAndSettle();
          expect(moves.hasListener, isTrue);
          expect(repository.snapshotRequests.length, streamedResult ? 1 : 0);
          moves.add({
            'g': const LiveGameUpdate(gameId: 'g', fen: live, status: '*'),
          });
          await tester.pump();
          await tester.pumpAndSettle();
          expect(rendered.last.fen, live);
          if (streamedResult) {
            moves.add({
              'g': LiveGameUpdate(
                gameId: 'g',
                fen: end,
                lastMove: 'e5d6',
                lastMoveTime: finished.lastMoveTime!.toIso8601String(),
                status: '1-0',
              ),
            });
            await tester.pump();
            await tester.pumpAndSettle();
            expect(rendered.last.fen, end);
            expect(rendered.last.gameStatus, GameStatus.whiteWins);
          }
          rendered.clear();
          repository.snapshotRequests.clear();
          repository.snapshots = [finished];
          repository.status = '1-0';
          await tester.pump(const Duration(seconds: 46));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pump();
          expect(rendered.last.gameStatus, GameStatus.whiteWins);
          expect(rendered.last.fen, end);
          expect(
            rendered.map((game) => game.fen),
            everyElement(isIn(streamedResult ? [end] : [live, end])),
          );
          expect(moves.hasListener, isFalse);
          await tester.pump(const Duration(seconds: 46));
          expect(repository.snapshotRequests, [
            ['g'],
          ]);

          // List recycling drops the card's live state but keeps the roster.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 1));
          await tester.pumpWidget(card);
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pumpAndSettle();
          expect(rendered.last.fen, end);
          expect(moves.hasListener, isFalse);

          repository.status = '1/2-1/2';
          repository.snapshots = [finished.copyWith(status: repository.status)];
          await tester.pump(const Duration(seconds: 46));
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pumpAndSettle();
          expect(rendered.last.gameStatus, GameStatus.draw);
          expect(rendered.last.fen, end);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          roster.close();
          container.dispose();
          await moves.close();
          await tester.pump(const Duration(milliseconds: 1));
        }
      },
    );
  }

  testWidgets('a new round keeps final positions from the refreshed roster', (
    tester,
  ) async {
    final repository = _Repository();
    final pairing = game('g');
    final finished = pairing.copyWith(
      status: '1-0',
      fen: '8/5p2/1PbK1BkP/6P1/8/8/8/8 b - - 10 71',
    );
    final nextBoard = game('new');
    final container = ProviderContainer(
      overrides: [
        roundRepositoryProvider.overrideWithValue(_Rounds()),
        gameRepositoryProvider.overrideWithValue(repository),
        gamesLocalStorage.overrideWith(
          (ref) => _Storage(ref)..fresh = Future.value([pairing]),
        ),
        tournamentDetailVisibleProvider.overrideWith((ref) => true),
      ],
    );
    final storage =
        container.listen(gamesLocalStorage, (_, __) {}).read() as _Storage;
    final roster = container.listen(gamesTourProvider('tour'), (_, __) {});
    await tester.pump();
    storage.fresh = Future.value([finished, nextBoard]);
    repository.pending = Future.value([
      const TourGameSafetyNetSnapshot(id: 'g', status: '1-0'),
      const TourGameSafetyNetSnapshot(id: 'new', status: '*'),
    ]);
    await tester.pump(const Duration(seconds: 46));
    expect(roster.read().requireValue.first.fen, finished.fen);
    expect(roster.read().requireValue.last.id, nextBoard.id);
    expect(repository.snapshotRequests, isEmpty);
    container.dispose();
    await tester.pump(const Duration(milliseconds: 1));
  });

  for (final mode in [
    TournamentDetailScreenMode.standings,
    TournamentDetailScreenMode.players,
    TournamentDetailScreenMode.bracket,
  ]) {
    testWidgets('results refresh while $mode stays open', (tester) async {
      final repository = _Repository();
      final container = ProviderContainer(
        overrides: [
          roundRepositoryProvider.overrideWithValue(_Rounds()),
          gameRepositoryProvider.overrideWithValue(repository),
          gamesLocalStorage.overrideWith(_Storage.new),
          tournamentDetailVisibleProvider.overrideWith((ref) => true),
          selectedTourModeProvider.overrideWith((ref) => mode),
        ],
      );
      container.listen(gamesTourProvider('tour'), (_, __) {});
      await tester.pump();
      repository.status = '1-0';
      await tester.pump(const Duration(seconds: 46));
      expect(
        container.read(gamesTourProvider('tour')).requireValue.single.status,
        '1-0',
      );
      container.dispose();
      await tester.pump(Duration.zero);
    });
  }

  for (final mode in [
    TournamentDetailScreenMode.standings,
    TournamentDetailScreenMode.players,
    TournamentDetailScreenMode.bracket,
  ]) {
    testWidgets(
      'realtime results and retractions update $mode before polling',
      (tester) async {
        final repository = _Repository();
        final container = ProviderContainer(
          overrides: [
            roundRepositoryProvider.overrideWithValue(_Rounds()),
            gameRepositoryProvider.overrideWithValue(repository),
            gamesLocalStorage.overrideWith(_Storage.new),
            tournamentDetailVisibleProvider.overrideWith((ref) => true),
            selectedTourModeProvider.overrideWith((ref) => mode),
          ],
        );
        final subscription = container.listen(
          gamesTourProvider('tour'),
          (_, __) {},
        );
        await tester.pump();
        for (final status in ['1-0', '1/2-1/2', '0-1', '*']) {
          repository.updates.add(
            TourGameSafetyNetSnapshot(
              id: 'g',
              roundId: 'r',
              roundSlug: 'r',
              status: status,
            ),
          );
          await tester.pump();
          expect(
            container
                .read(gamesTourProvider('tour'))
                .requireValue
                .single
                .status,
            status,
          );
          expect(repository.polls, 0);
        }
        expect(repository.updates.hasListener, isTrue);
        container.read(tournamentDetailVisibleProvider.notifier).state = false;
        await tester.pump(Duration.zero);
        expect(repository.updates.hasListener, isFalse);
        container.read(tournamentDetailVisibleProvider.notifier).state = true;
        await tester.pump(Duration.zero);
        expect(repository.subscriptions, 2);
        subscription.close();
        await tester.pump(Duration.zero);
        expect(repository.updates.hasListener, isFalse);
        container.dispose();
        await repository.updates.close();
      },
    );
  }

  testWidgets('only the rounds in play are read, the whole event once a minute', (
    tester,
  ) async {
    final repository = _Repository()..hasOldRound = true;
    final roster = [
      game('g'),
      game('old').copyWith(roundId: 'done', status: '1-0'),
    ];
    final container = ProviderContainer(
      overrides: [
        roundRepositoryProvider.overrideWithValue(_Rounds()),
        gameRepositoryProvider.overrideWithValue(repository),
        gamesLocalStorage.overrideWith(
          (ref) => _Storage(ref)..fresh = Future.value(roster),
        ),
        tournamentDetailVisibleProvider.overrideWith((ref) => true),
        _selectedTour,
      ],
    );
    container.listen(gamesTourProvider('tour'), (_, __) {});
    await tester.pump();
    await tester.pump(const Duration(minutes: 10));
    final whole = repository.asked.where((rounds) => rounds == null).length;
    // It was the whole event every five seconds: 120 times.
    expect(repository.polls, inInclusiveRange(55, 62));
    expect(whole, inInclusiveRange(9, 11));
    expect(repository.asked.nonNulls.every((rounds) => rounds.single == 'r'), isTrue);
    // A check of one round keeps the games of the others.
    expect(
      container.read(gamesTourProvider('tour')).requireValue.map((g) => g.id),
      ['g', 'old'],
    );
    container.dispose();
    await tester.pump(Duration.zero);
  });

  testWidgets('the whole event is read at once when there is a reason', (
    tester,
  ) async {
    final repository = _Repository();
    final container = ProviderContainer(
      overrides: [
        roundRepositoryProvider.overrideWithValue(_Rounds()),
        gameRepositoryProvider.overrideWithValue(repository),
        gamesLocalStorage.overrideWith(
          (ref) => _Storage(ref)..fresh = Future.value([game('g')]),
        ),
        tournamentDetailVisibleProvider.overrideWith((ref) => true),
        _selectedTour,
      ],
    );
    container.listen(gamesTourProvider('tour'), (_, __) {});
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(repository.asked, [
      {'r'},
    ]);

    // A tie-break is created while the page is open.
    container.read(gamesTourProvider('tour').notifier).noteRounds([
      for (final id in ['r', 'tie-break'])
        Round(
          id: id,
          slug: id,
          tourId: 'tour',
          tourSlug: 'tour',
          name: id,
          createdAt: DateTime.utc(2026),
          startsAt: null,
          url: '',
        ),
    ]);
    await tester.pump(const Duration(seconds: 10));
    expect(repository.asked, hasLength(2));
    expect(repository.asked.last, isNull);

    // Back after half an hour on another screen.
    final visible = container.read(tournamentDetailVisibleProvider.notifier);
    visible.state = false;
    await tester.pump(const Duration(minutes: 30));
    expect(repository.asked, hasLength(2));
    visible.state = true;
    await tester.pump(const Duration(seconds: 3));
    expect(repository.asked, hasLength(3));
    expect(repository.asked.last, isNull);

    // While the whole read fails, the rounds in play are still read.
    repository.failsWhole = true;
    while (repository.asked.last != null || repository.polls == 3) {
      await tester.pump(const Duration(seconds: 10));
    }
    await tester.pump(const Duration(seconds: 40));
    expect(repository.asked.reversed.take(5), [
      null,
      {'r'},
      null,
      {'r'},
      null,
    ]);
    container.dispose();
    await tester.pump(Duration.zero);
  });

  testWidgets('an older HTTP snapshot cannot undo a realtime result', (
    tester,
  ) async {
    final pending = Completer<List<TourGameSafetyNetSnapshot>>();
    final repository = _Repository()..pending = pending.future;
    final container = ProviderContainer(
      overrides: [
        roundRepositoryProvider.overrideWithValue(_Rounds()),
        gameRepositoryProvider.overrideWithValue(repository),
        gamesLocalStorage.overrideWith(_Storage.new),
        tournamentDetailVisibleProvider.overrideWith((ref) => true),
        selectedTourModeProvider.overrideWith(
          (ref) => TournamentDetailScreenMode.standings,
        ),
      ],
    );
    container.listen(gamesTourProvider('tour'), (_, __) {});
    await tester.pump();
    repository.updates.add(
      null,
    ); // subscription/reconnect reconciles immediately
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(repository.polls, 1);
    repository.updates.add(
      const TourGameSafetyNetSnapshot(
        id: 'g',
        roundId: 'r',
        roundSlug: 'r',
        status: '1-0',
      ),
    );
    await tester.pump();
    pending.complete([
      const TourGameSafetyNetSnapshot(
        id: 'g',
        roundId: 'r',
        roundSlug: 'r',
        status: '*',
      ),
    ]);
    await tester.pump();
    expect(
      container.read(gamesTourProvider('tour')).requireValue.single.status,
      '1-0',
    );
    container.dispose();
    await repository.updates.close();
  });

  testWidgets('failed or stuck polling recovers without overlapping requests', (
    tester,
  ) async {
    final repository = _Repository()
      ..pending = Completer<List<TourGameSafetyNetSnapshot>>().future;
    final container = ProviderContainer(
      overrides: [
        roundRepositoryProvider.overrideWithValue(_Rounds()),
        gameRepositoryProvider.overrideWithValue(repository),
        gamesLocalStorage.overrideWith(_Storage.new),
        tournamentDetailVisibleProvider.overrideWith((ref) => true),
        selectedTourModeProvider.overrideWith(
          (ref) => TournamentDetailScreenMode.standings,
        ),
      ],
    );
    container.listen(gamesTourProvider('tour'), (_, __) {});
    await tester.pump();
    repository.updates.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    repository.updates.add(null);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(repository.polls, 1);
    await tester.pump(const Duration(seconds: 10));
    repository.pending = null;
    repository.status = '0-1';
    await tester.pump(const Duration(milliseconds: 200));
    expect(repository.polls, 2);
    expect(
      container.read(gamesTourProvider('tour')).requireValue.single.status,
      '0-1',
    );
    container.dispose();
    await repository.updates.close();
  });

  testWidgets('board switcher cannot restart covered tournament polling', (
    tester,
  ) async {
    final repository = _Repository();
    final container = ProviderContainer(
      overrides: [
        roundRepositoryProvider.overrideWithValue(_Rounds()),
        gameRepositoryProvider.overrideWithValue(repository),
        gamesLocalStorage.overrideWith(_Storage.new),
        tournamentDetailVisibleProvider.overrideWith((ref) => true),
        _selectedTour,
      ],
    );
    final subscription = container.listen(
      gamesTourProvider('tour'),
      (_, __) {},
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(repository.polls, 1);
    container.read(tournamentDetailVisibleProvider.notifier).state = false;
    container.read(shouldStreamProvider.notifier).state = false;
    await tester.pump();
    // This is the existing switcher action in chess_board_screen_new.dart.
    container.read(shouldStreamProvider.notifier).state = true;
    await tester.pump(const Duration(seconds: 30));
    expect(repository.polls, 1);
    container.read(tournamentDetailVisibleProvider.notifier).state = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(repository.polls, 2);
    subscription.close();
    container.dispose();
    await tester.pump(const Duration(milliseconds: 1));
  });
}
