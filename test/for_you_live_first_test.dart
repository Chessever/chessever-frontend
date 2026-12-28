import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/local_storage/for_you/for_you_feed_local_storage.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Today (the For You tab, labelled Home) always lists its events in one
/// order: starred, hearted, pins, other live, the rest, with the live events
/// below the loaded pages included.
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

  group('Today feed', () {
    test('lists live events first', () async {
      final feed = _Feed([_gb('a', 2900), _gb('b', 2800), _gb('c', 2700)]);
      final container = _container(feed, liveIds: const ['c']);
      await _loaded(container);
      expect(_ids(container), ['c', 'a', 'b']);
    });

    test(
      'the Today repository reads pins without changing RPC pagination',
      () async {
        final rpcRows = [
          _gb('a', 2900).toJson(),
          _gb('charlotte', 2700).toJson(),
        ];
        var pinsUnavailable = false;
        final client = SupabaseClient(
          'http://localhost:54321',
          'test-anon-key',
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith(
              '/rpc/get_for_you_group_broadcasts',
            )) {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['p_offset'], 20);
              expect(body['p_limit'], 2);
              return http.Response(jsonEncode(rpcRows), 200, request: request);
            }
            expect(request.url.path, endsWith('/group_broadcasts_current'));
            expect(request.url.queryParameters['select'], 'id,pinned_at');
            expect(request.url.queryParameters['id'], 'in.("a","charlotte")');
            expect(request.url.queryParameters['pinned_at'], 'not.is.null');
            if (pinsUnavailable) {
              return http.Response('unavailable', 503, request: request);
            }
            return http.Response(
              '[{"id":"charlotte","pinned_at":"2026-11-21T11:00:00Z"}]',
              200,
              request: request,
            );
          }),
        );
        addTearDown(client.dispose);
        final repo = _TodayRepository(client);
        final page = await repo.getForYouGroupBroadcasts(limit: 2, offset: 20);
        expect(page.map((event) => event.id), ['a', 'charlotte']);
        expect(page.first.pinnedAt, isNull);
        expect(page.last.pinnedAt, DateTime.utc(2026, 11, 21, 11));

        pinsUnavailable = true;
        final fallback = await repo.getForYouGroupBroadcasts(
          limit: 2,
          offset: 20,
        );
        expect(fallback.map((event) => event.id), ['a', 'charlotte']);
        expect(fallback.last.pinnedAt, isNull);
      },
    );

    test('reapplies admin pins on refresh above live events', () async {
      final rows = [_gb('a', 2900), _gb('b', 2800), _gb('charlotte', 2700)];
      final container = _container(_Feed(rows), liveIds: const ['b']);
      await _loaded(container);
      expect(_ids(container), ['b', 'a', 'charlotte']);

      rows[2] = GroupBroadcast.fromJson({
        ...rows[2].toJson(),
        'pinned_at': '2026-11-21T11:00:00Z',
      });
      await container.read(forYouEventsProvider.notifier).refresh();
      expect(_ids(container), ['charlotte', 'b', 'a']);

      rows[2] = _gb('charlotte', 2700);
      await container.read(forYouEventsProvider.notifier).refresh();
      expect(_ids(container), ['b', 'a', 'charlotte']);
    });

    test(
      'a pinned event from a later page moves ahead of the first page',
      () async {
        final rows = [for (var i = 0; i < 25; i++) _gb('e$i', 2800 - i * 10)];
        rows[23] = GroupBroadcast.fromJson({
          ...rows[23].toJson(),
          'pinned_at': '2026-11-21T11:00:00Z',
        });
        final container = _container(_Feed(rows));
        await _loaded(container);
        await container.read(forYouEventsProvider.notifier).loadMore();
        expect(_ids(container), [
          'e23',
          for (var i = 0; i < 25; i++)
            if (i != 23) 'e$i',
        ]);
      },
    );

    test('pulls in a live event ranked below the loaded pages', () async {
      // 25 events by rating: the first page holds 20, the live one is 24th.
      final feed = _Feed([
        for (var i = 0; i < 25; i++) _gb('e$i', 2800 - i * 10),
      ]);
      final container = _container(feed, liveIds: const ['e23']);
      await _loaded(container);
      await _settle(
        () => _ids(container).length == 21 && _ids(container).first == 'e23',
      );
      expect(feed.fetchedByIds, [
        ['e23'],
      ]);
      // Its boards were fetched with it, so its section can draw.
      expect(
        container.read(forYouTopGamesSnapshotCacheProvider),
        contains('e23'),
      );

      // A page that brings the event in takes it over, once.
      final notifier = container.read(forYouEventsProvider.notifier);
      await notifier.loadMore();
      await _settle(() => _ids(container).length == 25);
      final all = _ids(container);
      expect(all.first, 'e23');
      expect(all.toSet(), hasLength(25));
      expect(all, [
        'e23',
        for (var i = 0; i < 25; i++)
          if (i != 23) 'e$i',
      ]);
    });

    test('waits for the first page before fetching live events', () async {
      final gate = Completer<void>();
      final feed = _Feed([
        for (var i = 0; i < 25; i++) _gb('e$i', 2800 - i * 10),
      ], gate: gate.future);
      final container = _container(feed, liveIds: const ['e23']);
      final sub = container.listen(forYouEventsProvider, (_, __) {});
      addTearDown(sub.close);
      final live = container.listen(liveGroupBroadcastIdsProvider, (_, __) {});
      addTearDown(live.close);
      await _settle(
        () => container.read(liveGroupBroadcastIdsProvider).hasValue,
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(feed.fetchedByIds, isEmpty);
      expect(_ids(container), isEmpty);

      gate.complete();
      await _settle(() => _ids(container).length == 21);
      expect(_ids(container).first, 'e23');
      expect(feed.fetchedByIds, [
        ['e23'],
      ]);
    });

    test(
      'never keeps out a live event for the Events page\'s filters',
      () async {
        // Today has no filters: one applied on the Events page is the Events
        // page's alone.
        final feed = _Feed([
          for (var i = 0; i < 25; i++) _gb('e$i', 2800 - i * 10),
        ]);
        final container = _container(
          feed,
          liveIds: const ['e23'],
          filters: defaultFilterPopupState.copyWith(
            formatsAndStates: {'Blitz'},
          ),
        );
        await _loaded(container);
        await _settle(() => _ids(container).contains('e23'));

        // Asked once, not again on every refresh.
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(feed.fetchedByIds, hasLength(1));
        expect(_ids(container).first, 'e23');
      },
    );

    test('follows the live set', () async {
      final live = StreamController<List<String>>();
      addTearDown(live.close);
      final feed = _Feed([_gb('a', 2900), _gb('b', 2800), _gb('c', 2700)]);
      final container = _container(feed, liveStream: live.stream);
      live.add(const ['c']);
      await _loaded(container);
      await _settle(() => _ids(container).first == 'c');
      expect(_ids(container), ['c', 'a', 'b']);

      live.add(const ['b']);
      await _settle(() => _ids(container).first == 'b');
      expect(_ids(container), ['b', 'a', 'c']);
    });

    test('lists starred events above live ones', () async {
      final feed = _Feed([_gb('a', 2900), _gb('b', 2800), _gb('c', 2700)]);
      final container = _container(
        feed,
        liveIds: const ['b'],
        favorites: [_favorite('c')],
      );
      await _loaded(container);
      await _settle(() => _ids(container).join(',') == 'c,b,a');
      expect(_ids(container), ['c', 'b', 'a']);
    });

    test('lists hearted events above other live ones', () async {
      final feed = _Feed([_gb('a', 2900), _gb('b', 2800), _gb('c', 2700)]);
      final container = _container(
        feed,
        liveIds: const ['a'],
        favoritePlayers: [_favoritePlayer()],
        hearted: const {'b'},
      );
      await _loaded(container);
      await _settle(() => _ids(container).join(',') == 'b,a,c');
      expect(_ids(container), ['b', 'a', 'c']);
    });

    test('lists live events first inside starred and hearted groups', () async {
      final feed = _Feed([
        _gb('s1', 3000),
        _gb('s2', 2900),
        _gb('h1', 2800),
        _gb('h2', 2700),
        _gb('o1', 2600),
        _gb('r1', 2500),
      ]);
      final container = _container(
        feed,
        liveIds: const ['s2', 'h2', 'o1'],
        favorites: [
          _favorite('s1', createdAt: DateTime.utc(2026, 11, 22)),
          _favorite('s2', createdAt: DateTime.utc(2026, 11, 21)),
        ],
        favoritePlayers: [_favoritePlayer()],
        hearted: const {'h1', 'h2'},
      );
      await _loaded(container);
      await _settle(() => _ids(container).join(',') == 's2,s1,h2,h1,o1,r1');
      expect(_ids(container), ['s2', 's1', 'h2', 'h1', 'o1', 'r1']);
    });

    test('a starred event ranked below the loaded pages leads Today', () async {
      final feed = _Feed([
        for (var i = 0; i < 30; i++) _gb('e$i', 2800 - i * 10),
      ])..notCurrent = const {'e28'};
      final favorites = _FavoriteEvents([_favorite('e27'), _favorite('e28')]);
      final container = _container(feed, favoritesNotifier: favorites);
      await _loaded(container);
      await _settle(() => _ids(container).first == 'e27');
      expect(_ids(container), ['e27', for (var i = 0; i < 20; i++) 'e$i']);
      expect(
        container.read(forYouTopGamesSnapshotCacheProvider),
        contains('e27'),
      );

      // Kept through a refresh, which asks for the stars once more.
      await container.read(forYouEventsProvider.notifier).refresh();
      await _settle(() => _ids(container).length == 21);
      expect(_ids(container).first, 'e27');
      expect(feed.starsAsked, hasLength(2));
      expect(feed.starsAsked.first, unorderedEquals(['e27', 'e28']));

      favorites.replaceFavorites(const []);
      await _settle(() => _ids(container).length == 20);
      expect(_ids(container).first, 'e0');
    });

    test('a starred event between two rounds shows, asked for once, and goes '
        'when it is over', () async {
      final live = StreamController<List<String>>();
      addTearDown(live.close);
      final feed = _Feed([
        for (var i = 0; i < 25; i++) _gb('e$i', 2800 - i * 10),
      ]);
      // Current still holds it, though by its dates alone it is completed.
      feed.ranked.add(_gb('late', 1500, endedDaysAgo: 1));
      final container = _container(
        feed,
        liveStream: live.stream,
        favoritesNotifier: _FavoriteEvents([_favorite('late')]),
      );
      live.add(const []);
      await _loaded(container);
      await _settle(() => _ids(container).first == 'late');

      live.add(const ['e1']);
      await _settle(() => _ids(container)[1] == 'e1');
      expect(_ids(container).first, 'late');
      expect(feed.starsAsked, [
        ['late'],
      ]);

      // Over while the reader is down the list: it goes back at the top.
      final notifier = container.read(forYouEventsProvider.notifier);
      feed.notCurrent = const {'late'};
      notifier.readerAway = true;
      await notifier.refresh();
      await _settle(() => feed.starsAsked.length == 2);
      expect(_ids(container), contains('late'));

      notifier.readerAway = false;
      await _settle(() => !_ids(container).contains('late'));
      expect(_ids(container), hasLength(20));
      expect(feed.starsAsked, hasLength(2));
    });

    test('the last star goes, and stars go with the account', () async {
      final favorites = _FavoriteEvents([_favorite('c')]);
      final container = _container(
        _Feed([_gb('a', 2900), _gb('b', 2800), _gb('c', 2700)]),
        favoritesNotifier: favorites,
      );
      // Read before Today starts, as after a visit to Events.
      await container.read(favoriteEventsProvider.future);
      await _loaded(container);
      await _settle(() => _ids(container).first == 'c');
      // Nothing of the start is left that would lay Today out again.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      favorites.replaceFavorites(const []);
      await _settle(() => _ids(container).first == 'a');
      expect(_ids(container), ['a', 'b', 'c']);

      favorites.replaceFavorites([_favorite('b')]);
      await _settle(() => _ids(container).first == 'b');
      favorites.reload();
      await Future<void>.delayed(Duration.zero);
      favorites.replaceFavorites(const []);
      await _settle(() => _ids(container).first == 'a');
      expect(_ids(container), ['a', 'b', 'c']);
    });

    test('a star on the calendar entry counts for its broadcast', () async {
      final container = _container(
        _Feed([_gb('a', 2900), _gb('b', 2800)]),
        favorites: [_favorite('cal_event_event_b', name: 'Event b')],
      );
      await _loaded(container);
      await _settle(() => _ids(container).first == 'b');
      expect(_ids(container), ['b', 'a']);
    });

    test('holds still for a reader down the list, and catches up at the '
        'top', () async {
      final feed = _Feed([
        for (var i = 0; i < 25; i++) _gb('e$i', 2800 - i * 10),
      ]);
      final live = StreamController<List<String>>();
      addTearDown(live.close);
      final container = _container(
        feed,
        liveStream: live.stream,
        favoritePlayers: [_favoritePlayer()],
        hearted: const {'e22'},
      );
      live.add(const []);
      await _loaded(container);
      final notifier = container.read(forYouEventsProvider.notifier);
      final inOrder = [for (var i = 0; i < 25; i++) 'e$i'];

      // A page with a hearted event, and an event going live, move nothing.
      notifier.readerAway = true;
      await notifier.loadMore();
      await _settle(
        () =>
            container.read(eventFavoritePlayersCacheProvider)['e22']?.count ==
            1,
      );
      live.add(const ['e10']);
      await _settle(
        () => container
            .read(forYouEventsProvider)
            .events
            .any((event) => event.tourEventCategory == TourEventCategory.live),
      );
      expect(_ids(container), inOrder);

      notifier.readerAway = false;
      await _settle(() => _ids(container).first == 'e22');
      expect(_ids(container), [
        'e22',
        'e10',
        for (final id in inOrder)
          if (id != 'e22' && id != 'e10') id,
      ]);
    });

    test('following a player lifts their event, and a star down the list '
        'moves nothing else', () async {
      final feed = _Feed([
        _gb('a', 2900),
        _gb('b', 2800),
        _gb('c', 2700),
        _gb('d', 2600),
      ]);
      final favorites = _FavoriteEvents(const []);
      final players = _FavoritePlayers(const []);
      final container = _container(
        feed,
        favoritesNotifier: favorites,
        playersNotifier: players,
        hearted: const {'c'},
      );
      await _loaded(container);
      expect(_ids(container), ['a', 'b', 'c', 'd']);

      players.replacePlayers([_favoritePlayer()]);
      await _settle(() => _ids(container).first == 'c');
      expect(_ids(container), ['c', 'a', 'b', 'd']);

      final notifier = container.read(forYouEventsProvider.notifier);
      notifier.readerAway = true;
      players.replacePlayers(const []);
      await _settle(
        () =>
            container.read(eventFavoritePlayersCacheProvider)['c']?.count == 0,
      );
      favorites.replaceFavorites([_favorite('d')]);
      await _settle(() => _ids(container).first == 'd');
      expect(_ids(container), ['d', 'c', 'a', 'b']);

      notifier.readerAway = false;
      await _settle(() => _ids(container).join() == 'dabc');
      expect(_ids(container), ['d', 'a', 'b', 'c']);
    });

    test(
      'starring an event reorders at once when the session order stays',
      () async {
        final feed = _Feed([_gb('a', 2900), _gb('b', 2800), _gb('c', 2700)]);
        final favorites = _FavoriteEvents(const []);
        final container = _container(
          feed,
          liveIds: const ['b'],
          favoritesNotifier: favorites,
        );
        await _loaded(container);
        expect(_ids(container), ['b', 'a', 'c']);

        // a is already first in the session order, but now leads the live b.
        favorites.replaceFavorites([_favorite('a')]);
        await _settle(() => _ids(container).join(',') == 'a,b,c');
        expect(_ids(container), ['a', 'b', 'c']);

        favorites.replaceFavorites(const []);
        await _settle(() => _ids(container).join(',') == 'b,a,c');
        expect(_ids(container), ['b', 'a', 'c']);
      },
    );
  });

  group('liveEventPassesForYouFilters', () {
    final event = _gb('x', 2500, timeControl: 'rapid');

    test('lists what the feed query lists', () {
      expect(
        liveEventPassesForYouFilters(event, defaultFilterPopupState),
        isTrue,
      );
      expect(
        liveEventPassesForYouFilters(
          event,
          defaultFilterPopupState.copyWith(formatsAndStates: {'Rapid', 'Live'}),
        ),
        isTrue,
      );
    });

    test('drops another time control, completed only, or Elo outside', () {
      expect(
        liveEventPassesForYouFilters(
          event,
          defaultFilterPopupState.copyWith(formatsAndStates: {'Blitz'}),
        ),
        isFalse,
      );
      expect(
        liveEventPassesForYouFilters(
          event,
          defaultFilterPopupState.copyWith(formatsAndStates: {'Completed'}),
        ),
        isFalse,
      );
      expect(
        liveEventPassesForYouFilters(
          event,
          defaultFilterPopupState.copyWith(
            eloRange: const RangeValues(2600, 2800),
          ),
        ),
        isFalse,
      );
    });
  });
}

