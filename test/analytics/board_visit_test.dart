import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/screens/chessboard/board_telemetry.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/board_session_telemetry.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

GamesTourModel _game(
  String id, {
  GameSource source = GameSource.supabase,
  bool live = true,
}) {
  final player = PlayerCard(
    name: 'Fixture',
    federation: '',
    title: '',
    rating: 0,
    countryCode: '',
    team: null,
  );
  return GamesTourModel(
    gameId: id,
    source: source,
    whitePlayer: player,
    blackPlayer: player,
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: live ? GameStatus.ongoing : GameStatus.draw,
    roundId: 'round-$id',
    tourId: 'tour-$id',
  );
}

void main() {
  final sent = <TelemetryEvent>[];
  setUp(() {
    sent.clear();
    Telemetry.debugReset();
    Telemetry.debugSink = sent.add;
  });
  tearDown(() {
    while (BoardTelemetry.current != null) {
      BoardTelemetry.close(BoardTelemetry.current);
    }
    Telemetry.debugReset();
  });

  test(
    'a board left open across accounts cannot report the first reader to the next',
    () async {
      final analytics = AnalyticsService.instance;
      await analytics.syncUser(
        AppUser(id: 'alpha', createdAt: DateTime.utc(2026)),
      );
      final visit = BoardTelemetry.open(
        game: _game('a'),
        source: ChessboardView.tour,
        gamesCount: 2,
      );
      Telemetry.debugFlush();
      expect(sent.single.name, 'Board Opened');
      await analytics.syncUser(
        AppUser(id: 'beta', createdAt: DateTime.utc(2026)),
      );
      visit.count('nav_tap');
      visit.panelOpened('engine');
      BoardTelemetry.switched(
        visit,
        _game('b'),
        deliberate: true,
        forward: true,
      );
      BoardTelemetry.close(visit);
      Telemetry.debugFlush();
      expect(sent, hasLength(1));
      expect(BoardTelemetry.current, isNull);
      await analytics.clearUser();
    },
  );

  test('foreground time excludes coverage and background in either order', () {
    fakeAsync((time) {
      final session = BoardSessionTelemetry(
        clock: time.getClock(DateTime.utc(2026)).stopwatch(),
        properties: {'source': 'tour', 'is_live': true},
      );
      void pass(int seconds) => time.elapse(Duration(seconds: seconds));
      pass(2);
      session.visibility(uncovered: false);
      session.visibility(foreground: false);
      pass(3);
      session.visibility(foreground: true);
      pass(5);
      session.visibility(uncovered: true);
      pass(1);
      session.count('nav_tap');
      session.count('nav_tap');
      Telemetry.debugFlush();
      expect(sent.single.name, 'Board Interaction Started');
      expect(sent.single.properties['foreground_ms'], 3000);
      expect(sent.single.properties['is_live'], isTrue);
      pass(4);
      session.count('games_switched');
      pass(2);
      session.visibility(foreground: false);
      session.visibility(uncovered: false);
      session.visibility(uncovered: true);
      pass(7);
      session.end();
      session.end();
      session.count('flips');
      Telemetry.debugFlush();
      expect(sent, hasLength(2));
      final summary = sent.last.properties;
      expect(summary['duration_ms'], 24000);
      expect(summary['foreground_ms'], 9000);
      expect(summary['initial_game_foreground_ms'], 7000);
      expect(summary['nav_tap_count'], 2);
      expect(summary['first_interaction'], 'nav_tap');
      expect(summary['interacted'], isTrue);
      expect(
        summary['board_visit_number'],
        sent.first.properties['board_visit_number'],
      );
    });
  });

  test('a passive or background-only visit cannot fabricate a gesture', () {
    final session = BoardSessionTelemetry(foreground: false);
    session.count('nav_tap', 0);
    session.panelOpened('notation');
    session.end();
    Telemetry.debugFlush();
    expect(sent.map((e) => e.name), [
      'Board Panel Opened',
      'Board Session Ended',
    ]);
    expect(sent.last.properties['interacted'], isFalse);
    expect(sent.last.properties['foreground_ms'], 0);
    expect(sent.last.properties.containsKey('first_interaction'), isFalse);
  });

  test('nested boards do not share switch throttle or counters', () {
    BoardSessionTelemetry open(String id) => BoardTelemetry.open(
      game: _game(id),
      source: ChessboardView.tour,
      gamesCount: 3,
    );
    final first = open('a');
    BoardTelemetry.switched(
      first,
      _game('b', live: false),
      deliberate: true,
      forward: true,
    );
    BoardTelemetry.switched(
      first,
      _game('c'),
      deliberate: false,
      forward: true,
    );
    final nested = open('d');
    BoardTelemetry.switched(
      nested,
      _game('e', source: GameSource.twic),
      deliberate: false,
      forward: false,
    );
    BoardTelemetry.close(nested);
    expect(BoardTelemetry.current, same(first));
    BoardTelemetry.count('flips');
    BoardTelemetry.close(first);
    BoardTelemetry.close(first);
    Telemetry.debugFlush();
    final switches = sent
        .where((e) => e.name == 'Board Game Switched')
        .toList();
    expect(switches, hasLength(2));
    expect(switches.first.properties['tour_id'], 'tour-b');
    expect(switches.first.properties['method'], 'list_tap');
    expect(switches.first.properties['is_live'], isFalse);
    expect(switches.last.properties['method'], 'swipe');
    expect(switches.last.properties['direction'], 'prev');
    expect(switches.last.properties.containsKey('tour_id'), isFalse);
    expect(first.visitNumber, isNot(nested.visitNumber));
    expect(
      sent.where((e) => e.name == 'Board Interaction Started'),
      hasLength(2),
    );
    final ends = sent.where((e) => e.name == 'Board Session Ended');
    expect(ends, hasLength(2));
    expect(ends.first.properties.containsKey('flips_count'), isFalse);
    expect(ends.last.properties['flips_count'], 1);
    expect(ends.last.properties['games_switched_count'], 2);
    expect(ends.last.properties['tour_id'], 'tour-a');
    expect(ends.last.properties['event_id'], 'tour-a');
    expect(ends.last.properties['is_live'], isTrue);
    expect(sent.toString(), isNot(contains('Fixture')));
  });
}
