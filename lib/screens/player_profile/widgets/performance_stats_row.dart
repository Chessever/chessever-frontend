import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// Row displaying performance statistics: Performance rating, Score, and Rating diff.
class PerformanceStatsRow extends StatelessWidget {
  const PerformanceStatsRow({
    super.key,
    this.performanceRating,
    this.score,
    this.totalGames,
    this.ratingDiff,
  });

  final int? performanceRating;
  final double? score;
  final int? totalGames;
  final int? ratingDiff;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 14.sp),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12.br),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildStatItem(
            context,
            label: 'Performance',
            value: _formatRatingValue(performanceRating),
          ),

          // Score - always show, "-" when no data
          _buildStatItem(
            context,
            label: 'Score',
            value: (score != null && totalGames != null)
                ? _formatScore(score!, totalGames!)
                : '-',
          ),

          _buildStatItem(
            context,
            label: 'Rating',
            value: _formatRatingValue(ratingDiff, signed: true),
            valueColor: ratingDiff == null
                ? null
                : ratingDiff! >= 0
                ? context.colors.successStrong
                : context.colors.danger,
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(
    BuildContext context, {
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppTypography.textXsMedium.copyWith(
            color: context.colors.textPrimaryMuted,
          ),
        ),
        SizedBox(height: 4.h),
        Text(
          value,
          style: AppTypography.textLgBold.copyWith(
            color: valueColor ?? context.colors.textPrimary,
          ),
        ),
      ],
    );
  }

  String _formatRatingValue(int? value, {bool signed = false}) {
    if (value == null) return '-';
    final sign = signed && value >= 0 ? '+' : '';
    return '$sign$value';
  }

  String _formatScore(double score, int totalGames) {
    // Format score as "2.5/3" or "2/3"
    final scoreStr = score == score.truncate()
        ? score.truncate().toString()
        : score.toString();
    return '$scoreStr/$totalGames';
  }
}