FavoriteEvent _favorite(String eventId, {DateTime? createdAt, String? name}) {
  final at = createdAt ?? DateTime.utc(2026, 11, 21);
  return FavoriteEvent(
    id: 'fav-$eventId',
    userId: 'user-1',
    eventId: eventId,
    eventName: name ?? 'Event $eventId',
    metadata: const <String, dynamic>{},
    createdAt: at,
    updatedAt: at,
  );
}

FavoritePlayer _favoritePlayer() => FavoritePlayer(
  id: 'fav-player-1',
  userId: 'user-1',
  fideId: '1',
  playerName: 'Favorite Player',
  metadata: const <String, dynamic>{},
  createdAt: DateTime.utc(2026, 11, 21),
  updatedAt: DateTime.utc(2026, 11, 21),
);

Games _board(String eventId) => Games(
  id: 'g_$eventId',
  roundId: 'r_$eventId',
  roundSlug: 'r_$eventId',
  tourId: 't_$eventId',
  tourSlug: 't_$eventId',
  players: [
    Player(
      name: 'White $eventId',
      title: 'GM',
      rating: 2700,
      fideId: 1,
      fed: 'USA',
      clock: 600,
      team: '',
    ),
    Player(
      name: 'Black $eventId',
      title: 'GM',
      rating: 2690,
      fideId: 2,
      fed: 'USA',
      clock: 600,
      team: '',
    ),
  ],
  lastMove: 'e2e4',
  status: 'ongoing',
  boardNr: 1,
  avgElo: 2695,
);

