import 'dart:async';
import 'dart:convert';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/watch/core/watch_eval.dart';
import 'package:chessever2/watch/core/watch_models.dart';
import 'package:chessever2/watch/core/watch_repository.dart';
import 'package:chessever2/watch/ui/watch_board.dart';
import 'package:chessever2/watch/ui/watch_event_boards_page.dart';
import 'package:chessever2/watch/ui/watch_game_page.dart';
import 'package:chessever2/watch/ui/watch_event_pages.dart';
import 'package:chessever2/watch/ui/watch_home_page.dart';
import 'package:chessever2/watch/ui/watch_live_clock.dart';
import 'package:chessever2/watch/watch_controller.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_watchos/flutter_watchos.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'watch_live_test_support.dart';

const oldFen =
    'r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3';
const newFen =
    'r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3';
const oldPgn = '1. e4 e5 2. Nf3 Nc6 *';
Map<String, dynamic> row({String id = 'g1'}) => {
  'id': id,
  'round_id': 'r1',
  'round_slug': 'r1',
  'tour_id': 't1',
  'tour_slug': 't1',
  'status': '*',
  'fen': oldFen,
  'last_move': 'b8c6',
  'last_clock_white': 120,
  'last_clock_black': 121,
  'last_move_time': DateTime.now()
      .subtract(const Duration(seconds: 10))
      .toIso8601String(),
  'players': [
    {'name': 'White'},
    {'name': 'Black'},
  ],
};

class _Bindings extends WatchOSNativeBindings {
  _Bindings() : super.forTesting();
  bool dimmed = false;
  @override
  bool get alwaysOnActive => dimmed;
  @override
  set crownMode(int value) {}
  @override
  int get crownMode => 0;
  @override
  double consumeCrownDelta() => 0;
}

class _Request {
  _Request(this.ids) {
    events = StreamController<Games>.broadcast(
      sync: true,
      onCancel: () => active = false,
    );
  }
  final List<String> ids;
  late final StreamController<Games> events;
  bool active = true;
}

class _Repository extends WatchRepository {
  _Repository() : super(apiKey: 'key');
  Games current = Games.fromJson(row());
  String? pgn = oldPgn;
  Completer<Games?>? pending;
  int fetches = 0;
  final changes = StreamController<WatchChange>.broadcast(sync: true);
  @override
  Stream<WatchChange> watchChanges(List<WatchTable> tables) =>
      changes.stream.where(
        (change) =>
            change.connected || tables.any((t) => t.name == change.table),
      );
  @override
  Stream<WatchChange> watchEvaluation(String fen) => changes.stream.where(
    (change) => change.connected || change.table == 'evals',
  );
  final requests = <_Request>[];
  @override
  Stream<Games> watchGames(Iterable<String> ids) {
    final request = _Request(ids.toList());
    requests.add(request);
    return request.events.stream;
  }

  void emit(Games game) {
    for (final request in requests.toList()) {
      if (request.active && request.ids.contains(game.id)) {
        request.events.add(game);
      }
    }
  }

  @override
  Future<Games?> game(String id) async {
    fetches++;
    return pending?.future ?? current;
  }

  @override
  Future<String?> gamePgn(String id) async => pgn;
}

class _SurfaceRepository extends _Repository {
  String eventName = 'Open';
  double score = 0;
  int loads = 0;
  WatchEvent get event => WatchEvent(id: 'e1', name: eventName);
  WatchTour get tour => WatchTour(
    id: 't1',
    eventId: 'e1',
    name: 'Open',
    players: [
      WatchStanding(
        name: 'White',
        score: score,
        played: score.toInt(),
        rank: 1,
      ),
    ],
  );
  @override
  Future<List<WatchEvent>> events({int offset = 0}) async {
    loads++;
    return [event];
  }

  @override
  Future<WatchEvent?> currentEvent(String id) async => event;
  @override
  Future<String?> eventArtwork(String id) async => null;
  @override
  Future<List<WatchTour>> tours(String eventId) async {
    loads++;
    return [tour];
  }

