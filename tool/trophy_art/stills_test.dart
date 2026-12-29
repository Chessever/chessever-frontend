import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';

/// Writes a still of every built file, on a clear background, for the admin
/// page: flutter test tool/trophy_art/stills_test.dart
void main() {
  test('stills', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory('build/trophy_art/stills')..createSync(recursive: true);
    for (final f in Directory('build/trophy_art/out').listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      final comp = await LottieComposition.fromBytes(f.readAsBytesSync());
      final drawable = LottieDrawable(comp)..setProgress(0);
      final rec = ui.PictureRecorder();
      drawable.draw(Canvas(rec), const Rect.fromLTWH(0, 0, 360, 420));
      final img = await rec.endRecording().toImage(360, 420);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('${dir.path}/${f.uri.pathSegments.last.replaceAll('.json', '.png')}').writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}