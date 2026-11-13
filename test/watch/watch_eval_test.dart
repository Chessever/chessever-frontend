import 'dart:convert';

import 'package:chessever2/watch/core/watch_eval.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _whiteToMove = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const _blackToMove =
    'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';

http.Response _ours(Map<String, Object?> pv) => http.Response(
  jsonEncode({
    'status': 'success',
    'data': {
      'depth': 40,
      'pvs': [pv],
    },
  }),
  200,
);

http.Response _lichess(int cp) => http.Response(
  jsonEncode({
    'depth': 30,
    'pvs': [
      {'cp': cp},
    ],
  }),
  200,
);

void main() {
  test('ChessEver evals come first; Lichess is not asked', () async {
    final hosts = <String>[];
    final source = WatchEvalSource(
      apiKey: () => 'public-key',
      client: MockClient((request) async {
        hosts.add(request.url.host);
        expect(request.headers['apikey'], 'public-key');
        return request.url.host == 'lichess.org'
            ? _lichess(-500)
            : _ours({'cp': 22, 'whitePerspective': true});
      }),
    );
    final eval = await source.eval(_whiteToMove);
    expect(eval?.cp, 22);
    expect(eval?.depth, 40);
    expect(hosts, ['oelbsuggrzyqwzmvidju.supabase.co']);
    source.dispose();
  });

  test('a position ours does not have falls back to Lichess', () async {
    final source = WatchEvalSource(
      apiKey: () => 'public-key',
      client: MockClient(
        (request) async => request.url.host == 'lichess.org'
            ? _lichess(35)
            : http.Response('{"status":"error"}', 404),
      ),
    );
    expect((await source.eval(_whiteToMove))?.cp, 35);
    source.dispose();
  });

  test('without the public key only Lichess is asked', () async {
    final hosts = <String>[];
    final source = WatchEvalSource(
      client: MockClient((request) async {
        hosts.add(request.url.host);
        return _lichess(10);
      }),
    );
    expect((await source.eval(_whiteToMove))?.cp, 10);
    expect(hosts, ['lichess.org']);
    source.dispose();
  });

  test('side-to-move rows read from White when Black is to move', () async {
    final source = WatchEvalSource(
      apiKey: () => 'public-key',
      client: MockClient(
        (_) async => _ours({'cp': 40, 'whitePerspective': false}),
      ),
    );
    expect((await source.eval(_blackToMove))?.cp, -40);
    source.dispose();
  });
}
