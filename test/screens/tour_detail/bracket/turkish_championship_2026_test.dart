// 2026 Türkiye Satranç Şampiyonası (tour iSldnVU7): a 26-player knockout in
// ONE tour. Every stage is three rounds, "<Stage> | Game 1", "<Stage> |
// Game 2" and "<Stage> | Eşitlik Bozma Maçları" (Turkish for tiebreak games),
// with slugs that carry no "--" (`finals-game-1`). The feed also left four
// abandoned rounds ("Armageddon", "Tiebreak 1 | Game 2", "Tiebreak 2 | Game 1",
// "Tiebreak 2 | Game 2"): no games, no start time, created at the epoch.
//
// Ported from desktop 23.6.14 (`chessever_frontend_desktop` 0bf8ce8c), whose
// test of the same name holds the same cases; the knockout rule is one rule
// on both. Before 40.5.9 the phone's bracket showed "Tiebreak 1" /
// "Tiebreak 2" columns, read the Tarhan–Kuru semifinal as 2 games (1–1)
// instead of 7, and drew the Finals and the third-place match as one column.
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_bracket_builder.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever2/screens/tour_detail/bracket/widgets/knockout_match_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

const _tourId = 'iSldnVU7';

void main() {
  group('stage of every round', () {
    test('legs and Turkish tiebreak rounds fold into their stage', () {
      final expected = <String, String>{
        'Round 1 | Game 1': 'Round 1',
        'Round 1 | Game 2': 'Round 1',
        'Round 1 | Eşitlik Bozma Maçları': 'Round 1',
        'Round of 16 | Game 1': 'Round of 16',
        'Round of 16 | Eşitlik Bozma Maçları': 'Round of 16',
        'Quarterfinals | Game 2': 'Quarterfinals',
        'Quarterfinals | Eşitlik Bozma Maçları': 'Quarterfinals',
        'Semifinals | Eşitlik Bozma Maçları': 'Semifinals',
        'Finals | Game 1': 'Finals',
        'Finals | Game 2': 'Finals',
        'Finals | Eşitlik Bozma Maçları': 'Finals',
      };
      for (final MapEntry(key: name, value: label) in expected.entries) {
        expect(
          resolveLogicalKnockoutStage(name, _slugOf(name))?.label,
          label,
          reason: name,
        );
      }
    });
  });

  group('bracket', () {
    test('columns are the five real stages, in order, then third place', () {
      final bracket = _bracket();
      expect(bracket.stages.map((stage) => stage.label), [
        'Round 1',
        'Round of 16',
        'Quarterfinals',
        'Semifinals',
        'Finals',
        // Board 2 of the final rounds is the semifinal losers' match.
        'Third place',
      ]);
    });

    test('a semifinal settled in the tiebreak round is one match', () {
      final semifinals = _stage(_bracket(), 'Semifinals');
      expect(semifinals.matches, hasLength(2));
      final tarhanKuru = semifinals.matches.singleWhere(
        (match) => match.containsParticipant('fide:34544712'),
      );
      // Game 1, Game 2 and five Eşitlik Bozma games.
      expect(tarhanKuru.games, hasLength(7));
      expect(tarhanKuru.games.map((game) => game.roundId).toSet(), {
        'ghdYsx4p',
        'Bu283Lwp',
        'Y160LFZj',
      });
      // Tarhan plays the final, so Tarhan advanced.
      expect(tarhanKuru.winner?.name, 'Tarhan, Adar');
      final sanalBicer = semifinals.matches.singleWhere(
        (match) => match.containsParticipant('fide:6300545'),
      );
      expect(sanalBicer.games, hasLength(2));
      expect(sanalBicer.winner?.name, 'Sanal, Vahap');
    });

    test('the final and the third-place match each hold both games', () {
      final bracket = _bracket();
      final finals = _stage(bracket, 'Finals');
      final thirdPlace = _stage(bracket, 'Third place');
      expect(finals.matches, hasLength(1));
      expect(thirdPlace.matches, hasLength(1));
      for (final match in [...finals.matches, ...thirdPlace.matches]) {
        expect(match.games.map((game) => game.roundId), [
          'ijtkAvJF',
          'oBTBMK8V',
        ]);
      }
      final championship = finals.matches.single;
      expect(
        {championship.participant1.name, championship.participant2.name},
        {'Tarhan, Adar', 'Sanal, Vahap'},
      );
      final tarhanIsFirst = championship.participant1.id == 'fide:34544712';
      expect(
        (
          tarhanIsFirst
              ? championship.participant1Score
              : championship.participant2Score,
          tarhanIsFirst
              ? championship.participant2Score
              : championship.participant1Score,
        ),
        (1.5, 0.5),
      );
      final third = thirdPlace.matches.single;
      expect(
        {third.participant1.name, third.participant2.name},
        {'Kuru, Atilla', 'Bicer, Atakan Mert'},
      );
    });
  });

  group('Round 1, Yildiz–Haznedaroglu', () {
    // The official result has a 7th game, an armageddon Haznedaroglu won;
    // Lichess and our database stop at 6 games, 3–3. The bracket must still
    // advance Haznedaroglu: he plays Tarhan in the round of 16.
    test('the player who plays the next stage wins a tied match', () {
      final bracket = _bracket(games: _yildizHaznedarogluGames());
      final round1 = _stage(bracket, 'Round 1').matches.single;
      expect(round1.games, hasLength(6));
      final haznedarogluFirst = round1.participant1.name.startsWith('Hazne');
      expect(
        (
          haznedarogluFirst
              ? round1.participant1Score
              : round1.participant2Score,
          haznedarogluFirst
              ? round1.participant2Score
              : round1.participant1Score,
        ),
        (3.0, 3.0),
      );
      expect(round1.winner?.name, 'Haznedaroglu, Kivanc');

      final roundOf16 = _stage(bracket, 'Round of 16').matches.single;
      expect(
        bracket.edges.any(
          (edge) =>
              edge.sourceMatchKey == round1.key &&
              edge.destinationMatchKey == roundOf16.key,
        ),
        isTrue,
      );
    });

    // Production since 14 Dec: the data hub added game 6, a result with no
    // moves (`h00JBuVB`, [Round "6.2"], 0-1). The match is 7 games, 4–3.
    // `[Round "A.B"]` is game A, board B (contract §5): the games read 1 to 7
    // by A. Sorting by B put game 7 (`7.1`) first.
    final sevenGames = [
      ..._yildizHaznedarogluGames().where(
        (game) =>
            (game.roundId == '4QOOC8mL' ||
                game.roundId == '6OjeXxtw' ||
                game.roundId == 'XMFH3MHF') &&
            game.id != 'afuZvXEF',
      ),
      _resultOnlyGame6(),
      // Game 7 as stored now: the data hub corrected its colours
      // (Haznedaroglu White, 1-0), the armageddon he won officially.
      _g(
        'afuZvXEF',
        'XMFH3MHF',
        10,
        _haznedaroglu,
        _yildiz,
        '1-0',
        '7.1',
        5,
        18,
      ),
    ];
    const gameOrder = [
      'TFMsKrDV', // 1.8
      'DJoYdKZg', // 2.8
      'NDhNjep0', // 3.2
      'Cz8tLcdg', // 4.2
      'Ts89yMUC', // 5.2
      'h00JBuVB', // 6.2, result only
      'afuZvXEF', // 7.1
    ];

    test('the bracket lists the 7 games by [Round] game number', () {
      final bracket = _bracket(
        games: [
          ...sevenGames,
          // The round-of-16 match Haznedaroglu went on to play.
          ..._yildizHaznedarogluGames().where(
            (game) => game.players!.any((p) => p.name == 'Tarhan, Adar'),
          ),
        ],
      );
      final round1 = _stage(bracket, 'Round 1').matches.single;
      expect(round1.games.map((game) => game.id), gameOrder);
      final haznedarogluFirst = round1.participant1.name.startsWith('Hazne');
      expect(
        (
          haznedarogluFirst
              ? round1.participant1Score
              : round1.participant2Score,
          haznedarogluFirst
              ? round1.participant2Score
              : round1.participant1Score,
        ),
        (4.0, 3.0),
      );
      expect(round1.winner?.name, 'Haznedaroglu, Kivanc');
      expect(
        [
          for (var index = 0; index < round1.games.length; index++)
            knockoutMatchLegLabel(round1.games, index),
        ],
        [
          'Game 1',
          'Game 2',
          'Game 3 · Tiebreak',
          'Game 4 · Tiebreak',
          'Game 5 · Tiebreak',
          'Game 6 · Tiebreak',
          'Game 7 · Tiebreak',
        ],
      );
    });
  });
}

