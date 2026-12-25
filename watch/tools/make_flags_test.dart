// Draws the phone's own federation flags into watch/flags for both watches:
//   flutter test watch/tools/make_flags_test.dart
import 'dart:io';
import 'dart:ui' as ui;
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('flags', (tester) async {
    final source = File('lib/utils/country_utils.dart').readAsStringSync();
    final start = source.indexOf('const fideToIso2 = {');
    final table = source.substring(start, source.indexOf('};', start));
    final codes = {
      for (final m in RegExp("'([A-Z]{3})':").allMatches(table)) m[1]!,
      'FID',
    }.where(FederationFlag.hasVisibleFlag).toList()..sort();
    final key = GlobalKey();
    for (final code in codes) {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: FederationFlag(
                  key: ValueKey(code),
                  federation: code,
                  width: 16,
                  height: 12,
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i < 4; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          await tester.pump();
        }
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 3);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('watch/flags/$code.png').writeAsBytesSync(
          png!.buffer.asUint8List(),
        );
      });
    }
    expect(codes.length, greaterThan(150));
  });
}
