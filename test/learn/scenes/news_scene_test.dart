import 'dart:io';

import 'package:chessever2/screens/feed/news/news_reader_screen.dart';
import 'package:chessever2/screens/learn/scenes/news_scene.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/feed_shell_harness.dart' show loadFeedFonts;
import '../../support/learn_stage_harness.dart';

void main() {
  const id = 'games-news';
  const scene = LearnNewsScene();

  testWidgets('the News demo runs its loop at every size', (tester) async {
    await expectLearnSceneRuns(tester, id, scene);
  });

  testWidgets('the swipe moves the real reader to the next story', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => LearnClock.debugPhase = null);
    for (final (t, title) in [
      (0.05, "Morphy's Opera Game, move by move"),
      (0.55, 'The Immortal Game at 175'),
    ]) {
      LearnClock.debugPhase = t;
      await tester.pumpWidget(learnStageHost(id, scene));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(NewsReaderScreen), findsWidgets);
      final shown = find.text(title).evaluate().where((e) {
        final box = e.renderObject! as RenderBox;
        final x = box.localToGlobal(Offset.zero).dx;
        return x >= 0 && x < 393;
      });
      expect(shown, isNotEmpty, reason: 'at $t');
    }
  });

  testWidgets('snapshot', (tester) async {
    await loadFeedFonts();
    await writeLearnSnapshot(tester, id, scene);
  }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
}
