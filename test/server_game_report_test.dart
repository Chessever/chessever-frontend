import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/chessboard/game_review/game_analysis_report.dart';
import 'package:chessever2/screens/chessboard/game_review/server_game_report.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The wire contract with the `chessever-analysis` Worker.
///
/// `test/fixtures/server_game_report.json` is a real response captured from the
/// service, not a hand-written approximation — a fixture someone wrote from the
/// docs would keep passing after the server changed shape, which is the one
/// failure this test exists to catch.
void main() {
  late Map<String, dynamic> payload;
  late ChessGame game;

  const pgn = '1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0';

  setUp(() {
    payload =
        jsonDecode(
              File('test/fixtures/server_game_report.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    game = ChessGame.fromPgn('test', pgn);
  });

  test('a real server response rebuilds into a report', () {
    final report = gameAnalysisReportFromServerJson(payload, game: game);

    expect(report.fingerprint, gameReportFingerprint(game));
    expect(report.moves, hasLength(game.mainline.length));
    // One evaluation per position, starting position included.
    expect(report.positions, hasLength(game.mainline.length + 1));
    expect(report.whiteAccuracy, closeTo(88.27, 0.01));
    expect(report.blackAccuracy, closeTo(21.81, 0.01));
    expect(report.whiteEstimatedRating, 1920);
    expect(report.blackEstimatedRating, 362);
  });

  test('classifications survive the round trip by name', () {
    final report = gameAnalysisReportFromServerJson(payload, game: game);
    final byPly = {for (final move in report.moves) move.ply: move};

    // The opening is theory, Qh5 is punished, and Nf6 walks into mate.
    expect(byPly[1]!.classification, GameMoveClassification.bookMove);
    expect(byPly[4]!.classification, GameMoveClassification.bookMove);
    expect(byPly[5]!.classification, GameMoveClassification.inaccuracy);
    expect(byPly[6]!.classification, GameMoveClassification.blunder);
    // Null is a real value: the mating move itself earns no named category.
    expect(byPly[7]!.classification, isNull);
  });

  test('mate scores and centipawns are kept apart', () {
    final report = gameAnalysisReportFromServerJson(payload, game: game);
    final byPly = {for (final move in report.moves) move.ply: move};

    expect(byPly[1]!.evaluation.centipawns, 32);
    expect(byPly[1]!.evaluation.mate, isNull);
    expect(byPly[1]!.evaluation.depth, 14);

    // A forced mate has no centipawn value, and reading one as the other would
    // put a mate on the evaluation graph as a ~0.01 pawn edge.
    expect(byPly[6]!.evaluation.mate, 1);
    expect(byPly[6]!.evaluation.centipawns, isNull);
  });

  test('a report for a different game is refused, not adapted', () {
    // Everything downstream — badges, graph, PGN export — is keyed on the
    // fingerprint, so accepting a mismatch would paint one game's verdicts onto
    // another rather than fail.
    final otherGame = ChessGame.fromPgn('other', '1. d4 d5 2. c4 e6 *');

    expect(
      () => gameAnalysisReportFromServerJson(payload, game: otherGame),
      throwsA(isA<ServerGameReportException>()),
    );
  });

  test('a truncated report is refused', () {
    final short = Map<String, dynamic>.from(payload);
    short['moves'] = (payload['moves'] as List).sublist(0, 3);

    expect(
      () => gameAnalysisReportFromServerJson(short, game: game),
      throwsA(isA<ServerGameReportException>()),
    );
  });

  test('the response carries the report back in the PGN', () {
    // How a report already travels between ChessEver clients: the ChessEver
    // `$240`-`$247` NAG beside the standard glyph.
    final returnedPgn = payload['pgn'] as String;
    expect(returnedPgn, contains(r'$247')); // book
    expect(returnedPgn, contains(r'$246')); // blunder
  });

  test('a report backed by official Lichess analysis still rebuilds', () {
    // Such a report has no engine or search block, no evaluation for the
    // starting position, no search depth or line anywhere, and extra keys on
    // every position and move. Reshaped here from the captured response
    // rather than stored: the real ones are other people's games.
    Map<String, dynamic> sourceEvaluation(Object? evaluation) => {
      ...evaluation as Map<String, dynamic>,
      'depth': null,
      'moves': <String>[],
    };
    final positions = (payload['positions'] as List)
        .cast<Map<String, dynamic>>();
    final lichess = <String, dynamic>{
      ...payload,
      'source': 'lichess',
      'engine': null,
      'search': null,
      'provenance': {'provider': 'lichess', 'coverage': 'complete'},
      'positions': [
        {
          'fen': positions.first['fen'],
          'evaluation': null,
          'winPercentage': null,
          'provenance': 'lichess_initial_policy',
        },
        for (final raw in positions.skip(1))
          {
            ...raw,
            'evaluation': sourceEvaluation(raw['evaluation']),
            'provenance': 'lichess',
          },
      ],
      'moves': [
        for (final raw
            in (payload['moves'] as List).cast<Map<String, dynamic>>())
          {
            ...raw,
            'evaluation': sourceEvaluation(raw['evaluation']),
            'evidence': {'evaluation': 'lichess', 'book': 'gamebase'},
          },
      ],
    };

    final original = gameAnalysisReportFromServerJson(payload, game: game);
    final report = gameAnalysisReportFromServerJson(lichess, game: game);

    expect(report.moves, hasLength(game.mainline.length));
    expect(report.positions, hasLength(game.mainline.length + 1));
    expect(
      report.moves.map((move) => move.classification),
      original.moves.map((move) => move.classification),
    );
    expect(
      report.moves.map((move) => move.evaluation.centipawns),
      original.moves.map((move) => move.evaluation.centipawns),
    );
    expect(
      report.moves.map((move) => move.evaluation.mate),
      original.moves.map((move) => move.evaluation.mate),
    );
    // No score for the starting position reads as "no information", and an
    // unknown depth as zero, never as a failure.
    expect(report.positions.first.bestLine.centipawns, isNull);
    expect(report.positions.first.bestLine.mate, isNull);
    expect(report.moves.map((move) => move.evaluation.depth), everyElement(0));
    expect(report.whiteAccuracy, original.whiteAccuracy);
    expect(report.blackAccuracy, original.blackAccuracy);
  });

  group('the game id in the report request', () {
    /// Runs one report through the controller-facing runner against a stub
    /// Worker and returns the body it posted. The stub answers the create call
    /// with a finished job, so nothing waits on a poll.
    Future<Map<String, dynamic>> postedBody({String? gameId}) async {
      Map<String, dynamic>? body;
      final runner = serverGameReportRunner(
        gameId: gameId,
        clientFactory: () => ServerGameReportClient(
          baseUrl: 'https://analysis.test',
          accessToken: () => 'token',
          httpClient: MockClient((request) async {
            if (request.method == 'POST') {
              expect(request.url.path, '/v1/reports');
              body = jsonDecode(request.body) as Map<String, dynamic>;
              return http.Response(
                '{"id":"job-1","status":"succeeded","progress":1}',
                200,
              );
            }
            expect(request.url.path, '/v1/reports/job-1/result');
            return http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);
          }),
        ),
      )!;
      final report = await runner(
        game,
        onProgress: (_, _) {},
        isCancelled: () => false,
      );
      expect(report.moves, hasLength(game.mainline.length));
      return body!;
    }

    test('is sent for every id shape the games table holds', () async {
      for (final id in const [
        'GLT6Si5W',
        'chess.com:181569501439',
        '0kWCULYV-13etm2g',
        'gb_0000c846-df42-4105-bb7a-c01a82e4b80f',
      ]) {
        final body = await postedBody(gameId: id);
        expect(body['gameId'], id, reason: id);
        expect(body['pgn'], contains('Qxf7#'), reason: id);
      }
    });
  });

  group('ANALYSIS_API_BASE', () {
    test('a build that defines nothing still reaches the service', () {
      // The whole point of the default: a build that forgets the define gets
      // server reports, not a silent demotion to the phone's own engine.
      expect(
        resolveAnalysisApiBase(define: '', allowDebugEnv: false),
        kDefaultAnalysisApiBase,
      );
      expect(kAnalysisApiBase, isNotEmpty);
    });

    test('a release build never reads .env', () {
      // Release has no dotenv asset, and reading one would be a way for a
      // developer machine's file to change what a shipped build talks to.
      expect(
        resolveAnalysisApiBase(
          define: '',
          allowDebugEnv: false,
          debugEnvValue: () => 'https://preview.example.workers.dev',
        ),
        kDefaultAnalysisApiBase,
      );
    });
  });
}
