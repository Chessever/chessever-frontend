import 'dart:async';

import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/for_you_games_logic.dart';
import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/local_storage/for_you/for_you_feed_local_storage.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Speed Chess Championship 2026, 2026-12-16 ~18:00Z: one tour, one round per
// stage. The quarterfinal round (`qhktidXj`) held Lazavik–Praggnanandhaa,
// finished at 17:20; the round of 16 (`60IswAYI`) held Caruana–Sindarov,
// started at 17:30 and still being played. Today kept showing the finished
// quarterfinal: the event and the round of 16 were already live, so nothing
// the feed listened to changed when the new match started. Same rule and
// fixture as desktop (`chessever_frontend_desktop` PR #470).
void main() {
  group('forYouEventsNeedingLiveRepick', () {
    ForYouEventGamesSnapshot row(List<Games> games) =>
        buildForYouTopGamesSnapshot(
          eventId: _eventId,
          games: games,
          maxGames: kGamesPerEvent,
        );

    test('a row of finished games while another match is live is stale', () {
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [
            (eventId: _eventId, liveGameIds: {'caruana-sindarov-7'}),
          ],
          snapshots: {_eventId: row(_quarterfinal)},
          lastRequested: const {},
          maxGames: kGamesPerEvent,
        ),
        {_eventId},
      );
    });

    test('a row already showing the boards in play is kept', () {
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [
            (eventId: _eventId, liveGameIds: {'caruana-sindarov-7'}),
          ],
          snapshots: {
            _eventId: row([_live('caruana-sindarov-7'), ..._roundOf16Done]),
          },
          lastRequested: const {},
          maxGames: kGamesPerEvent,
        ),
        isEmpty,
      );
    });

    test('a row full of live boards is kept when more are live', () {
      final live = [for (var i = 0; i < 30; i++) _live('open-$i')];
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [
            (eventId: _eventId, liveGameIds: {for (final g in live) g.id}),
          ],
          snapshots: {_eventId: row(live)},
          lastRequested: const {},
          maxGames: kGamesPerEvent,
        ),
        isEmpty,
      );
    });

    test('a board the row shows in play that has stopped is stale', () {
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [(eventId: _eventId, liveGameIds: <String>{})],
          snapshots: {
            _eventId: row([_live('caruana-sindarov-7'), ..._roundOf16Done]),
          },
          lastRequested: const {},
          maxGames: kGamesPerEvent,
        ),
        {_eventId},
      );
    });

    test('one live set is asked for once', () {
      expect(
        forYouEventsNeedingLiveRepick(
          liveBoards: [
            (eventId: _eventId, liveGameIds: {'caruana-sindarov-7'}),
          ],
          snapshots: {_eventId: row(_quarterfinal)},
          lastRequested: {
            _eventId: forYouLiveBoardsSignature({'caruana-sindarov-7'}),
          },
          maxGames: kGamesPerEvent,
        ),
        isEmpty,
      );
    });
  });

  test(
    'Today switches to the live match of a shared round, then follows '
    'it to the next game, and fetches nothing more while nothing changes',
    () {
      fakeAsync((async) {
        final games = _Boards();
        final container = _container(games);
        final feed = container.listen(forYouEventsProvider, (_, __) {});
        List<String>? shown() => container
            .read(forYouTopGamesSnapshotCacheProvider)[_eventId]
            ?.visibleGames
            .map((game) => game.gameId)
            .toList();

        async.elapse(const Duration(milliseconds: 100));
        expect(shown(), _quarterfinal.take(kGamesPerEvent).map((g) => g.id));

        // Caruana–Sindarov starts. Today is on screen, the app in front.
        games.inPlay = [_live('caruana-sindarov-1')];
        container.read(forYouSurfaceVisibleProvider.notifier).state = true;
        final check = container.listen(
          forYouLiveBoardCheckProvider,
          (_, __) {},
        );
        async.elapse(const Duration(seconds: 1));
        expect(shown()?.first, 'caruana-sindarov-1');
        expect(shown(), isNot(contains('lazavik-pragg-1')));

        // Its first game ends and the second starts: the next check follows.
        games.inPlay = [_live('caruana-sindarov-2')];
        async.elapse(kForYouLiveBoardCheckInterval);
        expect(shown()?.first, 'caruana-sindarov-2');

        // Nothing changes: the light check runs, no top-games read follows.
        final reads = games.topGameReads;
        final checks = games.liveChecks;
        async.elapse(kForYouLiveBoardCheckInterval * 3);
        expect(games.topGameReads, reads);
        expect(games.liveChecks, checks + 3);

        check.close();
        feed.close();
        container.dispose();
      });
    },
  );

  test('no checks while the app is in the background or Today is hidden, '
      'one at once on return', () {
    fakeAsync((async) {
      final games = _Boards();
      final container = _container(games);
      final feed = container.listen(forYouEventsProvider, (_, __) {});
      final check = container.listen(forYouLiveBoardCheckProvider, (_, __) {});
      async.elapse(const Duration(milliseconds: 100));

      // Never visible yet (the app started in the background).
      async.elapse(kForYouLiveBoardCheckInterval * 3);
      expect(games.liveChecks, 0);

      final visible = container.read(forYouSurfaceVisibleProvider.notifier);
      visible.state = true;
      async.elapse(const Duration(milliseconds: 10));
      expect(games.liveChecks, 1);

      // Paused: `ForYouGamesWidget` clears the surface signal.
      visible.state = false;
      async.elapse(kForYouLiveBoardCheckInterval * 5);
      expect(games.liveChecks, 1);

      // Resumed: one check at once, then every interval.
      games.inPlay = [_live('caruana-sindarov-1')];
      visible.state = true;
      async.elapse(const Duration(milliseconds: 10));
      expect(games.liveChecks, 2);
      expect(
        container
            .read(forYouTopGamesSnapshotCacheProvider)[_eventId]
            ?.visibleGames
            .first
            .gameId,
        'caruana-sindarov-1',
      );

      // Streams off (a board pushed over Today): no checks either.
      container.read(liveStreamHoldsProvider.notifier).hold(streams: false);
      async.elapse(kForYouLiveBoardCheckInterval * 3);
      expect(games.liveChecks, 2);

      check.close();
      feed.close();
      container.dispose();
    });
  });

  test(
    'a server still answering the finished match is asked once per change',
    () {
      fakeAsync((async) {
        final games = _Boards()..serverFollowsLiveBoards = false;
        final container = _container(games);
        final feed = container.listen(forYouEventsProvider, (_, __) {});
        async.elapse(const Duration(milliseconds: 100));
        final initialReads = games.topGameReads;

        games.inPlay = [_live('caruana-sindarov-1')];
        container.read(forYouSurfaceVisibleProvider.notifier).state = true;
        final check = container.listen(
          forYouLiveBoardCheckProvider,
          (_, __) {},
        );
        async.elapse(kForYouLiveBoardCheckInterval * 5);
        expect(games.topGameReads, initialReads + 1);

        games.inPlay = [_live('caruana-sindarov-2')];
        async.elapse(kForYouLiveBoardCheckInterval * 5);
        expect(games.topGameReads, initialReads + 2);

        check.close();
        feed.close();
        container.dispose();
      });
    },
  );

  // 2026-12-22: Home stayed empty while the database was slow, and an open
  // Home kept its old rows after one failed read.
  test('Today left open re-reads its list in place, asks again for a match '
      'whose read failed, and rests while hidden', () {
    fakeAsync((async) {
      final games = _Boards();
      final feedRepository = _Feed();
      final start = DateTime.now();
      final container = _container(
        games,
        feed: feedRepository,
        now: () => start.add(async.elapsed),
      );
      final feed = container.listen(forYouEventsProvider, (_, _) {});
      final loading = <bool>[];
      container.read(forYouSurfaceVisibleProvider.notifier).state = true;
      final check = container.listen(forYouLiveBoardCheckProvider, (_, _) {});
      async.elapse(const Duration(seconds: 1));
      container.listen(
        forYouEventsProvider,
        (_, next) => loading.add(next.isLoading),
      );
      ForYouState shown() => container.read(forYouEventsProvider);

      // The new match starts while the server fails, then recovers.
      games
        ..failing = true
        ..inPlay = [_live('caruana-sindarov-1')];
      async.elapse(const Duration(minutes: 1));
      games.failing = false;
      async.elapse(const Duration(minutes: 2));
      expect(
        container
            .read(forYouTopGamesSnapshotCacheProvider)[_eventId]
            ?.visibleGames
            .first
            .gameId,
        'caruana-sindarov-1',
      );

      // An outage as the list comes due: rows stay, tries thin out, and the
      // new event is there after it.
      feedRepository
        ..failing = true
        ..extra = true;
      // Only the small live-board query still answers: it names a match the
      // rows cannot show, so it must not vouch for them.
      games
        ..failing = true
        ..inPlay = [_live('caruana-sindarov-2')];
      final before = feedRepository.reads;
      async.elapse(const Duration(minutes: 12));
      expect(feedRepository.reads - before, inInclusiveRange(4, 14));
      expect(shown().events.map((event) => event.id), [_eventId]);
      expect(shown().savedAt, isNotNull);
      feedRepository.failing = false;
      games.failing = false;
      async.elapse(const Duration(minutes: 3));
      expect(shown().events, hasLength(2));
      expect(shown().savedAt, isNull);
      expect(loading, isNot(contains(true)));

      // Hidden: nothing is asked. Back: one read of the list.
      container.read(forYouSurfaceVisibleProvider.notifier).state = false;
      final reads = feedRepository.reads;
      final boardReads = games.topGameReads + games.liveChecks;
      async.elapse(const Duration(hours: 1));
      expect(feedRepository.reads, reads);
      expect(games.topGameReads + games.liveChecks, boardReads);
      container.read(forYouSurfaceVisibleProvider.notifier).state = true;
      unawaited(
        container.read(forYouEventsProvider.notifier).refreshForVisibility(),
      );
      async.elapse(const Duration(seconds: 5));
      expect(feedRepository.reads, reads + 1);

      check.close();
      feed.close();
      container.dispose();
      async.elapse(Duration.zero); // Riverpod's own cleanup.
      expect(async.pendingTimers, isEmpty);
    });
  });
}

