import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chessever2/screens/chessboard/video/game_analysis_sources.dart';
import 'package:chessever2/screens/chessboard/video/video_session.dart';
import 'package:chessever2/screens/chessboard/video/video_stream.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/analysis_video_order.dart';
import 'event_video_test.dart' show FakeVideoRepository, fixtureVideos;
import 'event_video_widgets_test.dart' show FakePlayer, harness;

List<EventVideoStream> analyses(String game, {int? audience}) =>
    EventVideoStream.readList([
      {
        'id': 'analysis-$game',
        'kind': 'analysis',
        'label': 'Coach One',
        'authorName': 'Coach One',
        'provider': 'youtube',
        'url': 'https://youtu.be/abcdefghijk',
        if (audience != null)
          'audience': {
            'channelId': 'UC5kS0l76kC0xOzMPtOmSFGw',
            'count': audience,
            'checkedOn': '2026-11-16',
          },
      },
    ]);

GamesTourModel game({
  GameStatus status = GameStatus.whiteWins,
  DateTime? lastMoveTime,
  DateTime? gameDay,
  GameSource source = GameSource.supabase,
}) {
  final player = PlayerCard(
    name: 'Carlsen, Magnus',
    federation: 'NOR',
    title: 'GM',
    rating: 2830,
    countryCode: 'NOR',
    team: null,
  );
  return GamesTourModel(
    gameId: 'g1',
    whitePlayer: player,
    blackPlayer: player,
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: 'round',
    tourId: 'tour',
    lastMoveTime: lastMoveTime,
    gameDay: gameDay,
    source: source,
  );
}

Future<EventVideoSession> watched({DateTime? stackFrom}) async {
  final session = EventVideoSession(
    repository: FakeVideoRepository(fixtureVideos()),
  );
  session.openGame(gameId: 'g1', tourId: 'tour', roundId: 'round');
  await Future<void>.delayed(Duration.zero);
  session.setCompleted(true);
  session.setAnalysisStreams(analyses('g1'));
  session.setBroadcastStackFrom(stackFrom);
  return session;
}

