import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The pen hand a demo draws over the app's real widgets: a fingertip, the
/// line it travels, the ticks of a tap and the circle of a hold, all in one
/// loose pen stroke so it reads as a note on the screen, never as part of it.
///
/// Everything here is in the demo's canvas coordinates (the real widgets'
/// own layout, before the stage scales them), so a scene places a touch on
/// the exact widget it means.
@immutable
class LearnHand {
  const LearnHand(this.touches);

  static const LearnHand none = LearnHand([]);

  final List<LearnTouch> touches;

  @override
  bool operator ==(Object other) =>
      other is LearnHand &&
      other.touches.length == touches.length &&
      Iterable<int>.generate(
        touches.length,
      ).every((i) => other.touches[i] == touches[i]);

  @override
  int get hashCode => Object.hashAll(touches);
}

/// One fingertip.
@immutable
class LearnTouch {
  const LearnTouch({
    required this.at,
    this.down = 1,
    this.shown = 1,
    this.from,
    this.taps = const [],
    this.hold = 0,
    this.lean = 0,
  });

  /// The point under the pad, in canvas coordinates.
  final Offset at;

  /// 0 hovering just above the glass, 1 pressed onto it.
  final double down;

  /// 0 gone, 1 fully drawn: the hand arriving or leaving.
  final double shown;

  /// A drag's start. The pen line runs from here to [at], with its head.
  final Offset? from;

  /// Tap ticks in flight, each 0 (just landed) to 1 (gone).
  final List<double> taps;

  /// The circle drawn round a held press, 0 to 1.
  final double hold;

  /// Turns the finger: 0 comes in from the lower right (a right hand), 1
  /// from the lower left. A pinch's second finger leans the other way.
  final double lean;

  @override
  bool operator ==(Object other) =>
      other is LearnTouch &&
      other.at == at &&
      other.down == down &&
      other.shown == shown &&
      other.from == from &&
      other.hold == hold &&
      other.lean == lean &&
      other.taps.length == taps.length &&
      Iterable<int>.generate(
        taps.length,
      ).every((i) => other.taps[i] == taps[i]);

  @override
  int get hashCode =>
      Object.hash(at, down, shown, from, hold, lean, Object.hashAll(taps));
}

/// Eases [t] across [a]..[b] to 0..1, flat outside it.
double learnSpan(
  double t,
  double a,
  double b, {
  Curve curve = Curves.easeInOutCubic,
}) {
  if (t <= a) return 0;
  if (t >= b) return 1;
  return curve.transform((t - a) / (b - a));
}

/// The common hands, on one timing so every demo moves alike. Each returns
/// null while the hand is away.
abstract final class LearnHands {
  /// Arrives over [at] from [arrive], presses at [press], one tick, leaves.
  static LearnTouch? tap(
    double t,
    Offset at, {
    double press = 0.16,
    double leave = 0.34,
  }) {
    final arrive = press - 0.1;
    if (t < arrive || t > leave + 0.08) return null;
    final shown =
        learnSpan(t, arrive, press - 0.04) *
        (1 - learnSpan(t, leave, leave + 0.08));
    final down = t >= press && t < press + 0.07 ? 1.0 : 0.0;
    final tick = (t - press) / 0.16;
    return LearnTouch(
      at: at,
      down: down,
      shown: shown,
      taps: [if (tick >= 0 && tick < 1) tick],
    );
  }

  /// Two presses on one spot, [gap] apart.
  static LearnTouch? doubleTap(
    double t,
    Offset at, {
    double press = 0.14,
    double gap = 0.1,
    double leave = 0.42,
  }) {
    final arrive = press - 0.1;
    if (t < arrive || t > leave + 0.08) return null;
    final shown =
        learnSpan(t, arrive, press - 0.04) *
        (1 - learnSpan(t, leave, leave + 0.08));
    bool on(double p) => t >= p && t < p + 0.05;
    final down = on(press) || on(press + gap) ? 1.0 : 0.0;
    final ticks = [
      for (final p in [press, press + gap])
        if (t >= p && (t - p) / 0.16 < 1) (t - p) / 0.16,
    ];
    return LearnTouch(at: at, down: down, shown: shown, taps: ticks);
  }

