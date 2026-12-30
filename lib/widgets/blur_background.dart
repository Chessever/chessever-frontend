import 'dart:math' as math;

import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// A soft cyan glow behind the auth hero. It reads as light on the dark
/// stage; on paper it is a background glow smudge, so light draws nothing.
class BlurBackground extends StatelessWidget {
  const BlurBackground({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.isLightTheme) return const SizedBox.expand();
    final size = MediaQuery.sizeOf(context);
    return RepaintBoundary(
      child: CustomPaint(size: size, painter: BlurPainter(context)),
    );
  }
}

class BlurPainter extends CustomPainter {
  BlurPainter(this.context);

  final BuildContext context;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.65;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Soft radial falloff replacing MaskFilter.blur(100) to avoid expensive
    // full-screen Gaussian passes on tile-based mobile GPUs.
    final paint =
        Paint()
          ..shader = const RadialGradient(
            colors: [
              Color(0x700FB4E5),
              Color(0x380FB4E5),
              Color(0x120FB4E5),
              Color(0x000FB4E5),
            ],
            stops: [0.0, 0.35, 0.7, 1.0],
          ).createShader(rect);

    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}
