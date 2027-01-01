import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/local_storage/for_you/for_you_feed_local_storage.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/for_you/providers/for_you_tab_provider.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/main.dart' show pageRouteObserver;
import 'package:chessever2/screens/group_event/widget/for_you_games_widget.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/widgets/generic_error_widget.dart';
import 'package:flutter/material.dart';

/// Answers each feed call with the next queued future; an exhausted queue
/// answers with one event.
class _BroadcastRepository implements GroupBroadcastRepository {
  final responses = <Future<List<GroupBroadcast>>>[];
  int calls = 0;

  @override
  Future<List<GroupBroadcast>> getForYouGroupBroadcasts({
    int limit = 20,
    int offset = 0,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
    Set<String>? statusFilters,
  }) {
    calls++;
    if (responses.isNotEmpty) return responses.removeAt(0);
    return Future.value([_broadcast('event-1')]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected broadcast call: ${invocation.memberName}');
}

class _GameRepository implements GameRepository {
  final responses = <Future<Map<String, List<Games>>>>[];
  int calls = 0;

  @override
  Future<Map<String, List<Games>>> getForYouTopGamesByEventIds({
    required List<String> eventIds,
    int boardsPerEvent = 4,
  }) {
    calls++;
    if (responses.isNotEmpty) return responses.removeAt(0);
    return Future.value({
      for (final eventId in eventIds) eventId: [_game()],
    });
  }

  @override
  Future<Map<String, List<int>>> getForYouFavoritePlayerFideIdsByEventIds({
    required List<String> eventIds,
    required List<int> favoriteFideIds,
  }) async => {};

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected game call: ${invocation.memberName}');
}

class _FavoritePlayers extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [];
}

class _FavoriteEvents extends FavoriteEventsNotifier {
  _FavoriteEvents(this.favorites);
  final List<FavoriteEvent> favorites;

  @override
  Future<List<FavoriteEvent>> build() async => favorites;
}

class _Database implements AppDatabase {
  /// The saved Today page, as the feed's local storage reads it back.
  CacheEntry? saved;

  @override
  Future<CacheEntry?> getCache({
    required String key,
    String? userId,
    Duration? maxAge,
  }) async => saved;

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

GroupBroadcast _broadcast(String id) => GroupBroadcast(
  id: id,
  name: id,
  createdAt: DateTime.utc(2026, 10, 1),
  search: const [],
);

Games _game([String id = 'game-1']) => Games(
  id: id,
  roundId: 'round-1',
  roundSlug: 'round-1',
  tourId: 'tour-1',
  tourSlug: 'tour-1',
  status: 'ongoing',
  lastMove: 'e2e4',
  players: [
    Player(
      name: 'White',
      title: 'GM',
      rating: 2700,
      fideId: 123,
      fed: 'USA',
      clock: 600,
      team: '',
    ),
    Player(
      name: 'Black',
      title: 'GM',
      rating: 2690,
      fideId: 456,
      fed: 'USA',
      clock: 600,
      team: '',
    ),
  ],
);

/// A wall clock the test moves by hand. It keeps running while an app is
/// suspended, unlike the timers [WidgetTester.pump] advances.
class _WallClock {
  DateTime now = DateTime.utc(2026, 10, 15, 9);
}

ProviderContainer _container({
  required _BroadcastRepository broadcasts,
  required _GameRepository games,
  required _WallClock clock,
  List<Override> extra = const [],
  List<FavoriteEvent> favoriteEvents = const [],
  _Database? database,
}) => ProviderContainer(
  overrides: [
    ...extra,
    forYouEventsProvider.overrideWith((ref) {
      ref.keepAlive();
      return ForYouNotifier(ref, now: () => clock.now);
    }),
    groupBroadcastRepositoryProvider.overrideWithValue(broadcasts),
    gameRepositoryProvider.overrideWithValue(games),
    forYouFeedLocalStorageProvider.overrideWithValue(
      ForYouFeedLocalStorage(database ?? _Database()),
    ),
    liveGroupBroadcastIdsProvider.overrideWith((ref) => Stream.value([])),
    liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
    liveTourIdProvider.overrideWith((ref) => const Stream.empty()),
    favoritePlayersProviderNew.overrideWith(_FavoritePlayers.new),
    favoriteEventsProvider.overrideWith(() => _FavoriteEvents(favoriteEvents)),
  ],
);

Future<void> _flush(WidgetTester tester) async {
  await tester.pump(Duration.zero);
  await tester.pump(Duration.zero);
}

/// Today with one line in place of its games.
class _Today extends StateNotifier<ForYouState> implements ForYouNotifier {
  _Today() : super(const ForYouState(error: 'No games'));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.isGetter ? false : Future<void>.value();
}

void main() {
  testWidgets('a feed request that never answers ends in a retryable error', (
    tester,
  ) async {
    final broadcasts = _BroadcastRepository()
      ..responses.addAll([
        Completer<List<GroupBroadcast>>().future,
        Completer<List<GroupBroadcast>>().future,
      ]);
    final container = _container(
      broadcasts: broadcasts,
      games: _GameRepository(),
      clock: _WallClock(),
    );
    addTearDown(container.dispose);

    container.read(forYouEventsProvider);
    await _flush(tester);
    expect(container.read(forYouEventsProvider).isLoading, isTrue);

    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 15));
    await _flush(tester);
    final failed = container.read(forYouEventsProvider);
    expect(broadcasts.calls, 2);
    expect(failed.isLoading, isFalse);
    expect(failed.events, isEmpty);
    expect(failed.error, contains('TimeoutException'));

    // The hung request no longer blocks the Retry button.
    unawaited(container.read(forYouEventsProvider.notifier).refresh());
    await _flush(tester);
    expect(broadcasts.calls, 3);
    expect(container.read(forYouEventsProvider).events.single.id, 'event-1');
    expect(container.read(forYouEventsProvider).error, isNull);
  });

