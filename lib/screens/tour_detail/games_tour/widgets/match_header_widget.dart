import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/match_time_controls.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/match_time_control_segments_view.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';

import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Widget to display a match header in knockout tournaments
/// Shows player names, current score, and match status
class MatchHeader extends ConsumerWidget {
  final MatchHeaderModel match;
  final bool isExpanded;
  final VoidCallback? onToggle;

  /// Suppresses the aggregate match score when the event runs with No
  /// Spoilers on. The individual game results are already hidden there, and
  /// the running score gives the outcome away just as plainly.
  final bool hideScores;

  const MatchHeader({
    super.key,
    required this.match,
    this.isExpanded = true,
    this.onToggle,
    this.hideScores = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player1Card = _matchPlayerCard(match, match.player1);
    final player2Card = _matchPlayerCard(match, match.player2);
    final player1Flag = _playerFlag(player1Card);
    final player2Flag = _playerFlag(player2Card);
    final setScores = match.setScores;
    // A match that changes clocks (SCC: 5+1, 3+1, 1+1): one quiet line of
    // its segments. Empty for every other match: no extra line.
    final timeControlSegments = watchMatchTimeControlSegments(ref, match);

    return Container(
      margin: EdgeInsets.zero,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12.br),
        boxShadow: [
          BoxShadow(
            color: context.isLightTheme
                ? context.colors.shadow
                : Colors.black.withValues(alpha: 0.08),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(12.br),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 14.sp),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(12.br),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    // Rail height follows the pairing, not a magic 48.h.
                    // A fixed bar in a centered Row sank once the timestamp
                    // made the column taller than the two name rows.
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _MatchStatusRail(color: _getStatusColor(context)),
                          SizedBox(width: 12.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          if (player1Flag != null) ...[
                                            player1Flag,
                                            SizedBox(width: 6.w),
                                          ],
                                          Expanded(
                                            child: Text(
                                              match.player1,
                                              style: AppTypography.textSmMedium
                                                  .copyWith(
                                                    color:
                                                        context
                                                            .colors
                                                            .textPrimary,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!hideScores && setScores == null) ...[
                                      SizedBox(width: 8.w),
                                      Text(
                                        '${match.player1Score}',
                                        style: AppTypography.textSmMedium
                                            .copyWith(
                                              color: _matchScoreColor(
                                                context,
                                                match.player1Score,
                                                match.player2Score,
                                              ),
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                                SizedBox(height: 6.h),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          if (player2Flag != null) ...[
                                            player2Flag,
                                            SizedBox(width: 6.w),
                                          ],
                                          Expanded(
                                            child: Text(
                                              match.player2,
                                              style: AppTypography.textSmMedium
                                                  .copyWith(
                                                    color:
                                                        context
                                                            .colors
                                                            .textPrimary,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!hideScores && setScores == null) ...[
                                      SizedBox(width: 8.w),
                                      Text(
                                        '${match.player2Score}',
                                        style: AppTypography.textSmMedium
                                            .copyWith(
                                              color: _matchScoreColor(
                                                context,
                                                match.player2Score,
                                                match.player1Score,
                                              ),
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (onToggle != null) ...[
                    SizedBox(width: 8.w),
                    Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: context.textInk(0.5),
                      size: 20.sp,
                    ),
                  ],
                ],
              ),
              if (!hideScores && setScores != null && setScores.isNotEmpty) ...[
                SizedBox(height: 8.h),
                Padding(
                  padding: EdgeInsets.only(left: 3.w + 12.w),
                  child: Wrap(
                    spacing: 12.w,
                    runSpacing: 4.h,
                    children: [
                      for (final set in setScores)
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: '${set.label} '),
                              TextSpan(
                                text: formatBroadcastScore(set.player1Score),
                                style: TextStyle(
                                  color: _matchScoreColor(
                                    context,
                                    set.player1Score,
                                    set.player2Score,
                                  ),
                                ),
                              ),
                              const TextSpan(text: '–'),
                              TextSpan(
                                text: formatBroadcastScore(set.player2Score),
                                style: TextStyle(
                                  color: _matchScoreColor(
                                    context,
                                    set.player2Score,
                                    set.player1Score,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          style: AppTypography.textXsMedium.copyWith(
                            color: context.colors.textPrimary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (timeControlSegments.isNotEmpty) ...[
                SizedBox(height: 10.h),
                Padding(
                  padding: EdgeInsets.only(left: 3.w + 12.w),
                  child: MatchSegmentStrip(
                    segments: timeControlSegments,
                    hideScores: hideScores,
                  ),
                ),
              ],
              if (match.playedAt != null) ...[
                SizedBox(height: timeControlSegments.isNotEmpty ? 8.h : 6.h),
                Padding(
                  padding: EdgeInsets.only(left: 3.w + 12.w),
                  child: Text(
                    TimeUtils.formatRoundDateTime(match.playedAt),
                    style: AppTypography.textXsRegular.copyWith(
                      color: context.textInk(0.45),
                      fontSize: 10.sp,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Color _getStatusColor(BuildContext context) {
    if (match.isComplete) {
      // Half the paper ink is 2.4:1; light holds the rail at 3.2:1.
      return context.colors.accentText.withValues(
        alpha: context.isLightTheme ? 0.65 : 0.5,
      );
    }

    // Check if there are any ongoing games. In match play a 0-move shell is
    // not being played, so a match that has not started stays unlit.
    if (match.hasLiveGame) {
      return context.colors.accentText;
    }

    // Matches with all games finished (draws) or scheduled
    return context.colors.textPrimary.withValues(alpha: 0.25);
  }
}

/// Simplified match header for compact display
class CompactMatchHeader extends ConsumerWidget {
  final MatchHeaderModel match;

  const CompactMatchHeader({super.key, required this.match});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player1Card = _matchPlayerCard(match, match.player1);
    final player2Card = _matchPlayerCard(match, match.player2);
    final player1Flag = _playerFlag(player1Card);
    final player2Flag = _playerFlag(player2Card);

    return Container(
      margin: EdgeInsets.zero,
      padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 10.sp),
      decoration: BoxDecoration(
        color: context.colors.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10.br),
      ),
      child: Row(
        children: [
          Container(
            width: 3.w,
            height: 20.h,
            decoration: BoxDecoration(
              color:
                  match.isComplete
                      ? (context.isLightTheme
                          ? context.colors.success
                          : Colors.green)
                      : context.colors.accentText,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Row(
              children: [
                if (player1Flag != null) ...[player1Flag, SizedBox(width: 4.w)],
                Flexible(
                  child: Text(
                    match.player1,
                    style: AppTypography.textXsMedium.copyWith(
                      color: context.colors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SizedBox(width: 6.w),
                Text(
                  'vs',
                  style: AppTypography.textXsMedium.copyWith(
                    color: context.textInk(0.6),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(width: 6.w),
                if (player2Flag != null) ...[player2Flag, SizedBox(width: 4.w)],
                Flexible(
                  child: Text(
                    match.player2,
                    style: AppTypography.textXsMedium.copyWith(
                      color: context.colors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          Text(
            match.scoreDisplay,
            style: AppTypography.textXsMedium.copyWith(
              color: context.colors.accentText,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pairing spine: stretches to the two name rows. No fixed height — a
/// magic `48.h` is what made the live rail sit low once a timestamp
/// appeared under the names.
class _MatchStatusRail extends StatelessWidget {
  const _MatchStatusRail({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 3.w,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(1.5),
      ),
    );
  }
}

PlayerCard? _matchPlayerCard(MatchHeaderModel match, String playerName) {
  for (final game in match.games) {
    final white = game.whitePlayer;
    if (white.name == playerName) return white;

    final black = game.blackPlayer;
    if (black.name == playerName) return black;
  }
  return null;
}

/// Reads a knockout match score the way the pairing does: whoever is ahead
/// carries the brand ink, whoever trails carries the danger ink, and a level
/// match stays neutral so a tie never looks like a result.
///
/// Both tokens are the historic cyan / red in dark. In light they deepen for
/// paper (`accentText` 6.78:1, `danger` 5.17:1 on the card surface), where
/// raw brand cyan only reaches 2.29:1.
Color _matchScoreColor(
  BuildContext context,
  double score,
  double opponentScore,
) {
  if (score == opponentScore) return context.colors.textPrimary;

  return score > opponentScore
      ? context.colors.accentText
      : context.colors.danger;
}

Widget? _playerFlag(PlayerCard? player) {
  if (player == null) return null;

  final federationForFlag =
      player.countryCode.trim().isNotEmpty
          ? player.countryCode.trim()
          : player.federation.trim();

  if (!FederationFlag.hasVisibleFlag(federationForFlag)) return null;

  return FederationFlag(
    federation: federationForFlag,
    height: 12.h,
    width: 16.w,
    borderRadius: BorderRadius.circular(2.br),
  );
}
