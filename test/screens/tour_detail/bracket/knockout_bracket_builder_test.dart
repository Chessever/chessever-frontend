import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('knockout stage parsing', () {
    test(
      'resolves logical legs without inventing generic stage boundaries',
      () {
        expect(
          resolveLogicalKnockoutStage('Round 3.1', 'round-31')?.key,
          'round-3',
        );
        expect(
          resolveLogicalKnockoutStage('Round 3.2', 'round-32')?.key,
          'round-3',
        );
        expect(
          resolveLogicalKnockoutStage(
            'Round 3 | Tiebreaks',
            'round-3-tiebreaks',
          )?.key,
          'round-3',
        );
        // Dutch Championship 2026 stamps the decider with a dotted suffix and a
        // separator-free slug; both must fold back into the parent round rather
        // than fall through to "Other pairings".
        expect(
          resolveLogicalKnockoutStage(
            'Round 4.Tiebreaks',
            'round-4tiebreaks',
          )?.key,
          'round-4',
        );
        expect(
          resolveLogicalKnockoutStage(
            'Round 4.Tiebreaks',
            'round-4tiebreaks',
          )?.label,
          'Round 4',
        );
        expect(
          resolveLogicalKnockoutStage(
            'Semifinals Rapid 2',
            'semifinals-rapid',
          )?.key,
          'semifinals',
        );
        // A bare tiebreak carries no evidence of which stage it settles.
        expect(resolveLogicalKnockoutStage('Tiebreaks', 'tiebreaks'), isNull);
        expect(
          resolveLogicalKnockoutStage(
            'Quarterfinals | Game 2',
            'quarter-finals--game-2',
          )?.label,
          'Quarterfinals',
        );
        expect(
          resolveLogicalKnockoutStage('', 'quarter-finals--game-1')?.key,
          'quarterfinals',
        );
        expect(
          resolveLogicalKnockoutStage(
            'Game 1',
            'game-1',
            tourName: 'Invitational | Semifinals',
          )?.key,
          'semifinals',
        );
        expect(resolveLogicalKnockoutStage('Game 1', 'game-1'), isNull);
      },
    );
  });

  group('knockout bracket builder', () {
    test(
      'opens on the published round, not the empty final, before play starts',
      () {
        // Speed Chess Championship XI: every stage round created up front,
        // only the Round of 16 carries pairings, nothing has been played.
        final tour = _tour('scc', 'Speed Chess Championship XI', day: 1);
        final bracket = buildKnockoutBracket(
          selectedTour: tour,
          siblingTours: const [],
          roundsByTourId: {
            'scc': [
              _round('r16', 'scc', 'Round of 16', 'round-of-16', day: 1),
              _round('qf', 'scc', 'Quarterfinals', 'quarterfinals', day: 2),
              _round('sf', 'scc', 'Semifinals', 'semifinals', day: 3),
              _round('cons', 'scc', 'Consolation', 'consolation', day: 4),
              _round('final', 'scc', 'Final', 'final', day: 4),
            ],
          },
          gamesByTourId: {
            'scc': [
              _game('g1', 'r16', 'scc', 'Alpha', 'Beta', '*', board: 1),
              _game('g2', 'r16', 'scc', 'Gamma', 'Delta', '*', board: 2),
            ],
          },
          now: DateTime.utc(2025, 12, 30),
        );

        final labels = bracket.stages.map((stage) => stage.label).toList();
        expect(labels, isNot(contains('Other pairings')));
        expect(labels, contains('Third place'));
        expect(bracket.currentStageKey, bracket.stages.first.key);
        expect(bracket.stages.first.label, 'Round of 16');
      },
    );

    test('orders FIDE World Cup sibling stage tours chronologically', () {
      final finalTour = _tour('final', 'FIDE World Cup 2025 | Finals', day: 20);
      final round3 = _tour('r3', 'FIDE World Cup 2025 | Round 3', day: 3);
      final semifinal = _tour(
        'semi',
        'FIDE World Cup 2025 | Semifinals',
        day: 12,
      );

      final bracket = buildKnockoutBracket(
        selectedTour: round3,
        siblingTours: [finalTour, semifinal],
        roundsByTourId: {
          'r3': [_round('r3-leg', 'r3', 'Game 1', 'game-1', day: 3)],
          'semi': [_round('semi-leg', 'semi', 'Game 1', 'game-1', day: 12)],
          'final': [_round('final-leg', 'final', 'Game 1', 'game-1', day: 20)],
        },
        gamesByTourId: {
          'r3': [_game('r3-game', 'r3-leg', 'r3', 'Alpha', 'Beta', '1-0')],
          'semi': [
            _game('semi-game', 'semi-leg', 'semi', 'Alpha', 'Gamma', '1-0'),
          ],
          'final': [
            _game('final-game', 'final-leg', 'final', 'Alpha', 'Delta', '*'),
          ],
        },
      );

      expect(bracket.stages.map((stage) => stage.label), [
        'Round 3',
        'Semifinals',
        'Finals',
      ]);
      expect(bracket.selectedStageKey, bracket.stages.first.key);
      expect(bracket.edges, hasLength(2));
    });

    test('groups Dutch Stage | Game rounds into logical stages', () {
      final tour = _tour('dutch', 'Dutch Knockout Championship', day: 1);
      final rounds = [
        _round(
          'qf-1',
          'dutch',
          'Quarterfinals | Game 1',
          'quarter-finals--game-1',
          day: 1,
        ),
        _round(
          'qf-2',
          'dutch',
          'Quarterfinals | Game 2',
          'quarter-finals--game-2',
          day: 2,
        ),
        _round(
          'sf-1',
          'dutch',
          'Semifinals | Game 1',
          'semi-finals--game-1',
          day: 3,
        ),
      ];

      final bracket = buildKnockoutBracket(
        selectedTour: tour,
        siblingTours: const [],
        roundsByTourId: {'dutch': rounds},
        gamesByTourId: {
          'dutch': [
            _game('q1', 'qf-1', 'dutch', 'Alpha', 'Beta', '1-0'),
            _game('q2', 'qf-2', 'dutch', 'Beta', 'Alpha', '1/2-1/2'),
            _game('s1', 'sf-1', 'dutch', 'Alpha', 'Gamma', '*'),
          ],
        },
      );

      expect(bracket.stages.map((stage) => stage.label), [
        'Quarterfinals',
        'Semifinals',
      ]);
      final quarterfinal = bracket.stages.first.matches.single;
      expect(quarterfinal.games.map((game) => game.id), ['q1', 'q2']);
      expect(quarterfinal.participant1Score, 1.5);
      expect(quarterfinal.participant2Score, 0.5);
      expect(quarterfinal.leader?.name, 'Alpha');
      expect(quarterfinal.winner?.name, 'Alpha');
    });

    test('uses adapted event points for aggregate bracket scores', () {
      final tour = _tour('gct-final', 'GCT Finals | Finals', day: 1);
      final bracket = buildKnockoutBracket(
        selectedTour: tour,
        siblingTours: const [],
        roundsByTourId: {
          'gct-final': [
            _round(
              'final-1',
              'gct-final',
              'Finals | Game 1',
              'finals--game-1',
              day: 1,
            ),
            _round(
              'final-2',
              'gct-final',
              'Finals | Game 2',
              'finals--game-2',
              day: 2,
            ),
          ],
        },
        gamesByTourId: {
          'gct-final': [
            _game(
              'g1',
              'final-1',
              'gct-final',
              'Caruana',
              'Praggnanandhaa',
              '1-0',
              whiteCustomPoints: 6,
              blackCustomPoints: 0,
            ),
            _game(
              'g2',
              'final-2',
              'gct-final',
              'Praggnanandhaa',
              'Caruana',
              '1/2-1/2',
              whiteCustomPoints: 3,
              blackCustomPoints: 3,
            ),
          ],
        },
      );

      final match = bracket.stages.single.matches.single;
      expect(match.participant1.name, 'Caruana');
      expect(match.participant1Score, 9);
      expect(match.participant2Score, 3);
      expect(match.winner?.name, 'Caruana');
    });

    test('groups Turkish decimal rounds and keeps rematches stage-scoped', () {
      final tour = _tour('turkish', 'Turkish Cup', day: 1);
      final rounds = [
        _round('r3-1', 'turkish', 'Round 3.1', 'round-31', day: 1),
        _round('r3-2', 'turkish', 'Round 3.2', 'round-32', day: 2),
        _round(
          'r3-tb',
          'turkish',
          'Round 3 | Tiebreaks',
          'round-3-tiebreaks',
          day: 3,
        ),
        _round('r4-1', 'turkish', 'Round 4.1', 'round-41', day: 4),
      ];
      final bracket = buildKnockoutBracket(
        selectedTour: tour,
        siblingTours: const [],
        roundsByTourId: {'turkish': rounds},
        gamesByTourId: {
          'turkish': [
            _game('31', 'r3-1', 'turkish', 'Alpha', 'Beta', '1-0'),
            _game('32', 'r3-2', 'turkish', 'Beta', 'Alpha', '0-1'),
            _game('3tb', 'r3-tb', 'turkish', 'Alpha', 'Beta', '*'),
            _game('41', 'r4-1', 'turkish', 'Beta', 'Alpha', '*'),
          ],
        },
      );

      expect(bracket.stages.map((stage) => stage.label), [
        'Round 3',
        'Round 4',
      ]);
      expect(bracket.stages.first.matches.single.games, hasLength(3));
      expect(bracket.stages.last.matches.single.games, hasLength(1));
      expect(
        bracket.stages.first.matches.single.key,
        isNot(bracket.stages.last.matches.single.key),
      );
    });

    test('folds dotted tiebreak rounds into the stage they decide', () {
      // Dutch Championship 2026 Open final: two drawn classical legs, then the
      // title settled on rapid tiebreaks. The decider must land inside "Round
      // 4" — not a stray "Other pairings" column — and crown the winner.
      final tour = _tour('dutch26', 'Dutch Championship 2026 Open', day: 1);
      final rounds = [
        _round('r4-1', 'dutch26', 'Round 4.1', 'round-41', day: 1),
        _round('r4-2', 'dutch26', 'Round 4.2', 'round-42', day: 2),
        _round(
          'r4-tb',
          'dutch26',
          'Round 4.Tiebreaks',
          'round-4tiebreaks',
          day: 3,
        ),
      ];
      final bracket = buildKnockoutBracket(
        selectedTour: tour,
        siblingTours: const [],
        roundsByTourId: {'dutch26': rounds},
        gamesByTourId: {
          'dutch26': [
            _game(
              'c1',
              'r4-1',
              'dutch26',
              'Tiviakov',
              'Vrolijk',
              '½-½',
              board: 1,
            ),
            _game(
              'c2',
              'r4-2',
              'dutch26',
              'Vrolijk',
              'Tiviakov',
              '½-½',
              board: 1,
            ),
            _game(
              'tb1',
              'r4-tb',
              'dutch26',
              'Tiviakov',
              'Vrolijk',
              '1-0',
              board: 1,
            ),
            _game(
              'tb2',
              'r4-tb',
              'dutch26',
              'Vrolijk',
              'Tiviakov',
              '0-1',
              board: 2,
            ),
          ],
        },
        now: DateTime.utc(2026, 1, 5),
      );

      expect(bracket.stages.map((stage) => stage.label), ['Round 4']);
      expect(
        bracket.stages.any((stage) => stage.label == 'Other pairings'),
        isFalse,
      );
      final match = bracket.stages.single.matches.single;
      expect(match.games.map((game) => game.id), ['c1', 'c2', 'tb1', 'tb2']);
      expect(match.participant1Score, 3);
      expect(match.participant2Score, 1);
      expect(match.isComplete, isTrue);
      expect(match.winner?.name, 'Tiviakov');
    });

    test(
      'separates leader from proven winner and infers only evidenced edges',
      () {
        final tour = _tour('proof', 'Proof Cup', day: 1);
        final rounds = [
          _round('r1-1', 'proof', 'Round 1.1', 'round-11', day: 1),
          _round('r1-2', 'proof', 'Round 1.2', 'round-12', day: 2),
          _round('r2-1', 'proof', 'Round 2.1', 'round-21', day: 3),
        ];
        final bracket = buildKnockoutBracket(
          selectedTour: tour,
          siblingTours: const [],
          roundsByTourId: {'proof': rounds},
          gamesByTourId: {
            'proof': [
              _game(
                'ab1',
                'r1-1',
                'proof',
                'GM Alpha',
                'Beta',
                '1-0',
                board: 1,
              ),
              _game(
                'ab2',
                'r1-2',
                'proof',
                'Beta',
                'Alpha',
                '1/2-1/2',
                board: 1,
              ),
              _game(
                'cd1',
                'r1-1',
                'proof',
                'Charlie',
                'Delta',
                '1/2-1/2',
                board: 2,
              ),
              _game('ac', 'r2-1', 'proof', 'Alpha', 'Charlie', '*', board: 1),
              _game('xe', 'r2-1', 'proof', 'Bye Player', 'Echo', '*', board: 2),
            ],
          },
        );

        final firstStage = bracket.stages.first;
        final alphaMatch = firstStage.matches.first;
        final tiedMatch = firstStage.matches.last;
        expect(alphaMatch.leader?.name, 'Alpha');
        expect(alphaMatch.winner?.name, 'Alpha');
        expect(tiedMatch.leader, isNull);
        expect(tiedMatch.winner?.name, 'Charlie');
        expect(bracket.edges, hasLength(2));

        final bye = bracket.stages.last.matches.last.participant1;
        expect(
          bracket.edges.where((edge) => edge.participantId == bye.id),
          isEmpty,
        );
        expect(bracket.currentStageKey, bracket.stages.last.key);
        expect(bracket.isPartial, isTrue);
      },
    );

    test('leaves a terminal tied match undecided', () {
      final tour = _tour('tie', 'Tie Cup | Finals', day: 1);
      final round = _round('final', 'tie', 'Game 1', 'game-1', day: 1);
      final bracket = buildKnockoutBracket(
        selectedTour: tour,
        siblingTours: const [],
        roundsByTourId: {
          'tie': [round],
        },
        gamesByTourId: {
          'tie': [_game('draw', 'final', 'tie', 'Alpha', 'Beta', '½-½')],
        },
      );

      final match = bracket.stages.single.matches.single;
      expect(match.isComplete, isTrue);
      expect(match.leader, isNull);
      expect(match.winner, isNull);
    });

    test('does not declare a winner before a scheduled second leg', () {
      final tour = _tour('live-final', 'Live Cup | Finals', day: 1);
      final bracket = buildKnockoutBracket(
        selectedTour: tour,
        siblingTours: const [],
        roundsByTourId: {
          'live-final': [
            _round('game-1', 'live-final', 'Game 1', 'game-1', day: 1),
            _round('game-2', 'live-final', 'Game 2', 'game-2', day: 2),
          ],
        },
        gamesByTourId: {
          'live-final': [
            _game('first-leg', 'game-1', 'live-final', 'Alpha', 'Beta', '1-0'),
          ],
        },
        now: DateTime.utc(2026, 1, 1, 12),
      );

      final stage = bracket.stages.single;
      final match = stage.matches.single;
      expect(stage.state, KnockoutStageState.inProgress);
      expect(match.leader?.name, 'Alpha');
      expect(match.winner, isNull);
    });

    test('does not treat a third-place appearance as advancement', () {
      final tour = _tour('placement', 'Placement Cup', day: 1, endDay: 5);
      final bracket = buildKnockoutBracket(
        selectedTour: tour,
        siblingTours: const [],
        roundsByTourId: {
          'placement': [
            _round(
              'semifinal',
              'placement',
              'Semifinals | Game 1',
              'semifinals--game-1',
              day: 1,
            ),
            _round(
              'bronze',
              'placement',
              'Third place | Game 1',
              'third-place--game-1',
              day: 2,
            ),
          ],
        },
        gamesByTourId: {
          'placement': [
            _game(
              'semifinal-game',
              'semifinal',
              'placement',
              'Alpha',
              'Beta',
              '1-0',
            ),
            _game('bronze-game', 'bronze', 'placement', 'Beta', 'Charlie', '*'),
          ],
        },
        now: DateTime.utc(2026, 1, 3),
      );

      final semifinal = bracket.stages.first.matches.single;
      expect(semifinal.leader?.name, 'Alpha');
      expect(semifinal.winner, isNull);
      expect(
        bracket.edges
            .singleWhere((edge) => edge.sourceMatchKey == semifinal.key)
            .participantId,
        semifinal.participant2.id,
      );
    });

    test('recognizes adjudicated and forfeit result encodings', () {
      final tour = _tour('forfeits', 'Forfeit Cup | Finals', day: 1);
      final bracket = buildKnockoutBracket(
        selectedTour: tour,
        siblingTours: const [],
        roundsByTourId: {
          'forfeits': [_round('final', 'forfeits', 'Game 1', 'game-1', day: 1)],
        },
        gamesByTourId: {
          'forfeits': [
            _game('white', 'final', 'forfeits', 'Alpha', 'Beta', '+:-'),
            _game('black', 'final', 'forfeits', 'Charlie', 'Delta', '-:+'),
            _game('draw', 'final', 'forfeits', 'Echo', 'Foxtrot', '=:='),
            _game('double', 'final', 'forfeits', 'Golf', 'Hotel', '0-0'),
          ],
        },
      );

      KnockoutMatch match(String gameId) => bracket.stages.single.matches
          .singleWhere((match) => match.games.single.id == gameId);
      expect(match('white').participant1Score, 1);
      expect(match('white').participant2Score, 0);
      expect(match('black').participant1Score, 0);
      expect(match('black').participant2Score, 1);
      expect(match('draw').participant1Score, 0.5);
      expect(match('draw').participant2Score, 0.5);
      expect(match('double').participant1Score, 0);
      expect(match('double').participant2Score, 0);
      expect(match('double').isComplete, isTrue);
    });
  });
}

