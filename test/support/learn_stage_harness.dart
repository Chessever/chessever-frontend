import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';

import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'feed_shell_harness.dart' show loadFeedFonts;

/// A Learn stage alone, as the lesson page shows it: [width] wide on a
/// 393-wide phone (the canvas the real widgets lay out at), [height] tall
/// or the scene's own shape. [overrides] stand in for the app-level
/// providers the scene's real widgets read in a test (the app has them).
Widget learnStageHost(
  String id,
  LearnLiveScene scene, {
  bool light = true,
  double scale = 1,
  bool reducedMotion = false,
  double width = 360,
  double? height,
  List<Override> overrides = const [],
  Key? boundary,
}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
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
    home: Scaffold(
      body: Center(
        child: RepaintBoundary(
          key: boundary,
          child: SizedBox(
            width: width,
            height: height ?? width * scene.canvasHeight(393) / 393,
            child: LearnStage(id: id, scene: scene),
          ),
        ),
      ),
    ),
  ),
);

/// Plays [scene] through one whole loop, a tenth of a second at a time,
/// failing on any exception or overflow, then checks a reduced-motion
/// stage holds still.
Future<void> expectLearnSceneRuns(
  WidgetTester tester,
  String id,
  LearnLiveScene scene, {
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  for (final light in [true, false]) {
    for (final scale in [1.0, 1.6]) {
      for (final width in [360.0, 170.0]) {
        await tester.pumpWidget(
          learnStageHost(
            id,
            scene,
            light: light,
            scale: scale,
            width: width,
            // A list cover is 4:3; the lesson page takes the scene's shape.
            height: width < 200 ? width * 3 / 4 : null,
            overrides: overrides,
          ),
        );
        for (var i = 0; i < 36; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          tester.takeException(),
          isNull,
          reason: '$id ${light ? 'light' : 'dark'} ×$scale at $width',
        );
      }
    }
  }
  await tester.pumpWidget(
    learnStageHost(id, scene, reducedMotion: true, overrides: overrides),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  expect(tester.takeException(), isNull, reason: '$id reduced motion');
  // Nothing loops: the stage holds the gesture's answer.
  await tester.pumpWidget(const SizedBox());
}

/// Writes `/tmp/learn_snaps/<id>.png`: the stage at six moments of its loop,
/// light above dark, and the 4:3 list cover beside them. For looking at a
/// scene while building it; nothing asserts on the picture.
Future<void> writeLearnSnapshot(
  WidgetTester tester,
  String id,
  LearnLiveScene scene, {
  List<Override> overrides = const [],
  List<double> phases = const [0.06, 0.2, 0.34, 0.48, 0.66, 0.86],
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final shots = <ui.Image>[];
  for (final light in [true, false]) {
    for (final (i, t) in [...phases, -1.0].indexed) {
      final cover = t < 0;
      LearnClock.debugPhase = cover ? phases[phases.length ~/ 2] : t;
      final key = GlobalKey();
      await tester.pumpWidget(
        learnStageHost(
          id,
          scene,
          light: light,
          width: cover ? 170 : 360,
          height: cover ? 170 * 3 / 4 : null,
          overrides: overrides,
          boundary: key,
        ),
      );
      // Real widgets with their own springs settle for a few frames.
      for (var f = 0; f < 6; f++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      shots.add(
        (await tester.runAsync(() => boundary.toImage(pixelRatio: 2)))!,
      );
      if (i == 0) {
        expect(tester.takeException(), isNull, reason: id);
      }
    }
  }
  LearnClock.debugPhase = null;
  await tester.runAsync(() async {
    const gap = 16;
    final perRow = phases.length + 1;
    var w = 0;
    var h = 0;
    for (var r = 0; r < 2; r++) {
      var rw = 0;
      var rh = 0;
      for (var c = 0; c < perRow; c++) {
        final img = shots[r * perRow + c];
        rw += img.width + gap;
        rh = rh > img.height ? rh : img.height;
      }
      w = w > rw ? w : rw;
      h += rh + gap;
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = const Color(0xFF808080),
    );
    var y = 0.0;
    for (var r = 0; r < 2; r++) {
      var x = 0.0;
      var rh = 0.0;
      for (var c = 0; c < perRow; c++) {
        final img = shots[r * perRow + c];
        canvas.drawImage(img, Offset(x, y), Paint());
        x += img.width + gap;
        if (img.height > rh) rh = img.height.toDouble();
      }
      y += rh + gap;
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('/tmp/learn_snaps')..createSync(recursive: true);
    File('${dir.path}/$id.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  await tester.pumpWidget(const SizedBox());
}

/// The app's faces, with Inter standing in for the system face too, so
/// text in a stage measures as on a phone: the test font's square glyphs
/// are far wider than any real face and would report false overflows.
Future<void> loadLearnAppFonts() async {
  await loadFeedFonts();
  for (final family in ['Roboto', 'FlutterTest']) {
    final loader = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Inter-$weight.otf').readAsBytesSync(),
          ),
        ),
      );
    }
    await loader.load();
  }
}

/// The reader's local settings, which a stage lets real widgets read from
/// the app: in a test, the defaults, settled at once.
List<Override> learnAppSettingsOverrides() => [
  engineSettingsProviderNew.overrideWith(_LearnEngineDefaults.new),
  boardSettingsProviderNew.overrideWith(_LearnBoardDefaults.new),
];

class _LearnEngineDefaults extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() => SynchronousFuture(const EngineSettings());
}

class _LearnBoardDefaults extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() =>
      SynchronousFuture(const BoardSettingsNew());
}
