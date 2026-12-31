import 'dart:math' as math;

import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart';
import 'package:chessever2/screens/head_to_head/text_measure.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:flutter/material.dart';

/// One line of [VersusSplit]: the score of one kind of game.
class VersusSplitRow {
  const VersusSplitRow({
    required this.id,
    required this.label,
    required this.tally,
    this.every,
    this.pool,
    this.white,
    this.on = false,
    this.onTap,
  });

  final String id;
  final String label;
  final VersusTally tally;

  /// The same games with nothing chosen, [tally] without it. The names are
  /// lined up by these, so a choice does not move them sideways.
  final VersusTally? every;

  /// The time control this is the score of, for its mark.
  final String? pool;

  /// Or the colour the left side had.
  final bool? white;

  /// Whether the score and the games are of these alone.
  final bool on;

  /// Null where there is nothing to choose: these are all their games, or
  /// what else is chosen has left none of them.
  final VoidCallback? onTap;
}

/// The score by time control and by colour, in the bar's own terms: the wins
/// of each side with the draws between them. A tap on a line narrows the
/// score and the games to it, a second tap brings the rest back, and one line
/// of each group can be on at a time.
class VersusSplit extends StatefulWidget {
  const VersusSplit({super.key, required this.groups});

  final List<List<VersusSplitRow>> groups;

  static String _draws(VersusTally tally) => tally.draws == 0
      ? ''
      : ', ${tally.draws} ${tally.draws == 1 ? 'draw' : 'draws'}';

  @override
  State<VersusSplit> createState() => _VersusSplitState();
}

class _VersusSplitState extends State<VersusSplit> {
  final _measured = TextMeasure();

  @override
  void dispose() {
    _measured.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The names start under each other: as wide as the widest of them.
    final groups = widget.groups;
    final style = discoveryType(context, DiscoveryType.label);
    final drawn = DefaultTextStyle.of(context).style.merge(style);
    var words = 0.0;
    for (final row in groups.expand((rows) => rows)) {
      final size = _measured.line(
        '${row.label}${VersusSplit._draws(row.every ?? row.tally)}',
        drawn,
        direction: TextDirection.ltr,
        scaler: MediaQuery.textScalerOf(context),
      );
      words = math.max(words, size.width);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, rows) in groups.indexed) ...[
          if (i > 0) SizedBox(height: 14.h),
          for (final row in rows)
            _Line(row: row, style: style, words: words.ceilToDouble()),
        ],
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.row, required this.style, required this.words});

  final VersusSplitRow row;
  final TextStyle style;
  final double words;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tally = row.tally;
    final tap = row.onTap;
    // The line that is on wears the other theme's ground.
    final ink = row.on ? colors.background : colors.textPrimary;
    final quiet = row.on
        ? colors.background.withValues(alpha: .7)
        : colors.textSecondary;
    Widget wins(int own, int other, TextAlign align) => SizedBox(
      width: 40.w,
      child: Text(
        '$own',
        textAlign: align,
        maxLines: 1,
        style: discoveryType(
          context,
          DiscoveryType.body,
          weight: FontWeight.w700,
          color: own >= other ? ink : quiet,
          tabular: true,
        ),
      ),
    );
    return Semantics(
      button: tap != null,
      selected: tap == null ? null : row.on,
      label:
          '${row.label}: ${tally.aWins} wins, ${tally.draws} draws, '
          '${tally.bWins} losses',
      excludeSemantics: true,
      onTap: tap,
      child: GestureDetector(
        key: ValueKey('versus_split_${row.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: tap == null
            ? null
            : () {
                HapticFeedbackService.selection();
                tap();
              },
        // The gap between two lines belongs to them, so 44 points answer.
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 2.h),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            constraints: BoxConstraints(minHeight: 40.h),
            padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 6.h),
            decoration: BoxDecoration(
              color: row.on
                  ? colors.textPrimary
                  : tap == null
                  ? colors.surfaceRecessed.withValues(alpha: 0)
                  : colors.surfaceRecessed.withValues(alpha: .5),
              borderRadius: BorderRadius.circular(8.br),
            ),
            child: Opacity(
              opacity: tally.games == 0 && !row.on ? .4 : 1,
              child: Row(
                children: [
                  wins(tally.aWins, tally.bWins, TextAlign.left),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: words + 16.ic + 8.w,
                        ),
                        child: Row(
                          children: [
                            _mark(context),
                            SizedBox(width: 8.w),
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text.rich(
                                  TextSpan(
                                    text: row.label,
                                    children: [
                                      TextSpan(
                                        text: VersusSplit._draws(tally),
                                        style: TextStyle(color: quiet),
                                      ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  style: style.copyWith(color: ink),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  wins(tally.bWins, tally.aWins, TextAlign.right),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The owl, the rabbit or the bolt; the colour of the pieces; or shuffled
  /// pieces for Chess960.
  Widget _mark(BuildContext context) {
    final colors = context.colors;
    if (TimeControlGlyph.assetForLabel(row.pool) case final asset?) {
      return TimeControlGlyph(
        asset,
        size: 16.ic,
        onDark: row.on ? context.isLightTheme : null,
      );
    }
    if (row.white case final white?) {
      return SizedBox.square(
        dimension: 16.ic,
        child: Center(
          child: Container(
            width: 13.ic,
            height: 13.ic,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: white ? Colors.white : Colors.black,
              border: Border.all(
                color: row.on ? colors.background : colors.textSecondary,
                width: 1.2,
              ),
            ),
          ),
        ),
      );
    }
    return Icon(
      Icons.shuffle_rounded,
      size: 16.ic,
      color: row.on ? colors.background : colors.textSecondary,
    );
  }
}