Tour _tour(
  String id,
  String name, {
  required int day,
  int? endDay,
  String? groupId = 'broadcast',
  String format = 'Knockout',
  bool includeDates = true,
}) => Tour(
  id: id,
  name: name,
  slug: id,
  info: TourInfo(format: format),
  createdAt: DateTime.utc(2026, 1, day),
  url: 'https://lichess.org/broadcast/$id',
  tier: 1,
  dates: includeDates
      ? [
          DateTime.utc(2026, 1, day),
          if (endDay != null) DateTime.utc(2026, 1, endDay),
        ]
      : const [],
  players: const [],
  groupBroadcastId: groupId,
);

Round _round(
  String id,
  String tourId,
  String name,
  String slug, {
  required int day,
}) => Round(
  id: id,
  slug: slug,
  tourId: tourId,
  tourSlug: tourId,
  name: name,
  createdAt: DateTime.utc(2026, 1, day),
  startsAt: DateTime.utc(2026, 1, day),
  url: 'https://lichess.org/broadcast/$tourId/$slug/$id',
);

Games _game(
  String id,
  String roundId,
  String tourId,
  String white,
  String black,
  String status, {
  int? board,
  double? whiteCustomPoints,
  double? blackCustomPoints,
}) => Games(
  id: id,
  roundId: roundId,
  roundSlug: roundId,
  tourId: tourId,
  tourSlug: tourId,
  players: [
    _player(white, customPoints: whiteCustomPoints),
    _player(black, customPoints: blackCustomPoints),
  ],
  status: status,
  boardNr: board,
  lastMove: status == '*' ? null : 'e2e4',
);

Player _player(String name, {double? customPoints}) => Player(
  name: name,
  title: '',
  rating: 2500,
  fideId: 0,
  fed: 'FIDE',
  clock: 0,
  team: '',
  customPoints: customPoints,
);
