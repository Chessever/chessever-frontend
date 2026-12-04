import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report_store.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/utils/board_feature_teaching_tracker.dart';
import 'package:chessever2/screens/chessboard/video/video_widgets.dart';
import 'package:chessever2/screens/learn/stage/learn_hand.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' show Chess;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/chessboard_surfaces_harness.dart';
import 'support/learn_stage_harness.dart' show loadLearnAppFonts;

const captureKey = ValueKey('board-explorer-swipe-cue-capture');
const captureFolder = String.fromEnvironment('EXPLORER_CUE_CAPTURE');
const hint = 'Swipe left for Opening Explorer';

class _Store implements BoardFeatureTeachingStore {
  Map<String, Object?> value = {};
  @override
  Future<Map<String, Object?>?> read() async => value;
  @override
  Future<void> write(Map<String, Object?> data) async => value = data;
}

Future<void> capture(WidgetTester tester, String phase) async {
  if (captureFolder.isEmpty) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(captureKey),
    );
    final image = await boundary.toImage(pixelRatio: 2.625);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$captureFolder/$phase.png').writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      'swipable_walkthrough_dont_show': true,
      'board_pinch_coachmark_dont_show': true,
      'like_walkthrough_dont_show': true,
    });
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-anon-key',
    );
    GameAnalysisReportStore.debugSetInstance(GameAnalysisReportStore.memory());
    await loadLearnAppFonts();
    if (captureFolder.isNotEmpty) {
      await ChessgroundImages.instance.loadAll(
        const BoardSettingsNew().pieceAssets,
        devicePixelRatio: 2.625,
      );
    }
  });
  tearDownAll(GameAnalysisReportStore.debugResetInstance);

  testWidgets(
    'the in-game cue peeks without selecting Explorer, then its hint opens that same position',
    (tester) async {
      final store = _Store();
      final tracker = BoardFeatureTeachingTracker(store);
      final board = await pumpSurfacesBoard(
        tester,
        size: const Size(1080 / 2.625, 2400 / 2.625),
        dpr: 2.625,
        safeArea: const EdgeInsets.only(top: 24, bottom: 24),
        wrap: (app) => RepaintBoundary(key: captureKey, child: app),
        teachingTracker: tracker,
        explorerSampleMoves: true,
      );
      final params = ChessBoardProviderParams(
        game: board.games.first,
        index: 0,
      );
      final provider = chessBoardScreenProviderNew(params);
      await board.container.read(provider.notifier).goToMove(17);
      await tester.pump();
      expect(
        board.container
            .read(provider)
            .requireValue
            .analysisState
            .position
            .fullmoves,
        10,
      );
      await tester.pump(const Duration(seconds: 6));
      final pager = find.byKey(const ValueKey('board-analysis-swipe-pages'));
      expect(tester.widget<PageView>(pager).controller!.page, 0);
      expect(find.text(hint), findsNothing);
      await board.container.read(provider.notifier).goToMove(15);
      await tester.pump();
      final opening = board.container
          .read(provider)
          .requireValue
          .analysisState
          .position;
      expect(opening.fullmoves, 9);
      if (captureFolder.isNotEmpty) {
        await tester.runAsync(() async {
          for (final element in find.byType(Image).evaluate().toList()) {
            await precacheImage((element.widget as Image).image, element);
          }
        });
        await tester.pump();
      }
      final explorerContent = find.byKey(
        const ValueKey('board-explorer-page-content'),
      );
      final rect = tester.getRect(find.byType(Chessboard).first);
      expect(find.text(hint), findsNothing);
      // Bounded frames preserve the actual fractional page, and don't jump
      // past the hint's open interval as pumpAndSettle can.
      var peeked = false;
      var sawFinger = false;
      final controller = tester.widget<PageView>(pager).controller!;
      for (var i = 0; i < 100 && find.text(hint).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 80));
        final inner = find.byKey(const ValueKey('board-analysis-swipe-pages'));
        if (inner.evaluate().isEmpty) continue;
        final page = tester.widget<PageView>(inner).controller!.page!;
        if (page > 0) {
          expect(
            board.container.read(boardExplorerPanelVisibleProvider),
            isFalse,
          );
          expect(
            tester.widget<IgnorePointer>(explorerContent).ignoring,
            isTrue,
          );
          final draw = find.byKey(const ValueKey('board-explorer-cue-finger'));
          if (draw.evaluate().isNotEmpty) {
            final painter =
                tester.widget<CustomPaint>(draw).painter! as LearnHandPainter;
            final touch = painter.hand.value.touches.single;
            final from = touch.from!;
            expect(
              from.dx - touch.at.dx,
              closeTo(controller.position.viewportDimension * page, .1),
            );
            sawFinger = true;
          }
        }
        if (page > .60 && !peeked) {
          expect(page, lessThan(.65));
          expect(
            tester.widget<IgnorePointer>(explorerContent).ignoring,
            isTrue,
          );
          expect(
            board.container.read(boardExplorerPanelVisibleProvider),
            isFalse,
          );
          expect(tester.getRect(find.byType(Chessboard).first), rect);
          expect(
            board.container
                .read(provider)
                .requireValue
                .analysisState
                .position
                .fen,
            opening.fen,
          );
          expect(find.text(hint), findsNothing);
          peeked = true;
          await capture(tester, 'explorer-peek');
        }
      }
      expect(find.text(hint), findsOneWidget);
      expect(
        peeked,
        isTrue,
        reason: 'preview should reveal over half of Explorer',
      );
      expect(sawFinger, isTrue, reason: 'a fingertip draws the drag');
      expect(
        find.byKey(const ValueKey('board-explorer-cue-finger')),
        findsNothing,
      );
      expect(find.text('Swipe the notation'), findsNothing);
      expect(find.text('Got it'), findsOneWidget);
      expect(find.text('Don’t show again'), findsOneWidget);
      expect(board.container.read(boardExplorerPanelVisibleProvider), isFalse);
      expect(tester.getRect(find.byType(Chessboard).first), rect);
      await capture(tester, 'explorer-reminder');
      await tester.tap(find.text(hint));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(board.container.read(boardExplorerPanelVisibleProvider), isTrue);
      expect(tester.widget<IgnorePointer>(explorerContent).ignoring, isFalse);
      expect(
        board.container.read(provider).requireValue.analysisState.position.fen,
        opening.fen,
      );
      expect(find.text(hint), findsNothing);
      expect(
        ((store.value['features'] as Map)['notationSwipe'] as Map)['learned'],
        isTrue,
      );
      await board.dispose();
      expect(tester.takeException(), isNull);
    },
  );

  group('notation tray gates and actions', () {
    final pager = find.byKey(const ValueKey('board-analysis-swipe-pages'));
    double page(WidgetTester tester) =>
        tester.widget<PageView>(pager).controller!.page!;
    const gameId = 'test-board';
    late _Store store;
    late ProviderContainer container;
    late DateTime now;
    late ValueNotifier<bool> showVideo;

    setUp(() {
      now = DateTime.utc(2026, 12, 1);
      store = _Store();
      container = ProviderContainer(
        overrides: [
          boardFeatureTeachingTrackerProvider.overrideWithValue(
            BoardFeatureTeachingTracker(store, now: () => now),
          ),
        ],
      );
      showVideo = ValueNotifier(false);
    });

    tearDown(() {
      showVideo.dispose();
      container.dispose();
    });

    Future<void> mount(WidgetTester tester, {bool reduceMotion = false}) async {
      tester.view.physicalSize = const Size(390, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  height: 155,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: showVideo,
                    builder: (context, visible, _) => EventVideoLayoutScope(
                      layout: EventVideoLayout(
                        hasVideo: true,
                        visible: visible,
                        gameId: gameId,
                        tourId: 'opening-tour',
                      ),
                      child: boardAnalysisSwipePanelsForTesting(
                        gameId: gameId,
                        explorerCuePosition: Chess.initial,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Map? getCueRecord() =>
        (store.value['features'] as Map?)?['notationSwipe'] as Map?;

    Future<void> waitUntilPeeking(WidgetTester tester) async {
      for (var i = 0; i < 65; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        if (page(tester) > .14) return;
      }
      fail('the eligible notation never started its demonstrator');
    }

    Future<void> idle(WidgetTester tester) async {
      for (var i = 0; i < 56; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets(
      'visible video blocks and cancels the cue without recording an exposure',
      (tester) async {
        showVideo.value = true;
        await mount(tester);
        await idle(tester);
        expect(page(tester), 0);
        expect(find.text(hint), findsNothing);
        showVideo.value = false;
        await tester.pump();
        await waitUntilPeeking(tester);
        showVideo.value = true;
        await tester.pump();
        await idle(tester);
        expect(page(tester), 0);
        expect(find.text(hint), findsNothing);
        expect(getCueRecord()?['lastShown'], isNull);
        showVideo.value = false;
        await tester.pump();
        await idle(tester);
        expect(find.text(hint), findsOneWidget);
        expect(getCueRecord()?['lastShown'], isNotNull);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a touch cancels the peek and can immediately become the real gesture',
      (tester) async {
        await mount(tester);
        await waitUntilPeeking(tester);
        final touch = await tester.startGesture(tester.getCenter(pager));
        await tester.pump(const Duration(milliseconds: 30));
        expect(page(tester), 0);
        expect(getCueRecord()?['lastShown'], isNull);
        await touch.moveBy(const Offset(-312, 0));
        await touch.up();
        await tester.pumpAndSettle();
        expect(container.read(boardExplorerPanelVisibleProvider), isTrue);
        expect(getCueRecord()?['learned'], isTrue);
        expect(find.text(hint), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Reduce Motion skips the peek; Got it snoozes and opt-out survives reopening',
      (tester) async {
        await mount(tester, reduceMotion: true);
        for (var i = 0; i < 50; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          expect(page(tester), 0);
          expect(
            find.byKey(const ValueKey('board-explorer-cue-finger')),
            findsNothing,
          );
        }
        expect(find.text(hint), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pump();
        expect(find.text(hint), findsNothing);
        expect(container.read(boardExplorerPanelVisibleProvider), isFalse);
        expect(getCueRecord()?['learned'], isNot(true));
        expect(getCueRecord()?['disabled'], isNot(true));
        await tester.pumpWidget(const SizedBox.shrink());
        now = now.add(const Duration(days: 14));
        await mount(tester, reduceMotion: true);
        await idle(tester);
        expect(find.text(hint), findsOneWidget);
        await tester.tap(find.text('Don’t show again'));
        await tester.pump();
        expect(find.text(hint), findsNothing);
        expect(container.read(boardExplorerPanelVisibleProvider), isFalse);
        expect(getCueRecord()?['disabled'], isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        now = now.add(const Duration(days: 14));
        await mount(tester, reduceMotion: true);
        await idle(tester);
        expect(find.text(hint), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  });
}