  testWidgets(
    'a failed feed falls back to the saved page instead of an error',
    (tester) async {
      final broadcasts = _BroadcastRepository()
        ..responses.addAll([
          Completer<List<GroupBroadcast>>().future,
          Completer<List<GroupBroadcast>>().future,
        ]);
      final database = _Database();
      final container = _container(
        broadcasts: broadcasts,
        games: _GameRepository(),
        clock: _WallClock(),
        database: database,
      );
      addTearDown(container.dispose);
      final saved = ForYouFeedCacheEntry(
        filterKey: forYouFeedCacheFilterKey(
          container.read(forYouAppliedFilterProvider),
        ),
        // Days old: too stale to show at launch, still better than an error.
        cachedAt: DateTime.now().subtract(const Duration(days: 3)),
        broadcasts: [_broadcast('saved-event')],
        gamesByEventId: {
          'saved-event': [_game().copyWith(status: '*')],
        },
        hasMore: false,
      );
      database.saved = CacheEntry(
        value: jsonEncode(saved.toJson()),
        cachedAt: saved.cachedAt,
      );

      container.read(forYouEventsProvider);
      await _flush(tester);
      // The saved page is too old for launch: Today is still loading.
      expect(container.read(forYouEventsProvider).events, isEmpty);

      // It does not wait for the request to fail, says how old it is, and
      // shows no board as still being played.
      await tester.pump(const Duration(seconds: 4));
      await _flush(tester);
      expect(
        container.read(forYouEventsProvider).events.single.id,
        'saved-event',
      );
      expect(container.read(forYouEventsProvider).savedAt, isNotNull);
      final board = container
          .read(forYouTopGamesSnapshotCacheProvider)['saved-event']!
          .visibleGames
          .single;
      expect(board.gameStatus.isOngoing, isFalse);

      await tester.pump(const Duration(seconds: 11));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(seconds: 15));
      await _flush(tester);
      final state = container.read(forYouEventsProvider);
      expect(broadcasts.calls, 2);
      expect(state.isLoading, isFalse);
      expect(state.error, isNotNull);
      expect(state.events.single.id, 'saved-event');

      // The next refresh replaces it with the server page.
      unawaited(container.read(forYouEventsProvider.notifier).refresh());
      await _flush(tester);
      expect(container.read(forYouEventsProvider).events.single.id, 'event-1');
      expect(container.read(forYouEventsProvider).error, isNull);
      expect(container.read(forYouEventsProvider).savedAt, isNull);
    },
  );

  testWidgets(
    'resume replaces a fetch frozen across a suspension and ignores its late answer',
    (tester) async {
      final frozen = Completer<List<GroupBroadcast>>();
      final broadcasts = _BroadcastRepository()..responses.add(frozen.future);
      final clock = _WallClock();
      final container = _container(
        broadcasts: broadcasts,
        games: _GameRepository(),
        clock: clock,
      );
      addTearDown(container.dispose);

      container.read(forYouEventsProvider);
      await _flush(tester);
      expect(container.read(forYouEventsProvider).isLoading, isTrue);

      // Hours pass while the app is suspended; its timers do not run.
      clock.now = clock.now.add(const Duration(hours: 6));
      unawaited(container.read(forYouEventsProvider.notifier).refreshIfStale());
      await _flush(tester);

      expect(broadcasts.calls, 2);
      final resumed = container.read(forYouEventsProvider);
      expect(resumed.isLoading, isFalse);
      expect(resumed.error, isNull);
      expect(resumed.events.single.id, 'event-1');

      // The abandoned request finally answers: it must not replace the page,
      // and its timeout must not surface an error afterwards.
      frozen.complete([_broadcast('stale-event')]);
      await _flush(tester);
      await tester.pump(const Duration(seconds: 15));
      expect(container.read(forYouEventsProvider).events.single.id, 'event-1');
      expect(container.read(forYouEventsProvider).error, isNull);
    },
  );

  testWidgets('Today stays until the page over it has covered it, and is '
      'back as soon as a swipe uncovers it', (tester) async {
    final list = ScrollController();
    addTearDown(list.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          forYouTodayTabActiveProvider.overrideWithValue(true),
          forYouLiveBoardCheckProvider.overrideWith((ref) {}),
          forYouEventsProvider.overrideWith((ref) => _Today()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          navigatorKey: navigator,
          navigatorObservers: [pageRouteObserver],
          home: Scaffold(body: ForYouGamesWidget(scrollController: list)),
        ),
      ),
    );
    await tester.pump();
    final today = find.byType(GenericErrorWidget, skipOffstage: false);
    expect(today, findsOneWidget);

    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(today, findsOneWidget);
    await tester.pumpAndSettle();
    expect(today, findsNothing);

    final swipe = await tester.startGesture(const Offset(5, 300));
    await swipe.moveBy(const Offset(200, 0));
    await tester.pump();
    await swipe.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(today, findsOneWidget);
    await swipe.moveBy(const Offset(-295, 0));
    await swipe.up();
    await tester.pumpAndSettle();
    expect(today, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