  /// Presses at [press] and holds while the circle closes by [answer].
  static LearnTouch? hold(
    double t,
    Offset at, {
    double press = 0.14,
    double answer = 0.42,
    double leave = 0.6,
  }) {
    final arrive = press - 0.1;
    if (t < arrive || t > leave + 0.08) return null;
    final shown =
        learnSpan(t, arrive, press - 0.04) *
        (1 - learnSpan(t, leave, leave + 0.08));
    final down = t >= press && t < leave ? 1.0 : 0.0;
    return LearnTouch(
      at: at,
      down: down,
      shown: shown,
      hold: learnSpan(t, press, answer, curve: Curves.linear),
    );
  }

  /// Presses on [from] at [start] and travels to [to] by [end], the pen
  /// line growing behind it, then lifts.
  static LearnTouch? drag(
    double t,
    Offset from,
    Offset to, {
    double start = 0.12,
    double end = 0.46,
    double leave = 0.56,
    Curve curve = Curves.easeInOutCubic,
  }) {
    final arrive = start - 0.08;
    if (t < arrive || t > leave + 0.08) return null;
    final shown =
        learnSpan(t, arrive, start - 0.02) *
        (1 - learnSpan(t, leave, leave + 0.08));
    final k = learnSpan(t, start, end, curve: curve);
    final at = Offset.lerp(from, to, k)!;
    return LearnTouch(
      at: at,
      from: t >= start ? from : null,
      down: t >= start && t <= end + 0.02 ? 1.0 : 0.0,
      shown: shown,
    );
  }

  /// Two fingers on [centre], parting along a diagonal from [near] to
  /// [far] by [open] (0..1, eased by the caller), with their lines.
  static List<LearnTouch> pinch(
    Offset centre, {
    required double open,
    required double shown,
    double near = 22,
    double far = 70,
  }) {
    if (shown <= 0) return const [];
    const u = Offset(0.7071, -0.7071);
    final spread = lerpDouble(near, far, open)!;
    return [
      LearnTouch(
        at: centre + u * spread,
        from: open > 0.02 ? centre + u * near : null,
        shown: shown,
      ),
      LearnTouch(
        at: centre - u * spread,
        from: open > 0.02 ? centre - u * near : null,
        shown: shown,
        lean: 1,
      ),
    ];
  }
}

/// Paints a [LearnHand] onto the stage. The canvas-to-stage mapping is the
/// stage's own fit: [origin] plus [scale] times a canvas point.
class LearnHandPainter extends CustomPainter {
  LearnHandPainter({
    required this.hand,
    required this.origin,
    required this.scale,
    required this.ink,
    required this.paper,
  }) : super(repaint: hand);

  final ValueListenable<LearnHand> hand;
  final Offset origin;
  final double scale;
  final Color ink;

  /// The keyline under every stroke, so the pen stays legible over a busy
  /// board or a photo: the page's own colour, drawn tight, never a halo.
  final Color paper;

  Offset _map(Offset p) => origin + p * scale;

  @override
  void paint(Canvas canvas, Size size) {
    // A miniature keeps a hand big enough to read; a full stage draws it
    // at the size of a real fingertip.
    final k = 1.25 * math.sqrt(scale).clamp(0.78, 1.0);
    final touches = hand.value.touches;
    for (var i = 0; i < touches.length; i++) {
      _paintTouch(canvas, touches[i], k, i * 7.3 + 1.1);
    }
  }

