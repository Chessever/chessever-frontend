import 'dart:math' as math;

import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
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

/// What a demo stage shows the gesture acting on. Real words from the
/// screen it teaches, so the stage reads as that place, not a placeholder.
@immutable
class LearnScene {
  const LearnScene({
    required this.title,
    required this.lines,
    this.nextTitle,
    this.nextLines = const [],
    this.target = 0,
  });

  /// The surface the finger lands on, and its rows.
  final String title;
  final List<String> lines;

  /// What the gesture brings: the next pane for a swipe, the menu for a
  /// press, the screens passed for a path.
  final String? nextTitle;
  final List<String> nextLines;

  /// The row of [lines] a tap, double tap or hold lands on.
  final int target;
}

/// A lesson's demo: the [scene] with a touch point performing [gesture] on
/// it, on a loop. Every word is on screen at rest; only the finger, the
/// panes' position and the answer to the gesture move. Reduced motion holds
/// the frame where the gesture has done its work.
class LearnGestureStage extends StatefulWidget {
  const LearnGestureStage({
    super.key,
    required this.gesture,
    required this.scene,
    this.height = 208,
  });

  final LearnGesture gesture;
  final LearnScene scene;
  final double height;

  @override
  State<LearnGestureStage> createState() => _LearnGestureStageState();
}

