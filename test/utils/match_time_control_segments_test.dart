import 'dart:convert';
import 'dart:io';

import 'package:chessever2/utils/match_time_control_segments.dart';
import 'package:flutter_test/flutter_test.dart';

/// Points of side A and side B for a finished result, A being [aName].
({double a, double b})? _points(Map<String, dynamic> game, String aName) {
  final status = game['status'] as String;
  final aIsWhite = game['white'] == aName;
  final (white, black) = switch (status) {
    '1-0' => (1.0, 0.0),
    '0-1' => (0.0, 1.0),
    '1/2-1/2' => (0.5, 0.5),
    _ => (null, null),
  };
  if (white == null || black == null) return null;
  return aIsWhite ? (a: white, b: black) : (a: black, b: white);
}

MatchSegmentGame _game(
  String id,
  String? tc, {
  bool played = true,
  double? a,
  double? b,
}) => MatchSegmentGame(
  id: id,
  timeControl: tc,
  played: played,
  aPoints: a,
  bPoints: b,
);

void main() {
  group('Caruana–Sindarov, SCC 2026 Round of 16', () {
    final fixture =
        jsonDecode(
              File(
                'test/fixtures/scc_2026_r16_caruana_sindarov.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final rows = [
      for (final row in fixture['games'] as List) row as Map<String, dynamic>,
    ]..sort((a, b) => (a['round'] as String).compareTo(b['round'] as String));
    // Side A is White of game 1.
    final aName = rows.first['white'] as String;

    final games = [
      for (final row in rows)
        () {
          final points = _points(row, aName);
          return MatchSegmentGame(
            id: row['id'] as String,
            timeControl: row['timeControl'] as String?,
            played: true,
            aPoints: points?.a,
            bPoints: points?.b,
          );
        }(),
    ];

    test('matches the chess.com broadcast: 3/3/2.5 vs 4/5/4.5', () {
      expect(aName, 'Caruana, Fabiano');
      final segments = matchTimeControlSegments(games);
      expect([for (final s in segments) s.label], ['5+1', '3+1', '1+1']);
      expect([for (final s in segments) s.timeControl], [
        '300+1',
        '180+1',
        '60+1',
      ]);
      expect([for (final s in segments) s.tempo], [
        MatchTempo.blitz,
        MatchTempo.blitz,
        MatchTempo.bullet,
      ]);
      expect([for (final s in segments) s.aPoints], [3, 3, 2.5]);
      expect([for (final s in segments) s.bPoints], [4, 5, 4.5]);
      expect([for (final s in segments) (s.firstGame, s.lastGame)], [
        (1, 7),
        (8, 15),
        (16, 22),
      ]);
      expect([for (final s in segments) s.finishedGames], [7, 8, 7]);

      final expected = fixture['expected'] as Map<String, dynamic>;
      final total = expected['total'] as Map<String, dynamic>;
      expect(
        segments.fold<double>(0, (sum, s) => sum + s.aPoints),
        (total['caruana'] as num).toDouble(),
      );
      expect(
        segments.fold<double>(0, (sum, s) => sum + s.bPoints),
        (total['sindarov'] as num).toDouble(),
      );
    });

    test('a match still in its second segment shows two', () {
      final segments = matchTimeControlSegments(games.sublist(0, 10));
      expect([for (final s in segments) s.label], ['5+1', '3+1']);
      expect(segments.last.gameCount, 3);
    });

    test('one segment so far is no segmentation', () {
      expect(matchTimeControlSegments(games.sublist(0, 7)), isEmpty);
    });
  });

  group('activation', () {
    test('one clock throughout renders as before', () {
      expect(
        matchTimeControlSegments([
          _game('1', '300+1', a: 1, b: 0),
          _game('2', '300+1', a: 0, b: 1),
          _game('3', '300+1', a: 0.5, b: 0.5),
        ]),
        isEmpty,
      );
    });

    test('a clock that returns after another is not a segment structure', () {
      expect(
        matchTimeControlSegments([
          _game('1', '300+1', a: 1, b: 0),
          _game('2', '180+1', a: 0, b: 1),
          _game('3', '300+1', a: 0.5, b: 0.5),
        ]),
        isEmpty,
      );
    });

    test('a played game with an unknown clock turns it off', () {
      expect(
        matchTimeControlSegments([
          _game('1', '300+1', a: 1, b: 0),
          _game('2', null, a: 0, b: 1),
          _game('3', '60+1', a: 0.5, b: 0.5),
        ]),
        isEmpty,
      );
      expect(
        matchTimeControlSegments([
          _game('1', '300+1', a: 1, b: 0),
          _game('2', '-', a: 0, b: 1),
          _game('3', '60+1', a: 0.5, b: 0.5),
        ]),
        isEmpty,
      );
    });

    test('unplayed shells are skipped, whatever their clock', () {
      final segments = matchTimeControlSegments([
        _game('1', '300+1', a: 1, b: 0),
        _game('shell', '300+1', played: false),
        _game('2', '60+1', a: 0, b: 1),
        _game('3', '60+1'),
        _game('late-shell', null, played: false),
      ]);
      expect([for (final s in segments) s.gameIds], [
        ['1'],
        ['2', '3'],
      ]);
      // The game in play counts toward its segment but scores nothing yet.
      expect(segments.last.finishedGames, 1);
      expect(segments.last.bPoints, 1);
    });

    test('equivalent spellings of one clock are one segment', () {
      final segments = matchTimeControlSegments([
        _game('1', '300+0', a: 1, b: 0),
        _game('2', '300', a: 1, b: 0),
        _game('3', '60+0', a: 0, b: 1),
      ]);
      expect([for (final s in segments) s.gameCount], [2, 1]);
    });
  });

  group('labels and tempo', () {
    test('broadcast minutes', () {
      expect(matchTimeControlLabel('300+1'), '5+1');
      expect(matchTimeControlLabel('180+2'), '3+2');
      expect(matchTimeControlLabel('60'), '1+0');
      expect(matchTimeControlLabel('30+0'), '½+0');
      expect(matchTimeControlLabel('90+30'), '1.5+30');
      expect(matchTimeControlLabel('40/5400+30:1800+30'), '90+30');
      expect(matchTimeControlLabel('?'), isNull);
      expect(matchTimeControlLabel(''), isNull);
    });

    test('tempo from the 40-move estimate', () {
      expect(matchTimeControlTempo('60+1'), MatchTempo.bullet);
      expect(matchTimeControlTempo('120+1'), MatchTempo.bullet);
      expect(matchTimeControlTempo('180+1'), MatchTempo.blitz);
      expect(matchTimeControlTempo('300+1'), MatchTempo.blitz);
      expect(matchTimeControlTempo('600+5'), MatchTempo.rapid);
      expect(matchTimeControlTempo('5400+30'), MatchTempo.classical);
    });

    test('reads the tag from a PGN head', () {
      const pgn =
          '[Event "SCC"]\n[Round "01.16"]\n[TimeControl "60+1"]\n\n1. e4 e5 *';
      expect(pgnTimeControlTag(pgn), '60+1');
      expect(pgnTimeControlTag('[Event "x"]\n\n1. e4 *'), isNull);
      expect(pgnTimeControlTag(null), isNull);
    });
  });
}
