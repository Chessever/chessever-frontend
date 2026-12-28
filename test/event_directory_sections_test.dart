import 'dart:convert';

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_hearts.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_reader.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

EventCardData _card({
  required String slug,
  String? title,
  String state = 'current',
  String? start,
  String? startsAt,
  String? end,
  List<String> groupIds = const [],
  int maxAvgElo = 0,
  DateTime? pinnedAt,
  String? nextRoundAt,
  bool nextRoundDateOnly = false,
  String? editionId,
}) => EventCardData({
  'slug': slug,
  'title': title ?? slug,
  'state': state,
  if (start != null) 'start': start,
  if (startsAt != null) 'startsAt': startsAt,
  if (end != null) 'end': end,
  'groupIds': groupIds,
  'maxAvgElo': maxAvgElo,
  if (pinnedAt != null) 'pinnedAt': pinnedAt.toIso8601String(),
  if (nextRoundAt != null) 'nextRoundAt': nextRoundAt,
  if (nextRoundDateOnly) 'nextRoundDateOnly': true,
  if (editionId != null) 'editionId': editionId,
});

List<String> _slugs(List<EventCardData> cards) => [
  for (final card in cards) card.slug,
];

FavoriteEvent _favorite({
  required String eventId,
  required String eventName,
  required DateTime createdAt,
  Map<String, dynamic> metadata = const {},
}) => FavoriteEvent(
  id: 'fav_$eventId',
  userId: 'u1',
  eventId: eventId,
  eventName: eventName,
  metadata: metadata,
  createdAt: createdAt,
  updatedAt: createdAt,
);

