import 'dart:math' as math;

import 'package:chessever2/screens/tour_detail/games_tour/utils/match_score_color.dart';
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

// ---------------------------------------------------------------------------
// The match header's type scale. Three sizes, one family (InterDisplay), all
// figures tabular:
//
//   main score     textSm  14 / w700  (the hero, side colours)
//   segment score  textXs  12 / w700  (one step smaller, same side colours)
//   segment label  textXxs 11 / w500  (secondary ink; icon = cap height)
//
// The strip itself uses only the last two. Desktop and web use the same
// steps.
// ---------------------------------------------------------------------------

const _tabular = [FontFeature.tabularFigures()];

/// The match header's main score: [AppTypography.textSmBold], tabular.
TextStyle matchScoreTextStyle() =>
    AppTypography.textSmBold.copyWith(fontFeatures: _tabular);

/// A segment's score: one step below [matchScoreTextStyle]
/// ([AppTypography.textXsBold]), same weight and tabular figures. Its colour
/// is set per side by [matchScoreColor].
TextStyle matchSegmentScoreTextStyle() =>
    AppTypography.textXsBold.copyWith(height: 1.0, fontFeatures: _tabular);

/// A segment's clock label and its icon: [AppTypography.textXxsMedium] in
/// the secondary ink, one step under the segment score and one over the
/// header's 10 pt date caption.
TextStyle matchSegmentLabelTextStyle(BuildContext context) =>
    AppTypography.textXxsMedium.copyWith(
      height: 1.0,
      letterSpacing: 0,
      color: context.colors.textSecondary,
      fontFeatures: _tabular,
    );

/// One forced line box for the label and the score, so the 11 pt label and
/// the 12 pt score share a baseline in every cell and every divider.
StrutStyle _segmentStrut() => StrutStyle.fromTextStyle(
  matchSegmentScoreTextStyle(),
  forceStrutHeight: true,
);