class _LearnGestureStageState extends State<LearnGestureStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    final visible = TickerMode.valuesOf(context).enabled;
    if (still) {
      _loop
        ..stop()
        ..value = 0.62;
    } else if (visible && !_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      // The lesson's words say what the demo shows.
      excludeSemantics: true,
      // Decoration for the words beside it: large text grows the lesson,
      // and the stage only so far that its panes still hold their rows.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: RepaintBoundary(
          child: Container(
            height: widget.height,
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(4),
            ),
            clipBehavior: Clip.antiAlias,
            child: LayoutBuilder(
              builder: (context, constraints) => AnimatedBuilder(
                animation: _loop,
                builder: (context, _) => _StageFrame(
                  gesture: widget.gesture,
                  scene: widget.scene,
                  t: _loop.value,
                  still: MediaQuery.disableAnimationsOf(context),
                  size: constraints.biggest,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Eases [t] across [a]..[b] to 0..1, flat outside it.
double _span(double t, double a, double b) {
  if (t <= a) return 0;
  if (t >= b) return 1;
  return Curves.easeInOutCubic.transform((t - a) / (b - a));
}

class _StageFrame extends StatelessWidget {
  const _StageFrame({
    required this.gesture,
    required this.scene,
    required this.t,
    required this.still,
    required this.size,
  });

  final LearnGesture gesture;
  final LearnScene scene;
  final double t;

  /// Reduced motion: the one frame where the gesture has done its work,
  /// with the finger still on the screen beside the result.
  final bool still;
  final Size size;

  static const double _pad = 16;

  @override
  Widget build(BuildContext context) {
    final w = size.width;
    final h = size.height;
    final paneW = w - _pad * 2;
    final paneH = h - _pad * 2;
    switch (gesture) {
      case LearnGesture.swipe:
        // Out to the next pane, a beat there, then home again.
        final out = _span(t, 0.12, 0.46);
        final back = _span(t, 0.74, 0.94);
        final shift = (out - back) * (paneW + _pad);
        final fingerOn = still || (t > 0.06 && t < 0.5);
        final finger = Offset(
          _pad + paneW * (0.82 - 0.64 * out),
          _pad + paneH * 0.58,
        );
        return Stack(
          children: [
            Positioned(
              left: _pad - shift,
              top: _pad,
              width: paneW,
              height: paneH,
              child: _Pane(title: scene.title, lines: scene.lines),
            ),
            Positioned(
              left: _pad + paneW + _pad - shift,
              top: _pad,
              width: paneW,
              height: paneH,
              child: _Pane(
                title: scene.nextTitle ?? '',
                lines: scene.nextLines,
              ),
            ),
            _Finger(
              at: finger,
              pressed: fingerOn ? 1 : 0,
              trailFrom: fingerOn
                  ? Offset(_pad + paneW * 0.82, finger.dy)
                  : null,
            ),
          ],
        );
      case LearnGesture.swipeUp:
        final out = _span(t, 0.12, 0.46);
        final back = _span(t, 0.74, 0.94);
        final shift = (out - back) * (paneH + _pad);
        final fingerOn = still || (t > 0.06 && t < 0.5);
        final finger = Offset(
          _pad + paneW * 0.62,
          _pad + paneH * (0.84 - 0.62 * out),
        );
        return Stack(
          children: [
            Positioned(
              left: _pad,
              top: _pad - shift,
              width: paneW,
              height: paneH,
              child: _Pane(title: scene.title, lines: scene.lines),
            ),
            Positioned(
              left: _pad,
              top: _pad + paneH + _pad - shift,
              width: paneW,
              height: paneH,
              child: _Pane(
                title: scene.nextTitle ?? '',
                lines: scene.nextLines,
              ),
            ),
            _Finger(
              at: finger,
              pressed: fingerOn ? 1 : 0,
              trailFrom: fingerOn
                  ? Offset(finger.dx, _pad + paneH * 0.84)
                  : null,
            ),
          ],
        );
      case LearnGesture.doubleTap:
      case LearnGesture.tap:
      case LearnGesture.longPress:
        return _pressStage(context, paneW, paneH);
      case LearnGesture.pinch:
        final open = _span(t, 0.14, 0.48) - _span(t, 0.72, 0.92);
        final scale = 0.84 + 0.16 * open;
        final c = Offset(w / 2, h / 2);
        final spread = 22 + 46 * open;
        final fingersOn = still || (t > 0.08 && t < 0.56);
        final u = const Offset(1, -1) / math.sqrt2;
        return Stack(
          children: [
            Positioned(
              left: _pad,
              top: _pad,
              width: paneW,
              height: paneH,
              child: Transform.scale(
                scale: scale,
                child: _Pane(title: scene.title, lines: scene.lines),
              ),
            ),
            if (fingersOn) ...[
              _Finger(at: c + u * spread, pressed: 1),
              _Finger(at: c - u * spread, pressed: 1),
            ],
          ],
        );
      case LearnGesture.path:
        return _pathStage(context, paneW, paneH);
    }
  }

  /// Tap, double tap and long press: the finger lands on the scene's
  /// target row and the answer rises from the pane's foot.
  Widget _pressStage(BuildContext context, double paneW, double paneH) {
    final double ripple1;
    final double ripple2;
    final double hold;
    final double answer;
    switch (gesture) {
      case LearnGesture.doubleTap:
        ripple1 = _span(t, 0.1, 0.24);
        ripple2 = _span(t, 0.22, 0.36);
        hold = 0;
        answer = _span(t, 0.36, 0.5) - _span(t, 0.8, 0.94);
      case LearnGesture.longPress:
        ripple1 = 0;
        ripple2 = 0;
        hold = _span(t, 0.1, 0.42);
        answer = _span(t, 0.42, 0.56) - _span(t, 0.8, 0.94);
      default:
        ripple1 = _span(t, 0.1, 0.26);
        ripple2 = 0;
        hold = 0;
        answer = _span(t, 0.26, 0.42) - _span(t, 0.8, 0.94);
    }
    final fingerOn =
        still ||
        switch (gesture) {
          LearnGesture.doubleTap => t > 0.06 && t < 0.4,
          LearnGesture.longPress => t > 0.06 && t < 0.6,
          _ => t > 0.06 && t < 0.3,
        };
    final target = scene.lines.isEmpty
        ? null
        : scene.target.clamp(0, scene.lines.length - 1);
    final hasAnswer = scene.nextLines.isNotEmpty || scene.nextTitle != null;
    return Stack(
      children: [
        Positioned(
          left: _pad,
          top: _pad,
          width: paneW,
          height: paneH,
          child: _Pane(
            title: scene.title,
            lines: scene.lines,
            highlight: answer > 0 ? target : null,
            // Drawn in the target row itself, so it stays on that row at
            // every text size.
            fingerRow: target,
            finger: _FingerMark(
              pressed: fingerOn ? 1 : 0,
              ripples: [
                if (ripple1 > 0 && ripple1 < 1) ripple1,
                if (ripple2 > 0 && ripple2 < 1) ripple2,
              ],
              hold: fingerOn
                  ? (still && gesture == LearnGesture.longPress ? 1 : hold)
                  : 0,
            ),
          ),
        ),
        if (hasAnswer)
          Positioned(
            left: _pad + 10,
            width: paneW - 20,
            bottom: 0,
            // Sized by its rows, it rises by its own height from below the
            // stage's edge; never faded in.
            child: FractionalTranslation(
              translation: Offset(0, 1 - answer),
              child: Padding(
                padding: const EdgeInsets.only(bottom: _pad),
                child: _Sheet(title: scene.nextTitle, lines: scene.nextLines),
              ),
            ),
          ),
      ],
    );
  }

  /// A route down the tree: each screen passed lights as the finger
  /// reaches it. Every name is on screen from the first frame.
  Widget _pathStage(BuildContext context, double paneW, double paneH) {
    final colors = context.colors;
    final steps = [scene.title, ...scene.lines];
    final reached = still
        ? steps.length
        : (t / 0.72 * steps.length).floor().clamp(0, steps.length);
    return Padding(
      padding: const EdgeInsets.all(_pad),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: EdgeInsets.only(left: i * 18.0, top: i == 0 ? 0 : 10),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 14,
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        width: i < reached ? 10 : 6,
                        height: i < reached ? 10 : 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < reached
                              ? colors.textPrimary
                              : colors.textSecondary.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      steps[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.textMdMedium.copyWith(
                        height: 1.3,
                        color: i < reached
                            ? colors.textPrimary
                            : colors.textSecondary,
                        fontWeight: i == steps.length - 1 && i < reached
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A pane of the screen being taught: its name and a few of its rows.
class _Pane extends StatelessWidget {
  const _Pane({
    required this.title,
    required this.lines,
    this.highlight,
    this.fingerRow,
    this.finger,
  });

  final String title;
  final List<String> lines;

  /// The row the finger pressed, held a shade darker while it answers.
  final int? highlight;

  /// The row [finger] is drawn over, at seven tenths of its width.
  final int? fingerRow;
  final Widget? finger;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          // Rows span the pane, so a pressed row's tint runs under the
          // finger wherever it lands.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.textSmSemiBold.copyWith(
                color: colors.textSecondary,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < lines.length; i++)
              _withFinger(
                i,
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: highlight == i
                        ? colors.textPrimary.withValues(alpha: 0.07)
                        : null,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    lines[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textMdMedium.copyWith(
                      color: colors.textPrimary,
                      height: 1.3,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _withFinger(int row, Widget child) {
    final finger = this.finger;
    if (finger == null || row != fingerRow) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned.fill(
          child: Align(alignment: const Alignment(0.4, -0.1), child: finger),
        ),
      ],
    );
  }
}

/// What a press or tap brings up: a sheet with its rows.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.lines});

  final String? title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        // Lifted by tone alone: a step off both the pane and the stage,
        // with no halo traced around it.
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(
                title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.textSmSemiBold.copyWith(
                  color: colors.textSecondary,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 4),
            ],
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textSmMedium.copyWith(
                    color: colors.textPrimary,
                    height: 1.3,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A travelling touch point, placed on the stage: the dot and the trail
/// it leaves. Drawn in the ink, never a hue.
class _Finger extends StatelessWidget {
  const _Finger({required this.at, required this.pressed, this.trailFrom});

  final Offset at;
  final double pressed;
  final Offset? trailFrom;

  static const double _box = 96;

  @override
  Widget build(BuildContext context) {
    if (pressed == 0) return const SizedBox.shrink();
    return Positioned(
      left: at.dx - _box / 2,
      top: at.dy - _box / 2,
      width: _box,
      height: _box,
      child: IgnorePointer(
        child: CustomPaint(
          painter: _FingerPainter(
            ink: context.colors.textPrimary,
            pressed: pressed,
            trail: trailFrom == null ? null : trailFrom! - at,
            ripples: const [],
            hold: 0,
          ),
        ),
      ),
    );
  }
}

/// The touch point drawn where it is placed (its centre on that point),
/// for a finger that rides inside a row.
class _FingerMark extends StatelessWidget {
  const _FingerMark({
    required this.pressed,
    this.ripples = const [],
    this.hold = 0,
  });

  final double pressed;
  final List<double> ripples;
  final double hold;

  @override
  Widget build(BuildContext context) {
    if (pressed == 0 && ripples.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: SizedBox.square(
        dimension: 0,
        child: OverflowBox(
          minWidth: _Finger._box,
          maxWidth: _Finger._box,
          minHeight: _Finger._box,
          maxHeight: _Finger._box,
          child: CustomPaint(
            size: const Size.square(_Finger._box),
            painter: _FingerPainter(
              ink: context.colors.textPrimary,
              pressed: pressed,
              trail: null,
              ripples: ripples,
              hold: hold,
            ),
          ),
        ),
      ),
    );
  }
}

class _FingerPainter extends CustomPainter {
  _FingerPainter({
    required this.ink,
    required this.pressed,
    required this.trail,
    required this.ripples,
    required this.hold,
  });

  final Color ink;
  final double pressed;
  final Offset? trail;
  final List<double> ripples;
  final double hold;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const dot = 11.0;
    if (trail != null && pressed > 0) {
      _comet(canvas, c, c + trail!, dot * 1.6, ink.withValues(alpha: 0.22));
    }
    for (final r in ripples) {
      _openRing(
        canvas,
        c,
        dot + 6 + 22 * r,
        Paint()
          ..color = ink.withValues(alpha: 0.5 * (1 - r))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
    if (pressed > 0) {
      canvas.drawCircle(c, dot, Paint()..color = ink.withValues(alpha: 0.78));
      _openRing(
        canvas,
        c,
        dot + 5,
        Paint()
          ..color = ink.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
    if (hold > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: dot + 11),
        -math.pi / 2,
        2 * math.pi * hold * 0.999,
        false,
        Paint()
          ..color = ink.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_FingerPainter old) => true;
}
