import 'dart:async';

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
import 'package:chessever2/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Trello #1420, home: Live first floats over the Events lists on every
/// segment, in words that count the live events, lists Current's live events
/// first, and says why when there is nothing to lift. The field's filter
/// glyph lost its tile.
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

    test('anyLiveEvent asks the list on screen when there is one', () {
      // A live id filtered out of Current is not a live event to show.
      expect(
        anyLiveEvent(liveIds: const {'x'}, currentEvents: [_card('a')]),
        isFalse,
      );
      expect(
        anyLiveEvent(
          liveIds: const <String>{},
          currentEvents: [_card('a', live: true)],
        ),
        isTrue,
      );
      expect(anyLiveEvent(liveIds: const {'x'}), isTrue);
      expect(anyLiveEvent(liveIds: const <String>{}), isFalse);
    });

    test('homeLiveEventIds prefers the strict stream once it has a value', () {
      expect(homeLiveEventIds(strict: const ['s'], mirror: const ['m']), {'s'});
      expect(homeLiveEventIds(strict: const [], mirror: const ['m']), isEmpty);
      expect(homeLiveEventIds(strict: null, mirror: const ['m']), {'m'});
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
    currentList({bool liveFirst = false}) async {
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
      container.read(homeEventsLiveFirstProvider.notifier).state = liveFirst;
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

    test('keeps its ranking while Live first is off', () async {
      final (_, sub) = await currentList();
      expect(ids(sub), ['gb_top', 'gb_live', 'gb_open']);
    });

    test('loads live events first while Live first is on', () async {
      final (_, sub) = await currentList(liveFirst: true);
      expect(ids(sub), ['gb_live', 'gb_top', 'gb_open']);
    });

    test(
      're-publishes on a press and restores the ranking on release',
      () async {
        final (container, sub) = await currentList();
        final flag = container.read(homeEventsLiveFirstProvider.notifier);

        flag.state = true;
        expect(ids(sub), ['gb_live', 'gb_top', 'gb_open']);

        flag.state = false;
        expect(ids(sub), ['gb_top', 'gb_live', 'gb_open']);
      },
    );

    group('as the Events tab shows it', () {
      // The screen re-ranks the list it is handed by favourites and hearts
      // (sortBasedOnFavorite), which on its own would undo Live first.
      Future<List<String>> shown({
        required bool liveFirst,
        List<String> starred = const [],
      }) async {
        final (container, sub) = await currentList(liveFirst: liveFirst);
        return currentEventsDisplayOrder(
          events: sub.read().requireValue,
          sorter: container.read(tournamentSortingServiceProvider),
          favorites: starred,
          liveFirst: liveFirst,
          liveIds: const {'gb_live'},
        ).map((e) => e.id).toList();
      }

      test('keeps its ranking while Live first is off', () async {
        expect(await shown(liveFirst: false), ['gb_top', 'gb_live', 'gb_open']);
      });

      test('lists the live event first while Live first is on', () async {
        expect(await shown(liveFirst: true), ['gb_live', 'gb_top', 'gb_open']);
      });

      test('puts live events above starred ones', () async {
        expect(await shown(liveFirst: true, starred: const ['gb_open']), [
          'gb_live',
          'gb_open',
          'gb_top',
        ]);
        // Off, the star leads as before.
        expect(await shown(liveFirst: false, starred: const ['gb_open']), [
          'gb_open',
          'gb_top',
          'gb_live',
        ]);
      });
    });
  });

  group('home Live first helpers', () {
    test('the Events count is Current\'s events in play under its filters, '
        'refetched as the live set changes', () async {
      final live = StreamController<List<String>>();
      addTearDown(live.close);
      final repository = _FakeGroupBroadcastRepository(
        liveCurrent: [
          _broadcast('a'),
          _broadcast('b', 'blitz'),
          _broadcast('c'),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          liveGroupBroadcastIdsProvider.overrideWith((ref) => live.stream),
          groupBroadcastRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final count = container.listen(eventsLiveEventCountProvider, (_, __) {});
      addTearDown(count.close);
      Future<void> settle() async {
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      // Nothing in play is a known 0, not an unknown.
      live.add(const []);
      await settle();
      expect(count.read(), 0);

      // In play, then answered: 'x' is not on Current.
      live.add(const ['a', 'b', 'x']);
      await settle();
      expect(count.read(), 2);
      expect(repository.currentByIds.last, ['a', 'b', 'x']);

      // The filters narrow it, as Current shows it.
      container.read(eventAppliedFilterProvider.notifier).state =
          defaultFilterPopupState.copyWith(formatsAndStates: {'Standard'});
      await settle();
      expect(count.read(), 1);

      // A new live event is asked for and counted.
      live.add(const ['a', 'b', 'c']);
      await settle();
      expect(count.read(), 2);
    });

    test(
      'the Events count keeps its last answer through a failed refetch',
      () async {
        final live = StreamController<List<String>>();
        addTearDown(live.close);
        final repository = _FakeGroupBroadcastRepository(
          liveCurrent: [_broadcast('a')],
        );
        final container = ProviderContainer(
          overrides: [
            liveGroupBroadcastIdsProvider.overrideWith((ref) => live.stream),
            groupBroadcastRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);
        final count = container.listen(
          eventsLiveEventCountProvider,
          (_, __) {},
        );
        addTearDown(count.close);
        Future<void> settle() async {
          for (var i = 0; i < 20; i++) {
            await Future<void>.delayed(Duration.zero);
          }
        }

        live.add(const ['a']);
        await settle();
        expect(count.read(), 1);

        repository.failByIds = true;
        live.add(const ['a', 'b']);
        await settle();
        expect(count.read(), 1);
      },
    );

    test('the button is there while something is live, while the count is '
        'unknown, or while on', () {
      expect(showsHomeLiveFirst(liveCount: 0, on: false), isFalse);
      expect(showsHomeLiveFirst(liveCount: 2, on: false), isTrue);
      expect(showsHomeLiveFirst(liveCount: null, on: false), isTrue);
      expect(showsHomeLiveFirst(liveCount: 0, on: true), isTrue);
    });

    test('a press that finds nothing says why', () {
      final blitz = defaultFilterPopupState.copyWith(
        formatsAndStates: {'Blitz'},
      );
      // Nothing in play: nothing is live, filters or not.
      expect(
        noLiveEventsMessage(liveIds: const {}, filters: blitz),
        kNoLiveEventsRightNowMessage,
      );
      // In play but kept out by the filters: say so, not "nothing live".
      expect(
        noLiveEventsMessage(liveIds: const {'x'}, filters: blitz),
        kNoLiveEventsMatchFiltersMessage,
      );
      expect(
        noLiveEventsMessage(
          liveIds: const {'x'},
          filters: defaultFilterPopupState.copyWith(
            eloRange: const RangeValues(2600, kFilterMaxElo),
          ),
        ),
        kNoLiveEventsMatchFiltersMessage,
      );
      expect(
        noLiveEventsMessage(
          liveIds: const {'x'},
          filters: defaultFilterPopupState,
        ),
        kNoLiveEventsRightNowMessage,
      );
    });
  });
}

GroupEventCardModel _card(String id, {bool live = false}) =>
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
    );

/// An event on Current, ongoing by the clock.
GroupBroadcast _broadcast(String id, [String timeControl = 'standard']) {
  final now = DateTime.now();
  return GroupBroadcast(
    id: id,
    createdAt: DateTime.utc(2026),
    name: 'Event $id',
    search: ['Event $id'],
    maxAvgElo: 2600,
    dateStart: now.subtract(const Duration(days: 1)),
    dateEnd: now.add(const Duration(days: 3)),
    timeControl: timeControl,
  );
}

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
  _FakeGroupBroadcastRepository({
    this.current = const [],
    this.liveCurrent = const [],
  });

  final List<GroupBroadcast> current;

  /// What Current answers when asked for events by id: the events in play
  /// it holds.
  final List<GroupBroadcast> liveCurrent;

  /// Asking by id fails (the count stays unknown, or at its last answer).
  bool failByIds = false;
  final List<List<String>> currentByIds = [];

  @override
  Future<List<GroupBroadcast>> getCurrentGroupBroadcastsByIds(
    List<String> ids,
  ) async {
    currentByIds.add(List.of(ids));
    if (failByIds) throw StateError('offline');
    return [
      for (final broadcast in [...current, ...liveCurrent])
        if (ids.contains(broadcast.id)) broadcast,
    ];
  }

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