/// The exact height of the pre-redesign segment caption line (40.6.6): one
/// line of `10.sp` [AppTypography.textXsMedium] text beside `12.sp` icons,
/// measured as the engine lays it out (line metrics round), at the reader's
/// text scale. Each line of the scorecard is this tall, so a strip that fits
/// one line keeps the match header at its pre-redesign height.
double matchSegmentStripHeight(BuildContext context) {
  final painter = TextPainter(
    text: TextSpan(
      text: '5+1',
      style: DefaultTextStyle.of(context).style.merge(
        AppTypography.textXsMedium.copyWith(
          fontSize: 10.sp,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final line = painter.height;
  painter.dispose();
  return math.max(line, 12.sp);
}

/// Horizontal inset inside each segment: the room the live segment's tonal
/// fill needs around its text. The header pulls the strip left by this much
/// so the first icon lines up with the player names.
double matchSegmentInset() => 6.w;

/// Space between a segment's edge and the hairline separator, each side.
double _separatorGap() => 6.w;

double _separatorSlotWidth() => _separatorGap() * 2 + 1;

/// Icon to clock label.
double _iconGap() => 3.w;

/// Clock label to score.
double _scoreGap() => 6.w;

/// The live segment's tonal lift: a faint wash of the text ink, so it reads
/// on the card in both themes without a new hue.
Color _currentSegmentFill(BuildContext context) => context.colors.textPrimary
    .withValues(alpha: context.isLightTheme ? 0.06 : 0.08);

/// The speed icon at the clock label's cap height, standing on its baseline.
/// Material glyphs leave about 2/24 of the box empty below the drawing, so
/// the box is nudged down by that much.
InlineSpan _tempoIconSpan(MatchTempo tempo, TextStyle labelStyle) {
  final size = labelStyle.fontSize!;
  return WidgetSpan(
    alignment: PlaceholderAlignment.aboveBaseline,
    baseline: TextBaseline.alphabetic,
    child: Transform.translate(
      offset: Offset(0, size * 2 / 24),
      child: Icon(matchTempoIcon(tempo), size: size, color: labelStyle.color),
    ),
  );
}

/// Icon and clock label as one run of secondary text.
Widget _segmentLabel(MatchTimeControlSegment segment, TextStyle style) =>
    Text.rich(
      TextSpan(
        children: [
          _tempoIconSpan(segment.tempo, style),
          WidgetSpan(child: SizedBox(width: _iconGap())),
          TextSpan(text: segment.label),
        ],
      ),
      style: style,
      strutStyle: _segmentStrut(),
      maxLines: 1,
      softWrap: false,
    );

/// `a–b` with each side in the main score's colour rule and a neutral dash.
TextSpan _segmentScoreSpan(
  BuildContext context,
  MatchTimeControlSegment segment,
) {
  final dashColor = context.colors.textSecondary;
  return TextSpan(
    children: [
      TextSpan(
        text: formatBroadcastScore(segment.aPoints),
        style: TextStyle(
          color: matchScoreColor(context, segment.aPoints, segment.bPoints),
        ),
      ),
      TextSpan(
        text: '–',
        style: TextStyle(color: dashColor),
      ),
      TextSpan(
        text: formatBroadcastScore(segment.bPoints),
        style: TextStyle(
          color: matchScoreColor(context, segment.bPoints, segment.aPoints),
        ),
      ),
    ],
  );
}

Widget _segmentScore(BuildContext context, MatchTimeControlSegment segment) =>
    Text.rich(
      _segmentScoreSpan(context, segment),
      style: matchSegmentScoreTextStyle(),
      strutStyle: _segmentStrut(),
      maxLines: 1,
      softWrap: false,
    );

/// The natural width of one segment cell, inset included, rounded up. It
/// only decides whether the strip fits one line and sizes the wrapped
/// columns; a cell is never narrower than its content.
double _segmentCellWidth(
  BuildContext context,
  MatchTimeControlSegment segment, {
  required bool showScore,
}) {
  final scaler = MediaQuery.textScalerOf(context);
  // Text merges its style over the ambient one; measure the same way.
  final ambient = DefaultTextStyle.of(context).style;
  double measure(InlineSpan span) {
    final painter = TextPainter(
      text: TextSpan(style: ambient, children: [span]),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  final labelStyle = matchSegmentLabelTextStyle(context);
  var width =
      labelStyle.fontSize! +
      _iconGap() +
      measure(TextSpan(text: segment.label, style: labelStyle));
  if (showScore) {
    width +=
        _scoreGap() +
        measure(
          TextSpan(
            style: matchSegmentScoreTextStyle(),
            children: [_segmentScoreSpan(context, segment)],
          ),
        );
  }
  return (width + matchSegmentInset() * 2).ceilToDouble() + 1;
}

/// The divider above a match's run of games at one time control, in the
/// match's game list: the scorecard's icon and clock on the left, a quiet
/// leader, the segment's score in the scorecard's figures and side colours
/// on the right. [hideScore] (No Spoilers) keeps the clock and drops the
/// score.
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
    final labelStyle = matchSegmentLabelTextStyle(context);
    final showScore = !hideScore && segment.finishedGames > 0;
    return Semantics(
      container: true,
      label: _semanticsLabel(segment, score: showScore),
      child: ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.sp, 4.sp, 4.sp, 10.sp),
          child: Row(
            children: [
              _segmentLabel(segment, labelStyle),
              SizedBox(width: 8.w),
              Expanded(
                child: SizedBox(
                  height: 1,
                  child: ColoredBox(color: context.colors.divider),
                ),
              ),
              if (showScore) ...[
                SizedBox(width: 8.w),
                _segmentScore(context, segment),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A match header's segment scorecard: each time control as icon, clock and
/// score on one baseline, separated by hairlines with room on both sides. No
/// container; only the live segment carries a faint tonal fill. Each line is
/// [matchSegmentStripHeight] tall, so a line that fits keeps the
/// pre-redesign header height. When the segments do not fit one line they
/// wrap into equal columns instead of shrinking. [hideScores] (No Spoilers)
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
    final currentIndex = _currentSegmentIndex(segments);
    final widths = [
      for (final segment in segments)
        _segmentCellWidth(context, segment, showScore: !hideScores),
    ];
    final separator = _separatorSlotWidth();
    final lineHeight = matchSegmentStripHeight(context);

    Widget cell(int index, {double? width}) => _MatchSegmentCell(
      key: ValueKey('match-segment-cell-${segments[index].timeControl}'),
      segment: segments[index],
      hideScore: hideScores,
      isCurrent: index == currentIndex,
      width: width ?? widths[index],
      height: lineHeight,
    );

    Widget line(List<int> indexes, {double? width}) => SizedBox(
      height: lineHeight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (position, index) in indexes.indexed) ...[
            if (position > 0) _SegmentSeparator(width: separator),
            cell(index, width: width),
          ],
        ],
      ),
    );

    return Semantics(
      container: true,
      label: segments
          .map((segment) => _semanticsLabel(segment, score: !hideScores))
          .join('; '),
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final available = constraints.maxWidth;
            final total =
                widths.fold<double>(0, (sum, width) => sum + width) +
                separator * (segments.length - 1);
            final all = [for (var i = 0; i < segments.length; i++) i];
            if (!available.isFinite || total <= available) {
              return Align(alignment: Alignment.centerLeft, child: line(all));
            }
            // Wrap evenly: equal columns, as many lines as it takes, the
            // segments split as evenly as the lines allow.
            final column = widths.reduce(math.max);
            final fits = ((available + separator) / (column + separator))
                .floor()
                .clamp(1, segments.length);
            final lines = (segments.length / fits).ceil();
            final perLine = (segments.length / lines).ceil();
            final runs = [
              for (var start = 0; start < segments.length; start += perLine)
                all.sublist(start, math.min(start + perLine, segments.length)),
            ];
            Widget wrapped = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (position, run) in runs.indexed) ...[
                  if (position > 0) SizedBox(height: 4.h),
                  line(run, width: column),
                ],
              ],
            );
            if (column > available) {
              // Only a single cell wider than the header is left; scale it
              // rather than clip it.
              wrapped = FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: wrapped,
              );
            }
            return Align(alignment: Alignment.centerLeft, child: wrapped);
          },
        ),
      ),
    );
  }
}

class _SegmentSeparator extends StatelessWidget {
  const _SegmentSeparator({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Center(
        child: Container(
          width: 1,
          height: matchSegmentLabelTextStyle(context).fontSize,
          color: context.colors.divider,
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
    required this.width,
    required this.height,
  });

  final MatchTimeControlSegment segment;
  final bool hideScore;
  final bool isCurrent;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minWidth: width),
      height: height,
      padding: EdgeInsets.symmetric(horizontal: matchSegmentInset()),
      alignment: Alignment.centerLeft,
      decoration: isCurrent
          ? BoxDecoration(
              color: _currentSegmentFill(context),
              borderRadius: BorderRadius.circular(6.br),
            )
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _segmentLabel(segment, matchSegmentLabelTextStyle(context)),
          if (!hideScore) ...[
            SizedBox(width: _scoreGap()),
            _segmentScore(context, segment),
          ],
        ],
      ),
    );
  }
}
