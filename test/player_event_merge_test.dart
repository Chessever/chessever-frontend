import 'package:chessever2/repository/supabase/player_trophies/player_trophies.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('mergePlayerEventsByCanonical', () {
    test('collapses source variants that resolve to one event card', () {
      final merged = mergePlayerEventsByCanonical([
        PlayerEventData(
          tourId: '2026 Titled Tuesday Blitz July 28 Early',
          tourName: '2026 Titled Tuesday Blitz July 28 Early',
          canonicalKey: 'chesscom:titled-tuesday-early:2026-07-28',
          gamesPlayed: 11,
          score: 8.5,
          startDate: DateTime.utc(2026, 7, 28, 15),
          endDate: DateTime.utc(2026, 7, 28, 18),
        ),
        PlayerEventData(
          tourId: 'Titled Tuesday Late Jul 28 2026',
          tourName: 'Titled Tuesday Late Jul 28 2026',
          canonicalKey: 'chesscom:titled-tuesday-late:2026-07-28',
          gamesPlayed: 4,
          score: 2,
          startDate: DateTime.utc(2026, 7, 28, 20),
          endDate: DateTime.utc(2026, 7, 28, 21),
        ),
      ]);

      expect(merged, hasLength(1));
      expect(merged.single.gamesPlayed, 15);
      expect(merged.single.score, 10.5);
      expect(merged.single.startDate, DateTime.utc(2026, 7, 28, 15));
      expect(merged.single.endDate, DateTime.utc(2026, 7, 28, 21));
    });

    test('keeps unrelated dated events separate', () {
      final merged = mergePlayerEventsByCanonical([
        const PlayerEventData(
          tourId: 'Titled Tuesday July 28 2026',
          tourName: 'Titled Tuesday July 28 2026',
          gamesPlayed: 11,
        ),
        const PlayerEventData(
          tourId: 'Titled Tuesday July 14 2026',
          tourName: 'Titled Tuesday July 14 2026',
          gamesPlayed: 8,
        ),
      ]);

      expect(merged, hasLength(2));
    });

    test('does not confuse an opaque canonical key with another title', () {
      final merged = mergePlayerEventsByCanonical([
        const PlayerEventData(
          tourId: 'First Invitational',
          tourName: 'First Invitational',
          canonicalKey: 'second-invitational',
          gamesPlayed: 5,
        ),
        const PlayerEventData(
          tourId: 'Second Invitational',
          tourName: 'Second Invitational',
          canonicalKey: 'different-source-key',
          gamesPlayed: 7,
        ),
      ]);

      expect(merged, hasLength(2));
    });
  });

  group('PlayerTrophyShelf.fromJson', () {
    test('reads the public shelf shape and keeps only https links', () {
      final shelf = PlayerTrophyShelf.fromJson({
        'version': 1,
        'fideId': 1503014,
        'counts': {'cups': 2, 'gold': 2, 'silver': 1, 'bronze': 0},
        'trophies': [
          {
            'id': 't1',
            'kind': 'cup',
            'tier': 'gold',
            'place': 1,
            'title': 'London Chess Classic 2026',
            'section': 'Open',
            'eventDate': '2026-12-06',
            'timeControl': 'rapid',
            'score': '9/10',
            'players': 786,
            'featured': true,
            'artUrl': 'http://insecure.example/cup.json',
            'event': {
              'broadcastId': 'broadcast-1',
              'tourId': null,
              'url': 'https://example.com/event',
            },
          },
          {
            'id': 't2',
            'kind': 'medal',
            'tier': 'silver',
            'title': 'Open A',
            'event': {'url': 'https://example.com/medal'},
          },
        ],
      });

      expect(shelf.fideId, 1503014);
      expect(shelf.countLabel, '2 cups, 1 medal');
      expect(shelf.trophies, hasLength(2));
      final cup = shelf.trophies.first;
      expect(cup.placeLabel, 'Winner');
      expect(cup.yearLabel, '2026');
      expect(cup.eventDate, DateTime(2026, 12, 6));
      expect(cup.event.broadcastId, 'broadcast-1');
      expect(cup.event.url, 'https://example.com/event');
      expect(cup.artUrl, isNull);
      expect(cup.canOpenEvent, isTrue);
      expect(cup.assetPath, 'assets/lottie/trophies/cup-gold.json');
      expect(shelf.trophies.last.placeLabel, '2nd place');
    });

    test('skips unknown kinds, tiers and broken fields without crashing', () {
      final shelf = PlayerTrophyShelf.fromJson({
        'fideId': 7,
        'counts': {'cups': 0, 'gold': 0, 'silver': 0, 'bronze': 0},
        'trophies': [
          'not a map',
          {'id': 'a', 'kind': 'plate', 'tier': 'gold', 'title': 'Unknown'},
          {'id': 'b', 'kind': 'cup', 'tier': 'platinum', 'title': 'Unknown'},
          {'id': 'c', 'kind': 'cup', 'tier': 'gold'},
          {
            'id': 'd',
            'kind': 'cup',
            'tier': 'gold',
            'place': '1',
            'players': '42',
            'title': 'Keep me',
            'event': {'url': 'javascript:alert(1)'},
          },
        ],
      });

      expect(shelf.trophies, hasLength(1));
      final kept = shelf.trophies.single;
      expect(kept.title, 'Keep me');
      expect(kept.place, 1);
      expect(kept.players, 42);
      expect(kept.event.url, isNull);
      expect(kept.canOpenEvent, isFalse);
      expect(shelf.countLabel, '1 cup');
      expect(
        PlayerTrophyShelf.fromJson('not json', fideIdFallback: 9).isEmpty,
        isTrue,
      );
      expect(PlayerTrophyShelf.fromJson(null, fideIdFallback: 9).fideId, 9);
    });
  });
}
