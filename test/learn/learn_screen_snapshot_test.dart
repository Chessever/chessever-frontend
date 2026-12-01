import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever2/screens/learn/learn_lessons.dart';
import 'package:chessever2/screens/learn/learn_screen.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../support/learn_stage_harness.dart';

/// Writes /tmp/learn_snaps/screen-<name>.png: the Learn page and a lesson,
/// light and dark, for looking at while building. Run with LEARN_SNAPSHOT=1.
void main() {
  setUpAll(() async {
    ResponsiveHelper.initFromSize(const Size(393, 852));
    await loadLearnAppFonts();
  });

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget home, {
    required bool light,
    double scroll = 0,
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    LearnClock.debugPhase = 0.3;
    addTearDown(() => LearnClock.debugPhase = null);
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: learnAppSettingsOverrides(),
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
            builder: (context, child) {
              ResponsiveHelper.init(context);
              return child!;
            },
            home: home,
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (scroll != 0) {
      await tester.drag(find.byType(Scrollable).first, Offset(0, -scroll));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
    // Board and piece images decode off the fake clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = (await tester.runAsync(
      () => boundary.toImage(pixelRatio: 2),
    ))!;
    await tester.runAsync(() async {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('/tmp/learn_snaps')..createSync(recursive: true);
      File(
        '${dir.path}/screen-$name-${light ? 'light' : 'dark'}.png',
      ).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets(
    'snapshot Learn and a lesson',
    (tester) async {
      for (final light in [true, false]) {
        await shoot(tester, 'list', const LearnScreen(), light: light);
        await shoot(
          tester,
          'list-grid',
          const LearnScreen(),
          light: light,
          scroll: 700,
        );
        await shoot(
          tester,
          'lesson',
          LearnLessonScreen(lesson: learnLessons[4]),
          light: light,
        );
      }
    },
    skip: Platform.environment['LEARN_SNAPSHOT'] == null,
  );
}