const _eventId = 'gb_fqCjSUpE';
const _tourId = 'fqCjSUpE';
const _quarterfinalRound = 'qhktidXj';
const _roundOf16 = '60IswAYI';

ProviderContainer _container(
  _Boards games, {
  _Feed? feed,
  DateTime Function()? now,
}) => ProviderContainer(
  overrides: [
    forYouEventsProvider.overrideWith((ref) {
      ref.keepAlive();
      return ForYouNotifier(ref, now: now);
    }),
    groupBroadcastRepositoryProvider.overrideWithValue(feed ?? _Feed()),
    gameRepositoryProvider.overrideWithValue(games),
    forYouFeedLocalStorageProvider.overrideWithValue(
      ForYouFeedLocalStorage(_Database()),
    ),
    favoriteEventsProvider.overrideWith(_Stars.new),
    favoritePlayersProviderNew.overrideWith(_Players.new),
    liveGroupBroadcastIdsProvider.overrideWith(
      (ref) => Stream.value(const <String>[_eventId]),
    ),
    liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
    liveTourIdProvider.overrideWith((ref) => const Stream.empty()),
  ],
);

final _quarterfinal = [
  for (var i = 1; i <= 5; i++)
    _game(
      id: 'lazavik-pragg-$i',
      round: _quarterfinalRound,
      white: 'Lazavik, Denis',
      black: 'Praggnanandhaa R',
      status: '1-0',
      board: i,
    ),
];