  @override
  Future<List<WatchRound>> eventRounds(Iterable<String> ids) async => [
    const WatchRound(id: 'r1', tourId: 't1', name: 'Round 1'),
  ];
  @override
  Future<List<Games>> eventBoards(Iterable<String> ids) async => [current];
  @override
  Future<List<Games>> gamesByIds(Iterable<String> ids) async => [current];
  @override
  Future<List<Games>> scorecard(String tourId, WatchStanding player) async => [
    current,
  ];
}

void main() {
  late _Bindings bindings;
  late WatchEvalSource oldEval;
  setUp(() {
    bindings = _Bindings();
    WatchAlwaysOn.bindingsOverride = bindings;
    WatchCrown.instance.bindingsOverride = bindings;
    WatchCrown.instance.debugAutoTick = false;
    oldEval = WatchEvalSource.shared;
    WatchEvalSource.shared = WatchEvalSource(
      client: MockClient((_) async => http.Response('', 404)),
    );
  });
  tearDown(() {
    WatchAlwaysOn.bindingsOverride = null;
    WatchCrown.instance.bindingsOverride = null;
    WatchCrown.instance.debugAutoTick = true;
    WatchEvalSource.shared.dispose();
    WatchEvalSource.shared = oldEval;
  });
  Future<void> open(WidgetTester tester, _Repository repo) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: WatchGamePage(
          controller: WatchController(repository: repo),
          game: repo.current,
          startFocused: false,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  String? shown(WidgetTester tester) =>
      tester.widget<WatchBoard>(find.byType(WatchBoard)).fen;

  testWidgets('idle live page never polls the network', (tester) async {
    final repo = _Repository();
    await open(tester, repo);
    final before = repo.fetches;
    await tester.pump(const Duration(minutes: 5));
    await tester.pump();
    expect(repo.fetches, before);
    await tester.pumpWidget(const SizedBox());
    repo.dispose();
  });
  testWidgets('Current receives metadata changes without refresh', (
    tester,
  ) async {
    final repo = _SurfaceRepository();
    final controller = WatchController(repository: repo)
      ..events = [repo.event]
      ..hasMore = false;
    await tester.pumpWidget(
      CupertinoApp(home: WatchHomePage(controller: controller)),
    );
    await tester.pumpAndSettle();
    repo.eventName = 'Renamed Open';
    repo.changes.add(
      WatchChange('group_broadcasts', {'id': 'e1', 'name': repo.eventName}),
    );
    await tester.pumpAndSettle();
    expect(find.text('Renamed Open'), findsOneWidget);
    final before = repo.loads;
    await tester.pump(const Duration(minutes: 5));
    expect(repo.loads, before);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  testWidgets('published standings change while their page stays open', (
    tester,
  ) async {
    final repo = _SurfaceRepository();
    final controller = WatchController(repository: repo);
    await tester.pumpWidget(
      CupertinoApp(home: watchStandingsPage(controller, repo.tour)),
    );
    await tester.pumpAndSettle();
    repo.score = 1;
    repo.changes.add(const WatchChange('tours', {'id': 't1'}));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 / 1'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  testWidgets('a scorecard updates score and results without leaving it', (
    tester,
  ) async {
    final repo = _SurfaceRepository();
    final controller = WatchController(repository: repo);
    await tester.pumpWidget(
      CupertinoApp(
        home: watchScorecardPage(
          controller,
          repo.tour,
          repo.tour.players.first,
        ),
      ),
    );
    await tester.pumpAndSettle();
    repo.score = 1;
    repo.current = repo.current.copyWith(status: '1-0');
    repo.changes.add(WatchChange('games', {...row(), 'status': '1-0'}));
    await tester.pumpAndSettle();
    expect(find.text('1 / 1'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  testWidgets('an eval published after opening updates the same position bar', (
    tester,
  ) async {
    final repo = _Repository();
    await open(tester, repo);
    await tester.pump(const Duration(milliseconds: 300));
    repo.changes.add(
      const WatchChange('evals', {
        'depth': 18,
        'pvs': [
          {'cp': 240},
        ],
      }),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.textContaining('+2.4', skipOffstage: false), findsOneWidget);
    expect(shown(tester), oldFen);
    await tester.pumpWidget(const SizedBox());
    repo.dispose();
  });
  test(
    'event and round aggregates follow results on boards outside the viewport',
    () async {
      final repo = _SurfaceRepository();
      final feed = WatchEventFeed(repo, repo.event);
      await feed.load();
      feed.watchEvent(true);
      expect(feed.sections.single.playing, 1);
      repo.changes.add(WatchChange('games', {...row(), 'status': '1-0'}));
      expect(feed.sections.single.playing, 0);
      expect(feed.sections.single.games.single.status, '1-0');
      feed.dispose();
      repo.dispose();
    },
  );
  testWidgets('live board follows fresh row even when PGN lags', (
    tester,
  ) async {
    final repo = _Repository();
    await open(tester, repo);
    repo.current = repo.current.copyWith(fen: newFen, lastMove: 'f1c4');
    repo.emit(repo.current);
    await tester.pump();
    await tester.pump();
    expect(shown(tester), newFen);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    repo.dispose();
  });
  testWidgets('running clock accounts for elapsed thinking time', (
    tester,
  ) async {
    final repo = _Repository();
    await open(tester, repo);
    expect(find.text('1:50'), findsWidgets);
    expect(find.text('2:01'), findsWidgets, reason: 'Black is stopped');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    repo.dispose();
  });
  testWidgets('a pushed move reaches the board before any fallback poll', (
    tester,
  ) async {
    final repo = _Repository();
    await open(tester, repo);
    repo.emit(
      repo.current.copyWith(fen: newFen, lastMove: 'f1c4', pgn: oldPgn),
    );
    await tester.pump();
    expect(shown(tester), newFen);
    expect(repo.fetches, 1, reason: 'no REST polling to discover the move');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    expect(repo.requests.where((r) => r.active), isEmpty);
    repo.dispose();
  });
  testWidgets('review stays on the chosen move as live moves arrive', (
    tester,
  ) async {
    final repo = _Repository();
    await open(tester, repo);
    final back = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Previous move',
    );
    // Accessible overlay arrows are real controls, used here by a pointer.
    await tester.tap(back);
    await tester.pump();
    final reviewed = shown(tester);
    expect(reviewed, isNot(oldFen));
    repo.emit(
      repo.current.copyWith(
        fen: newFen,
        lastMove: 'f1c4',
        pgn: '1. e4 e5 2. Nf3 Nc6 3. Bc4 *',
      ),
    );
    await tester.pump();
    expect(shown(tester), reviewed);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    repo.dispose();
  });
  testWidgets('a late resume snapshot cannot roll back a pushed move', (
    tester,
  ) async {
    final repo = _Repository();
    await open(tester, repo);
    repo.pending = Completer<Games?>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(repo.fetches, 2);
    repo.emit(repo.current.copyWith(fen: newFen, lastMove: 'f1c4'));
    await tester.pump();
    repo.pending!.complete(repo.current);
    await tester.pump();
    expect(shown(tester), newFen);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    repo.dispose();
  });
  testWidgets(
    'background releases realtime and resume reconciles immediately',
    (tester) async {
      final repo = _Repository();
      await open(tester, repo);
      expect(repo.requests.where((r) => r.active), hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(repo.requests.where((r) => r.active), isEmpty);
      repo.current = repo.current.copyWith(fen: newFen, lastMove: 'f1c4');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(repo.requests.where((r) => r.active), hasLength(1));
      expect(shown(tester), newFen);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
      repo.dispose();
    },
  );
  testWidgets('results and later corrections keep updating without polling', (
    tester,
  ) async {
    final repo = _Repository();
    await open(tester, repo);
    repo.emit(repo.current.copyWith(status: '1-0'));
    await tester.pump();
    expect(repo.requests.where((r) => r.active), hasLength(1));
    repo.emit(repo.current.copyWith(status: '1/2-1/2'));
    await tester.pump();
    final fetches = repo.fetches;
    await tester.pump(const Duration(seconds: 30));
    expect(repo.fetches, fetches);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    repo.dispose();
  });
  testWidgets(
    'clock ticks without rebuilding the board and pauses in background',
    (tester) async {
      var now = DateTime.utc(2026, 11, 13, 18);
      final game = Games.fromJson({
        ...row(),
        'last_move_time': now.toIso8601String(),
      });
      await tester.pumpWidget(
        CupertinoApp(
          home: WatchLiveClock(
            game: game,
            white: true,
            now: () => now,
            builder: (seconds) => Text('$seconds'),
          ),
        ),
      );
      expect(find.text('120'), findsOneWidget);
      now = now.add(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('117'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      now = now.add(const Duration(seconds: 7));
      await tester.pump(const Duration(seconds: 7));
      expect(find.text('117'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('110'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    },
  );
  test(
    'clock anchors clamp future times and zero, and finished clocks stay still',
    () {
      final now = DateTime.utc(2026, 11, 13, 18);
      final game = Games.fromJson({
        ...row(),
        'last_move_time': now.toIso8601String(),
      });
      expect(
        watchRemainingSeconds(
          game,
          white: true,
          now: now.add(const Duration(seconds: 500)),
        ),
        0,
      );
      expect(
        watchRemainingSeconds(
          game,
          white: true,
          now: now.subtract(const Duration(seconds: 5)),
        ),
        120,
      );
      expect(
        watchRemainingSeconds(
          game.copyWith(status: '1-0'),
          white: true,
          now: now.add(const Duration(seconds: 500)),
        ),
        120,
      );
      final noAnchor = Games.fromJson({...row(), 'last_move_time': null});
      expect(watchRemainingSeconds(noAnchor, white: true, now: now), 120);
    },
  );
  test(
    'visible feed applies pushed rows and ignores a stale fallback snapshot',
    () async {
      final repo = _Repository();
      final feed = WatchEventFeed(
        repo,
        const WatchEvent(id: 'e1', name: 'Open'),
      );
      feed.details['g1'] = repo.current;
      feed.watchLive(['g1']);
      final updated = repo.current.copyWith(fen: newFen, lastMove: 'f1c4');
      repo.emit(updated);
      expect(feed.details['g1']!.fen, newFen);
      feed.watchLive([]);
      expect(repo.requests.where((r) => r.active), isEmpty);
      repo.emit(repo.current);
      expect(feed.details['g1']!.fen, newFen);
      feed.dispose();
      repo.dispose();
    },
  );
  test(
    'repository filters visible IDs, reconciles on rejoin and releases its socket',
    () async {
      final realtime = FakeWatchRealtime();
      var current = row();
      var snapshots = 0;
      final repo = WatchRepository(
        apiKey: 'public-key',
        realtimeFactory: (key) {
          expect(key, 'public-key');
          return realtime;
        },
        client: MockClient((request) async {
          snapshots++;
          return http.Response(jsonEncode([current]), 200);
        }),
      );
      final seen = <Games>[];
      final sub = repo.watchGames(['g1', 'g1']).listen(seen.add);
      expect(realtime.subscription.schema, 'public');
      expect(realtime.subscription.table, 'games');
      expect(realtime.subscription.filter.toString(), 'id=in.(g1)');
      realtime.subscription.join();
      await Future<void>.delayed(Duration.zero);
      expect(seen.single.fen, oldFen);
      current = {
        ...current,
        'fen': newFen,
        'last_move': 'f1c4',
        'pgn': '1. e4 e5 2. Nf3 Nc6 3. Bc4 *',
      };
      realtime.subscription.emit(current);
      await Future<void>.delayed(Duration.zero);
      expect(seen.last.pgn, contains('Bc4'));
      realtime.subscription.join();
      await Future<void>.delayed(Duration.zero);
      expect(snapshots, 2, reason: 'reconnect catches missed moves');
      await sub.cancel();
      expect(realtime.closed, 1);
      repo.dispose();
    },
  );
  test(
    'repository never overwrites a pushed row with a late join snapshot',
    () async {
      final realtime = FakeWatchRealtime();
      final pending = Completer<http.Response>();
      final repo = WatchRepository(
        apiKey: 'key',
        realtimeFactory: (_) => realtime,
        client: MockClient((_) => pending.future),
      );
      final seen = <Games>[];
      final sub = repo.watchGames(['g1']).listen(seen.add);
      realtime.subscription.join();
      realtime.subscription.emit({...row(), 'fen': newFen});
      pending.complete(http.Response(jsonEncode([row()]), 200));
      await Future<void>.delayed(Duration.zero);
      expect(seen, hasLength(1));
      expect(seen.single.fen, newFen);
      await sub.cancel();
      repo.dispose();
    },
  );
}
