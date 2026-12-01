import 'dart:io';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/widgets/share_game_card_overlay.dart';
import 'package:chessever2/screens/home/widget/home_nav_dock.dart';
import 'package:chessever2/screens/learn/learn_lessons.dart';
import 'package:chessever2/screens/learn/scenes/everywhere/everywhere_kit.dart';
import 'package:chessever2/screens/learn/scenes/everywhere/retap_scene.dart';
import 'package:chessever2/screens/learn/scenes/everywhere/screenshot_scene.dart';
import 'package:chessever2/screens/learn/scenes/everywhere/start_screen_scene.dart';
import 'package:chessever2/screens/learn/scenes/everywhere_scenes.dart';
import 'package:chessever2/screens/learn/scenes/learn_scenes.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessground/chessground.dart' show ChessgroundImages;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/feed_shell_harness.dart' show loadFeedFonts;
import '../../support/learn_stage_harness.dart';

/// The app has the reader's board look loaded; a test has the default.
class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

/// What the app's root scope has loaded by the time Learn opens: the
/// reader's board look, which the demos show. Engine settings are not here:
/// each scene fixes them itself, so a demo never loads them from the server.
final List<Override> _app = [
  boardSettingsProviderNew.overrideWith(_BoardSettings.new),
];

/// The stage's box on screen.
Rect _stage(WidgetTester tester) => tester.getRect(find.byType(LearnStage));

/// Pumps the stage held at loop phase [t] and lets real springs settle.
Future<void> _at(
  WidgetTester tester,
  String id,
  LearnLiveScene scene,
  double t,
) async {
  LearnClock.debugPhase = t;
  await tester.pumpWidget(learnStageHost(id, scene, overrides: _app));
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// For a snapshot: the app's text faces (the system face as Inter, which
/// the test font would draw as boxes), the board's pieces and textures,
/// decoded for real once at both ends of the loop.
Future<void> _prepare(
  WidgetTester tester,
  String id,
  LearnLiveScene scene,
) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await loadFeedFonts();
  for (final family in ['Roboto', 'FlutterTest']) {
    final platform = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      platform.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Inter-$weight.otf').readAsBytesSync(),
          ),
        ),
      );
    }
    await platform.load();
  }
  await tester.runAsync(
    () => ChessgroundImages.instance.loadAll(
      const BoardSettingsNew().pieceAssets,
      devicePixelRatio: 2,
    ),
  );
  for (final t in [0.05, scene.stillAt]) {
    LearnClock.debugPhase = t;
    await tester.pumpWidget(
      learnStageHost(id, scene, width: 393, overrides: _app),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      for (final element in find.byType(Image).evaluate()) {
        try {
          await precacheImage(
            (element.widget as Image).image,
            element,
            onError: (e, _) {},
          );
        } catch (_) {}
      }
    });
  }
  LearnClock.debugPhase = null;
}

void main() {
  test('every lesson in the group has a live demo', () {
    for (final lesson in learnLessons) {
      if (!lesson.id.startsWith('everywhere-')) continue;
      expect(learnEverywhereScenes, contains(lesson.id));
      expect(learnSceneFor(lesson.id), isNotNull, reason: lesson.id);
    }
  });

  test('Today shows real games that end as recorded', () {
    final games = learnTodayGames();
    expect(games, hasLength(6));
    for (final game in games) {
      // A PGN that failed to parse would leave the game at the start.
      expect(game.lastMove, isNotNull, reason: game.gameId);
      expect(game.gameStatus.isFinished, isTrue, reason: game.gameId);
    }
    expect(games[3].whitePlayer.name, 'Richard Reti');
    expect(games[5].blackPlayer.name, 'Robert James Fischer');
  });

  group('everywhere-retap', () {
    const id = 'everywhere-retap';
    final scene = LearnRetapScene();

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, scene, overrides: _app);
    });

    testWidgets('a tap on Home takes Today back to its first card', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => LearnClock.debugPhase = null);

      // Far down: the first card is gone above the stage, the dock away.
      await _at(tester, id, scene, 0.04);
      expect(find.byType(HomeNavDock), findsOneWidget);
      final stage = _stage(tester);
      // The list builds only near its viewport: the first card is either
      // not built or above the stage.
      final morphy = find.text('Paul Morphy');
      for (final e in morphy.evaluate()) {
        final box = e.renderObject! as RenderBox;
        expect(box.localToGlobal(Offset.zero).dy, lessThan(stage.top));
      }

      // After the tap: the first card stands at the top under Today's tabs.
      await _at(tester, id, scene, 0.6);
      expect(morphy, findsOneWidget);
      final firstTop = tester.getRect(morphy);
      expect(firstTop.top, greaterThan(stage.top));
      expect(firstTop.bottom, lessThan(stage.top + stage.height / 2));
      expect(find.text('Today'), findsOneWidget);
    });
  });

  group('everywhere-start-screen', () {
    const id = 'everywhere-start-screen';
    final scene = LearnStartScreenScene();

    test('says what the app says for Events', () {
      expect(LearnStartScreenScene.target, 'Events → Current');
      expect(
        LearnStartScreenScene.question,
        'Make Events → Current your start screen?',
      );
      expect(
        LearnStartScreenScene.done,
        'Events → Current is now your start screen',
      );
    });

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, scene, overrides: _app);
    });

    testWidgets('the hold asks, and Apply answers with the snack', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => LearnClock.debugPhase = null);

      await _at(tester, id, scene, 0.05);
      expect(find.byType(SmoothConfirmCard), findsNothing);
      expect(find.byType(AppSnackCapsule), findsNothing);

      await _at(tester, id, scene, 0.42);
      expect(find.text(LearnStartScreenScene.question), findsOneWidget);
      expect(find.text('Apply'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      await _at(tester, id, scene, 0.7);
      expect(find.byType(SmoothConfirmCard), findsNothing);
      expect(find.text(LearnStartScreenScene.done), findsOneWidget);
      // Home stays the tab on: a hold changes the start screen, not the tab.
      expect(find.byType(HomeNavDock), findsOneWidget);
    });
  });

  group('everywhere-screenshot', () {
    const id = 'everywhere-screenshot';
    const scene = LearnScreenshotScene();

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, scene, overrides: _app);
    });

    testWidgets('the screenshot opens the real share card', (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => LearnClock.debugPhase = null);

      await _at(tester, id, scene, 0.05);
      expect(find.byType(ShareGameCardOverlay), findsNothing);

      await _at(tester, id, scene, 0.6);
      expect(find.byType(ShareGameCardOverlay), findsOneWidget);
      for (final label in shareGameQuickActionLabels) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // An imported game has no link to copy.
      expect(find.text('Copy link'), findsNothing);
    });
  });

  testWidgets('snapshot', (tester) async {
    for (final (id, scene) in <(String, LearnLiveScene)>[
      ('everywhere-retap', LearnRetapScene()),
      ('everywhere-start-screen', LearnStartScreenScene()),
      ('everywhere-screenshot', const LearnScreenshotScene()),
    ]) {
      await _prepare(tester, id, scene);
      await writeLearnSnapshot(tester, id, scene, overrides: _app);
    }
  }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
}
