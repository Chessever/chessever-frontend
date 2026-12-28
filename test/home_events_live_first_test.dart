import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/directory/event_timeline_data.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever2/screens/group_event/providers/home_live_first_provider.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Home's Events lists and Today share one order: starred (live first), admin
/// pins, hearted (live first), other live, the rest.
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

  test('the calendar tabs are neighbouring stretches, none skipped or shown '
      'twice', () {
    final today = timelineDay(DateTime.utc(2026, 12, 28));
    // Phone, Duo open, tablet, and a width of exactly 14 columns.
    for (final width in [393.0, 820.0, 1180.0, 392.0]) {
      ({double left, int first, int last}) at(EventPeriod period) =>
          timelineStretch(period, today: today, width: width, dayWidth: 28);
      final past = at(EventPeriod.past);
      final current = at(EventPeriod.current);
      final upcoming = at(EventPeriod.upcoming);
      expect(past.last + 1, current.first, reason: '$width');
      expect(current.last + 1, upcoming.first, reason: '$width');
      // Whole columns where the stretches meet.
      expect(upcoming.left, upcoming.first);
      expect(past.left + width / 28, closeTo(past.last + 1, 1e-6));
      expect((today - current.left) * 28, closeTo(width / 4, 1e-6));
    }
    final phone = timelineStretch(
      EventPeriod.upcoming,
      today: today,
      width: 393,
      dayWidth: 28,
    );
    expect(timelineDate(phone.first), DateTime.utc(2027, 1, 7));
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

  group('homeEventsOrder', () {
    List<String> ids(List<GroupEventCardModel> events) =>
        events.map((e) => e.id).toList();

    test('puts starred above live, pins, hearted and the rest', () {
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
        ['star', 'pin', 'heart', 'live', 'a', 'rest'],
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
        _card('pin', pinnedAt: DateTime.utc(2026, 11, 20)),
        _card('heart'),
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
