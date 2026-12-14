// Regression: German 2nd Bundesliga North (tour CHQY9tmm) is a "12-team
// round-robin" whose games carry no team tags and whose rounds are named
// "Round 4". The Games tab grouped the whole round under one blank matchup
// card ("  8 VS 8  ") that merged two team matches into one score. Such a
// round now shows its boards without a matchup header.
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerCard _card(String name, String fed, String? team) => PlayerCard(
  name: name,
  federation: fed,
  title: '',
  rating: 2300,
  countryCode: fed,
  team: team,
);

GamesTourModel _game(int board, String white, String black, {String? team}) =>
    GamesTourModel(
      gameId: 'g$board',
      roundId: 'round-4',
      tourId: 'CHQY9tmm',
      whitePlayer: _card(white, 'GER', team),
      blackPlayer: _card(black, 'POL', team == null ? null : '$team II'),
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: GameStatus.ongoing,
      boardNr: board,
    );

void main() {
  test('a round with no team tags or pairing name has no named matchup', () {
    final games = [
      _game(2, 'Malek, Jan', 'Friedmann, Rafael'),
      _game(1, 'Vlachos, Anatole', 'Yuffa, Daniil'),
      _game(9, 'Fridman, Daniel', 'Tazbir, Marcin'),
    ];

    final grouped = groupTeamGamesByMatchup(
      selectedRoundId: 'round-4',
      games: games,
      fallbackMatchupTitle: pairingTitleFromRoundName('Round 4'),
    );

    expect(grouped.keys, ['']);
    expect(grouped['']!.map((m) => m.game.gameId), ['g2', 'g1', 'g9']);
    expect(isNamedTeamMatchup(grouped.keys.single), isFalse);
  });

  test('tagged rounds and pairing-named rounds keep their matchup header', () {
    final tagged = groupTeamGamesByMatchup(
      selectedRoundId: 'round-4',
      games: [_game(1, 'A', 'B', team: 'SK Kiel')],
    );
    expect(tagged.keys, ['SK Kiel vs SK Kiel II']);
    expect(isNamedTeamMatchup(tagged.keys.single), isTrue);

    final named = groupTeamGamesByMatchup(
      selectedRoundId: 'round-4',
      games: [_game(1, 'A', 'B')],
      fallbackMatchupTitle: pairingTitleFromRoundName('Kiel - Hamburg'),
    );
    expect(named.keys, ['Kiel vs Hamburg']);
    expect(isNamedTeamMatchup(named.keys.single), isTrue);
  });
}
