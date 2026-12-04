import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerCard _player(int fideId, String fed) => PlayerCard(
  name: 'P$fideId',
  federation: fed,
  title: 'GM',
  rating: 2700,
  countryCode: fed,
  team: null,
  fideId: fideId,
);

const _played =
    'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';

GamesTourModel _game(
  String id, {
  required PlayerCard white,
  required PlayerCard black,
  required GameStatus status,
  String? fen = _played,
  String? lastMove = 'b8c6',
  String? timeControl = 'standard',
}) => GamesTourModel(
  gameId: id,
  whitePlayer: white,
  blackPlayer: black,
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: status,
  roundId: 'r',
  tourId: 't',
  fen: fen,
  lastMove: lastMove,
  timeControl: timeControl,
);

void main() {
  archiveFixture();
  formatRules();
  final carlsen = _player(1503014, 'NOR');
  final caruana = _player(2020009, 'USA');
  final pair = VersusPair(
    const VersusSide.player(fideId: 1503014, name: 'Carlsen, Magnus'),
    const VersusSide.player(fideId: 2020009, name: 'Caruana, Fabiano'),
  );

  test('scores from side A, by colour and by FIDE list', () {
    final score = VersusScore.of(pair, [
      _game('1', white: carlsen, black: caruana, status: GameStatus.whiteWins),
      _game('2', white: caruana, black: carlsen, status: GameStatus.whiteWins),
      _game('3', white: caruana, black: carlsen, status: GameStatus.draw),
      _game(
        '4',
        white: carlsen,
        black: caruana,
        status: GameStatus.blackWins,
        timeControl: 'blitz',
      ),
      _game('5', white: caruana, black: carlsen, status: GameStatus.blackWins),
    ]);
    expect(score.total.aWins, 2);
    expect(score.total.draws, 1);
    expect(score.total.bWins, 2);
    expect(score.total.aPoints, 2.5);
    expect(versusPoints(score.total.aPoints), '2.5');
    expect(score.aAsWhite.aWins, 1);
    expect(score.aAsWhite.bWins, 1);
    expect(score.aAsBlack.aWins, 1);
    expect(score.aAsBlack.draws, 1);
    expect(score.aAsBlack.bWins, 1);
    expect(score.byPool['blitz']?.games, 1);
    expect(score.byPool['standard']?.games, 4);
  });

  test('games in play, forfeits and no-move results are not scored', () {
    final score = VersusScore.of(pair, [
      _game('live', white: carlsen, black: caruana, status: GameStatus.ongoing),
      _game(
        'forfeit',
        white: carlsen,
        black: caruana,
        status: GameStatus.whiteWins,
        fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        lastMove: null,
      ),
      _game('ok', white: carlsen, black: caruana, status: GameStatus.draw),
      // The same row twice counts once.
      _game('ok', white: carlsen, black: caruana, status: GameStatus.draw),
    ]);
    expect(score.total.games, 1);
    expect(score.counted, {'ok'});
  });

  test('countries: a board between countrymen is not scored', () {
    final norway = _player(1, 'NOR');
    final usa = _player(2, 'USA');
    final otherNorway = _player(3, 'NOR');
    final countries = VersusPair(
      VersusSide.country('nor'),
      VersusSide.country('USA'),
    );
    final score = VersusScore.of(countries, [
      _game('1', white: usa, black: norway, status: GameStatus.blackWins),
      _game('2', white: norway, black: otherNorway, status: GameStatus.draw),
    ]);
    expect(score.total.aWins, 1);
    expect(score.total.games, 1);
  });

  test('half points are written as chess writes them', () {
    expect(versusPoints(0), '0');
    expect(versusPoints(0.5), '0.5');
    expect(versusPoints(3), '3');
    expect(versusPoints(5.5), '5.5');
  });
}

/// Carlsen vs Caruana as the archive held it on 2 Dec 2026: 245 games. The
/// archive's own buckets said 114 classical, Chess960 and rapid events
/// included; over the board, standard chess only, they have 61.
void archiveFixture() {
  group('Carlsen vs Caruana in the archive', () {
    final rows =
        (jsonDecode(
                  File(
                    'test/fixtures/versus_carlsen_caruana_archive.json',
                  ).readAsStringSync(),
                )
                as List)
            .cast<Map<String, dynamic>>();
    final games = versusArchiveGames(rows);
    final score = versusScoreOfArchive(games);

    String record(VersusTally? t) => '+${t?.aWins} =${t?.draws} -${t?.bWins}';

    test('every game, and the split by format', () {
      expect(score.total.games, 245);
      expect(record(score.total), '+112 =93 -40');
      expect(score.byPool['standard']?.games, 61);
      expect(record(score.byPool['standard']), '+15 =40 -6');
      expect(score.byPool.values.fold<int>(0, (n, t) => n + t.games), 245);
      expect(score.aAsWhite.games + score.aAsBlack.games, 245);
    });

    test('a Classical filter scores the 61 over the board', () {
      final classical = VersusNarrowing(
        filter: GameFilter(timeControl: GameTimeControlFilter.classical),
      );
      final narrowed = versusScoreOfArchive(games.where(classical.archive));
      expect(narrowed.total.games, 61);
    });

    test('a search narrows to the events it names', () {
      final wch = versusScoreOfArchive(
        games.where(
          VersusNarrowing(filter: GameFilter(), query: 'WCh 2018').archive,
        ),
      );
      expect(record(wch.total), '+3 =12 -0'); // with the rapid tiebreak
    });
  });
}

void formatRules() {
  test('archive formats from production event names', () {
    String f(String tc, String event, {bool online = false}) =>
        versusArchiveFormat(timeControl: tc, isOnline: online, event: event);
    // Chess960, whatever the bucket.
    expect(f('CLASSICAL', 'Freestyle Grand Slam KO'), 'freestyle');
    expect(f('CLASSICAL', 'World Fischer Random 2019'), 'freestyle');
    expect(
      f('CLASSICAL', 'Champ Showdown 9LX 2020', online: true),
      'freestyle',
    );
    expect(
      f('RAPID', 'FIDE Freestyle Chess World Championship KO'),
      'freestyle',
    );
    // Rapid events the archive called classical.
    expect(f('CLASSICAL', 'CCT Final KO 2023'), 'rapid');
    expect(f('CLASSICAL', 'Clutch Chess: Champions'), 'rapid');
    expect(f('CLASSICAL', 'Chessable Masters Final 8', online: true), 'rapid');
    expect(f('CLASSICAL', 'Carlsen Inv Prelim', online: true), 'rapid');
    // The archive's own faster buckets stand.
    expect(f('BLITZ', '12th Norway Armageddon'), 'blitz');
    expect(f('RAPID', 'WCh Rapid TB 2018'), 'rapid');
    // Classical stays classical.
    expect(f('CLASSICAL', 'WCh 2018'), 'standard');
    expect(f('CLASSICAL', 'Norway Chess 2025'), 'standard');
    expect(f('CLASSICAL', '82nd Tata Steel GpA'), 'standard');
  });
}