GroupBroadcast _gb(
  String id,
  int elo, {
  String timeControl = 'standard',
  int? endedDaysAgo,
}) {
  final now = DateTime.now();
  return GroupBroadcast(
    id: id,
    createdAt: DateTime.utc(2026),
    name: 'Event $id',
    search: const [],
    maxAvgElo: elo,
    dateStart: now.subtract(Duration(days: 1 + (endedDaysAgo ?? 0))),
    dateEnd: endedDaysAgo == null
        ? now.add(const Duration(days: 3))
        : now.subtract(Duration(days: endedDaysAgo)),
    timeControl: timeControl,
  );
}

List<String> _ids(ProviderContainer container) =>
    container.read(forYouEventsProvider).events.map((e) => e.id).toList();

ProviderContainer _container(
  _Feed feed, {
  List<String> liveIds = const [],
  Stream<List<String>>? liveStream,
  FilterPopupState? filters,
  Set<String> boardless = const {},
  List<FavoriteEvent> favorites = const [],
  _FavoriteEvents? favoritesNotifier,
  List<FavoritePlayer> favoritePlayers = const [],
  _FavoritePlayers? playersNotifier,
  Set<String> hearted = const {},
}) {
  final container = ProviderContainer(
    overrides: _overrides(
      feed,
      liveIds,
      liveStream,
      boardless,
      favoritesNotifier ?? _FavoriteEvents(favorites),
      playersNotifier ?? _FavoritePlayers(favoritePlayers),
      hearted,
    ),
  );
  addTearDown(container.dispose);
  if (filters != null) {
    container.read(eventAppliedFilterProvider.notifier).state = filters;
  }
  return container;
}

