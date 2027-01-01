import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever2/screens/group_event/providers/home_live_first_provider.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/event_card/event_card.dart';
import 'package:chessever2/widgets/event_card/event_image_provider.dart';
import 'package:chessever2/widgets/event_card/event_next_round_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Home's Events lists and Today share one order: starred (live first),
/// hearted (live first), admin pins, other live, the rest.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    await SharedPreferencesService.instance.initialize();
    try {
      Supabase.instance.client;
    } catch (_) {
      await Supabase.initialize(
        url: 'http://localhost:54321',
        publishableKey: 'test-anon-key',
      );
    }
  });

  // The pushed copy (the `/group_event_screen` route, and Events opened
  // with no home shell under it) keeps its back; only the dock's section
  // is a root without one.

  group('liveEventsFirst', () {
    test('lifts live events, keeping the order on both sides', () {
      final ordered = liveEventsFirst([
        _card('a'),
        _card('b', live: true),
        _card('c'),
        _card('d'),
        _card('e', live: true),
      ], const <String>{});

      expect(ordered.map((e) => e.id), ['b', 'e', 'a', 'c', 'd']);
    });

    test('counts an id on the live stream as live, as the card does', () {
      // The card's category lags the stream by a refresh as a round starts.
      final ordered = liveEventsFirst(
        [_card('a'), _card('b'), _card('c')],
        const {'c'},
      );

      expect(ordered.map((e) => e.id), ['c', 'a', 'b']);
    });

    test('nothing live, or everything live, is the same list', () {
      final none = [_card('a'), _card('b')];
      expect(identical(liveEventsFirst(none, const <String>{}), none), isTrue);

      final all = [_card('a', live: true), _card('b', live: true)];
      expect(identical(liveEventsFirst(all, const <String>{}), all), isTrue);
    });

    test('homeLiveEventIds prefers the strict stream once it has a value', () {
      expect(homeLiveEventIds(strict: const ['s'], mirror: const ['m']), {'s'});
      expect(homeLiveEventIds(strict: const [], mirror: const ['m']), isEmpty);
      expect(homeLiveEventIds(strict: null, mirror: const ['m']), {'m'});
    });
  });

  test('Current ranks stars, pins and hearts within the live ordering', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final sorter = container.read(tournamentSortingServiceProvider);
    final now = DateTime.utc(2026, 11, 21);
    GroupEventCardModel event(String id, int elo, {int? pinDay}) {
      final group = GroupBroadcast(
        id: id,
        name: id,
        createdAt: now,
        search: const [],
        maxAvgElo: elo,
        pinnedAt: pinDay == null ? null : DateTime.utc(2026, 11, pinDay),
      );
      final cached = GroupBroadcast.fromJson(group.toJson());
      return GroupEventCardModel.fromGroupBroadcast(cached, const []);
    }

    List<GroupEventCardModel> rank(
      List<GroupEventCardModel> events, {
      bool prioritizePins = false,
    }) => sorter.sortBasedOnFavorite(
      tours: events,
      favorites: const ['star', 'star-pin'],
      favoriteTimestamps: {'star': now, 'star-pin': DateTime.utc(2026, 11, 20)},
      eventFavoritePlayersMap: const {
        'favorite': EventFavoritePlayers(count: 2, fideIds: [1, 2]),
        'older': EventFavoritePlayers(count: 1, fideIds: [1]),
      },
      prioritizePins: prioritizePins,
    );

    final cards = [
      event('star-pin', 1800, pinDay: 21),
      event('rating', 2900),
      event('older', 1900, pinDay: 19),
      event('newer', 1600, pinDay: 20),
      event('favorite', 2000),
      event('star', 2000),
      event('live', 2800),
    ];
    final whenRated = rank(cards, prioritizePins: true);
    expect(whenRated.map((e) => e.id), [
      'star',
      'star-pin',
      'newer',
      'older',
      'favorite',
      'rating',
      'live',
    ]);
    final ordered = homeEventsOrder(
      whenRated,
      liveIds: const {'live', 'older'},
      starredIds: const {'star', 'star-pin'},
      heartedIds: const {'favorite', 'older'},
    );
    expect(ordered.map((e) => e.id), [
      'star',
      'star-pin',
      'older',
      'favorite',
      'newer',
      'live',
      'rating',
    ]);
    expect(rank(cards).map((e) => e.id), [
      'star',
      'star-pin',
      'favorite',
      'older',
      'rating',
      'live',
      'newer',
    ]);
    final oldCache = GroupBroadcast(
      id: 'legacy',
      name: 'legacy',
      createdAt: now,
      search: const [],
    ).toJson()..remove('pinned_at');
    expect(GroupBroadcast.fromJson(oldCache).pinnedAt, isNull);
  });

  group('homeEventsOrder', () {
    List<String> ids(List<GroupEventCardModel> events) =>
        events.map((e) => e.id).toList();

    test('starred, hearted, pinned, live, then the rest', () {
      final events = [
        _card('a'),
        _card('live', live: true),
        _card('pin', pinnedAt: DateTime.utc(2026, 11, 20)),
        _card('heart'),
        _card('star'),
        _card('rest'),
      ];
      expect(
        ids(
          homeEventsOrder(
            events,
            liveIds: const {'live'},
            starredIds: const {'star'},
            heartedIds: const {'heart'},
          ),
        ),
        ['star', 'heart', 'pin', 'live', 'a', 'rest'],
      );
    });

    test('orders admin pins newest first, ties by id', () {
      final events = [
        _card('older', pinnedAt: DateTime.utc(2026, 11, 19)),
        _card('newer', pinnedAt: DateTime.utc(2026, 11, 21)),
        _card('same-b', pinnedAt: DateTime.utc(2026, 11, 20)),
        _card('same-a', pinnedAt: DateTime.utc(2026, 11, 20)),
      ];
      expect(ids(homeEventsOrder(events)), [
        'newer',
        'same-a',
        'same-b',
        'older',
      ]);
    });

    test('puts hearted above other live events', () {
      final events = [_card('live', live: true), _card('heart'), _card('rest')];
      expect(
        ids(
          homeEventsOrder(
            events,
            liveIds: const {'live'},
            heartedIds: const {'heart'},
          ),
        ),
        ['heart', 'live', 'rest'],
      );
    });

    test('puts live first inside starred and hearted groups', () {
      final events = [
        _card('star'),
        _card('star-live', live: true),
        _card('heart'),
        _card('heart-live', live: true),
        _card('live', live: true),
      ];
      expect(
        ids(
          homeEventsOrder(
            events,
            liveIds: const {'star-live', 'heart-live', 'live'},
            starredIds: const {'star', 'star-live'},
            heartedIds: const {'heart', 'heart-live'},
          ),
        ),
        ['star-live', 'star', 'heart-live', 'heart', 'live'],
      );
    });

    test('an event belongs to the first group that fits', () {
      final events = [
        _card('both', live: true, pinnedAt: DateTime.utc(2026, 11, 20)),
        _card('pin-heart', pinnedAt: DateTime.utc(2026, 11, 20)),
      ];
      expect(
        ids(
          homeEventsOrder(
            events,
            liveIds: const {'both'},
            starredIds: const {'both'},
            heartedIds: const {'both', 'pin-heart'},
          ),
        ),
        ['both', 'pin-heart'],
      );
    });

    test('returns the same list when nothing moves', () {
      final events = [
        _card('star'),
        _card('heart'),
        _card('pin', pinnedAt: DateTime.utc(2026, 11, 20)),
        _card('live', live: true),
        _card('rest'),
      ];
      expect(
        identical(
          homeEventsOrder(
            events,
            liveIds: const {'live'},
            starredIds: const {'star'},
            heartedIds: const {'heart'},
          ),
          events,
        ),
        isTrue,
      );
    });
  });

  group('Current list', () {
    final now = DateTime.now();
    // Ongoing by the clock, so only the live id makes an event live.
    GroupBroadcast ongoing(String id, int elo) => GroupBroadcast(
      id: id,
      createdAt: DateTime.utc(2026),
      name: 'Event $id',
      search: ['Event $id'],
      maxAvgElo: elo,
      dateStart: now.subtract(const Duration(days: 1)),
      dateEnd: now.add(const Duration(days: 3)),
      timeControl: 'standard',
    );

    Future<
      (
        ProviderContainer,
        ProviderSubscription<AsyncValue<List<GroupEventCardModel>>>,
      )
    >
    currentList() async {
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(_FakeAppDatabase()),
          groupBroadcastRepositoryProvider.overrideWithValue(
            _FakeGroupBroadcastRepository(
              current: [
                ongoing('gb_top', 2750),
                ongoing('gb_live', 2600),
                ongoing('gb_open', 2400),
              ],
            ),
          ),
          liveGroupBroadcastIdsProvider.overrideWith(
            (ref) => Stream.value(const ['gb_live']),
          ),
          favoriteEventsProvider.overrideWith(
            () => _FakeFavoriteEventsNotifier(const []),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(favoriteEventsProvider.future);
      container.read(selectedGroupCategoryProvider.notifier).state =
          GroupEventCategory.current;
      final sub = container.listen(groupEventScreenProvider, (_, __) {});
      addTearDown(sub.close);
      for (var i = 0; i < 40 && !sub.read().hasValue; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      return (container, sub);
    }

    List<String> ids(
      ProviderSubscription<AsyncValue<List<GroupEventCardModel>>> sub,
    ) => sub.read().requireValue.map((e) => e.id).toList();

    test('loads live events first', () async {
      final (_, sub) = await currentList();
      expect(ids(sub), ['gb_live', 'gb_top', 'gb_open']);
    });
  });

  testWidgets('a countdown is whole on the narrow card of a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          liveGroupBroadcastIdsProvider.overrideWith(
            (ref) => Stream.value(const <String>[]),
          ),
          eventImageProvider.overrideWith(
            (ref, id) async => const EventImageData(),
          ),
          favoriteEventsProvider.overrideWith(
            () => _FakeFavoriteEventsNotifier(const []),
          ),
          eventNextRoundProvider.overrideWith(
            (ref, id) async => NextRoundInfo(
              name: 'Round 1',
              startsAt: DateTime.now().add(const Duration(minutes: 29)),
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) {
            ResponsiveHelper.init(context);
            return MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.15,
              child: child!,
            );
          },
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 295,
                child: EventCard(
                  tourEventCardModel: _card('soon'),
                  forceCompactLayout: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final line = tester.renderObject<RenderParagraph>(
      find.textContaining('starts in', findRichText: true),
    );
    expect(line.didExceedMaxLines, isFalse);
  });
}