  void _paintTouch(Canvas canvas, LearnTouch touch, double k, double seed) {
    final shown = touch.shown.clamp(0.0, 1.0);
    if (shown <= 0) return;
    final at = _map(touch.at);
    final inkPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final keyPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = paper.withValues(alpha: 0.92 * shown);

    void pen(Path path, double width, double alpha) {
      canvas.drawPath(path, keyPaint..strokeWidth = width + 3.4 * k);
      canvas.drawPath(
        path,
        inkPaint
          ..strokeWidth = width
          ..color = ink.withValues(alpha: alpha * shown),
      );
    }

    // The line the finger travelled, its head stopping short of the pad.
    final from = touch.from;
    if (from != null) {
      final start = _map(from);
      final d = at - start;
      final len = d.distance;
      if (len > 10 * k) {
        final dir = d / len;
        final head = at - dir * (24 * k);
        if ((head - start).distance > 4) {
          pen(_wobblyLine(start, head, k, seed), 2.1 * k, 0.62);
          // An open arrowhead, two strokes, pointing the way it went.
          final n = Offset(-dir.dy, dir.dx);
          final back = 8 * k;
          pen(
            Path()
              ..moveTo(
                head.dx - dir.dx * back + n.dx * back * 0.62,
                head.dy - dir.dy * back + n.dy * back * 0.62,
              )
              ..lineTo(head.dx, head.dy)
              ..lineTo(
                head.dx - dir.dx * back - n.dx * back * 0.62,
                head.dy - dir.dy * back - n.dy * back * 0.62,
              ),
            2.1 * k,
            0.62,
          );
        }
      }
    }

    // A held press: a pen circle that closes round the pad, overshooting
    // its start a little the way a drawn circle does.
    if (touch.hold > 0) {
      final r = 25 * k;
      final sweep = 2 * math.pi * 1.06 * touch.hold;
      final path = Path();
      const startAngle = -math.pi * 0.62;
      final steps = math.max(8, (40 * touch.hold).round());
      for (var s = 0; s <= steps; s++) {
        final a = startAngle + sweep * s / steps;
        final rr = r + 1.1 * k * _wob(s * 0.9, seed) + 1.6 * k * (s / steps);
        final p = at + Offset(math.cos(a), math.sin(a)) * rr;
        s == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      pen(path, 2.2 * k, 0.78);
    }

    // Tap ticks: three short strokes thrown off the top of the pad.
    for (final tick in touch.taps) {
      final p = tick.clamp(0.0, 1.0);
      final alpha = 0.8 * (1 - p);
      if (alpha <= 0) continue;
      final r0 = (17 + 9 * p) * k;
      final r1 = r0 + 7 * k;
      for (final a in const [-2.45, -1.62, -0.78]) {
        final u = Offset(math.cos(a), math.sin(a));
        pen(
          Path()
            ..moveTo(at.dx + u.dx * r0, at.dy + u.dy * r0)
            ..lineTo(at.dx + u.dx * r1, at.dy + u.dy * r1),
          2.2 * k,
          alpha,
        );
      }
    }

    _paintFinger(canvas, touch, at, k, seed, shown, pen);
  }

  /// The finger from above, as a quick doodle: a silhouette filled with
  /// the page's own colour so it sits on top of the real screen, a pen
  /// outline over the tip, the nail, and one knuckle crease. The sides run
  /// off open towards the hand, which is implied, never drawn.
  void _paintFinger(
    Canvas canvas,
    LearnTouch touch,
    Offset at,
    double k,
    double seed,
    double shown,
    void Function(Path, double, double) pen,
  ) {
    final down = touch.down.clamp(0.0, 1.0);
    // Lifted, the finger is a little closer to the eye and off its point;
    // pressed, it lands with its pad on [at].
    final lift = 1 - down;
    final size = k * (1 + 0.07 * lift) * (0.92 + 0.08 * shown);
    final rx = 13.5 * size;
    final ry = 15 * size;
    final length = 58 * size;
    // The hand lies along the finger's +y: lower right for a right hand,
    // lower left for [LearnTouch.lean].
    final angle = lerpDouble(0.6, math.pi - 0.6, touch.lean)!;
    final tilt = angle - math.pi / 2;
    // The pad's centre sits on the point; the tip is above it.
    final pad = Offset(0, -ry * 0.15);
    final origin = at + Offset(4 * k, 6 * k) * lift;
    Offset place(Offset local) => origin + _rotate(local - pad, tilt);

    final outline = Path();
    final rim = Path();
    const tipSteps = 22;
    var first = true;
    void add(Path path, Offset p, bool start) =>
        start ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    // Left side up, over the tip, right side down.
    for (var s = 0; s <= 6; s++) {
      final y = length - length * s / 6;
      final x =
          -rx * (1 + 0.04 * (y / length)) +
          0.8 * k * _wob(s * 1.1, seed) * (y / length);
      add(outline, place(Offset(x, y)), first);
      first = false;
    }
    for (var s = 0; s <= tipSteps; s++) {
      final a = math.pi + math.pi * s / tipSteps;
      final w = 1 + 0.03 * _wob(s * 1.3, seed);
      final p = place(Offset(math.cos(a) * rx * w, math.sin(a) * ry * w));
      add(outline, p, false);
      add(rim, p, s == 0);
    }
    for (var s = 0; s <= 6; s++) {
      final y = length * s / 6;
      final x =
          rx * (1 + 0.04 * (y / length)) +
          0.8 * k * _wob(s * 1.1 + 4, seed) * (y / length);
      add(outline, place(Offset(x, y)), false);
    }
    final fill = Path.from(outline)..close();
    canvas.drawPath(fill, Paint()..color = paper.withValues(alpha: shown));
    // Pressed, the pad flattens against the glass: a wash of the ink.
    if (down > 0) {
      final wash = Path();
      for (var s = 0; s <= 20; s++) {
        final a = 2 * math.pi * s / 20;
        add(
          wash,
          place(pad + Offset(math.cos(a) * rx * 0.74, math.sin(a) * ry * 0.62)),
          s == 0,
        );
      }
      canvas.drawPath(
        wash..close(),
        Paint()..color = ink.withValues(alpha: 0.12 * down * shown),
      );
    }
    // The sides, then the tip, in one pen.
    for (final sgn in const [-1.0, 1.0]) {
      final side = Path();
      for (var s = 0; s <= 6; s++) {
        final y = length * s / 6;
        final x =
            sgn * rx * (1 + 0.04 * (y / length)) +
            0.8 * k * _wob(s * 1.1 + (sgn > 0 ? 4 : 0), seed) * (y / length);
        add(side, place(Offset(x, y)), s == 0);
      }
      pen(side, 2.3 * k, 0.88);
    }
    pen(rim, 2.3 * k, 0.88);
    // The nail: we look at the back of the finger, so it says which way
    // the finger points.
    final nail = Path();
    for (var s = 0; s <= 14; s++) {
      final a = math.pi * 0.95 + math.pi * 1.1 * s / 14;
      add(
        nail,
        place(
          Offset(math.cos(a) * rx * 0.5, -ry * 0.22 + math.sin(a) * ry * 0.5),
        ),
        s == 0,
      );
    }
    pen(nail, 1.6 * k, 0.6);
    // A knuckle crease, two short strokes across the finger.
    final crease = Path();
    for (var s = 0; s <= 6; s++) {
      final x = -rx * 0.55 + rx * 1.1 * s / 6;
      add(
        crease,
        place(Offset(x, length * 0.62 + 2.2 * k * math.sin(math.pi * s / 6))),
        s == 0,
      );
    }
    pen(crease, 1.5 * k, 0.45);
  }

  static Offset _rotate(Offset p, double a) => Offset(
    p.dx * math.cos(a) - p.dy * math.sin(a),
    p.dx * math.sin(a) + p.dy * math.cos(a),
  );

  /// A slow, fixed wobble: the same stroke every frame, never a shimmer.
  static double _wob(double x, double seed) =>
      math.sin(x * 1.7 + seed) * 0.6 + math.sin(x * 0.63 + seed * 2.1) * 0.4;

  static Path _wobblyLine(Offset a, Offset b, double k, double seed) {
    final d = b - a;
    final len = d.distance;
    final path = Path()..moveTo(a.dx, a.dy);
    if (len < 0.5) return path;
    final n = Offset(-d.dy, d.dx) / len;
    final steps = math.max(4, (len / 7).round());
    for (var s = 1; s <= steps; s++) {
      final f = s / steps;
      // No wobble at the ends, so the line meets its arrowhead cleanly.
      final env = math.sin(math.pi * f);
      final p = a + d * f + n * (1.1 * k * env * _wob(s * 0.8, seed));
      path.lineTo(p.dx, p.dy);
    }
    return path;
  }

  @override
  bool shouldRepaint(LearnHandPainter old) =>
      old.hand != hand ||
      old.origin != origin ||
      old.scale != scale ||
      old.ink != ink ||
      old.paper != paper;
}