void main() {
  group('broadcastStackTime', () {
    final moved = DateTime.utc(2026, 12, 1, 14, 30);
    final day = DateTime.utc(2026, 12, 1);

    test('an hour after the last move of a finished broadcast game', () {
      expect(
        broadcastStackTime(game(lastMoveTime: moved, gameDay: day)),
        moved.add(const Duration(hours: 1)),
      );
    });

    test('never while the game is in play, nor for games without streams', () {
      expect(
        broadcastStackTime(
          game(status: GameStatus.ongoing, lastMoveTime: moved),
        ),
        isNull,
      );
      expect(
        broadcastStackTime(
          game(lastMoveTime: moved, source: GameSource.gamebase),
        ),
        isNull,
      );
    });

    test('a move time that is only the scheduled day waits for the next', () {
      // The model fills lastMoveTime with gameDay when the feed has none.
      expect(
        broadcastStackTime(game(lastMoveTime: day, gameDay: day)),
        DateTime(2026, 12, 2),
      );
      expect(broadcastStackTime(game()), isNull);
    });
  });

  group('session', () {
    test('folds a finished game\'s broadcasts once analysis exists', () async {
      final session = await watched(stackFrom: DateTime(2000));
      addTearDown(session.dispose);
      expect(session.broadcastStreams.length, greaterThanOrEqualTo(2));
      expect(session.stacksBroadcasts, isTrue);
      expect(session.broadcastsExpanded, isFalse);
      session.setBroadcastsExpanded(true);
      expect(session.broadcastsExpanded, isTrue);
      // Another game starts folded again.
      session.openGame(gameId: 'g2', tourId: 'tour', roundId: 'round');
      expect(session.broadcastsExpanded, isFalse);
    });

    test('no analysis, no fold: the row stays as rich as it was', () async {
      final session = await watched(stackFrom: DateTime(2000));
      addTearDown(session.dispose);
      session.setAnalysisStreams(const []);
      expect(session.stacksBroadcasts, isFalse);
    });

    test('a live game never folds', () async {
      final session = await watched(stackFrom: DateTime(2000));
      addTearDown(session.dispose);
      session.setCompleted(false);
      expect(session.stacksBroadcasts, isFalse);
    });

    test('the hour passing while the board is open folds the row', () {
      fakeAsync((async) {
        final session = EventVideoSession(
          repository: FakeVideoRepository(fixtureVideos()),
        );
        session.openGame(gameId: 'g1', tourId: 'tour', roundId: 'round');
        async.flushMicrotasks();
        session.setCompleted(true);
        session.setAnalysisStreams(analyses('g1'));
        var notified = 0;
        session.addListener(() => notified++);
        session.setBroadcastStackFrom(
          DateTime.now().add(const Duration(minutes: 20)),
        );
        expect(session.stacksBroadcasts, isFalse);
        async.elapse(const Duration(minutes: 19));
        expect(session.stacksBroadcasts, isFalse);
        async.elapse(const Duration(minutes: 2));
        expect(session.stacksBroadcasts, isTrue);
        expect(notified, greaterThan(0));
        session.dispose();
      });
    });
  });

  group('row', () {
    testWidgets('one +N circle holds the broadcasts and opens them', (
      tester,
    ) async {
      final session = EventVideoSession(
        repository: FakeVideoRepository(fixtureVideos()),
      );
      final player = FakePlayer();
      Future<void> pump() => tester.pumpWidget(
        harness(
          session,
          player,
          completed: true,
          analysisStreams: analyses('g1'),
          broadcastStackFrom: DateTime(2000),
        ),
      );
      await pump();
      await tester.pump();
      await pump();
      await tester.pump();

      final broadcasts = session.broadcastStreams;
      expect(broadcasts.length, greaterThanOrEqualTo(2));
      expect(find.byKey(const ValueKey('video_stream_analysis-g1')), findsOne);
      expect(find.text('+${broadcasts.length}'), findsOne);
      for (final stream in broadcasts) {
        expect(find.byKey(ValueKey('video_stream_${stream.id}')), findsNothing);
      }

      final stack = find.byKey(const ValueKey('video_broadcast_stack'));
      await tester.tap(stack);
      await tester.pump();
      for (final stream in broadcasts) {
        await tester.dragUntilVisible(
          find.byKey(ValueKey('video_stream_${stream.id}')),
          find.byKey(const ValueKey('event_video_flags')),
          const Offset(-120, 0),
        );
      }
      expect(find.text('\u2212${broadcasts.length}'), findsOne);
      // Opening the stack never hides the video or counts as a dismissal.
      expect(session.visible, isTrue);
      expect(session.chipDismissals, 0);

      await tester.dragUntilVisible(
        stack,
        find.byKey(const ValueKey('event_video_flags')),
        const Offset(120, 0),
      );
      await tester.tap(stack);
      await tester.pump();
      expect(find.text('+${broadcasts.length}'), findsOne);
      expect(
        find.byKey(ValueKey('video_stream_${broadcasts.first.id}')),
        findsNothing,
      );
    });

    testWidgets('the +N count sits in the middle of its circle', (
      tester,
    ) async {
      final session = EventVideoSession(
        repository: FakeVideoRepository(fixtureVideos()),
      );
      Future<void> pump() => tester.pumpWidget(
        harness(
          session,
          FakePlayer(),
          completed: true,
          analysisStreams: analyses('g1'),
          broadcastStackFrom: DateTime(2000),
        ),
      );
      await pump();
      await tester.pump();
      await pump();
      await tester.pump();
      final circle = tester.getRect(
        find.byKey(const ValueKey('video_broadcast_stack_circle')),
      );
      final count = tester.getRect(
        find.text('+${session.broadcastStreams.length}'),
      );
      expect((count.center.dx - circle.center.dx).abs(), lessThan(0.5));
      expect((count.center.dy - circle.center.dy).abs(), lessThan(0.5));
    });
  });

  test('bigger channels rank first after followed authors and language', () {
    AnalysisVideoRank rank(
      String id, {
      int? audience,
      String language = 'en',
      String date = '2026-01-01',
    }) => (
      followed: false,
      language: language,
      audience: audience,
      publishedAt: date,
      label: 'Author',
      id: id,
    );
    final sources = [
      rank('unknown', date: '2026-11-30'),
      rank('small', audience: 1200, date: '2026-11-29'),
      rank('big', audience: 2980000),
      rank('turkish', audience: 1000, language: 'tr'),
    ];
    sources.sort((a, b) => compareAnalysisVideoRanks(a, b, 'tr'));
    expect(sources.map((s) => s.id), ['turkish', 'big', 'small', 'unknown']);
    expect(analyses('g1', audience: 5000).single.analysisRank.audience, 5000);
  });
}
