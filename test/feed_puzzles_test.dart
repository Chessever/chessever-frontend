import 'dart:convert';
import 'dart:math' as math;

import 'package:chessever2/config/app_environment.dart';
import 'package:chessever2/config/puzzle_service_config.dart';
import 'package:chessever2/screens/feed/puzzles/feed_puzzle.dart';
import 'package:chessever2/screens/feed/puzzles/puzzle_repository.dart';
import 'package:chessever2/screens/feed/puzzles/puzzle_service_client.dart';
import 'package:chessever2/screens/feed/puzzles/puzzle_session.dart';
import 'package:chessever2/screens/feed/puzzles/puzzle_store.dart';
import 'package:chessever2/screens/feed/puzzles/puzzle_widgets.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const String _base = 'https://race.example.dev';

/// Lichess's daily puzzle 5JAJ1 as the puzzle service sends it: the position
/// BEFORE White's setup move Nxf3, then the setup move and the solution.
const Map<String, Object?> _dailyRow = {
  'id': 4211,
  'source_id': '5JAJ1',
  'fen': '5bk1/p5pp/1p2p3/1Pp1B1P1/2P2PpP/P3rbR1/8/2K3N1 w - - 0 31',
  'moves': 'g1f3 g4f3 c1d2 f3f2 g3e3 f2f1q',
  'rating': 1939,
  'themes': ['endgame', 'advancedPawn', 'crushing', 'long', 'promotion'],
  'opening_tags': [],
  'game_url': 'https://lichess.org/jWjInszN/black#61',
};

const String _backRankFen = '6k1/6pp/8/8/8/8/8/RR4K1 b - - 0 1';

/// A back-rank mate in one as a service row, under [id].
Map<String, Object?> _row(Object id, {int rating = 1200}) => {
  'id': id,
  'source_id': 'L$id',
  'fen': _backRankFen,
  'moves': 'g8h8 a1a8',
  'rating': rating,
  'themes': ['mateIn1', 'backRankMate'],
  'opening_tags': ['Kings_Pawn_Game', 'Kings_Pawn_Game_Other'],
  'game_url': 'https://lichess.org/abcdefgh#$id',
};

String _ce(int n) => '$kPuzzleServiceIdPrefix$n';

/// Black plays Kh8; White mates on the back rank. Both Ra8# and Rb8# mate,
/// the solution only lists Ra8#.
const FeedPuzzle _backRank = FeedPuzzle(
  id: 'backrank',
  fen: _backRankFen,
  initialMoveUci: 'g8h8',
  solution: ['a1a8'],
  rating: 900,
  themes: ['mateIn1', 'mate', 'backRankMate', 'oneMove', 'endgame'],
);

/// White's answer is to castle short; the reply and recapture follow.
const FeedPuzzle _castle = FeedPuzzle(
  id: 'castle',
  fen: 'r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1',
  initialMoveUci: 'a8b8',
  solution: ['e1g1', 'b8b1', 'f1b1'],
  rating: 1200,
  openingTags: ['Sicilian_Defense', 'Sicilian_Defense_Najdorf_Variation'],
  gameUrl: 'https://lichess.org/castle00#1',
);

/// A fake puzzle service. Each feed request answers `limit` rows with ids
/// that continue where the last answer stopped (1, 2, 3, ...), unless
/// [fixedPage] pins what an unseeded request returns.
class _FakeService {
  final List<Uri> requests = [];
  bool online = true;
  Duration delay = Duration.zero;
  int _next = 0;
  List<Map<String, Object?>>? fixedPage;

  http.Client get http_ => MockClient((request) async {
    requests.add(request.url);
    if (!online) throw http.ClientException('offline');
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (request.url.path != PuzzleServiceClient.feedPath) {
      return http.Response('{"error":"not_found"}', 404);
    }
    final limit = int.parse(request.url.queryParameters['limit']!);
    final seeded = request.url.queryParameters.containsKey('seed');
    final rows = !seeded && fixedPage != null
        ? fixedPage!
        : [for (var i = 0; i < limit; i++) _row(++_next)];
    return http.Response(jsonEncode({'seed': 7, 'puzzles': rows}), 200);
  });

  PuzzleServiceClient client({DateTime Function()? clock}) =>
      PuzzleServiceClient(baseUrl: _base, httpClient: http_, clock: clock);
}