GroupEventCardModel _card(String id, {bool live = false, DateTime? pinnedAt}) =>
    GroupEventCardModel(
      id: id,
      title: 'Event $id',
      dates: '',
      maxAvgElo: 0,
      timeUntilStart: '',
      tourEventCategory: live
          ? TourEventCategory.live
          : TourEventCategory.ongoing,
      timeControl: 'Standard',
      endDate: null,
      startDate: null,
      pinnedAt: pinnedAt,
    );

/// In-memory stand-in for the SQLite cache the event lists persist into.
class _FakeAppDatabase implements AppDatabase {
  final Map<String, String> cache = {};
  final Map<String, int> ints = {};

  @override
  Future<int?> getInt(String key) async => ints[key];

  @override
  Future<CacheEntry?> getCache({
    required String key,
    String? userId,
    Duration? maxAge,
  }) async {
    final value = cache[key];
    if (value == null) return null;
    return CacheEntry(value: value, cachedAt: DateTime.now());
  }

  @override
  Future<void> setCacheAndInt({
    required String cacheKey,
    required String cacheValue,
    String? userId,
    required String intKey,
    required int intValue,
  }) async {
    cache[cacheKey] = cacheValue;
    ints[intKey] = intValue;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGroupBroadcastRepository extends GroupBroadcastRepository {
  _FakeGroupBroadcastRepository({this.current = const []});

  final List<GroupBroadcast> current;

  @override
  Future<List<GroupBroadcast>> getCurrentGroupBroadcasts({
    int? limit,
    int? offset,
    String orderBy = 'max_avg_elo',
    bool ascending = false,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
  }) async => current;
}

class _FakeFavoriteEventsNotifier extends FavoriteEventsNotifier {
  _FakeFavoriteEventsNotifier(this._favorites);

  final List<FavoriteEvent> _favorites;

  @override
  Future<List<FavoriteEvent>> build() async => _favorites;
}
