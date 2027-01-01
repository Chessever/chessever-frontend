import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/widgets/event_card/event_next_round_provider.dart';
import 'package:flutter_test/flutter_test.dart';

GamesAppBarModel _round({
  required String id,
  required String name,
  required DateTime? startsAt,
  required RoundStatus status,
}) {
  return GamesAppBarModel(
    id: id,
    name: name,
    startsAt: startsAt,
    roundStatus: status,
  );
}

List<String> _ids(List<GamesAppBarModel> rounds) =>
    rounds.map((round) => round.id).toList(growable: false);

void main() {
  test('a round that was played before its planned start is not next', () async {
    final now = DateTime.utc(2026, 12, 31, 14);
    Round round(int number, Duration untilStart) => Round(
      id: 'r$number',
      slug: 'runda-$number',
      tourId: 'tour',
      tourSlug: 'tour',
      name: 'Runda $number',
      createdAt: now,
      startsAt: now.add(untilStart),
      url: '',
    );
    final asked = <List<String>>[];
    Future<String?> next(List<Round> rounds, Set<String> played) async {
      asked.clear();
      final begun = await begunBeforeNext(
        rounds,
        now: now,
        read: (ids) async {
          asked.add(ids);
          return ids.toSet().intersection(played);
        },
      );
      return pickNextRound(rounds, begunRoundIds: begun!, now: now)?.name;
    }

    final rounds = [
      round(7, const Duration(hours: -24)),
      round(9, const Duration(hours: -5)),
      round(8, const Duration(hours: 1)),
      round(10, const Duration(hours: 20)),
    ];
    expect(await next(rounds, {'r7', 'r8', 'r9'}), 'Runda 10');
    expect(await next(rounds.sublist(0, 3), {'r7', 'r8', 'r9'}), isNull);
    expect(await next(rounds, {'r7', 'r9'}), 'Runda 8');
    expect(asked, [
      ['r9', 'r8'],
    ], reason: 'one read tells of the late round and of the next');
    // Nothing is read for an event that is yet to start.
    expect(await next(rounds.sublist(2), const {}), 'Runda 8');
    expect(asked, isEmpty);
    expect(
      await begunBeforeNext(
        rounds,
        now: now,
        read: (_) async => throw StateError('offline'),
      ),
      isNull,
    );
  });

  test('every country in the player list has a code both ways', () {
    // 890 players had no flag, and Countrymen was empty for them.
    for (final code in const [
      'CUR', 'NCL', 'SOL', 'BIZ', 'COM', 'GRN', //
      'KIR', 'IVB', 'TGA', 'GRL', 'MHL',
    ]) {
      expect(CountryUtils.toFideCode(CountryUtils.toIso2Code(code)), code);
    }
  });

  group('GamesAppBarModel.status', () {
    test('treats backend live ids as live even when startsAt is missing', () {
      final status = GamesAppBarModel.status(
        currentId: 'round-3',
        startsAt: null,
        liveRound: const ['round-3'],
      );

      expect(status, RoundStatus.live);
    });

    test('marks a synthetic stage live from any represented source round', () {
      final status = roundStatusForLiveSourceRounds(
        model: GamesAppBarModel(
          id: 'knockout-stage-tour-round-3',
          name: 'Round 3',
          startsAt: null,
          roundStatus: RoundStatus.upcoming,
          sourceRoundIds: const ['round-31', 'round-32'],
        ),
        liveRoundIds: const ['round-32'],
      );

      expect(status, RoundStatus.live);
    });
  });

  test('a late round stays the next one until it begins or 6 hours pass', () {
    // World Rapid 2026: Open round 5, planned 16:25Z, began at 17:31Z.
    Round round(String id, String name, DateTime startsAt) => Round(
      id: id,
      slug: id,
      tourId: id.split('-').first,
      tourSlug: '',
      name: name,
      createdAt: DateTime.utc(2026, 12),
      startsAt: startsAt,
      url: '',
    );
    final late = DateTime.utc(2026, 12, 26, 16, 25);
    final rounds = [
      round('open-4', 'Round 4', DateTime.utc(2026, 12, 26, 15, 5)),
      round('open-6', 'Round 6', DateTime.utc(2026, 12, 27, 11, 5)),
      round('open-5', 'Round 5', late),
      round('women-4', 'Round 4', DateTime.utc(2026, 12, 26, 15, 5)),
      round('women-5', 'Round 5', DateTime.utc(2026, 12, 27, 11, 5)),
    ];
    NextRoundInfo? next(DateTime now, Set<String> begun) =>
        pickNextRound(rounds, begunRoundIds: begun, now: now);
    const played = {'open-4', 'women-4'};

    final between = next(DateTime.utc(2026, 12, 26, 17, 20), played)!;
    expect(between.name, 'Round 5');
    expect(between.startsAt.isAtSameMomentAs(late), isTrue);
    expect(between.isLate(DateTime.utc(2026, 12, 26, 17, 20)), isTrue);

    // Being played: not next. Two sections start together: the first one.
    final live = next(DateTime.utc(2026, 12, 26, 17, 40), {
      ...played,
      'open-5',
    })!;
    expect(live.name, 'Round 6');
    expect(live.isLate(DateTime.utc(2026, 12, 26, 17, 40)), isFalse);

    // Both sections late: the one that has not begun is still next.
    expect(
      next(DateTime.utc(2026, 12, 27, 11, 30), {
        ...played,
        'open-5',
        'open-6',
      })!.name,
      'Round 5',
    );

    // Never played: gone after 6 hours, and nothing is left at the end.
    expect(next(DateTime.utc(2026, 12, 26, 22, 25), played)!.name, 'Round 5');
    expect(next(DateTime.utc(2026, 12, 26, 22, 26), played)!.name, 'Round 6');
    expect(next(DateTime.utc(2026, 12, 27, 17, 6), played), isNull);
  });

  group('sortRoundsForDisplay', () {
    test('keeps all future rounds in ascending order', () {
      final now = DateTime(2026, 3, 29, 10);
      final rounds = [
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(days: 2)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.add(const Duration(hours: 6)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        now: now,
      );

      expect(_ids(sorted), ['r1', 'r2', 'r3']);
    });

    test(
      'orders future rounds by round number when start times are missing',
      () {
        final now = DateTime(2026, 3, 29, 10);
        final rounds = [
          _round(
            id: 'r10',
            name: 'Round 10',
            startsAt: null,
            status: RoundStatus.upcoming,
          ),
          _round(
            id: 'r2',
            name: 'Round 2',
            startsAt: null,
            status: RoundStatus.upcoming,
          ),
          _round(
            id: 'r1',
            name: 'Round 1',
            startsAt: null,
            status: RoundStatus.upcoming,
          ),
        ];

        final sorted = sortRoundsForDisplay(
          rounds,
          resolveDate: (round) => round.startsAt,
          now: now,
        );

        expect(_ids(sorted), ['r1', 'r2', 'r10']);
      },
    );

    test('promotes the next round once every latest-round board finishes', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(minutes: 119)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r4',
          name: 'Round 4',
          startsAt: now.add(const Duration(days: 2)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        isRoundFullyPlayed: (round) => round.id == 'r1',
        now: now,
      );

      expect(_ids(sorted), ['r2', 'r1', 'r3', 'r4']);
    });

    test(
      'does not promote the next round while a latest-round board is open',
      () {
        final now = DateTime(2026, 3, 30, 16);
        final rounds = [
          _round(
            id: 'r1',
            name: 'Round 1',
            startsAt: now.subtract(const Duration(hours: 4)),
            status: RoundStatus.ongoing,
          ),
          _round(
            id: 'r2',
            name: 'Round 2',
            startsAt: now.add(const Duration(minutes: 30)),
            status: RoundStatus.upcoming,
          ),
          _round(
            id: 'r3',
            name: 'Round 3',
            startsAt: now.add(const Duration(days: 1)),
            status: RoundStatus.upcoming,
          ),
        ];

        final sorted = sortRoundsForDisplay(
          rounds,
          resolveDate: (round) => round.startsAt,
          isRoundFullyPlayed: (_) => false,
          now: now,
        );

        expect(_ids(sorted), ['r1', 'r2', 'r3']);
      },
    );

    test(
      'does not promote over a live round whose loaded boards all report finished',
      () {
        // 59th Biel International Masters, blitz category: round 5 was live
        // while every board we had loaded for it already reported a result, so
        // the fully-played gate opened and round 6 bubbled above the live round.
        final now = DateTime(2026, 3, 30, 16);
        final rounds = [
          _round(
            id: 'r4',
            name: 'Round 4',
            startsAt: now.subtract(const Duration(hours: 3)),
            status: RoundStatus.completed,
          ),
          _round(
            id: 'r5',
            name: 'Round 5',
            startsAt: now.subtract(const Duration(minutes: 25)),
            status: RoundStatus.live,
          ),
          _round(
            id: 'r6',
            name: 'Round 6',
            startsAt: now.add(const Duration(minutes: 35)),
            status: RoundStatus.upcoming,
          ),
          _round(
            id: 'r7',
            name: 'Round 7',
            startsAt: now.add(const Duration(minutes: 95)),
            status: RoundStatus.upcoming,
          ),
        ];

        final sorted = sortRoundsForDisplay(
          rounds,
          resolveDate: (round) => round.startsAt,
          isRoundFullyPlayed: (_) => true,
          now: now,
        );

        expect(_ids(sorted), ['r5', 'r4', 'r6', 'r7']);
      },
    );

    test('does not promote over a live round that has no games loaded yet', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r4',
          name: 'Round 4',
          startsAt: now.subtract(const Duration(hours: 3)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r5',
          name: 'Round 5',
          startsAt: now.subtract(const Duration(minutes: 5)),
          status: RoundStatus.live,
        ),
        _round(
          id: 'r6',
          name: 'Round 6',
          startsAt: now.add(const Duration(minutes: 35)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (round) => round.id != 'r5',
        isRoundFullyPlayed: (round) => round.id == 'r4',
        now: now,
      );

      expect(_ids(sorted), ['r5', 'r4', 'r6']);
    });

    test('promotes a next round whose pairings are out days ahead', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(days: 3)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        isRoundFullyPlayed: (_) => true,
        now: now,
      );

      expect(_ids(sorted), ['r2', 'r1']);
    });

    test('promotes a start-after-previous round that has no start time', () {
      // Khelo Chess India 94.0: round 9 was set to start after round 8, so it
      // had no start time, and it sat below round 1 once its boards were out.
      final now = DateTime(2026, 10, 23, 10);
      final rounds = [
        for (var i = 1; i <= 8; i++)
          _round(
            id: 'r$i',
            name: 'Round $i',
            startsAt: DateTime(
              2026,
              10,
              17 + (i - 1) ~/ 2,
              9 + (i.isOdd ? 0 : 5),
            ),
            status: RoundStatus.completed,
          ),
        _round(
          id: 'r9',
          name: 'Round 9',
          startsAt: null,
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        isRoundFullyPlayed: (round) => round.id != 'r9',
        now: now,
      );

      expect(_ids(sorted), [
        'r9',
        'r8',
        'r7',
        'r6',
        'r5',
        'r4',
        'r3',
        'r2',
        'r1',
      ]);
    });

    test('treats a round holding only pairings as not yet started', () {
      // The start time has passed, but no board has moved: the pairings are
      // still the next thing to watch, not an unfinished round.
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(days: 1)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.subtract(const Duration(minutes: 10)),
          status: RoundStatus.ongoing,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        isRoundFullyPlayed: (round) => round.id == 'r1',
        hasStartedActivity: (round) => round.id == 'r1',
        now: now,
      );

      expect(_ids(sorted), ['r2', 'r1', 'r3']);
    });

    test('promotes the earliest of several rounds with published boards', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(days: 2)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        isRoundFullyPlayed: (round) => round.id == 'r1',
        hasStartedActivity: (round) => round.id == 'r1',
        now: now,
      );

      expect(_ids(sorted), ['r2', 'r1', 'r3']);
    });

    test(
      'does not promote while any previously started round is unfinished',
      () {
        final now = DateTime(2026, 3, 30, 16);
        final rounds = [
          _round(
            id: 'r1',
            name: 'Round 1',
            startsAt: now.subtract(const Duration(days: 1)),
            status: RoundStatus.ongoing,
          ),
          _round(
            id: 'r2',
            name: 'Round 2',
            startsAt: now.subtract(const Duration(hours: 4)),
            status: RoundStatus.completed,
          ),
          _round(
            id: 'r3',
            name: 'Round 3',
            startsAt: now.add(const Duration(minutes: 30)),
            status: RoundStatus.upcoming,
          ),
        ];

        final sorted = sortRoundsForDisplay(
          rounds,
          resolveDate: (round) => round.startsAt,
          isRoundFullyPlayed: (round) => round.id == 'r2',
          now: now,
        );

        expect(_ids(sorted), ['r2', 'r1', 'r3']);
      },
    );

    test('keeps future rounds without boards below the started rounds', () {
      final now = DateTime(2026, 3, 31, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(days: 2)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.subtract(const Duration(days: 1)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(minutes: 150)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r4',
          name: 'Round 4',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (round) => round.roundStatus != RoundStatus.upcoming,
        now: now,
      );

      expect(_ids(sorted), ['r2', 'r1', 'r3', 'r4']);
    });

    test('ends with latest round first and all prior rounds descending', () {
      final now = DateTime(2026, 4, 12, 16);
      final rounds = [
        for (var i = 1; i <= 4; i++)
          _round(
            id: 'r$i',
            name: 'Round $i',
            startsAt: DateTime(2026, 4, 8 + i, 12),
            status: RoundStatus.completed,
          ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        now: now,
      );

      expect(_ids(sorted), ['r4', 'r3', 'r2', 'r1']);
    });

    test('orders started generic rounds by round number when dates jump', () {
      final now = DateTime(2026, 4, 24, 16);
      final rounds = [
        _round(
          id: 'r10',
          name: 'Round 10',
          startsAt: DateTime(2026, 3, 22, 9, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r11',
          name: 'Round 11',
          startsAt: DateTime(2026, 1, 10, 13, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r12',
          name: 'Round 12',
          startsAt: DateTime(2026, 1, 11, 9, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r13',
          name: 'Round 13',
          startsAt: DateTime(2026, 4, 24, 14, 15),
          status: RoundStatus.live,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        now: now,
      );

      expect(_ids(sorted), ['r13', 'r12', 'r11', 'r10']);
    });

    test('keeps a live generic round first when its start time is missing', () {
      final now = DateTime(2026, 6, 16, 15, 30);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(minutes: 30)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.subtract(const Duration(minutes: 15)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: null,
          status: RoundStatus.live,
        ),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        now: now,
      );

      expect(_ids(sorted), ['r3', 'r2', 'r1']);
    });
  });

  group('pickPreferredRoundForSelection', () {
    test('selects the earliest round before an event begins', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(hours: 6)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.add(const Duration(minutes: 30)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(hours: 3)),
          status: RoundStatus.upcoming,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        now: now,
      );

      expect(selected?.id, 'r1');
    });

    test(
      'selects the lowest upcoming round when event start times are missing',
      () {
        final rounds = [
          _round(
            id: 'r10',
            name: 'Round 10',
            startsAt: null,
            status: RoundStatus.upcoming,
          ),
          _round(
            id: 'r2',
            name: 'Round 2',
            startsAt: null,
            status: RoundStatus.upcoming,
          ),
          _round(
            id: 'r1',
            name: 'Round 1',
            startsAt: null,
            status: RoundStatus.upcoming,
          ),
        ];

        final selected = pickPreferredRoundForSelection(
          rounds,
          resolveDate: (round) => round.startsAt,
          hasGames: (_) => true,
        );

        expect(selected?.id, 'r1');
      },
    );

    test('selects the next round when the latest round is fully played', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(minutes: 119)),
          status: RoundStatus.upcoming,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: now.add(const Duration(days: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        isRoundFullyPlayed: (round) => round.id == 'r1',
        now: now,
      );

      expect(selected?.id, 'r2');
    });

    test('selects a next round without a start time once play is over', () {
      final now = DateTime(2026, 10, 23, 10);
      final rounds = [
        _round(
          id: 'r7',
          name: 'Round 7',
          startsAt: DateTime(2026, 10, 20, 9),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r8',
          name: 'Round 8',
          startsAt: DateTime(2026, 10, 20, 14),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r9',
          name: 'Round 9',
          startsAt: null,
          status: RoundStatus.upcoming,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        isRoundFullyPlayed: (round) => round.id != 'r9',
        now: now,
      );

      expect(selected?.id, 'r9');
    });

    test('returns null when hasGames filters out every round', () {
      final now = DateTime(2026, 3, 30, 16);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(hours: 4)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.add(const Duration(hours: 1)),
          status: RoundStatus.upcoming,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => false,
        now: now,
      );

      expect(selected, isNull);
    });

    test(
      'prefers the most recent live round when multiple live rounds exist',
      () {
        final now = DateTime(2026, 3, 30, 16);
        final rounds = [
          _round(
            id: 'r1',
            name: 'Round 1',
            startsAt: now.subtract(const Duration(hours: 3)),
            status: RoundStatus.live,
          ),
          _round(
            id: 'r2',
            name: 'Round 2',
            startsAt: now.subtract(const Duration(hours: 1)),
            status: RoundStatus.live,
          ),
          _round(
            id: 'r3',
            name: 'Round 3',
            startsAt: now.add(const Duration(hours: 2)),
            status: RoundStatus.upcoming,
          ),
        ];

        final selected = pickPreferredRoundForSelection(
          rounds,
          resolveDate: (round) => round.startsAt,
          hasGames: (_) => true,
          now: now,
        );

        expect(selected?.id, 'r2');
      },
    );

    test('prefers highest generic started round when round dates jump', () {
      final now = DateTime(2026, 4, 24, 16);
      final rounds = [
        _round(
          id: 'r10',
          name: 'Round 10',
          startsAt: DateTime(2026, 3, 22, 9, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r11',
          name: 'Round 11',
          startsAt: DateTime(2026, 1, 10, 13, 15),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r12',
          name: 'Round 12',
          startsAt: DateTime(2026, 1, 11, 9, 15),
          status: RoundStatus.completed,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        now: now,
      );

      expect(selected?.id, 'r12');
    });

    test('selects a live round even when its start time is missing', () {
      final now = DateTime(2026, 6, 16, 15, 30);
      final rounds = [
        _round(
          id: 'r1',
          name: 'Round 1',
          startsAt: now.subtract(const Duration(minutes: 30)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r2',
          name: 'Round 2',
          startsAt: now.subtract(const Duration(minutes: 15)),
          status: RoundStatus.completed,
        ),
        _round(
          id: 'r3',
          name: 'Round 3',
          startsAt: null,
          status: RoundStatus.live,
        ),
      ];

      final selected = pickPreferredRoundForSelection(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        now: now,
      );

      expect(selected?.id, 'r3');
    });
  });

  group('selectRoundIdAfterLiveRoundsChanged', () {
    test('switches from the current auto-selected round to the live round', () {
      final now = DateTime(2026, 6, 16, 19);
      final selected = selectRoundIdAfterLiveRoundsChanged(
        models: [
          _round(
            id: 'round-1',
            name: 'Round 1',
            startsAt: now.subtract(const Duration(minutes: 20)),
            status: RoundStatus.completed,
          ),
          _round(
            id: 'round-2',
            name: 'Round 2',
            startsAt: now,
            status: RoundStatus.live,
          ),
        ],
        currentSelectedId: 'round-1',
        stickySelection: null,
        hasGames: (_) => true,
        resolveDate: (round) => round.startsAt,
      );

      expect(selected, 'round-2');
    });

    test('does not override an explicit user-selected round', () {
      final now = DateTime(2026, 6, 16, 19);
      final selected = selectRoundIdAfterLiveRoundsChanged(
        models: [
          _round(
            id: 'round-1',
            name: 'Round 1',
            startsAt: now.subtract(const Duration(minutes: 20)),
            status: RoundStatus.completed,
          ),
          _round(
            id: 'round-2',
            name: 'Round 2',
            startsAt: now,
            status: RoundStatus.live,
          ),
        ],
        currentSelectedId: 'round-1',
        stickySelection: (id: 'round-1', userSelected: true),
        hasGames: (_) => true,
        resolveDate: (round) => round.startsAt,
      );

      expect(selected, 'round-1');
    });

    test('keeps the current round until the live round has games', () {
      final now = DateTime(2026, 6, 16, 19);
      final selected = selectRoundIdAfterLiveRoundsChanged(
        models: [
          _round(
            id: 'round-1',
            name: 'Round 1',
            startsAt: now.subtract(const Duration(minutes: 20)),
            status: RoundStatus.completed,
          ),
          _round(
            id: 'round-2',
            name: 'Round 2',
            startsAt: now,
            status: RoundStatus.live,
          ),
        ],
        currentSelectedId: 'round-1',
        stickySelection: null,
        hasGames: (roundId) => roundId == 'round-1',
        resolveDate: (round) => round.startsAt,
      );

      expect(selected, 'round-1');
    });
  });

  group('groupSingleTourKnockoutSourceRounds', () {
    test('uses the sole resolved descriptor instead of a generic fallback', () {
      final sourceRounds = [
        _sourceRound('r3-1', 'Round 3.1', 'round-31', day: 1),
        _sourceRound('r3-2', 'Round 3.2', 'round-32', day: 2),
      ];
      final groups = groupSingleTourKnockoutSourceRounds(
        sourceRounds: sourceRounds,
        roundModels: [
          _round(
            id: 'r3-1',
            name: 'Round 3.1',
            startsAt: DateTime.utc(2026, 1, 1),
            status: RoundStatus.completed,
          ),
          _round(
            id: 'r3-2',
            name: 'Round 3.2',
            startsAt: DateTime.utc(2026, 1, 2),
            status: RoundStatus.upcoming,
          ),
        ],
        gameRoundIds: const ['r3-1'],
        tourName: 'Turkish Cup',
      );

      expect(groups, hasLength(1));
      expect(groups.single.stage.label, 'Round 3');
      expect(groups.single.sourceRounds.map((round) => round.id), [
        'r3-1',
        'r3-2',
      ]);
      expect(groups.single.gameRoundIds, {'r3-1'});
    });

    test('includes a published next stage with no games', () {
      final sourceRounds = [
        _sourceRound('r3-1', 'Round 3.1', 'round-31', day: 1),
        _sourceRound('r4-1', 'Round 4.1', 'round-41', day: 3),
      ];
      final groups = groupSingleTourKnockoutSourceRounds(
        sourceRounds: sourceRounds,
        roundModels: [
          _round(
            id: 'r3-1',
            name: 'Round 3.1',
            startsAt: DateTime.utc(2026, 1, 1),
            status: RoundStatus.completed,
          ),
          _round(
            id: 'r4-1',
            name: 'Round 4.1',
            startsAt: DateTime.utc(2026, 1, 3),
            status: RoundStatus.upcoming,
          ),
        ],
        gameRoundIds: const ['r3-1'],
        tourName: 'Turkish Cup',
      );

      expect(groups.map((group) => group.stage.label), ['Round 3', 'Round 4']);
      expect(groups.first.hasGames, isTrue);
      expect(groups.last.hasGames, isFalse);
      expect(groups.last.sourceRounds.single.id, 'r4-1');
    });

    test('places an unresolved leg by time, never in Other pairings', () {
      final oneStageRounds = [
        _sourceRound('r3-1', 'Round 3.1', 'round-31', day: 1),
        _sourceRound('arm', 'Armageddon', 'armageddon', day: 2),
      ];
      final oneStageGroups = groupSingleTourKnockoutSourceRounds(
        sourceRounds: oneStageRounds,
        roundModels: [
          _round(
            id: 'r3-1',
            name: 'Round 3.1',
            startsAt: DateTime.utc(2026, 1, 1),
            status: RoundStatus.completed,
          ),
          _round(
            id: 'arm',
            name: 'Armageddon',
            startsAt: DateTime.utc(2026, 1, 2),
            status: RoundStatus.upcoming,
          ),
        ],
        gameRoundIds: const ['r3-1', 'arm'],
        tourName: 'Turkish Cup',
      );

      expect(oneStageGroups.single.sourceRounds.map((round) => round.id), [
        'r3-1',
        'arm',
      ]);

      final multipleStageGroups = groupSingleTourKnockoutSourceRounds(
        sourceRounds: [
          ...oneStageRounds,
          _sourceRound('r4-1', 'Round 4.1', 'round-41', day: 3),
        ],
        roundModels: [
          ...oneStageGroups.single.roundModels,
          _round(
            id: 'r4-1',
            name: 'Round 4.1',
            startsAt: DateTime.utc(2026, 1, 3),
            status: RoundStatus.upcoming,
          ),
        ],
        gameRoundIds: const ['r3-1', 'arm'],
        tourName: 'Turkish Cup',
      );

      // Never an "Other pairings" row (knockout round-name contract §4.3):
      // the armageddon (day 2) joins the stage whose time it falls in,
      // Round 3 (day 1), not Round 4 (day 3).
      expect(multipleStageGroups, hasLength(2));
      final round3 = multipleStageGroups.singleWhere(
        (group) => group.stage.key == 'round-3',
      );
      expect(round3.sourceRounds.map((round) => round.id), ['r3-1', 'arm']);
      expect(round3.hasGames, isTrue);
    });
  });

  group('shouldIncludeNamedKnockoutStageTour', () {
    test(
      'includes a format-less named sibling while its detection is pending',
      () {
        expect(
          shouldIncludeNamedKnockoutStageTour(
            _sourceTour('semi', 'Open Cup | Semifinals'),
            detectedTeamEvent: false,
          ),
          isTrue,
        );
      },
    );

    test('excludes explicit team and regular-format stages', () {
      expect(
        shouldIncludeNamedKnockoutStageTour(
          _sourceTour(
            'team-qf',
            'Team Cup | Quarterfinals',
            format: '16-team Knockout',
          ),
          detectedTeamEvent: true,
        ),
        isFalse,
      );
      expect(
        shouldIncludeNamedKnockoutStageTour(
          _sourceTour(
            'league-final',
            'National League | Finals',
            format: 'Round Robin League',
          ),
          detectedTeamEvent: false,
        ),
        isFalse,
      );
    });
  });

  group('unknown game round publication race', () {
    test('first game publication is unknown before any round row exists', () {
      expect(
        unknownGameRoundIds(
          gameRoundIds: const ['round-31'],
          displayRounds: const <GamesAppBarModel>[],
        ),
        {'round-31'},
      );
    });

    test('retries stale-success loads until the source round is published', () {
      final staleRounds = [
        _round(
          id: 'knockout-stage-tour-round-3',
          name: 'Round 3',
          startsAt: null,
          status: RoundStatus.live,
        ).copyWith(sourceRoundIds: const ['round-31']),
      ];
      expect(
        unknownGameRoundIds(
          gameRoundIds: const ['round-31', 'round-32'],
          displayRounds: staleRounds,
        ),
        {'round-32'},
      );

      final publishedRounds = [
        staleRounds.single.copyWith(
          sourceRoundIds: const ['round-31', 'round-32'],
        ),
      ];
      expect(
        unknownGameRoundIds(
          gameRoundIds: const ['round-32'],
          displayRounds: publishedRounds,
        ),
        isEmpty,
      );
    });

    test('retry delay is exponentially backed off and bounded', () {
      expect(unknownGameRoundRetryDelay(0), const Duration(milliseconds: 250));
      expect(unknownGameRoundRetryDelay(3), const Duration(seconds: 2));
      expect(unknownGameRoundRetryDelay(99), const Duration(seconds: 4));
    });
  });
}

Round _sourceRound(String id, String name, String slug, {required int day}) =>
    Round(
      id: id,
      slug: slug,
      tourId: 'tour',
      tourSlug: 'tour',
      name: name,
      createdAt: DateTime.utc(2026, 1, day),
      startsAt: DateTime.utc(2026, 1, day),
      url: 'https://lichess.org/broadcast/tour/$slug/$id',
    );

Tour _sourceTour(String id, String name, {String? format}) => Tour(
  id: id,
  name: name,
  slug: id,
  info: TourInfo(format: format),
  createdAt: DateTime.utc(2026, 1, 1),
  url: 'https://lichess.org/broadcast/$id',
  tier: 1,
  dates: [DateTime.utc(2026, 1, 1)],
  players: const [],
  groupBroadcastId: 'broadcast',
);
