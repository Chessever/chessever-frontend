// Times what opening (and closing) each bottom sheet costs over a busy page,
// and pins the shape of the cure: no full-screen or animated blur behind any
// sheet, at most one backdrop filter, sized to the sheet.
//
//   flutter test --no-pub test/sheets_open_perf_test.dart
//
// Every number is a median of several runs, printed as a `PERF` line. These
// are host timings (debug JIT, software raster): a proxy for the device,
// good for before/after ratios, not for absolute milliseconds.
import 'dart:ui' as ui;

import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sheets_harness.dart';

double _median(List<double> values) {
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

String _ms(double value) => '${value.toStringAsFixed(2)} ms';

/// How the A/B sheet is surfaced.
enum _Surface {
  /// The old opaque surface.
  opaque,

  /// The glass, under the frost rule (solid past 60% of the screen).
  glass,

  /// The glass declared solid ([GlassSheet.solid]): no backdrop filter.
  solid,

  /// The glass blurred live whatever its height (the rule held off by a
  /// screen too tall to cross): what a tall sheet cost before the rule.
  frosted,
}

/// The same sheet body on each surface: the interleaved A/B that isolates
/// what the glass itself costs. A [tall] body is a scrollable page most of
/// the screen high (the games sheet, My Space add, sign-in: 89%); the short
/// one is a menu of four rows.
Widget _abBody(
  BuildContext context, {
  required _Surface surface,
  bool tall = false,
}) {
  final colors = context.colors;
  final row = [
    for (var i = 0; i < (tall ? 14 : 4); i++)
      ListTile(
        title: Text('Sicilian Najdorf, English Attack $i'),
        subtitle: const Text('1. e4 c5 2. Nf3 d6 3. d4 cxd4'),
      ),
  ];
  final Widget rows = tall
      ? SizedBox(height: 760, child: ListView(children: row))
      : Column(mainAxisSize: MainAxisSize.min, children: row);
  return switch (surface) {
    _Surface.opaque => Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: rows,
    ),
    _Surface.glass => GlassSheet(radius: 20, tone: colors.surface, child: rows),
    _Surface.solid => GlassSheet(
      radius: 20,
      tone: colors.surface,
      solid: true,
      child: rows,
    ),
    _Surface.frosted => MediaQuery(
      data: MediaQuery.of(context).copyWith(size: const Size(393, 100000)),
      child: GlassSheet(radius: 20, tone: colors.surface, child: rows),
    ),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-publishable-key',
      // No deep-link listener (app_links has no test platform).
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
    );
  });

  for (final tall in [false, true]) {
    testWidgets('A/B: the same ${tall ? 'tall' : 'short'} sheet, opaque vs '
        'glass vs solid vs frosted, interleaved', (tester) async {
      sheetsPhone(tester);
      var surface = _Surface.opaque;
      await tester.pumpWidget(
        sheetsHost(
          opener: (context, ref) => surface == _Surface.opaque
              ? showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (context) =>
                      _abBody(context, surface: surface, tall: tall),
                )
              : showGlassModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (context) =>
                      _abBody(context, surface: surface, tall: tall),
                ),
        ),
      );
      await tester.pump();
      await sheetsPrecache(tester);
      final raster = {for (final s in _Surface.values) s: <double>[]};
      final height = <_Surface, double>{};
      final live = <_Surface, bool>{};
      final kinds = _Surface.values.length;
      for (var run = 0; run < kinds * 9; run++) {
        surface = _Surface.values[run % kinds];
        sheetsTapOpen(tester);
        await tester.pump();
        await sheetsSettle(tester);
        final filters = find.byType(BackdropFilter).evaluate();
        live[surface] = filters.any(
          (e) => (e.renderObject! as RenderBackdropFilter).enabled,
        );
        height[surface] = tester.getSize(find.byType(BottomSheet)).height;
        await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(sheetsCapture),
          );
          final r = Stopwatch()..start();
          final image = await boundary.toImage(pixelRatio: 3);
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          r.stop();
          image.dispose();
          raster[surface]!.add(r.elapsedMicroseconds / 1000);
        });
        Navigator.of(tester.element(find.byType(BottomSheet))).pop();
        await sheetsSettle(tester);
      }
      // The first of each is the cold one (the grain tile, first layouts).
      String line(_Surface s) =>
          '${s.name} ${_ms(_median(raster[s]!.skip(1).toList()))}'
          '${live[s]! ? ' (live blur)' : ''}';
      // ignore: avoid_print
      print(
        'PERF A/B ${tall ? 'tall' : 'short'} '
        '(${height[_Surface.glass]!.toStringAsFixed(0)} pt): raster of the '
        'open sheet median: ${_Surface.values.map(line).join(' | ')}',
      );
      // The rule: short sheets frost, tall ones are solid; a declared solid
      // sheet never blurs.
      expect(live[_Surface.glass], !tall);
      expect(live[_Surface.solid], isFalse);
      expect(live[_Surface.frosted], isTrue);
      expect(tester.takeException(), isNull);
    });
  }

}
