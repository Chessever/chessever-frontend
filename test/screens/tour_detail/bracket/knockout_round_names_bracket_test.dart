// The knockout round-name contract (`_hubs/chessever/contracts/
// knockout-round-names-contract.md`) through the real bracket builder:
// stages named in any language build the tree, unknown prefixes are stages of
// their own (never "Other pairings"), and double elimination is a clean stage
// list, never a broken tree.
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever2/screens/tour_detail/bracket/widgets/bracket_stage_list.dart';
import 'package:chessever2/screens/tour_detail/bracket/widgets/knockout_match_sheet.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('[Round "A.B"] inside one match (contract §5)', () {
    // chess.com match files keep A for every game of a match and put the
    // game in B: Speed Chess Championship `04.01` ... `04.21`.
    test('SCC: a shared A orders and labels the games by B', () {
      final tags = [for (var game = 1; game <= 21; game++) game];
      // Fed in a scrambled order, boards renumbered by the ingest.
      final scrambled = [...tags.skip(10), ...tags.take(10).toList().reversed];
      final bracket = _bracket(
        rounds: [_round('r16', 'Round of 16', day: 1)],
        games: [
          for (var index = 0; index < scrambled.length; index++)
            _taggedGame(
              'scc-${scrambled[index]}',
              'r16',
              scrambled[index].isOdd ? 'Carlsen' : 'Nakamura',
              scrambled[index].isOdd ? 'Nakamura' : 'Carlsen',
              '1/2-1/2',
              tag: '04.${scrambled[index].toString().padLeft(2, '0')}',
              board: index + 1,
            ),
        ],
      );
      final match = bracket.stages.single.matches.single;
      expect(match.games.map((game) => game.id), [
        for (final game in tags) 'scc-$game',
      ]);
      expect(
        [
          for (var index = 0; index < match.games.length; index++)
            knockoutMatchLegLabel(match.games, index),
        ],
        [for (final game in tags) 'Game $game'],
      );
    });

    test('SCC: a missing game keeps the others numbered by B', () {
      final bracket = _bracket(
        rounds: [_round('r16', 'Round of 16', day: 1)],
        games: [
          _taggedGame('g4', 'r16', 'Ana', 'Bea', '1-0', tag: '04.04'),
          _taggedGame('g1', 'r16', 'Ana', 'Bea', '1-0', tag: '04.01'),
          _taggedGame('g2', 'r16', 'Bea', 'Ana', '0-1', tag: '04.02'),
        ],
      );
      final match = bracket.stages.single.matches.single;
      expect(match.games.map((game) => game.id), ['g1', 'g2', 'g4']);
      expect(
        [
          for (var index = 0; index < match.games.length; index++)
            knockoutMatchLegLabel(match.games, index),
        ],
        ['Game 1', 'Game 2', 'Game 4'],
      );
    });

    test("Women's SCC: the Games tab orders 2.1 ... 2.14 by B", () {
      final games = [
        for (final game in [9, 2, 14, 1, 7, 3, 12, 5, 10, 4, 13, 6, 11, 8])
          _tourModel(
            'w$game',
            tag: '2.$game',
            white: game.isOdd ? 'Ju' : 'Hou',
            black: game.isOdd ? 'Hou' : 'Ju',
            playedAt: DateTime.utc(2026, 5, 1, 12, 14 - game),
          ),
      ];
      final inOrder = [for (var game = 1; game <= 14; game++) 'w$game'];
      final match = KnockoutMatchDetector.groupByMatchesAcrossAllRounds(
        games,
      ).values.single;
      expect(match.map((game) => game.gameId), inOrder);
      // Move times run backwards here: B decides, not the clock.
      expect(
        KnockoutMatchDetector.orderMatchGamesLatestFirst(
          match,
        ).map((game) => game.gameId),
        inOrder.reversed,
      );
      expect(
        KnockoutMatchDetector.orderMatchPlayGamesChronologically(
          games,
        ).map((game) => game.gameId),
        inOrder,
      );
    });

    test('a varying A wins over B: 3.2, 4.2, 5.2, 6.2, 7.1', () {
      final bracket = _bracket(
        rounds: [_round('tb', 'Round 1 | Eşitlik Bozma Maçları', day: 1)],
        games: [
          for (final tag in ['7.1', '3.2', '6.2', '4.2', '5.2'])
            _taggedGame('t$tag', 'tb', 'Ana', 'Bea', '1-0', tag: tag),
        ],
      );
      expect(
        bracket.stages.single.matches.single.games.map((game) => game.id),
        ['t3.2', 't4.2', 't5.2', 't6.2', 't7.1'],
      );
    });
  });

  test('a Spanish knockout builds the tree from its own stage names', () {
    final bracket = _bracket(
      rounds: [
        _round('r16a', 'Octavos de final - Partida 1', day: 1),
        _round('r16b', 'Octavos de final - Partida 2', day: 2),
        _round('qf', 'Cuartos de final - Partida 1', day: 3),
        _round('qft', 'Cuartos de final - Desempate', day: 3, hour: 18),
        _round('sf', 'Semifinal - Partida 1', day: 4),
        _round('f', 'Final - Armagedón', day: 5),
      ],
      games: [
        _game('g1', 'r16a', 'Ana', 'Bea', '1-0'),
        _game('g2', 'r16b', 'Bea', 'Ana', '1/2-1/2'),
        _game('g3', 'r16a', 'Carla', 'Dora', '1-0'),
        _game('g4', 'r16a', 'Eva', 'Flor', '1-0'),
        _game('g5', 'r16a', 'Gala', 'Hebe', '1-0'),
        _game('g6', 'qf', 'Ana', 'Carla', '1/2-1/2'),
        _game('g7', 'qft', 'Carla', 'Ana', '0-1'),
        _game('g8', 'qf', 'Eva', 'Gala', '1-0'),
        _game('g9', 'sf', 'Ana', 'Eva', '1-0'),
      ],
    );

    expect(bracket.isStageList, isFalse);
    expect(bracket.stages.map((stage) => stage.label), [
      'Round of 16',
      'Quarterfinals',
      'Semifinals',
      'Finals',
    ]);
    // The "Desempate" round is the quarterfinal's tiebreak, in that match.
    final anaCarla = bracket.stages[1].matches.singleWhere(
      (match) => match.games.any((game) => game.id == 'g6'),
    );
    expect(anaCarla.games.map((game) => game.id), ['g6', 'g7']);
  });

  test('sibling stage tours are read in any language', () {
    for (final (name, label) in [
      ('Copa | Cuartos de final', 'Quarterfinals'),
      ('Кубок | Полуфинал', 'Semifinals'),
      ('Coupe | Huitièmes de finale', 'Round of 16'),
      ('Cup | QF', 'Quarterfinals'),
      ('Kupa | Final', 'Finals'),
    ]) {
      expect(
        parseKnockoutTourStageDescriptor(name).stage?.label,
        label,
        reason: name,
      );
    }
  });

  test('rounds behind an unknown prefix form one stage, as written', () {
    final bracket = _bracket(
      rounds: [
        _round('q1', 'Grupo Élite | Partida 1', day: 1),
        _round('q2', 'Grupo Élite | Partida 2', day: 2),
        _round('sf', 'Semifinales', day: 3),
        _round('f', 'Final', day: 4),
      ],
      games: [
        _game('g1', 'q1', 'Ana', 'Bea', '1-0'),
        _game('g2', 'q2', 'Bea', 'Ana', '0-1'),
        _game('g3', 'sf', 'Ana', 'Carla', '1-0'),
      ],
    );
    final labels = bracket.stages.map((stage) => stage.label).toList();
    expect(labels, contains('Grupo Élite'));
    expect(labels, isNot(contains('Other pairings')));
    final group = bracket.stages.singleWhere(
      (stage) => stage.label == 'Grupo Élite',
    );
    expect(group.matches.single.games.map((game) => game.id), ['g1', 'g2']);
  });

  test('double elimination is a stage list: one stage per lane, no tree', () {
    final bracket = _bracket(
      rounds: [
        _round('u1', 'Upper Bracket Round 1', day: 1),
        _round('l1', 'Lower Bracket Round 1', day: 2),
        _round('uf', 'Winners Final', day: 3),
        _round('lf', 'Losers Final', day: 3, hour: 18),
        _round('gf', 'Grand Final', day: 4),
        _round('gr', 'Grand Final Reset', day: 5),
      ],
      games: [
        _game('a', 'u1', 'Ana', 'Bea', '1-0'),
        _game('b', 'u1', 'Carla', 'Dora', '1-0'),
        _game('c', 'l1', 'Bea', 'Dora', '1-0'),
        _game('d', 'uf', 'Ana', 'Carla', '1-0'),
        _game('e', 'lf', 'Carla', 'Bea', '1-0'),
        _game('f', 'gf', 'Carla', 'Ana', '1-0'),
        _game('g', 'gr', 'Ana', 'Carla', '*'),
      ],
    );

    expect(bracket.isStageList, isTrue);
    expect(bracket.edges, isEmpty);
    expect(bracket.stages.map((stage) => stage.label).toSet(), {
      'Upper Bracket Round 1',
      'Lower Bracket Round 1',
      'Upper Bracket Finals',
      'Lower Bracket Finals',
      'Finals',
      'Grand Final Reset',
    });
    // The list opens on the newest stage: the reset, then the grand final.
    final ordered = BracketStageListView.orderedStages(bracket);
    expect(ordered.take(2).map((stage) => stage.label), [
      'Grand Final Reset',
      'Finals',
    ]);
  });
}

