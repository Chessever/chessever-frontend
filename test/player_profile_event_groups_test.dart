import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/player_profile/utils/player_profile_event_groups.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'canonical event IDs merge rounds but keep similarly named editions separate',
    () {
      final groups = groupPlayerArchiveGames([
        game(1, eventId: 'edition-2', eventName: 'World Cup', event: 'Round 2'),
        game(2, eventId: 'edition-2', eventName: 'World Cup', event: 'Round 1'),
        game(3, eventId: 'edition-1', eventName: 'World Cup', event: 'Round 1'),
      ]);
      expect(groups.tournaments.map((group) => group.games.length), [2, 1]);
      expect(groups.tournaments.map((group) => group.title), [
        'World Cup',
        'World Cup',
      ]);
      expect(groups.playDays, isEmpty);
    },
  );

  test(
    'only named online tournaments are events; ordinary games form play days',
    () {
      final day = DateTime.utc(2026, 10, 4);
      final groups = groupPlayerArchiveGames([
        game(
          1,
          source: PrepSource.lichess,
          date: day,
          event: 'Rated blitz game',
        ),
        game(2, source: PrepSource.chesscom, date: day, event: 'Live Chess'),
        game(3, source: PrepSource.chesscom, event: 'Daily Chess'),
        game(
          4,
          source: PrepSource.lichess,
          date: day,
          event: 'Autumn Arena https://lichess.org/tournament/AbCd1234',
        ),
        game(
          5,
          source: PrepSource.lichess,
          date: day.add(const Duration(days: 1)),
          event: 'Autumn Arena',
          site: 'https://lichess.org/tournament/AbCd1234',
        ),
        game(
          6,
          source: PrepSource.lichess,
          date: day,
          event:
              'Rated Blitz tournament https://lichess.org/tournament/Other123',
        ),
      ]);
      final tournament = groups.tournaments.single;
      expect(tournament.title, 'Autumn Arena');
      expect(tournament.games.map((g) => g.index), unorderedEquals([4, 5]));
      expect(
        groups.playDays.single.games.map((g) => g.index),
        unorderedEquals([1, 2, 6]),
      );
      expect(groups.undatedOnline.single.index, 3);
    },
  );

  test(
    'PGN edition date groups multi-day tournaments without merging repeated editions',
    () {
      final date = DateTime(2026, 10, 4);
      final earlier = DateTime(2025, 10, 4);
      final groups = groupPlayerArchiveGames([
        game(1, event: 'City Open', eventDate: date, date: date),
        game(
          2,
          event: 'City Open',
          eventDate: date,
          date: date.add(const Duration(days: 1)),
        ),
        game(3, event: 'City Open', eventDate: earlier, date: earlier),
        game(4, event: '?'),
        game(5, event: 'Round 1: A - B'),
      ]);
      expect(groups.tournaments.map((group) => group.games.length), [2, 1]);
      expect(groups.unidentified.map((g) => g.index), [4, 5]);
    },
  );
  test('an edition year in the imported title can identify multiple days', () {
    final groups = groupPlayerArchiveGames([
      game(1, event: 'City Open 2026', date: DateTime.utc(2026, 10, 4)),
      game(2, event: 'City Open 2026', date: DateTime.utc(2026, 10, 3)),
      game(3, event: 'City Open 2025', date: DateTime.utc(2025, 10, 4)),
    ]);
    expect(groups.tournaments.map((group) => group.games.length), [2, 1]);
  });
}

PrepGame game(
  int index, {
  PrepSource source = PrepSource.manual,
  String? event,
  String? eventId,
  String? eventName,
  String? site,
  DateTime? eventDate,
  DateTime? date,
}) => PrepGame(
  index: index,
  source: source,
  white: 'A',
  black: 'B',
  result: '1-0',
  plies: 20,
  event: event,
  eventId: eventId,
  eventName: eventName,
  eventDate: eventDate,
  site: site,
  date: date,
);
