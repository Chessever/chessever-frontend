import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/standings/providers/scorecard_combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_round_sections.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fixed clock so "started" never depends on the wall clock.
final _now = DateTime.utc(2026, 11, 11, 18);

TourModel _tour(
  String name, {
  int? avgElo,
  String? id,
  String? slug,
  bool isMirror = false,
}) {
  return TourModel(
    tour: Tour(
      id: id ?? name,
      name: name,
      slug: slug ?? name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
      info: const TourInfo(),
      createdAt: DateTime.utc(2026, 1, 1),
      url: 'https://example.test/$name',
      tier: 0,
      dates: [DateTime.utc(2026, 11, 11)],
      players: const <TournamentPlayer>[],
      avgElo: avgElo,
      isMirror: isMirror,
    ),
    roundStatus: RoundStatus.ongoing,
  );
}

CombinedCategory _category(
  String label, {
  int? avgElo,
  required int order,
  DateTime? startsAt,
}) => CombinedCategory(
  tourId: label,
  label: label,
  avgElo: avgElo,
  order: order,
  startsAt: startsAt,
);

Round _round(String id, String tourId, String name, DateTime? startsAt) =>
    Round(
      id: id,
      slug: name.toLowerCase().replaceAll(' ', '-'),
      tourId: tourId,
      tourSlug: tourId.toLowerCase(),
      name: name,
      createdAt: DateTime.utc(2026, 11, 1),
      startsAt: startsAt,
      url: 'https://example.test/$id',
    );

PlayerCard _player(String name, {String fed = 'USA'}) => PlayerCard(
  name: name,
  federation: fed,
  title: 'GM',
  rating: 2700,
  countryCode: fed,
  team: null,
);

GamesTourModel _game(
  String id, {
  required String tourId,
  required String roundId,
  int? board,
  GameStatus status = GameStatus.draw,
  String? lastMove = 'e2e4',
  String? white,
  String? black,
  DateTime? lastMoveTime,
}) => GamesTourModel(
  gameId: id,
  // Every board has its own two players unless a test says otherwise, so a
  // board is never mistaken for a copy of another.
  whitePlayer: _player(white ?? 'White $id'),
  blackPlayer: _player(black ?? 'Black $id', fed: 'NOR'),
  whiteTimeDisplay: '10:00',
  blackTimeDisplay: '10:00',
  whiteClockCentiseconds: 60000,
  blackClockCentiseconds: 60000,
  whiteClockSeconds: 600,
  blackClockSeconds: 600,
  gameStatus: status,
  roundId: roundId,
  roundSlug: 'round-1',
  tourId: tourId,
  lastMove: lastMove,
  boardNr: board,
  lastMoveTime: lastMoveTime,
);

List<String> _order(List<CombinedRoundSection> sections) => [
  for (final section in sections)
    '${section.category.label} ${section.round.name}',
];

class _MemoryStore implements TourSelectionStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> remove(String key) async => values.remove(key);

  @override
  Future<void> setString(String key, String value) async => values[key] = value;
}

