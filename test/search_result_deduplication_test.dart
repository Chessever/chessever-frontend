import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/supabase_combined_search_provider.dart';
import 'package:chessever2/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:chessever2/widgets/search/search_result_model.dart';
import 'package:flutter_test/flutter_test.dart';

SearchResult _eventResult({
  required String id,
  required String title,
  DateTime? start,
  DateTime? end,
  required int maxAvgElo,
  double score = 100,
}) {
  return SearchResult(
    tournament: GroupEventCardModel(
      id: id,
      title: title,
      dates: 'Jun 15 - Jun 24, 2026',
      maxAvgElo: maxAvgElo,
      timeUntilStart: '',
      tourEventCategory: TourEventCategory.completed,
      timeControl: 'Standard',
      endDate: end,
      startDate: start,
      searchTerms: [title],
    ),
    score: score,
    matchedText: title,
    type: SearchResultType.tournament,
  );
}

void main() {
  group('dedupeTournamentSearchResultsByLogicalEvent', () {
    test(
      'collapses Capablanca parent/stage duplicates into canonical event',
      () {
        final results = [
          _eventResult(
            id: 'lix_internacional_capablanca_in_memoriam',
            title: 'LIX Internacional Capablanca in Memoriam',
            start: DateTime.utc(2026, 6, 15, 20, 15),
            end: DateTime.utc(2026, 6, 24, 13, 15),
            maxAvgElo: 0,
          ),
          _eventResult(
            id: 'lix_internacional_capablanca_in_memoriam_2026',
            title: 'LIX Internacional Capablanca in Memoriam 2026',
            start: DateTime.utc(2026, 6, 15, 20, 15),
            end: DateTime.utc(2026, 6, 24, 14, 15),
            maxAvgElo: 2414,
          ),
          _eventResult(
            id: 'lix_internacional_capablanca_in_memoriam_2026_open',
            title: 'LIX Internacional Capablanca in Memoriam 2026 | OPEN',
            start: DateTime.utc(2026, 6, 15, 20, 15),
            end: DateTime.utc(2026, 6, 24, 14, 15),
            maxAvgElo: 2414,
          ),
          _eventResult(
            id: 'lviii_internacional_capablanca_in_memoriam',
            title: 'LVIII Internacional Capablanca in Memoriam',
            start: DateTime.utc(2025, 5, 10, 19, 15),
            end: DateTime.utc(2025, 5, 19, 14, 15),
            maxAvgElo: 0,
          ),
        ];

        final deduped = dedupeTournamentSearchResultsByLogicalEvent(results);

        expect(deduped.map((result) => result.tournament.id), [
          'lix_internacional_capablanca_in_memoriam_2026',
          'lviii_internacional_capablanca_in_memoriam',
        ]);
        expect(
          deduped.first.tournament.title,
          'LIX Internacional Capablanca in Memoriam 2026',
        );
      },
    );

    test('prefers a stageless parent over a year-bearing stage row', () {
      final results = [
        _eventResult(
          id: 'parent',
          title: 'LIX Internacional Capablanca in Memoriam',
          start: DateTime.utc(2026, 6, 15),
          end: DateTime.utc(2026, 6, 24),
          maxAvgElo: 0,
        ),
        _eventResult(
          id: 'open-stage',
          title: 'LIX Internacional Capablanca in Memoriam 2026 | OPEN',
          start: DateTime.utc(2026, 6, 15),
          end: DateTime.utc(2026, 6, 24),
          maxAvgElo: 2600,
        ),
      ];

      final deduped = dedupeTournamentSearchResultsByLogicalEvent(results);

      expect(deduped.map((result) => result.tournament.id), ['parent']);
      expect(deduped.single.tournament.title.contains('|'), isFalse);
    });

    test('collapses DC International parent and Open suffix rows', () {
      final results = [
        _eventResult(
          id: '4th_annual_dc_international',
          title: '4th annual DC International',
          start: DateTime.utc(2026, 6, 25, 23, 15),
          end: DateTime.utc(2026, 6, 29, 20, 15),
          maxAvgElo: 2430,
        ),
        _eventResult(
          id: '4th_annual_dc_international_open',
          title: '4th annual DC International Open',
          start: DateTime.utc(2026, 6, 25, 23, 15),
          end: DateTime.utc(2026, 6, 29, 20, 15),
          maxAvgElo: 0,
        ),
      ];

      final deduped = dedupeTournamentSearchResultsByLogicalEvent(results);

      expect(deduped.map((result) => result.tournament.id), [
        '4th_annual_dc_international',
      ]);
    });

    test('does not collapse short Open event names by suffix alone', () {
      final results = [
        _eventResult(
          id: 'world_open',
          title: 'World Open',
          start: DateTime.utc(2026, 7, 1),
          end: DateTime.utc(2026, 7, 5),
          maxAvgElo: 2600,
        ),
        _eventResult(
          id: 'world',
          title: 'World',
          start: DateTime.utc(2026, 7, 1),
          end: DateTime.utc(2026, 7, 5),
          maxAvgElo: 0,
        ),
      ];

      final deduped = dedupeTournamentSearchResultsByLogicalEvent(results);

      expect(deduped.map((result) => result.tournament.id), [
        'world_open',
        'world',
      ]);
    });

    test('keeps same-title undated events separate', () {
      final results = [
        _eventResult(id: 'undated-1', title: 'Mystery Open', maxAvgElo: 2500),
        _eventResult(id: 'undated-2', title: 'Mystery Open', maxAvgElo: 2600),
      ];

      final deduped = dedupeTournamentSearchResultsByLogicalEvent(results);

      expect(deduped.map((result) => result.tournament.id), [
        'undated-1',
        'undated-2',
      ]);
    });

    test('keeps same-name events on different dates separate', () {
      final results = [
        _eventResult(
          id: 'weekly_event_1',
          title: 'Weekly Arena 2026',
          start: DateTime.utc(2026, 6, 1),
          end: DateTime.utc(2026, 6, 1, 2),
          maxAvgElo: 2600,
        ),
        _eventResult(
          id: 'weekly_event_2',
          title: 'Weekly Arena 2026',
          start: DateTime.utc(2026, 6, 8),
          end: DateTime.utc(2026, 6, 8, 2),
          maxAvgElo: 2600,
        ),
      ];

      final deduped = dedupeTournamentSearchResultsByLogicalEvent(results);

      expect(deduped.map((result) => result.tournament.id), [
        'weekly_event_1',
        'weekly_event_2',
      ]);
    });
  });

  test('a search leads with the event a reader means', () {
    // The website's test has the same events and answers
    // (chessever_frontend_desktop, player_name_search_test.dart). Every event
    // is as the catalog had it on this day.
    final now = DateTime.utc(2026, 12, 26, 12);
    List<String> search(String query, Map<String, String> events) {
      final results = [
        for (final MapEntry(key: title, value: days) in events.entries)
          _eventResult(
            id: title,
            title: title,
            start: DateTime.parse('${days.split('/').first}T00:00:00Z'),
            end: DateTime.parse('${days.split('/').last}T00:00:00Z'),
            maxAvgElo: 0,
            score: bestFlexibleEventSearchMatch(
              query: query,
              name: title,
            ).score,
          ),
      ];
      sortTournamentSearchResults(results, query, now: now);
      return [for (final result in results) result.tournament.title];
    }

    const rapidBlitz = 'FIDE World Rapid & Blitz Championships 2026';
    const youth = 'FIDE World Rapid and Blitz U7-U17 Chess Championships 2026';
    const match = 'FIDE World Chess Championship 2026';
    const world = {
      '2023 FIDE World Rapid Championship': '2023-12-26/2023-12-28',
      '2023 FIDE World Blitz Championship': '2023-12-29/2023-12-30',
      'FIDE World Rapid Championship': '2023-06-06/2023-06-08',
      rapidBlitz: '2026-12-26/2026-12-30',
      youth: '2026-12-09/2026-12-14',
      'FIDE Freestyle Chess World Championship 2027 - Qualifiers':
          '2026-11-30/2026-12-18',
      match: '2026-11-24/2026-12-10',
      'FIDE World Championship 2024': '2024-11-25/2024-12-12',
    };
    // Running now, although older events carry the very words.
    for (final query in ['world rapid championship', 'world blitz']) {
      expect(search(query, world).first, rapidBlitz, reason: query);
    }
    for (final query in ['World Rapid', 'world rapid and blitz']) {
      expect(search(query, world).take(2), [rapidBlitz, youth], reason: query);
    }
    // Its name comes before what is running; the older edition after that.
    expect(search('world championship 2026', world).first, match);
    expect(search('World Championship', world).take(3), [
      match,
      rapidBlitz,
      'FIDE World Championship 2024',
    ]);
    // A typed year is meant.
    expect(
      search('2023 world rapid', world).first,
      '2023 FIDE World Rapid Championship',
    );

    const clubCup = {
      'European Chess Club Cup': '2024-10-20/2024-10-26',
      '41st European Chess Club Cup 2026': '2026-10-17/2026-10-23',
    };
    for (final query in ['european club cup', '41st european club cup']) {
      expect(search(query, clubCup).first, '41st European Chess Club Cup 2026');
    }

    const speed = {
      'Speed Chess Championship XI (2026–27)': '2026-11-16/2027-02-07',
      "Women's Speed Chess Championship 2026": '2026-07-06/2026-08-07',
      'Chess.com Speed Chess Championship 2025': '2026-02-07/2026-02-08',
    };
    expect(
      search('speed chess championship', speed).first,
      'Speed Chess Championship XI (2026–27)',
    );
    // The brand is not the word "chess".
    expect(
      search('chess.com', speed).first,
      'Chess.com Speed Chess Championship 2025',
    );
    expect(
      search('chess', const {
        'Norway Open': '2026-06-02/2026-06-08',
        'Norway Chess': '2026-05-25/2026-06-05',
      }).first,
      'Norway Chess',
    );
  });
}