/// `h00JBuVB` as stored: Round 1 tiebreak round, board 11, a 0-1 result
/// with no moves, stamped with the minute the feed was read.
Games _resultOnlyGame6() => Games(
  id: 'h00JBuVB',
  roundId: 'XMFH3MHF',
  roundSlug: 'round-1-esitlik-bozma-maclar',
  tourId: _tourId,
  tourSlug: _tourId,
  players: [_player(_haznedaroglu), _player(_yildiz)],
  status: '0-1',
  boardNr: 11,
  lastMoveTime: DateTime.utc(2026, 12, 5, 18, 45, 20, 600),
  pgn: '[Round "6.2"]\n[Result "0-1"]\n\n0-1',
);

KnockoutBracket _bracket({List<Games>? games}) {
  final tour = Tour(
    id: _tourId,
    name: '2026 Türkiye Satranç Şampiyonası (Turkish Championship)',
    slug: '2026-turkiye-satranc-sampiyonas-turkish-championship',
    info: TourInfo(format: '26-player Knockout'),
    createdAt: DateTime.utc(2026, 12, 4),
    url: 'https://lichess.org/broadcast/$_tourId',
    tier: 1,
    dates: [DateTime.utc(2026, 12, 4), DateTime.utc(2026, 12, 13)],
    players: const [],
    groupBroadcastId: '2026_t_rkiye_satran_ampiyonas_turkish_championship',
  );
  return buildKnockoutBracket(
    selectedTour: tour,
    siblingTours: const [],
    roundsByTourId: {_tourId: _rounds()},
    gamesByTourId: {
      _tourId:
          games ??
          [
            ..._quarterfinalGames(),
            ..._semifinalGames(),
            ..._finalsGames(),
            ..._earlyStageGames(),
          ],
    },
    now: DateTime.utc(2026, 12, 13, 15),
  );
}

