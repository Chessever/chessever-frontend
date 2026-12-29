import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/services/toby/toby_prediction.dart';
import 'package:dartchess/dartchess.dart' show Side, kInitialFEN;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

const _session = 'panel-test-0001';

GamebaseTobyReply _reply(
  int status, [
  Map<String, dynamic>? data,
  Duration? retryAfter,
]) => (statusCode: status, data: data, retryAfter: retryAfter);

Map<String, dynamic> _payload({String stage = 'final'}) => {
  'stage': stage,
  'sideToMove': 'white',
  'moves': [
    {
      'uci': 'd2d4',
      'san': 'd4',
      'probability': 0.2,
      'prior': 0.25,
      'wdl': null,
    },
    {
      'uci': 'e2e4',
      'san': 'e4',
      'probability': 0.71,
      'prior': 0.64,
      'wdl': stage == 'final'
          ? {'white': 0.30, 'draw': 0.55, 'black': 0.15}
          : null,
    },
  ],
  'positionWdl': {'white': 0.28, 'draw': 0.57, 'black': 0.15},
  'otherProbability': 0.09,
  'otherMoveCount': 18,
  'inputs': {
    'whiteRating': 2650,
    'blackRating': 2610,
    'ratingsKnown': true,
    'timeControl': 'classical',
    'ratingSource': 'FIDE',
    'baseTimeSeconds': 5400,
    'incrementSeconds': 30,
  },
};

