import 'dart:math' as math;

import 'package:chessever2/screens/chessboard/utils/legible_ink.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

const List<Color> _variationDepthPalette = [
  Color(0xFFE9EDCC),
  Color(0xFFD6E3BC),
  Color(0xFFBFD3CB),
  Color(0xFFA6C2DA),
  Color(0xFF8EB2CB),
];

/// A variation's colour: its own from [seed], else its [depth]'s.
Color notationVariationAccent(BuildContext context, int depth, {String? seed}) {
  final hue = (seed == null || seed.isEmpty)
      ? _colorForDepth(context, depth)
      : _colorFromSeed(seed);
  // The depth palette is pale on purpose (it reads on black). On paper the
  // same hue is darkened until chip text, "Read more" and rails clear AA.
  return legibleHueInk(context, hue);
}

/// A variation accent drawn as text or a glyph. Dark keeps the tuned
/// alpha; on paper the accent is already the AA ink and any alpha on top
/// would sink it back under 4.5:1, so it is drawn solid.
Color notationVariationInk(BuildContext context, Color accent, double alpha) =>
    context.isLightTheme ? accent : accent.withValues(alpha: alpha);

Color _colorFromSeed(String seed) {
  final normalizedSeed = seed.hashCode & 0x7fffffff;
  final random = math.Random(normalizedSeed);
  final hue = random.nextDouble() * 360.0;
  final saturation = 0.45 + random.nextDouble() * 0.35;
  final lightness = 0.45 + random.nextDouble() * 0.25;
  final hslColor = HSLColor.fromAHSL(1.0, hue, saturation, lightness);
  return hslColor.toColor();
}

Color _colorForDepth(BuildContext context, int depth) {
  if (depth <= 0) {
    return context.colors.textPrimary;
  }
  final paletteIndex = (depth - 1) % _variationDepthPalette.length;
  return _variationDepthPalette[paletteIndex];
}

/// Container that wraps an entire variation in a depth-colored left rail
/// with a header chip showing the divergence point ("alt to 5...Bc5").
/// Beyond depth 4 the indent is capped: rails carry the hierarchy.
///
/// Provider-free: the regular board and the Repertoire's notation draw their
/// sublines with it. Without [onCollapse] the header has no fold glyph.
class NotationVariationBlock extends StatelessWidget {
  const NotationVariationBlock({
    super.key,
    required this.depth,
    required this.accent,
    required this.rows,
    this.headerText,
    this.onHeaderTap,
    this.onHeaderLongPress,
    this.onCollapse,
  });

  final int depth;
  final Color accent;
  final List<Widget> rows;
  final String? headerText;
  final VoidCallback? onHeaderTap;
  final VoidCallback? onHeaderLongPress;
  final VoidCallback? onCollapse;

  @override
  Widget build(BuildContext context) {
    final railColor = accent.withValues(alpha: 0.45);
    final railWidth = depth == 1 ? 2.0 : 1.5;
    final indentPx = math.min(depth - 1, 3) * 6.sp;
    final headerText = this.headerText;

    return Padding(
      padding: EdgeInsets.only(left: indentPx, top: 4.sp, bottom: 4.sp),
      child: Container(
        padding: EdgeInsets.only(left: 9.sp, top: 2.sp, bottom: 2.sp),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: railColor, width: railWidth),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (headerText != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onHeaderTap,
                onLongPress: onHeaderLongPress,
                child: Padding(
                  padding: EdgeInsets.only(bottom: 3.sp),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.subdirectory_arrow_right_rounded,
                        size: 11.sp,
                        color: notationVariationInk(context, accent, 0.85),
                      ),
                      SizedBox(width: 3.sp),
                      Flexible(
                        child: Text(
                          headerText,
                          style: AppTypography.textXsRegular.copyWith(
                            color: notationVariationInk(context, accent, 0.85),
                            fontSize: 10.sp,
                            fontStyle: FontStyle.italic,
                            letterSpacing: 0.2,
                            height: 1.0,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (onCollapse != null) ...[
                        SizedBox(width: 6.sp),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onCollapse,
                          child: Icon(
                            Icons.unfold_less_rounded,
                            size: 12.sp,
                            color: notationVariationInk(context, accent, 0.55),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ...rows,
          ],
        ),
      ),
    );
  }
}
