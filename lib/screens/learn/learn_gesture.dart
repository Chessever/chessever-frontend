import 'dart:math' as math;

import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// The hand a lesson teaches. Each one has its own mark and its own demo.
enum LearnGesture {
  /// A horizontal swipe, finger travelling right to left.
  swipe,

  /// A vertical swipe, finger travelling bottom to top.
  swipeUp,

  /// Two quick taps on one spot.
  doubleTap,

  /// A press held until something answers.
  longPress,

  /// Two fingers moving apart.
  pinch,

  /// One tap on something that does not look like a button.
  tap,

  /// A feature reached through several screens.
  path,
}

/// One construction for every mark: a solid touch point, and rings drawn
/// open with their gap always at the upper right ([_gapAngle]). The open
/// ring is the set's own detail; no mark sits on a tile.
const double _gapAngle = -math.pi / 4;
const double _gapSweep = math.pi / 3.2;

void _openRing(Canvas canvas, Offset c, double r, Paint paint) {
  canvas.drawArc(
    Rect.fromCircle(center: c, radius: r),
    _gapAngle + _gapSweep / 2,
    2 * math.pi - _gapSweep,
    false,
    paint,
  );
}

/// A trail that is widest at the finger and thins to a point behind it.
void _comet(Canvas canvas, Offset head, Offset tail, double width, Color c) {
  final d = tail - head;
  final len = d.distance;
  if (len < 0.5) return;
  final n = Offset(-d.dy / len, d.dx / len) * (width / 2);
  final path = Path()
    ..moveTo(head.dx + n.dx, head.dy + n.dy)
    ..lineTo(tail.dx, tail.dy)
    ..lineTo(head.dx - n.dx, head.dy - n.dy)
    ..close();
  canvas.drawPath(
    path,
    Paint()
      ..shader = LinearGradient(
        colors: [c, c.withValues(alpha: 0)],
      ).createShader(Rect.fromPoints(head, tail))
      ..isAntiAlias = true,
  );
}

/// The lesson's mark, bare, at [size] in the row's ink.
class LearnGestureMark extends StatelessWidget {
  const LearnGestureMark(this.gesture, {super.key, this.size = 22, this.color});

  final LearnGesture gesture;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MarkPainter(
      gesture,
      color ?? context.colors.textPrimary.withValues(alpha: 0.86),
    ),
  );
}

/// The bullet before a lesson's step: the tap mark made small, a touch
/// point inside the set's open ring, so a step reads as one of the marks.
class LearnStepBullet extends StatelessWidget {
  const LearnStepBullet({super.key, this.size = 12, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _BulletPainter(
      color ?? context.colors.textPrimary.withValues(alpha: 0.72),
    ),
  );
}

class _BulletPainter extends CustomPainter {
  _BulletPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final c = Offset(s / 2, s / 2);
    canvas.drawCircle(c, s * 0.16, Paint()..color = color);
    _openRing(
      canvas,
      c,
      s * 0.4,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, s * 0.11)
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_BulletPainter old) => old.color != color;
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.gesture, this.color);

  final LearnGesture gesture;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.08
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    final dot = s * 0.13;
    switch (gesture) {
      case LearnGesture.tap:
        final c = Offset(s * 0.5, s * 0.5);
        canvas.drawCircle(c, dot, fill);
        _openRing(canvas, c, s * 0.34, stroke);
      case LearnGesture.doubleTap:
        final c = Offset(s * 0.5, s * 0.5);
        canvas.drawCircle(c, dot, fill);
        _openRing(canvas, c, s * 0.27, stroke);
        _openRing(
          canvas,
          c,
          s * 0.43,
          stroke..color = color.withValues(alpha: 0.55),
        );
      case LearnGesture.longPress:
        final c = Offset(s * 0.5, s * 0.5);
        canvas.drawCircle(c, dot, fill);
        // A ring that fills as the press is held, its head a round knob.
        const start = -math.pi / 2;
        const sweep = math.pi * 1.45;
        final r = s * 0.36;
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: r),
          start,
          sweep,
          false,
          stroke,
        );
        canvas.drawCircle(
          c + Offset(math.cos(start + sweep), math.sin(start + sweep)) * r,
          s * 0.075,
          fill,
        );
      case LearnGesture.swipe:
        final head = Offset(s * 0.24, s * 0.5);
        _comet(canvas, head, Offset(s * 0.95, s * 0.5), dot * 2, color);
        canvas.drawCircle(head, dot, fill);
        _openRing(canvas, head, s * 0.22, stroke);
      case LearnGesture.swipeUp:
        final head = Offset(s * 0.5, s * 0.26);
        _comet(canvas, head, Offset(s * 0.5, s * 0.97), dot * 2, color);
        canvas.drawCircle(head, dot, fill);
        _openRing(canvas, head, s * 0.22, stroke);
      case LearnGesture.pinch:
        final a = Offset(s * 0.3, s * 0.7);
        final b = Offset(s * 0.7, s * 0.3);
        canvas.drawCircle(a, dot * 0.9, fill);
        canvas.drawCircle(b, dot * 0.9, fill);
        // Chevrons pointing out along the diagonal: the fingers part.
        void chevron(Offset tip, double dir) {
          final back = s * 0.14;
          final u = Offset(dir, -dir) / math.sqrt2;
          final n = Offset(u.dy, -u.dx);
          final base = tip - u * back;
          canvas.drawPath(
            Path()
              ..moveTo(base.dx + n.dx * back, base.dy + n.dy * back)
              ..lineTo(tip.dx, tip.dy)
              ..lineTo(base.dx - n.dx * back, base.dy - n.dy * back),
            stroke,
          );
        }

        chevron(Offset(s * 0.92, s * 0.08), 1);
        chevron(Offset(s * 0.08, s * 0.92), -1);
      case LearnGesture.path:
        // A route down the tree: two stops passed, the third reached.
        final p1 = Offset(s * 0.16, s * 0.2);
        final p2 = Offset(s * 0.5, s * 0.5);
        final p3 = Offset(s * 0.8, s * 0.8);
        final route = Path()
          ..moveTo(p1.dx, p1.dy)
          ..lineTo(p1.dx, p2.dy - s * 0.1)
          ..quadraticBezierTo(p1.dx, p2.dy, p1.dx + s * 0.1, p2.dy)
          ..lineTo(p2.dx, p2.dy)
          ..lineTo(p2.dx, p3.dy - s * 0.1)
          ..quadraticBezierTo(p2.dx, p3.dy, p2.dx + s * 0.1, p3.dy)
          ..lineTo(p3.dx, p3.dy);
        canvas.drawPath(route, stroke..color = color.withValues(alpha: 0.55));
        canvas.drawCircle(p1, s * 0.07, fill);
        canvas.drawCircle(p2, s * 0.07, fill);
        canvas.drawCircle(p3, dot, fill);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.gesture != gesture || old.color != color;
}
