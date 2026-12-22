import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:flutter/material.dart';

/// The event name at the head of a share card, whole.
///
/// Official event names run long and put what tells them apart at the end
/// ("... 2026 | Challengers"), so a long one is set smaller, then given a
/// third line, before anything is cut.
class ShareEventTitle extends StatelessWidget {
  const ShareEventTitle(this.name, {super.key});

  final String name;

  static const _sizes = [(21.0, 2), (18.0, 2), (18.0, 3)];

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final base = AppTypography.textXlBold.copyWith(
      color: p.textHi,
      height: 1.15,
      letterSpacing: -0.3,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        var (size, lines) = _sizes.first;
        for (final (nextSize, nextLines) in _sizes) {
          (size, lines) = (nextSize, nextLines);
          final painter = TextPainter(
            text: TextSpan(text: name, style: base.copyWith(fontSize: size)),
            textDirection: TextDirection.ltr,
            maxLines: lines,
          )..layout(maxWidth: constraints.maxWidth);
          final fits = !painter.didExceedMaxLines;
          painter.dispose();
          if (fits) break;
        }
        return RichText(
          text: TextSpan(text: name, style: base.copyWith(fontSize: size)),
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}
