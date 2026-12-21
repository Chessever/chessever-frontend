import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ReportsQuery RPC mapping', () {
    test('empty query sends only the page limit', () {
      expect(const ReportsQuery().toRpcParams(), {'p_limit': 30});
      expect(const ReportsQuery().toCountParams(), isEmpty);
      expect(const ReportsQuery().isDefault, isTrue);
      expect(const ReportsQuery().activeFilterCount, 0);
    });

    test('every filter maps to its contract parameter, AND across filters', () {
      final query = ReportsQuery(
        types: const {ReportGameType.comeback, ReportGameType.missedChance},
        searchText: '  Carlsen  Sicilian ',
        fideId: 1503014,
        playerName: 'Carlsen, Magnus',
        color: 'black',
        results: const {'white', 'draw'},
        playerResults: const {'win', 'draw'},
        timeControls: const {'blitz', 'standard'},
        eco: const ['B90', 'B20-B99', '?'],
        ratingMin: 2500,
        ratingMax: 2800,
        ratingBasis: 'max',
        feds: const {'IND', 'USA'},
        titles: const {'GM', 'IM'},
        tourIds: const {'t1', 't2'},
        dateFrom: DateTime.utc(2026, 10, 1),
        dateTo: DateTime.utc(2026, 10, 31),
      );
      expect(query.toRpcParams(limit: 7, afterTime: '2026-12-19T15:50:48.646574+00:00', afterId: 'hvrCmh7R'), {
        'p_limit': 7,
        'p_query': 'Carlsen  Sicilian',
        'p_types': ['missed_chance', 'comeback'],
        'p_fide_id': 1503014,
        'p_color': 'black',
        'p_player_results': ['win', 'draw'],
        'p_results': ['white', 'draw'],
        'p_time_controls': ['standard', 'blitz'],
        'p_eco': ['B90', 'B20-B99', '?'],
        'p_rating_min': 2500,
        'p_rating_max': 2800,
        'p_rating_basis': 'max',
        'p_feds': ['IND', 'USA'],
        'p_titles': ['GM', 'IM'],
        'p_tour_ids': ['t1', 't2'],
        'p_date_from': '2026-10-01',
        'p_date_to': '2026-10-31',
        'p_after_id': 'hvrCmh7R',
        'p_after_time': '2026-12-19T15:50:48.646574+00:00',
      });
      final count = query.toCountParams();
      expect(count.containsKey('p_limit'), isFalse);
      expect(count.containsKey('p_after_id'), isFalse);
      expect(count.containsKey('p_after_time'), isFalse);
      expect(count['p_types'], ['missed_chance', 'comeback']);
    });

    test('colour and player result are dropped without a player', () {
      final query = ReportsQuery(
        color: 'white',
        playerResults: const {'win'},
      );
      expect(query.effectiveColor, isNull);
      expect(query.effectivePlayerResults, isEmpty);
      expect(query.toRpcParams(), {'p_limit': 30});
    });

    test('all three time controls selected means off (null), not an error', () {
      final query = const ReportsQuery(
        timeControls: {'standard', 'rapid', 'blitz'},
      );
      expect(query.effectiveTimeControls, isEmpty);
      expect(query.activeFilterCount, 0);
      expect(query.toRpcParams(), {'p_limit': 30});
    });

    test('rating default range is off; one open bound sends only that bound', () {
      expect(
        const ReportsQuery(ratingMin: 0, ratingMax: 3500).toRpcParams(),
        {'p_limit': 30},
      );
      expect(
        const ReportsQuery(ratingMin: 2400).toRpcParams(),
        {'p_limit': 30, 'p_rating_min': 2400},
      );
      expect(
        const ReportsQuery(ratingMax: 2200, ratingBasis: 'max').toRpcParams(),
        {'p_limit': 30, 'p_rating_max': 2200, 'p_rating_basis': 'max'},
      );
      // Basis alone with no bounds is not sent.
      expect(
        const ReportsQuery(ratingBasis: 'max').toRpcParams(),
        {'p_limit': 30},
      );
    });

    test('cursor with an undated last row sends the id without a time', () {
      expect(
        const ReportsQuery().toRpcParams(limit: 30, afterId: 'a5'),
        {'p_limit': 30, 'p_after_id': 'a5'},
      );
      expect(
        const ReportsQuery().toRpcParams(
          limit: 30,
          afterId: 'a1',
          afterTime: '2026-12-19T10:00:00+00:00',
        ),
        {
          'p_limit': 30,
          'p_after_id': 'a1',
          'p_after_time': '2026-12-19T10:00:00+00:00',
        },
      );
    });

    test('limit is clamped to the contract range', () {
      expect(const ReportsQuery().toRpcParams(limit: 0)['p_limit'], 1);
      expect(const ReportsQuery().toRpcParams(limit: 500)['p_limit'], 100);
    });

    test('over-long search text and words are cut to the server limits', () {
      final long = List.generate(20, (i) => 'word$i').join(' ');
      expect(normalizeReportsSearchText(long).split(' '), hasLength(16));
      final runes = List.filled(250, 'a').join();
      expect(normalizeReportsSearchText(runes).length, 200);
      expect(normalizeReportsSearchText('  Carlsen, Magnus  '), 'Carlsen, Magnus');
      expect(normalizeReportsSearchText('   '), '');
    });

    test('words are counted as the server counts them: punctuation splits, '
        'repeats count once', () {
      // 12 words on whitespace, 18 after the server's fold: the RPC
      // rejected the whole text with 22023 before.
      const moves = '1.e4 e5 2.Nf3 Nc6 3.Bb5 a6 4.Ba4 Nf6 5.O-O Be7 6.Re1 b5';
      final cut = normalizeReportsSearchText(moves);
      expect(cut, '1.e4 e5 2.Nf3 Nc6 3.Bb5 a6 4.Ba4 Nf6 5.O-O Be7 6.');
      expect(_serverWords(cut), hasLength(16));
      expect(_serverWords(moves), hasLength(18));
      // Repeated words count once, case-insensitively, so this is kept whole.
      final repeated = List.filled(10, 'Carlsen carlsen').join(' ');
      expect(normalizeReportsSearchText(repeated), repeated);
      // Accented letters and combining marks never split a word.
      expect(_serverWords('Gukesh Dommaraju Ćirić Ńe\u0301'), hasLength(4));
      // Sixteen distinct words fit; the seventeenth goes.
      final sixteen = List.generate(16, (i) => 'w$i').join('-');
      expect(normalizeReportsSearchText(sixteen), sixteen);
      // Cut before the 17th word; the punctuation left is no word.
      expect(normalizeReportsSearchText('$sixteen-w16'), '$sixteen-');
      expect(_serverWords('$sixteen-'), hasLength(16));
    });

    test('text cut at 200 runes is trimmed again', () {
      final raw = '${List.filled(199, 'a').join()}  tail';
      final cut = normalizeReportsSearchText(raw);
      expect(cut, List.filled(199, 'a').join());
      expect(cut.endsWith(' '), isFalse);
      // Runes, not UTF-16 units: an emoji counts once.
      final emoji = List.filled(250, '\u{1F600}').join();
      expect(normalizeReportsSearchText(emoji).runes, hasLength(200));
    });

    test('copyWith can clear nullable fields explicitly', () {
      final query = ReportsQuery(
        fideId: 1503014,
        playerName: 'Carlsen',
        color: 'white',
        ratingMin: 2500,
        dateFrom: DateTime.utc(2026, 1, 1),
        eventName: 'Event',
      );
      final cleared = query.copyWith(
        fideId: null,
        playerName: null,
        color: null,
        ratingMin: null,
        dateFrom: null,
        eventName: null,
      );
      expect(cleared.fideId, isNull);
      expect(cleared.playerName, isNull);
      expect(cleared.color, isNull);
      expect(cleared.ratingMin, isNull);
      expect(cleared.dateFrom, isNull);
      expect(cleared.eventName, isNull);
      // Fields not passed keep their values.
      final kept = query.copyWith(results: const {'draw'});
      expect(kept.fideId, 1503014);
      expect(kept.results, {'draw'});
    });

    test('legacy fallback is only All, one type and one UTC day', () {
      expect(const ReportsQuery().canUseLegacyFallback, isTrue);
      expect(
        const ReportsQuery(types: {ReportGameType.marathon}).canUseLegacyFallback,
        isTrue,
      );
      expect(
        const ReportsQuery(
          types: {ReportGameType.marathon, ReportGameType.comeback},
        ).canUseLegacyFallback,
        isFalse,
      );
      expect(
        ReportsQuery(
          dateFrom: DateTime.utc(2026, 10, 28),
          dateTo: DateTime.utc(2026, 10, 28),
        ).canUseLegacyFallback,
        isTrue,
      );
      expect(
        ReportsQuery(
          dateFrom: DateTime.utc(2026, 10, 27),
          dateTo: DateTime.utc(2026, 10, 28),
        ).canUseLegacyFallback,
        isFalse,
      );
      expect(
        const ReportsQuery(searchText: 'carlsen').canUseLegacyFallback,
        isFalse,
      );
      expect(
        const ReportsQuery(feds: {'IND'}).canUseLegacyFallback,
        isFalse,
      );
    });

    test('active filter labels cover every filter dimension', () {
      final query = ReportsQuery(
        fideId: 1503014,
        playerName: 'Carlsen, Magnus',
        color: 'black',
        playerResults: const {'win', 'draw'},
        results: const {'white', 'draw'},
        timeControls: const {'rapid'},
        eco: const ['B90', '?'],
        ratingMin: 2500,
        ratingMax: 2700,
        ratingBasis: 'max',
        feds: const {'IND'},
        titles: const {'GM'},
        tourIds: const {'t1'},
        eventName: 'Titled Tuesday',
        dateFrom: DateTime.utc(2026, 10, 1),
        dateTo: DateTime.utc(2026, 10, 31),
      );
      expect(query.activeFilterCount, 11);
      expect(query.activeFilterLabels, [
        'Player: Carlsen, Magnus',
        'Black',
        'Player: Win, Draw',
        'Result: White wins, Draw',
        'Time control: Rapid',
        'ECO: B90, ?',
        'Higher rating: 2500-2700',
        'Fed: IND',
        'Title: GM',
        'Event: Titled Tuesday',
        'Date: 2026-10-01 to 2026-10-31',
      ]);
    });
  });

  group('ECO and federation parsing', () {
    test('accepts codes, families, ranges, lists and unknown', () {
      final parsed = parseReportsEcoTokens(' b90, B20-B99, b2-c, ?, B, b90 ');
      expect(parsed.error, isNull);
      expect(parsed.tokens, ['B90', 'B20-B99', 'B2-C', '?', 'B']);
    });

    test('rejects malformed tokens and backwards ranges', () {
      expect(parseReportsEcoTokens('Z99').error, isNotNull);
      expect(parseReportsEcoTokens('B90-').error, isNotNull);
      expect(parseReportsEcoTokens('C20-B10').error, contains('backwards'));
      expect(parseReportsEcoTokens('').tokens, isEmpty);
    });

    test('federations are three-letter upper-case codes, deduplicated', () {
      expect(parseReportsFeds('ind, USA  ger IND x I'), ['IND', 'USA', 'GER']);
    });
  });

  group('Report day helpers', () {
    test('format and parse stay in UTC days', () {
      expect(formatReportDay(DateTime.utc(2026, 10, 1)), '2026-10-01');
      expect(parseReportDay('2026-10-01'), DateTime.utc(2026, 10, 1));
      expect(parseReportDay('2026-02-30'), isNull);
      expect(parseReportDay('2026-10-01T00:00:00Z'), isNull);
      expect(parseReportDay(null), isNull);
    });
  });
}

/// The server's distinct words after its fold (lower case; marks kept inside
/// a word), as `docs/reports_search_contract.md` describes.
Set<String> _serverWords(String text) => {
  for (final match in RegExp(
    r'[\p{L}\p{N}\p{M}]+',
    unicode: true,
  ).allMatches(text))
    match.group(0)!.toLowerCase(),
};
