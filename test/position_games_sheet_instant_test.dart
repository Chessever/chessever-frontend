import 'package:chessever2/screens/gamebase/widgets/position_games_sheet.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(String id) => <String, dynamic>{
  'id': id,
  'white': 'White $id',
  'black': 'Black $id',
  'result': '1-0',
  'whiteElo': 2700,
  'blackElo': 2650,
  'date': '2024-05-12',
};

void main() {
  group('resolveGamebaseBoardGames', () {
    GamesTourModel game(String id) => mapGamebasePreviewToTourModel(_row(id));

    test('finds the tapped game after the list moved under it', () {
      final a = game('a');
      final b = game('b');
      final inserted = game('new');
      // The tap saw `a` at index 0; the list now starts with a new game.
      final (games, index) = resolveGamebaseBoardGames(
        games: [inserted, a, b],
        game: a,
        currentIndex: 0,
        pgn: 'pgn',
      );
      expect(index, 1);
      expect(games[index].gameId, 'a');
      expect(games[index].pgn, 'pgn');
      expect(games[0].pgn, isNull);
    });

    test('falls back to the id, then to the tapped game alone', () {
      final a = game('a');
      final (byId, byIdIndex) = resolveGamebaseBoardGames(
        games: [game('x'), game('a')],
        game: a,
        currentIndex: 0,
        pgn: null,
      );
      expect(byId[byIdIndex].gameId, 'a');

      final (alone, aloneIndex) = resolveGamebaseBoardGames(
        games: [game('x'), game('y')],
        game: a,
        currentIndex: 1,
        pgn: null,
      );
      expect(alone.map((g) => g.gameId), ['a']);
      expect(aloneIndex, 0);
    });
  });
}