List<Override> _overrides(
  _Feed feed,
  List<String> liveIds, [
  Stream<List<String>>? liveStream,
  Set<String> boardless = const {},
  _FavoriteEvents? favorites,
  _FavoritePlayers? favoritePlayers,
  Set<String> hearted = const {},
]) => [
  groupBroadcastRepositoryProvider.overrideWithValue(feed),
  gameRepositoryProvider.overrideWithValue(_Boards(boardless, hearted)),
  forYouFeedLocalStorageProvider.overrideWithValue(
    ForYouFeedLocalStorage(_Database()),
  ),
  favoriteEventsProvider.overrideWith(() => favorites!),
  favoritePlayersProviderNew.overrideWith(() => favoritePlayers!),
  liveGroupBroadcastIdsProvider.overrideWith(
    (ref) => liveStream ?? Stream.value(liveIds),
  ),
  liveRoundsIdProvider.overrideWith((ref) => const Stream.empty()),
  liveTourIdProvider.overrideWith((ref) => const Stream.empty()),
];

/// Builds the feed, with the live ids it reads, and waits for its first page.
Future<void> _loaded(ProviderContainer container) async {
  final feed = container.listen(forYouEventsProvider, (_, __) {});
  addTearDown(feed.close);
  final live = container.listen(liveGroupBroadcastIdsProvider, (_, __) {});
  addTearDown(live.close);
  await _settle(
    () =>
        !container.read(forYouEventsProvider).isLoading &&
        container.read(forYouEventsProvider).events.isNotEmpty &&
        container.read(liveGroupBroadcastIdsProvider).hasValue,
  );
}

