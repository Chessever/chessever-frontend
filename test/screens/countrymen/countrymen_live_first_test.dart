import 'package:chessever2/screens/countrymen/tabs/countrymen_games_tab.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

GamesTourModel _game(
  String id, {
  required DateTime lastMoveTime,
  bool ongoing = false,
}) {
  PlayerCard card(String name) => PlayerCard(
    name: name,
    federation: 'NOR',
    title: '',
    rating: 2500,
    countryCode: 'NO',
    team: null,
  );
  return GamesTourModel(
    gameId: id,
    whitePlayer: card('White $id'),
    blackPlayer: card('Black $id'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: ongoing ? GameStatus.ongoing : GameStatus.draw,
    tourId: 'tour',
    roundId: 'round',
    // A game in play has a move; a 0-move shell never is.
    lastMove: ongoing ? 'e2e4' : null,
    lastMoveTime: lastMoveTime,
  );
}

void main() {
  // In the app's type, not the stock test font: that draws every glyph a
  // full em wide, so Cancel's word would take half again the room a phone
  // gives it and the field's share would be measured short.

  group('groupCountrymenGamesByDay', () {
    // Local noon-ish times, seconds apart, so the local day and the UTC day
    // agree for every game of a bucket in any time zone.
    final now = DateTime(2026, 11, 17, 11, 0, 10);
    final today = DateTime(2026, 11, 17, 11);
    final yesterday = DateTime(2026, 11, 16, 11);

    final games = [
      _game('a', lastMoveTime: today),
      _game(
        'b',
        lastMoveTime: today.add(const Duration(seconds: 1)),
        ongoing: true,
      ),
      _game('c', lastMoveTime: today.add(const Duration(seconds: 2))),
      _game(
        'd',
        lastMoveTime: today.add(const Duration(seconds: 3)),
        ongoing: true,
      ),
      // Marked ongoing but its last move was yesterday: not live.
      _game('e', lastMoveTime: yesterday, ongoing: true),
      _game('f', lastMoveTime: yesterday.add(const Duration(seconds: 1))),
    ];

    List<List<String>> ids(Map<String, List<GamesTourModel>> grouped) => [
      for (final day in grouped.values) [for (final g in day) g.gameId],
    ];

    test('keeps the provider order when Live first is off', () {
      final grouped = groupCountrymenGamesByDay(games, now: now);
      expect(ids(grouped), [
        ['a', 'b', 'c', 'd'],
        ['e', 'f'],
      ]);
    });

    test('puts each day\'s live games first when Live first is on', () {
      final grouped = groupCountrymenGamesByDay(
        games,
        liveFirst: true,
        now: now,
      );
      expect(ids(grouped), [
        ['b', 'd', 'a', 'c'],
        ['e', 'f'],
      ]);
      // Days stay newest first.
      expect(grouped.keys.first.compareTo(grouped.keys.last), greaterThan(0));
    });

    test('with the server\'s set, every game in play leads today', () {
      final grouped = groupCountrymenGamesByDay(
        games,
        liveFirst: true,
        // 'e' is in play after midnight; 'b' has finished by the server.
        liveIds: const {'d', 'e'},
        now: now,
      );
      expect(ids(grouped), [
        ['d', 'e', 'a', 'b', 'c'],
        ['f'],
      ]);
    });
  });
}
