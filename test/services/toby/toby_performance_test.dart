import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report_store.dart';
import 'package:chessever2/screens/chessboard/game_review/server_game_report.dart';
import 'package:chessever2/services/toby/toby_performance.dart';
import 'package:chessever2/services/toby/toby_prediction.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const _afterE4 = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
const _afterE5 = 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
const _afterNf3 =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';

GameReportLine _cp(int cp, [List<String> moves = const []]) =>
    GameReportLine(moves: moves, depth: 20, centipawns: cp);

GameReportLine _mate(int mate) =>
    GameReportLine(moves: const [], depth: 20, mate: mate);

GameReportPosition _at(String fen, List<GameReportLine> lines) =>
    GameReportPosition(fen: fen, lines: lines);

GameAnalysisReport _report(
  List<GameReportPosition> positions, {
  String fingerprint = 'fp-1',
}) => GameAnalysisReport(
  fingerprint: fingerprint,
  positions: positions,
  moves: const [],
  whiteAccuracy: 90,
  blackAccuracy: 80,
  generatedAt: DateTime.utc(2026),
);

Map<String, dynamic> _side(
  int rating,
  String display, {
  String method = 'moves',
}) => {
  'rating': rating,
  'display': display,
  'method': method,
  'moves': 24,
  'sd': 180.5,
};

Map<String, dynamic> _body() => {
  'model': 'toby2-level-v1',
  'cadence': 'classical',
  'white': _side(2480, '2480', method: 'rated'),
  'black': _side(2550, '2500+'),
};

GamebaseTobyReply _reply(
  int? status, [
  Map<String, dynamic>? data,
  Duration? retryAfter,
]) => (statusCode: status, data: data, retryAfter: retryAfter);

TobyPerformanceRequest _request({
  int? whiteRating = 2500,
  String? timeControl = '5400+30',
  List<TobyMoveValues?>? values = const [(best: 30, played: 25), null],
}) => TobyPerformanceRequest(
  moves: const ['e2e4', 'e7e5'],
  values: values,
  whiteRating: whiteRating,
  timeControl: timeControl,
);

TobyPerformanceQuery _query({TobyPerformanceRequest? request}) =>
    TobyPerformanceQuery(fingerprint: 'fp-1', request: request ?? _request());

