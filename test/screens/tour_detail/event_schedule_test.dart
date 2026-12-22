import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_before_start_provider.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_schedule.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_star_reminder.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/utils/event_time_control.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/world_rapid_blitz_2026.dart';

TourModel _category(
  String name, {
  String? id,
  String tc = '90 min + 30 sec / move',
  List<DateTime> dates = const [],
}) => TourModel(
  tour: Tour.fromJson({
    'id': id ?? name,
    'name': name,
    'slug': 'slug',
    'info': {'tc': tc},
    'created_at': '2026-12-01T00:00:00Z',
    'url': '',
    'tier': 4,
    'dates': [for (final date in dates) date.toIso8601String()],
    'players': const [],
  }),
  roundStatus: RoundStatus.upcoming,
);

Round _round(String tourId, String name, DateTime? startsAt) => Round(
  id: '$tourId $name',
  slug: name,
  tourId: tourId,
  tourSlug: 'slug',
  name: name,
  createdAt: DateTime(1970),
  startsAt: startsAt,
  url: '',
);

TourDetailViewModel _detail(
  List<TourModel> categories,
  String selectedId, {
  List<String> live = const [],
}) => TourDetailViewModel(
  aboutTourModel: AboutTourModel.fromTour(
    categories.firstWhere((model) => model.tour.id == selectedId).tour,
  ),
  liveTourIds: live,
  tours: categories,
);

List<String> _read(EventScheduleLane lane) => [
  for (final day in lane.days)
    '${day.date.day} ${day.kind?.name} ${day.summary}',
];

