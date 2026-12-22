import 'dart:convert';
import 'package:chessever2/watch/core/watch_eval.dart';
import 'package:chessever2/watch/core/watch_replay.dart';
import 'package:chessever2/watch/core/watch_repository.dart';
import 'package:flutter_watchos/flutter_watchos.dart'
    show WatchAlwaysOn, WatchCrown, WatchOSNativeBindings;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _CrownBindings extends WatchOSNativeBindings {
  _CrownBindings() : super.forTesting();
  int mode = 0;
  double pending = 0;
  bool dimmed = false;
  @override
  bool get alwaysOnActive => dimmed;
  @override
  set crownMode(int value) => mode = value;
  @override
  int get crownMode => mode;
  @override
  double consumeCrownDelta() {
    final delta = pending;
    pending = 0;
    return delta;
  }
}

void main() {
  const pgn = '1. e4 e5 2. Nf3 Nc6 *';

  test(
    'replay follows mainline, highlights moves, and respects FEN starts',
    () {
      final positions = watchReplayPositions('1. e4 (1. d4 d5) e5 2. Nf3 *');
      expect(positions, hasLength(4));
      expect(positions[1].lastMove, 'e2e4');
      expect(positions.last.lastMove, 'g1f3');
      expect(positions.last.label, '2. Nf3');
      final custom = watchReplayPositions(
        '[SetUp "1"]\n'
        '[FEN "7k/8/8/8/8/8/8/K7 b - - 0 42"]\n\n42... Kg7 *',
      );
      expect(custom, hasLength(2));
      expect(custom.last.label, '42… Kg7');
      expect(custom.last.lastMove, 'h8g7');
      expect(watchReplayPositions(null), isEmpty);
      expect(watchReplayPositions('1. e4 e5 2. e4 *'), isEmpty);
      expect(watchReplayPositions('No published moves'), isEmpty);
    },
  );

  test(
    'dial accumulates detents, clamps and reverses immediately at limits',
    () {
      final dial = WatchReplayDial();
      expect(dial.turn(0.1, index: 2, last: 4), 2);
      expect(dial.turn(0.15, index: 2, last: 4), 3);
      expect(dial.turn(50, index: 3, last: 4), 4);
      expect(dial.turn(-0.25, index: 4, last: 4), 3);
      expect(dial.turn(-50, index: 3, last: 4), 0);
      expect(dial.turn(0.25, index: 0, last: 4), 1);
      expect(dial.turn(double.nan, index: 1, last: 4), 1);
    },
  );

  test('PGN is fetched separately from lightweight game lists', () async {
    final repository = WatchRepository(
      apiKey: 'key',
      client: MockClient((request) async {
        expect(request.url.path, '/rest/v1/games');
        expect(request.url.queryParameters, {
          'select': 'pgn',
          'id': 'eq.game-1',
          'limit': '1',
        });
        return http.Response(
          jsonEncode([
            {'pgn': pgn},
          ]),
          200,
        );
      }),
    );
    expect(await repository.gamePgn('game-1'), pgn);
    expect(WatchRepository.gameColumns.split(','), isNot(contains('pgn')));
    repository.dispose();
  });

  late _CrownBindings bindings;
  late WatchEvalSource previousEvalSource;
  setUp(() {
    bindings = _CrownBindings();
    WatchAlwaysOn.bindingsOverride = bindings;
    WatchCrown.instance.bindingsOverride = bindings;
    WatchCrown.instance.debugAutoTick = false;
    previousEvalSource = WatchEvalSource.shared;
    WatchEvalSource.shared = WatchEvalSource(
      client: MockClient((_) async => http.Response('', 404)),
    );
  });
  tearDown(() {
    WatchAlwaysOn.bindingsOverride = null;
    WatchCrown.instance.bindingsOverride = null;
    WatchCrown.instance.debugAutoTick = true;
    WatchEvalSource.shared.dispose();
    WatchEvalSource.shared = previousEvalSource;
  });

  /// Two boards of one round, each with the same short game, served the
  /// way the feed serves them; the moves can be withheld for a first try.
}