final _roundOf16Done = [
  for (var i = 1; i <= 3; i++)
    _game(
      id: 'so-pragg-$i',
      round: _roundOf16,
      white: 'So, Wesley',
      black: 'Praggnanandhaa R',
      status: '1/2-1/2',
      board: i,
    ),
];

Games _live(String id) => _game(
  id: id,
  round: _roundOf16,
  white: 'Caruana, Fabiano',
  black: 'Sindarov, Javokhir',
  status: '*',
  board: null,
);

Games _game({
  required String id,
  required String round,
  required String white,
  required String black,
  required String status,
  required int? board,
}) => Games.fromJson({
  'id': id,
  'tour_id': _tourId,
  'tour_slug': 'speed-chess-championship-2026',
  'round_id': round,
  'round_slug': round,
  'name': '$white - $black',
  'search': ['$white - $black'],
  'status': status,
  'fen': 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
  'last_move': 'e7e5',
  'board_nr': board,
  'avg_elo': 2714,
  'players': [
    {'fed': 'USA', 'name': white, 'title': 'GM', 'rating': 2780},
    {'fed': 'UZB', 'name': black, 'title': 'GM', 'rating': 2760},
  ],
  'last_move_time': DateTime.now().toUtc().toIso8601String(),
});

/// The server: `get_for_you_top_games` answers with the boards in play
/// first when [serverFollowsLiveBoards], else always with the quarterfinal.
class _Boards implements GameRepository {
  List<Games> inPlay = const [];
  bool serverFollowsLiveBoards = true;
  bool failing = false;
  int topGameReads = 0;
  int liveChecks = 0;

