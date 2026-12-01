import 'dart:io';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/widgets/board_save_action_icon.dart';
import 'package:chessever2/screens/chessboard/widgets/heart_burst.dart';
import 'package:chessever2/screens/chessboard/widgets/like_flight.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_like_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_pinch_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_swipe_games_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_surface_scenes.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/gamebase/widgets/move_statistics_panel.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_explorer_scene.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chessground/chessground.dart'
    show Chessboard, ChessgroundImages;
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/feed_shell_harness.dart' show loadFeedFonts;
import '../../support/learn_stage_harness.dart';

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _EngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

/// The app-level settings the board's real widgets read; the app has them.
final List<Override> _appSettings = [
  boardSettingsProviderNew.overrideWith(_BoardSettings.new),
  engineSettingsProviderNew.overrideWith(_EngineSettings.new),
];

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
  await tester.pumpWidget(
    learnStageHost(id, scene, width: 393, overrides: _appSettings),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Whether [finder] is drawn in a frame: [LearnPages] paints only the pages
/// in its window, each on its own layer.
bool _shown(Finder finder) => finder.evaluate().any((e) {
  RenderObject? node = e.renderObject;
  while (node != null) {
    if (node is RenderRepaintBoundary && node.parent is RenderFlow) {
      return node.debugLayer?.attached ?? false;
    }
    node = node.parent;
  }
  return true;
});

/// Fonts and pieces for a snapshot. The app's unstyled text takes the
/// platform's own face, which a test does not have: Inter stands in for it.
Future<void> _snapshotAssets(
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
  // Board textures and figurines decode for real once, at both ends of the
  // loop, so every frame of the snapshot has them.
  for (final t in [0.05, scene.stillAt]) {
    LearnClock.debugPhase = t;
    await tester.pumpWidget(
      learnStageHost(id, scene, width: 393, overrides: _appSettings),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      for (final element in find.byType(Image).evaluate()) {
        try {
          await precacheImage(
            (element.widget as Image).image,
            element,
            onError: (e, _) => debugPrint('precache $e'),
          );
        } catch (e) {
          debugPrint('precache $e');
        }
      }
    });
  }
  LearnClock.debugPhase = null;
}

