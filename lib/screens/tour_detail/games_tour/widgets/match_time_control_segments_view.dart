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
/// segment lifts to near-full ink. Its line box stays compact so the whole
/// scorecard keeps the pre-redesign caption strip's height.
TextStyle _labelStyle(BuildContext context, {required bool emphasized}) =>
    AppTypography.textXsMedium.copyWith(
      fontSize: 12.sp,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
      height: 1.0,
      color: context.textInk(emphasized ? 0.92 : 0.74),
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// Score: the hero of the cell, full ink, bold and tabular.
TextStyle _scoreStyle(BuildContext context) =>
    AppTypography.textSmBold.copyWith(
      fontSize: 13.sp,
      height: 1.0,
      color: context.colors.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// The exact height of the old single-line caption strip (`10.sp` text in
/// [AppTypography.textXsMedium]'s line box). The scorecard must never grow
/// the match header past this.
double matchSegmentStripHeight() =>
    10.sp * (AppTypography.textXsMedium.height ?? 1.6667);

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
/// tempo glyph, clock and score on one baseline, separated by quiet rules.
/// Its height is pinned to [matchSegmentStripHeight] so the header keeps the
/// pre-redesign card height; narrow cells scale down instead of wrapping.
/// The live segment sits one tonal step brighter. [hideScores] (No Spoilers)
/// keeps the clocks and drops the scores.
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
    final radius = BorderRadius.circular(8.br);

    return Semantics(
      container: true,
      label: segments
          .map((segment) => _semanticsLabel(segment, score: !hideScores))
          .join('; '),
      child: ExcludeSemantics(
        child: SizedBox(
          height: matchSegmentStripHeight(),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: fill, borderRadius: radius),
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: edge),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < segments.length; index++) ...[
                  if (index > 0)
                    Container(
                      width: 1,
                      margin: EdgeInsets.symmetric(vertical: 3.sp),
                      color: separator,
                    ),
                  Expanded(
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
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(
          matchTempoIcon(segment.tempo),
          size: 13.ic,
          color: labelStyle.color,
        ),
        SizedBox(width: 3.w),
        Text(segment.label, maxLines: 1, style: labelStyle),
        if (!hideScore) ...[
          SizedBox(width: 4.w),
          Text(matchSegmentScoreLabel(segment), maxLines: 1, style: scoreStyle),
        ],
      ],
    );
    final cell = Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Center(
        child: FittedBox(fit: BoxFit.scaleDown, child: content),
      ),
    );
    if (!isCurrent) return cell;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 1.w, vertical: 1.sp),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _currentCellFill(context),
          borderRadius: BorderRadius.circular(6.br),
        ),
        child: cell,
      ),
    );
  }
}
