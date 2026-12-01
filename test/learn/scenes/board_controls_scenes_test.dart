import 'dart:io';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/widgets/board_fallen_king_overlay.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_bottom_navbar.dart';
import 'package:chessever2/screens/chessboard/widgets/engine_pv_layouts.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_action_menu.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/phone_engine_settings_sheet.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/board_controls_kit.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/engine_lines_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/hold_arrows_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/hold_engine_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/hold_move_scene.dart';
import 'package:chessever2/screens/learn/scenes/board_controls_scenes.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../support/feed_shell_harness.dart' show loadFeedFonts;
import '../../support/learn_stage_harness.dart';

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

/// The app has the reader's board settings alive; a test stands in for them.
final List<Override> _app = [
  boardSettingsProviderNew.overrideWith(_BoardSettings.new),
];

Future<void> _at(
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
  await tester.pumpWidget(learnStageHost(id, scene, overrides: _app));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Whether [finder]'s first widget sits inside the 360-wide stage at the
/// centre of the 393-wide view, and inside its height.
bool _onStage(WidgetTester tester, Finder finder) {
  final stage = tester.getRect(find.byType(LearnStage));
  final rect = tester.getRect(finder.first);
  return stage.inflate(0.5).contains(rect.topLeft) &&
      stage.inflate(0.5).contains(rect.bottomRight);
}

/// Whether the bar's arrow [path] is inked (a step or a jump is
/// available), by the button's own ink rule.
bool _arrowInked(WidgetTester tester, String path) {
  final button = tester.widget<ChessSvgBottomNavbarWithLongPress>(
    find.byWidgetPredicate(
      (w) => w is ChessSvgBottomNavbarWithLongPress && w.svgPath == path,
    ),
  );
  return button.onPressed != null || button.onLongPressStart != null;
}

void main() {
  // The app sizes .sp before Learn opens; a test does it here, before a
  // scene's canvas height is asked for.
  setUpAll(() => ResponsiveHelper.initFromSize(const Size(393, 852)));

  test('every lesson of the group has its scene', () {
    for (final id in [
      'board-hold-arrows',
      'board-hold-engine',
      'board-hold-move',
      'board-engine-lines',
    ]) {
      expect(learnBoardControlsScenes[id]?.call(), isNotNull, reason: id);
    }
  });

  test('the engine lines are legal from their position, best first', () {
    final base = Position.setupPosition(
      Rule.chess,
      Setup.parseFen(LearnOperaLines.base.fen),
    );
    expect(base.turn, Side.white);
    expect(base.fullmoves, 16);
    for (final line in LearnOperaLines.lines) {
      var position = base;
      for (final move in line.moves) {
        expect(position.isLegal(move), isTrue);
        position = position.play(move);
      }
    }
    // The best line is Morphy's own finish, a mate in two.
    expect(LearnOperaLines.lines.first.sanMoves, ['Qb8+', 'Nxb8', 'Rd8#']);
    expect(LearnOperaLines.lines.first.mate, 2);
    expect(LearnOperaLines.preview(0, 3).fen, learnOperaGame.mainline.last.fen);
  });

  group('board-hold-arrows', () {
    const id = 'board-hold-arrows';
    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(
        tester,
        id,
        LearnHoldArrowsScene(),
        overrides: _app,
      );
    });

    testWidgets('holding forward jumps to the last move, back to the first', (
      tester,
    ) async {
      final scene = LearnHoldArrowsScene();
      await _at(tester, id, scene, 0.05);
      // At the first position: back is muted, forward inked.
      expect(_arrowInked(tester, SvgAsset.left_arrow), isFalse);
      expect(_arrowInked(tester, SvgAsset.right_arrow), isTrue);
      expect(find.byType(BoardFallenKingOverlay), findsNothing);
      await _at(tester, id, scene, 0.5);
      expect(find.byType(BoardFallenKingOverlay), findsOneWidget);
      final controller = tester
          .widget<Chessboard>(find.byType(Chessboard))
          .controller;
      expect(controller.fen, learnOperaGame.mainline.last.fen);
      expect(_arrowInked(tester, SvgAsset.right_arrow), isFalse);
      expect(_arrowInked(tester, SvgAsset.left_arrow), isTrue);
      await _at(tester, id, scene, 0.8);
      expect(
        tester.widget<Chessboard>(find.byType(Chessboard)).controller.fen,
        learnOperaGame.startingFen,
      );
      expect(find.byType(BoardFallenKingOverlay), findsNothing);
    });
  });

  group('board-hold-engine', () {
    const id = 'board-hold-engine';
    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(
        tester,
        id,
        LearnHoldEngineScene(),
        overrides: _app,
      );
    });

    testWidgets('the hold brings up Engine Experience', (tester) async {
      final scene = LearnHoldEngineScene();
      await _at(tester, id, scene, 0.05);
      expect(find.text('D:20'), findsOneWidget);
      // Evaluation Bar is on in the sheet, so the bar stands by the board.
      expect(find.byType(EvaluationBarWidget), findsOneWidget);
      expect(find.text('#2'), findsOneWidget);
      expect(find.byType(PhoneEngineSettingsSheetBody), findsOneWidget);
      expect(_onStage(tester, find.text('Engine Experience')), isFalse);
      await _at(tester, id, scene, 0.6);
      expect(_onStage(tester, find.text('Engine Experience')), isTrue);
      expect(_onStage(tester, find.text('Show Arrows')), isTrue);
    });
  });

  group('board-hold-move', () {
    const id = 'board-hold-move';
    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(
        tester,
        id,
        LearnHoldMoveScene(),
        overrides: _app,
      );
    });

    testWidgets('holding 14.Rd1 brings up its menu', (tester) async {
      final scene = LearnHoldMoveScene();
      expect(LearnHoldMoveScene.heldText, '14. Rd1');
      await _at(tester, id, scene, 0.05);
      expect(find.byType(NotationMoveChip), findsNWidgets(33));
      expect(_onStage(tester, find.text('Annotate (!? ± ∞ =)')), isFalse);
      await _at(tester, id, scene, 0.6);
      expect(find.byType(NotationActionListPage), findsOneWidget);
      for (final label in ['Comment', 'Annotate (!? ± ∞ =)', 'Delete']) {
        expect(_onStage(tester, find.text(label)), isTrue, reason: label);
      }
      expect(_onStage(tester, find.text('14. Rd1')), isTrue);
    });
  });

  group('board-engine-lines', () {
    const id = 'board-engine-lines';
    testWidgets('runs its loop at every size', (tester) async {
      await expectLearnSceneRuns(
        tester,
        id,
        LearnEngineLinesScene(),
        overrides: _app,
      );
    });

    testWidgets('a hold opens the line; a tap on its mate previews it', (
      tester,
    ) async {
      final scene = LearnEngineLinesScene();
      Chessboard board() => tester.widget<Chessboard>(find.byType(Chessboard));
      await _at(tester, id, scene, 0.05);
      expect(find.byType(EnginePvListView), findsOneWidget);
      expect(find.text('#+2'), findsOneWidget);
      expect(board().controller.fen, LearnOperaLines.base.fen);
      expect(board().shapes, isNotEmpty);
      // The hold: the line's options over the settled lines.
      await _at(tester, id, scene, 0.4);
      expect(_onStage(tester, find.text('Engine line options')), isTrue);
      expect(_onStage(tester, find.text('Insert entire line')), isTrue);
      expect(board().controller.fen, LearnOperaLines.base.fen);
      // The tap on Rd8#: the board shows the mate, without the engine's
      // arrows, and the list gives way to the board's Game Over row.
      await _at(tester, id, scene, 0.8);
      expect(board().controller.fen, learnOperaGame.mainline.last.fen);
      expect(board().controller.game.kingSquareInCheck, Square.e8);
      expect(board().shapes, isEmpty);
      expect(find.byType(EnginePvListView, skipOffstage: true), findsNothing);
      expect(_onStage(tester, find.text('Game Over')), isTrue);
      expect(_onStage(tester, find.text('Engine line options')), isFalse);
      // A preview is not the game's own end: no fallen king.
      expect(find.byType(BoardFallenKingOverlay), findsNothing);
    });
  });

  testWidgets('snapshot', (tester) async {
    await _warmFontsAndPieces(tester);
    for (final (id, scene) in <(String, LearnLiveScene)>[
      ('board-hold-arrows', LearnHoldArrowsScene()),
      ('board-hold-engine', LearnHoldEngineScene()),
      ('board-hold-move', LearnHoldMoveScene()),
      ('board-engine-lines', LearnEngineLinesScene()),
    ]) {
      await _warmImages(tester, id, scene);
      await writeLearnSnapshot(tester, id, scene, overrides: _app);
    }
  }, skip: Platform.environment['LEARN_SNAPSHOT'] == null);
}

/// Real fonts and the piece set, decoded for real, for the pictures.
Future<void> _warmFontsAndPieces(WidgetTester tester) async {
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
}

/// Decodes every image [scene] shows (board texture, figurines) at both
/// ends of its loop, so every frame of the snapshot has them.
Future<void> _warmImages(
  WidgetTester tester,
  String id,
  LearnLiveScene scene,
) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  for (final t in [0.05, scene.stillAt, 0.8]) {
    LearnClock.debugPhase = t;
    await tester.pumpWidget(learnStageHost(id, scene, overrides: _app));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      for (final element in find.byType(Image).evaluate()) {
        try {
          await precacheImage((element.widget as Image).image, element);
        } catch (_) {}
      }
    });
  }
  LearnClock.debugPhase = null;
  tester.view.reset();
}
