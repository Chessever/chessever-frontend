import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _maxShirtColorEntries = 200;
final _shirtColorCache = LinkedHashMap<String, Color>();

String _colorCacheKey(String url) => url.split('?').first;

/// The ground behind a player's photo: the main colour of their shirt, so
/// a photo that ends goes on in its own colour. Null until it is known.
final shirtColorProvider = FutureProvider.autoDispose.family<Color?, String>((
  ref,
  url,
) async {
  final key = _colorCacheKey(url);
  final cached = _shirtColorCache[key];
  if (cached != null) {
    // Refresh LRU order.
    _shirtColorCache.remove(key);
    _shirtColorCache[key] = cached;
    return cached;
  }
  final image = await _small(CachedNetworkImageProvider(url));
  if (image == null) return null;
  try {
    final bytes = await image.toByteData();
    if (bytes == null) return null;
    final color = shirtColor(
      bytes.buffer.asUint8List(),
      image.width,
      image.height,
    );
    _shirtColorCache.remove(key);
    if (_shirtColorCache.length >= _maxShirtColorEntries) {
      _shirtColorCache.remove(_shirtColorCache.keys.first);
    }
    _shirtColorCache[key] = color;
    return color;
  } finally {
    image.dispose();
  }
});

Future<ui.Image?> _small(ImageProvider provider) {
  final done = Completer<ui.Image?>();
  final stream = ResizeImage(
    provider,
    width: 24,
    height: 30,
  ).resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
      stream.removeListener(listener);
    },
    onError: (_, _) {
      if (!done.isCompleted) done.complete(null);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return done.future;
}

/// The strongest colour in the lower part of a portrait, skin and near-white
/// left out, brought to a depth white words can stand on.
Color shirtColor(List<int> rgba, int width, int height) {
  final byHue = <int, List<(double, double, double, double)>>{};
  final weights = <int, double>{};
  for (var y = (height * 0.57).floor(); y < height; y++) {
    for (var x = 0; x < width; x++) {
      final at = (y * width + x) * 4;
      final r = rgba[at].toDouble();
      final g = rgba[at + 1].toDouble();
      final b = rgba[at + 2].toDouble();
      final most = math.max(r, math.max(g, b));
      final least = math.min(r, math.min(g, b));
      final spread = most - least;
      final strength = most == 0 ? 0.0 : spread / most;
      final hue = spread == 0
          ? 0.0
          : most == r
          ? ((g - b) / spread * 60 + 360) % 360
          : most == g
          ? (b - r) / spread * 60 + 120
          : (r - g) / spread * 60 + 240;
      if (hue > 8 && hue < 48 && strength > 0.16 && most > 50) continue;
      final edge = x < width * 0.21 || x > width * 0.75 ? 0.35 : 1.0;
      final paper = most > 205 && strength < 0.12 ? 0.15 : 1.0;
      final weight = edge * paper * (0.25 + math.min(strength, 0.7));
      final key = strength < 0.14 ? -1 : (hue / 30).round() % 12;
      (byHue[key] ??= []).add((r, g, b, weight));
      weights[key] = (weights[key] ?? 0) + weight;
    }
  }
  var red = 56.0, green = 58.0, blue = 66.0;
  if (weights.isNotEmpty) {
    final top = weights.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    final sum = weights[top]!;
    red = green = blue = 0;
    for (final (r, g, b, weight) in byHue[top]!) {
      red += r * weight / sum;
      green += g * weight / sum;
      blue += b * weight / sum;
    }
  }
  final mean = (red + green + blue) / 3;
  final light = math.max(1.0, red * .3 + green * .59 + blue * .11);
  final scale = (light * .8).clamp(34.0, 52.0) / light;
  double level(double v) => ((mean + (v - mean) * 1.2) * scale).clamp(10, 200);
  final levels = [level(red), level(green), level(blue)];
  final most = levels.reduce(math.max);
  final cap = most > 86 ? 86 / most : 1.0;
  return Color.fromARGB(
    255,
    (levels[0] * cap).round(),
    (levels[1] * cap).round(),
    (levels[2] * cap).round(),
  );
}

const _grounds = [
  Color(0xFF26344A),
  Color(0xFF2A3E38),
  Color(0xFF3E3042),
  Color(0xFF42382A),
  Color(0xFF2C3A46),
  Color(0xFF3C2E32),
];

/// The ground of a player with no photo: always the same one for them.
Color groundFor(String key) =>
    _grounds[key.codeUnits.fold(0, (h, c) => (h * 31 + c) & 0xFFFFFF) %
        _grounds.length];

/// Two grounds side by side must read as two.
(Color, Color) apart(Color a, Color b) {
  double off(double x, double y) => (x - y) * (x - y) * 255 * 255;
  final far = math.sqrt(off(a.r, b.r) + off(a.g, b.g) + off(a.b, b.b));
  if (far > 44) return (a, b);
  Color step(Color c, double by, double add) => Color.fromARGB(
    255,
    (c.r * 255 * by + add).round().clamp(0, 255),
    (c.g * 255 * by + add).round().clamp(0, 255),
    (c.b * 255 * by + add).round().clamp(0, 255),
  );
  return (step(a, 1.35, 10), step(b, .62, 0));
}

/// The same ground a step lighter, for the score bar under it.
Color lifted(Color c) => Color.fromARGB(
  255,
  (c.r * 255 * 1.25 + 12).round().clamp(0, 255),
  (c.g * 255 * 1.25 + 12).round().clamp(0, 255),
  (c.b * 255 * 1.25 + 12).round().clamp(0, 255),
);
