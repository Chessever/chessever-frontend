import 'dart:ui' show lerpDouble;

import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:flutter/material.dart';

/// The keys one stage's copy of a scene hangs on its real widgets, so the
/// scene's hand can aim at them. Made by the scene's State (so every
/// GlobalKey lives in a State) and lent to the scene while mounted.
class LearnKeyRing {
  /// Fills the scene's whole canvas: tells which stage a ring belongs to.
  final GlobalKey root = GlobalKey(debugLabel: 'learn ring root');
  final Map<String, GlobalKey> _keys = {};

  /// The key named [id], made on first use.
  GlobalKey operator [](String id) =>
      _keys.putIfAbsent(id, () => GlobalKey(debugLabel: 'learn $id'));
}

/// The rings of every stage showing one scene. A scene object is shared by
/// every stage that shows it (a list cover and its lesson page at once), so
/// the hand asks for the ring laid out on its own canvas.
class LearnKeyRings {
  final List<LearnKeyRing> _rings = [];

  void add(LearnKeyRing ring) => _rings.add(ring);
  void remove(LearnKeyRing ring) => _rings.remove(ring);

  /// The ring whose root covers exactly [find]'s canvas.
  LearnKeyRing? of(LearnFinder find) {
    final canvas = find.canvas;
    if (canvas.isEmpty) return null;
    final whole = Offset.zero & canvas;
    for (final ring in _rings) {
      final rect = find.rect(ring.root);
      if (rect == null) continue;
      if ((rect.topLeft - whole.topLeft).distance < 0.5 &&
          (rect.bottomRight - whole.bottomRight).distance < 0.5) {
        return ring;
      }
    }
    return null;
  }
}

/// One stop of a hand that travels between targets: where it is at [at].
typedef LearnStop = (double at, Offset point);

/// Where a travelling hand is at [t]: still at each stop, gliding between
/// consecutive stops on an ease.
Offset learnPathAt(double t, List<LearnStop> stops) {
  if (t <= stops.first.$1) return stops.first.$2;
  for (var i = 1; i < stops.length; i++) {
    final (t1, p1) = stops[i];
    if (t <= t1) {
      final (t0, p0) = stops[i - 1];
      final k = learnSpan(t, t0, t1);
      return Offset.lerp(p0, p1, k)!;
    }
  }
  return stops.last.$2;
}

/// The ticks of the taps pressed at [presses] still in flight at [t].
List<double> learnTicks(double t, List<double> presses) => [
  for (final p in presses)
    if (t >= p && (t - p) / 0.16 < 1) (t - p) / 0.16,
];

/// Whether a tap pressed at one of [presses] holds the glass at [t].
bool learnPressed(double t, List<double> presses, {double length = 0.05}) =>
    presses.any((p) => t >= p && t < p + length);

/// A plain number eased from [a] to [b] across [from]..[to] of the loop.
double learnLerp(double t, double from, double to, double a, double b) =>
    lerpDouble(a, b, learnSpan(t, from, to))!;