const _tourId = 'contract';

KnockoutBracket _bracket({
  required List<Round> rounds,
  required List<Games> games,
}) => buildKnockoutBracket(
  selectedTour: Tour(
    id: _tourId,
    name: 'Contract Cup',
    slug: _tourId,
    info: TourInfo(format: 'Knockout'),
    createdAt: DateTime.utc(2026, 1, 1),
    url: 'https://lichess.org/broadcast/$_tourId',
    tier: 1,
    dates: [DateTime.utc(2026, 1, 1), DateTime.utc(2026, 1, 5)],
    players: const [],
    groupBroadcastId: _tourId,
  ),
  siblingTours: const [],
  roundsByTourId: {_tourId: rounds},
  gamesByTourId: {_tourId: games},
  now: DateTime.utc(2026, 1, 9),
);

Round _round(String id, String name, {required int day, int hour = 12}) =>
    Round(
      id: id,
      slug: id,
      tourId: _tourId,
      tourSlug: _tourId,
      name: name,
      createdAt: DateTime.utc(2026, 1, day, hour),
      startsAt: DateTime.utc(2026, 1, day, hour),
      url: 'https://lichess.org/broadcast/$_tourId/$id/$id',
    );

Games _game(
  String id,
  String roundId,
  String white,
  String black,
  String status,
) => Games(
  id: id,
  roundId: roundId,
  roundSlug: roundId,
  tourId: _tourId,
  tourSlug: _tourId,
  players: [_player(white), _player(black)],
  status: status,
  lastMove: status == '*' ? null : 'e2e4',
);