KnockoutStage _stage(KnockoutBracket bracket, String label) =>
    bracket.stages.singleWhere((stage) => stage.label == label);

/// The tour's 19 rounds as stored (ids, names, slugs, start times).
List<Round> _rounds() {
  Round round(String id, String name, DateTime? startsAt) => Round(
    id: id,
    slug: _slugOf(name),
    tourId: _tourId,
    tourSlug: _tourId,
    name: name,
    createdAt: startsAt ?? DateTime.utc(1970),
    startsAt: startsAt,
    url: 'https://lichess.org/broadcast/$_tourId/${_slugOf(name)}/$id',
  );
  DateTime at(int day, int hour, [int minute = 0]) =>
      DateTime.utc(2026, 12, day, hour, minute);
  return [
    round('3n3ANiqG', 'Armageddon', null),
    round('dbi96OTz', 'Tiebreak 2 | Game 2', null),
    round('RZiWkgBu', 'Tiebreak 2 | Game 1', null),
    round('Z46UuhvY', 'Tiebreak 1 | Game 2', null),
    round('4QOOC8mL', 'Round 1 | Game 1', at(4, 11, 15)),
    round('6OjeXxtw', 'Round 1 | Game 2', at(5, 11, 15)),
    round('XMFH3MHF', 'Round 1 | Eşitlik Bozma Maçları', at(5, 16)),
    round('RWUTa6AA', 'Round of 16 | Game 1', at(6, 11, 15)),
    round('1j5vkGZF', 'Round of 16 | Game 2', at(7, 11, 30)),
    round('Btoj7Up4', 'Round of 16 | Eşitlik Bozma Maçları', at(7, 16)),
    round('QYoa0FSo', 'Quarterfinals | Game 1', at(8, 11, 15)),
    round('saTlFvYp', 'Quarterfinals | Game 2', at(9, 11, 15)),
    round('TRHGyF8u', 'Quarterfinals | Eşitlik Bozma Maçları', at(9, 16)),
    round('ghdYsx4p', 'Semifinals | Game 1', at(10, 11, 15)),
    round('Bu283Lwp', 'Semifinals | Game 2', at(11, 11, 15)),
    round('Y160LFZj', 'Semifinals | Eşitlik Bozma Maçları', at(11, 16)),
    round('ijtkAvJF', 'Finals | Game 1', at(12, 11, 15)),
    round('oBTBMK8V', 'Finals | Game 2', at(13, 11, 15)),
    round('i6JHt6rW', 'Finals | Eşitlik Bozma Maçları', at(13, 16)),
  ];
}

