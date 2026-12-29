import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/services/live_stream/live_board_reducer.dart';
import 'package:chessever2/services/live_stream/live_ws_client.dart';
import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveFreshestGameFen', () {
    const afterE4 =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    const afterE4E5 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    const pgnAfterE4 = '''
[Event "Test"]

1. e4 *
''';
    const pgnAfterE4E5 = '''
[Event "Test"]

1. e4 e5 *
''';

    test('uses PGN when PGN and last_move prove FEN is one ply stale', () {
      final fen = resolveFreshestGameFen(
        fen: afterE4,
        pgn: pgnAfterE4E5,
        lastMove: 'e7e5',
      );

      expect(fen, afterE4E5);
    });

    test('keeps FEN when PGN is behind the advertised last move', () {
      final fen = resolveFreshestGameFen(
        fen: afterE4E5,
        pgn: pgnAfterE4,
        lastMove: 'e7e5',
      );

      expect(fen, afterE4E5);
    });

    test('uses PGN when local FEN is missing', () {
      final fen = resolveFreshestGameFen(
        fen: null,
        pgn: pgnAfterE4E5,
        lastMove: 'e7e5',
      );

      expect(fen, afterE4E5);
    });

    test(
      'uses PGN when ply count shows it is newer even without last_move',
      () {
        final fen = resolveFreshestGameFen(
          fen: afterE4,
          pgn: pgnAfterE4E5,
          lastMove: null,
        );

        expect(fen, afterE4E5);
      },
    );
  });

  group('recorded final evaluation', () {
    // 1. e4 e5 2. Nf3 Nc6, the way a saved report writes its moves.
    const afterNc6 =
        'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
    String report(String lastEval) =>
        '''
[Event "Test"]

1. e4 { [%eval 0.30] [%clk 0:02:23] } 1... e5 { [%eval 0.25] } 2. Nf3 \$1 { [%eval 0.31] } 2... Nc6 { $lastEval [%clk 0:02:09] } 1-0
''';

    test('the snapshot keeps the eval written after the last move', () {
      final end = resolveFinalPositionFromPgn(report('[%eval -1.36,24]'))!;

      expect(end.fen, afterNc6);
      expect(end.finalEval?.pawns, -1.36);
      expect(end.finalEval?.depth, 24);
    });

    test('a last move without an eval records none, whatever came before', () {
      expect(resolveFinalPositionFromPgn(report(''))!.finalEval, isNull);
    });

    test('recordedEvalAt reads pawns and mates from White\'s side', () {
      final pawns = recordedEvalAt(
        pgn: report('[%eval 1.36]'),
        fen: afterNc6,
      )!.pvs.single;
      expect(
        (pawns.cp, pawns.isMate, pawns.whitePerspective),
        (136, false, true),
      );

      final mate = recordedEvalAt(
        pgn: report('[%eval #-3]'),
        fen: afterNc6,
      )!.pvs.single;
      expect((mate.cp, mate.isMate, mate.mate), (-100000, true, -3));
    });

    test('recordedEvalAt answers only for the position the PGN ends on', () {
      // The same position written by another source (clocks, en passant).
      expect(
        recordedEvalAt(
          pgn: report('[%eval 1.36]'),
          fen:
              'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 1',
        ),
        isNotNull,
      );
      // One ply earlier: the eval is not about this board.
      expect(
        recordedEvalAt(
          pgn: report('[%eval 1.36]'),
          fen: 'r1bqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2',
        ),
        isNull,
      );
      expect(recordedEvalAt(pgn: report('[%eval #0]'), fen: afterNc6), isNull);
      expect(recordedEvalAt(pgn: null, fen: afterNc6), isNull);
    });
  });

  _liveStreamTests();
}