void main() {
  // The app has measured the screen before Learn asks a scene its height.
  setUpAll(() => ResponsiveHelper.initFromSize(const Size(393, 852)));

  group('board-explorer', () {
    const id = 'board-explorer';
    const scene = LearnBoardExplorerScene();

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, scene, overrides: _appSettings);
    });

    testWidgets('the swipe slides the moves away for the real explorer', (
      tester,
    ) async {
      await _pumpAt(tester, id, scene, 0.05);
      expect(_shown(find.byType(NotationMoveChip)), isTrue);
      expect(_shown(find.byType(ExplorerMoveRow)), isFalse);

      await _pumpAt(tester, id, scene, scene.stillAt);
      expect(_shown(find.byType(ExplorerMoveRow)), isTrue);
      expect(_shown(find.byType(NotationMoveChip)), isFalse);
      expect(find.byType(ExplorerMovesSummaryRow), findsOneWidget);
      expect(find.text('Nov 1858'), findsNWidgets(2));
      expect(find.text('Jun 1851'), findsOneWidget);
    });

    testWidgets('snapshot', (tester) async {
      await _snapshotAssets(tester, id, scene);
      await writeLearnSnapshot(tester, id, scene, overrides: _appSettings);
    }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
  });

  group('board-swipe-games', () {
    const id = 'board-swipe-games';
    const scene = LearnBoardSwipeGamesScene();

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, scene, overrides: _appSettings);
    });

    testWidgets('the swipe brings in the next game, chip and all', (
      tester,
    ) async {
      await _pumpAt(tester, id, scene, 0.05);
      expect(_shown(find.text('Morphy vs Isouard')), isTrue);
      expect(_shown(find.text('Anderssen vs Kieseritzky')), isFalse);

      await _pumpAt(tester, id, scene, scene.stillAt);
      expect(_shown(find.text('Anderssen vs Kieseritzky')), isTrue);
      expect(_shown(find.text('Morphy vs Isouard')), isFalse);
    });

    testWidgets('snapshot', (tester) async {
      await _snapshotAssets(tester, id, scene);
      await writeLearnSnapshot(tester, id, scene, overrides: _appSettings);
    }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
  });

  group('board-like', () {
    const id = 'board-like';
    final scene = LearnBoardLikeScene();

    BoardSaveActionIcon slot(WidgetTester tester) =>
        tester.widget<BoardSaveActionIcon>(find.byType(BoardSaveActionIcon));

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, scene, overrides: _appSettings);
    });

    testWidgets('a double tap bursts the heart, which lands on the save slot', (
      tester,
    ) async {
      await _pumpAt(tester, id, scene, 0.05);
      expect(find.byType(HeartBurst), findsNothing);
      expect(slot(tester).liked, isFalse);

      // The second tap lands: the board's heart bursts under it.
      LearnClock.debugPhase = LearnBoardLikeScene.spawnAt + 0.01;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(HeartBurst), findsOneWidget);
      expect(slot(tester).phase, LikeFlightPhase.bursting);

      // Then flies to the save slot and docks on the badge.
      for (var i = 0; i < 36; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(FlyingHeart), findsOneWidget);
      expect(slot(tester).phase, LikeFlightPhase.flying);
      // The flight's spring settles in about 0.8 s.
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(FlyingHeart), findsNothing);
      expect(slot(tester).liked, isTrue);
      expect(slot(tester).phase, LikeFlightPhase.landed);

      // The loop ends at rest.
      LearnClock.debugPhase = LearnBoardLikeScene.resetAt + 0.02;
      await tester.pump(const Duration(milliseconds: 16));
      expect(slot(tester).liked, isFalse);
    });

    testWidgets('the still frame shows the liked game', (tester) async {
      await _pumpAt(tester, id, scene, scene.stillAt);
      expect(slot(tester).liked, isTrue);
    });

    testWidgets('snapshot', (tester) async {
      await _snapshotAssets(tester, id, scene);
      await writeLearnSnapshot(
        tester,
        id,
        scene,
        overrides: _appSettings,
        phases: const [0.06, 0.2, 0.3, 0.4, 0.7, 0.9],
      );
    }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
  });

  group('board-pinch', () {
    const id = 'board-pinch';
    final scene = LearnBoardPinchScene();

    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(tester, id, scene, overrides: _appSettings);
    });

    testWidgets('the move on the board stays in the moves, as the board '
        'scrolls it there', (tester) async {
      for (final t in [0.05, scene.stillAt]) {
        await _pumpAt(tester, id, scene, t);
        final current = find.byWidgetPredicate(
          (w) => w is NotationMoveChip && w.isCurrent,
        );
        expect(current, findsOneWidget);
        final stage = tester.getRect(find.byType(LearnStage));
        final chip = tester.getRect(current);
        expect(chip.bottom, lessThanOrEqualTo(stage.bottom), reason: '$t');
        expect(
          chip.top,
          greaterThan(tester.getRect(find.byType(Chessboard)).bottom),
          reason: '$t',
        );
      }
    });

    testWidgets('pinching together lays the board out smaller', (tester) async {
      await _pumpAt(tester, id, scene, 0.05);
      final start = tester.getSize(find.byType(Chessboard)).width;
      await _pumpAt(tester, id, scene, scene.stillAt);
      final pinched = tester.getSize(find.byType(Chessboard)).width;
      expect(pinched, lessThan(start * 0.75));
      expect(pinched, closeTo(LearnBoardPinchScene.smallWidth(393), 1));
    });

    testWidgets('snapshot', (tester) async {
      await _snapshotAssets(tester, id, scene);
      await writeLearnSnapshot(tester, id, scene, overrides: _appSettings);
    }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
  });

  test('every scene fixes the engine settings the player rows read', () {
    for (final make in learnBoardSurfaceScenes.values) {
      expect(make().overrides, isNotEmpty);
    }
  });

  test('every board lesson on the surface has its live demo', () {
    for (final id in [
      'board-explorer',
      'board-swipe-games',
      'board-like',
      'board-pinch',
    ]) {
      expect(learnBoardSurfaceScenes[id]?.call(), isNotNull, reason: id);
    }
  });
}
