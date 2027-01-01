import 'dart:async';
import 'dart:math';

import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/widgets/atomic_countdown_text.dart';
import 'package:chessground/chessground.dart';
import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/repository/supabase/game/live_catch_up.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../integration_test/perf/event_grid.dart';

class _FakeGameStreamRepository extends GameStreamRepository {
  _FakeGameStreamRepository(this.stream);

  final Stream<Map<String, dynamic>?> stream;
  int individualSubscriptions = 0;
  int batchSubscriptions = 0;
  int roundSubscriptions = 0;
  int tourSubscriptions = 0;

  @override
  Stream<Map<String, dynamic>?> subscribeToGameUpdates(String gameId) {
    individualSubscriptions++;
    return stream;
  }

  @override
  Stream<LiveGameUpdate?> subscribeToLiveGameUpdate(String gameId) {
    individualSubscriptions++;
    return stream.map(
      (update) =>
          update == null ? null : LiveGameUpdate.fromLegacyMap(gameId, update),
    );
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesBatch(
    List<String> gameIds,
  ) {
    batchSubscriptions++;
    return _liveGameUpdatesForIds(gameIds);
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForRound(
    String roundId,
  ) {
    roundSubscriptions++;
    return _liveGameUpdatesForIds(const ['game-1']);
  }

  @override
  Stream<Map<String, LiveGameUpdate>> subscribeToLiveGameUpdatesForTour(
    String tourId,
  ) {
    tourSubscriptions++;
    return _liveGameUpdatesForIds(const ['game-1']);
  }

  Stream<Map<String, LiveGameUpdate>> _liveGameUpdatesForIds(
    List<String> gameIds,
  ) {
    return stream.map((update) {
      if (update == null) return const <String, LiveGameUpdate>{};
      return {
        for (final gameId in gameIds)
          gameId: LiveGameUpdate.fromLegacyMap(gameId, update),
      };
    });
  }
}

PlayerCard _player(String name) {
  return PlayerCard(
    name: name,
    federation: 'USA',
    title: 'GM',
    rating: 2700,
    countryCode: 'USA',
    team: null,
  );
}

GamesTourModel _game({
  required String id,
  required GameStatus status,
  GameSource source = GameSource.supabase,
  String? fen,
  String? pgn,
  String? lastMove,
  DateTime? lastMoveTime,
  int? whiteClockSeconds,
  int? blackClockSeconds,
  String? timeControlText,
}) {
  return GamesTourModel(
    gameId: id,
    source: source,
    whitePlayer: _player('White'),
    blackPlayer: _player('Black'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round-1',
    tourId: 'tour-1',
    fen: fen,
    pgn: pgn,
    lastMove: lastMove,
    lastMoveTime: lastMoveTime,
    whiteClockSeconds: whiteClockSeconds,
    blackClockSeconds: blackClockSeconds,
    timeControlText: timeControlText,
  );
}

class _LiveGameProbe extends ConsumerWidget {
  const _LiveGameProbe({required this.game, required this.onBuild});

  final GamesTourModel game;
  final void Function(GamesTourModel game) onBuild;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liveGame = watchLiveGame(ref, game, batchKey: _batchKey());
    onBuild(liveGame);
    return const SizedBox.shrink();
  }
}

LiveGamesBatchKey _batchKey([List<String> gameIds = const ['game-1']]) {
  return LiveGamesBatchKey(
    scopeId: 'test:${gameIds.join(',')}',
    gameIds: gameIds,
  );
}

/// The games table and a Realtime feed that can swallow changes, as Supabase
/// does under load. Like the real client, the feed sends its own whole copy.
class _Server {
  _Server(
    this.async, {
    int games = 1,
    this.clock = 300,
    bool Function(String id)? isCovered,
    bool onlyCards = false,
  })
    : started = DateTime.utc(2026, 12, 28, 15) {
    for (var i = 0; i < games; i++) {
      table['g$i'] = _row('g$i', ply: 20, at: started);
    }
    _copy = Map.of(table);
    catchUp = LiveCatchUp(
      now: () => now().add(phoneIsAhead),
      random: Random(1),
      isCovered: isCovered,
      readMarks: (ids) async {
        lightReads++;
        return [
          for (final id in ids)
            LiveGameMark(
              gameId: id,
              status: table[id]!.status,
              lastMove: table[id]!.lastMove,
              lastMoveTime: table[id]!.lastMoveTime,
            ),
        ];
      },
      readRows: (ids) async {
        fullReads++;
        return [for (final id in ids) table[id]!];
      },
      onFinalRow: (row, _) => finals.add(row),
    );
    catchUp
        .follow<LiveRows>(
          open: () {
            opened++;
            feed = StreamController<LiveRows>();
            feed.add(Map.of(_copy));
            return feed.stream;
          },
          toRows: (rows) => rows,
          fromRows: (rows) => rows,
          onlyCards: onlyCards,
        )
        .listen((rows) => shown = rows, onError: (_) {});
    async.flushMicrotasks();
  }

  final FakeAsync async;
  final DateTime started;
  final int clock;
  final Map<String, LiveGameUpdate> table = {};
  final List<LiveGameUpdate> finals = [];
  late Map<String, LiveGameUpdate> _copy;
  late StreamController<LiveRows> feed;
  late final LiveCatchUp catchUp;
  LiveRows shown = const {};
  bool swallows = false;
  int lightReads = 0;
  int fullReads = 0;
  int opened = 0;

  /// The server's time, and what the phone's clock is off by.
  DateTime now() => started.add(async.elapsed);
  Duration phoneIsAhead = Duration.zero;

  LiveGameUpdate _row(
    String id, {
    required int ply,
    required DateTime at,
    String status = '*',
  }) => LiveGameUpdate(
    gameId: id,
    pgn: 'ply $ply',
    fen: '8/8/8/8/8/8/8/8 ${ply.isEven ? 'w' : 'b'} - - 0 ${ply ~/ 2 + 1}',
    lastMove: 'move$ply',
    lastMoveTime: at.toIso8601String(),
    lastClockWhite: clock,
    lastClockBlack: clock,
    status: status,
  );

  int ply(LiveRows rows, String id) => int.parse(rows[id]!.pgn!.split(' ').last);

  void play(String id, {String status = '*', bool moves = true}) {
    table[id] = _row(
      id,
      ply: ply(table, id) + (moves ? 1 : 0),
      at: moves ? now() : DateTime.parse(table[id]!.lastMoveTime!),
      status: status,
    );
    if (swallows) return;
    _copy = {..._copy, id: table[id]!};
    feed.add(Map.of(_copy));
    async.flushMicrotasks();
  }

  void wait(int seconds) => async.elapse(Duration(seconds: seconds));
}

void main() {
  group('changes the live feed swallows', () {
    test('a middle move: the clock at zero finds it, and it stays', () {
      fakeAsync((async) {
        final server = _Server(async, games: 2, clock: 12);
        server.wait(5);
        server.swallows = true;
        server.play('g0');
        expect(server.ply(server.shown, 'g0'), 20);
        // 7 s to zero, and at most 20 more.
        server.wait(28);
        expect(server.ply(server.shown, 'g0'), 21);

        // The feed is back with the other game, and its copy is still old.
        server.swallows = false;
        server.play('g1');
        expect(server.ply(server.shown, 'g1'), 21);
        expect(server.ply(server.shown, 'g0'), 21);
        server.play('g0');
        expect(server.ply(server.shown, 'g0'), 22);
      });
    });

    test('the last move and the result, with time on the clock', () {
      fakeAsync((async) {
        final server = _Server(async);
        server.wait(5);
        server.swallows = true;
        server.play('g0');
        server.wait(52);
        expect(server.ply(server.shown, 'g0'), 21);
        server.play('g0', status: '1-0');
        server.wait(52);
        expect(server.shown['g0']!.status, '1-0');
        expect(server.ply(server.shown, 'g0'), 22);
        // Over: nobody asks for it again.
        server.wait(60);
        final reads = server.lightReads;
        server.wait(3600);
        expect(server.lightReads, reads);
      });
    });

    test('a move that came after the result reaches the finished card', () {
      fakeAsync((async) {
        final server = _Server(async);
        server.wait(5);
        server.play('g0', moves: false, status: '1-0');
        server.swallows = true;
        server.play('g0', status: '1-0');
        server.wait(20);
        expect(server.finals.single.pgn, 'ply 21');
      });
    });

    test('what the others missed when the feed comes back with one game', () {
      fakeAsync((async) {
        final server = _Server(async, games: 3, clock: 5400);
        server.wait(1);
        server.swallows = true;
        server.wait(24);
        server.play('g1');
        server.play('g2', moves: false, status: '1/2-1/2');
        server.wait(2);
        server.swallows = false;
        server.play('g0');
        server.wait(16);
        expect(server.ply(server.shown, 'g1'), 21);
        expect(server.shown['g2']!.status, '1/2-1/2');
      });
    });

    test('a closed stream is opened again, without hurry when it keeps failing', () {
      fakeAsync((async) {
        final server = _Server(async);
        server.feed.close();
        server.wait(2);
        expect(server.opened, 2);
        for (var i = 0; i < 600; i++) {
          if (!server.feed.isClosed) server.feed.close();
          server.wait(1);
        }
        expect(server.opened, lessThan(20));
      });
    });

    test('a repaired result that the relay takes back is asked for again', () {
      fakeAsync((async) {
        final server = _Server(async);
        server.wait(5);
        server.swallows = true;
        server.play('g0', status: '1-0');
        server.wait(60);
        expect(server.shown['g0']!.status, '1-0');
        // Reopened with the same move: older than the repair by its looks.
        server.swallows = false;
        server.play('g0', moves: false);
        expect(server.shown['g0']!.status, '1-0');
        server.wait(12);
        expect(server.shown['g0']!.status, '*');
      });
    });

    test('an abandoned game does not end the checks of the others', () {
      for (var minutes = 170; minutes < 180; minutes++) {
        fakeAsync((async) {
          final server = _Server(async, games: 2, clock: 5400);
          final abandoned = server.now().subtract(Duration(minutes: minutes));
          server.table['old'] = server._row('old', ply: 9, at: abandoned);
          server.catchUp
              .follow<LiveRows>(
                open: () => Stream.multi(
                  (stream) => stream.add({'old': server.table['old']!}),
                ),
                toRows: (rows) => rows,
                fromRows: (rows) => rows,
              )
              .listen((_) {});
          server.swallows = true;
          server.wait(1200);
          server.play('g0');
          server.wait(121);
          expect(server.ply(server.shown, 'g0'), 21, reason: '$minutes');
        });
      }
    });

    test('a wrong phone clock neither reads all the time nor never', () {
      for (final minutes in [-60, -5, 5, 15, 60, 240]) {
        fakeAsync((async) {
          final server = _Server(async, games: 8, clock: 600)
            ..phoneIsAhead = Duration(minutes: minutes);
          for (var second = 0; second < 1800; second++) {
            if (second == 900) server.phoneIsAhead -= const Duration(hours: 1);
            if (second % 4 == 0) server.play('g${second ~/ 4 % 8}');
            server.wait(1);
          }
          expect(server.lightReads, lessThan(20), reason: '$minutes ahead');
          server.swallows = true;
          server.play('g0');
          server.wait(40);
          expect(
            server.ply(server.shown, 'g0'),
            server.ply(server.table, 'g0'),
            reason: '$minutes ahead',
          );
        });
      }
    });

    test('pairings alone ask for nothing, until the round has begun', () {
      fakeAsync((async) {
        final server = _Server(async, games: 25);
        server.table.updateAll(
          (id, _) => LiveGameUpdate(gameId: id, pgn: 'ply 0', status: '*'),
        );
        server.feed.add(Map.of(server.table));
        server.wait(18000);
        expect(server.lightReads, 0);

        // The feed is dead when the round begins; the event page's own read
        // sees the first moves.
        server.swallows = true;
        for (final id in server.table.keys.toList()) {
          server.play(id);
        }
        server.catchUp.noteBegun(server.table.keys);
        server.wait(16);
        expect(server.shown.keys.every((id) => server.ply(server.shown, id) == 1), isTrue);
        expect((server.lightReads, server.fullReads), (1, 1));
      });
    });

    test('few reads: a busy page nearly none, an outage a handful a minute', () {
      ({double light, double full}) perMinute(
        int games,
        int secondsPerMove, {
        bool swallows = false,
      }) {
        late _Server server;
        fakeAsync((async) {
          server = _Server(async, games: games, clock: 900)
            ..swallows = swallows;
          for (var second = 0; second < 1800; second++) {
            for (var i = 0; i < games; i++) {
              if ((second + i * 7) % secondsPerMove == 0) server.play('g$i');
            }
            server.wait(1);
          }
        });
        return (light: server.lightReads / 30, full: server.fullReads / 30);
      }

      final busy = perMinute(20, 20);
      final classical = perMinute(4, 180);
      final board = perMinute(1, 180);
      final outage = perMinute(20, 20, swallows: true);
      final boardOutage = perMinute(1, 180, swallows: true);
      // ignore: avoid_print
      print('reads a minute: 20 rapid boards $busy, 4 classical $classical, '
          'one classical board $board, 20 rapid without a feed $outage, '
          'that board without a feed $boardOutage');
      late _Server blitz;
      fakeAsync((async) {
        // A 3+2 round: a move about every 5 s, the games end one by one.
        blitz = _Server(async, games: 20, clock: 8);
        final random = Random(3);
        final next = List.generate(20, (_) => random.nextInt(8));
        final ends = List.generate(20, (_) => 200 + random.nextInt(500));
        for (var second = 0; second < 720; second++) {
          for (var i = 0; i < 20; i++) {
            if (second < next[i] || next[i] < 0) continue;
            final over = second >= ends[i];
            blitz.play('g$i', status: over ? '1-0' : '*');
            next[i] = over ? -1 : second + 1 + random.nextInt(9);
          }
          blitz.wait(1);
        }
      });
      // ignore: avoid_print
      print('a 3+2 round of 12 minutes: ${blitz.lightReads} light reads');
      expect(blitz.lightReads, lessThan(8));
      expect(blitz.fullReads, 0);
      expect(busy.light, lessThan(0.4));
      expect(busy.full, 0);
      expect(classical.light, lessThan(2.4));
      expect(board.light, lessThan(1.5));
      expect(outage.light, lessThan(2.5));
      expect(outage.full, lessThan(2.5));
    });
  });

  group('rows of the round from the database', () {
    final start = DateTime.utc(2026, 12, 29, 14);
    const san = ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6'];
    ({String fen, String uci, String pgn}) after(int plies) {
      Position position = Chess.initial;
      var uci = '';
      for (final move in san.take(plies)) {
        final parsed = position.parseSan(move)!;
        uci = parsed.uci;
        position = position.playUnchecked(parsed);
      }
      return (
        fen: position.fen,
        uci: uci,
        pgn: '${san.take(plies).join(' ')} *',
      );
    }

    DateTime movedAt(int plies) => start.add(Duration(seconds: 10 * plies));
    LiveGameUpdate row(
      int plies, {
      String status = '*',
      int clock = 100,
      String id = 'g',
    }) => LiveGameUpdate(
      gameId: id,
      fen: after(plies).fen,
      lastMove: plies == 0 ? null : after(plies).uci,
      lastMoveTime: plies == 0 ? null : movedAt(plies).toIso8601String(),
      lastClockWhite: clock,
      lastClockBlack: clock,
      status: status,
    );
    // What the feed has brought to the card.
    GamesTourModel fed(int plies, {GameStatus status = GameStatus.ongoing}) =>
        _game(
          id: 'g',
          status: status,
          fen: after(plies).fen,
          pgn: after(plies).pgn,
          lastMove: after(plies).uci,
          lastMoveTime: movedAt(plies),
          whiteClockSeconds: 120,
          blackClockSeconds: 120,
        );

    test('a late row of the feed never wins, a newer one does', () {
      for (final plies in [1, 2, 3]) {
        final shown = mergeLiveRoundRow(fed(plies), LiveRoundRow(row(4)));
        expect(shown.fen, after(4).fen);
        expect(shown.lastMove, after(4).uci);
        expect(shown.lastMoveTime, movedAt(4));
        expect((shown.whiteClockSeconds, shown.blackClockSeconds), (100, 100));
        // The feed's notation is all there is, and it is not drawn over it.
        expect(shown.pgn, after(plies).pgn);
      }
      final ahead = fed(5);
      expect(mergeLiveRoundRow(ahead, LiveRoundRow(row(4))), same(ahead));
    });

    test('a result shows at once and is not reopened by an older answer', () {
      expect(
        mergeLiveRoundRow(
          fed(4),
          LiveRoundRow(row(4, status: '1-0')),
        ).gameStatus,
        GameStatus.whiteWins,
      );
      final over = fed(4, status: GameStatus.whiteWins);
      expect(mergeLiveRoundRow(over, LiveRoundRow(row(4))), same(over));
    });

    test('time added at move 40 counts once while the notation is behind', () {
      String clock(int seconds) =>
          '0:${'${seconds ~/ 60}'.padLeft(2, '0')}:'
          '${'${seconds % 60}'.padLeft(2, '0')}';
      // Knights go out and back, so any number of moves is legal.
      const shuffle = ['Nf3', 'Nf6', 'Ng1', 'Ng8'];
      final pgn = [
        for (var ply = 0; ply < 78; ply++)
          '${shuffle[ply % 4]} {[%clk ${ply < 2 ? '1:29:00' : clock(600)}]}',
      ].join(' ');
      GamesTourModel shown(int ply, int seconds) => mergeLiveRoundRow(
        _game(
          id: 'g',
          status: GameStatus.ongoing,
          pgn: '$pgn *',
          timeControlText: '90 min / 40 moves + 30 min + 30 sec / move',
        ),
        LiveRoundRow(
          LiveGameUpdate(
            gameId: 'g',
            fen:
                'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 '
                '${ply ~/ 2 + 1}',
            lastMove: 'a2a3',
            lastClockWhite: seconds,
            lastClockBlack: seconds,
            status: '*',
          ),
        ),
      );
      // After move 41: not credited by the source yet, then credited.
      expect(shown(82, 500).whiteClockSeconds, 500 + 1800);
      expect(shown(82, 2300).whiteClockSeconds, 2300);
      expect(shown(78, 500).whiteClockSeconds, 500);
    });

    test('a move taken back needs two reads and then stays back', () {
      fakeAsync((async) {
        var table = row(5);
        var read = 0;
        var fresh = true;
        DateTime at() => start.add(Duration(seconds: fresh ? ++read : read));
        final rows = LiveRoundRows((_) async => (at: at(), rows: {'g': table}));
        LiveRoundRow? held;
        final seen = <String?>[];
        rows.watch('r', 'g', (row) {
          held = row;
          seen.add(row?.row.fen);
        });
        async.elapse(const Duration(seconds: 1));
        // One odd answer passes unseen.
        table = row(4);
        async.elapse(const Duration(seconds: 3));
        table = row(5);
        async.elapse(const Duration(seconds: 3));
        expect(seen, [after(5).fen]);
        // The same read twice is still one read.
        table = row(4);
        async.elapse(const Duration(seconds: 3));
        fresh = false;
        async.elapse(const Duration(seconds: 12));
        expect(held!.row, row(5));
        fresh = true;
        async.elapse(const Duration(seconds: 4));
        expect(held!.row, row(4));
        // The feed brings the withdrawn move late.
        final shown = mergeLiveRoundRow(fed(5), held!);
        expect((shown.fen, shown.pgn), (after(4).fen, null));
        // Played again, it counts again.
        table = row(5, clock: 90);
        async.elapse(const Duration(seconds: 4));
        expect(mergeLiveRoundRow(fed(5), held!).whiteClockSeconds, 90);
        expect(held!.takenBack, isEmpty);
        // An older answer from another cache is left out.
        read = 1;
        table = row(6);
        async.elapse(const Duration(seconds: 4));
        expect(held!.row, row(5, clock: 90));
        rows.dispose();
      });
    });

    test('one question per round, and none when it is over or switched off', () {
      fakeAsync((async) {
        var asked = 0;
        Map<String, LiveGameUpdate>? table = {
          for (var i = 0; i < 20; i++)
            'g$i': LiveGameUpdate(gameId: 'g$i', status: '*'),
        };
        final rows = LiveRoundRows((_) async {
          asked++;
          final answer = table;
          return answer == null ? null : (at: null, rows: answer);
        });
        final stops = [
          for (var i = 0; i < 20; i++) rows.watch('r', 'g$i', (_) {}),
        ];
        int during(int seconds) {
          final before = asked;
          async.elapse(Duration(seconds: seconds));
          return asked - before;
        }

        expect(during(1), 1);
        // Pairings have no position yet and are still looked after.
        expect(during(60), inInclusiveRange(5, 7));
        table = {for (var i = 0; i < 20; i++) 'g$i': row(4, id: 'g$i')};
        during(12);
        expect(during(60), inInclusiveRange(18, 22));
        expect(rows.covers('g3'), isTrue);
        // Scrolling holds the questions; many short stops add none.
        rows.onHold = true;
        expect(during(10), 0);
        for (var i = 0; i < 30; i++) {
          rows
            ..onHold = false
            ..onHold = true;
        }
        rows.onHold = false;
        expect(during(1), lessThan(2));

        table = null;
        during(4);
        expect(rows.covers('g3'), isFalse);
        expect(rows.rowOf('r', 'g3'), isNull);
        // Neither another round nor coming back to the app asks meanwhile.
        final stopOther = rows.watch('other', 'x', (_) {});
        rows
          ..active = false
          ..active = true;
        expect(during(240), lessThan(2));
        table = {'g3': row(5, id: 'g3')};
        during(120);
        expect(rows.rowOf('r', 'g3')!.row.fen, after(5).fen);
        stopOther();
        table = {'g3': row(5, id: 'g3', status: '1-0')};
        during(20);
        expect(during(600), 0);
        for (final stop in stops) {
          stop();
        }
        rows.dispose();
        expect(async.pendingTimers, isEmpty);
      }, initialTime: movedAt(4));
    });

    test('a round that cannot be read is asked less and less', () {
      fakeAsync((async) {
        var asked = 0;
        final rows = LiveRoundRows((_) async {
          asked++;
          throw Exception('down');
        });
        rows.watch('r', 'g', (_) {});
        async.elapse(const Duration(minutes: 5));
        expect(asked, inInclusiveRange(8, 16));
        rows.dispose();
      });
    });

    test('nothing is asked in the background or under an open board', () {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      // The steps a phone goes through.
      void go(List<AppLifecycleState> states) =>
          states.forEach(binding.handleAppLifecycleStateChanged);
      const leave = [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ];
      const comeBack = [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ];
      fakeAsync((async) {
        var asked = 0;
        final container = ProviderContainer(
          overrides: [
            liveRoundFetchProvider.overrideWithValue((_) async {
              asked++;
              return (at: null, rows: {'g': row(4)});
            }),
          ],
        );
        final card = container.listen(
          liveRoundRowProvider((roundId: 'r', gameId: 'g')),
          (_, _) {},
        );
        int during(int seconds) {
          final before = asked;
          async.elapse(Duration(seconds: seconds));
          return asked - before;
        }

        expect(during(30), greaterThan(8));
        expect(card.read()!.row, row(4));
        go(leave);
        expect(during(600), 0);
        go(comeBack);
        expect(during(1), 1);
        final streaming = container.read(liveStreamHoldsProvider.notifier).hold(streams: false);
        expect(during(600), 0);
        streaming.streams = true;
        expect(during(1), 1);
        container.dispose();
      }, initialTime: movedAt(4));
    });

    test('the body of the endpoint, and its off switch', () {
      expect(parseLiveRound('{"off":true}'), isNull);
      final answer = parseLiveRound(
        '{"at":1798555259564,"games":[{"id":"a","board_nr":1,"fen":null,'
        '"last_move":null,"last_move_time":null,"last_clock_white":5430,'
        '"last_clock_black":5430,"status":"*"}]}',
      )!;
      expect(answer.at!.isUtc, isTrue);
      expect(answer.rows['a']!.lastClockWhite, 5430);
    });

    test('cards that read the round ask for nothing else, a board does', () {
      ({int reads, int ply}) lost({required bool onlyCards}) {
        late ({int reads, int ply}) result;
        fakeAsync((async) {
          var covered = true;
          final server = _Server(
            async,
            games: 3,
            isCovered: (_) => covered,
            onlyCards: onlyCards,
          );
          server.wait(5);
          server.swallows = true;
          server.play('g0');
          server.wait(600);
          result = (
            reads: server.lightReads + server.fullReads,
            ply: server.ply(server.shown, 'g0'),
          );
          // Switched off or unreachable: the old way finds the move.
          covered = false;
          server.wait(30);
          expect(server.ply(server.shown, 'g0'), 21);
        });
        return result;
      }

      expect(lost(onlyCards: true), (reads: 0, ply: 20));
      final board = lost(onlyCards: false);
      expect(board.reads, greaterThan(0));
      expect(board.ply, 21);
    });
  });

  group('whether live cards move', () {
    late ProviderContainer container;
    late LiveStreamHolds holds;
    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
      holds = container.read(liveStreamHoldsProvider.notifier);
    });
    bool moving() => container.read(shouldStreamProvider);

    test('the page on top decides, and gives it back', () {
      final event = holds.hold(streams: true);
      event.streams = false;
      final board = holds.hold(streams: false);
      expect(moving(), isFalse);
      final switcher = holds.hold(streams: true);
      expect(moving(), isTrue);
      switcher.release();
      expect(moving(), isFalse);
      // The event is back in view before the board's route has ended.
      event.resume();
      expect(moving(), isTrue);
      board.release();
      expect(moving(), isTrue);
    });

    test('nothing stays behind, in whatever order the pages go', () {
      final event = holds.hold(streams: true)..streams = false;
      final linkedBoard = holds.hold(streams: false);
      event.release();
      expect(moving(), isFalse);
      linkedBoard.release();
      expect(moving(), isTrue);
      // A late word from a page that is gone.
      event.streams = false;
      event.resume();
      linkedBoard.release();
      expect(moving(), isTrue);
    });

    test('a hold ends with its route', () async {
      final route = PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const SizedBox(),
      );
      holds.hold(streams: false).until(route);
      expect(moving(), isFalse);
      route.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(moving(), isTrue);
    });
  });

  group('liveGameCardProvider', () {
    testWidgets('covered cards release live batches while the switcher stays enabled', (tester) async {
      final updates = StreamController<Map<String, dynamic>?>.broadcast();
      final repository = _FakeGameStreamRepository(updates.stream);
      final container = ProviderContainer(overrides: [
        gameStreamRepositoryProvider.overrideWithValue(repository),
      ]);
      final visible = ValueNotifier(true);
      var latest = _game(id: 'game-1', status: GameStatus.ongoing);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, enabled, child) => TickerMode(enabled: enabled, child: child!),
          child: _LiveGameProbe(game: latest, onBuild: (game) => latest = game),
        ),
      ));
      await tester.pump();
      expect(updates.hasListener, isTrue);
      visible.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(container.read(shouldStreamProvider), isTrue);
      expect(updates.hasListener, isFalse);
      visible.value = true;
      await tester.pump();
      await tester.pump();
      updates.add({'status': '1-0', 'pgn': '1. e4 1-0'});
      await tester.pump();
      await tester.pump();
      expect(latest.gameStatus, GameStatus.whiteWins);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(milliseconds: 1));
      await updates.close();
      visible.dispose();
    });

    const afterE4 =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    const afterE4E5 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    const pgnAfterE4E5 = '''
[Event "Test"]

1. e4 e5 *
''';

    test('finished base games do not consume the live row stream', () async {
      final repository = _FakeGameStreamRepository(
        const Stream<Map<String, dynamic>?>.empty(),
      );

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      container.read(baseGameProvider('game-1').notifier).state = _game(
        id: 'game-1',
        status: GameStatus.whiteWins,
        fen: afterE4,
        lastMove: 'e2e4',
      );

      final sub = container.listen(
        scopedLiveGameCardProvider(
          LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
        ),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(sub.read()?.fen, afterE4);
      expect(repository.batchSubscriptions, 0);

      final liveGame = sub.read();
      expect(liveGame?.gameStatus, GameStatus.whiteWins);
      expect(liveGame?.lastMove, 'e2e4');
      expect(liveGame?.fen, afterE4);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(baseGameProvider('game-1'))?.fen, afterE4);
    });

    test('a move found after the result shows until the result changes', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final card = container.listen(liveGameCardProvider('g'), (_, __) {});
      final base = container.read(baseGameProvider('g').notifier);
      final moved = DateTime.utc(2026, 12, 28, 15);
      base.state = _game(
        id: 'g',
        status: GameStatus.whiteWins,
        lastMove: 'e2e4',
        lastMoveTime: moved,
      );
      expect(card.read()!.lastMove, 'e2e4');
      container.read(liveFinalRowProvider('g').notifier).state = (
        row: LiveGameUpdate(
          gameId: 'g',
          lastMove: 'e7e5',
          lastMoveTime: moved.toIso8601String(),
          status: '1-0',
        ),
        status: '1-0',
      );
      expect(card.read()!.lastMove, 'e7e5');
      // The arbiter makes it a draw, with the same time of the last move.
      base.state = card.read()!.copyWith(gameStatus: GameStatus.draw);
      expect(card.read()!.gameStatus, GameStatus.draw);
    });

    test('context batch keys include only subscribable live game ids', () {
      final liveGame = _game(id: 'game-1', status: GameStatus.ongoing);
      final finishedGame = _game(id: 'game-2', status: GameStatus.draw);
      final databaseGame = _game(
        id: 'gamebase-1',
        status: GameStatus.ongoing,
        source: GameSource.gamebase,
      );

      final key = liveContextBatchKeyForGame(
        game: liveGame,
        contextGames: [liveGame, finishedGame, databaseGame],
        scopePrefix: 'test_context',
      );

      expect(key, isNotNull);
      expect(key!.gameIds, ['game-1']);
      expect(
        liveContextBatchKeyForGame(
          game: finishedGame,
          contextGames: [liveGame, finishedGame, databaseGame],
          scopePrefix: 'test_context',
        ),
        isNull,
      );
      expect(
        liveContextBatchKeyForGame(
          game: databaseGame,
          contextGames: [liveGame, finishedGame, databaseGame],
          scopePrefix: 'test_context',
        ),
        isNull,
      );
    });

    test('live batch key map chunks only subscribable games', () {
      final liveGames = [
        for (var i = 0; i < 26; i++)
          _game(
            id: 'live-${i.toString().padLeft(2, '0')}',
            status: GameStatus.ongoing,
          ),
      ];
      final finishedGame = _game(id: 'finished-1', status: GameStatus.draw);
      final databaseGame = _game(
        id: 'database-1',
        status: GameStatus.ongoing,
        source: GameSource.gamebase,
      );

      final keys = liveBatchKeysForGames(
        games: [...liveGames, finishedGame, databaseGame],
        scopePrefix: 'test_chunk',
        batchSize: 25,
      );

      expect(keys.length, 26);
      expect(keys.containsKey(finishedGame.gameId), isFalse);
      expect(keys.containsKey(databaseGame.gameId), isFalse);
      expect(keys['live-00'], same(keys['live-24']));
      expect(keys['live-00'], isNot(same(keys['live-25'])));
      expect(keys['live-00']!.gameIds.length, 25);
      expect(keys['live-25']!.gameIds, ['live-25']);
    });

    testWidgets(
      'parent rebuilds cannot overwrite newer streamed clocks at the same ply',
      (tester) async {
        final controller = StreamController<Map<String, dynamic>?>();
        addTearDown(controller.close);

        final container = ProviderContainer(
          overrides: [
            gameStreamRepositoryProvider.overrideWithValue(
              _FakeGameStreamRepository(controller.stream),
            ),
          ],
        );
        addTearDown(container.dispose);

        final moveTime = DateTime.utc(2026, 4, 29, 12);
        final parentGame = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4E5,
          pgn: pgnAfterE4E5,
          lastMove: 'e7e5',
          lastMoveTime: moveTime,
          whiteClockSeconds: 120,
          blackClockSeconds: 130,
        );

        GamesTourModel? renderedGame;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _LiveGameProbe(
              game: parentGame,
              onBuild: (game) => renderedGame = game,
            ),
          ),
        );
        await tester.pump();

        controller.add({
          'fen': afterE4E5,
          'pgn': pgnAfterE4E5,
          'last_move': 'e7e5',
          'last_move_time': moveTime.toIso8601String(),
          'last_clock_white': 100,
          'last_clock_black': 110,
          'status': '*',
        });
        await tester.pump();
        await tester.pump();

        expect(renderedGame?.whiteClockSeconds, 100);
        expect(renderedGame?.blackClockSeconds, 110);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _LiveGameProbe(
              game: parentGame,
              onBuild: (game) => renderedGame = game,
            ),
          ),
        );
        await tester.pump();

        expect(renderedGame?.whiteClockSeconds, 100);
        expect(renderedGame?.blackClockSeconds, 110);
        expect(
          container.read(baseGameProvider('game-1'))?.whiteClockSeconds,
          100,
        );
        // The metadata cache is app-owned: dispose it before fake_async checks
        // for timers, rather than waiting for addTearDown after that check.
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump(const Duration(milliseconds: 1));
      },
    );

    test('disabled stream gate pauses card realtime subscriptions', () async {
      final controller = StreamController<Map<String, dynamic>?>();
      addTearDown(controller.close);
      final repository = _FakeGameStreamRepository(controller.stream);

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      final streaming = container.read(liveStreamHoldsProvider.notifier).hold(streams: false);
      container.read(baseGameProvider('game-1').notifier).state = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4,
        lastMove: 'e2e4',
      );

      final sub = container.listen(
        scopedLiveGameCardProvider(
          LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
        ),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(repository.individualSubscriptions, 0);
      expect(sub.read()?.fen, afterE4);

      controller.add({'fen': afterE4E5, 'last_move': 'e7e5', 'status': '*'});
      await Future<void>.delayed(Duration.zero);
      expect(sub.read()?.fen, afterE4);

      streaming.streams = true;
      await Future<void>.delayed(Duration.zero);
      expect(repository.individualSubscriptions, 0);
      expect(repository.batchSubscriptions, 1);

      controller.add({
        'fen': afterE4,
        'pgn': pgnAfterE4E5,
        'last_move': 'e7e5',
        'status': '*',
      });
      await Future<void>.delayed(Duration.zero);
      expect(sub.read()?.lastMove, 'e7e5');
      expect(sub.read()?.fen, afterE4E5);
    });

    test('scroll pause does not freeze grid-card live positions', () async {
      final controller = StreamController<Map<String, dynamic>?>();
      addTearDown(controller.close);
      final repository = _FakeGameStreamRepository(controller.stream);

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      container.read(liveGameCardsPauseReasonsProvider.notifier).state = {
        'scrolling',
      };
      container.read(baseGameProvider('game-1').notifier).state = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4,
        lastMove: 'e2e4',
      );

      final sub = container.listen(
        liveGamePositionProvider(
          LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
        ),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(repository.individualSubscriptions, 0);
      expect(repository.batchSubscriptions, 1);
      expect(sub.read()?.fen, afterE4);
      expect(sub.read()?.activePlayer, Side.black);

      controller.add({
        'fen': afterE4,
        'pgn': pgnAfterE4E5,
        'last_move': 'e7e5',
        'status': '*',
      });
      await Future<void>.delayed(Duration.zero);

      expect(sub.read()?.lastMove, 'e7e5');
      expect(sub.read()?.fen, afterE4E5);
      expect(sub.read()?.activePlayer, Side.white);
    });

    for (final clockFirst in [false, true]) {
      test(
        'final snapshot keeps both clocks (clock first: $clockFirst)',
        () async {
          final updates = StreamController<Map<String, dynamic>?>();
          addTearDown(updates.close);
          final container = ProviderContainer(
            overrides: [
              gameStreamRepositoryProvider.overrideWithValue(
                _FakeGameStreamRepository(updates.stream),
              ),
            ],
          );
          addTearDown(container.dispose);
          final base = baseGameProvider('game-1');
          container.read(base.notifier).state = _game(
            id: 'game-1',
            status: GameStatus.ongoing,
            fen: afterE4,
            lastMove: 'e2e4',
            whiteClockSeconds: 120,
            blackClockSeconds: 130,
          );
          final params = LiveGameWatchParams(
            gameId: 'game-1',
            batchKey: _batchKey(),
          );
          final position = liveGamePositionProvider(params);
          final clock = liveGameClockProvider(params);
          for (final provider
              in clockFirst ? [clock, position] : [position, clock]) {
            container.listen(provider, (_, __) {});
          }

          // Both projections queue a write to the same base. Once the result is
          // stored the stream closes, so it cannot supply the final clocks again.
          updates.add({
            'fen': afterE4E5,
            'last_move': 'e7e5',
            'last_clock_white': 100,
            'last_clock_black': 110,
            'status': '1/2-1/2',
          });
          await container.pump();
          expect(container.read(position)?.fen, afterE4E5);
          expect(container.read(clock)?.gameStatus, GameStatus.draw);
          await container.pump();
          final saved = container.read(base)!;
          expect(saved.lastMove, 'e7e5');
          expect(saved.gameStatus, GameStatus.draw);
          expect(saved.whiteClockSeconds, 100);
          expect(saved.blackClockSeconds, 110);
        },
      );
    }

    test('clock updates carry the matching side-to-move anchor', () async {
      final controller = StreamController<Map<String, dynamic>?>();
      addTearDown(controller.close);
      final repository = _FakeGameStreamRepository(controller.stream);

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      container.read(liveGameCardsPauseReasonsProvider.notifier).state = {
        'scrolling',
      };
      container.read(baseGameProvider('game-1').notifier).state = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4,
        lastMove: 'e2e4',
        lastMoveTime: DateTime.utc(2026, 4, 29, 12),
        whiteClockSeconds: 120,
        blackClockSeconds: 130,
      );

      final sub = container.listen(
        liveGameClockProvider(
          LiveGameWatchParams(gameId: 'game-1', batchKey: _batchKey()),
        ),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(sub.read()?.activePlayer, Side.black);
      expect(sub.read()?.blackClockSeconds, 130);

      final moveTime = DateTime.utc(2026, 4, 29, 12, 1);
      controller.add({
        'fen': afterE4,
        'pgn': pgnAfterE4E5,
        'last_move': 'e7e5',
        'last_move_time': moveTime.toIso8601String(),
        'last_clock_white': 100,
        'last_clock_black': 110,
        'status': '*',
      });
      await Future<void>.delayed(Duration.zero);

      final liveClockGame = sub.read();
      expect(liveClockGame?.lastMove, 'e7e5');
      expect(liveClockGame?.lastMoveTime, moveTime);
      expect(liveClockGame?.fen, afterE4E5);
      expect(liveClockGame?.activePlayer, Side.white);
      expect(liveClockGame?.whiteClockSeconds, 100);
      expect(liveClockGame?.blackClockSeconds, 110);
    });

    test(
      'disabled per-card stream gate avoids realtime subscriptions',
      () async {
        final repository = _FakeGameStreamRepository(
          const Stream<Map<String, dynamic>?>.empty(),
        );

        final container = ProviderContainer(
          overrides: [
            gameStreamRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);

        container.read(baseGameProvider('game-1').notifier).state = _game(
          id: 'game-1',
          status: GameStatus.ongoing,
          fen: afterE4,
          lastMove: 'e2e4',
        );

        final sub = container.listen(
          scopedLiveGameCardProvider(
            const LiveGameWatchParams(gameId: 'game-1', streamEnabled: false),
          ),
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(sub.close);

        expect(repository.individualSubscriptions, 0);
        expect(sub.read()?.fen, afterE4);
      },
    );

    test('cards without a realtime context do not open per-game channels', () {
      final repository = _FakeGameStreamRepository(
        const Stream<Map<String, dynamic>?>.empty(),
      );

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      container.read(baseGameProvider('gamebase-1').notifier).state = _game(
        id: 'gamebase-1',
        source: GameSource.gamebase,
        status: GameStatus.ongoing,
        fen: afterE4,
      );

      final sub = container.listen(
        scopedLiveGameCardProvider(
          const LiveGameWatchParams(gameId: 'gamebase-1'),
        ),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(repository.individualSubscriptions, 0);
      expect(repository.batchSubscriptions, 0);
      expect(repository.roundSubscriptions, 0);
      expect(repository.tourSubscriptions, 0);
      expect(sub.read()?.fen, afterE4);
    });

    test('supabase cards without context do not open round-wide channels', () {
      final repository = _FakeGameStreamRepository(
        const Stream<Map<String, dynamic>?>.empty(),
      );

      final container = ProviderContainer(
        overrides: [gameStreamRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      container.read(baseGameProvider('game-1').notifier).state = _game(
        id: 'game-1',
        status: GameStatus.ongoing,
        fen: afterE4,
      );

      final sub = container.listen(
        scopedLiveGameCardProvider(const LiveGameWatchParams(gameId: 'game-1')),
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(repository.individualSubscriptions, 0);
      expect(repository.batchSubscriptions, 0);
      expect(repository.roundSubscriptions, 0);
      expect(repository.tourSubscriptions, 0);
      expect(sub.read()?.fen, afterE4);
    });
  });

  testWidgets('a live grid card shows board, clocks and evaluation of one move', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final feed = EventReplay();
    addTearDown(feed.close);
    await tester.pumpWidget(feed.grid());
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }
    final card = find.byKey(const ValueKey('grid_game_grid-0'));
    Finder inside(Type type) =>
        find.descendant(of: card, matching: find.byType(type));

    var next = 0;
    // The last update of each batch; several moves can arrive in one frame.
    for (final (index, score) in [
      (0, '-1.0'),
      (4, '-1.0'), // Only the clocks change.
      (6, '+0.2'),
      (20, '-0.8'),
      (feed.updates.length - 1, '+1.0'),
    ]) {
      while (next <= index) {
        feed.send(next++);
      }
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      final update = feed.updates[index];
      final board = tester.widget<StaticChessboard>(inside(StaticChessboard));
      final bar = inside(EvaluationBarWidgetForGames);
      expect(board.fen, update.fen);
      expect(board.lastMove?.uci, update.lastMove);
      expect(tester.widget<EvaluationBarWidgetForGames>(bar).fen, update.fen);
      expect(
        find.descendant(of: bar, matching: find.text(score)),
        findsOneWidget,
      );
      // Black is above the board, White below.
      expect(
        tester
            .widgetList<AtomicCountdownText>(inside(AtomicCountdownText))
            .map((clock) => clock.clockSeconds),
        [update.lastClockBlack, update.lastClockWhite],
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('live cards run again after a list that closes while it moves', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    Future<void> show(Widget list) => tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              Consumer(
                builder: (_, ref, _) =>
                    Text('${ref.watch(liveGameCardsPausedProvider)}'),
              ),
              list,
            ],
          ),
        ),
      ),
    );
    final notifier = container.read(liveGameCardsPauseReasonsProvider.notifier);
    await show(_MovingList(notifier));
    setLiveGameCardsPausedWithNotifier(notifier, reason: 'list', paused: true);
    await tester.pump();
    expect(find.text('true'), findsOneWidget);

    await show(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('false'), findsOneWidget);
  });
}

class _MovingList extends StatefulWidget {
  const _MovingList(this.notifier);

  final StateController<Set<String>> notifier;

  @override
  State<_MovingList> createState() => _MovingListState();
}

class _MovingListState extends State<_MovingList> {
  @override
  void dispose() {
    setLiveGameCardsPausedWithNotifier(
      widget.notifier,
      reason: 'list',
      paused: false,
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
