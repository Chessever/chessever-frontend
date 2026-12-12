import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// The address under an exported board.
const String kShareImageMatAddress = 'chessever.com';

/// The mat an exported board card is mounted on.
///
/// The card stays exactly as it is. Under it, in the margin the export
/// already has, sits one centred row: the ChessEver mark in its own colours
/// and the address in quiet ink. It lies outside the card's frame, so it can
/// never be read as part of the game, and it adds about 22dp at the bottom,
/// like a mounted print. Only the export uses it; the card on screen has no
/// mat.
class ShareImageMat extends StatelessWidget {
  const ShareImageMat({super.key, required this.child});

  /// The share card, untouched.
  final Widget child;

  /// Space between the card's lower edge and the mark row.
  static double get gap => 9.w;

  /// Margin under the mark row (the other three sides keep the export's 16).
  static double get bottomInset => 14.w;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.colors.background,
      padding: EdgeInsets.fromLTRB(16.w, 16.w, 16.w, bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          SizedBox(height: gap),
          const ShareImageMark(),
        ],
      ),
    );
  }
}

/// The mark and the address as one centred unit.
class ShareImageMark extends StatelessWidget {
  const ShareImageMark({super.key});

  /// Side of the mark, and the height of the row.
  static double get markSize => 16.w;

  /// Font size of the address.
  static double get addressSize => 12.sp;

  @override
  Widget build(BuildContext context) {
    final size = markSize;
    final fontSize = addressSize;
    return Semantics(
      label: kShareImageMatAddress,
      excludeSemantics: true,
      child: SizedBox(
        height: size,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Image.asset(
              PngAsset.chesseverMark,
              width: size,
              height: size,
              filterQuality: FilterQuality.medium,
            ),
            SizedBox(width: size * 0.42),
            // Line box trimmed to the font's own height (no leading), so the
            // row's centre is the text's centre. Pinned to the mark's middle
            // within half a dp by test/share_image_mat_test.dart.
            Text(
              kShareImageMatAddress,
              maxLines: 1,
              softWrap: false,
              textScaler: TextScaler.noScaling,
              textHeightBehavior: const TextHeightBehavior(
                applyHeightToFirstAscent: false,
                applyHeightToLastDescent: false,
              ),
              style: AppTypography.textXsMedium.copyWith(
                color: context.colors.textSecondary,
                fontSize: fontSize,
                height: 1,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
