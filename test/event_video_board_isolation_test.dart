import 'package:chessever2/screens/chessboard/video/video_session.dart';
import 'package:chessever2/screens/chessboard/video/video_widgets.dart';
import 'package:chessever2/screens/chessboard/widgets/rest_aware_opacity.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'event_video_test.dart' show FakeVideoRepository, fixtureVideos;
import 'event_video_widgets_test.dart' show FakePlayer;

class _CountingPlayer extends FakePlayer {
  int viewBuilds = 0;

  @override
  Widget buildView() {
    viewBuilds++;
    return super.buildView();
  }
}

/// The board screen keeps three game pages alive, each with the board,
/// notation and explorer. Video session churn must never rebuild them: that
/// is what made 35.0.0 lag while browsing moves with the stream turned off.
void main() {
  late EventVideoSession session;
  late int pageBuilds;
  late EventVideoLayout? layout;

  Future<void> pumpBoard(WidgetTester tester) async {
    session = EventVideoSession(
      repository: FakeVideoRepository(fixtureVideos()),
    );
    pageBuilds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: EventVideoHost(
          gameId: 'g1',
          tourId: 'tour',
          roundId: 'round',
          session: session,
          player: FakePlayer(),
          child: Builder(
            builder: (context) {
              pageBuilds++;
              layout = EventVideoLayoutScope.maybeOf(context);
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> churn(WidgetTester tester) async {
    await session.refresh();
    await tester.pump();
    session.setForeground(false);
    await tester.pump();
    session.setForeground(true);
    await tester.pump();
    session.revealFlags();
    await tester.pump();
    // Flags stay visible while the stream is available.
    await tester.pump(const Duration(seconds: 4));
  }

  testWidgets('hidden video: session churn never rebuilds a game page', (
    tester,
  ) async {
    await pumpBoard(tester);
    expect(layout!.showVideo, isTrue);
    session.toggle();
    await tester.pump();
    expect(layout!.hasVideo, isTrue);
    expect(layout!.showVideo, isFalse);
    final builds = pageBuilds;

    await churn(tester);
    expect(pageBuilds, builds);

    session.toggle();
    await tester.pump();
    expect(pageBuilds, builds + 1);
    expect(layout!.watches('tour'), isTrue);
  });

  testWidgets('visible video: flags and polls rebuild only the video widgets', (
    tester,
  ) async {
    await pumpBoard(tester);
    final builds = pageBuilds;
    await churn(tester);
    expect(pageBuilds, builds);
  });

  testWidgets('board updates leave the active player widget alone', (
    tester,
  ) async {
    final player = _CountingPlayer();
    final move = ValueNotifier(0);
    addTearDown(move.dispose);
    session = EventVideoSession(
      repository: FakeVideoRepository(fixtureVideos()),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EventVideoHost(
          gameId: 'g1',
          tourId: 'tour',
          roundId: 'round',
          session: session,
          player: player,
          child: Material(
            child: ValueListenableBuilder<int>(
              valueListenable: move,
              builder: (_, ply, _) => EventVideoGameLayout(
                board: Text('Move $ply'),
                engine: Text('Depth $ply'),
                analysis: const SizedBox(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Player'), findsOneWidget);
    final initial = player.viewBuilds;
    for (var ply = 1; ply <= 30; ply++) {
      move.value = ply;
      await tester.pump();
    }
    expect(find.text('Move 30'), findsOneWidget);
    expect(player.viewBuilds - initial, 0);
  });

  testWidgets('an event without streams never changes the snapshot', (
    tester,
  ) async {
    await pumpBoard(tester);
    session.openGame(gameId: 'g2', tourId: 'no-stream', roundId: 'r');
    (session.repository! as FakeVideoRepository).streams = const [];
    await tester.pump();
    await session.refresh();
    await tester.pump();
    expect(layout!.hasVideo, isFalse);
    final builds = pageBuilds;

    session.openGame(gameId: 'g3', tourId: 'no-stream', roundId: 'r');
    await churn(tester);
    expect(pageBuilds, builds);
  });

  testWidgets('scrolling past a stream culls its layer and keeps the player', (
    tester,
  ) async {
    final player = _CountingPlayer();
    session = EventVideoSession(
      repository: FakeVideoRepository(fixtureVideos()),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EventVideoHost(
          gameId: 'g1',
          tourId: 'tour',
          roundId: 'round',
          session: session,
          player: player,
          child: const Material(
            child: EventVideoGameLayout(
              board: SizedBox(height: 200),
              engine: SizedBox(height: 900),
              analysis: SizedBox(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final view = tester.element(find.byKey(player.viewKey));
    final position = Scrollable.of(view).position;
    final boundary = view
        .findAncestorRenderObjectOfType<RenderRepaintBoundary>()!;
    final layer = boundary.debugLayer!;
    expect(tester.layers, contains(layer));
    final loads = player.loads;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(tester.layers.contains(layer), isFalse);
    expect(view.mounted, isTrue);
    position.jumpTo(0);
    await tester.pump();
    expect(tester.layers, contains(layer));
    expect(tester.element(find.byKey(player.viewKey)), same(view));
    expect(player.loads, loads);
  });

  testWidgets('resting fade paints straight through without a layer', (
    tester,
  ) async {
    Future<RenderRestAwareOpacity> pumpAt(double opacity) async {
      await tester.pumpWidget(
        RestAwareOpacity(opacity: opacity, child: const SizedBox.expand()),
      );
      return tester.renderObject(find.byType(RestAwareOpacity));
    }

    var render = await pumpAt(1);
    expect(render.isRepaintBoundary, isFalse);
    expect(render.needsCompositing, isFalse);
    expect(render.debugLayer, isNull);

    render = await pumpAt(.5);
    expect(render.needsCompositing, isTrue);
    expect(render.debugLayer, isA<OpacityLayer>());
    expect((render.debugLayer! as OpacityLayer).alpha, 128);

    render = await pumpAt(1);
    expect(render.needsCompositing, isFalse);
    expect(render.debugLayer, isNull);
  });
}