void main() {
  test(
    'live refresh debits only the next player from the post-move clocks',
    () {
      const at = 1000000;
      final request = TobyRequest(
        moves: const ['e2e4'],
        timeControl: '40/5400+30:1800+30',
        clocks: (whiteMs: 1840000, blackMs: 1520000),
        liveClock: (at: at, whiteToMove: false),
      );
      final first = tobyClockCheckpoint(request, at + 599999);
      expect(first.request, same(request));
      expect(first.nextAt, at + 600000);
      final refreshed = tobyClockCheckpoint(request, at + 600000);
      expect(refreshed.request.clocks, (whiteMs: 1840000, blackMs: 920000));
      expect(refreshed.nextAt, at + 1200000);
      expect(
        refreshed.request.toBody(session: 'test-session', have: TobyHave.none),
        isNot(contains('liveClock')),
      );
    },
  );

  test(
    'rapid refreshes every three minutes, while blitz and what-if do not',
    () {
      const at = 1000000;
      final rapid = TobyRequest(
        moves: const ['e2e4', 'e7e5'],
        category: 'Rapid',
        clocks: (whiteMs: 600000, blackMs: 450000),
        liveClock: (at: at, whiteToMove: true),
      );
      expect(tobyClockCheckpoint(rapid, at).nextAt, at + 180000);
      expect(tobyClockCheckpoint(rapid, at + 200000).request.clocks, (
        whiteMs: 420000,
        blackMs: 450000,
      ));
      expect(
        tobyClockCheckpoint(
          rapid.copyWith(cadenceOverride: TobyCadence.classical),
          at,
        ).nextAt,
        isNull,
      );
      final blitz = TobyRequest(
        moves: rapid.moves,
        category: 'Blitz',
        clocks: rapid.clocks,
        liveClock: rapid.liveClock,
      );
      expect(tobyClockCheckpoint(blitz, at + 200000).request, same(blitz));
      expect(tobyClockCheckpoint(blitz, at + 200000).nextAt, isNull);
      expect(tobyClockCheckpoint(rapid, at + 600000).nextAt, isNull);
    },
  );

  setUp(tobyReadingCache.clear);

  group('the inputs shown before a reading', () {
    // The same cases as Gamebase's next-move-derive tests, which own the
    // rules; these only check the copy the panel shows until a reading
    // reports the inputs it used.
    TobyInputs expected({
      int? white,
      int? black,
      String? timeControl,
      String? category,
      String? site,
      String? event,
      int? rating,
      TobyCadence? cadence,
    }) => TobyInputs.expectedFor(
      TobyRequest(
        moves: const ['e2e4'],
        whiteRating: white,
        blackRating: black,
        timeControl: timeControl,
        category: category,
        site: site,
        event: event,
        ratingOverride: rating,
        cadenceOverride: cadence,
      ),
    );

    test('ratings: rounded to 10, one side mirrors the other, none is '
        'unknown', () {
      expect(
        expected(white: 2783, black: 2706, timeControl: '5400+30'),
        const TobyInputs(
          whiteRating: 2780,
          blackRating: 2710,
          ratingsKnown: true,
          cadence: TobyCadence.classical,
          ratingSource: 'FIDE',
          baseTimeSeconds: 5400,
          incrementSeconds: 30,
        ),
      );
      final mirrored = expected(black: 2655, timeControl: '5400+30');
      expect((mirrored.whiteRating, mirrored.blackRating), (2660, 2660));
      expect(mirrored.ratingsKnown, isTrue);
      final unknown = expected(white: 0);
      expect(unknown.ratingsKnown, isFalse);
      expect(unknown.label, 'Ratings unknown · Classical');
      expect(expected(white: 4, black: 3600).whiteRating, 1);
    });

    test('cadence: the speed label, then the clock, else classical', () {
      TobyCadence cadence({String? timeControl, String? category}) =>
          expected(timeControl: timeControl, category: category).cadence;
      expect(cadence(category: 'Bullet'), TobyCadence.blitz);
      expect(
        cadence(category: 'Blitz', timeControl: '5400+30'),
        TobyCadence.blitz,
      );
      expect(cadence(category: 'Rapid'), TobyCadence.rapid);
      expect(cadence(category: 'Standard'), TobyCadence.classical);
      expect(cadence(timeControl: '180+2'), TobyCadence.blitz);
      expect(cadence(timeControl: '600'), TobyCadence.blitz);
      expect(cadence(timeControl: '900+10'), TobyCadence.rapid);
      expect(cadence(timeControl: '15+10'), TobyCadence.rapid);
      expect(cadence(timeControl: '40/7200:3600'), TobyCadence.classical);
      expect(cadence(category: '15+10'), TobyCadence.rapid);
      expect(cadence(timeControl: '?'), TobyCadence.classical);
      expect(cadence(timeControl: 'G/90'), TobyCadence.classical);
      expect(cadence(), TobyCadence.classical);
      final clock = expected(timeControl: '40/5400+30:1800+30');
      expect((clock.baseTimeSeconds, clock.incrementSeconds), (5400, 30));
      final huge = expected(timeControl: '99999+999');
      expect((huge.baseTimeSeconds, huge.incrementSeconds), (null, null));
    });

    test('online games read in their site\'s pool and bands; a Lichess '
        'broadcast is over the board', () {
      TobyInputs lichess(String timeControl, [String? event]) => expected(
        site: 'https://lichess.org/xyz',
        timeControl: timeControl,
        event: event,
        white: 2500,
      );
      expect(lichess('60+0').ratingSource, 'Lichess Blitz');
      expect(lichess('60+0').baseTimeSeconds, 60);
      expect(lichess('600+0').cadence, TobyCadence.rapid);
      expect(lichess('1800+20').ratingSource, 'Lichess Classical');
      expect(
        lichess('600+0', 'Rated Blitz game').ratingSource,
        'Lichess Blitz',
      );
      TobyInputs chessCom(String timeControl) =>
          expected(site: 'Chess.com', timeControl: timeControl);
      expect(chessCom('180+1').ratingSource, 'Chess.com Blitz');
      expect(chessCom('600').ratingSource, 'Chess.com Rapid');
      expect(chessCom('1/86400').ratingSource, 'FIDE');
      expect(
        expected(
          site: 'https://lichess.org/broadcast/wijk/round-1/abc',
          timeControl: '6000+30',
        ).ratingSource,
        'FIDE',
      );
    });

    test('what-if choices: a rating is FIDE for both, another cadence drops '
        'the clock', () {
      final rated = expected(
        site: 'https://lichess.org/xyz',
        timeControl: '180+2',
        white: 2900,
        black: 2850,
        rating: 1600,
      );
      expect(rated.label, '1600 v 1600 · Blitz');
      expect(rated.ratingSource, 'FIDE');
      expect(rated.baseTimeSeconds, 180);
      final classical = expected(
        site: 'https://lichess.org/xyz',
        timeControl: '180+2',
        cadence: TobyCadence.classical,
      );
      expect(classical.label, 'Ratings unknown · Classical');
      expect(classical.ratingSource, 'Lichess Classical');
      expect(classical.baseTimeSeconds, isNull);
    });
  });

  group('the request', () {
    test('sends the raw game facts and only the keys Gamebase knows', () {
      final request = TobyRequest(
        startFen: '  8/8/8/8/8/8/4k3/4K3 w - - 0 1 ',
        moves: const ['e1d1'],
        whiteRating: 0,
        blackRating: 2105,
        timeControl: ' 15+10 ',
        category: '',
        site: 'https://lichess.org/abcd',
        event: 'Rated rapid game',
        ratingOverride: 2000,
        cadenceOverride: TobyCadence.rapid,
      );
      expect(request.toBody(session: _session, have: TobyHave.network), {
        'version': 2,
        'session': _session,
        'have': 'network',
        'fen': '8/8/8/8/8/8/4k3/4K3 w - - 0 1',
        'moves': ['e1d1'],
        'game': {
          'whiteRating': null,
          'blackRating': 2105,
          'timeControl': '15+10',
          'category': null,
          'site': 'https://lichess.org/abcd',
          'event': 'Rated rapid game',
        },
        'overrides': {'rating': 2000, 'timeControl': 'rapid'},
      });
    });

    test('the standard start and empty overrides are left out', () {
      final body = TobyRequest(
        startFen: kInitialFEN,
        moves: const [],
      ).toBody(session: _session, have: TobyHave.none);
      expect(body.keys, ['version', 'session', 'have', 'moves', 'game']);
    });

    test('equal positions are equal keys, whatever the panel', () {
      final a = TobyRequest(moves: const ['e2e4'], whiteRating: 2500);
      final b = TobyRequest(moves: ['e2e4'], whiteRating: 2500);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.cacheKey.contains('session'), isFalse);
      expect(a.cacheKey.contains('have'), isFalse);
      expect(
        TobyQuery(request: a, session: _session),
        TobyQuery(request: b, session: _session),
      );
      expect(
        TobyQuery(request: a, session: _session) ==
            TobyQuery(request: b, session: 'panel-test-0002'),
        isFalse,
      );

      final whatIf = a.copyWith(cadenceOverride: TobyCadence.blitz);
      expect(whatIf == a, isFalse);
      expect(whatIf.copyWith(cadenceOverride: null), a);
      expect(whatIf.copyWith(ratingOverride: 1600).cadenceOverride, isNotNull);
    });

    test('game facts outside what Gamebase accepts are trimmed to fit', () {
      // An over-long tag cut at its limit, and one whose limit falls inside
      // an emoji (a surrogate pair is never split).
      final event = 'E' * 1200;
      final site = '${'s' * 999}\u{1F600}tail';
      final request = TobyRequest(
        moves: const ['e2e4'],
        whiteRating: 99999,
        blackRating: tobyMaxRating,
        timeControl: '${'40/5400+30:' * 20}1800+30',
        category: 'C' * 200,
        site: site,
        event: event,
      );
      expect(request.whiteRating, isNull);
      expect(request.blackRating, tobyMaxRating);
      expect(request.timeControl!.length, tobyMaxCadenceTextLength);
      expect(request.timeControl, startsWith('40/5400+30:'));
      expect(request.category!.length, tobyMaxCadenceTextLength);
      expect(request.event!.length, tobyMaxSourceTextLength);
      expect(request.site, 's' * 999);
      expect(request.isSupported, isTrue);
      expect(tobyRating(tobyMaxRating + 1), isNull);
      expect(tobyRating(1), 1);
      expect(tobyRating(0), isNull);
      expect(tobyRating(-5), isNull);
    });

    test('session ids fit what Gamebase accepts', () {
      final pattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');
      for (var i = 0; i < 20; i++) {
        expect(newTobySession(), matches(pattern));
      }
      expect(newTobySession() == newTobySession(), isFalse);
    });

    test('games with other rules are never read', () {
      for (final variant in [null, 'Standard', 'From Position', 'Chess960']) {
        expect(tobyReadsVariant(variant), isTrue, reason: '$variant');
      }
      for (final variant in [
        'Crazyhouse',
        'Three-check',
        'King of the Hill',
        'Racing Kings',
      ]) {
        expect(tobyReadsVariant(variant), isFalse, reason: variant);
      }
    });
  });

  group('freestyle games are read once castling is standard', () {
    // Real games. Castling is written king to rook, as the board has it.
    ({String? startFen, List<String> moves})? line(
      String start,
      String moves,
    ) => tobyReadableLine(startFen: start, moves: moves.split(' '));

    test('both sides castled: from the move the second one castled', () {
      // Fecker - Schoppen, Grenke 2026: 9. O-O (ply 17), 10... O-O (ply 20).
      const start = 'rnbkqbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBKQBNR w KQkq - 0 1';
      const before =
          'd2d4 f7f5 b1c3 g8f6 e2e4 f5e4 c3e4 b8c6 g1f3 e7e6 f1b5 f8e7 '
          'e1e2 a7a6 b5c6 b7c6 d1h1 e8g6 e4c5';
      expect(line(start, 'd2d4'), isNull);
      expect(line(start, before), isNull);
      final ready = line(start, '$before d8h8')!;
      expect(
        ready.startFen,
        'r1b2rk1/2ppb1pp/p1p1pnq1/2N5/3P4/5N2/PPP1QPPP/R1B2RK1 w - - 4 11',
      );
      expect(ready.moves, isEmpty);
      // Later moves follow that same start.
      final later = line(start, '$before d8h8 c2c4 a6a5')!;
      expect(later.startFen, ready.startFen);
      expect(later.moves, ['c2c4', 'a6a5']);
    });

    test('a king that walks loses the right too, whatever the tag says', () {
      // Carlsen - Caruana, Singapore 2024, tagged Standard: Black castled at
      // ply 20, White's king went to d2 at ply 23.
      const start = 'nnbrkrqb/pppppppp/8/8/8/8/PPPPPPPP/NNBRKRQB w KQkq - 0 1';
      const before =
          'f2f4 a8b6 b1c3 f7f5 a1b3 b8a6 d2d3 c7c6 c1e3 g7g5 f4g5 e7e5 '
          'g2g4 f5f4 e3b6 a7b6 g1b6 g8g5 b3a5 e8f8 h1e4 g5h4';
      expect(line(start, before), isNull);
      expect(
        line(start, '$before e1d2')!.startFen,
        '2br1rkb/1p1p3p/nQp5/N3p3/4BpPq/2NP4/PPPKP2P/3R1R2 b - - 5 12',
      );
      expect(tobyReadsWholeGame('Standard', startFen: start), isFalse);
    });

    test('a right left on the usual squares is an ordinary castle', () {
      // Keymer - Yakubboev, Grenke 2026: White castled; Black's king is on
      // e8 and only the h-rook has not moved.
      const start = 'nrbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/NRBQKBNR w KQkq - 0 1';
      const before =
          'e2e4 d7d5 e4e5 c8f5 a1b3 e7e6 g1e2 d8h4 d2d3 c7c5 e2f4 h7h6 '
          'c1e3 b8c8 f1e2 a8b6';
      expect(line(start, before), isNull);
      final ready = line(start, '$before e1h1')!;
      expect(ready.startFen!.split(' ')[2], 'k');
    });

    test('castling still possible to the end: never', () {
      // Laemmel - Duda, Grenke 2026: only Black castled.
      expect(
        line(
          'rkqrbbnn/pppppppp/8/8/8/8/PPPPPPPP/RKQRBBNN w KQkq - 0 1',
          'd2d4 d7d5 e2e3 f7f6 f2f3 e7e5 e1g3 c8e6 h1f2 e8g6 f1d3 d8d7 '
              'g1h3 b8a8 d4e5 f6e5',
        ),
        isNull,
      );
    });

    test('of the 960 set-ups, 18 are read from the first move', () {
      final setUps = <String>{};
      void place(String row, List<String> left) {
        if (left.isEmpty) {
          final bishops = [
            for (var i = 0; i < 8; i++)
              if (row[i] == 'b') i,
          ];
          final king = row.indexOf('k');
          if ((bishops[0] + bishops[1]).isOdd &&
              row.indexOf('r') < king &&
              king < row.lastIndexOf('r')) {
            setUps.add(row);
          }
          return;
        }
        for (final piece in left.toSet()) {
          place('$row$piece', [...left]..remove(piece));
        }
      }

      place('', 'rnbqkbnr'.split(''));
      expect(setUps, hasLength(960));
      final read = [
        for (final row in setUps)
          if (tobyReadableLine(
                startFen:
                    '$row/pppppppp/8/8/8/8/PPPPPPPP/${row.toUpperCase()} '
                    'w KQkq - 0 1',
                moves: const [],
              ) !=
              null)
            row,
      ];
      expect(read, hasLength(18));
      expect(read, everyElement(matches(r'^r...k..r$')));
    });

    test('standard games are sent as they always were', () {
      const moves = ['e2e4', 'e7e5'];
      expect(tobyReadableLine(startFen: null, moves: moves)!.moves, moves);
      const endgame = '8/8/4k3/8/8/3K4/8/R7 w - - 12 60';
      final fromEndgame = tobyReadableLine(startFen: endgame, moves: ['a1a5'])!;
      expect(fromEndgame.startFen, endgame);
      expect(fromEndgame.moves, ['a1a5']);
    });

    test('nothing is asked about an unknown start or a broken line', () {
      expect(
        tobyReadableLine(startFen: null, moves: const [], startIsKnown: false),
        isNull,
      );
      expect(
        line(
          'rnbkqbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBKQBNR w KQkq - 0 1',
          'e2e5',
        ),
        isNull,
      );
    });
  });

  group('the reading', () {
    test('parses, sorts by probability, and formats', () {
      final reading = TobyReading.fromJson(_payload())!;
      expect(reading.isFinal, isTrue);
      expect(reading.sideToMove, Side.white);
      expect(reading.candidates.map((c) => c.san), ['e4', 'd4']);
      final top = reading.candidates.first;
      expect(top.percentage, '71.0%');
      expect(top.priorDiffers, isTrue);
      expect(reading.candidate('d2d4')!.priorDiffers, isTrue);
      expect(top.wdl!.percentages, (white: 30, draw: 55, black: 15));
      expect(reading.positionWdl!.percentages, (
        white: 28,
        draw: 57,
        black: 15,
      ));
      expect(reading.otherMoveCount, 18);
      expect(reading.inputs!.label, '2650 v 2610 · Classical');
      expect(tobyPercentage(0.0004), '<0.1%');
      expect(tobyPercentage(0), '0.0%');
      // A certainty drops its decimal so it fits the column "99.9%" does.
      expect(tobyPercentage(1), '100%');
      expect(tobyPercentage(0.9996), '100%');
      expect(tobyPercentage(0.9994), '99.9%');
    });

    test('unknown ratings read as such', () {
      final json = _payload()
        ..['inputs'] = {
          'whiteRating': 2000,
          'blackRating': 2000,
          'ratingsKnown': false,
          'timeControl': 'rapid',
          'ratingSource': 'FIDE',
          'baseTimeSeconds': null,
          'incrementSeconds': null,
        };
      expect(
        TobyReading.fromJson(json)!.inputs!.label,
        'Ratings unknown · Rapid',
      );
    });

    test('outcomes in per mille are normalised, and add up to 100', () {
      final wdl = TobyWdl.fromJson({'white': 333, 'draw': 333, 'black': 334})!;
      expect(wdl.white + wdl.draw + wdl.black, closeTo(1, 1e-9));
      final shown = wdl.percentages;
      expect(shown.white + shown.draw + shown.black, 100);
    });

    test('the verdict rounds the same way in every client and adds up to '
        '100', () {
      ({int white, int draw, int black}) shown(double w, double d, double b) =>
          TobyWdl(white: w, draw: d, black: b).percentages;
      // Rounded separately this would be 31 + 47 + 23 = 101.
      expect(shown(0.305, 0.465, 0.23), (white: 31, draw: 46, black: 23));
      // 0.145 is 14.4999… percent in floating point and 0.855 is 85.5; each
      // is first rounded to a thousandth of a percent, so the two halves tie
      // and the point goes to Draw, as it does wherever the arithmetic
      // differs.
      expect(shown(0, 0.145, 0.855), (white: 0, draw: 15, black: 85));
      expect(shown(0.005, 0.035, 0.96), (white: 1, draw: 3, black: 96));
      // Ties go to White, then Draw, then Black.
      expect(shown(0.335, 0.335, 0.33), (white: 34, draw: 33, black: 33));
      expect(shown(0.3, 0.355, 0.345), (white: 30, draw: 36, black: 34));
      expect(shown(1 / 3, 1 / 3, 1 / 3), (white: 34, draw: 33, black: 33));
      for (var i = 0; i < 200; i++) {
        final w = (i * 37 % 101) / 100;
        final d = (1 - w) * ((i * 13 % 97) / 96);
        final total = shown(w, d, 1 - w - d);
        expect(total.white + total.draw + total.black, 100, reason: '$i');
      }
    });

    test('a half-valid reading is never shown', () {
      Map<String, dynamic> broken(void Function(Map<String, dynamic>) edit) {
        final json = _payload();
        edit(json);
        return json;
      }

      expect(
        TobyReading.fromJson(broken((json) => json['stage'] = 'maybe')),
        isNull,
      );
      expect(
        TobyReading.fromJson(
          broken((json) => (json['moves'] as List).first['probability'] = 1.5),
        ),
        isNull,
      );
      expect(
        TobyReading.fromJson(
          broken((json) => (json['moves'] as List).first['uci'] = 'P@e4'),
        ),
        isNull,
      );
      expect(
        TobyReading.fromJson(broken((json) => json['positionWdl'] = 'even')),
        isNull,
      );
      expect(
        TobyReading.fromJson(broken((json) => json.remove('sideToMove'))),
        isNull,
      );
    });

    test('answers map to what the loop does next', () {
      expect(
        interpretTobyReply(_reply(200, _payload())),
        isA<TobyReplyReading>().having(
          (outcome) => outcome.reading.isFinal,
          'final',
          isTrue,
        ),
      );
      expect(
        interpretTobyReply(_reply(202, _payload(stage: 'network'))),
        isA<TobyReplyReading>().having(
          (outcome) => outcome.reading.isFinal,
          'final',
          isFalse,
        ),
      );
      expect(
        interpretTobyReply(
          _reply(202, {'status': 'pending', 'reason': 'busy'}),
        ),
        isA<TobyReplyPending>().having(
          (outcome) => outcome.wait,
          'wait',
          const Duration(seconds: 2),
        ),
      );
      expect(
        interpretTobyReply(
          _reply(202, {
            'status': 'pending',
            'reason': 'queued',
          }, const Duration(seconds: 3)),
        ),
        isA<TobyReplyPending>().having(
          (outcome) => outcome.wait,
          'wait',
          const Duration(seconds: 3),
        ),
      );
      expect(
        interpretTobyReply(_reply(401, {'error': 'unauthorized'})),
        isA<TobyReplyDenied>().having((o) => o.signIn, 'signIn', isTrue),
      );
      expect(
        interpretTobyReply(_reply(403, {'error': 'premium_required'})),
        isA<TobyReplyDenied>().having((o) => o.signIn, 'signIn', isFalse),
      );
      expect(
        interpretTobyReply(_reply(403, {'error': 'unauthorized'})),
        isA<TobyReplyDenied>().having((o) => o.signIn, 'signIn', isTrue),
      );
      expect(
        interpretTobyReply(_reply(403)),
        isA<TobyReplyDenied>().having((o) => o.signIn, 'signIn', isFalse),
      );
      for (final status in [429, 502, 503, 504]) {
        expect(
          interpretTobyReply(_reply(status)),
          isA<TobyReplyFailed>().having((o) => o.retryable, 'retryable', true),
        );
      }
      expect(
        interpretTobyReply((statusCode: null, data: null, retryAfter: null)),
        isA<TobyReplyFailed>().having((o) => o.retryable, 'retryable', true),
      );
      for (final status in [204, 400, 404]) {
        expect(
          interpretTobyReply(_reply(status)),
          isA<TobyReplyFailed>().having((o) => o.retryable, 'retryable', false),
        );
      }
    });

    test('the memory keeps the 256 most recently used readings', () {
      final cache = TobyReadingCache(3);
      final reading = TobyReading.fromJson(_payload())!;
      for (final key in ['a', 'b', 'c']) {
        cache.store(key, reading);
      }
      expect(cache.lookup('a'), same(reading));
      cache.store('d', reading);
      expect(cache.lookup('b'), isNull);
      expect(cache.lookup('a'), same(reading));
      expect(cache.length, 3);
      expect(tobyReadingCache.capacity, 256);
    });
  });

  group('the repository call', () {
    late RequestOptions sent;

    GamebaseRepository repositoryAnswering(
      void Function(RequestOptions, RequestInterceptorHandler) answer,
    ) {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              sent = options;
              answer(options, handler);
            },
          ),
        );
      return GamebaseRepository(
        dio,
        baseUrl: 'http://example.test',
        apiKey: 'test-key',
      );
    }

    test('waits longer than a held poll on every platform', () async {
      final repository = repositoryAnswering(
        (options, handler) => handler.resolve(
          Response<Object?>(
            requestOptions: options,
            statusCode: 202,
            data: {'status': 'pending', 'reason': 'queued'},
            headers: Headers.fromMap({
              'retry-after': ['1'],
            }),
          ),
        ),
      );
      final reply = await repository.getTobyReading(
        TobyRequest(
          moves: const ['e2e4'],
        ).toBody(session: _session, have: TobyHave.none),
        CancelToken(),
      );

      expect(sent.path, 'http://example.test/api/next-move');
      expect(sent.method, 'POST');
      expect(sent.receiveTimeout, GamebaseRepository.tobyReceiveTimeout);
      expect(
        GamebaseRepository.tobyReceiveTimeout,
        greaterThanOrEqualTo(const Duration(seconds: 12)),
      );
      expect(sent.headers.containsKey('Cache-Control'), isFalse);
      expect(reply.statusCode, 202);
      expect(reply.retryAfter, const Duration(seconds: 1));
      expect(reply.data!['reason'], 'queued');
    });

    test(
      'a refusal comes back as its status, and a re-check skips caches',
      () async {
        final repository = repositoryAnswering(
          (options, handler) => handler.reject(
            DioException.badResponse(
              statusCode: 403,
              requestOptions: options,
              response: Response<Object?>(
                requestOptions: options,
                statusCode: 403,
                data: {'error': 'premium_required'},
              ),
            ),
          ),
        );
        final reply = await repository.getTobyReading(
          TobyRequest(
            moves: const [],
          ).toBody(session: _session, have: TobyHave.none),
          CancelToken(),
          recheckAccess: true,
        );
        expect(sent.headers['Cache-Control'], 'no-cache');
        expect(reply.statusCode, 403);
        expect(reply.data!['error'], 'premium_required');
        expect(interpretTobyReply(reply), isA<TobyReplyDenied>());
      },
    );
  });
}
