import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_card.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_open.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_reader.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/event_card/event_card.dart';
import 'package:chessever2/widgets/event_card/event_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

/// A server that takes its time.
class _SlowEvents extends Fake implements GroupBroadcastRepository {
  final answer = Completer<GroupBroadcast>();

  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) => answer.future;
}

/// No internet: no star can be given or taken.
class _OfflineStars extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => [
    _favorite(
      eventId: '54th_rilton_cup',
      eventName: 'Rilton Cup',
      createdAt: DateTime(2026, 12, 27),
    ),
  ];

  @override
  Future<void> removeFavorite(String eventId, {String? eventName}) async =>
      throw const SocketException('Failed host lookup');
}

void main() {
  test('an event over New Year reads the same on both sides of it', () {
    String dates(DateTime now) => TimeUtils.shortDateRange(
      DateTime(2026, 12, 27),
      DateTime(2027, 1, 5),
      now: now,
    );
    expect(dates(DateTime(2026, 12, 31)), 'Dec 27 - Jan 5');
    expect(dates(DateTime(2027, 1, 1)), 'Dec 27 - Jan 5');
    expect(dates(DateTime(2028, 1, 1)), 'Dec 27 - Jan 5, 2027');
  });

  testWidgets('larger text never cuts the average rating of an event', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Align(
                alignment: Alignment.topCenter,
                child: EventDirectoryCard(
                  card: EventCardData({
                    'slug': 'rilton',
                    'title': 'Rilton Cup',
                    'editionId': 'open',
                    'state': 'current',
                    'start': '2026-12-27',
                    'end': '2027-01-05',
                    'maxAvgElo': 2507,
                  }),
                  now: DateTime(2026, 12, 31),
                  onOpen: () {},
                ),
              );
            },
          ),
        ),
      ),
    );
    final line = tester.renderObject<RenderParagraph>(
      find.textContaining('2507'),
    );
    expect(line.text.toPlainText(), contains('Dec 27'));
    expect(line.didExceedMaxLines, isFalse);
  });

  testWidgets('larger text keeps the rating beside the dates', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Align(
              alignment: Alignment.topLeft,
              child: MediaQuery.withClampedTextScaling(
                minScaleFactor: 1.15,
                maxScaleFactor: 1.15,
                child: const EventMetaLine(
                  dates: 'Jan 1 - 6',
                  timeControlSpan: TextSpan(text: 'Blitz'),
                  showLocation: false,
                  location: null,
                  showElo: true,
                  elo: 2650,
                ),
              ),
            );
          },
        ),
      ),
    );
    final dates = find.textContaining('Jan 1', findRichText: true);
    final rating = find.textContaining('2650', findRichText: true);
    final words = tester.renderObject<RenderParagraph>(dates);
    final written = words
        .getBoxesForSelection(
          TextSelection(
            baseOffset: 0,
            extentOffset: words.text.toPlainText().length,
          ),
        )
        .last
        .right;
    expect(
      tester.getTopLeft(rating).dx - tester.getTopLeft(dates).dx - written,
      lessThan(2),
    );
  });

  testWidgets("larger text keeps last year's dates whole on a small phone", (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Center(
              child: SizedBox(
                width: 180,
                child: MediaQuery.withClampedTextScaling(
                  minScaleFactor: 1.15,
                  child: const EventMetaLine(
                    dates: 'Dec 26 - 30, 2026',
                    timeControlSpan: TextSpan(text: 'Blitz'),
                    showLocation: false,
                    location: null,
                    showElo: true,
                    elo: 2730,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    final line = tester.renderObject<RenderParagraph>(
      find.textContaining('2026', findRichText: true),
    );
    expect(line.didExceedMaxLines, isFalse);
    expect(
      tester
          .getRect(find.textContaining('2730', findRichText: true))
          .right,
      lessThanOrEqualTo(tester.getRect(find.byType(EventMetaLine)).right + 1),
    );
  });

  testWidgets('a star that could not be saved says so', (tester) async {
    late WidgetRef ref;
    late BuildContext page;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [favoriteEventsProvider.overrideWith(_OfflineStars.new)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, r, _) {
                (page, ref) = (context, r);
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    final changed = toggleEventFavorite(
      context: page,
      ref: ref,
      model: GroupEventCardModel.fromGroupBroadcast(
        GroupBroadcast(
          id: '54th_rilton_cup',
          createdAt: DateTime(2026, 12, 27),
          name: 'Rilton Cup',
          search: const [],
        ),
        const [],
      ),
    );
    await tester.pump();
    expect(await changed, isNull);
    await tester.pump();
    expect(find.textContaining('No internet connection'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('a tapped event opens without waiting for a slow server', (
    tester,
  ) async {
    final events = _SlowEvents();
    final routes = <String?>[];
    late WidgetRef ref;
    late BuildContext page;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [groupBroadcastRepositoryProvider.overrideWithValue(events)],
        child: MaterialApp(
          onGenerateRoute: (settings) {
            routes.add(settings.name);
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => Consumer(
                builder: (context, r, _) {
                  if (settings.name == '/') (page, ref) = (context, r);
                  return const Scaffold();
                },
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      openEventDirectoryCard(
        page,
        ref,
        _card(
          slug: 'rilton',
          title: 'Rilton Cup',
          startsAt: '2026-12-27T12:00:00Z',
          end: '2027-01-05',
          groupIds: const ['54th_rilton_cup'],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(routes, ['/', '/tournament_detail_screen']);
    final open = ref.read(selectedBroadcastModelProvider)!;
    expect(open.id, '54th_rilton_cup');
    expect(open.name, 'Rilton Cup');
    expect(open.dateStart, DateTime.utc(2026, 12, 27, 12));
    expect(open.dateEnd, DateTime.utc(2027, 1, 5));
    expect(open.writerKnown, isFalse);

    // A late no is not an error any more.
    events.answer.completeError(StateError('offline'));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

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

    test('live events go by rating, engines last', () {
      final groups = currentEventGroups([
        _card(slug: 'engine', state: 'live', maxAvgElo: 3300),
        _card(slug: 'low', state: 'live', maxAvgElo: 2000),
        _card(slug: 'high', state: 'live', maxAvgElo: 2700),
      ], DateTime(2026, 12, 28, 15));
      expect(groups.keys, ['Live now']);
      expect(_slugs(groups['Live now']!), ['high', 'low', 'engine']);
    });

    test('the others go by next round, then rating', () {
      final now = DateTime(2026, 12, 28, 15);
      String at(int hours) => now.add(Duration(hours: hours)).toIso8601String();
      final groups = currentEventGroups([
        _card(slug: 'later', maxAvgElo: 2700, nextRoundAt: at(2)),
        _card(slug: 'soon_low', maxAvgElo: 2000, nextRoundAt: at(1)),
        _card(slug: 'soon_high', maxAvgElo: 2500, nextRoundAt: at(1)),
      ], now);
      expect(_slugs(groups['Playing later today']!), [
        'soon_high',
        'soon_low',
        'later',
      ]);
    });

    test('a live card shows whatever its state says', () {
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

  group('stars', () {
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
  });

  group('Major and Other', () {
    Map<String, List<String>> split({
      List<EventCardData> major = const [],
      List<EventCardData> chesscom = const [],
      List<EventCardData> other = const [],
    }) => {
      for (final MapEntry(:key, :value) in eventDirectoryGroups(
        major: major,
        chesscom: chesscom,
        other: other,
      ).entries)
        key.name: _slugs(value),
    };

    test('of Chess.com only Speed Chess and FIDE events are major', () {
      final league = _card(slug: 'ccl', title: 'Collegiate Chess League');
      expect(
        split(
          major: [
            _card(slug: 'tata', title: 'Tata Steel Chess 2027'),
            _card(slug: 'tt', title: 'Titled Tuesday December 22 2026'),
            league,
            _card(slug: 'fq', title: 'FIDE Freestyle Championship Qualifiers'),
          ],
          chesscom: [
            _card(slug: 'scc', title: 'Speed Chess Championship XI (2026–27)'),
            // The very card the Major feed has.
            league,
            _card(slug: 'fq', title: 'FIDE Freestyle Championship Qualifiers'),
            _card(slug: 'bullet-brawl', title: 'Bullet Brawl'),
          ],
          other: [
            _card(slug: 'tata', title: 'Tata Steel Chess 2027'),
            _card(slug: 'local', title: 'Local Open'),
          ],
        ),
        {
          'major': ['tata', 'fq', 'scc'],
          'other': ['tt', 'ccl', 'local', 'bullet-brawl'],
        },
      );
    });

    test('one event under two addresses shows once, with its winner', () {
      final groups = eventDirectoryGroups(
        major: [
          _card(
            slug: 'scc-hub',
            title: 'Speed Chess Championship 2026 (XI)',
            start: '2026-11-16',
          ),
          _card(
            slug: 'tt-dec-22',
            title: 'Titled Tuesday December 22 2026',
            start: '2026-12-22',
          ),
        ],
        chesscom: [
          _card(
            slug: 'speed-chess',
            title: 'Speed Chess Championship',
            start: '2026-11-16',
          ),
          _card(
            slug: 'womens',
            title: 'Women’s Speed Chess Championship',
            start: '2026-11-16',
          ),
          _card(
            slug: 'titled-tuesday',
            title: 'Titled Tuesday',
            start: '2026-12-22',
            editionId: 'x',
          ),
          _card(
            slug: 'titled-tuesday',
            title: 'Titled Tuesday',
            start: '2026-12-15',
            editionId: 'w',
          ),
        ],
        other: const [],
      );
      expect(_slugs(groups[EventDirectoryGroup.major]!), ['scc-hub', 'womens']);
      expect(
        [for (final card in groups[EventDirectoryGroup.other]!) card.edition],
        ['x', 'w'],
      );
    });
  });

  group('paging without jumps', () {
    EventDirectoryReader reader(
      Map<String, String> feeds, [
      List<String>? log,
    ]) => EventDirectoryReader(
      MockClient((request) async {
        final query = request.url.queryParameters;
        final key = '${query['filter']}:${query['page']}';
        log?.add(key);
        final body = feeds[key];
        return body == null ? http.Response('', 503) : _jsonResponse(body);
      }),
    );
    EventDirectorySelection of(EventPeriod period) =>
        (period: period, query: '', date: null, month: null, page: 0);
    List<String> shown(EventDirectoryFeeds feeds, EventDirectoryGroup group) =>
        _slugs(
          shownDirectoryCards(
            feeds.period,
            feeds.groups[group]!,
            feeds.completeUntil(group),
          ),
        );

    test('the calendar’s pages never hide or page Major Events', () async {
      final log = <String>[];
      final source = reader({
        'all:0': _feed([
          _card(slug: 'm16', start: '2027-01-16'),
          _card(slug: 'm25', start: '2027-02-25'),
        ], nextPage: null),
        'chesscom:0': _feed(const [], nextPage: null),
        'fide:0': _feed([
          _card(slug: 'o02', start: '2027-01-02'),
          _card(slug: 'o04', start: '2027-01-04'),
        ], nextPage: 1),
        'fide:1': _feed([
          _card(slug: 'm16', start: '2027-01-16'),
          _card(slug: 'o20', start: '2027-01-20'),
        ], nextPage: null),
      }, log);
      final selection = of(EventPeriod.upcoming);
      final first = await source.firstPages(selection);
      expect(shown(first, EventDirectoryGroup.major), ['m16', 'm25']);
      expect(first.hasMore(EventDirectoryGroup.major), isFalse);
      expect(shown(first, EventDirectoryGroup.other), ['o02']);

      log.clear();
      final next = await source.readOn(
        first,
        first.toReadFor(EventDirectoryGroup.other),
        selection,
      );
      expect(log, ['fide:1']);
      expect(shown(next, EventDirectoryGroup.major), ['m16', 'm25']);
      expect(shown(next, EventDirectoryGroup.other), ['o02', 'o04', 'o20']);
      expect(next.hasMore(EventDirectoryGroup.other), isFalse);
    });

    test('Other waits for Major Events to get as far', () async {
      final source = reader({
        'all:0': _feed([_card(slug: 'm20', end: '2026-12-20')], nextPage: 1),
        'all:1': _feed([_card(slug: 'm10', end: '2026-12-10')], nextPage: null),
        'chesscom:0': _feed(const [], nextPage: null),
        'fide:0': _feed([
          _card(slug: 'o22', end: '2026-12-22'),
          _card(slug: 'm20', end: '2026-12-20'),
          _card(slug: 'm10', end: '2026-12-10'),
        ], nextPage: null),
      });
      final selection = of(EventPeriod.past);
      final first = await source.firstPages(selection);
      // Not "m10" as one of the others, before its own list has it.
      expect(shown(first, EventDirectoryGroup.other), ['o22']);
      expect(first.toReadFor(EventDirectoryGroup.other), [
        EventDirectoryFilter.all,
      ]);
      final next = await source.readOn(first, [
        EventDirectoryFilter.all,
      ], selection);
      expect(shown(next, EventDirectoryGroup.major), ['m20', 'm10']);
      expect(shown(next, EventDirectoryGroup.other), ['o22']);
    });

    test('a list that cannot be read leaves the others standing', () async {
      final feeds = {
        'all:0': _feed([_card(slug: 'm')], nextPage: null),
        'chesscom:0': _feed(const [], nextPage: null),
      };
      final source = reader(feeds);
      final selection = of(EventPeriod.past);
      final first = await source.firstPages(selection);
      expect(_slugs(first.groups[EventDirectoryGroup.major]!), ['m']);
      expect(first.hasMore(EventDirectoryGroup.other), isTrue);
      feeds['fide:0'] = _feed([_card(slug: 'o')], nextPage: null);
      final next = await source.readOn(
        first,
        first.toReadFor(EventDirectoryGroup.other),
        selection,
      );
      expect(_slugs(next.groups[EventDirectoryGroup.other]!), ['o']);
      expect(next.failed, isEmpty);

      await expectLater(
        reader(const {}).firstPages(selection),
        throwsStateError,
      );
    });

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
