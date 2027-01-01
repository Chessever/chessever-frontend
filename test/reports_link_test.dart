import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_link.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/screens/for_you/discovery/reports_share.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/report_type_chips.dart';
import 'package:chessever2/services/app_destination.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reports links through the shared codec (docs/reports_search_contract.md,
/// "Links").
void main() {
  final full = ReportsQuery(
    types: {ReportGameType.comeback, ReportGameType.brilliant},
    searchText: 'Carlsen 1.e4',
    fideId: 1503014,
    playerName: 'Carlsen, Magnus',
    color: 'white',
    playerResults: {'win', 'draw'},
    results: {'white', 'draw'},
    timeControls: {'blitz', 'rapid'},
    eco: ['B90', 'B20-B99', '?'],
    ratingMin: 2500,
    ratingMax: 2800,
    ratingBasis: 'max',
    feds: {'NOR', 'IND'},
    titles: {'GM'},
    tourIds: {'tourB', 'tourA'},
    eventName: 'Norway Chess',
    dateFrom: DateTime.utc(2026, 12, 1),
    dateTo: DateTime.utc(2026, 12, 20),
  );

  const fullLink =
      'https://chessever.com/app/reports/all'
      '?q=Carlsen+1.e4'
      '&types=brilliant%2Ccomeback'
      '&player=1503014'
      '&color=white'
      '&result=white%2Cdraw'
      '&presult=win%2Cdraw'
      '&tc=rapid%2Cblitz'
      '&eco=%3F%2CB20-B99%2CB90'
      '&elo=2500-2800'
      '&basis=max'
      '&from=2026-12-01'
      '&to=2026-12-20'
      '&fed=IND%2CNOR'
      '&title=GM'
      '&event=tourA%2CtourB';

  test('a full query serializes to the canonical link, in the key order', () {
    expect(reportsLinkUri(full).toString(), fullLink);
  });

  test('a full link parses back to the same query and link', () {
    final parsed = reportsQueryFromLink(Uri.parse(fullLink));
    expect(parsed.types, {ReportGameType.brilliant, ReportGameType.comeback});
    expect(parsed.searchText, 'Carlsen 1.e4');
    expect(parsed.fideId, 1503014);
    expect(parsed.color, 'white');
    expect(parsed.playerResults, {'win', 'draw'});
    expect(parsed.results, {'white', 'draw'});
    expect(parsed.timeControls, {'rapid', 'blitz'});
    expect(parsed.eco, ['?', 'B20-B99', 'B90']);
    expect(parsed.ratingMin, 2500);
    expect(parsed.ratingMax, 2800);
    expect(parsed.ratingBasis, 'max');
    expect(parsed.feds, {'IND', 'NOR'});
    expect(parsed.titles, {'GM'});
    expect(parsed.tourIds, {'tourA', 'tourB'});
    expect(parsed.dateFrom, DateTime.utc(2026, 12, 1));
    expect(parsed.dateTo, DateTime.utc(2026, 12, 20));
    expect(reportsLinkUri(parsed).toString(), fullLink);
    // The server sees the same request either way.
    expect(
      _sortedParams(parsed.toRpcParams()),
      _sortedParams(full.toRpcParams()),
    );
  });

  test('links round trip through serialize and parse', () {
    final queries = <ReportsQuery>[
      const ReportsQuery(),
      const ReportsQuery(types: {ReportGameType.marathon}),
      const ReportsQuery(searchText: 'caro-kann'),
      const ReportsQuery(timeControls: {'standard'}),
      const ReportsQuery(ratingMin: 2700),
      const ReportsQuery(ratingMax: 2000, ratingBasis: 'max'),
      ReportsQuery(
        types: const {ReportGameType.squeeze},
        dateFrom: DateTime.utc(2026, 10, 28),
        dateTo: DateTime.utc(2026, 10, 28),
      ),
      ReportsQuery(dateFrom: DateTime.utc(2026, 1, 1)),
      const ReportsQuery(fideId: 5202213, playerResults: {'loss'}),
      const ReportsQuery(eco: ['C']),
      const ReportsQuery(feds: {'USA'}, titles: {'IM', 'WGM'}),
      const ReportsQuery(tourIds: {'abc_DEF-1'}),
      full,
    ];
    for (final query in queries) {
      final link = reportsLinkUri(query);
      final back = reportsQueryFromLink(link);
      expect(reportsLinkUri(back), link, reason: '$link');
      final target = parseAppDestination(link.toString());
      expect(target?.kind, AppDestinationKind.reports, reason: '$link');
    }
    expect(
      reportsLinkUri(const ReportsQuery()).toString(),
      'https://chessever.com/app/reports',
    );
  });

  test('the filtered link from desktop opens the app with its filters', () {
    const raw = '/app/reports/all?q=carlsen&tc=blitz';
    final target = parseAppDestination(raw);
    expect(target?.kind, AppDestinationKind.reports);
    expect(target?.section, 'all');
    final query = reportsQueryFromLink(target!.uri);
    expect(query.searchText, 'carlsen');
    expect(query.timeControls, {'blitz'});
    expect(query.types, isEmpty);
  });

  test('each key is validated on its own', () {
    final query = reportsQueryFromLink(
      Uri.parse(
        'https://chessever.com/app/reports/Comeback'
        '?player=abc&color=white&presult=win&result=white,nobody'
        '&tc=classical,bullet&eco=B90,ZZ9&elo=2400-x&basis=max'
        '&date=2026-02-30&fed=NOR,NORWAY&title=GM,TOOLONG&event=a/b,ok',
      ),
    );
    expect(query.types, {ReportGameType.comeback});
    // A bad player drops the player and what needs one, nothing else.
    expect(query.fideId, isNull);
    expect(query.effectiveColor, isNull);
    expect(query.effectivePlayerResults, isEmpty);
    expect(query.results, {'white'});
    expect(query.timeControls, {'standard'});
    expect(query.eco, ['B90']);
    expect(query.ratingMin, isNull);
    expect(query.ratingMax, isNull);
    expect(query.effectiveRatingBasis, 'average');
    expect(query.dateFrom, isNull);
    expect(query.feds, {'NOR'});
    expect(query.titles, {'GM'});
    expect(query.tourIds, {'ok'});
    // All three time controls is no filter at all.
    expect(
      reportsQueryFromLink(
        Uri.parse('/app/reports/all?tc=standard,rapid,blitz'),
      ).timeControls,
      isEmpty,
    );
    // `basis` means nothing without a bound.
    expect(
      reportsQueryFromLink(Uri.parse('/app/reports/all?basis=max')).ratingBasis,
      'average',
    );
  });

  test('a link for unknown time controls keeps its filter', () {
    ReportsQuery open(String tc) =>
        reportsQueryFromLink(Uri.parse('/app/reports/all?tc=$tc'));

    final unknown = open('unknown');
    expect(unknown.toRpcParams()['p_time_controls'], ['unknown']);
    expect(unknown.activeFilterCount, 1);
    expect(unknown.activeFilterLabels, ['Time control: Unknown']);
    expect(reportsLinkUri(unknown).queryParameters['tc'], 'unknown');

    // Three values, but Blitz is not one of them: still a filter.
    final noBlitz = open('standard,rapid,unknown');
    expect(noBlitz.toRpcParams()['p_time_controls'], [
      'standard',
      'rapid',
      'unknown',
    ]);
    expect(noBlitz.activeFilterLabels, [
      'Time control: Classical, Rapid, Unknown',
    ]);

    // The dialog's three together are off, with or without unknown.
    expect(open('standard,rapid,blitz,unknown').activeFilterCount, 0);
    const all = ReportsQuery(
      timeControls: {'standard', 'rapid', 'blitz', 'unknown'},
    );
    expect(all.toRpcParams().containsKey('p_time_controls'), isFalse);
  });

  test(
    'old links keep their meaning, and retired or unknown types open All',
    () {
      final fixtures =
          jsonDecode(
                File('test/fixtures/app-hub-links.json').readAsStringSync(),
              )
              as List;
      for (final fixture in fixtures.where((f) => f['hub'] == 'reports')) {
        final path = fixture['path'] as String;
        final section = fixture['section'] as String;
        final date = fixture['date'] as String?;
        final query = reportsQueryFromLink(Uri.parse(path));
        expect(
          query.types.map((type) => type.key).toSet(),
          section == 'all' ? isEmpty : {section},
          reason: path,
        );
        expect(query.dateFrom, parseReportDay(date), reason: path);
        expect(query.dateTo, parseReportDay(date), reason: path);
        expect(query.searchText, isEmpty, reason: path);
        expect(query.activeFilterCount, date == null ? 0 : 1, reason: path);
        // The legacy share form and the codec agree on every old link.
        final legacy = reportsShareUri(
          section == 'all'
              ? null
              : ReportGameType.values.firstWhere((type) => type.key == section),
          date: date,
        );
        expect(reportsQueryFromLink(legacy), query, reason: path);
        if (path != '/app/reports/all') {
          expect(reportsLinkUri(query), legacy, reason: path);
        }
      }
      for (final raw in [
        '/app/reports/deadlock',
        '/app/reports/unknown?date=2026-10-28',
      ]) {
        final target = parseAppDestination(raw);
        expect(target?.kind, AppDestinationKind.reports, reason: raw);
        expect(target?.section, 'all', reason: raw);
        expect(reportsQueryFromLink(target!.uri).types, isEmpty, reason: raw);
      }
    },
  );

  test('a link the catalog cannot consume still goes to the website', () {
    for (final raw in [
      '/app/reports/all/extra',
      '/app/reports/all?view=players',
      '/app/reports/all?utm_source=x&q=carlsen',
      '/app/reports/all?q=a&q=b',
      '/app/reports/all?q=',
    ]) {
      expect(parseAppDestination(raw), isNull, reason: raw);
    }
  });

  test('a link search is clamped like a typed one', () {
    const moves = '1.e4 e5 2.Nf3 Nc6 3.Bb5 a6 4.Ba4 Nf6 5.O-O Be7 6.Re1 b5';
    final query = reportsQueryFromLink(
      Uri(path: '/app/reports/all', queryParameters: {'q': moves}),
    );
    expect(query.searchText, normalizeReportsSearchText(moves));
    expect(query.searchText, endsWith('Be7 6.'));
  });

  testWidgets('a link to one kind of games opens with that kind in view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final types = reportsQueryFromLink(
      Uri.parse('https://chessever.com/app/reports/all?types=miniature'),
    ).types;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: ReportTypeChips(selected: types, onSelected: (_) {}),
            );
          },
        ),
      ),
    );
    await tester.pump();
    final chip = tester.getRect(
      find.byKey(const ValueKey('report_type_miniature')),
    );
    expect(chip.left, greaterThanOrEqualTo(0));
    expect(chip.right, lessThanOrEqualTo(375));
  });
}

Map<String, Object?> _sortedParams(Map<String, dynamic> params) => {
  for (final key in params.keys.toList()..sort())
    key: switch (params[key]) {
      final List<Object?> list => (list.map((v) => '$v').toList()..sort()),
      final value => value,
    },
};