void main() {
  group('currentEventGroups', () {
    test('buckets every card and orders the sections', () {
      final now = DateTime(2026, 12, 28, 15);
      final tomorrowMidnight = DateTime(2026, 12, 29);
      final cards = [
        _card(slug: 'past_plain', state: 'past'),
        _card(slug: 'upcoming_plain', state: 'upcoming', start: '2026-12-29'),
        _card(slug: 'live_high', state: 'live', maxAvgElo: 2700),
        _card(slug: 'between_no_next'),
        _card(
          slug: 'today_later',
          nextRoundAt: now.add(const Duration(hours: 1)).toIso8601String(),
        ),
        _card(
          slug: 'between_far',
          nextRoundAt: now.add(const Duration(days: 3)).toIso8601String(),
        ),
        _card(slug: 'upcoming_starred', state: 'upcoming', start: '2026-12-30'),
        _card(
          slug: 'today_late',
          nextRoundAt: now.subtract(const Duration(hours: 2)).toIso8601String(),
        ),
        _card(
          slug: 'tomorrow',
          title: 'Tomorrow midnight',
          nextRoundAt: tomorrowMidnight.toIso8601String(),
        ),
        _card(slug: 'past_starred', state: 'past'),
        _card(
          slug: 'late_too_old',
          nextRoundAt: now.subtract(const Duration(hours: 7)).toIso8601String(),
        ),
        _card(
          slug: 'date_only_today',
          nextRoundAt: '2026-12-28',
          nextRoundDateOnly: true,
        ),
        _card(
          slug: 'date_only_tomorrow',
          title: 'Date only tomorrow',
          nextRoundAt: '2026-12-29',
          nextRoundDateOnly: true,
        ),
      ];
      final star = DateTime(2026, 12, 20);
      final groups = currentEventGroups(
        cards,
        now,
        starredAt: (card) =>
            card.slug == 'upcoming_starred' || card.slug == 'past_starred'
            ? star
            : null,
      );
      expect(groups.keys, [
        'Live now',
        'Playing later today',
        'Playing tomorrow',
        'Between rounds',
        'Coming up',
        'Latest results',
      ]);
      expect(_slugs(groups['Live now']!), ['live_high']);
      expect(_slugs(groups['Playing later today']!), [
        'today_late',
        'today_later',
      ]);
      expect(_slugs(groups['Playing tomorrow']!), [
        'date_only_tomorrow',
        'tomorrow',
      ]);
      expect(_slugs(groups['Between rounds']!), [
        'date_only_today',
        'late_too_old',
        'between_far',
        'between_no_next',
      ]);
      expect(_slugs(groups['Coming up']!), [
        'upcoming_plain',
        'upcoming_starred',
      ]);
      expect(_slugs(groups['Latest results']!), ['past_plain', 'past_starred']);
    });

    test(
      'pins starred events once: live first, newest star, then admin pins',
      () {
        final now = DateTime(2026, 12, 28, 15);
        final stars = <String, DateTime>{
          'star_old': DateTime(2026, 12, 20, 10),
          'star_live': DateTime(2026, 12, 19, 10),
          'star_new': DateTime(2026, 12, 21, 10),
          'star_both': DateTime(2026, 12, 20, 12),
        };
        final cards = [
          _card(slug: 'admin_new', pinnedAt: DateTime(2026, 12, 28, 12)),
          _card(slug: 'admin_old', pinnedAt: DateTime(2026, 12, 28, 10)),
          _card(slug: 'star_old'),
          _card(slug: 'star_live', state: 'live'),
          _card(slug: 'star_new'),
          _card(slug: 'star_both', pinnedAt: DateTime(2026, 12, 28, 13)),
          _card(slug: 'live_plain', state: 'live'),
        ];
        final groups = currentEventGroups(
          cards,
          now,
          starredAt: (card) => stars[card.slug],
        );
        expect(groups.keys, ['Pinned', 'Live now']);
        expect(_slugs(groups['Pinned']!), [
          'star_live',
          'star_new',
          'star_both',
          'star_old',
          'admin_new',
          'admin_old',
        ]);
        expect(
          groups['Pinned']!.where((card) => card.slug == 'star_both').length,
          1,
        );
        expect(_slugs(groups['Live now']!), ['live_plain']);
      },
    );

    test('live now: hearted by count, then rating, engines last', () {
      final now = DateTime(2026, 12, 28, 15);
      final hearts = <String, int>{
        'heart3_engine': 3,
        'heart2_low': 2,
        'heart2_high': 2,
        'heart1_high': 1,
      };
      final groups = currentEventGroups(
        [
          _card(slug: 'high', state: 'live', maxAvgElo: 3000),
          _card(slug: 'engine', state: 'live', maxAvgElo: 3300),
          _card(slug: 'heart1_high', state: 'live', maxAvgElo: 2900),
          _card(slug: 'heart2_low', state: 'live', maxAvgElo: 2400),
          _card(slug: 'heart2_high', state: 'live', maxAvgElo: 2500),
          _card(slug: 'heart3_engine', state: 'live', maxAvgElo: 3400),
        ],
        now,
        hearts: (card) => hearts[card.slug] ?? 0,
      );
      expect(_slugs(groups['Live now']!), [
        'heart3_engine',
        'heart2_high',
        'heart2_low',
        'heart1_high',
        'high',
        'engine',
      ]);
    });

    test(
      'scheduled sections: hearted first, then next start, rating, title',
      () {
        final now = DateTime(2026, 12, 28, 15);
        final hearts = <String, int>{
          'hearted_more': 2,
          'hearted_soon': 1,
          'hearted_late': 1,
        };
        final groups = currentEventGroups(
          [
            _card(
              slug: 'plain_later',
              maxAvgElo: 3000,
              nextRoundAt: now.add(const Duration(hours: 2)).toIso8601String(),
            ),
            _card(
              slug: 'plain_soon',
              maxAvgElo: 2000,
              nextRoundAt: now.add(const Duration(hours: 1)).toIso8601String(),
            ),
            _card(
              slug: 'hearted_late',
              maxAvgElo: 1500,
              nextRoundAt: now.add(const Duration(hours: 5)).toIso8601String(),
            ),
            _card(
              slug: 'hearted_soon',
              maxAvgElo: 1500,
              nextRoundAt: now
                  .add(const Duration(minutes: 30))
                  .toIso8601String(),
            ),
            _card(
              slug: 'hearted_more',
              maxAvgElo: 1500,
              nextRoundAt: now.add(const Duration(hours: 4)).toIso8601String(),
            ),
          ],
          now,
          hearts: (card) => hearts[card.slug] ?? 0,
        );
        expect(_slugs(groups['Playing later today']!), [
          'hearted_more',
          'hearted_soon',
          'hearted_late',
          'plain_soon',
          'plain_later',
        ]);
      },
    );

    test('a live card is never in Coming up or Latest results', () {
      final now = DateTime(2026, 12, 28, 15);
      final groups = currentEventGroups(
        [
          _card(
            slug: 'live_upcoming',
            state: 'upcoming',
            groupIds: const ['g_live'],
          ),
          _card(slug: 'live_past', state: 'past', groupIds: const ['g_live2']),
        ],
        now,
        liveEventIds: const {'g_live', 'g_live2'},
      );
      expect(groups.keys, ['Live now']);
      expect(_slugs(groups['Live now']!), ['live_past', 'live_upcoming']);
    });
  });

  group('monthSections', () {
    test('Upcoming leads with starred then admin pins, months by date', () {
      final stars = <String, DateTime>{
        's_feb': DateTime(2026, 12, 1),
        's_jan': DateTime(2026, 12, 2),
        's_mar': DateTime(2026, 12, 3),
      };
      final sections = monthSections(EventPeriod.upcoming, [
        _card(slug: 's_feb', start: '2027-02-10'),
        _card(slug: 's_jan', start: '2027-01-20'),
        _card(
          slug: 's_mar',
          start: '2027-03-01',
          pinnedAt: DateTime(2026, 12, 4),
        ),
        _card(
          slug: 'pin_new',
          start: '2027-01-25',
          pinnedAt: DateTime(2027, 1, 10),
        ),
        _card(
          slug: 'pin_old',
          start: '2027-01-22',
          pinnedAt: DateTime(2027, 1, 5),
        ),
        _card(slug: 'jan_a', title: 'Alpha', start: '2027-01-15'),
        _card(slug: 'jan_b', title: 'Beta', start: '2027-01-05'),
        _card(slug: 'feb_a', start: '2027-02-02'),
      ], starredAt: (card) => stars[card.slug]);
      expect(sections.keys, ['Pinned', 'January 2027', 'February 2027']);
      expect(_slugs(sections['Pinned']!), [
        's_jan',
        's_feb',
        's_mar',
        'pin_new',
        'pin_old',
      ]);
      expect(_slugs(sections['January 2027']!), ['jan_b', 'jan_a']);
      expect(_slugs(sections['February 2027']!), ['feb_a']);
    });

    test('Past has no Pinned and sorts each month newest finish first', () {
      final sections = monthSections(
        EventPeriod.past,
        [
          _card(slug: 'p_old', end: '2026-10-05'),
          _card(slug: 'p_new', end: '2026-12-20'),
          _card(slug: 'p_starred', end: '2026-12-10'),
          _card(slug: 'p_nov', end: '2026-11-30'),
        ],
        starredAt: (card) =>
            card.slug == 'p_starred' ? DateTime(2026, 12, 1) : null,
      );
      expect(sections.keys, ['December 2026', 'November 2026', 'October 2026']);
      expect(_slugs(sections['December 2026']!), ['p_new', 'p_starred']);
      expect(_slugs(sections['November 2026']!), ['p_nov']);
      expect(_slugs(sections['October 2026']!), ['p_old']);
    });
  });

  test('on one day the strongest event leads a month', () {
    final sections = monthSections(EventPeriod.past, [
      _card(slug: 'a_small', end: '2026-12-20'),
      _card(slug: 'z_strong', end: '2026-12-20', maxAvgElo: 2700),
      _card(slug: 'newer', end: '2026-12-21'),
    ]);
    expect(_slugs(sections.values.single), ['newer', 'z_strong', 'a_small']);
  });

  group('hearts and stars helpers', () {
    test('key is unique sorted group ids, count is highest group id', () {
      final cards = [
        _card(slug: 'a', groupIds: const ['b', 'a']),
        _card(slug: 'b', groupIds: const ['b', 'c']),
        _card(slug: 'c'),
      ];
      expect(eventsDirectoryHeartsKey(cards), 'a,b,c');
      expect(eventCardHearts(cards[0], const {'a': 1, 'b': 3}), 3);
      expect(eventCardHearts(cards[2], const {'a': 4}), 0);
    });

    test('starredAt matches group ids and calendar alias, newest wins', () {
      final starredAt = eventDirectoryStarredAt([
        _favorite(
          eventId: 'gb1',
          eventName: 'World Rapid',
          createdAt: DateTime(2026, 12, 1),
        ),
        _favorite(
          eventId: calendarEventFavoriteIdFromName('World Rapid'),
          eventName: 'World Rapid',
          createdAt: DateTime(2026, 12, 5),
        ),
        _favorite(
          eventId: 'collection:world_rapid',
          eventName: 'World Rapid',
          createdAt: DateTime(2026, 12, 9),
        ),
        _favorite(
          eventId: 'gb_meta',
          eventName: 'Something Else',
          createdAt: DateTime(2026, 12, 7),
          metadata: {
            'cal_event_alias': calendarEventFavoriteIdFromName('Another Open'),
          },
        ),
        _favorite(
          eventId: calendarEventFavoriteIdFromName('Calendar Cup'),
          eventName: 'Calendar Cup',
          createdAt: DateTime(2026, 12, 3),
        ),
      ]);
      expect(
        starredAt(
          _card(slug: 'world', title: 'World Rapid', groupIds: const ['gb1']),
        ),
        DateTime(2026, 12, 5),
      );
      expect(
        starredAt(_card(slug: 'another', title: 'Another Open')),
        DateTime(2026, 12, 7),
      );
      expect(
        starredAt(_card(slug: 'calendar', title: 'Calendar Cup')),
        DateTime(2026, 12, 3),
      );
      expect(starredAt(_card(slug: 'plain', title: 'Plain')), isNull);
    });

    test('provider batches one query and fails to an empty map', () async {
      final players = [
        _player('1', '100'),
        _player('2', '200'),
        _player('3', '100'),
        _player('4', 'bad'),
      ];
      final repo = _HeartsRepository(
        matches: const {
          'gb1': [100, 200],
          'gb2': [200],
        },
      );
      final container = ProviderContainer(
        overrides: [
          favoritePlayersProviderNew.overrideWith(() => _Favorites(players)),
          gameRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      final hearts = await _readHearts(container, 'gb1,gb2');
      expect(hearts, {'gb1': 2, 'gb2': 1});
      expect(repo.calls, 1);
      expect(repo.lastEventIds, ['gb1', 'gb2']);
      expect(repo.lastFideIds, [100, 200]);

      expect(await _readHearts(container, ''), {});
      expect(repo.calls, 1);
    });

    test(
      'provider skips the query with no followed players and catches errors',
      () async {
        final repo = _HeartsRepository(error: StateError('down'));
        final noPlayers = ProviderContainer(
          overrides: [
            favoritePlayersProviderNew.overrideWith(() => _Favorites(const [])),
            gameRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(noPlayers.dispose);
        expect(await _readHearts(noPlayers, 'gb1'), {});
        expect(repo.calls, 0);

        final failing = ProviderContainer(
          overrides: [
            favoritePlayersProviderNew.overrideWith(
              () => _Favorites([_player('1', '100')]),
            ),
            gameRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(failing.dispose);
        expect(await _readHearts(failing, 'gb1'), {});
        expect(repo.calls, 1);
      },
    );
  });

  group('paging without jumps', () {
    test(
      'Past holds cards behind the latest reached day until no feed has more',
      () async {
        final reader = EventDirectoryReader(
          MockClient((request) async {
            final query = request.url.queryParameters;
            final body =
                _responses['past:${query['filter']}:${query['page']}'] ??
                _feed(const [], nextPage: null);
            return _jsonResponse(body);
          }),
        );
        final first = await reader.directoryAll((
          period: EventPeriod.past,
          query: '',
          date: null,
          month: null,
          page: 0,
        ));
        expect(first.completeUntil, DateTime(2026, 12, 18));
        final firstCards = [...first.major, ...first.chesscom, ...first.other];
        final shownFirst = orderEventDirectoryCardsByDate(
          shownDirectoryCards(
            EventPeriod.past,
            firstCards,
            first.completeUntil,
          ),
          past: true,
        );
        expect(_slugs(shownFirst), ['m20']);

        final second = await reader.directoryAll((
          period: EventPeriod.past,
          query: '',
          date: null,
          month: null,
          page: 1,
        ));
        expect(second.completeUntil, isNull);
        final allCards = _collect([
          firstCards,
          [...second.major, ...second.chesscom, ...second.other],
        ]);
        final shownSecond = orderEventDirectoryCardsByDate(
          shownDirectoryCards(EventPeriod.past, allCards, second.completeUntil),
          past: true,
        );
        expect(_slugs(shownSecond), [
          'm20',
          'm18',
          'm17',
          'm16',
          'c15',
          'c14',
          'o10',
        ]);
        expect(_slugs(shownSecond).take(shownFirst.length), _slugs(shownFirst));
      },
    );

    test('a day still loading shows alone, and starred events always do', () {
      final until = DateTime(2027, 1, 2);
      final sameDay = [
        _card(slug: 'a', start: '2027-01-02'),
        _card(slug: 'b', start: '2027-01-02'),
        _card(slug: 'far', start: '2027-02-01'),
        _card(slug: 'far_star', start: '2027-02-01'),
      ];
      List<String> shown(List<EventCardData> cards) => _slugs(
        shownDirectoryCards(
          EventPeriod.upcoming,
          cards,
          until,
          starredAt: (card) =>
              card.slug == 'far_star' ? DateTime(2026, 12) : null,
        ),
      );
      expect(shown(sameDay), ['a', 'b', 'far_star']);
      expect(shown([_card(slug: 'first', start: '2027-01-01'), ...sameDay]), [
        'first',
        'far_star',
      ]);
    });

    test('a feed that only repeats another one still counts', () async {
      final reader = EventDirectoryReader(
        MockClient(
          (request) async => _jsonResponse(
            request.url.queryParameters['filter'] == 'chesscom'
                ? _feed(const [], nextPage: null)
                : _feed([
                    _card(slug: 'same', end: '2026-12-20'),
                    if (request.url.queryParameters['filter'] == 'all')
                      _card(slug: 'older', end: '2026-11-01'),
                  ], nextPage: 1),
          ),
        ),
      );
      final page = await reader.directoryAll((
        period: EventPeriod.past,
        query: '',
        date: null,
        month: null,
        page: 0,
      ));
      expect(page.completeUntil, DateTime(2026, 12, 20));
    });

    test(
      'Upcoming holds cards behind the earliest reached day, pins always show',
      () async {
        final reader = EventDirectoryReader(
          MockClient((request) async {
            final query = request.url.queryParameters;
            final body =
                _responses['upcoming:${query['filter']}:${query['page']}'] ??
                _feed(const [], nextPage: null);
            return _jsonResponse(body);
          }),
        );
        final first = await reader.directoryAll((
          period: EventPeriod.upcoming,
          query: '',
          date: null,
          month: null,
          page: 0,
        ));
        expect(first.completeUntil, DateTime(2027, 1, 10));
        final firstCards = [...first.major, ...first.chesscom, ...first.other];
        final shownFirst = shownDirectoryCards(
          EventPeriod.upcoming,
          firstCards,
          first.completeUntil,
        );
        expect(_slugs(shownFirst), containsAll(['m05', 'pinned30']));
        expect(_slugs(shownFirst), isNot(contains('m10')));

        final second = await reader.directoryAll((
          period: EventPeriod.upcoming,
          query: '',
          date: null,
          month: null,
          page: 1,
        ));
        expect(second.completeUntil, isNull);
        final allCards = _collect([
          firstCards,
          [...second.major, ...second.chesscom, ...second.other],
        ]);
        final shownSecond = shownDirectoryCards(
          EventPeriod.upcoming,
          allCards,
          second.completeUntil,
        );
        final sections = monthSections(EventPeriod.upcoming, shownSecond);
        expect(sections.keys, ['Pinned', 'January 2027']);
        expect(_slugs(sections['Pinned']!), ['pinned30']);
        expect(_slugs(sections['January 2027']!), [
          'm05',
          'm10',
          'm12',
          'm15',
          'c20',
          'c22',
          'o25',
        ]);
        final nonPinnedFirst = _slugs(
          shownFirst.where((card) => card.pinnedAt == null).toList(),
        );
        expect(
          _slugs(sections['January 2027']!).take(nonPinnedFirst.length),
          nonPinnedFirst,
        );
      },
    );
  });
}

String _feed(List<EventCardData> cards, {required int? nextPage}) =>
    jsonEncode({
      'view': 'timeline',
      'groups': [
        {
          'title': 'Events',
          'cards': [for (final card in cards) card.raw],
        },
      ],
      if (nextPage != null) 'nextPage': nextPage,
      'globe': false,
    });

http.Response _jsonResponse(String body) => http.Response(
  body,
  200,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

List<EventCardData> _collect(List<List<EventCardData>> pages) {
  final out = <EventCardData>[];
  final seen = <(String, String?)>{};
  for (final page in pages) {
    for (final card in page) {
      if (seen.add((card.slug, card.edition))) out.add(card);
    }
  }
  return out;
}

final Map<String, String> _responses = {
  'past:all:0': _feed([
    _card(slug: 'm20', end: '2026-12-20'),
    _card(slug: 'm18', end: '2026-12-18'),
  ], nextPage: 1),
  'past:chesscom:0': _feed([
    _card(slug: 'c15', end: '2026-12-15'),
  ], nextPage: 1),
  'past:fide:0': _feed([_card(slug: 'o10', end: '2026-12-10')], nextPage: null),
  'past:all:1': _feed([
    _card(slug: 'm17', end: '2026-12-17'),
    _card(slug: 'm16', end: '2026-12-16'),
  ], nextPage: null),
  'past:chesscom:1': _feed([
    _card(slug: 'c14', end: '2026-12-14'),
  ], nextPage: null),
  'past:fide:1': _feed(const [], nextPage: null),
  'upcoming:all:0': _feed([
    _card(slug: 'm05', start: '2027-01-05'),
    _card(slug: 'm10', start: '2027-01-10'),
    _card(
      slug: 'pinned30',
      start: '2027-01-30',
      pinnedAt: DateTime(2026, 12, 20),
    ),
  ], nextPage: 1),
  'upcoming:chesscom:0': _feed([
    _card(slug: 'c20', start: '2027-01-20'),
  ], nextPage: 1),
  'upcoming:fide:0': _feed([
    _card(slug: 'o25', start: '2027-01-25'),
  ], nextPage: null),
  'upcoming:all:1': _feed([
    _card(slug: 'm12', start: '2027-01-12'),
    _card(slug: 'm15', start: '2027-01-15'),
  ], nextPage: null),
  'upcoming:chesscom:1': _feed([
    _card(slug: 'c22', start: '2027-01-22'),
  ], nextPage: null),
  'upcoming:fide:1': _feed(const [], nextPage: null),
};

Future<Map<String, int>> _readHearts(
  ProviderContainer container,
  String key,
) async {
  final provider = eventsDirectoryHeartsProvider(key);
  final sub = container.listen(provider, (_, __) {});
  try {
    return await container.read(provider.future);
  } finally {
    sub.close();
  }
}

FavoritePlayer _player(String id, String fideId) => FavoritePlayer(
  id: id,
  userId: 'u1',
  fideId: fideId,
  playerName: 'Player $id',
  metadata: const {},
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _Favorites extends FavoritePlayersNotifierNew {
  _Favorites(this._players);

  final List<FavoritePlayer> _players;

  @override
  Future<List<FavoritePlayer>> build() async => _players;
}

class _HeartsRepository extends Fake implements GameRepository {
  _HeartsRepository({this.matches = const {}, this.error});

  final Map<String, List<int>> matches;
  final Object? error;
  int calls = 0;
  List<String>? lastEventIds;
  List<int>? lastFideIds;

  @override
  Future<Map<String, List<int>>> getForYouFavoritePlayerFideIdsByEventIds({
    required List<String> eventIds,
    required List<int> favoriteFideIds,
  }) async {
    calls++;
    lastEventIds = eventIds;
    lastFideIds = favoriteFideIds;
    if (error != null) throw error!;
    return matches;
  }
}
