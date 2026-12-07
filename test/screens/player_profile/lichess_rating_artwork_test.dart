import 'dart:ui' as ui;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

const _gold = 0xffe8b467;
const _gridSize = 16;
const _rasterSize = 128;

// Each row encodes the 16 horizontal samples of the corresponding icon in
// the supplied Lichess screenshot, from top to bottom. Comparing silhouettes
// within their ink bounds ignores differences in layout, scale and padding.
const _reference = {
  'bullet': [
    1984,
    16352,
    31864,
    31804,
    4076,
    4094,
    4094,
    65535,
    32767,
    4094,
    4094,
    4092,
    4092,
    32760,
    16368,
    1984,
  ],
  'blitz': [
    768,
    448,
    960,
    960,
    2028,
    8156,
    16284,
    32670,
    65534,
    65535,
    63487,
    63486,
    61502,
    61500,
    28728,
    6176,
  ],
  'rapid': [
    448,
    992,
    8160,
    32640,
    65024,
    65504,
    65520,
    65528,
    16380,
    15612,
    15870,
    15359,
    15359,
    14846,
    65532,
    32760,
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final entry in _reference.entries) {
    test('${entry.key} renders in the Lichess reference orientation', () async {
      final art = await _rasterize(entry.key);
      // The flame's two narrow tips and cutouts are most sensitive to the
      // screenshot's antialiasing. The upside-down flame scores below 0.36.
      final minimum = entry.key == 'blitz' ? 0.75 : 0.82;
      expect(art.similarity(entry.value), greaterThan(minimum));
      expect(art.top, greaterThan(0), reason: 'No clipping at the top');
      expect(
        art.bottom,
        lessThan(_rasterSize - 1),
        reason: 'No clipping at the bottom',
      );
    });

    test('${entry.key} renders in Lichess gold', () async {
      final art = await _rasterize(entry.key);
      expect(art.solidColors, {_gold});
    });
  }
}

Future<_Raster> _rasterize(String speed) async {
  final svg = await vg.loadPicture(
    SvgAssetLoader('assets/svgs/rating_lichess_$speed.svg'),
    null,
  );
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..scale(_rasterSize / svg.size.width, _rasterSize / svg.size.height)
    ..drawPicture(svg.picture);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_rasterSize, _rasterSize);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  image.dispose();
  picture.dispose();
  svg.picture.dispose();

  final ink = List.generate(
    _rasterSize,
    (_) => List.filled(_rasterSize, false),
  );
  final colors = <int>{};
  var left = _rasterSize;
  var top = _rasterSize;
  var right = -1;
  var bottom = -1;
  for (var y = 0; y < _rasterSize; y++) {
    for (var x = 0; x < _rasterSize; x++) {
      final offset = (y * _rasterSize + x) * 4;
      final alpha = bytes.getUint8(offset + 3);
      if (alpha < 128) continue;
      ink[y][x] = true;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
      if (alpha == 255) {
        colors.add(0xff000000 | (bytes.getUint32(offset) >> 8));
      }
    }
  }
  expect(right, greaterThan(left), reason: '$speed has visible ink');
  expect(bottom, greaterThan(top), reason: '$speed has visible ink');
  return _Raster(ink, colors, left, top, right, bottom);
}

class _Raster {
  const _Raster(
    this.ink,
    this.solidColors,
    this.left,
    this.top,
    this.right,
    this.bottom,
  );

  final List<List<bool>> ink;
  final Set<int> solidColors;
  final int left, top, right, bottom;

  double similarity(List<int> referenceRows) {
    var intersection = 0;
    var union = 0;
    for (var row = 0; row < _gridSize; row++) {
      for (var col = 0; col < _gridSize; col++) {
        final x = left + ((right - left + 1) * (col + 0.5) / _gridSize).floor();
        final y = top + ((bottom - top + 1) * (row + 0.5) / _gridSize).floor();
        final referenceInk =
            (referenceRows[row] & (1 << (_gridSize - 1 - col))) != 0;
        if (ink[y][x] && referenceInk) intersection++;
        if (ink[y][x] || referenceInk) union++;
      }
    }
    return intersection / union;
  }
}
