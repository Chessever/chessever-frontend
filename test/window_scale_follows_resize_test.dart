import 'dart:math' as math;

import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures/duo_window_matrix.dart';

/// The type scale and every `.f` follow the window the app is drawn in now,
/// through every fold, unfold and rotation, and equal a fresh launch in that
/// state. Phones keep the sizes they have today.

/// `ResponsiveHelper.font` and the type scale as they were before 40.6.15,
/// read once at launch from the content area: what a fresh launch measured.
double legacyFont(Size content, double size) {
  final scale = math.min(content.width / 393, content.height / 852);
  final scaled = content.width >= 600
      ? size * (1 + (scale - 1) * 0.7)
      : size * scale;
  return scaled.clamp(10.0, 40.0);
}

/// `line.h / size.h` as the type scale wrote it.
double legacyLineHeight(Size content, double line, double size) {
  final scale = content.width >= 600
      ? math.min(content.height / 852, 1.5)
      : content.height / 852;
  return line * scale / (size * scale);
}

double legacySpacing(Size content, double size) {
  final scale = math.min(content.width / 393, content.height / 852);
  return content.width >= 600 ? size * scale * 1.2 : size * scale;
}

/// Every style of the type scale, with its design size and line height.
final _scale = <String, (TextStyle Function(), double, double)>{
  'displayXlRegular': (() => AppTypography.displayXlRegular, 52, 60),
  'displayXlMedium': (() => AppTypography.displayXlMedium, 52, 60),
  'displayXlBold': (() => AppTypography.displayXlBold, 52, 60),
  'displayLgRegular': (() => AppTypography.displayLgRegular, 48, 52),
  'displayLgMedium': (() => AppTypography.displayLgMedium, 48, 52),
  'displayLgBold': (() => AppTypography.displayLgBold, 48, 52),
  'displayMdRegular': (() => AppTypography.displayMdRegular, 36, 44),
  'displayMdMedium': (() => AppTypography.displayMdMedium, 36, 44),
  'displayMdBold': (() => AppTypography.displayMdBold, 36, 44),
  'displaySmRegular': (() => AppTypography.displaySmRegular, 32, 40),
  'displaySmMedium': (() => AppTypography.displaySmMedium, 32, 40),
  'displaySmBold': (() => AppTypography.displaySmBold, 32, 40),
  'displayXsRegular': (() => AppTypography.displayXsRegular, 24, 32),
  'displayXsMedium': (() => AppTypography.displayXsMedium, 24, 32),
  'displayXsBold': (() => AppTypography.displayXsBold, 24, 32),
  'textXlRegular': (() => AppTypography.textXlRegular, 20, 28),
  'textXlMedium': (() => AppTypography.textXlMedium, 20, 28),
  'textXlBold': (() => AppTypography.textXlBold, 20, 28),
  'textLgRegular': (() => AppTypography.textLgRegular, 18, 26),
  'textLgMedium': (() => AppTypography.textLgMedium, 18, 26),
  'textLgBold': (() => AppTypography.textLgBold, 18, 26),
  'textMdRegular': (() => AppTypography.textMdRegular, 16, 24),
  'textMdMedium': (() => AppTypography.textMdMedium, 16, 24),
  'textMdBold': (() => AppTypography.textMdBold, 16, 24),
  'textSmRegular': (() => AppTypography.textSmRegular, 14, 22),
  'textSmMedium': (() => AppTypography.textSmMedium, 14, 22),
  'textSmSemiBold': (() => AppTypography.textSmSemiBold, 14, 22),
  'textSmBold': (() => AppTypography.textSmBold, 14, 22),
  'textXsRegular': (() => AppTypography.textXsRegular, 12, 20),
  'textXsMedium': (() => AppTypography.textXsMedium, 12, 20),
  'textXsBold': (() => AppTypography.textXsBold, 12, 20),
  'textXxsRegular': (() => AppTypography.textXxsRegular, 11, 18),
  'textXxsMedium': (() => AppTypography.textXxsMedium, 11, 18),
  'textXxsBold': (() => AppTypography.textXxsBold, 11, 18),
};

