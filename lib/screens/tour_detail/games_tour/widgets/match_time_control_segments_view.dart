import 'dart:math' as math;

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
    '${score ? ', ${matchSegmentScoreLabel(segment)}' : ''}';

/// The last segment with a game still in play, or -1 when the match is done.
int _currentSegmentIndex(List<MatchTimeControlSegment> segments) {
  for (var index = segments.length - 1; index >= 0; index--) {
    if (segments[index].finishedGames < segments[index].gameCount) {
      return index;
    }
  }
  return -1;
}

/// Clock label: readable, tabular, quiet next to the score. The current
/// segment lifts to near-full ink.
TextStyle _labelStyle(BuildContext context, {required bool emphasized}) =>
    AppTypography.textXsMedium.copyWith(
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
      height: 1.2,
      color: context.textInk(emphasized ? 0.92 : 0.72),
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// Score: the hero of the cell, full ink, bold and tabular.
TextStyle _scoreStyle(BuildContext context) =>
    AppTypography.textSmBold.copyWith(
      height: 1.15,
      color: context.colors.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// One quiet tonal surface for the whole scorecard. Dark uses the app's
/// recessed surface; light blends the recessed and paper tones so the strip
/// sits on the card without becoming a grey slab.
Color _scorecardFill(BuildContext context) {
  final colors = context.colors;
  if (context.isLightTheme) {
    return Color.lerp(colors.surfaceRecessed, colors.surface, 0.58)!;
  }
  return colors.surfaceRecessed;
}

/// The live segment's cell, one tonal step brighter than the scorecard.
Color _currentCellFill(BuildContext context) {
  final base = _scorecardFill(context);
  if (context.isLightTheme) {
    return Color.lerp(base, Colors.white, 0.62)!;
  }
  return Color.lerp(base, Colors.white, 0.06)!;
}

Color _scorecardEdge(BuildContext context) {
  final colors = context.colors;
  if (context.isLightTheme) return colors.divider;
  return Color.lerp(_scorecardFill(context), colors.divider, 0.75)!;
}

/// The divider above a match's run of games at one time control, in the
/// match's game list: the speed icon and clock on the left, a quiet leader,
/// the segment's score on the right in the scorecard's bold figures.
/// [hideScore] (No Spoilers) keeps the clock and drops the score.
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
    final labelStyle = _labelStyle(context, emphasized: false);
    final scoreStyle = _scoreStyle(context);
    final showScore = !hideScore && segment.finishedGames > 0;
    return Semantics(
      container: true,
      label: _semanticsLabel(segment, score: showScore),
      child: ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.sp, 4.sp, 4.sp, 10.sp),
          child: Row(
            children: [
              Icon(
                matchTempoIcon(segment.tempo),
                size: 14.ic,
                color: labelStyle.color,
              ),
              SizedBox(width: 4.w),
              Text(segment.label, maxLines: 1, style: labelStyle),
              SizedBox(width: 8.w),
              Expanded(
                child: SizedBox(
                  height: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.colors.divider,
                      borderRadius: BorderRadius.circular(0.5),
                    ),
                  ),
                ),
              ),
              if (showScore) ...[
                SizedBox(width: 8.w),
                Text(
                  matchSegmentScoreLabel(segment),
                  maxLines: 1,
                  style: scoreStyle,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A match header's segment scorecard: one equal cell per time control,
/// clock label above, score below in strong tabular figures, separated by
/// quiet rules. The live segment sits one tonal step brighter. On a narrow
/// width the cells wrap into rows of equal columns. [hideScores] (No
/// Spoilers) keeps the clocks and drops the scores.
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
    if (segments.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    final fill = _scorecardFill(context);
    final edge = _scorecardEdge(context);
    final separator = colors.divider;
    final currentIndex = _currentSegmentIndex(segments);

    return Semantics(
      container: true,
      label: segments
          .map((segment) => _semanticsLabel(segment, score: !hideScores))
          .join('; '),
      child: ExcludeSemantics(
        child: Container(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(10.br),
            border: Border.all(color: edge),
          ),
          padding: EdgeInsets.all(3.sp),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = constraints.maxWidth;
              final minCell = 78.w;
              final columns = maxWidth.isFinite && minCell > 0
                  ? math.max(
                      1,
                      math.min(segments.length, (maxWidth / minCell).floor()),
                    )
                  : segments.length;
              final separatorWidth = 1.0;
              final cellWidth = maxWidth.isFinite
                  ? (maxWidth - separatorWidth * (columns - 1)) / columns
                  : minCell;
              final rows = <Widget>[];
              for (var start = 0; start < segments.length; start += columns) {
                final end = math.min(start + columns, segments.length);
                if (rows.isNotEmpty) {
                  rows.add(
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6.w),
                      child: SizedBox(
                        height: 1,
                        child: ColoredBox(color: separator),
                      ),
                    ),
                  );
                }
                rows.add(
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var index = start; index < end; index++) ...[
                          if (index > start)
                            Container(
                              width: separatorWidth,
                              margin: EdgeInsets.symmetric(vertical: 6.sp),
                              color: separator,
                            ),
                          SizedBox(
                            width: cellWidth,
                            child: _MatchSegmentCell(
                              key: ValueKey(
                                'match-segment-cell-${segments[index].timeControl}',
                              ),
                              segment: segments[index],
                              hideScore: hideScores,
                              isCurrent: index == currentIndex,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }
              return Column(mainAxisSize: MainAxisSize.min, children: rows);
            },
          ),
        ),
      ),
    );
  }
}

class _MatchSegmentCell extends StatelessWidget {
  const _MatchSegmentCell({
    super.key,
    required this.segment,
    required this.hideScore,
    required this.isCurrent,
  });

  final MatchTimeControlSegment segment;
  final bool hideScore;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final labelStyle = _labelStyle(context, emphasized: isCurrent);
    final scoreStyle = _scoreStyle(context);
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 6.sp),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                matchTempoIcon(segment.tempo),
                size: 14.ic,
                color: labelStyle.color,
              ),
              SizedBox(width: 3.w),
              Flexible(
                child: Text(
                  segment.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                ),
              ),
            ],
          ),
          if (!hideScore) ...[
            SizedBox(height: 2.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                matchSegmentScoreLabel(segment),
                maxLines: 1,
                style: scoreStyle,
              ),
            ),
          ],
        ],
      ),
    );
    if (!isCurrent) return content;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _currentCellFill(context),
        borderRadius: BorderRadius.circular(7.br),
      ),
      child: content,
    );
  }
}