void main() {
  setUp(tobyPerformanceMemory.clear);

  group('values from the report', () {
    test('mover terms: White as is, Black negated, played from the next '
        'position', () {
      final report = _report([
        _at(_start, [_cp(30)]),
        _at(_afterE4, [_cp(25)]),
        _at(_afterE5, [_cp(40)]),
      ]);
      expect(tobyPerformanceValues(report, const ['e2e4', 'e7e5']), [
        (best: 30, played: 25),
        (best: -25, played: -40),
      ]);
    });

    test('prefers the played move\'s own MultiPV line, castling either '
        'way', () {
      final report = _report([
        _at(_start, [
          _cp(35, const ['d2d4']),
          _cp(20, const ['e2e4']),
        ]),
        _at(_afterE4, [_cp(-500)]),
      ]);
      expect(tobyPerformanceValues(report, const ['e2e4']), [
        (best: 35, played: 20),
      ]);

      const castled = 'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1';
      final castle = _report([
        _at(castled, [
          _cp(10, const ['a1a8']),
          _cp(5, const ['e1g1']),
        ]),
        _at(castled.replaceFirst(' w ', ' b '), [_cp(-90)]),
      ]);
      expect(tobyPerformanceValues(castle, const ['e1h1']), [
        (best: 10, played: 5),
      ]);
    });

    test('mates are +-10000 in the mover\'s terms; scores are clamped', () {
      final report = _report([
        _at(_afterE5, [_mate(3)]),
        _at(_afterNf3, [_mate(0)]),
        _at(_start, [_cp(-20000)]),
      ]);
      // Move 1 (White): best is White's mate; played reaches a position where
      // the side to move (Black) is mated. Move 2 (Black): best = -(+10000),
      // played = -(-20000) clamped to 10000.
      expect(tobyPerformanceValues(report, const ['g1f3', 'b8c6']), [
        (best: 10000, played: 10000),
        (best: -10000, played: 10000),
      ]);
    });

    test('a Black mover whose best line is a mate against him', () {
      final report = _report([
        _at(_afterE4, [_mate(2)]),
        _at(_afterE5, [_cp(150)]),
      ]);
      expect(tobyPerformanceValues(report, const ['e7e5']), [
        (best: -10000, played: -150),
      ]);
    });

    test('a missing evaluation is null, and so is a move past the report', () {
      final report = _report([
        _at(_start, [_cp(30)]),
        _at(_afterE4, [const GameReportLine(moves: [], depth: 0)]),
      ]);
      expect(tobyPerformanceValues(report, const ['e2e4', 'e7e5']), [
        null,
        null,
      ]);
    });
  });

  group('request', () {
    test('version 1 body with values and the raw game facts', () {
      final request = TobyPerformanceRequest(
        startFen: _start,
        moves: const ['e2e4', 'e7e5'],
        values: const [(best: 30, played: 25), null],
        whiteRating: 2500,
        blackRating: 0,
        timeControl: ' 5400+30 ',
        site: 'Wijk aan Zee',
      );
      expect(request.toBody(), {
        'version': 1,
        'moves': ['e2e4', 'e7e5'],
        'values': [
          {'best': 30, 'played': 25},
          null,
        ],
        'game': {
          'whiteRating': 2500,
          'blackRating': null,
          'timeControl': '5400+30',
          'category': null,
          'site': 'Wijk aan Zee',
          'event': null,
        },
      });
      expect(request.isSupported, isTrue);
    });

    test('values are left out when none is known or the lengths differ', () {
      expect(
        TobyPerformanceRequest(
          moves: const ['e2e4'],
          values: const [null],
        ).toBody().containsKey('values'),
        isFalse,
      );
      expect(
        TobyPerformanceRequest(
          moves: const ['e2e4', 'e7e5'],
          values: const [(best: 1, played: 1)],
        ).toBody().containsKey('values'),
        isFalse,
      );
    });

    test('an empty or over-long game is not supported', () {
      expect(TobyPerformanceRequest(moves: const []).isSupported, isFalse);
      expect(
        TobyPerformanceRequest(
          moves: List.filled(tobyMaxMoves + 1, 'g1f3'),
        ).isSupported,
        isFalse,
      );
    });

    test('the game facts and the values are part of the basis', () {
      final base = _request();
      expect(_request().basis, base.basis);
      expect(_request(whiteRating: 2300).basis, isNot(base.basis));
      expect(_request(timeControl: '180+2').basis, isNot(base.basis));
      expect(
        _request(values: const [(best: 30, played: 0), null]).basis,
        isNot(base.basis),
      );
    });
  });

  group('query for a report', () {
    final game = ChessGame.fromPgn(
      'toby-query',
      '[White "Ada"]\n[Black "Grace"]\n[WhiteElo "2410"]\n[BlackElo "2390"]\n'
          '[TimeControl "5400+30"]\n[Site "Wijk aan Zee NED"]\n'
          '[Event "Tata Steel"]\n\n1. e4 e5 *',
    );
    GameAnalysisReport reportFor(ChessGame game) => _report([
      _at(game.startingFen, [_cp(30)]),
      _at(game.mainline[0].fen, [_cp(25)]),
      _at(game.mainline[1].fen, [_cp(40)]),
    ], fingerprint: gameReportFingerprint(game));

    test('the same facts as the board\'s Toby reading', () {
      final query = tobyPerformanceQueryForReport(
        reportFor(game),
        game,
        whiteRating: 2500,
        blackRating: 0,
        category: 'Classical',
      )!;
      final body = query.request.toBody();
      expect(body['moves'], ['e2e4', 'e7e5']);
      expect(body.containsKey('fen'), isFalse);
      expect(body['values'], [
        {'best': 30, 'played': 25},
        {'best': -25, 'played': -40},
      ]);
      expect(body['game'], {
        // The game's own rating first, the PGN header when it has none.
        'whiteRating': 2500,
        'blackRating': 2390,
        'timeControl': '5400+30',
        'category': 'Classical',
        'site': 'Wijk aan Zee NED',
        'event': 'Tata Steel',
      });
      expect(query.fingerprint, gameReportFingerprint(game));
    });

    test('nothing for another game\'s report or a variant', () {
      expect(
        tobyPerformanceQueryForReport(
          _report(const [], fingerprint: 'other'),
          game,
        ),
        isNull,
      );
      final chess960 = ChessGame.fromPgn(
        'toby-960',
        '[Variant "Chess960"]\n\n1. e4 e5 *',
      );
      expect(
        tobyPerformanceQueryForReport(reportFor(chess960), chess960),
        isNull,
      );
    });
  });

  group('parsing', () {
    test('reads the Gamebase body and round-trips it', () {
      final performance = TobyPerformance.fromJson(_body())!;
      expect(performance.model, 'toby2-level-v1');
      expect(performance.cadence, TobyCadence.classical);
      expect(performance.white!.display, '2480');
      expect(performance.white!.method, TobyPerformanceMethod.rated);
      expect(performance.black!.rating, 2550);
      expect(performance.black!.sd, 180.5);
      expect(TobyPerformance.fromJson(performance.toJson()), performance);
    });

    test('a null or malformed side has no estimate; a bad envelope is '
        'null', () {
      final performance = TobyPerformance.fromJson({
        ..._body(),
        'white': null,
        'black': {..._side(2100, '2100'), 'method': 'guess'},
      })!;
      expect(performance.white, isNull);
      expect(performance.black, isNull);
      expect(performance.hasEstimate, isFalse);
      expect(
        TobyPerformance.fromJson({..._body(), 'cadence': 'bullet'}),
        isNull,
      );
      expect(TobyPerformance.fromJson({..._body(), 'model': 3}), isNull);
      expect(TobyPerformance.fromJson('nope'), isNull);
    });

    test('the report JSON field is optional', () {
      expect(tobyPerformanceFromServerJson(const {}), isNull);
      expect(
        tobyPerformanceFromServerJson({
          'tobyPerformance': _body(),
        })!.white!.rating,
        2480,
      );
    });
  });

  group('replies', () {
    test('200, 202, refusals and failures', () {
      expect(
        interpretTobyPerformanceReply(_reply(200, _body())),
        isA<TobyPerformanceReady>(),
      );
      expect(
        interpretTobyPerformanceReply(_reply(200, {'model': 'x'})),
        isA<TobyPerformanceFailed>().having((r) => r.retryable, 'retry', false),
      );
      expect(
        interpretTobyPerformanceReply(
          _reply(202, {
            'status': 'pending',
            'progress': {'done': 8, 'total': 40},
          }, const Duration(seconds: 3)),
        ),
        isA<TobyPerformancePending>()
            .having((r) => r.wait, 'wait', const Duration(seconds: 3))
            .having((r) => r.done, 'done', 8)
            .having((r) => r.total, 'total', 40),
      );
      expect(
        (interpretTobyPerformanceReply(
                  _reply(202, null, const Duration(minutes: 5)),
                )
                as TobyPerformancePending)
            .wait,
        const Duration(seconds: 30),
      );
      expect(
        interpretTobyPerformanceReply(_reply(401)),
        isA<TobyPerformanceDenied>().having((r) => r.signIn, 'signIn', true),
      );
      expect(
        interpretTobyPerformanceReply(
          _reply(403, {'error': 'premium_required'}),
        ),
        isA<TobyPerformanceDenied>().having((r) => r.signIn, 'signIn', false),
      );
      for (final status in [null, 429, 503]) {
        expect(
          interpretTobyPerformanceReply(_reply(status)),
          isA<TobyPerformanceFailed>().having((r) => r.retryable, 'r', true),
        );
      }
      expect(
        interpretTobyPerformanceReply(_reply(400)),
        isA<TobyPerformanceFailed>().having((r) => r.retryable, 'r', false),
      );
    });
  });

  group('waiting', () {
    /// The state [after] a while of a game Gamebase reads eight moves of every
    /// [chunk], and its estimate once it is through.
    TobyPerformanceState after(Duration after, {required Duration chunk}) {
      late TobyPerformanceState state;
      fakeAsync((async) {
        final container = ProviderContainer(
          overrides: [
            gamebaseRepositoryProvider.overrideWithValue(
              _SlowGamebase(() => async.elapsed, chunk),
            ),
            tobyPerformanceStoreProvider.overrideWithValue(_NoStore()),
          ],
        );
        final query = TobyPerformanceQuery(
          fingerprint: 'slow-$chunk',
          request: TobyPerformanceRequest(moves: const ['e2e4', 'e7e5']),
        );
        container.listen(tobyPerformanceProvider(query), (_, _) {});
        async.elapse(after);
        state = container.read(tobyPerformanceProvider(query));
        container.dispose();
      });
      return state;
    }

    test('a long game is waited for while Gamebase gets on with it', () {
      const chunk = Duration(seconds: 27);
      expect(
        after(const Duration(minutes: 3), chunk: chunk).status,
        TobyPerformanceStatus.loading,
      );
      expect(
        after(const Duration(minutes: 8), chunk: chunk).status,
        TobyPerformanceStatus.ready,
      );
    });

    test('one that stands still, or takes for ever, is given up', () {
      expect(
        after(const Duration(minutes: 3), chunk: const Duration(hours: 1)),
        TobyPerformanceState.failed,
      );
      expect(
        after(const Duration(minutes: 11), chunk: const Duration(seconds: 90)),
        TobyPerformanceState.failed,
      );
    });
  });

  group('display', () {
    test('hidden, loading, ready and a side without an estimate', () {
      expect(tobyRatingCells(null), isNull);
      expect(tobyRatingCells(TobyPerformanceState.unavailable), isNull);
      expect(tobyRatingCells(TobyPerformanceState.loading), (
        white: '…',
        black: '…',
        loading: true,
      ));
      final oneSide = TobyPerformance.fromJson({..._body(), 'white': null})!;
      expect(tobyRatingCells(TobyPerformanceState.ready(oneSide)), (
        white: 'N/A',
        black: '2500+',
        loading: false,
      ));
      final empty = TobyPerformance.fromJson({
        ..._body(),
        'white': null,
        'black': null,
      })!;
      expect(tobyRatingCells(TobyPerformanceState.ready(empty)), isNull);
      // Asked and nothing came: the row stays and says so.
      expect(tobyRatingCells(TobyPerformanceState.failed), (
        white: 'N/A',
        black: 'N/A',
        loading: false,
      ));
    });

    test('the screen-reader label says the state, never the glyph', () {
      String label(TobyPerformanceState? state) =>
          tobyRatingSemanticsLabel(state, white: 'Ada', black: 'Grace');
      expect(
        label(TobyPerformanceState.loading),
        startsWith('Toby Rating: Ada loading, Grace loading.'),
      );
      expect(
        label(TobyPerformanceState.failed),
        startsWith('Toby Rating: Ada not available, Grace not available.'),
      );
      final oneSide = TobyPerformance.fromJson({..._body(), 'white': null})!;
      expect(
        label(TobyPerformanceState.ready(oneSide)),
        startsWith('Toby Rating: Ada not available, Grace 2500+.'),
      );
      expect(label(TobyPerformanceState.loading), isNot(contains('—')));
      expect(label(null), contains('toby.tribychess.org'));
    });
  });

  group('memory', () {
    final performance = TobyPerformance.fromJson(_body())!;

    test('same moves, other facts: no cross-hit', () {
      tobyPerformanceMemory.store(_query(), performance);
      expect(tobyPerformanceMemory.lookup(_query()), performance);
      expect(
        tobyPerformanceMemory.lookup(
          _query(request: _request(whiteRating: 2300)),
        ),
        isNull,
      );
      expect(
        tobyPerformanceMemory.lookup(
          _query(request: _request(timeControl: '180+2')),
        ),
        isNull,
      );
    });

    test('the Worker\'s estimate serves only the ratings it was sent', () {
      tobyPerformanceMemory.storeFromReport(
        'fp-1',
        performance,
        whiteRating: 2500,
      );
      expect(tobyPerformanceMemory.lookup(_query()), performance);
      expect(
        tobyPerformanceMemory.lookup(
          _query(request: _request(whiteRating: 2300)),
        ),
        isNull,
      );
    });
  });

  group('store', () {
    final basis = _request().basis;
    final performance = TobyPerformance.fromJson(_body())!;
    GameAnalysisReport report() => _report([
      _at(_start, [_cp(30)]),
    ]);

    test(
      'kept beside the report, across a cold start and a second save',
      () async {
        final store = GameAnalysisReportStore.memory();
        await store.save(report());
        await store.saveTobyPerformance('fp-1', performance, basis: basis);
        await store.flush();

        store.clearHotCacheForTest();
        expect(
          await store.loadTobyPerformance('fp-1', basis: basis),
          performance,
        );

        // A later save of the same report (the LRU touch on load does one)
        // keeps the estimate, even with nothing in the session tier.
        store.clearHotCacheForTest();
        await store.save(report());
        await store.flush();
        store.clearHotCacheForTest();
        expect((await store.load('fp-1'))?.fingerprint, 'fp-1');
        await store.flush();
        store.clearHotCacheForTest();
        expect(
          await store.loadTobyPerformance('fp-1', basis: basis),
          performance,
        );
      },
    );

    test('another basis never reads it', () async {
      final store = GameAnalysisReportStore.memory();
      await store.save(report());
      await store.saveTobyPerformance('fp-1', performance, basis: basis);
      await store.flush();
      final other = _request(whiteRating: 2300).basis;
      expect(await store.loadTobyPerformance('fp-1', basis: other), isNull);
      store.clearHotCacheForTest();
      expect(await store.loadTobyPerformance('fp-1', basis: other), isNull);
    });

    test('an estimate that arrives before its report joins it', () async {
      final store = GameAnalysisReportStore.memory();
      await store.saveTobyPerformance('fp-1', performance, basis: basis);
      await store.save(report());
      await store.flush();
      store.clearHotCacheForTest();
      expect(
        await store.loadTobyPerformance('fp-1', basis: basis),
        performance,
      );
    });

    test('older rows lack it; another model is read again', () {
      final json = gameAnalysisReportToJson(report());
      expect(json.containsKey('tobyPerformance'), isFalse);
      expect(gameReportTobyPerformanceFromJson(json), isNull);
      expect(gameAnalysisReportFromJson(json)?.fingerprint, 'fp-1');
      expect(
        gameReportTobyPerformanceFromJson({
          'tobyPerformance': {..._body(), 'model': 'toby2-level-v0'},
          'tobyPerformanceBasis': basis,
        }),
        isNull,
      );
      expect(
        gameReportTobyPerformanceFromJson({'tobyPerformance': _body()}),
        isNull,
      );
      final withToby = gameAnalysisReportToJson(
        report(),
        toby: (basis: basis, performance: performance),
      );
      expect(gameAnalysisReportFromJson(withToby)?.fingerprint, 'fp-1');
      expect(
        gameReportTobyPerformanceFromJson(withToby)?.performance,
        performance,
      );
    });
  });
}

/// Reads 17 pieces of a game, one every [chunk].
class _SlowGamebase implements GamebaseRepository {
  _SlowGamebase(this.elapsed, this.chunk);

  final Duration Function() elapsed;
  final Duration chunk;

  @override
  bool get hasApiKey => true;

  @override
  Future<GamebaseTobyReply> getTobyPerformance(
    Map<String, Object?> body,
    CancelToken cancelToken, {
    bool recheckAccess = false,
  }) async {
    final done = elapsed().inMilliseconds ~/ chunk.inMilliseconds;
    return done >= 17
        ? _reply(200, _body())
        : _reply(202, {
            'status': 'pending',
            'progress': {'done': done * 8, 'total': 136},
          }, const Duration(seconds: 10));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoStore implements GameAnalysisReportStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<TobyPerformance?>.value();
}
