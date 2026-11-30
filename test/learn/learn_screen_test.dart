import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/utils/board_learn_demo.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever2/screens/learn/learn_gesture.dart';
import 'package:chessever2/screens/learn/learn_lessons.dart';
import 'package:chessever2/screens/learn/learn_screen.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../support/board_feature_teaching_store.dart';

Widget _app(
  Widget home, {
  bool light = true,
  double scale = 1,
  bool reducedMotion = false,
}) => ProviderScope(
  child: MaterialApp(
    theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
    builder: (context, child) {
      ResponsiveHelper.init(context);
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: reducedMotion,
        ),
        child: child!,
      );
    },
    home: home,
  ),
);

void main() {
  testWidgets('every lesson demo runs its whole loop without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (lesson, scale) in [
      for (final lesson in learnLessons) ...[(lesson, 1.0), (lesson, 2.0)],
    ]) {
      await tester.pumpWidget(
        _app(
          scale: scale,
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: LearnGestureStage(
                key: ValueKey(lesson.id),
                gesture: lesson.gesture,
                scene: lesson.scene,
              ),
            ),
          ),
        ),
      );
      // Every frame of the 3.4 s loop, a tenth of a second apart.
      for (var i = 0; i < 36; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull, reason: '${lesson.id} ×$scale');
      // The scene's own words are on screen from the first frame.
      expect(find.text(lesson.scene.title), findsWidgets, reason: lesson.id);
    }
  });

  testWidgets('a reduced-motion stage holds one still frame', (tester) async {
    final lesson = learnLessons.first;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: LearnGestureStage(gesture: lesson.gesture, scene: lesson.scene),
        ),
        reducedMotion: true,
      ),
    );
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  for (final light in [true, false]) {
    for (final scale in [1.0, 1.6]) {
      testWidgets(
        'Learn lists every lesson (${light ? 'light' : 'dark'}, ×$scale)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            _app(const LearnScreen(), light: light, scale: scale),
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
          expect(find.text('Learn'), findsOneWidget);
          expect(find.text(learnLessons.first.title), findsOneWidget);
          for (final lesson in learnLessons.skip(1)) {
            await tester.scrollUntilVisible(
              find.text(lesson.title),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            expect(tester.takeException(), isNull, reason: lesson.id);
          }
        },
      );
    }
  }

  testWidgets('Show me sits on the first line of every row title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const LearnScreen()));
    await tester.pump(const Duration(milliseconds: 300));
    final rows = find.byType(LearnLessonRow);
    expect(rows, findsWidgets);
    for (final row in rows.evaluate().take(4)) {
      final lesson = (row.widget as LearnLessonRow).lesson;
      final title = find.descendant(
        of: find.byWidget(row.widget),
        matching: find.text(lesson.title),
      );
      final showMe = find.descendant(
        of: find.byWidget(row.widget),
        matching: find.text('Show me'),
      );
      final titleTop = tester.getTopLeft(title).dy;
      final firstLine = LearnLessonRow.titleLine(row);
      final showMeCentre = tester.getCenter(showMe).dy;
      expect(
        (showMeCentre - (titleTop + firstLine / 2)).abs(),
        lessThan(1.5),
        reason: lesson.id,
      );
    }
  });

  testWidgets('a row opens its lesson, with Show me and its neighbours', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const LearnScreen()));
    await tester.pump(const Duration(milliseconds: 300));
    final lesson = learnLessons[1];
    await tester.tap(find.text(lesson.title));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(LearnLessonScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    final page = find.byType(LearnLessonScreen);
    expect(
      find.descendant(of: page, matching: find.text(lesson.title)),
      findsWidgets,
    );
    expect(
      find.descendant(of: page, matching: find.byType(LearnShowMeButton)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: page, matching: find.text(lesson.area.moreLabel)),
      findsOneWidget,
    );
  });

  testWidgets("Learn's explorer order slides the notation to the explorer", (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        boardFeatureTeachingTrackerProvider.overrideWith(
          (_) => BoardFeatureTeachingTracker(QuietBoardTeachingStore()),
        ),
        gamebaseExplorerProvider.overrideWith(
          (ref) => GamebaseExplorerNotifier(ref),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: boardAnalysisSwipePanelsForTesting(gameId: 'game'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Notation fixture').hitTestable(), findsOneWidget);

    // An order for another game moves nothing.
    container.read(boardLearnExplorerOrderProvider.notifier).state = (
      gameId: 'other',
      serial: 1,
    );
    await tester.pumpAndSettle();
    expect(find.text('Notation fixture').hitTestable(), findsOneWidget);

    container.read(boardLearnExplorerOrderProvider.notifier).state = (
      gameId: 'game',
      serial: 2,
    );
    await tester.pumpAndSettle();
    expect(find.text('Explorer fixture').hitTestable(), findsOneWidget);
    expect(container.read(boardExplorerPanelVisibleProvider), isTrue);
  });
}
