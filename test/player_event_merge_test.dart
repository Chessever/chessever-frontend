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

  group('PlayerTrophy sorting and filtering', () {
    PlayerTrophy trophy({
      required String id,
      PlayerTrophyKind kind = PlayerTrophyKind.medal,
      PlayerTrophyTier tier = PlayerTrophyTier.gold,
      required String title,
      DateTime? eventDate,
      bool featured = false,
      int? place,
    }) => PlayerTrophy(
      id: id,
      kind: kind,
      tier: tier,
      place: place,
      title: title,
      eventDate: eventDate,
      featured: featured,
    );

    test('orders newest-first with nulls last and deterministic ties', () {
      final shelf = PlayerTrophyShelf.fromJson({
        'fideId': 1503014,
        'trophies': [
          {
            'id': 'null-old',
            'kind': 'cup',
            'tier': 'gold',
            'title': 'Undated Cup',
          },
          {
            'id': 'older-gold',
            'kind': 'cup',
            'tier': 'gold',
            'title': 'Older Gold',
            'eventDate': '2025-05-01',
          },
          {
            'id': 'tie-bronze',
            'kind': 'medal',
            'tier': 'bronze',
            'title': 'Alpha',
            'eventDate': '2026-06-01',
          },
          {
            'id': 'tie-silver',
            'kind': 'medal',
            'tier': 'silver',
            'title': 'Alpha',
            'eventDate': '2026-06-01',
          },
          {
            'id': 'tie-gold-medal',
            'kind': 'medal',
            'tier': 'gold',
            'title': 'Alpha',
            'eventDate': '2026-06-01',
          },
          {
            'id': 'tie-gold-cup-b',
            'kind': 'cup',
            'tier': 'gold',
            'title': 'beta',
            'eventDate': '2026-06-01',
          },
          {
            'id': 'tie-gold-cup-a2',
            'kind': 'cup',
            'tier': 'gold',
            'title': 'Alpha',
            'eventDate': '2026-06-01',
          },
          {
            'id': 'tie-gold-cup-a1',
            'kind': 'cup',
            'tier': 'gold',
            'title': 'alpha',
            'eventDate': '2026-06-01',
          },
          {
            'id': 'newest-bronze',
            'kind': 'medal',
            'tier': 'bronze',
            'title': 'Newest',
            'eventDate': '2026-12-20',
          },
          {
            'id': 'featured-old',
            'kind': 'medal',
            'tier': 'silver',
            'title': 'Featured Old',
            'eventDate': '2020-01-01',
            'featured': true,
          },
        ],
      });

      expect(shelf.trophies.map((t) => t.id), [
        'featured-old',
        'newest-bronze',
        'tie-gold-cup-a2',
        'tie-gold-cup-a1',
        'tie-gold-cup-b',
        'tie-gold-medal',
        'tie-silver',
        'tie-bronze',
        'older-gold',
        'null-old',
      ]);

      final utcDate = trophy(
        id: 'utc',
        title: 'Z',
        eventDate: DateTime.utc(2026, 6, 1, 23, 59),
      );
      final localDate = trophy(
        id: 'local',
        title: 'A',
        eventDate: DateTime(2026, 6, 1, 0, 1),
      );
      expect(
        sortPlayerTrophies([utcDate, localDate]).map((t) => t.id),
        ['local', 'utc'],
      );
    });

    test('filters by tier while keeping newest-first order', () {
      final trophies = [
        trophy(
          id: 'g-old',
          kind: PlayerTrophyKind.cup,
          tier: PlayerTrophyTier.gold,
          title: 'Gold Old',
          eventDate: DateTime(2024, 1, 1),
        ),
        trophy(
          id: 's-new',
          kind: PlayerTrophyKind.medal,
          tier: PlayerTrophyTier.silver,
          title: 'Silver New',
          eventDate: DateTime(2026, 5, 1),
          place: 2,
        ),
        trophy(
          id: 'b-new',
          kind: PlayerTrophyKind.medal,
          tier: PlayerTrophyTier.bronze,
          title: 'Bronze New',
          eventDate: DateTime(2026, 4, 1),
          place: 3,
        ),
        trophy(
          id: 'g-new',
          kind: PlayerTrophyKind.cup,
          tier: PlayerTrophyTier.gold,
          title: 'Gold New',
          eventDate: DateTime(2026, 6, 1),
          place: 1,
        ),
      ];

      expect(
        filterPlayerTrophiesByTier(trophies, null).map((t) => t.id),
        ['g-new', 's-new', 'b-new', 'g-old'],
      );
      expect(
        filterPlayerTrophiesByTier(
          trophies,
          PlayerTrophyTier.gold,
        ).map((t) => t.id),
        ['g-new', 'g-old'],
      );
      expect(
        filterPlayerTrophiesByTier(
          trophies,
          PlayerTrophyTier.silver,
        ).map((t) => t.id),
        ['s-new'],
      );
      expect(
        filterPlayerTrophiesByTier(
          trophies,
          PlayerTrophyTier.bronze,
        ).map((t) => t.id),
        ['b-new'],
      );
      expect(
        filterPlayerTrophiesByTier(trophies.take(1), PlayerTrophyTier.silver),
        isEmpty,
      );
      expect(trophies[0].shortMedalBadge, isNull);
      expect(trophies[1].shortMedalBadge, '2nd');
      expect(trophies[2].shortMedalBadge, '3rd');
      expect(trophies[0].detailBadgeLabel, 'Winner');
      expect(trophies[1].detailBadgeLabel, '2nd place · Silver medal');
      expect(trophies[2].detailBadgeLabel, '3rd place · Bronze medal');
    });

    test('counts helper reports tier totals and skips empty tiers', () {
      const full = PlayerTrophyCounts(cups: 4, gold: 4, silver: 2, bronze: 1);
      expect(full.countForTier(PlayerTrophyTier.gold), 4);
      expect(full.countForTier(PlayerTrophyTier.silver), 2);
      expect(full.countForTier(PlayerTrophyTier.bronze), 1);
      expect(full.nonEmptyTiers, [
        PlayerTrophyTier.gold,
        PlayerTrophyTier.silver,
        PlayerTrophyTier.bronze,
      ]);

      const partial = PlayerTrophyCounts(
        cups: 0,
        gold: 0,
        silver: 3,
        bronze: 0,
      );
      expect(partial.nonEmptyTiers, [PlayerTrophyTier.silver]);
      expect(PlayerTrophyCounts.empty.nonEmptyTiers, isEmpty);
    });
  });
}
