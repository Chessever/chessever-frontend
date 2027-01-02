import 'dart:async';
import 'dart:math';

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
  }) : started = DateTime.utc(2026, 12, 28, 15) {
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

  int ply(LiveRows rows, String id) =>
      int.parse(rows[id]!.pgn!.split(' ').last);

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

    test(
      'a closed stream is opened again, without hurry when it keeps failing',
      () {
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
      },
    );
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
  });

  group('liveGameCardProvider', () {
    const afterE4 =
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    const afterE4E5 =
        'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
    const pgnAfterE4E5 = '''
[Event "Test"]

1. e4 e5 *
''';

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