Future<void> _settle(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  expect(done(), isTrue, reason: 'For You never settled');
}

class _TodayRepository extends GroupBroadcastRepository {
  _TodayRepository(this.supabase);

  @override
  final SupabaseClient supabase;
}

/// The For You feed by rating, paged as the RPC pages it, and every event
/// fetchable by id.
class _Feed implements GroupBroadcastRepository {
  _Feed(this.ranked, {this.gate});

  final List<GroupBroadcast> ranked;

  /// Holds every page until it completes.
  final Future<void>? gate;
  final List<List<String>> fetchedByIds = [];

  /// The time controls each page was asked for.
  final List<List<String>> formatFilters = [];

  @override
  Future<List<GroupBroadcast>> getForYouGroupBroadcasts({
    int limit = 20,
    int offset = 0,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
    Set<String>? statusFilters,
  }) async {
    formatFilters.add([...?timeControlFilters]);
    await gate;
    return ranked.skip(offset).take(limit).toList();
  }

  @override
  Future<List<GroupBroadcast>> getGroupBroadcastsByIdsOrNames(
    List<String> identifiers,
  ) async {
    fetchedByIds.add(List.of(identifiers));
    return [
      for (final event in ranked)
        if (identifiers.contains(event.id)) event,
    ];
  }

  final List<List<String>> starsAsked = [];

