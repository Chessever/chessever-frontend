import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/consultation_pair_label.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../../../utils/app_typography.dart';

class ScoreboardCardWidget extends ConsumerWidget {
  /// Fixed width (design px) for the signed Elo-change label so empty and
  /// non-zero rows share the same trailing column before the result badge.
  /// Fits values like "+12" / "-10" at [AppTypography.textXsMedium].
  static const double scoreChangeSlotWidth = 28;

  final String countryCode;
  final String? title; // Player title (e.g., "GM") - made nullable
  final String name; // Player name
  final int score; // Current score/rating
  final double? scoreChange; // Score change (can be positive or negative)
  final String? matchScore; // Match score (e.g., "2.5/3")
  final bool? isWhite; // Whether the player played white
  final String? roundLabel;
  final int index;
  final bool isFirst;
  final bool isLast;

  /// Tap handler for the opponent's title/name text only. When null the name
  /// behaves like the rest of the row and opens the game.
  final VoidCallback? onPlayerTap;
  final VoidCallback onTap;

  /// Set when the opponent side is a pair (`tours.info.consultationPairs`):
  /// the flag slot then holds the first member's flag and the name lists
  /// every member with their own title and flag. [name] stays the side.
  final ConsultationPair? consultationPair;

  const ScoreboardCardWidget({
    super.key,
    required this.countryCode,
    required this.name,
    required this.score,
    this.title, // Changed to optional parameter
    this.scoreChange,
    this.matchScore,
    this.isWhite,
    this.roundLabel,
    required this.index,
    required this.isFirst,
    required this.isLast,
    this.onPlayerTap,
    required this.onTap,
    this.consultationPair,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pair = consultationPair;
    final flag = pair != null
        ? (consultationMemberFlag(pair.members.first) ?? '')
        : countryCode;
    final Color backgroundColor = context.colors.surface;
    BorderRadius? borderRadius;
    if (isFirst) {
      borderRadius = BorderRadius.only(
        topLeft: Radius.circular(8.br),
        topRight: Radius.circular(8.br),
      );
    } else if (isLast) {
      borderRadius = BorderRadius.only(
        bottomLeft: Radius.circular(8.br),
        bottomRight: Radius.circular(8.br),
      );
    }
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 12.sp),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: borderRadius,
          border:
              isLast
                  ? null
                  : Border(
                    bottom: BorderSide(
                      color: context.colors.textPrimary.withValues(alpha: 0.08),
                      width: 0.7,
                    ),
                  ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '${index + 1}.',
              style: AppTypography.textMdBold.copyWith(color: context.colors.textPrimary),
            ),
            SizedBox(width: 10.w),
            if (flag.trim().isNotEmpty) ...[
              SizedBox(
                width: 20.w,
                height: 14.h,
                child: FederationFlag(
                  federation: flag,
                  height: 14.h,
                  width: 20.w,
                  borderRadius: BorderRadius.circular(2.br),
                ),
              ),
              SizedBox(width: 10.w),
            ],
            Expanded(
              // The name column is left-aligned so its gesture only covers the
              // glyphs: the empty space after a short name still belongs to the
              // row and opens the game.
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  button: onPlayerTap != null,
                  label:
                      onPlayerTap == null
                          ? null
                          : 'Open performance card for $name',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onPlayerTap,
                    child: pair != null
                        ? ConsultationPairLine(
                            pair: pair,
                            titleStyle: AppTypography.textMdBold.copyWith(
                              color: context.colors.titleAccent,
                            ),
                            nameStyle: AppTypography.textMdBold.copyWith(
                              color: context.colors.textPrimary,
                            ),
                            separatorStyle: AppTypography.textMdBold.copyWith(
                              color: context.colors.textSecondary,
                            ),
                            inlineFlagsFrom: 1,
                            flagWidth: 20.w,
                            flagHeight: 14.h,
                            flagGap: 10.w,
                            flagRadius: BorderRadius.circular(2.br),
                            overflow: TextOverflow.ellipsis,
                          )
                        : RichText(
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      text: TextSpan(
                        children: [
                          if (title != null && title!.isNotEmpty)
                            TextSpan(
                              text: '$title ',
                              style: AppTypography.textMdBold.copyWith(
                                color: context.colors.titleAccent,
                              ),
                            ),
                          TextSpan(
                            text: name,
                            style: AppTypography.textMdBold.copyWith(
                              color: context.colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: 12.w),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  score.toString(),
                  style: AppTypography.textMdMedium.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
                // Always reserve the Elo-change slot so the trailing result
                // badge stays column-aligned when a matchup had no rating swing.
                SizedBox(width: 4.w),
                SizedBox(
                  width: scoreChangeSlotWidth.w,
                  child:
                      (scoreChange != null && scoreChange != 0.0)
                          ? CappedTextScale(
                            child: Text(
                            scoreChange! > 0
                                ? '+${scoreChange!.toStringAsFixed(0)}'
                                : scoreChange!.toStringAsFixed(0),
                            style: AppTypography.textXsMedium.copyWith(
                              color:
                                  scoreChange! > 0 ? context.colors.successStrong : context.colors.danger,
                            ),
                          ),
                          )
                          : null,
                ),
              ],
            ),
            SizedBox(width: 14.w),
            if (isWhite != null && matchScore != null)
              Container(
                width: 28.w,
                height: 28.h,
                decoration: BoxDecoration(
                  color: isWhite! ? Colors.white : Colors.black,
                  shape: BoxShape.circle,
                  border:
                      isWhite!
                          // A white disc on the light card is 1.06:1;
                          // light gives it an edge so it still reads.
                          ? (context.isLightTheme
                              ? Border.all(
                                color: context.colors.textTertiary,
                                width: 1.1,
                              )
                              : null)
                          : Border.all(
                            color: context.colors.textPrimary.withValues(alpha: 0.35),
                            width: 1.1,
                          ),
                ),
                // 28px disc: the 24px line box stays inside it up to 1.15x.
                child: CappedTextScale(
                  maxScale: 1.15,
                  child: Center(
                  child: Text(
                    matchScore!,
                    textAlign: TextAlign.center,
                    style: AppTypography.textMdBold.copyWith(
                      // Score sits on a literal white/black piece-color
                      // circle, so contrast is always inverted from the bg.
                      color: isWhite! ? Colors.black : Colors.white,
                    ),
                  ),
                ),
                ),
              )
            else if (matchScore != null)
              Text(
                matchScore!,
                textAlign: TextAlign.start,
                style: AppTypography.textMdBold.copyWith(color: context.colors.textPrimary),
              ),
          ],
        ),
      ),
    );
  }
}
