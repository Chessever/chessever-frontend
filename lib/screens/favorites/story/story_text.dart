import 'dart:math' as math;

import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// "5:02 AM", or "05:02" on a phone set to 24 hours. The two halves never end
/// up on two lines.
String storyClock(BuildContext context, DateTime at) => DateFormat(
  MediaQuery.alwaysUse24HourFormatOf(context) ? 'HH:mm' : 'h:mm\u00A0a',
).format(at);

/// "Plays again at 5:02 AM", "Plays again on Friday", "Plays again January 4".
/// Null once that time has come.
String? storyNextRound(BuildContext context, DateTime? next, DateTime now) {
  if (next == null || !next.isAfter(now)) return null;
  final days = DateTime.utc(
    next.year,
    next.month,
    next.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  if (next.difference(now).inHours < 20) {
    return 'Plays again at ${storyClock(context, next)}';
  }
  return days < 7
      ? 'Plays again on ${DateFormat('EEEE').format(next)}'
      : 'Plays again ${storyDate(next, now)}';
}

/// The quiet line under a player's news.
String? storyDetail(BuildContext context, FavoriteStory story, DateTime now) =>
    story.line.saysNextRound
    ? storyNextRound(context, story.nextRound, now)
    : story.line.detail;

/// The flag, the first name, and the last name in bold under it.
class StoryName extends StatelessWidget {
  const StoryName({
    super.key,
    required this.player,
    this.size = 15,
    this.color,
    this.quiet,
    this.after,
    this.lastOnly = false,
  });

  final StoryPlayer player;

  /// On a small card.
  final bool lastOnly;
  final double size;
  final Color? color;
  final Color? quiet;

  /// Set right after the last name.
  final Widget? after;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final oneLine = lastOnly || player.first.isEmpty;
    final flag = FederationFlag.hasVisibleFlag(player.federation)
        ? Padding(
            padding: EdgeInsets.only(right: 6.sp),
            child: FederationFlag(
              federation: player.federation,
              width: 18.sp,
              height: 13.sp,
              borderRadius: BorderRadius.circular(2.br),
            ),
          )
        : null;
    final bold = AppTypography.textSmBold.copyWith(
      fontSize: size.f,
      height: 19 / 15,
      letterSpacing: 0,
      color: color ?? colors.textPrimary,
    );
    final last = Row(
      children: [
        if (oneLine) ?flag,
        Flexible(
          child: SnugText(player.last, style: bold, maxLines: 2, minScale: .8),
        ),
        ?after,
      ],
    );
    if (oneLine) return last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            ?flag,
            Flexible(
              child: SnugText(
                player.first,
                style: bold.copyWith(
                  fontWeight: FontWeight.w400,
                  color: quiet ?? colors.textPrimary.withValues(alpha: .7),
                ),
                minScale: .7,
              ),
            ),
          ],
        ),
        last,
      ],
    );
  }
}

/// [style] as a [Text] here draws it, for measuring: the page's own spacing
/// and the phone's bold text count too.
TextStyle drawnTextStyle(BuildContext context, TextStyle style) {
  final drawn = DefaultTextStyle.of(context).style.merge(style);
  return MediaQuery.boldTextOf(context)
      ? drawn.copyWith(fontWeight: FontWeight.bold)
      : drawn;
}

/// Text that is never cut: it takes its lines at full size when it can, and
/// gets a little smaller when it cannot. No word is ever broken in two, and
/// with [balance] the lines come out about equally long.
class SnugText extends StatelessWidget {
  const SnugText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 1,
    this.minScale = .7,
    this.balance = false,
  });

  final String text;
  final TextStyle style;
  final int maxLines;
  final double minScale;
  final bool balance;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final style = drawnTextStyle(context, this.style);
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.hasBoundedWidth) {
          return Text(text, style: style, maxLines: maxLines);
        }
        final painter = TextPainter(
          textDirection: direction,
          textScaler: scaler,
        );
        TextStyle sized(double scale) =>
            style.copyWith(fontSize: style.fontSize! * scale);
        double widestWord(TextStyle style) => [
          for (final word in text.split(' '))
            (painter
                  ..text = TextSpan(text: word, style: style)
                  ..layout())
                .width,
        ].fold(0, math.max);
        ({int lines, double height, double width}) lay(
          TextStyle style,
          double width,
        ) {
          painter
            ..text = TextSpan(text: text, style: style)
            ..layout(maxWidth: width);
          return (
            lines: painter.computeLineMetrics().length,
            height: painter.height,
            width: painter.width,
          );
        }

        var scale = 1.0;
        var chosen = style;
        var word = widestWord(chosen);
        var laid = lay(chosen, box.maxWidth);
        // Smaller than [minScale] only to keep a word whole.
        while ((scale > minScale &&
                (laid.lines > maxLines || laid.height > box.maxHeight)) ||
            (scale > .5 && word > box.maxWidth)) {
          scale -= .05;
          chosen = sized(scale);
          word = widestWord(chosen);
          laid = lay(chosen, box.maxWidth);
        }
        var width = box.maxWidth;
        if (balance && laid.lines > 1) {
          var low = word;
          var high = box.maxWidth;
          while (high - low > 2) {
            final middle = (low + high) / 2;
            if (lay(chosen, middle).lines > laid.lines) {
              low = middle;
            } else {
              high = middle;
            }
          }
          width = math.min(box.maxWidth, high + 1);
        }
        painter.dispose();
        final child = Text(
          text,
          style: chosen,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
        );
        return balance ? SizedBox(width: width, child: child) : child;
      },
    );
  }
}