  /// Starred events that are over or not yet on.
  Set<String> notCurrent = const {};

  @override
  Future<List<GroupBroadcast>> getCurrentGroupBroadcastsByIds(
    List<String> ids,
  ) async {
    starsAsked.add(List.of(ids));
    return [
      for (final event in ranked)
        if (ids.contains(event.id) && !notCurrent.contains(event.id)) event,
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected feed call: ${invocation.memberName}');
}

/// One board for every event, but the [boardless] ones, whose sections
/// hide themselves.
class _Boards implements GameRepository {
  _Boards([this.boardless = const {}, this.hearted = const {}]);

  final Set<String> boardless;
  final Set<String> hearted;

  @override
  Future<Map<String, List<Games>>> getForYouTopGamesByEventIds({
    required List<String> eventIds,
    int boardsPerEvent = 4,
  }) async => {
    for (final id in eventIds)
      id: boardless.contains(id) ? const <Games>[] : [_board(id)],
  };

  @override
  Future<Map<String, List<int>>> getForYouFavoritePlayerFideIdsByEventIds({
    required List<String> eventIds,
    required List<int> favoriteFideIds,
  }) async => {
    for (final id in eventIds)
      if (hearted.contains(id)) id: const [1],
  };

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected game call: ${invocation.memberName}');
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

class _FavoriteEvents extends FavoriteEventsNotifier {
  _FavoriteEvents(List<FavoriteEvent> events)
    : _events = List<FavoriteEvent>.unmodifiable(events);

  List<FavoriteEvent> _events;

  @override
  Future<List<FavoriteEvent>> build() async => _events;

  void reload() => state = const AsyncValue.loading();

  void replaceFavorites(List<FavoriteEvent> events) {
    _events = List<FavoriteEvent>.unmodifiable(events);
    state = AsyncValue.data(_events);
  }
}

class _FavoritePlayers extends FavoritePlayersNotifierNew {
  _FavoritePlayers(this._players);

  List<FavoritePlayer> _players;

  @override
  Future<List<FavoritePlayer>> build() async => _players;

  void replacePlayers(List<FavoritePlayer> players) {
    _players = players;
    state = AsyncValue.data(players);
  }
}