String _slugOf(String name) => name
    .toLowerCase()
    .replaceAll('ş', 's')
    .replaceAll('ç', 'c')
    .replaceAll('ı', '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

const _sanal = ('Sanal, Vahap', 6300545);
const _bicer = ('Bicer, Atakan Mert', 34560645);
const _tarhan = ('Tarhan, Adar', 34544712);
const _kuru = ('Kuru, Atilla', 51607948);

/// Finals as stored: Game 1 (Dec 12) both drawn, Game 2 (Dec 13) decisive.
List<Games> _finalsGames() => [
  _g('f-g1-b1', 'ijtkAvJF', 1, _sanal, _tarhan, '1/2-1/2', '29.1', 12, 13),
  _g('f-g1-b2', 'ijtkAvJF', 2, _kuru, _bicer, '1/2-1/2', '29.2', 12, 14),
  _g('f-g2-b1', 'oBTBMK8V', 1, _tarhan, _sanal, '1-0', '30.1', 13, 14),
  _g('f-g2-b2', 'oBTBMK8V', 2, _bicer, _kuru, '0-1', '30.2', 13, 14),
];

/// Semifinals as stored: Tarhan–Kuru went to five Eşitlik Bozma games in one
/// round.
List<Games> _semifinalGames() => [
  _g('sf-g1-b1', 'ghdYsx4p', 1, _sanal, _bicer, '1-0', '22.1', 10, 14),
  _g('sf-g1-b2', 'ghdYsx4p', 2, _tarhan, _kuru, '1/2-1/2', '22.2', 10, 12),
  _g('sf-g2-b1', 'Bu283Lwp', 1, _bicer, _sanal, '0-1', '23.1', 11, 16),
  _g('sf-g2-b2', 'Bu283Lwp', 2, _kuru, _tarhan, '1/2-1/2', '23.2', 11, 13),
  _g('sf-tb1', 'Y160LFZj', 1, _tarhan, _kuru, '1/2-1/2', '24.1', 11, 16, 16),
  _g('sf-tb2', 'Y160LFZj', 2, _kuru, _tarhan, '1/2-1/2', '25.1', 11, 16, 46),
  _g('sf-tb3', 'Y160LFZj', 3, _tarhan, _kuru, '1-0', '26.1', 11, 17, 9),
  _g('sf-tb4', 'Y160LFZj', 4, _kuru, _tarhan, '1-0', '27.1', 11, 17, 31),
  _g('sf-tb5', 'Y160LFZj', 5, _kuru, _tarhan, '1/2-1/2', '28.1', 11, 17, 47),
];

const _yildiz = ('Yildiz, Talat', 34507400);
const _haznedaroglu = ('Haznedaroglu, Kivanc', 6300634);

/// Production rows of Round 1 board 8 (6 games, 3–3) and the round-of-16
/// match it fed (Tarhan won the sixth game).
List<Games> _yildizHaznedarogluGames() => [
  _g('TFMsKrDV', '4QOOC8mL', 8, _yildiz, _haznedaroglu, '1-0', '1.8', 4, 15),
  _g('DJoYdKZg', '6OjeXxtw', 8, _haznedaroglu, _yildiz, '1-0', '2.8', 5, 14),
  _g('NDhNjep0', 'XMFH3MHF', 2, _yildiz, _haznedaroglu, '1-0', '3.2', 5, 18),
  _g('Cz8tLcdg', 'XMFH3MHF', 5, _haznedaroglu, _yildiz, '1-0', '4.2', 5, 18),
  _g('Ts89yMUC', 'XMFH3MHF', 8, _yildiz, _haznedaroglu, '0-1', '5.2', 5, 18),
  _g('afuZvXEF', 'XMFH3MHF', 10, _yildiz, _haznedaroglu, '1-0', '7.1', 5, 18),
  _g(
    'v2gghbwP',
    'RWUTa6AA',
    3,
    _tarhan,
    _haznedaroglu,
    '1/2-1/2',
    '8.3',
    6,
    14,
  ),
  _g(
    'jIGwSX7L',
    '1j5vkGZF',
    3,
    _haznedaroglu,
    _tarhan,
    '1/2-1/2',
    '9.3',
    7,
    13,
  ),
  _g(
    'WiEgNtlT',
    'Btoj7Up4',
    1,
    _tarhan,
    _haznedaroglu,
    '1/2-1/2',
    '10.1',
    7,
    16,
  ),
  _g(
    '5BYlELsf',
    'Btoj7Up4',
    5,
    _haznedaroglu,
    _tarhan,
    '1/2-1/2',
    '11.1',
    7,
    17,
  ),
  _g('GeeG2i9A', 'Btoj7Up4', 9, _tarhan, _haznedaroglu, '1-0', '12.1', 7, 18),
  _g('Qu5Pnaxl', 'Btoj7Up4', 10, _haznedaroglu, _tarhan, '0-1', '13.1', 7, 18),
];

const _sevenA = ('Seven, A', 900001);
const _sevenB = ('Seven, B', 900002);
const _sevenC = ('Seven, C', 900003);
const _sevenD = ('Seven, D', 900004);

/// Quarterfinals that feed the semifinals above, listed so their board order
/// is the reverse of the semifinal they feed.
List<Games> _quarterfinalGames() => [
  _g('qf-1', 'QYoa0FSo', 1, _kuru, _sevenA, '1-0', '16.1', 8, 14),
  _g('qf-2', 'QYoa0FSo', 2, _tarhan, _sevenB, '1-0', '16.2', 8, 14),
  _g('qf-3', 'QYoa0FSo', 3, _bicer, _sevenC, '1-0', '16.3', 8, 14),
  _g('qf-4', 'QYoa0FSo', 4, _sanal, _sevenD, '1-0', '16.4', 8, 14),
];

/// One game per early-stage match, so the first two columns carry routes:
/// Round 1 lists its boards in the opposite order of the round of 16 they
/// feed, the shape that crossed every connector.
List<Games> _earlyStageGames() {
  final r16Players = [_kuru, _sevenA, _tarhan, _sevenB, _bicer, _sevenC];
  final games = <Games>[];
  for (var index = 0; index < r16Players.length; index++) {
    final player = r16Players[index];
    final opponent = ('R16 opponent $index', 910000 + index);
    games.add(
      _g(
        'r16-$index',
        'RWUTa6AA',
        index + 1,
        player,
        opponent,
        '1-0',
        '10.1',
        6,
        14,
      ),
    );
    // Each round-of-16 opponent came through Round 1; Round 1's boards run
    // the other way.
    games.add(
      _g(
        'r1-$index',
        '4QOOC8mL',
        r16Players.length - index,
        opponent,
        ('R1 opponent $index', 920000 + index),
        '1-0',
        '1.1',
        4,
        14,
      ),
    );
  }
  return games;
}

Games _g(
  String id,
  String roundId,
  int board,
  (String, int) white,
  (String, int) black,
  String status,
  String roundTag,
  int day,
  int hour, [
  int minute = 0,
]) => Games(
  id: id,
  roundId: roundId,
  roundSlug: _slugOf(_rounds().firstWhere((round) => round.id == roundId).name),
  tourId: _tourId,
  tourSlug: _tourId,
  players: [_player(white), _player(black)],
  status: status,
  boardNr: board,
  lastMove: 'e2e4',
  lastMoveTime: DateTime.utc(2026, 12, day, hour, minute),
  pgn: '[Round "$roundTag"]\n\n1. e4 *',
);

Player _player((String, int) player) => Player(
  name: player.$1,
  title: 'GM',
  rating: 2500,
  fideId: player.$2,
  fed: 'TUR',
  clock: 0,
  team: '',
);