  @override
  Future<Map<String, List<Games>>> getForYouTopGamesByEventIds({
    required List<String> eventIds,
    int boardsPerEvent = 4,
  }) async {
    topGameReads++;
    if (failing) throw TimeoutException('statement timeout');
    final rows = serverFollowsLiveBoards && inPlay.isNotEmpty
        ? [...inPlay, ..._roundOf16Done]
        : _quarterfinal;
    return {
      for (final id in eventIds)
        if (id == _eventId) id: rows,
    };
  }

  @override
  Future<List<({String gameId, String tourId, String roundId})>>
  getForYouLiveBoardRefs({
    required List<String> tourIds,
    required DateTime activeSince,
    int limit = 500,
  }) async {
    liveChecks++;
    return [
      for (final game in inPlay)
        if (tourIds.contains(game.tourId))
          (gameId: game.id, tourId: game.tourId, roundId: game.roundId),
    ];
  }

  @override
  Future<Map<String, List<int>>> getForYouFavoritePlayerFideIdsByEventIds({
    required List<String> eventIds,
    required List<int> favoriteFideIds,
  }) async => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected game call: ${invocation.memberName}');
}

class _Feed implements GroupBroadcastRepository {
  bool failing = false;

  /// A second event has entered the list.
  bool extra = false;
  int reads = 0;

  @override
  Future<List<GroupBroadcast>> getForYouGroupBroadcasts({
    int limit = 20,
    int offset = 0,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
    Set<String>? statusFilters,
  }) async {
    if (offset > 0) return const [];
    reads++;
    if (failing) throw TimeoutException('statement timeout');
    final now = DateTime.now();
    return [
      GroupBroadcast(
        id: _eventId,
        name: 'Speed Chess Championship 2026',
        search: const [],
        createdAt: now,
        dateStart: now.subtract(const Duration(days: 30)),
        dateEnd: now.add(const Duration(days: 3)),
        maxAvgElo: 2714,
      ),
      if (extra)
        GroupBroadcast(
          id: 'gb_new',
          name: 'New event',
          search: const [],
          createdAt: now,
          dateStart: now,
          dateEnd: now.add(const Duration(days: 3)),
          maxAvgElo: 2600,
        ),
    ];
  }

  @override
  Future<Map<String, List<String>>> getTourIdsByGroupBroadcastIds(
    List<String> groupBroadcastIds,
  ) async => {
    for (final id in groupBroadcastIds)
      if (id == _eventId) id: const [_tourId],
  };

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected broadcast call: ${invocation.memberName}');
}

class _Database implements AppDatabase {
  @override
  Future<CacheEntry?> getCache({
    required String key,
    String? userId,
    Duration? maxAge,
  }) async => null;

  @override
  Future<void> setCache({
    required String key,
    required String value,
    String? userId,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected database call: ${invocation.memberName}');
}

class _Stars extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}

class _Players extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [];
}