void main() {
  group('World Rapid & Blitz 2026', () {
    final categories = worldRapidBlitzCategories();
    final lanes = buildEventSchedule(
      categories: categories,
      roundsByTourId: worldRapidBlitzRounds(),
      groupName: kWorldRapidBlitzName,
    );

    test('reads as an Open and a Women schedule across Rapid and Blitz', () {
      expect(lanes.map((lane) => lane.label), ['Open', 'Women']);
      expect(_read(lanes.first), [
        '26 rapid Rounds 1–5',
        '27 rapid Rounds 6–9',
        '28 rapid Rounds 10–13',
        '29 blitz Rounds 1–13',
        '30 blitz Rounds 14–19, finals',
      ]);
      expect(_read(lanes.last), [
        '26 rapid Rounds 1–4',
        '27 rapid Rounds 5–8',
        '28 rapid Rounds 9–11',
        '29 blitz Rounds 1–10',
        '30 blitz Rounds 11–15, finals',
      ]);
    });

    test('lists each round once, though two board sections play it', () {
      // Both board sections of Rapid and of Blitz, and the finals.
      expect(lanes.first.tourIds, hasLength(5));
      expect(lanes.first.days.first.rounds.map((round) => round.name), [
        for (var n = 1; n <= 5; n++) 'Round $n',
      ]);
      // A final of several games is one entry, at its first game.
      final finals = lanes.first.days.last.rounds.last;
      expect(finals.name, 'Finals');
      expect(finals.startsAt!.toUtc(), DateTime.utc(2026, 12, 30, 16, 17));
    });

    test('gives every group its own name in the picker', () {
      final labels = categoryPickerLabels(
        categories,
        groupName: kWorldRapidBlitzName,
      ).values;
      expect(labels.toSet(), hasLength(8));
      expect(
        labels,
        containsAll([
          'Rapid | Women',
          'Rapid | Open | Boards 1-30',
          'Blitz | Stage 1 | Women',
          'Blitz | Stage 1 | Open | Boards 1-30',
          'Blitz | Stage 2 | Open',
        ]),
      );
    });
  });

  test('the picker keeps the short names while they differ', () {
    expect(
      categoryPickerLabels([
        _category('Festival 2027 | Group Stage | A'),
        _category('Festival 2027 | Group Stage | B'),
      ], groupName: 'Festival 2027').values,
      ['A', 'B'],
    );
  });

  test('one schedule for groups that play at the same times', () {
    final start = DateTime(2026, 12, 26, 9);
    final lanes = buildEventSchedule(
      categories: [
        _category('Navidad | Open'),
        _category('Navidad | Cerrado A (GM)'),
      ],
      roundsByTourId: {
        for (final id in ['Navidad | Open', 'Navidad | Cerrado A (GM)'])
          id: [_round(id, 'Round 1', start)],
      },
      groupName: 'Navidad',
    );
    expect(lanes, hasLength(1));
    expect(lanes.single.label, isNull);
    expect(lanes.single.tourIds, hasLength(2));
    expect(_read(lanes.single), ['26 classical Round 1']);
  });

  test('a side event open to everybody is in every group', () {
    final blitz = DateTime(2027, 1, 1, 20);
    final lanes = buildEventSchedule(
      categories: [
        _category('Staufer | Open A'),
        _category('Staufer | Open B'),
        _category('Staufer | Blitz', tc: '3 min + 2 sec / move'),
      ],
      roundsByTourId: {
        'Staufer | Open A': [
          _round('Staufer | Open A', 'Round 1', DateTime(2027, 1, 2, 10)),
        ],
        'Staufer | Open B': [
          _round('Staufer | Open B', 'Round 1', DateTime(2027, 1, 2, 16)),
        ],
        // Only the first round has a time; the rest are the same evening.
        'Staufer | Blitz': [
          _round('Staufer | Blitz', 'Round 1', blitz),
          for (var n = 2; n <= 9; n++)
            _round('Staufer | Blitz', 'Round $n', null),
        ],
      },
      groupName: 'Staufer',
    );
    expect(lanes.map((lane) => lane.label), ['Open A', 'Open B']);
    for (final lane in lanes) {
      expect(_read(lane), ['1 blitz Rounds 1–9', '2 classical Round 1']);
      expect(lane.days.first.startsAt, blitz);
    }
  });

  test('a classical event with one timed round is not all played that day', () {
    final lanes = buildEventSchedule(
      categories: [_category('League')],
      roundsByTourId: {
        'League': [
          _round('League', 'Round 1', DateTime(2027, 1, 2, 10)),
          for (var n = 2; n <= 9; n++) _round('League', 'Round $n', null),
        ],
      },
    );
    expect(_read(lanes.single), ['2 classical Round 1']);
  });

  test('a name with two time controls gives none', () {
    String? kind(String name) => buildEventSchedule(
      categories: [_category(name, tc: 'see website')],
      roundsByTourId: {
        name: [_round(name, 'Round 1', DateTime(2027, 1, 2, 10))],
      },
    ).single.days.single.kind?.name;
    expect(kind('City Rapid & Blitz'), isNull);
    expect(kind('City Rapid & Blitz | Rapid'), 'rapid');
    expect(kind('City Rapid & Blitz | Blitz | Women'), 'blitz');
    expect(kind('City Rapid & Blitz | Women'), isNull);
    expect(kind('City Blitz'), 'blitz');
  });

  test('the star asks for the event\'s own alerts when no group says how it '
      'is played', () {
    List<EventScheduleLane> lanes(String tc) => buildEventSchedule(
      categories: [_category('City Rapid & Blitz', tc: tc)],
      roundsByTourId: {
        'City Rapid & Blitz': [
          _round('City Rapid & Blitz', 'Round 1', DateTime(2027, 1, 2, 10)),
        ],
      },
    );
    expect(starAlertKinds(lanes('see website'), 'blitz'), {
      TimeControlBucket.blitz,
    });
    expect(starAlertKinds(lanes('see website'), null), isEmpty);
    expect(starAlertKinds(lanes('15 min + 10 sec / move'), 'blitz'), {
      TimeControlBucket.rapid,
    });
    // The rounds are still loading.
    expect(starAlertKinds(const [], 'blitz'), isEmpty);
  });

  test('named stages in a day: two are listed, more read as a range', () {
    String summary(List<String> names) => buildEventSchedule(
      categories: [_category('Cup')],
      roundsByTourId: {
        'Cup': [
          for (final (i, name) in names.indexed)
            _round('Cup', name, DateTime(2027, 1, 2, 10 + i)),
        ],
      },
    ).single.days.single.summary;
    expect(summary(['Semifinals', 'Finals']), 'Semifinals, finals');
    expect(
      summary(['Quarterfinals', 'Semifinals', 'Finals']),
      'Quarterfinals – finals',
    );
  });

  test('rounds without a day are left out', () {
    final lanes = buildEventSchedule(
      categories: [_category('League')],
      roundsByTourId: {
        'League': [_round('League', 'Round 1', null)],
      },
    );
    expect(lanes.single.days, isEmpty);
  });

  test('a round without a name is left out, and its day with it', () {
    final lanes = buildEventSchedule(
      categories: [_category('League', tc: '3 min + 2 sec / move')],
      roundsByTourId: {
        'League': [
          _round('League', ' ', DateTime(2027, 1, 2, 10)),
          _round('League', 'Round 2', null),
        ],
      },
    );
    expect(lanes.single.days, isEmpty);
  });

  test('an unreadable clock leaves the time control out', () {
    final lanes = buildEventSchedule(
      categories: [_category('League', tc: 'see website')],
      roundsByTourId: {
        'League': [_round('League', 'Round 1', DateTime(2027, 1, 2, 10))],
      },
    );
    expect(lanes.single.days.single.kind, isNull);
  });

  group('before the start', () {
    final now = DateTime(2026, 12, 21, 21);
    final early = _category('Early', dates: [DateTime(2026, 12, 26, 9)]);
    final late = _category('Late', dates: [DateTime(2026, 12, 29, 9)]);

    test('covers every group until one has started', () {
      final before = resolveEventBeforeStart(
        _detail([early, late], 'Late'),
        now,
      )!;
      expect(before.wholeEvent, isTrue);
      expect(before.tourIds, ['Early', 'Late']);
      expect(before.startsAt, DateTime(2026, 12, 26, 9));
    });

    test('then only a group whose own play is still ahead', () {
      final during = DateTime(2026, 12, 27);
      final before = resolveEventBeforeStart(
        _detail([early, late], 'Late'),
        during,
      )!;
      expect(before.wholeEvent, isFalse);
      expect(before.tourIds, ['Late']);
      expect(
        resolveEventBeforeStart(_detail([early, late], 'Early'), during),
        isNull,
      );
    });

    test('covers only the selected group once another is in play', () {
      final before = resolveEventBeforeStart(
        _detail([early, late], 'Late', live: ['Early']),
        DateTime(2026, 12, 26, 9, 10),
      )!;
      expect(before.wholeEvent, isFalse);
      expect(before.tourIds, ['Late']);
    });

    test('a group without a date does not shrink the plan', () {
      final undated = _category('Finals');
      final tours = [early, undated, late];
      final before = resolveEventBeforeStart(_detail(tours, 'Late'), now)!;
      expect(before.wholeEvent, isTrue);
      expect(before.tourIds, ['Early', 'Finals', 'Late']);
      expect(before.startsAt, DateTime(2026, 12, 26, 9));
      // In play or once another group has started, it changes nothing.
      expect(
        resolveEventBeforeStart(
          _detail(tours, 'Late', live: ['Finals']),
          now,
        )!.tourIds,
        ['Late'],
      );
      expect(
        resolveEventBeforeStart(
          _detail(tours, 'Late'),
          DateTime(2026, 12, 27),
        )!.tourIds,
        ['Late'],
      );
      expect(
        resolveEventBeforeStart(
          _detail(tours, 'Early'),
          DateTime(2026, 12, 27),
        ),
        isNull,
      );
    });

    test('World Rapid & Blitz covers all eight groups', () {
      final before = resolveEventBeforeStart(
        _detail(worldRapidBlitzCategories(), 'blitz-women'),
        now,
      )!;
      expect(before.wholeEvent, isTrue);
      expect(before.tourIds, hasLength(8));
      expect(before.startsAt.toUtc(), DateTime.utc(2026, 12, 26, 11, 5));
    });

    test('is over for a group in play before its planned start', () {
      expect(
        resolveEventBeforeStart(
          _detail([early], 'Early', live: ['Early']),
          now,
        ),
        isNull,
      );
      // Live on time, its boards not in yet: still waiting for them.
      expect(
        resolveEventBeforeStart(
          _detail([early], 'Early', live: ['Early']),
          DateTime(2026, 12, 26, 9, 1),
        ),
        isNotNull,
      );
    });

    test('waits for a first round later than the date', () {
      final detail = _detail([early], 'Early');
      final noon = DateTime(2026, 12, 26, 12);
      final round = DateTime(2026, 12, 26, 14);
      expect(resolveEventBeforeStart(detail, noon), isNull);
      expect(
        resolveEventBeforeStart(detail, noon, firstRound: round)!.startsAt,
        round,
      );
      expect(
        resolveEventBeforeStart(
          detail,
          DateTime(2026, 12, 26, 15, 30),
          firstRound: round,
        ),
        isNull,
      );
    });

    test('equal answers compare equal', () {
      final detail = _detail([early, late], 'Late');
      expect(
        resolveEventBeforeStart(detail, now),
        resolveEventBeforeStart(detail, now.add(const Duration(minutes: 1))),
      );
    });

    test('waits a little for late pairings, not for ever', () {
      final detail = _detail([early], 'Early');
      expect(
        resolveEventBeforeStart(detail, DateTime(2026, 12, 26, 9, 30)),
        isNotNull,
      );
      expect(
        resolveEventBeforeStart(detail, DateTime(2026, 12, 26, 10, 30)),
        isNull,
      );
    });

    test('says nothing about an event without dates', () {
      expect(
        resolveEventBeforeStart(
          _detail([_category('Engines')], 'Engines'),
          now,
        ),
        isNull,
      );
    });
  });
}
