import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// "LIVE" as a small lit tag: on an event card and on its round's header.
class LiveTag extends StatelessWidget {
  const LiveTag({super.key});

  @override
  Widget build(BuildContext context) {
    // The contrast-safe accent ink, identical to cyan in dark mode.
    final ink = context.colors.accentText;
    return DecoratedBox(
      decoration: BoxDecoration(
        // Fainter on paper, where the tint eats into the word's own contrast.
        color: ink.withValues(alpha: context.isLightTheme ? 0.08 : 0.14),
        borderRadius: BorderRadius.circular(5.br),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 7.sp, vertical: 2.sp),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5.sp,
              height: 5.sp,
              decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
            ),
            SizedBox(width: 5.sp),
            Text(
              'LIVE',
              style: AppTypography.textXxsMedium.copyWith(
                color: ink,
                fontSize: 10.f,
                height: 1.3,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