void main() {
  group('parsePuzzleRow', () {
    test('reads a row: the position before the setup move, then the line', () {
      final puzzle = parsePuzzleRow(_dailyRow);

      expect(puzzle.id, 'ce:4211');
      expect(puzzle.sourceId, '5JAJ1');
      expect(puzzle.rating, 1939);
      expect(puzzle.themes, [
        'endgame',
        'advancedPawn',
        'crushing',
        'long',
        'promotion',
      ]);
      expect(
        puzzle.fen,
        '5bk1/p5pp/1p2p3/1Pp1B1P1/2P2PpP/P3rbR1/8/2K3N1 w - - 0 31',
      );
      expect(puzzle.initialMoveUci, 'g1f3');
      expect(puzzle.solution, ['g4f3', 'c1d2', 'f3f2', 'g3e3', 'f2f1q']);
      expect(puzzle.solver, Side.black);
      expect(puzzle.gameUrl, 'https://lichess.org/jWjInszN/black#61');
      expect(puzzle.white, isNull);

      final session = PuzzleSession(puzzle);
      expect(session.setupSan, 'Nxf3');
      expect(session.startPosition.turn, Side.black);
      expect(session.solverMoveCount, 3);
    });

    test('survives a cache round trip', () {
      final puzzle = parsePuzzleRow(_row(12));
      final back = FeedPuzzle.fromJson(jsonDecode(jsonEncode(puzzle.toJson())));
      expect(back, puzzle);
      expect(back!.sourceId, 'L12');
      expect(back.openingTags, ['Kings_Pawn_Game', 'Kings_Pawn_Game_Other']);
      expect(back.gameUrl, 'https://lichess.org/abcdefgh#12');
      expect(back.rating, 1200);
    });

    test('takes string ids, move lists, space-separated themes', () {
      final puzzle = parsePuzzleRow({
        ..._row(1),
        'id': 'abc',
        'moves': ['g8h8', 'a1a8'],
        'themes': 'mateIn1 short',
        'rating': '1450',
        'source_id': 99,
      });
      expect(puzzle.id, 'ce:abc');
      expect(puzzle.solution, ['a1a8']);
      expect(puzzle.themes, ['mateIn1', 'short']);
      expect(puzzle.rating, 1450);
      expect(puzzle.sourceId, '99');
    });

    test('keeps only https Lichess links', () {
      expect(
        parsePuzzleRow({
          ..._row(1),
          'game_url': 'http://lichess.org/x',
        }).gameUrl,
        isNull,
      );
      expect(
        parsePuzzleRow({
          ..._row(1),
          'game_url': 'https://example.com/lichess.org',
        }).gameUrl,
        isNull,
      );
      expect(parsePuzzleRow({..._row(1), 'game_url': null}).gameUrl, isNull);
    });

    test('rejects rows that are not playable puzzles', () {
      for (final bad in <Map<String, Object?>>[
        {..._row(1), 'moves': 'g8h8 a1b2'}, // not legal after the setup
        {..._row(1), 'moves': 'g8h8'}, // setup move only
        {..._row(1), 'moves': 'Kh8 Ra8#'}, // not UCI
        {..._row(1), 'fen': ''},
        {..._row(1), 'fen': 'not a fen'},
        {..._row(1)}..remove('id'),
      ]) {
        expect(
          () => parsePuzzleRow(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
      expect(() => parsePuzzleRow('row'), throwsFormatException);
    });

    test('a feed body skips bad rows and needs a puzzle list', () {
      final puzzles = parsePuzzleFeed({
        'seed': 3,
        'puzzles': [
          _row(1),
          {..._row(2), 'moves': 'e2e4'},
          _row(3),
        ],
      });
      expect(puzzles.map((p) => p.id), ['ce:1', 'ce:3']);
      expect(parsePuzzleFeed([_row(4)]).single.id, 'ce:4');
      expect(
        () => parsePuzzleFeed({'error': 'x'}),
        throwsA(isA<PuzzleServiceException>()),
      );
    });

    test('puzzles cached by earlier versions still read', () {
      final legacy = FeedPuzzle.fromJson({
        'id': '5JAJ1',
        'fen': _backRankFen,
        'solution': ['a1a8'],
        'initialMove': 'g8h8',
        'rating': 1939,
        'themes': ['endgame'],
        'gameUrl': 'https://lichess.org/jWjInszN/black#61',
        'daily': true,
        'plays': 52843,
        'perf': 'Rapid',
        'white': {'name': 'bathop1', 'rating': 1906},
      });
      expect(legacy, isNotNull);
      expect(legacy!.id, '5JAJ1');
      expect(legacy.perfName, 'Rapid');
      expect(legacy.white?.name, 'bathop1');
      expect(legacy.openingTags, isEmpty);
      expect(legacy.toJson().containsKey('daily'), isFalse);
    });
  });

  group('PuzzleSession', () {
    test(
      'walks the daily line, rejecting wrong moves and wrong promotions',
      () {
        final s = PuzzleSession(parsePuzzleRow(_dailyRow));

        final wrong = s.play(Move.parse('h7h6')!)!;
        expect(wrong.verdict, PuzzleVerdict.wrong);
        expect(s.step, 0);
        expect(s.position.fen, s.startPosition.fen);

        final first = s.play(Move.parse('g4f3')!)!;
        expect(first.verdict, PuzzleVerdict.correct);
        expect(first.san, 'gxf3');
        expect(s.replyDue, isTrue);
        expect(s.play(Move.parse('f3f2')!), isNull); // not the solver's turn

        final reply = s.advance()!;
        expect(reply.san, 'Kd2');
        expect(reply.bySolver, isFalse);

        expect(s.play(Move.parse('f3f2')!)!.verdict, PuzzleVerdict.correct);
        expect(s.advance()!.san, 'Rxe3');
        expect(s.solverMovesPlayed, 2);

        // The pawn must promote, and to the right piece.
        expect(s.play(Move.parse('f2f1')!), isNull);
        expect(s.play(Move.parse('f2f1n')!)!.verdict, PuzzleVerdict.wrong);
        final last = s.play(Move.parse('f2f1q')!)!;
        expect(last.verdict, PuzzleVerdict.solved);
        expect(last.san, 'f1=Q');
        expect(s.isSolved, isTrue);
        expect(s.solverMovesPlayed, 3);
        expect(s.play(Move.parse('a7a6')!), isNull);
      },
    );

    test('any mate is accepted, as on Lichess', () {
      final s = PuzzleSession(_backRank);
      expect(s.solver, Side.white);
      expect(s.hint, NormalMove(from: Square.a1, to: Square.a8));

      expect(s.play(Move.parse('a1a7')!)!.verdict, PuzzleVerdict.wrong);
      final alt = s.play(Move.parse('b1b8')!)!;
      expect(alt.verdict, PuzzleVerdict.solved);
      expect(alt.san, 'Rb8#');
      expect(s.isSolved, isTrue);

      s.reset();
      expect(s.play(Move.parse('a1a8')!)!.verdict, PuzzleVerdict.solved);
    });

    test('castling counts in either encoding', () {
      final s = PuzzleSession(_castle);
      // King-takes-rook, as a tap on the rook sends it.
      final attempt = s.play(NormalMove(from: Square.e1, to: Square.h1))!;
      expect(attempt.verdict, PuzzleVerdict.correct);
      expect(attempt.san, 'O-O');
      expect(attempt.move, NormalMove(from: Square.e1, to: Square.g1));

      s.reset();
      expect(s.play(Move.parse('e1g1')!)!.verdict, PuzzleVerdict.correct);
    });

    test('showing the answer plays it out without counting as solved', () {
      final s = PuzzleSession(_castle)..beginReveal();
      final steps = <String>[];
      for (var step = s.advance(); step != null; step = s.advance()) {
        steps.add(step.san);
      }
      expect(steps, ['O-O', 'Rb1', 'Rfxb1']);
      expect(s.isComplete, isTrue);
      expect(s.isSolved, isFalse);
      expect(s.isRevealed, isTrue);
    });
  });

  group('puzzle names', () {
    test('themes drop length tags and lead with the idea', () {
      expect(puzzleThemeNames(_backRank.themes), [
        'Mate in 1',
        'Back rank mate',
        'Endgame',
      ]);
      expect(puzzleThemeName('xRayAttack'), 'X-ray attack');
      expect(puzzleThemeName('advancedPawn'), 'Advanced pawn');
    });

    test('the opening is the broadest tag, readable', () {
      expect(puzzleOpeningName(_castle.openingTags), 'Sicilian Defense');
      expect(
        puzzleOpeningName(['Kings_Pawn_Game', 'Kings_Pawn_Game_Other']),
        "King's Pawn Game",
      );
      expect(
        puzzleOpeningName(['Queens_Gambit_Declined']),
        "Queen's Gambit "
        'Declined',
      );
      expect(puzzleOpeningName(const []), isNull);
      expect(puzzleOpeningName(['', 'Italian_Game']), 'Italian Game');
    });
  });

  group('resolveRaceApiUrl', () {
    test('test flavor never reads a shared dotenv fallback', () {
      for (final define in ['', 'not-a-url']) {
        expect(
          resolveRaceApiUrl(
            define: define,
            flavor: AppFlavor.test,
            allowDebugEnv: true,
            debugEnvValue: () => throw StateError('Shared .env was read'),
          ),
          isEmpty,
        );
      }
    });

    test('test flavor accepts its explicit service define', () {
      expect(
        resolveRaceApiUrl(
          define: ' https://race-test.example.invalid/ ',
          flavor: AppFlavor.test,
          allowDebugEnv: true,
          debugEnvValue: () => throw StateError('Shared .env was read'),
        ),
        'https://race-test.example.invalid',
      );
    });

    test('a dart-define wins and loses its trailing slash', () {
      expect(
        resolveRaceApiUrl(
          define: ' https://race.example.dev/ ',
          debugEnvValue: () => 'https://other.example.dev',
          allowDebugEnv: true,
        ),
        'https://race.example.dev',
      );
    });

    test('.env is read only where debug builds allow it', () {
      expect(
        resolveRaceApiUrl(
          define: '',
          debugEnvValue: () => 'http://127.0.0.1:8787/',
          allowDebugEnv: true,
        ),
        'http://127.0.0.1:8787',
      );
      expect(
        resolveRaceApiUrl(
          define: '',
          debugEnvValue: () => 'https://race.example.dev',
          allowDebugEnv: false,
        ),
        isEmpty,
      );
    });

    test('unset or unusable means no service', () {
      expect(
        resolveRaceApiUrl(
          define: '',
          debugEnvValue: () => '',
          allowDebugEnv: true,
        ),
        isEmpty,
      );
      expect(normalizeRaceApiUrl('race.example.dev'), isEmpty);
      expect(normalizeRaceApiUrl('ftp://race.example.dev'), isEmpty);
      expect(normalizeRaceApiUrl('   '), isEmpty);
    });
  });

  group('PuzzleServiceClient', () {
    test('asks the feed endpoint anonymously for a rating window', () async {
      final service = _FakeService();
      final client = PuzzleServiceClient(
        baseUrl: '$_base/',
        httpClient: service.http_,
      );
      final puzzles = await client.feed(minRating: 1000, maxRating: 1400);

      expect(puzzles, hasLength(20));
      final uri = service.requests.single;
      expect(uri.host, 'race.example.dev');
      expect(uri.path, '/v1/puzzles/feed');
      expect(uri.queryParameters, {
        'min': '1000',
        'max': '1400',
        'limit': '20',
      });

      await client.feed(minRating: 1000, maxRating: 1400, limit: 5, seed: 42);
      expect(service.requests.last.queryParameters['seed'], '42');
      expect(service.requests.every((u) => u.host != 'lichess.org'), isTrue);
    });

    test('sends no credentials', () async {
      final seen = <http.BaseRequest>[];
      final client = PuzzleServiceClient(
        baseUrl: _base,
        httpClient: MockClient((request) async {
          seen.add(request);
          return http.Response(jsonEncode({'puzzles': []}), 200);
        }),
      );
      await client.feed(minRating: 1000, maxRating: 1400);
      final keys = seen.single.headers.keys.map((k) => k.toLowerCase());
      expect(keys, isNot(contains('authorization')));
      expect(keys, isNot(contains('apikey')));
    });

    test("backs off for the service's Retry-After after a 429", () async {
      var now = DateTime(2026, 9, 23, 12);
      var calls = 0;
      final client = PuzzleServiceClient(
        baseUrl: _base,
        clock: () => now,
        httpClient: MockClient((request) async {
          calls++;
          return calls == 1
              ? http.Response('', 429, headers: {'retry-after': '120'})
              : http.Response(
                  jsonEncode({
                    'puzzles': [_row(1)],
                  }),
                  200,
                );
        }),
      );

      await expectLater(
        client.feed(minRating: 1000, maxRating: 1400),
        throwsA(isA<PuzzleServiceRateLimitedException>()),
      );
      expect(client.blockedUntil, now.add(const Duration(seconds: 120)));

      // Inside the window nothing is sent.
      now = now.add(const Duration(seconds: 90));
      await expectLater(
        client.feed(minRating: 1000, maxRating: 1400),
        throwsA(isA<PuzzleServiceRateLimitedException>()),
      );
      expect(calls, 1);

      now = now.add(const Duration(seconds: 31));
      expect(
        (await client.feed(minRating: 1000, maxRating: 1400)).single.id,
        'ce:1',
      );
      expect(calls, 2);
    });

    test('a 429 without Retry-After waits a minute', () async {
      final now = DateTime(2026, 9, 23, 12);
      final client = PuzzleServiceClient(
        baseUrl: _base,
        clock: () => now,
        httpClient: MockClient((_) async => http.Response('', 429)),
      );
      await expectLater(
        client.feed(minRating: 1000, maxRating: 1400),
        throwsA(isA<PuzzleServiceRateLimitedException>()),
      );
      expect(client.blockedUntil, now.add(const Duration(seconds: 60)));
    });

    test('errors and an unset URL fail without puzzles', () async {
      final failing = PuzzleServiceClient(
        baseUrl: _base,
        httpClient: MockClient((_) async => http.Response('', 503)),
      );
      await expectLater(
        failing.feed(minRating: 1000, maxRating: 1400),
        throwsA(
          isA<PuzzleServiceException>().having(
            (e) => e.statusCode,
            'statusCode',
            503,
          ),
        ),
      );

      var sent = 0;
      final unset = PuzzleServiceClient(
        baseUrl: '',
        httpClient: MockClient((_) async {
          sent++;
          return http.Response('[]', 200);
        }),
      );
      expect(unset.isConfigured, isFalse);
      await expectLater(
        unset.feed(minRating: 1000, maxRating: 1400),
        throwsA(isA<PuzzleServiceException>()),
      );
      expect(sent, 0);
    });
  });

  group('FeedPuzzleRating', () {
    test('starts at 1200 and asks around it', () {
      const r = FeedPuzzleRating.initial;
      expect(r.value, 1200);
      expect(r.band, (min: 1000, max: 1400));
    });

    test('moves with success: solved up, helped flat, shown down', () {
      const r = FeedPuzzleRating.initial;
      expect(r.after(puzzleRating: 1200, score: 1).value, 1240);
      expect(r.after(puzzleRating: 1200, score: 0.5).value, 1200);
      expect(r.after(puzzleRating: 1200, score: 0).value, 1160);
      // Solving an easy one moves it less than solving a hard one.
      final easy = r.after(puzzleRating: 900, score: 1).value - 1200;
      final hard = r.after(puzzleRating: 1500, score: 1).value - 1200;
      expect(easy, lessThan(hard));
      // Unknown puzzle rating: judged as even.
      expect(r.after(score: 1).value, 1240);
    });

    test('settles after the first ten, clamps, and rounds the window', () {
      var r = FeedPuzzleRating.initial;
      for (var i = 0; i < 10; i++) {
        r = FeedPuzzleRating(1200, finished: r.finished + 1);
      }
      expect(r.after(puzzleRating: 1200, score: 1).value, 1220);
      expect(
        const FeedPuzzleRating(2790).after(puzzleRating: 2800, score: 1).value,
        FeedPuzzleRating.ceiling,
      );
      expect(const FeedPuzzleRating(1337).band, (min: 1150, max: 1550));
      expect(
        FeedPuzzleRating.fromJson(
          const FeedPuzzleRating(1337, finished: 4).toJson(),
        ),
        const FeedPuzzleRating(1337, finished: 4),
      );
      expect(FeedPuzzleRating.fromJson({'value': 'x'}), isNull);
    });
  });

  group('FeedPuzzleRepository', () {
    final today = DateTime.utc(2026, 9, 23, 12);

    PuzzleServiceClient offline([List<Uri>? log]) => PuzzleServiceClient(
      baseUrl: _base,
      httpClient: MockClient((request) async {
        log?.add(request.url);
        throw http.ClientException('offline');
      }),
    );

    CachedPuzzle cached(String id, DateTime at, {DateTime? servedAt}) =>
        CachedPuzzle(
          FeedPuzzle(
            id: id,
            fen: _backRankFen,
            initialMoveUci: 'g8h8',
            solution: const ['a1a8'],
            rating: 1200,
          ),
          at,
          servedAt: servedAt,
        );

    List<String> ids(Iterable<Object> items) => [
      for (final item in items)
        switch (item) {
          FeedPuzzle(:final id) => id,
          CachedPuzzle(:final puzzle) => puzzle.id,
          _ => '$item',
        },
    ];

    test('cold start: five fresh from one request, the rest cached', () async {
      final service = _FakeService();
      final store = MemoryFeedPuzzleStore();
      final repo = FeedPuzzleRepository(
        client: service.client(),
        store: store,
        clock: () => today,
      );

      final puzzles = await repo.load();
      await repo.settle();

      expect(ids(puzzles), [for (var i = 1; i <= 5; i++) _ce(i)]);
      expect(service.requests, hasLength(1));
      expect(service.requests.single.queryParameters, {
        'min': '1000',
        'max': '1400',
        'limit': '${FeedPuzzleRepository.fetchLimit}',
      });
      // The five served move behind the five the viewer has not seen.
      expect(ids(store.pool), [
        for (var i = 6; i <= 10; i++) _ce(i),
        for (var i = 1; i <= 5; i++) _ce(i),
      ]);
      expect(ids(store.pool.where((c) => c.servedAt != null)), [
        for (var i = 1; i <= 5; i++) _ce(i),
      ]);
      expect(await repo.backgroundUpdate, isFalse);

      final served = store.pool.last;
      final roundTrip = CachedPuzzle.fromJson(
        jsonDecode(jsonEncode(served.toJson())),
      )!;
      expect(roundTrip.servedAt!.isAtSameMomentAs(served.servedAt!), isTrue);
      expect(
        CachedPuzzle.fromJson(cached('x', today).toJson())!.servedAt,
        isNull,
      );
    });

    test(
      'the next launch leads with unseen puzzles and drops finished ones',
      () async {
        final store = MemoryFeedPuzzleStore();
        final service = _FakeService();
        final first = FeedPuzzleRepository(
          client: service.client(),
          store: store,
          clock: () => today,
        );
        await first.load();
        await first.settle();
        await first.markFinished(_ce(1), FeedPuzzleOutcome.solved);
        await first.markFinished(_ce(2), FeedPuzzleOutcome.revealed);
        expect(first.outcomeOf(_ce(1)), FeedPuzzleOutcome.solved);
        expect(store.done, {_ce(1), _ce(2)});

        final second = FeedPuzzleRepository(
          client: service.client(),
          store: store,
          clock: () => today.add(const Duration(minutes: 30)),
        );
        final puzzles = await second.load();
        await second.settle();

        expect(ids(puzzles), [for (var i = 6; i <= 10; i++) _ce(i)]);
        // No unseen left: one top-up in the background, for the next launch,
        // which replaces the shown ones.
        expect(service.requests, hasLength(2));
        expect(await second.backgroundUpdate, isFalse);
        expect(ids(store.pool), [for (var i = 21; i <= 30; i++) _ce(i)]);
      },
    );

    test('shown puzzles come back longest-ago first, never ahead of unseen '
        'ones', () async {
      DateTime at(int hour) => today.add(Duration(hours: hour));
      final store = MemoryFeedPuzzleStore(
        pool: [
          cached('a', today, servedAt: at(1)),
          cached('b', today, servedAt: at(3)),
          cached('c', today, servedAt: at(0)),
          cached('d', today),
          cached('e', today, servedAt: at(2)),
          cached('f', today, servedAt: at(5)),
          cached('g', today, servedAt: at(4)),
        ],
      );
      final repo = FeedPuzzleRepository(
        client: offline(),
        store: store,
        clock: () => at(6),
      );
      expect(ids(await repo.load()), ['d', 'c', 'a', 'e', 'b']);
      await repo.settle();
      // Next time the two left out lead, then the five just served.
      expect(ids(store.pool), ['g', 'f', 'd', 'c', 'a', 'e', 'b']);
    });

    test(
      'a reload in the same session keeps served puzzles in place',
      () async {
        final store = MemoryFeedPuzzleStore(
          pool: [for (var i = 1; i <= 10; i++) cached('p$i', today)],
        );
        final repo = FeedPuzzleRepository(
          client: offline(),
          store: store,
          clock: () => today,
        );
        expect(ids(await repo.load()), ['p1', 'p2', 'p3', 'p4', 'p5']);
        await repo.settle();
        await repo.markFinished('p2', FeedPuzzleOutcome.solved);
        expect(ids(await repo.load()), ['p1', 'p3', 'p4', 'p5', 'p6']);
      },
    );

    test('puzzles fetched together age out one by one', () async {
      final idsInPool = [for (var i = 0; i < 10; i++) 'q$i'];
      final ages = idsInPool.map(FeedPuzzleRepository.maxAgeOf).toList();
      const newest = FeedPuzzleRepository.poolMaxAge;
      final oldest = newest - FeedPuzzleRepository.poolAgeSpread;
      expect(ages.every((a) => a <= newest && a >= oldest), isTrue);
      expect(ages.toSet().length, greaterThan(5));

      final elapsed = newest - FeedPuzzleRepository.poolAgeSpread ~/ 2;
      final live = [
        for (final id in idsInPool)
          if (FeedPuzzleRepository.maxAgeOf(id) > elapsed) id,
      ];
      expect(live.length, inInclusiveRange(1, idsInPool.length - 1));

      final repo = FeedPuzzleRepository(
        client: offline(),
        store: MemoryFeedPuzzleStore(
          pool: [for (final id in idsInPool) cached(id, today)],
        ),
        clock: () => today.add(elapsed),
      );
      expect(ids(await repo.load()), live.take(5));
      await repo.settle();
    });

    test('puzzles cached before the service are still served', () async {
      final legacy = FeedPuzzle.fromJson({
        'id': '5JAJ1',
        'fen': _backRankFen,
        'solution': ['a1a8'],
        'initialMove': 'g8h8',
        'daily': true,
      })!;
      final repo = FeedPuzzleRepository(
        client: offline(),
        store: MemoryFeedPuzzleStore(pool: [CachedPuzzle(legacy, today)]),
        clock: () => today,
      );
      expect(ids(await repo.load()), ['5JAJ1']);
      await repo.settle();
    });

    test('with no cache and no service it resolves to an empty list', () async {
      final repo = FeedPuzzleRepository(
        client: offline(),
        store: MemoryFeedPuzzleStore(),
        clock: () => today,
      );
      expect(await repo.load(), isEmpty);
    });

    test('with no service URL it serves and sends nothing', () async {
      var sent = 0;
      final repo = FeedPuzzleRepository(
        client: PuzzleServiceClient(
          baseUrl: '',
          httpClient: MockClient((_) async {
            sent++;
            return http.Response('[]', 200);
          }),
        ),
        store: MemoryFeedPuzzleStore(
          pool: [for (var i = 1; i <= 5; i++) cached('p$i', today)],
        ),
        clock: () => today,
      );
      expect(repo.isConfigured, isFalse);
      expect(await repo.load(), isEmpty);
      expect(await repo.load(), isEmpty);
      expect(sent, 0);
    });

    test('asks around the viewer rating, which finishes move', () async {
      final service = _FakeService();
      final store = MemoryFeedPuzzleStore(
        rating: const FeedPuzzleRating(1600, finished: 20),
      );
      final repo = FeedPuzzleRepository(
        client: service.client(),
        store: store,
        clock: () => today,
      );
      await repo.load();
      await repo.settle();
      expect(service.requests.single.queryParameters['min'], '1400');
      expect(service.requests.single.queryParameters['max'], '1800');

      // A clean solve of a puzzle at the viewer's level: +20 (settled K).
      await repo.markFinished(_ce(1), FeedPuzzleOutcome.solved, rating: 1600);
      expect(store.rating?.value, 1620);
      // Finishing it again does not count twice.
      await repo.markFinished(_ce(1), FeedPuzzleOutcome.revealed, rating: 1600);
      expect(store.rating?.value, 1620);
      // The puzzle's rating is looked up when the page does not pass it.
      await repo.markFinished(_ce(2), FeedPuzzleOutcome.revealed);
      expect(store.rating!.value, lessThan(1620));
      expect(store.rating!.finished, 22);
    });

    test('a finish recorded before any load is persisted', () async {
      final store = MemoryFeedPuzzleStore();
      final repo = FeedPuzzleRepository(
        client: offline(),
        store: store,
        clock: () => today,
      );
      await repo.markFinished(
        'x',
        FeedPuzzleOutcome.solved,
        rating: 1200,
        assisted: true,
      );
      expect(store.done, {'x'});
      expect(store.rating?.value, 1200); // helped solve at level: even
      expect(store.rating?.finished, 1);
    });

    test('when the shared page holds nothing new, a page of our own is asked '
        'for', () async {
      final service = _FakeService()
        ..fixedPage = [for (var i = 1; i <= 20; i++) _row(1000 + i)];
      final repo = FeedPuzzleRepository(
        client: service.client(),
        store: MemoryFeedPuzzleStore(
          done: {for (var i = 1; i <= 20; i++) _ce(1000 + i)},
        ),
        clock: () => today,
        random: math.Random(1),
      );
      final puzzles = await repo.load();
      await repo.settle();
      expect(service.requests, hasLength(2));
      expect(service.requests.first.queryParameters, isNot(contains('seed')));
      final seed = int.parse(service.requests.last.queryParameters['seed']!);
      expect(seed, inInclusiveRange(0, FeedPuzzleRepository.seedRange - 1));
      expect(ids(puzzles), [for (var i = 1; i <= 5; i++) _ce(i)]);
    });

    test('feedPuzzlesProvider reads through the repository', () async {
      final store = MemoryFeedPuzzleStore(
        pool: [
          for (final id in ['p1', 'p2', 'p3', 'p4', 'p5']) cached(id, today),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          feedPuzzleRepositoryProvider.overrideWithValue(
            FeedPuzzleRepository(
              client: offline(),
              store: store,
              clock: () => today,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final puzzles = await container.read(feedPuzzlesProvider.future);
      expect(puzzles.map((p) => p.id), ['p1', 'p2', 'p3', 'p4', 'p5']);
    });

    test('the chosen difficulty sets the band the service is asked', () async {
      final service = _FakeService();
      final repo = FeedPuzzleRepository(
        client: service.client(),
        store: MemoryFeedPuzzleStore(
          rating: const FeedPuzzleRating(1600, finished: 20),
        ),
        clock: () => today,
        band: () => (min: 2000, max: 2500),
      );
      await repo.load();
      await repo.settle();
      // The picked band, not the adaptive rating's window around 1600.
      expect(service.requests.first.queryParameters['min'], '2000');
      expect(service.requests.first.queryParameters['max'], '2500');
    });

    test('rated puzzles outside the difficulty are not served, and a new '
        'difficulty drops them from the cache', () async {
      CachedPuzzle rated(String id, int rating) => CachedPuzzle(
        FeedPuzzle(
          id: id,
          fen: _backRankFen,
          initialMoveUci: 'g8h8',
          solution: const ['a1a8'],
          rating: rating,
        ),
        today,
      );
      final store = MemoryFeedPuzzleStore(
        pool: [
          rated('easy1', 900),
          rated('mid1', 1600),
          rated('easy2', 1000),
          rated('mid2', 1800),
          CachedPuzzle(
            const FeedPuzzle(
              id: 'unrated',
              fen: _backRankFen,
              initialMoveUci: 'g8h8',
              solution: ['a1a8'],
            ),
            today,
          ),
        ],
      );
      final repo = FeedPuzzleRepository(
        client: offline(),
        store: store,
        clock: () => today,
        band: () => (min: 1500, max: 2000),
      );
      expect(ids(await repo.load()), ['mid1', 'mid2', 'unrated']);

      await repo.retainWithin(1500, 2000);
      expect(ids(store.pool), containsAll(['mid1', 'mid2', 'unrated']));
      expect(ids(store.pool), isNot(contains('easy1')));
      expect(ids(store.pool), isNot(contains('easy2')));
    });

    test('without a difficulty the adaptive rating still steers', () async {
      final service = _FakeService();
      final repo = FeedPuzzleRepository(
        client: service.client(),
        store: MemoryFeedPuzzleStore(),
        clock: () => today,
      );
      await repo.load();
      await repo.settle();
      expect(service.requests.first.queryParameters['min'], '1000');
      expect(service.requests.first.queryParameters['max'], '1400');
    });

    test('an empty list retries with a back-off, never inside a 429', () {
      final now = DateTime.utc(2026, 9, 23, 12);
      Duration delay(int attempt, [DateTime? blockedUntil]) =>
          feedPuzzlesRetryDelay(
            attempt: attempt,
            now: now,
            blockedUntil: blockedUntil,
          );
      expect(delay(0), const Duration(seconds: 30));
      expect(delay(1), const Duration(minutes: 1));
      expect(delay(3), const Duration(minutes: 4));
      expect(delay(40), const Duration(minutes: 5));
      expect(
        delay(0, now.add(const Duration(seconds: 90))),
        const Duration(seconds: 91),
      );
      expect(delay(0, now.subtract(const Duration(seconds: 5))), delay(0));
    });
  });
}