Player _player(String name) => Player(
  name: name,
  title: '',
  rating: 2500,
  fideId: 0,
  fed: 'FIDE',
  clock: 0,
  team: '',
);

Games _taggedGame(
  String id,
  String roundId,
  String white,
  String black,
  String status, {
  required String tag,
  int? board,
}) => Games(
  id: id,
  roundId: roundId,
  roundSlug: roundId,
  tourId: _tourId,
  tourSlug: _tourId,
  players: [_player(white), _player(black)],
  status: status,
  boardNr: board,
  lastMove: 'e2e4',
  pgn: '[Round "$tag"]\n\n1. e4 *',
);

GamesTourModel _tourModel(
  String id, {
  required String tag,
  required String white,
  required String black,
  required DateTime playedAt,
}) => GamesTourModel(
  gameId: id,
  whitePlayer: _card(white),
  blackPlayer: _card(black),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.draw,
  roundId: 'wscc-r1',
  roundSlug: 'round-1',
  tourId: 'QfveGZSJ',
  lastMove: 'e2e4',
  lastMoveTime: playedAt,
  pgn: '[Round "$tag"]\n\n1. e4 *',
);

PlayerCard _card(String name) => PlayerCard(
  name: name,
  federation: 'CHN',
  title: 'GM',
  rating: 2600,
  countryCode: 'CN',
  team: null,
);
