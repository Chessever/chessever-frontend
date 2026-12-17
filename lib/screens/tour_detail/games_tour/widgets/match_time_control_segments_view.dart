import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/match_time_control_segments.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// The icon of a segment's speed, from the app's time-control vocabulary
/// (the Gamebase filter): a bolt for blitz, a timer for rapid, an hourglass
/// for classical, and the rocket broadcasts use for bullet. Desktop draws
/// the same icons.
IconData matchTempoIcon(MatchTempo tempo) => switch (tempo) {
  MatchTempo.bullet => Icons.rocket_launch_rounded,
  MatchTempo.blitz => Icons.bolt_rounded,
  MatchTempo.rapid => Icons.timer_outlined,
  MatchTempo.classical => Icons.hourglass_top_rounded,
};

/// `3–5`, side A first, halves as `2.5` (the match header's notation).
String matchSegmentScoreLabel(MatchTimeControlSegment segment) =>
    '${formatBroadcastScore(segment.aPoints)}–'
    '${formatBroadcastScore(segment.bPoints)}';

String _semanticsLabel(
  MatchTimeControlSegment segment, {
  required bool score,
}) =>
    '${segment.label}, games ${segment.firstGame} to ${segment.lastGame}'
    '${score && segment.finishedGames > 0 ? ', ${matchSegmentScoreLabel(segment)}' : ''}';

TextStyle _labelStyle(BuildContext context) =>
    AppTypography.textXsMedium.copyWith(
      fontSize: 10.sp,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      color: context.textInk(0.45),
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// The divider above a match's run of games at one time control, in the
/// match's game list: the speed icon and clock on the left, a hairline, the
/// segment's score on the right. Muted, a quiet sub-heading under the match
/// header. [hideScore] (No Spoilers) keeps the clock and drops the score.
class MatchSegmentDivider extends StatelessWidget {
  const MatchSegmentDivider({
    super.key,
    required this.segment,
    this.hideScore = false,
  });

  final MatchTimeControlSegment segment;
  final bool hideScore;

  @override
  Widget build(BuildContext context) {
    final style = _labelStyle(context);
    final showScore = !hideScore && segment.finishedGames > 0;
    return Semantics(
      container: true,
      label: _semanticsLabel(segment, score: !hideScore),
      child: ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.sp, 2.sp, 4.sp, 8.sp),
          child: Row(
            children: [
              Icon(
                matchTempoIcon(segment.tempo),
                size: 12.sp,
                color: style.color,
              ),
              SizedBox(width: 3.w),
              Text(segment.label, maxLines: 1, style: style),
              SizedBox(width: 8.w),
              Expanded(
                child: SizedBox(
                  height: 0.5,
                  child: ColoredBox(color: context.colors.divider),
                ),
              ),
              if (showScore) ...[
                SizedBox(width: 8.w),
                Text(
                  matchSegmentScoreLabel(segment),
                  maxLines: 1,
                  style: style,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A match header's segment line: `⚡5+1 3–4  ⚡3+1 3–5  🚀1+1 2.5–4.5`,
/// side A's score first. Wraps under itself on a narrow header.
class MatchSegmentStrip extends StatelessWidget {
  const MatchSegmentStrip({
    super.key,
    required this.segments,
    this.hideScores = false,
  });

  final List<MatchTimeControlSegment> segments;

  /// No Spoilers: the clocks stay, the scores go.
  final bool hideScores;

  @override
  Widget build(BuildContext context) {
    final style = _labelStyle(context);
    final scoreStyle = style.copyWith(color: context.colors.textPrimaryMuted);
    return Semantics(
      container: true,
      label: segments
          .map((segment) => _semanticsLabel(segment, score: !hideScores))
          .join('; '),
      child: ExcludeSemantics(
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12.w,
          runSpacing: 2.h,
          children: [
            for (final segment in segments)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    matchTempoIcon(segment.tempo),
                    size: 12.sp,
                    color: style.color,
                  ),
                  SizedBox(width: 2.w),
                  Text(segment.label, maxLines: 1, style: style),
                  if (!hideScores && segment.finishedGames > 0) ...[
                    SizedBox(width: 5.w),
                    Text(
                      matchSegmentScoreLabel(segment),
                      maxLines: 1,
                      style: scoreStyle,
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}
