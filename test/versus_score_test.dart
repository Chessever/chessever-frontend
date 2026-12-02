import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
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
    expect(versusPoints(score.total.aPoints), '2½');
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
    expect(versusPoints(0.5), '½');
    expect(versusPoints(3), '3');
    expect(versusPoints(5.5), '5½');
  });
}
