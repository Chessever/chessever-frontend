import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Paints a thick shelf plank with a lit top face and a darker front edge, so
/// trophies stand on the top face instead of on a thin stick.
class TrophyPlankPainter extends CustomPainter {
  const TrophyPlankPainter({required this.isLight});

  final bool isLight;

  /// How much of the plank's height is the lit top face.
  static const double topFaceFraction = 0.34;

  /// The transparent margin under the trophy art: the base sits at about
  /// 91 percent of the art box height, so the art box sinks into the top face
  /// by this fraction of its height to stand on the plank.
  static const double artBaseInsetFraction = 0.09;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final topFace = math.max(2.5, h * topFaceFraction);
    final frontTop = topFace;
    final frontHeight = math.max(1.0, h - frontTop);
    final radius = Radius.circular(math.min(frontHeight * 0.34, 3.5));

    // Contact shadow under the plank using a soft gradient instead of blur.
    final shadowTop = h * 0.72;
    final shadowHeight = math.max(3.0, h * 0.65);
    final shadowRect = Rect.fromLTWH(
      w * 0.01,
      shadowTop,
      w * 0.98,
      shadowHeight,
    );
    final shadowAlpha = isLight ? 0.18 : 0.42;
    final shadowPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.black.withValues(alpha: shadowAlpha),
          Colors.black.withValues(alpha: shadowAlpha * 0.35),
          Colors.black.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(shadowRect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(shadowRect, Radius.circular(h * 0.35)),
      shadowPaint,
    );

    // Front edge: darker, with a soft vertical falloff and rounded bottom.
    final frontRect = Rect.fromLTWH(0, frontTop, w, frontHeight);
    final frontRRect = RRect.fromRectAndCorners(
      frontRect,
      bottomLeft: radius,
      bottomRight: radius,
    );
    final frontPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isLight
            ? const [Color(0xFFA37448), Color(0xFF7A5230)]
            : const [Color(0xFF5D3B25), Color(0xFF35200F)],
      ).createShader(frontRect);
    canvas.drawRRect(frontRRect, frontPaint);

    // Subtle wood grain on the front edge.
    canvas.save();
    canvas.clipRRect(frontRRect);
    final grainPaint = Paint()
      ..color = (isLight ? const Color(0xFF5E3E22) : const Color(0xFF1C0F07))
          .withValues(alpha: isLight ? 0.16 : 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final grainCount = math.max(2, (frontHeight / 3).floor());
    for (var i = 0; i < grainCount; i++) {
      final y = frontTop + frontHeight * (i + 0.6) / grainCount;
      final path = Path()
        ..moveTo(w * 0.06, y)
        ..quadraticBezierTo(w * 0.5, y + 0.8, w * 0.94, y);
      canvas.drawPath(path, grainPaint);
    }
    canvas.restore();

    // Top face: a lit trapezoid seen slightly from above, narrower at the back.
    final inset = math.min(w * 0.04, h * 0.28);
    final topPath = Path()
      ..moveTo(inset, 0)
      ..lineTo(w - inset, 0)
      ..lineTo(w, topFace)
      ..lineTo(0, topFace)
      ..close();
    final topPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isLight
            ? const [Color(0xFFF0D2AB), Color(0xFFD6AE80)]
            : const [Color(0xFFB88860), Color(0xFF8A5F3E)],
      ).createShader(Rect.fromLTWH(0, 0, w, topFace));
    canvas.drawPath(topPath, topPaint);

    // Seam highlight where the top face meets the front edge.
    final seamPaint = Paint()
      ..color = (isLight ? const Color(0xFFFFFFFF) : const Color(0xFFFFE0BE))
          .withValues(alpha: isLight ? 0.45 : 0.20)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(inset * 0.4, topFace - 0.5),
      Offset(w - inset * 0.4, topFace - 0.5),
      seamPaint,
    );
  }

  @override
  bool shouldRepaint(covariant TrophyPlankPainter oldDelegate) =>
      oldDelegate.isLight != isLight;
}