final Map<String, dynamic> _contract =
    jsonDecode(
          File(
            'test/fixtures/live_durable_objects_v1_fixtures.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

// One case writes `live_round` for `liveRound`.
LiveSource _source(Object? wire) => LiveSource.values.firstWhere(
  (source) => source.wire == (wire == 'live_round' ? 'liveRound' : wire),
);

LiveBoardState _initial(Map<String, dynamic> json) => LiveBoardState(
  epoch: json['epoch'] as String?,
  seq: json['seq'] as int?,
  lastSource: _source(json['lastSource']),
  lastSourceAt: json['lastSourceAt'] as int?,
  pgn: json['pgn'] as String?,
  ply: json['ply'] as int,
  fen: json['fen'] as String?,
  lastMove: json['lastMove'] as String?,
  lastMoveTime: json['lastMoveTime'] as int?,
  clockWhite: (json['clockWhite'] as num?)?.toDouble(),
  clockBlack: (json['clockBlack'] as num?)?.toDouble(),
  status: json['status'] as String,
  hasUserVariation: json['hasUserVariation'] == true,
);

LiveIncoming _reading(Map<String, dynamic> json) => LiveIncoming(
  source: _source(json['source']),
  epoch: json['epoch'] as String?,
  seq: json['seq'] as int?,
  at: json['at'] as int,
  full: json['full'] == true,
  streamAlive: json['streamAlive'] == true,
  board: WireBoard(json['board'] as Map<String, dynamic>),
);

void _expectResult(
  LiveBoardResult result,
  LiveBoardState before,
  Map<String, dynamic> expected,
) {
  final state = result.state;
  final got = <String, Object?>{
    'action': result.action.name,
    'fetchExactPgn': result.fetchExactPgn,
    'preserveUserCursor': result.preserveUserCursor,
    'keepVisibleBoardUntilFetched':
        state.fen == before.fen && state.pgn == before.pgn,
    'derivedInitialPly': before.ply,
    'epoch': state.epoch,
    'seq': state.seq,
    'ply': state.ply,
    'fen': state.fen,
    'lastMove': state.lastMove,
    'status': state.status,
    'clockWhite': state.clockWhite,
    'clockBlack': state.clockBlack,
    'lastMoveTime': state.lastMoveTime,
  };
  for (final MapEntry(:key, :value) in expected.entries) {
    expect(got.containsKey(key), isTrue, reason: 'unknown expectation $key');
    expect(got[key], value, reason: key);
  }
  // The ply is never a counter of its own.
  expect(livePgnEnd(state.pgn!)!.ply, state.ply);
}

void _runFixture(Map<String, dynamic> fixture) {
  final rehydrated = fixture['rehydrateFromPgn'] as String?;
  var state = rehydrated != null
      ? LiveBoardState.fromPgn(rehydrated)!
      : _initial(fixture['initial'] as Map<String, dynamic>);
  final sequence = fixture['sequence'] as List?;
  if (sequence == null) {
    _expectResult(
      reduceLiveBoard(
        state,
        _reading(fixture['incoming'] as Map<String, dynamic>),
      ),
      state,
      fixture['expected'] as Map<String, dynamic>,
    );
    return;
  }
  for (final step in sequence.cast<Map<String, dynamic>>()) {
    final result = reduceLiveBoard(state, _reading(step));
    _expectResult(result, state, {
      'action': ?step['expectAction'],
      'status': ?step['expectStatus'],
      'ply': ?step['expectPly'],
      'fetchExactPgn': ?step['expectFetchExactPgn'],
    });
    state = result.state;
  }
}

const _afterNf3 =
    'rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 1 2';
const _afterNc6 =
    'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';

/// `chessever-live` as far as a phone sees it.
class _LiveServer {
  final List<_FakeSocket> sockets = [];
  LiveWsConfig? config = const LiveWsConfig(enabled: true, rolloutPct: 100);
  LiveWsForce force = LiveWsForce.server;
  Duration? answersAfter;
  int asked = 0;

  late final client = LiveWsClient(
    fetchConfig: () async {
      asked++;
      if (answersAfter case final wait?) await Future<void>.delayed(wait);
      return config ?? (throw Exception('no answer'));
    },
    open: (uri) {
      final socket = _FakeSocket(uri);
      sockets.add(socket);
      return socket;
    },
    identity: () async => (bucket: 40, force: force),
  );
}

class _FakeSocket implements WebSocketChannel {
  _FakeSocket(this.uri);

  final Uri uri;
  final StreamController<dynamic> _incoming = StreamController();
  final StreamController<dynamic> _outgoing = StreamController();
  final List<String> sent = [];

  void say(Map<String, Object?> frame) => _incoming.add(jsonEncode(frame));

  void boards(int seq, List<Map<String, Object?>> boards, {bool snap = false}) =>
      say({
        't': snap ? 'snap' : 'd',
        'epoch': 'e1',
        'seq': seq,
        'pubAt': clock.now().millisecondsSinceEpoch - 120,
        'doAt': clock.now().millisecondsSinceEpoch - 80,
        'boards': boards,
      });

  bool get isClosed => _outgoing.isClosed;
  void drop() => unawaited(_incoming.close());

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  late final WebSocketSink sink = _FakeSink(this);

  @override
  Future<void> get ready => Future.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this.socket);
  final _FakeSocket socket;

  @override
  void add(dynamic message) {
    socket.sent.add(message as String);
    // As the server does. Without it a quiet line counts as dead.
    if (message == 'ping') socket._incoming.add('pong');
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    unawaited(socket._outgoing.close());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void _liveStreamTests() {
  group('live-durable-objects-v1', () {
    final fixtures = (_contract['fixtures'] as List)
        .cast<Map<String, dynamic>>();

    test('all 17 shared cases are here', () => expect(fixtures.length, 17));

    for (final fixture in fixtures) {
      final subcases = (fixture['subcases'] as List?)
          ?.cast<Map<String, dynamic>>();
      if (subcases == null) {
        test(fixture['id'], () => _runFixture(fixture));
      } else {
        for (final subcase in subcases) {
          test(
            '${fixture['id']}: ${subcase['name']}',
            () => _runFixture(subcase),
          );
        }
      }
    }

    test('an appended move carries its clock and result in the notation', () {
      final state = LiveBoardState.fromPgn(
        '[Result "*"]\n\n1. e4 {[%clk 0:03:00]} e5 {[%clk 0:03:00]} *',
      )!;
      final result = reduceLiveBoard(
        state,
        const LiveIncoming(
          source: LiveSource.stream,
          at: 1,
          board: WireBoard({
            'id': 'g',
            'ply': 3,
            'st': '1-0',
            'fen': _afterNf3,
            'lm': 'g1f3',
            'cw': 125.9,
          }),
        ),
      );
      expect(
        result.state.pgn,
        '[Result "1-0"]\n\n1. e4 {[%clk 0:03:00]} e5 {[%clk 0:03:00]} '
        '2. Nf3 {[%clk 0:02:06]} 1-0',
      );
    });
  });

  group('the table beside a stream', () {
    LiveBoardState play(String status) => LiveBoardState.fromPgn(
      '1. e4 e5 2. Nf3 $status',
      status: status,
    )!;
    LiveIncoming read(int at, String status, {required bool alive}) =>
        LiveIncoming(
          source: LiveSource.liveRound,
          at: at,
          streamAlive: alive,
          board: WireBoard({'id': 'g', 'ply': 3, 'st': status}),
        );

    test('a stale table reopens a finished game only without a stream', () {
      for (final alive in [true, false]) {
        var state = play('1-0');
        for (var at = 1; at <= 5; at++) {
          state = reduceLiveBoard(
            state,
            read(at * 10000, '*', alive: alive),
          ).state;
        }
        expect(state.status, alive ? '1-0' : '*');
      }
    });

    test('a result the table withdrew does not count minutes later', () {
      var state = play('*');
      void take(int second, String status) => state = reduceLiveBoard(
        state,
        read(second * 1000, status, alive: true),
      ).state;
      take(1, '0-1');
      take(4, '*');
      take(120, '0-1');
      expect(state.status, '*');
      take(126, '0-1');
      expect(state.status, '0-1');
    });
  });

  group('the live socket', () {
    test('who is let in', () {
      bool allows(LiveWsConfig config, int bucket, LiveWsForce force) =>
          config.allows('r', bucket: bucket, force: force);
      const five = LiveWsConfig(enabled: true, rolloutPct: 5);
      expect(allows(five, 4, LiveWsForce.server), isTrue);
      expect(allows(five, 5, LiveWsForce.server), isFalse);
      expect(allows(five, 99, LiveWsForce.on), isTrue);
      expect(allows(five, 0, LiveWsForce.off), isFalse);
      const listed = LiveWsConfig(enabled: true, allowRounds: {'r'});
      expect(allows(listed, 99, LiveWsForce.server), isTrue);
      const denied = LiveWsConfig(
        enabled: true,
        rolloutPct: 100,
        denyRounds: {'r'},
      );
      expect(allows(denied, 0, LiveWsForce.on), isFalse);
      const off = LiveWsConfig(enabled: false, rolloutPct: 100);
      expect(allows(off, 0, LiveWsForce.on), isFalse);
      expect(
        LiveWsConfig.parse('{"enabled":true,"wsBase":"ws://other"}').wsBase,
        LiveWsConfig.defaultWsBase,
      );
    });

    test('one socket for a round, resumed after the background', () {
      fakeAsync((async) {
        final server = _LiveServer();
        final client = server.client;
        final seen = <String, List<int>>{};
        VoidCallback watch(String id) => client.watch(
          'r',
          id,
          (incoming) {
            (seen[id] ??= []).add(incoming.board.ply);
            return incoming.board.clockWhite == null;
          },
        );
        final stopA = watch('a');
        final stopB = watch('b');
        async.elapse(const Duration(seconds: 1));
        final first = server.sockets.single;
        expect(first.uri.path, '/v1/round/r/ws');
        expect(first.uri.queryParameters, {'ids': 'a,b'});
        first.boards(4, snap: true, [
          {'id': 'a', 'bn': 1, 'ply': 3, 'st': '*', 'fen': _afterNf3},
          {'id': 'b', 'bn': 2, 'ply': 3, 'st': '*', 'fen': _afterNf3},
        ]);
        first.boards(5, [
          {'id': 'a', 'bn': 1, 'ply': 4, 'st': '*', 'fen': _afterNc6},
        ]);
        async.elapse(const Duration(seconds: 1));
        expect(seen, {
          'a': [3, 4],
          'b': [3],
        });
        expect(client.isAlive('r'), isTrue);
        expect((client.painted.count, client.relayed.count), (1, 1));
        expect(client.painted.percentile(0.95), 120);
        expect(client.relayed.percentile(0.95), 40);

        // A frame that changes nothing on screen is no paint.
        first.boards(5, []);
        first.boards(6, [
          {'id': 'x', 'bn': 9, 'ply': 4, 'st': '*'},
        ]);
        async.flushMicrotasks();
        expect(client.painted.count, 1);

        // A second place that shows the game has it at once.
        final stopBoard = watch('a');
        async.flushMicrotasks();
        expect(seen['a'], [3, 4, 4]);
        stopB();
        async.elapse(const Duration(seconds: 1));
        expect(jsonDecode(first.sent.last), {
          't': 'vp',
          'ids': ['a'],
        });
        async.elapse(const Duration(seconds: 25));
        expect(first.sent.last, 'ping');

        client.foreground = false;
        expect((first.isClosed, client.isAlive('r')), (true, false));
        async.elapse(const Duration(minutes: 5));
        expect(server.sockets, hasLength(1));
        client.foreground = true;
        expect(server.sockets.last.uri.queryParameters, {
          'epoch': 'e1',
          'since': '6',
          'ids': 'a',
        });

        stopA();
        stopBoard();
        async.elapse(const Duration(seconds: 11));
        expect(server.sockets.last.isClosed, isTrue);
        expect(async.pendingTimers, isEmpty);
        client.dispose();
      });
    });

    test('a lost socket comes back in 1 to 8 s, a switched off one does not', () {
      fakeAsync((async) {
        final server = _LiveServer();
        server.client.watch('r', 'a', (_) => true);
        async.elapse(const Duration(seconds: 1));
        server.sockets.single.drop();
        async.elapse(const Duration(milliseconds: 900));
        expect(server.sockets, hasLength(1));
        async.elapse(const Duration(seconds: 8));
        expect(server.sockets, hasLength(2));
        server.sockets.last.say({'t': 'empty', 'roundId': 'r', 'at': 1});
        async.flushMicrotasks();
        expect(server.client.isAlive('r'), isFalse);
        expect(server.sockets.last.isClosed, isFalse);
        // The switch does not answer: what runs goes on.
        server.config = null;
        async.elapse(const Duration(minutes: 2));
        expect(server.sockets.last.isClosed, isFalse);
        server.config = LiveWsConfig.off;
        async.elapse(const Duration(minutes: 10));
        expect(server.sockets.last.isClosed, isTrue);
        final opened = server.sockets.length;
        async.elapse(const Duration(minutes: 10));
        expect(server.sockets, hasLength(opened));
        server.client.dispose();
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('cards built one after another share the first address', () {
      fakeAsync((async) {
        final server = _LiveServer();
        final client = server.client;
        client.watch('other', 'x', (_) => true);
        async.elapse(const Duration(seconds: 1));
        client.watch('r', 'a', (_) => true);
        async.elapse(const Duration(milliseconds: 50));
        client.watch('r', 'b', (_) => true);
        async.elapse(const Duration(milliseconds: 60));
        expect(server.sockets, hasLength(2));
        expect(server.sockets.last.uri.queryParameters, {'ids': 'a,b'});
        client.dispose();
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a long list resumes with a whole snapshot', () {
      fakeAsync((async) {
        final server = _LiveServer();
        final client = server.client;
        for (var i = 0; i < 101; i++) {
          client.watch('r', 'g$i', (_) => true);
        }
        async.elapse(const Duration(seconds: 1));
        server.sockets.single.boards(3, snap: true, [
          {'id': 'g0', 'bn': 1, 'ply': 3, 'st': '*', 'fen': _afterNf3},
        ]);
        async.flushMicrotasks();
        client.foreground = false;
        client.foreground = true;
        expect(server.sockets.last.uri.queryParameters, isEmpty);
        client.dispose();
      });
    });

    test('the switch is still asked after the live screens were left', () {
      fakeAsync((async) {
        final server = _LiveServer();
        final client = server.client;
        client.watch('r', 'a', (_) => true)();
        async.elapse(const Duration(seconds: 1));
        final leave = client.watch('r', 'a', (_) => true);
        async.elapse(const Duration(seconds: 1));
        leave();
        async.elapse(const Duration(seconds: 15));
        expect(async.pendingTimers, isEmpty, reason: 'nobody watches');
        final asked = server.asked;
        client.watch('r', 'a', (_) => true);
        async.elapse(const Duration(seconds: 10));
        expect(server.asked, asked, reason: 'not due with every card');
        expect(server.sockets.last.isClosed, isFalse);
        server.config = LiveWsConfig.off;
        async.elapse(const Duration(seconds: 75));
        expect(server.asked, greaterThan(asked));
        expect(server.sockets.last.isClosed, isTrue);
        client.dispose();
      });
    });

    test('a switch thrown while the server is asked is not lost', () {
      fakeAsync((async) {
        final server = _LiveServer()
          ..answersAfter = const Duration(seconds: 2);
        final client = server.client;
        client.watch('r', 'a', (_) => true);
        async.elapse(const Duration(seconds: 1));
        server.force = LiveWsForce.off;
        unawaited(client.refresh());
        async.elapse(const Duration(seconds: 5));
        expect(server.sockets, isEmpty);
        client.dispose();
      });
    });

    test('an open board asks for its round only beside a stream', () {
      fakeAsync((async) {
        final server = _LiveServer()..config = LiveWsConfig.off;
        var asked = 0;
        final rows = LiveRoundRows((_) async {
          asked++;
          return (
            at: clock.now(),
            rows: {
              'a': LiveGameUpdate(
                gameId: 'a',
                fen: _afterNf3,
                lastMoveTime: clock.now().toUtc().toIso8601String(),
                status: '*',
              ),
            },
          );
        }, stream: server.client);
        final reads = <LiveIncoming>[];
        rows.watchReads('r', 'a', reads.add);
        server.client.watch('r', 'a', (_) => true);
        async.elapse(const Duration(minutes: 10));
        expect(asked, 0, reason: 'rollout 0, switched off, or not ours');

        server.config = const LiveWsConfig(enabled: true, rolloutPct: 100);
        async.elapse(const Duration(minutes: 2));
        expect(asked, 0, reason: 'connected, but nothing is published');
        server.sockets.single.boards(1, snap: true, [
          {'id': 'a', 'bn': 1, 'ply': 3, 'st': '*', 'fen': _afterNf3},
        ]);
        async.elapse(const Duration(seconds: 9));
        expect(asked, 0);
        async.elapse(const Duration(seconds: 51));
        expect(asked, inInclusiveRange(4, 6));
        expect(reads, hasLength(asked));
        expect(reads.every((read) => read.streamAlive), isTrue);
        rows.dispose();
        server.client.dispose();
      });
    });

    test('cards follow the stream, and a late answer takes nothing back', () {
      fakeAsync((async) {
        final server = _LiveServer();
        final start = clock.now();
        var table = LiveGameUpdate(
          gameId: 'a',
          fen: _afterNf3,
          lastMove: 'g1f3',
          lastMoveTime: start.toUtc().toIso8601String(),
          status: '*',
          lastClockWhite: 90,
          lastClockBlack: 80,
        );
        var asked = 0;
        final rows = LiveRoundRows((_) async {
          asked++;
          return (at: clock.now(), rows: {'a': table});
        }, stream: server.client);
        LiveRoundRow? card;
        rows.watch('r', 'a', (row) => card = row);
        async.elapse(const Duration(seconds: 1));
        expect(card!.row.fen, _afterNf3);
        final socket = server.sockets.single
          ..boards(1, snap: true, [
            {'id': 'a', 'bn': 1, 'ply': 3, 'st': '*', 'fen': _afterNf3},
          ])
          ..boards(2, [
            {
              'id': 'a',
              'bn': 1,
              'ply': 4,
              'st': '*',
              'fen': _afterNc6,
              'lm': 'b8c6',
            },
          ]);
        async.flushMicrotasks();
        expect(card!.row.fen, _afterNc6);
        // Not said, so still known.
        expect((card!.row.lastClockWhite, card!.row.lastClockBlack), (90, 80));
        expect(rows.covers('a'), isTrue);
        expect(rows.covers('b'), isFalse);

        // The database is a move behind, for as long as it likes.
        asked = 0;
        async.elapse(const Duration(seconds: 60));
        expect(asked, inInclusiveRange(4, 7), reason: 'slowly beside it');
        expect(card!.row.fen, _afterNc6);
        server.config = const LiveWsConfig(enabled: false);
        socket.drop();
        async.elapse(const Duration(seconds: 60));
        expect(card!.row.fen, _afterNc6, reason: 'nothing is wiped');

        // It catches up, and is believed again when it takes the move back.
        LiveGameUpdate at(String fen, String move) => LiveGameUpdate(
          gameId: 'a',
          fen: fen,
          lastMove: move,
          lastMoveTime: start.toUtc().toIso8601String(),
          status: '*',
        );
        table = at(_afterNc6, 'b8c6');
        async.elapse(const Duration(seconds: 10));
        table = at(_afterNf3, 'g1f3');
        async.elapse(const Duration(seconds: 10));
        expect(card!.row.fen, _afterNf3);
        expect(card!.takenBack, isNotEmpty);
        rows.dispose();
        server.client.dispose();
      });
    });
  });
}
