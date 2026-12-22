import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/tour_detail/bracket/views/knockout_bracket_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('malformed selected leg cannot resolve to a later valid game', () {
    final malformed = Games(
      id: 'malformed',
      roundId: 'round',
      roundSlug: 'round',
      tourId: 'tour',
      tourSlug: 'tour',
      players: const [],
      status: '*',
    );
    final valid = Games(
      id: 'valid',
      roundId: 'round',
      roundSlug: 'round',
      tourId: 'tour',
      tourSlug: 'tour',
      players: [_player('Alpha'), _player('Beta')],
      status: '1-0',
      lastMove: 'e2e4',
    );

    final malformedSelection = bracketNavigationSelection(
      games: [malformed, valid],
      selectedGameId: malformed.id,
    );
    expect(malformedSelection.games.map((game) => game.gameId), ['valid']);
    expect(malformedSelection.selectedIndex, -1);

    final validSelection = bracketNavigationSelection(
      games: [malformed, valid],
      selectedGameId: valid.id,
    );
    expect(validSelection.selectedIndex, 0);
  });
}

Player _player(String name) => Player(
  name: name,
  title: 'GM',
  rating: 2700,
  fideId: 0,
  fed: '',
  clock: 0,
  team: '',
);
