import 'dart:convert';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/player_profile/player_online_profile_stats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'Chess.com speeds share one public request and keep draws in score',
    () async {
      final requests = <Uri>[];
      final stats = PlayerOnlineProfileStatsClient(
        MockClient((request) async {
          requests.add(request.url);
          return http.Response(
            jsonEncode({
              'chess_blitz': {
                'last': {'rating': 2800},
                'best': {'rating': 2870},
                'record': {'win': 4, 'draw': 3, 'loss': 1},
              },
              'chess_rapid': {
                'last': {'rating': 2750},
              },
            }),
            200,
          );
        }),
      );
      final result = await stats.chessCom('GMWSO');
      expect(
        requests.single.toString(),
        'https://api.chess.com/pub/player/gmwso/stats',
      );
      expect(result['blitz']?.rating, 2800);
      expect(result['blitz']?.peak, 2870);
      expect(result['blitz']?.record?.total, 8);
      expect(result['blitz']?.record?.score, .6875);
      expect(result['rapid']?.record, isNull);
      expect(result['bullet'], isNull);
    },
  );

  test(
    'Lichess pulls only the chosen time control, without a game export',
    () async {
      final stats = PlayerOnlineProfileStatsClient(
        MockClient((request) async {
          expect(
            request.url.toString(),
            'https://lichess.org/api/user/thibault/perf/blitz',
          );
          return http.Response(
            jsonEncode({
              'perf': {
                'glicko': {'rating': 1761.3},
              },
              'stat': {
                'highest': {'int': 1970},
                'count': {'win': 2, 'draw': 0, 'loss': 1},
              },
            }),
            200,
          );
        }),
      );
      final result = await stats.lichess('Thibault', 'blitz');
      expect(result.rating, 1761);
      expect(result.peak, 1970);
      expect(result.record?.total, 3);
    },
  );

  test(
    'Lichess summary reads the account ladders without downloading games',
    () async {
      final stats = PlayerOnlineProfileStatsClient(
        MockClient((request) async {
          expect(
            request.url.toString(),
            'https://lichess.org/api/user/example',
          );
          return http.Response(
            jsonEncode({
              'perfs': {
                'blitz': {'rating': 2921, 'games': 14},
                'rapid': {'rating': 1500, 'games': 0},
                'classical': {'rating': 2300, 'games': 'bad'},
                'puzzle': {'rating': 3100, 'games': 140},
              },
            }),
            200,
          );
        }),
      );
      final summary = await stats.lichessSummary('Example');
      expect(summary['blitz'], (rating: 2921, games: 14));
      expect(summary['rapid'], (rating: null, games: 0));
      expect(summary['classical'], (rating: 2300, games: null));
      expect(summary.containsKey('puzzle'), isFalse);
    },
  );

  test('unavailable stats are not a 0–0–0 record', () async {
    final stats = PlayerOnlineProfileStatsClient(
      MockClient((_) async => http.Response('{}', 429)),
    );
    await expectLater(stats.chessCom('example'), throwsA(isA<Exception>()));
  });

  test(
    'linked handles resolve together with saved downloads by stable identity',
    () {
      const attached = PrepAccount(
        source: PrepSource.chesscom,
        username: 'GMWSO',
        gameCount: 12,
      );
      const player = PrepProfile(
        id: 'persisted',
        kind: PrepKind.opponent,
        name: 'Wesley So',
        createdAtMs: 1,
        fideIdentity: '5202213',
        accounts: [attached],
      );
      const namesake = PrepProfile(
        id: 'other',
        kind: PrepKind.opponent,
        name: 'Wesley So',
        createdAtMs: 2,
        fideIdentity: '1',
      );
      final sources = resolvePlayerOnlineSources(
        5202213,
        [namesake, player],
        [(PrepSource.chesscom, 'gmwso'), (PrepSource.lichess, 'example')],
      );
      expect(sources.profile?.id, 'persisted');
      expect(sources.accounts.map((a) => a.username), ['GMWSO', 'example']);
      expect(sources.accounts.first.gameCount, 12);
      expect(resolvePlayerOnlineSources(2, [player], []).profile, isNull);
    },
  );
}