void main() {
  group('isCombinedSectionLabel', () {
    test('recognises an organizer Combined section by name or slug', () {
      expect(
        isCombinedSectionLabel(
          name: 'Total Chess World Championship Tour | Group Stage Combined',
        ),
        isTrue,
      );
      expect(
        isCombinedSectionLabel(name: 'Group Stage', slug: 'group-combined'),
        isTrue,
      );
    });

    test('does not fire on a word that merely contains it', () {
      expect(isCombinedSectionLabel(name: 'Recombined Open'), isFalse);
      expect(isCombinedSectionLabel(name: 'Group A', slug: 'group-a'), isFalse);
      expect(isCombinedSectionLabel(), isFalse);
    });
  });

  group('visibleEventCategories', () {
    test('hides the organizer Combined section beside real categories', () {
      final visible = visibleEventCategories([
        _tour('Group Stage | A'),
        _tour('Group Stage | Combined'),
        _tour('Group Stage | B'),
        _tour('All boards', isMirror: true),
      ]);
      expect(
        [for (final model in visible) model.tour.name],
        ['Group Stage | A', 'Group Stage | B'],
      );
    });

    test('a feed with only a Combined section keeps it', () {
      final only = [_tour('Open Combined')];
      expect(visibleEventCategories(only), only);
    });
  });

  group('CombinedCategories.fromTours', () {
    test('a category sent twice is merged once', () {
      final categories = CombinedCategories.fromTours([
        _tour('Open', avgElo: 2500),
        _tour('Women', avgElo: 2300),
        _tour('Open', avgElo: 2500),
      ]);
      expect(categories.tourIds, ['Open', 'Women']);
    });

    test('labels keep the title under the event name, like the web', () {
      const event = 'Total Chess World Championship Tour Pilot 2026';
      expect(
        combinedGroupLabels([
          '$event | Group Stage | A',
          '$event | Group Stage | B',
          '$event | Blitz Tiebreak',
        ], groupName: event),
        ['Group Stage | A', 'Group Stage | B', 'Blitz Tiebreak'],
      );
      // A leading part every category shares is dropped.
      expect(
        combinedGroupLabels([
          '$event | Group Stage | A',
          '$event | Group Stage | B',
        ], groupName: event),
        ['A', 'B'],
      );
    });

    test('merges the real groups and skips the organizer Combined section', () {
      final categories = CombinedCategories.fromTours([
        _tour('Total Chess | Group Stage A', avgElo: 2700),
        _tour('Total Chess | Group Stage B', avgElo: 2710),
        _tour('Total Chess | Group Stage Combined', avgElo: 2705),
      ], groupName: 'Total Chess');

      expect(categories.canCombine, isTrue);
      expect(
        [for (final item in categories.items) item.label],
        ['Group Stage A', 'Group Stage B'],
      );
      expect(categories.tourIds, hasLength(2));
    });

    test(
      'skips a section the database flags as a mirror, whatever its name',
      () {
        final categories = CombinedCategories.fromTours([
          _tour('Open', avgElo: 2500),
          _tour('Women', avgElo: 2300),
          _tour('All boards', avgElo: 2400, isMirror: true),
        ]);
        expect(categories.tourIds, ['Open', 'Women']);
      },
    );

    test('reads the mirror flag from the tours row', () {
      Map<String, dynamic> row({Object? isMirror}) => {
        'id': 't',
        'name': 'Event | All boards',
        'slug': 'event-all-boards',
        'is_mirror': ?isMirror,
      };
      expect(Tour.fromJson(row(isMirror: true)).isMirror, isTrue);
      expect(Tour.fromJson(row(isMirror: false)).isMirror, isFalse);
      // A cached row from before the column existed.
      expect(Tour.fromJson(row()).isMirror, isFalse);
    });

    test('one real category beside its mirror has nothing to combine', () {
      final categories = CombinedCategories.fromTours([
        _tour('Event | Open'),
        _tour('Event | Combined'),
      ]);
      expect(categories.canCombine, isFalse);
    });

    test('a tour only named "combined" with no real section stays', () {
      final categories = CombinedCategories.fromTours([
        _tour('Combined Open'),
        _tour('Combined Women'),
      ]);
      expect(categories.canCombine, isTrue);
      expect(categories.items, hasLength(2));
    });

    test('is value-equal, so an unchanged refresh rebuilds nothing', () {
      CombinedCategories build() => CombinedCategories.fromTours([
        _tour('Event | Group A', avgElo: 2600),
        _tour('Event | Group B', avgElo: 2500),
      ]);
      expect(build(), build());
      expect(build().hashCode, build().hashCode);
    });
  });

  group('CombinedCategoryPrefsNotifier', () {
    test('choosing Combined is remembered across sessions, and so is '
        'leaving it', () async {
      final store = _MemoryStore();
      final first = CombinedCategoryPrefsNotifier(store);
      await first.setSelected('event', true);
      expect(first.state.isSelected('event'), isTrue);

      final second = CombinedCategoryPrefsNotifier(store);
      expect(second.state.isSelected('event'), isFalse);
      await second.ensureLoaded('event');
      expect(second.state.isSelected('event'), isTrue);
      // The choice is per event.
      await second.ensureLoaded('other');
      expect(second.state.isSelected('other'), isFalse);

      await second.setSelected('event', false);
      final third = CombinedCategoryPrefsNotifier(store);
      await third.ensureLoaded('event');
      expect(third.state.isSelected('event'), isFalse);
    });

    test('a pick made while storage is still loading wins', () async {
      final store = _MemoryStore();
      store.values[CombinedCategoryPrefsNotifier.selectedKey('event')] = '1';
      final notifier = CombinedCategoryPrefsNotifier(store);

      final loading = notifier.ensureLoaded('event');
      await notifier.setSelected('event', false);
      await loading;

      expect(notifier.state.isSelected('event'), isFalse);
    });
  });

  group('buildCombinedRoundSections', () {
    final categories = [
      _category('Group A', avgElo: 2650, order: 0),
      _category('Group B', avgElo: 2700, order: 1),
      _category('Group C', avgElo: 2600, order: 2),
    ];
    final r1 = DateTime.utc(2026, 11, 11, 14);
    final r2 = DateTime.utc(2026, 11, 11, 16);
    final r3 = DateTime.utc(2026, 11, 11, 20);

    Map<String, List<Round>> rounds() => {
      for (final category in categories)
        category.tourId: [
          _round('${category.tourId}-r1', category.tourId, 'Round 1', r1),
          _round('${category.tourId}-r2', category.tourId, 'Round 2', r2),
          _round('${category.tourId}-r3', category.tourId, 'Round 3', r3),
        ],
    };

    test('latest round first; inside a round the strongest category', () {
      final sections = buildCombinedRoundSections(
        categories: categories,
        gamesByTourId: {
          for (final category in categories)
            category.tourId: [
              _game(
                '${category.tourId}-1',
                tourId: category.tourId,
                roundId: '${category.tourId}-r1',
              ),
              _game(
                '${category.tourId}-2',
                tourId: category.tourId,
                roundId: '${category.tourId}-r2',
                status: GameStatus.ongoing,
              ),
            ],
        },
        roundsByTourId: rounds(),
        liveRoundIds: const <String>[],
        now: _now,
      );

      expect(_order(sections), [
        'Group B Round 2',
        'Group A Round 2',
        'Group C Round 2',
        'Group B Round 1',
        'Group A Round 1',
        'Group C Round 1',
      ]);
    });

    test('of two blocks in play, the one that started latest leads, '
        'whatever its rating', () {
      final staggered = rounds();
      staggered['Group C'] = [
        _round(
          'Group C-r1',
          'Group C',
          'Round 1',
          r2.add(const Duration(minutes: 30)),
        ),
      ];
      final sections = buildCombinedRoundSections(
        categories: categories,
        gamesByTourId: {
          'Group A': [
            _game(
              'a',
              tourId: 'Group A',
              roundId: 'Group A-r2',
              status: GameStatus.ongoing,
            ),
          ],
          'Group B': [
            _game(
              'b',
              tourId: 'Group B',
              roundId: 'Group B-r2',
              status: GameStatus.ongoing,
            ),
          ],
          'Group C': [
            _game(
              'c',
              tourId: 'Group C',
              roundId: 'Group C-r1',
              status: GameStatus.ongoing,
            ),
          ],
        },
        roundsByTourId: staggered,
        // Live, so the rounds are in play whatever the real clock says.
        liveRoundIds: const ['Group A-r2', 'Group B-r2', 'Group C-r1'],
        now: _now,
      );

      // Group C shares no round with A and B, so it is a block of its own.
      // Both blocks are being played; rating only ranks categories inside
      // one round.
      expect(_order(sections), [
        'Group C Round 1',
        'Group B Round 2',
        'Group A Round 2',
      ]);
    });

    test('equal ratings: the category that starts later, then picker '
        'order; unrated last', () {
      final tied = [
        _category('Unrated', order: 0, startsAt: r3),
        _category('Early', avgElo: 2700, order: 1, startsAt: r1),
        _category('Late', avgElo: 2700, order: 2, startsAt: r2),
        _category('Late too', avgElo: 2700, order: 3, startsAt: r2),
        _category('Top', avgElo: 2750, order: 4, startsAt: r1),
      ];
      final sections = buildCombinedRoundSections(
        categories: tied,
        gamesByTourId: {
          for (final category in tied)
            category.tourId: [
              _game(
                category.tourId,
                tourId: category.tourId,
                roundId: '${category.tourId}-r1',
              ),
            ],
        },
        roundsByTourId: {
          for (final category in tied)
            category.tourId: [
              _round('${category.tourId}-r1', category.tourId, 'Round 1', r1),
            ],
        },
        liveRoundIds: const <String>[],
        now: _now,
      );

      expect(
        [for (final section in sections) section.category.label],
        ['Top', 'Late', 'Late too', 'Early', 'Unrated'],
      );
    });

    test('published pairings read under their round number', () {
      final sections = buildCombinedRoundSections(
        categories: categories.take(2).toList(),
        gamesByTourId: {
          'Group A': [
            _game(
              'a2',
              tourId: 'Group A',
              roundId: 'Group A-r2',
              status: GameStatus.ongoing,
            ),
            _game(
              'a3',
              tourId: 'Group A',
              roundId: 'Group A-r3',
              status: GameStatus.ongoing,
              lastMove: null,
            ),
          ],
          'Group B': [
            _game('b2', tourId: 'Group B', roundId: 'Group B-r2'),
            _game(
              'b3',
              tourId: 'Group B',
              roundId: 'Group B-r3',
              status: GameStatus.ongoing,
              lastMove: null,
            ),
          ],
        },
        roundsByTourId: rounds(),
        liveRoundIds: const <String>[],
        now: _now,
      );

      expect(_order(sections), [
        'Group B Round 3',
        'Group A Round 3',
        'Group B Round 2',
        'Group A Round 2',
      ]);
    });

    test('between rounds the next round leads, every category in it', () {
      final sections = buildCombinedRoundSections(
        categories: categories.take(2).toList(),
        gamesByTourId: {
          for (final tourId in ['Group A', 'Group B'])
            tourId: [
              _game('$tourId-1', tourId: tourId, roundId: '$tourId-r1'),
              _game('$tourId-2', tourId: tourId, roundId: '$tourId-r2'),
              _game(
                '$tourId-3',
                tourId: tourId,
                roundId: '$tourId-r3',
                status: GameStatus.ongoing,
                lastMove: null,
              ),
            ],
        },
        roundsByTourId: rounds(),
        liveRoundIds: const <String>[],
        now: _now,
      );

      expect(_order(sections), [
        'Group B Round 3',
        'Group A Round 3',
        'Group B Round 2',
        'Group A Round 2',
        'Group B Round 1',
        'Group A Round 1',
      ]);
    });

    test('inside a round: pinned boards, then board order', () {
      final sections = buildCombinedRoundSections(
        categories: categories.take(1).toList(),
        gamesByTourId: {
          'Group A': [
            _game('three', tourId: 'Group A', roundId: 'Group A-r1', board: 3),
            _game('none', tourId: 'Group A', roundId: 'Group A-r1'),
            _game('one', tourId: 'Group A', roundId: 'Group A-r1', board: 1),
            _game('two', tourId: 'Group A', roundId: 'Group A-r1', board: 2),
          ],
        },
        roundsByTourId: rounds(),
        liveRoundIds: const <String>[],
        pinnedGameIds: const {'two'},
        now: _now,
      );

      expect(
        [for (final game in sections.single.games) game.gameId],
        ['two', 'one', 'three', 'none'],
      );
    });

    test('an unscheduled round sorts by when its row was created', () {
      // Contract: a section's time is its schedule, else its row's creation,
      // else its boards' activity (desktop 23.6.15).
      final unscheduled = Round(
        id: 'Group A-tb',
        slug: 'tiebreaks',
        tourId: 'Group A',
        tourSlug: 'group a',
        name: 'Tiebreaks',
        createdAt: DateTime.utc(2026, 11, 11, 17),
        startsAt: null,
        url: 'https://example.test/Group A-tb',
      );
      final sections = buildCombinedRoundSections(
        categories: categories.take(1).toList(),
        gamesByTourId: {
          'Group A': [
            _game('r1', tourId: 'Group A', roundId: 'Group A-r1'),
            _game('r2', tourId: 'Group A', roundId: 'Group A-r2'),
            _game('tb', tourId: 'Group A', roundId: 'Group A-tb'),
          ],
        },
        roundsByTourId: {
          'Group A': [...rounds()['Group A']!.take(2), unscheduled],
        },
        liveRoundIds: const <String>[],
        now: _now,
      );

      final tiebreaks = sections.singleWhere(
        (section) => section.round.id == 'Group A-tb',
      );
      expect(tiebreaks.startsAt, DateTime.utc(2026, 11, 11, 17));
      expect(_order(sections), [
        'Group A Tiebreaks',
        'Group A Round 2',
        'Group A Round 1',
      ]);
    });

    test('a round the schedule has not returned yet still lists', () {
      final sections = buildCombinedRoundSections(
        categories: categories.take(1).toList(),
        gamesByTourId: {
          'Group A': [
            _game(
              'new',
              tourId: 'Group A',
              roundId: 'Group A-r9',
              status: GameStatus.ongoing,
              lastMoveTime: DateTime.utc(2026, 11, 11, 17, 30),
            ),
            _game('old', tourId: 'Group A', roundId: 'Group A-r1'),
          ],
        },
        roundsByTourId: rounds(),
        liveRoundIds: const <String>[],
        now: _now,
      );

      // Named from its slug and placed by its boards' latest activity.
      expect(_order(sections), ['Group A Round 1', 'Group A Round 1']);
      expect(sections.first.round.id, 'Group A-r9');
      expect(sections.first.games.single.gameId, 'new');
    });

    test('rounds follow the single-category order: a later tiebreak leads', () {
      final withTiebreak = rounds();
      withTiebreak['Group A'] = [
        ...withTiebreak['Group A']!.take(2),
        _round('Group A-tb', 'Group A', 'Tiebreaks', r3),
      ];
      final sections = buildCombinedRoundSections(
        categories: categories.take(2).toList(),
        gamesByTourId: {
          'Group A': [
            _game('a2', tourId: 'Group A', roundId: 'Group A-r2'),
            _game('atb', tourId: 'Group A', roundId: 'Group A-tb'),
          ],
          'Group B': [_game('b2', tourId: 'Group B', roundId: 'Group B-r2')],
        },
        roundsByTourId: withTiebreak,
        liveRoundIds: const <String>[],
        now: _now,
      );

      expect(_order(sections), [
        'Group A Tiebreaks',
        'Group B Round 2',
        'Group A Round 2',
      ]);
    });

    test('same round name on another day is a round of its own', () {
      final day0 = DateTime.utc(2026, 11, 10, 18);
      final withSideEvent = <String, List<Round>>{
        'Group A': [_round('Group A-r1', 'Group A', 'Round 1', r1)],
        'Group B': [_round('Group B-r1', 'Group B', 'Round 1', r1)],
        'Blitz': [_round('Blitz-r1', 'Blitz', 'Round 1', day0)],
      };
      final sections = buildCombinedRoundSections(
        categories: [
          ...categories.take(2),
          _category('Blitz', avgElo: 2800, order: 3),
        ],
        gamesByTourId: {
          for (final tourId in ['Group A', 'Group B', 'Blitz'])
            tourId: [_game(tourId, tourId: tourId, roundId: '$tourId-r1')],
        },
        roundsByTourId: withSideEvent,
        liveRoundIds: const <String>[],
        now: _now,
      );

      expect(_order(sections), [
        'Group B Round 1',
        'Group A Round 1',
        'Blitz Round 1',
      ]);
    });

    group('blocks', () {
      // Far from today in both directions: a round's status reads the real
      // clock, so these stay finished and upcoming whenever the test runs.
      final played = DateTime.utc(2020, 1, 2, 14);
      final dayBefore = DateTime.utc(2020, 1, 1, 17);
      final dayAfter = DateTime.utc(2020, 1, 3, 17);
      final next = DateTime.utc(2100, 1, 1, 14);
      final later = DateTime.utc(2100, 1, 2, 14);
      final muchLater = DateTime.utc(2100, 3, 1, 14);
      final today = DateTime.utc(2026, 11, 13, 12);

      GamesTourModel done(String tourId, String round) =>
          _game('$tourId-$round', tourId: tourId, roundId: '$tourId-$round');
      GamesTourModel pairing(String tourId, String round) => _game(
        '$tourId-$round',
        tourId: tourId,
        roundId: '$tourId-$round',
        status: GameStatus.ongoing,
        lastMove: null,
      );

      test('a finished side event never splits the block in play', () {
        final groups = ['Group A', 'Group B'];
        final sections = buildCombinedRoundSections(
          categories: [
            _category('Group A', avgElo: 2650, order: 0),
            _category('Group B', avgElo: 2700, order: 1),
            // Strongest and unstarted last: neither moves a block.
            _category('Blitz Tiebreak', avgElo: 2800, order: 2),
            _category('Final', avgElo: 2750, order: 3),
          ],
          gamesByTourId: {
            for (final tourId in groups)
              tourId: [
                done(tourId, 'r1'),
                pairing(tourId, 'r2'),
                pairing(tourId, 'r3'),
              ],
            'Blitz Tiebreak': [done('Blitz Tiebreak', 'r1')],
            'Final': [pairing('Final', 'r1')],
          },
          roundsByTourId: {
            for (final tourId in groups)
              tourId: [
                _round('$tourId-r1', tourId, 'Round 1', played),
                _round('$tourId-r2', tourId, 'Round 2', next),
                _round('$tourId-r3', tourId, 'Round 3', later),
              ],
            'Blitz Tiebreak': [
              _round(
                'Blitz Tiebreak-r1',
                'Blitz Tiebreak',
                'Round 1',
                dayBefore,
              ),
            ],
            'Final': [_round('Final-r1', 'Final', 'Round 1', muchLater)],
          },
          liveRoundIds: const <String>[],
          now: today,
        );

        expect(_order(sections), [
          // The groups, exactly as one of them alone: next round on top,
          // played rounds, the other future rounds.
          'Group B Round 2',
          'Group A Round 2',
          'Group B Round 1',
          'Group A Round 1',
          'Group B Round 3',
          'Group A Round 3',
          // Then the finished event, whole.
          'Blitz Tiebreak Round 1',
          // A block not started yet waits at the bottom.
          'Final Round 1',
        ]);
      });

      test('with nothing in play the next block to start leads; finished '
          'blocks follow, latest first', () {
        final sections = buildCombinedRoundSections(
          categories: [
            _category('Group A', avgElo: 2650, order: 0),
            _category('Blitz Tiebreak', avgElo: 2800, order: 1),
            _category('Final', avgElo: 2600, order: 2),
            _category('Bronze', avgElo: 2500, order: 3),
          ],
          gamesByTourId: {
            'Group A': [done('Group A', 'r1')],
            'Blitz Tiebreak': [done('Blitz Tiebreak', 'r1')],
            'Final': [pairing('Final', 'r1')],
            'Bronze': [pairing('Bronze', 'r1')],
          },
          roundsByTourId: {
            'Group A': [_round('Group A-r1', 'Group A', 'Round 1', played)],
            'Blitz Tiebreak': [
              _round(
                'Blitz Tiebreak-r1',
                'Blitz Tiebreak',
                'Round 1',
                dayBefore,
              ),
            ],
            'Final': [_round('Final-r1', 'Final', 'Round 1', next)],
            'Bronze': [_round('Bronze-r1', 'Bronze', 'Round 1', muchLater)],
          },
          liveRoundIds: const <String>[],
          now: today,
        );

        expect(_order(sections), [
          'Final Round 1',
          'Group A Round 1',
          'Blitz Tiebreak Round 1',
          'Bronze Round 1',
        ]);
      });

      test('a block with a round still on the schedule is in play, even '
          'before its pairings are out', () {
        final sections = buildCombinedRoundSections(
          categories: [
            _category('Group A', avgElo: 2650, order: 0),
            _category('Side Blitz', avgElo: 2600, order: 1),
          ],
          gamesByTourId: {
            'Group A': [done('Group A', 'r1')],
            'Side Blitz': [done('Side Blitz', 'r1')],
          },
          roundsByTourId: {
            'Group A': [
              _round('Group A-r1', 'Group A', 'Round 1', played),
              // No boards yet.
              _round('Group A-r2', 'Group A', 'Round 2', next),
            ],
            'Side Blitz': [
              _round('Side Blitz-r1', 'Side Blitz', 'Round 1', dayAfter),
            ],
          },
          liveRoundIds: const <String>[],
          now: today,
        );

        // The side event started later, but it is over.
        expect(_order(sections), ['Group A Round 1', 'Side Blitz Round 1']);
      });
    });

    test('a category with no games contributes nothing', () {
      final sections = buildCombinedRoundSections(
        categories: categories,
        gamesByTourId: {
          'Group A': [_game('a', tourId: 'Group A', roundId: 'Group A-r1')],
          'Group B': const <GamesTourModel>[],
        },
        roundsByTourId: rounds(),
        liveRoundIds: const <String>[],
        now: _now,
      );
      expect(_order(sections), ['Group A Round 1']);
    });
  });

  group('no board is listed twice', () {
    final r1 = DateTime.utc(2026, 11, 11, 14);
    final r2 = DateTime.utc(2026, 11, 11, 16);

    // Two real groups of two boards a round, and a section that repeats all
    // of them under its own tour, round and game ids. Nothing flags it and
    // its name does not say "combined".
    List<GamesTourModel> group(String tourId, String prefix) => [
      for (final round in ['r1', 'r2'])
        for (final board in [1, 2])
          _game(
            '$tourId-$round-$board',
            tourId: tourId,
            roundId: '$tourId-$round',
            board: board,
            white: '$prefix White $round $board',
            black: '$prefix Black $round $board',
          ),
    ];
    List<GamesTourModel> copyOf(List<GamesTourModel> games, String tourId) => [
      for (final game in games)
        _game(
          '$tourId-${game.gameId}',
          tourId: tourId,
          roundId: '$tourId-${game.roundId.split('-').last}',
          white: game.whitePlayer.name,
          black: game.blackPlayer.name,
        ),
    ];
    Map<String, List<Round>> schedule(
      List<String> tourIds, {
      Duration mirrorLag = Duration.zero,
    }) => {
      for (final tourId in tourIds)
        tourId: [
          _round(
            '$tourId-r1',
            tourId,
            'Round 1',
            tourId == 'All' ? r1.add(mirrorLag) : r1,
          ),
          _round(
            '$tourId-r2',
            tourId,
            'Round 2',
            tourId == 'All' ? r2.add(mirrorLag) : r2,
          ),
        ],
    };

    final a = group('A', 'a');
    final b = group('B', 'b');
    final all = [...copyOf(a, 'All'), ...copyOf(b, 'All')];

    test('an unflagged section repeating the others is left out', () {
      // The mirror is rated like the strongest group, so it would lead.
      final sections = buildCombinedRoundSections(
        categories: [
          _category('All', avgElo: 2750, order: 0),
          _category('A', avgElo: 2700, order: 1),
          _category('B', avgElo: 2750, order: 2),
        ],
        gamesByTourId: {'All': all, 'A': a, 'B': b},
        // The copy's feed starts each round a few seconds late.
        roundsByTourId: schedule([
          'All',
          'A',
          'B',
        ], mirrorLag: const Duration(seconds: 40)),
        liveRoundIds: const <String>[],
        now: _now,
      );

      expect(
        {for (final section in sections) section.category.label},
        {'A', 'B'},
      );
      final pairings = [
        for (final section in sections)
          for (final game in section.games)
            '${game.whitePlayer.name} v ${game.blackPlayer.name}',
      ];
      expect(pairings, hasLength(8));
      expect(pairings.toSet(), hasLength(8));
    });

    test('Combined scorecard puts the latest played stage first', () {
      final card = assembleCombinedScorecardGames(
        categories: CombinedCategories([
          _category('A', avgElo: 2700, order: 0),
          _category('B', avgElo: 2750, order: 1),
        ]),
        gamesByTour: {
          'A': [
            a.first,
            _game(
              'pending',
              tourId: 'A',
              roundId: a.last.roundId,
              status: GameStatus.ongoing,
              lastMove: null,
            ),
          ],
          'B': [b.first.copyWith(gameStatus: GameStatus.draw)],
        },
        roundsByTour: {
          'A': [
            _round(a.first.roundId, 'A', 'Semifinal', r1),
            _round(
              a.last.roundId,
              'A',
              'Unplayed pairing',
              r1.add(const Duration(days: 2)),
            ),
          ],
          'B': [_round(b.first.roundId, 'B', 'Final', r2)],
        },
        complete: true,
        loading: false,
      );
      expect(card.stageLabels.keys, ['B', 'A']);
      expect(card.games.first.gameId, b.first.gameId);
    });

    test(
      'Home scorecard does not show semifinals while finals are loading',
      () {
        final partial = assembleCombinedScorecardGames(
          categories: CombinedCategories([
            _category('A', avgElo: 2700, order: 0),
            _category('B', avgElo: 2750, order: 1),
          ]),
          gamesByTour: {'A': a},
          roundsByTour: schedule(['A', 'B']),
          complete: false,
          loading: true,
        );
        expect(partial.loading, isTrue);
        expect(partial.games, isNotEmpty);
        expect(partial.gamesForDisplay(fromHome: true), isEmpty);
        expect(partial.gamesForDisplay(fromHome: false), partial.games);
      },
    );

    test('Combined scorecard includes both stages and omits the mirror', () {
      final card = assembleCombinedScorecardGames(
        categories: const CombinedCategories([
          CombinedCategory(
            tourId: 'A',
            label: 'Group stage',
            avgElo: 2700,
            order: 0,
          ),
          CombinedCategory(
            tourId: 'B',
            label: 'Semifinals',
            avgElo: 2750,
            order: 1,
          ),
          CombinedCategory(
            tourId: 'Copy',
            label: 'Mirror',
            avgElo: 2700,
            order: 2,
          ),
        ]),
        gamesByTour: {'A': a, 'B': b, 'Copy': copyOf(a, 'Copy')},
        roundsByTour: {
          ...schedule(['A', 'B']),
          'Copy': [
            _round('Copy-r1', 'Copy', 'Round 1', r1),
            _round('Copy-r2', 'Copy', 'Round 2', r2),
          ],
        },
        complete: true,
        loading: false,
      );
      expect(card.stageLabels.keys, ['A', 'B']);
      expect(
        card.games.map((game) => game.gameId),
        [...a, ...b].map((game) => game.gameId),
      );
      expect(
        useScorecardSourceScore(
          combined: true,
          sourcePlayed: 15,
          finishedGames: 15,
          sourceScore: 23,
        ),
        isFalse,
      );
      expect(
        useScorecardSourceScore(
          combined: false,
          sourcePlayed: 15,
          finishedGames: 15,
          sourceScore: 23,
        ),
        isTrue,
      );
    });

    test('of two identical sections the first in rank stays', () {
      expect(
        findMirrorTourIds(
          tourIds: ['A', 'Copy'],
          gamesByTourId: {'A': a, 'Copy': copyOf(a, 'Copy')},
          roundsByTourId: {
            ...schedule(['A']),
            'Copy': [
              _round('Copy-r1', 'Copy', 'Round 1', r1),
              _round('Copy-r2', 'Copy', 'Round 2', r2),
            ],
          },
        ),
        {'Copy'},
      );
    });

    test('a playoff between the same players hours later is kept', () {
      final playoff = [
        for (final game in a.take(2))
          _game(
            'playoff-${game.gameId}',
            tourId: 'Playoff',
            roundId: 'Playoff-r1',
            white: game.whitePlayer.name,
            black: game.blackPlayer.name,
          ),
      ];
      expect(
        findMirrorTourIds(
          tourIds: ['A', 'Playoff'],
          gamesByTourId: {'A': a, 'Playoff': playoff},
          roundsByTourId: {
            ...schedule(['A']),
            'Playoff': [
              _round(
                'Playoff-r1',
                'Playoff',
                'Playoff',
                r1.add(const Duration(hours: 3)),
              ),
            ],
          },
        ),
        isEmpty,
      );
    });

    test('categories that share no board are all kept', () {
      expect(
        findMirrorTourIds(
          tourIds: ['A', 'B'],
          gamesByTourId: {'A': a, 'B': b},
          roundsByTourId: schedule(['A', 'B']),
        ),
        isEmpty,
      );
    });
  });

  group('combinedCardLabel', () {
    test('a card with one category names it', () {
      expect(combinedCardLabel(['Blitz Tiebreak']), 'Blitz Tiebreak');
    });

    test('a card names what its categories share, cut at a separator', () {
      expect(
        combinedCardLabel([
          'Group Stage | B',
          'Group Stage | A',
          'Group Stage | C',
        ]),
        'Group Stage',
      );
    });

    test('categories that share nothing leave the plain round', () {
      expect(combinedCardLabel(['Open', 'Women']), isNull);
      expect(combinedCardLabel(['A', 'B']), isNull);
      expect(combinedCardLabel(['Boards 1-10', 'Boards 11-20']), isNull);
    });
  });

  group('filterCombinedGames', () {
    final games = [
      _game(
        'carlsen',
        tourId: 't',
        roundId: 'r',
        white: 'Carlsen, Magnus',
        black: 'Nakamura, Hikaru',
      ),
      _game(
        'gukesh',
        tourId: 't',
        roundId: 'r',
        white: 'Gukesh D',
        black: 'Caruana, Fabiano',
      ),
    ];

    test('matches a player by any part of the name, case-insensitively', () {
      expect(
        [for (final game in filterCombinedGames(games, 'magnus')) game.gameId],
        ['carlsen'],
      );
      expect(
        [for (final game in filterCombinedGames(games, 'CARU')) game.gameId],
        ['gukesh'],
      );
    });

    test('every word must match, across both players', () {
      expect(
        [
          for (final game in filterCombinedGames(games, 'carlsen hikaru'))
            game.gameId,
        ],
        ['carlsen'],
      );
      expect(filterCombinedGames(games, 'carlsen caruana'), isEmpty);
    });

    test('an empty query keeps every game', () {
      expect(filterCombinedGames(games, '   '), hasLength(2));
    });
  });
}