/// Every style equals, bit for bit, what a launch in [launch] measured
/// before 40.6.15.
void expectTypeScaleOf(Size launch) {
  for (final MapEntry(key: name, value: (style, size, line))
      in _scale.entries) {
    final read = style();
    expect(read.fontSize, legacyFont(launch, size), reason: '$name size');
    expect(
      read.height,
      legacyLineHeight(launch, line, size),
      reason: '$name line height',
    );
    expect(read.fontFamily, 'InterDisplay', reason: name);
  }
}

/// What the tree below the scope read on its last build.
class _Seen {
  double? md;
  double? f21;
  double? sp16;
  bool? tablet;
  int builds = 0;
}

Widget _app(_Seen seen) => MaterialApp(
  builder: (context, child) => AdaptiveWindowScope(child: child!),
  home: Builder(
    builder: (context) {
      seen
        ..builds += 1
        ..md = AppTypography.textMdMedium.fontSize
        ..f21 = 21.f
        ..sp16 = 16.sp
        ..tablet = ResponsiveHelper.isTablet;
      return Scaffold(body: Text('Today', style: AppTypography.textLgBold));
    },
  ),
);

double _drawnSize(WidgetTester tester) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text('Today'));
  return paragraph.text.style!.fontSize!;
}

Size _content(DuoWindowCase window) => window.landscape
    ? Size(window.size.width - 82, window.size.height)
    : window.size;

