import 'dart:io';
import 'dart:math' as math;

import 'package:chessever2/screens/learn/scenes/space/likes_swipe_scene.dart';
import 'package:chessever2/screens/learn/scenes/space/prep_star_scene.dart';
import 'package:chessever2/screens/learn/scenes/space/space_edit_scene.dart';
import 'package:chessever2/screens/learn/scenes/space_scenes.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/my_likes/widgets/my_likes_game_card.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_watch_star.dart';
import 'package:chessever2/screens/my_space/widgets/space_database.dart';
import 'package:chessever2/screens/my_space/widgets/space_edit_grid.dart';
import 'package:chessever2/widgets/popover_add_fab.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/feed_shell_harness.dart' show loadFeedFonts;
import '../../support/learn_stage_harness.dart';

/// Pumps the lesson stage for [id] held at [t].
Future<void> _pumpAt(
  WidgetTester tester,
  String id,
  LearnLiveScene scene,
  double t,
) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(() => LearnClock.debugPhase = null);
  LearnClock.debugPhase = t;
  await tester.pumpWidget(learnStageHost(id, scene));
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('every space lesson has its scene', () {
    expect(
      learnSpaceScenes.keys,
      containsAll(['space-edit', 'space-swipe-cards', 'space-prep-star']),
    );
  });

  group('space-prep-star', () {
    const id = 'space-prep-star';

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, LearnPrepStarScene());
    });

    testWidgets('the star asks, then fills and the snack answers', (
      tester,
    ) async {
      final scene = LearnPrepStarScene();
      String starLabel() => tester
          .widgetList<Semantics>(
            find.descendant(
              of: find.byType(PrepWatchStar).first,
              matching: find.byType(Semantics),
            ),
          )
          .first
          .properties
          .label!;

      await _pumpAt(tester, id, scene, 0.05);
      expect(find.byType(PrepWatchStar), findsNWidgets(3));
      expect(starLabel(), 'Star Hikaru Nakamura');
      expect(find.byType(SmoothConfirmCard), findsNothing);

      await _pumpAt(tester, id, scene, 0.28);
      expect(find.text('Get notifications for this player?'), findsOneWidget);
      expect(find.text('Notify me'), findsOneWidget);
      expect(find.text('Just star'), findsOneWidget);

      await _pumpAt(tester, id, scene, 0.56);
      expect(find.byType(SmoothConfirmCard), findsNothing);
      expect(starLabel(), 'Unstar Hikaru Nakamura');
      expect(find.byType(AppSnackCapsule), findsOneWidget);
      expect(
        LearnPrepStarScene.snack,
        "We'll tell you when Hikaru Nakamura plays new games.",
      );
      expect(find.text(LearnPrepStarScene.snack), findsOneWidget);

      await _pumpAt(tester, id, scene, 0.9);
      expect(starLabel(), 'Star Hikaru Nakamura');
      expect(find.byType(AppSnackCapsule), findsNothing);
    });

    testWidgets('snapshot', (tester) async {
      await loadFeedFonts();
      await writeLearnSnapshot(
        tester,
        id,
        LearnPrepStarScene(),
        phases: const [0.1, 0.24, 0.35, 0.5, 0.62, 0.82],
      );
    }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
  });

  group('space-swipe-cards', () {
    const id = 'space-swipe-cards';

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, LearnLikesSwipeScene());
    });

    testWidgets('the swipe shows Remove, then the like leaves the list', (
      tester,
    ) async {
      final scene = LearnLikesSwipeScene();
      await _pumpAt(tester, id, scene, 0.05);
      expect(find.byType(MyLikesGameCard), findsNWidgets(3));
      expect(find.text('Today \u2022 3 games'), findsOneWidget);
      expect(find.text('Remove'), findsNothing);

      await _pumpAt(tester, id, scene, 0.36);
      expect(find.text('Remove'), findsOneWidget);

      await _pumpAt(tester, id, scene, 0.7);
      expect(find.byType(MyLikesGameCard), findsNWidgets(2));
      expect(find.text('Today \u2022 2 games'), findsOneWidget);
    });

    testWidgets('snapshot', (tester) async {
      await loadFeedFonts();
      await writeLearnSnapshot(
        tester,
        id,
        LearnLikesSwipeScene(),
        phases: const [0.1, 0.24, 0.36, 0.46, 0.62, 0.86],
      );
    }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
  });

  group('space-edit', () {
    const id = 'space-edit';

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, LearnSpaceEditScene());
    });

    testWidgets('Edit opens, a held card moves, a selected card leaves', (
      tester,
    ) async {
      final scene = LearnSpaceEditScene();
      double top(String title) => tester
          .getTopLeft(
            find.descendant(
              of: find.byType(SpaceSavedRow),
              matching: find.text(title),
            ),
          )
          .dy;
      double likesTop() => tester.getTopLeft(find.text('Likes').first).dy;

      await _pumpAt(tester, id, scene, 0.1);
      expect(find.byType(PopoverAddMenu<String>), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.byType(SpaceEditCheck), findsNothing);
      expect(top('Morphy'), greaterThan(likesTop()));

      await _pumpAt(tester, id, scene, 0.3);
      expect(find.byType(PopoverAddMenu<String>), findsNothing);
      expect(find.byType(SpaceEditCheck), findsWidgets);

      await _pumpAt(tester, id, scene, 0.6);
      expect(top('Morphy'), lessThan(likesTop()));
      expect(find.text('Anderssen'), findsOneWidget);

      await _pumpAt(tester, id, scene, 0.8);
      expect(find.text('Anderssen'), findsNothing);
      expect(find.text('Removed from My Space'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
    });

    testWidgets('the hold lifts the card through the grid itself', (
      tester,
    ) async {
      final scene = LearnSpaceEditScene();
      await _pumpAt(tester, id, scene, 0.05);
      final rest = tester.getTopLeft(find.text('Morphy')).dy;
      // Played through, as the loop does, from before the hold.
      LearnClock.debugPhase = null;
      await tester.pumpWidget(learnStageHost(id, scene));
      await tester.pump();
      final at = <double>[];
      for (var i = 0; i < 34; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        final f = find.text('Morphy');
        if (f.evaluate().isNotEmpty) at.add(tester.getTopLeft(f.first).dy);
      }
      expect(at.reduce(math.min), lessThan(rest - 40));
      expect(tester.takeException(), isNull);
    });

    testWidgets('snapshot', (tester) async {
      await loadFeedFonts();
      await writeLearnSnapshot(
        tester,
        id,
        LearnSpaceEditScene(),
        phases: const [0.1, 0.24, 0.4, 0.5, 0.6, 0.78],
      );
    }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
  });
}
