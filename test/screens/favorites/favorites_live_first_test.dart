import 'package:chessever2/screens/favorites/tabs/favorites_games_tab.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('groupFavoriteGamesByDay', () {
    final now = DateTime.utc(2026, 11, 17, 15);
    final today = DateTime.utc(2026, 11, 17);
    final yesterday = DateTime.utc(2026, 11, 16);
    final games = [
      _game('t-done', status: GameStatus.draw, gameDay: today),
      _game('y-done', status: GameStatus.blackWins, gameDay: yesterday),
      _game(
        't-live',
        status: GameStatus.ongoing,
        gameDay: today,
        lastMoveTime: now,
      ),
      _game('t-done-2', status: GameStatus.whiteWins, gameDay: today),
      _game('undated', status: GameStatus.draw),
    ];

    test('keeps the server order inside each day when off', () {
      final grouped = groupFavoriteGamesByDay(games, now: now);
      expect(grouped.keys, ['2026-11-17', '2026-11-16', '0000-00-00']);
      expect(_ids(grouped['2026-11-17']!), ['t-done', 't-live', 't-done-2']);
    });

    test('brings live games to the top of their day when on', () {
      final grouped = groupFavoriteGamesByDay(games, liveFirst: true, now: now);
      expect(grouped.keys, ['2026-11-17', '2026-11-16', '0000-00-00']);
      expect(_ids(grouped['2026-11-17']!), ['t-live', 't-done', 't-done-2']);
      expect(_ids(grouped['2026-11-16']!), ['y-done']);
      expect(_ids(grouped['0000-00-00']!), ['undated']);
    });
  });

  test('a game stands under the day the reader saw it', () {
    // The server files both under the UTC day of their last move.
    final games = [
      _game(
        'evening in Chicago',
        status: GameStatus.ongoing,
        gameDay: DateTime(2027),
        lastMoveTime: DateTime.utc(2027, 1, 1, 2, 10),
      ),
      _game(
        'night in Istanbul',
        status: GameStatus.draw,
        gameDay: DateTime(2026, 12, 31),
        lastMoveTime: DateTime.utc(2026, 12, 31, 22, 30),
      ),
      // No move has a time: a date is the same date everywhere.
      _game(
        'date only',
        status: GameStatus.draw,
        gameDay: DateTime(2026, 12, 30),
        lastMoveTime: DateTime(2026, 12, 30),
      ),
      // A day corrected by hand.
      _game(
        'by hand',
        status: GameStatus.draw,
        gameDay: DateTime(2026, 12, 20),
        lastMoveTime: DateTime.utc(2026, 12, 31, 12),
      ),
    ];
    Map<String, List<String>> at(int hours) => {
      for (final MapEntry(:key, :value) in groupFavoriteGamesByDay(
        games,
        local: (time) => time.toUtc().add(Duration(hours: hours)),
      ).entries)
        key: _ids(value),
    };
    expect(at(-6), {
      '2026-12-31': ['evening in Chicago', 'night in Istanbul'],
      '2026-12-30': ['date only'],
      '2026-12-20': ['by hand'],
    });
    expect(at(3), {
      '2027-01-01': ['evening in Chicago', 'night in Istanbul'],
      '2026-12-30': ['date only'],
      '2026-12-20': ['by hand'],
    });
  });

  group('groupFavoriteGamesByDay with the server\'s live set', () {
    final now = DateTime.utc(2026, 11, 17, 15);
    final today = DateTime.utc(2026, 11, 17);
    final yesterday = DateTime.utc(2026, 11, 16);
    final games = [
      _game('t-done', status: GameStatus.draw, gameDay: today),
      // Filed under yesterday (the round began before midnight), in play.
      _game('y-live', status: GameStatus.ongoing, gameDay: yesterday),
      _game('y-done', status: GameStatus.blackWins, gameDay: yesterday),
      // Its row reads in play, but the server has no such game in play.
      _game(
        't-shell',
        status: GameStatus.ongoing,
        gameDay: today,
        lastMoveTime: now,
      ),
    ];

    test('every game in play leads today, whatever day it is filed under', () {
      final grouped = groupFavoriteGamesByDay(
        games,
        liveFirst: true,
        liveIds: const {'y-live'},
        now: now,
      );
      expect(grouped.keys, ['2026-11-17', '2026-11-16']);
      expect(_ids(grouped['2026-11-17']!), ['y-live', 't-done', 't-shell']);
      expect(_ids(grouped['2026-11-16']!), ['y-done']);
    });

    test('a day ahead of today keeps the live games on top', () {
      final tomorrow = DateTime.utc(2026, 11, 18);
      final grouped = groupFavoriteGamesByDay(
        [...games, _game('ahead', status: GameStatus.draw, gameDay: tomorrow)],
        liveFirst: true,
        liveIds: const {'y-live'},
        now: now,
      );
      expect(grouped.keys.first, '2026-11-18');
      expect(_ids(grouped['2026-11-18']!), ['y-live', 'ahead']);
    });

    test('off, the server\'s set changes nothing', () {
      final grouped = groupFavoriteGamesByDay(
        games,
        liveIds: const {'y-live'},
        now: now,
      );
      expect(_ids(grouped['2026-11-17']!), ['t-done', 't-shell']);
      expect(_ids(grouped['2026-11-16']!), ['y-live', 'y-done']);
    });
  });

  // Last: the app's own type stays loaded for the rest of the file.
}

List<String> _ids(List<GamesTourModel> games) => [
  for (final game in games) game.gameId,
];

GamesTourModel _game(
  String id, {
  required GameStatus status,
  DateTime? gameDay,
  DateTime? lastMoveTime,
}) {
  return GamesTourModel(
    gameId: id,
    whitePlayer: _player('White'),
    blackPlayer: _player('Black'),
    whiteTimeDisplay: '10:00',
    blackTimeDisplay: '10:00',
    whiteClockCentiseconds: 60000,
    blackClockCentiseconds: 60000,
    whiteClockSeconds: 600,
    blackClockSeconds: 600,
    gameStatus: status,
    roundId: 'round-1',
    tourId: 'tour-1',
    gameDay: gameDay,
    lastMoveTime: lastMoveTime,
    lastMove: lastMoveTime == null ? null : 'e4',
  );
}

PlayerCard _player(String name) {
  return PlayerCard(
    name: name,
    federation: 'USA',
    title: '',
    rating: 2500,
    countryCode: 'USA',
    team: null,
  );
}