void main() {
  group('typeReferenceSize', () {
    test('a phone in portrait is its own reference', () {
      const phone = Size(390, 844);
      expect(
        ResponsiveHelper.typeReferenceSize(
          content: phone,
          window: phone,
          display: phone,
        ),
        phone,
      );
    });

    test('a phone on its side is measured upright, insets included', () {
      expect(
        ResponsiveHelper.typeReferenceSize(
          content: const Size(750, 390),
          window: const Size(844, 390),
        ),
        const Size(390, 844),
      );
    });

    test('a tablet-class window is its own reference in any orientation', () {
      for (final size in const [
        Size(669, 951),
        Size(869, 669),
        Size(820, 1180),
        Size(1180, 820),
      ]) {
        expect(
          ResponsiveHelper.typeReferenceSize(content: size, window: size),
          size,
        );
      }
      // iPad Split View: a narrow pane of a tablet window.
      expect(
        ResponsiveHelper.typeReferenceSize(
          content: const Size(320, 1180),
          window: const Size(320, 1180),
          display: const Size(820, 1180),
        ),
        const Size(320, 1180),
      );
    });

    test('a phone split-screen window is measured as its screen', () {
      expect(
        ResponsiveHelper.typeReferenceSize(
          content: const Size(412, 440),
          window: const Size(412, 440),
          display: const Size(412, 915),
        ),
        const Size(412, 915),
      );
      expect(
        ResponsiveHelper.typeReferenceSize(
          content: const Size(457, 412),
          window: const Size(457, 412),
          display: const Size(915, 412),
        ),
        const Size(412, 915),
      );
    });
  });

  group('phones keep today\'s sizes', () {
    const phones = [
      Size(390, 844), // iPhone 12-14
      Size(393, 852), // iPhone 15/16, the design size
      Size(402, 874), // iPhone 16 Pro
      Size(430, 932), // Pro Max
      Size(375, 667), // iPhone SE
      Size(360, 800), // compact Android
      Size(412, 915), // Pixel
    ];

    for (final phone in phones) {
      testWidgets('portrait $phone is unchanged', (tester) async {
        addTearDown(tester.view.reset);
        tester.view
          ..devicePixelRatio = 3
          ..physicalSize = phone * 3
          ..viewPadding = const FakeViewPadding(top: 47 * 3, bottom: 34 * 3)
          ..padding = const FakeViewPadding(top: 47 * 3, bottom: 34 * 3);
        tester.view.display.size = phone * 3;
        addTearDown(tester.view.display.reset);
        final seen = _Seen();
        await tester.pumpWidget(_app(seen));

        expectTypeScaleOf(phone);
        expect(seen.f21, legacyFont(phone, 21));
        expect(seen.sp16, legacySpacing(phone, 16));
        expect(_drawnSize(tester), legacyFont(phone, 18));
      });
    }

    testWidgets(
      'landscape after a portrait launch keeps the portrait type scale',
      (tester) async {
        addTearDown(tester.view.reset);
        addTearDown(tester.view.display.reset);
        const portrait = Size(390, 844);
        tester.view
          ..devicePixelRatio = 3
          ..physicalSize = portrait * 3
          ..viewPadding = const FakeViewPadding(top: 47 * 3, bottom: 34 * 3)
          ..padding = const FakeViewPadding(top: 47 * 3, bottom: 34 * 3);
        tester.view.display.size = portrait * 3;
        final seen = _Seen();
        await tester.pumpWidget(_app(seen));
        final launched = {for (final e in _scale.entries) e.key: e.value.$1()};

        // Rotate: the notch's side columns come off the content area.
        const landscape = Size(844, 390);
        tester.view
          ..physicalSize = landscape * 3
          ..viewPadding = const FakeViewPadding(
            left: 47 * 3,
            right: 47 * 3,
            bottom: 21 * 3,
          )
          ..padding = const FakeViewPadding(
            left: 47 * 3,
            right: 47 * 3,
            bottom: 21 * 3,
          );
        tester.view.display.size = landscape * 3;
        await tester.pump();

        // Layout follows the window as before: 750 wide is the tablet
        // layout, and spacing reads the content area.
        expect(ResponsiveHelper.isTablet, isTrue);
        expect(seen.sp16, legacySpacing(const Size(750, 390), 16));
        // Type is exactly what the portrait launch set, never the short
        // height's (16 at about 10).
        for (final e in _scale.entries) {
          expect(e.value.$1(), launched[e.key], reason: e.key);
        }
        expectTypeScaleOf(portrait);
        expect(seen.f21, legacyFont(portrait, 21));
        expect(_drawnSize(tester), legacyFont(portrait, 18));

        // And back.
        tester.view
          ..physicalSize = portrait * 3
          ..viewPadding = const FakeViewPadding(top: 47 * 3, bottom: 34 * 3)
          ..padding = const FakeViewPadding(top: 47 * 3, bottom: 34 * 3);
        tester.view.display.size = portrait * 3;
        await tester.pump();
        expectTypeScaleOf(portrait);
        expect(seen.sp16, legacySpacing(portrait, 16));
      },
    );

    testWidgets('a phone launched on its side sets the portrait type scale', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      tester.view
        ..devicePixelRatio = 3
        ..physicalSize = const Size(844, 390) * 3
        ..viewPadding = const FakeViewPadding(left: 47 * 3, right: 47 * 3)
        ..padding = const FakeViewPadding(left: 47 * 3, right: 47 * 3);
      final seen = _Seen();
      await tester.pumpWidget(_app(seen));
      expectTypeScaleOf(const Size(390, 844));
    });

    testWidgets('Android split screen keeps the full screen\'s type scale', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      addTearDown(tester.view.display.reset);
      const screen = Size(412, 915);
      const dpr = 2.625;
      tester.view
        ..devicePixelRatio = dpr
        ..physicalSize = screen * dpr;
      tester.view.display
        ..devicePixelRatio = dpr
        ..size = screen * dpr;
      final seen = _Seen();
      await tester.pumpWidget(_app(seen));
      expectTypeScaleOf(screen);

      // The top half of a split screen.
      tester.view.physicalSize = const Size(412, 440) * dpr;
      await tester.pump();
      expectTypeScaleOf(screen);
      expect(_drawnSize(tester), legacyFont(screen, 18));
      // Spacing still reads the window, as before.
      expect(seen.sp16, legacySpacing(const Size(412, 440), 16));
    });

    testWidgets('the keyboard never rebuilds the tree or the type scale', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      tester.view
        ..devicePixelRatio = 3
        ..physicalSize = const Size(390, 844) * 3;
      final seen = _Seen();
      await tester.pumpWidget(_app(seen));
      final revision = ResponsiveHelper.revision;
      final builds = seen.builds;
      final style = AppTypography.textMdMedium;

      for (final inset in [80.0, 200.0, 336.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset * 3);
        await tester.pump();
      }
      expect(ResponsiveHelper.revision, revision);
      expect(seen.builds, builds);
      expect(identical(AppTypography.textMdMedium, style), isTrue);
    });
  });

  group('iPhone Duo: every state equals a fresh launch in it', () {
    // Folded landscape is a phone on its side: it keeps the folded portrait
    // type scale. Every other state is what a fresh launch measured.
    Size typeLaunchOf(DuoWindowCase window) =>
        !window.unfolded && window.landscape
        ? duoWindowCases.first.size
        : _content(window);

    testWidgets('fold, unfold and rotate without a restart', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 3;
      final byName = {for (final c in duoWindowCases) c.name: c};
      final journey = [
        'folded portrait',
        'unfolded portrait',
        'folded portrait',
        'folded landscape',
        'unfolded landscape',
        'unfolded portrait',
        'folded landscape',
        'unfolded landscape',
        'folded portrait',
      ].map((name) => byName[name]!);

      final seen = _Seen();
      var first = true;
      for (final window in journey) {
        applyDuoWindow(tester, window);
        if (first) {
          await tester.pumpWidget(_app(seen));
          first = false;
        } else {
          await tester.pump();
        }
        final content = _content(window);
        final launch = typeLaunchOf(window);

        expect(
          ResponsiveHelper.screenWidth,
          content.width,
          reason: window.name,
        );
        expect(ResponsiveHelper.isTablet, window.unfolded, reason: window.name);
        expect(seen.tablet, window.unfolded, reason: window.name);
        expectTypeScaleOf(launch);
        expect(seen.md, legacyFont(launch, 16), reason: window.name);
        expect(seen.f21, legacyFont(launch, 21), reason: window.name);
        expect(seen.sp16, legacySpacing(content, 16), reason: window.name);
        expect(_drawnSize(tester), legacyFont(launch, 18), reason: window.name);
      }
    });

    for (final transition in duoWindowTransitions) {
      testWidgets(
        '${transition.from.name} -> ${transition.to.name} equals a fresh launch',
        (tester) async {
          addTearDown(tester.view.reset);
          tester.view.devicePixelRatio = 3;

          // A fresh launch in the target state.
          applyDuoWindow(tester, transition.to);
          final fresh = _Seen();
          await tester.pumpWidget(_app(fresh));
          final freshDrawn = _drawnSize(tester);
          final freshScale = [for (final e in _scale.values) e.$1()];

          // Unmount, launch in the source state, then move.
          await tester.pumpWidget(const SizedBox());
          applyDuoWindow(tester, transition.from);
          final seen = _Seen();
          await tester.pumpWidget(_app(seen));
          applyDuoWindow(tester, transition.to);
          await tester.pump();

          expect(seen.md, fresh.md);
          expect(seen.f21, fresh.f21);
          expect(seen.sp16, fresh.sp16);
          expect(seen.tablet, fresh.tablet);
          expect(_drawnSize(tester), freshDrawn);
          expect([for (final e in _scale.values) e.$1()], freshScale);
        },
      );
    }

    testWidgets('unfolded after a folded launch: Home tabs and card titles '
        'share one scale', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 3;
      applyDuoWindow(tester, duoWindowCases.first);
      final seen = _Seen();
      await tester.pumpWidget(_app(seen));
      applyDuoWindow(tester, duoWindowCases[2]);
      await tester.pump();
      // Before: 16.f stayed at the folded 12.7 while 16.f read at build
      // was 17.3. Now both are the unfolded window's.
      expect(seen.md, closeTo(17.3, 0.05));
      expect(seen.md, 16.f);
    });
  });
}
