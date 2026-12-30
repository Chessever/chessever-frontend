import 'dart:collection';
import 'dart:math' as math;

import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat, Intl;

final Map<String, DateFormat> _storyTextDateFormats = {};

DateFormat _cachedStoryDateFormat(String pattern) {
  final locale = Intl.defaultLocale ?? '';
  return _storyTextDateFormats.putIfAbsent(
    '$locale|$pattern',
    () => DateFormat(pattern),
  );
}

/// "5:02 AM", or "05:02" on a phone set to 24 hours. The two halves never end
/// up on two lines.
String storyClock(BuildContext context, DateTime at) => _cachedStoryDateFormat(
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
      ? 'Plays again on ${_cachedStoryDateFormat('EEEE').format(next)}'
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

/// Bounded LRU cache for [SnugText] shaping outcomes so scrolling cards in and
/// out of view does not re-run synchronous [TextPainter.layout] loops.
const int _kSnugCacheMaxEntries = 256;
final LinkedHashMap<_SnugCacheKey, ({double scale, double? width})>
_snugLayoutCache = LinkedHashMap();

@immutable
class _SnugCacheKey {
  const _SnugCacheKey({
    required this.text,
    required this.fontSize,
    required this.fontWeight,
    required this.fontFamily,
    required this.fontStyle,
    required this.height,
    required this.letterSpacing,
    required this.wordSpacing,
    required this.scaler,
    required this.direction,
    required this.maxLines,
    required this.minScale,
    required this.balance,
    required this.maxWidth,
    required this.maxHeight,
  });

  final String text;
  final double fontSize;
  final FontWeight? fontWeight;
  final String? fontFamily;
  final FontStyle? fontStyle;
  final double? height;
  final double? letterSpacing;
  final double? wordSpacing;
  final TextScaler scaler;
  final TextDirection direction;
  final int maxLines;
  final double minScale;
  final bool balance;
  final int maxWidth;
  final int maxHeight;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _SnugCacheKey &&
        other.text == text &&
        other.fontSize == fontSize &&
        other.fontWeight == fontWeight &&
        other.fontFamily == fontFamily &&
        other.fontStyle == fontStyle &&
        other.height == height &&
        other.letterSpacing == letterSpacing &&
        other.wordSpacing == wordSpacing &&
        other.scaler == scaler &&
        other.direction == direction &&
        other.maxLines == maxLines &&
        other.minScale == minScale &&
        other.balance == balance &&
        other.maxWidth == maxWidth &&
        other.maxHeight == maxHeight;
  }

  @override
  int get hashCode => Object.hash(
    text,
    fontSize,
    fontWeight,
    fontFamily,
    fontStyle,
    height,
    letterSpacing,
    wordSpacing,
    scaler,
    direction,
    maxLines,
    minScale,
    balance,
    maxWidth,
    maxHeight,
  );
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

  Widget _buildFittedText(
    TextStyle baseStyle,
    double scale,
    double? balancedWidth,
    double boxMaxWidth,
  ) {
    final chosen = scale == 1.0
        ? baseStyle
        : baseStyle.copyWith(fontSize: baseStyle.fontSize! * scale);
    final child = Text(
      text,
      style: chosen,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
    if (!balance) return child;
    final width = balancedWidth == null
        ? boxMaxWidth
        : math.min(boxMaxWidth, balancedWidth);
    return SizedBox(width: width, child: child);
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final style = drawnTextStyle(context, this.style);
    final baseFontSize = style.fontSize;
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.hasBoundedWidth || baseFontSize == null || text.isEmpty) {
          return Text(
            text,
            style: style,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
          );
        }

        final maxWidthKey = box.maxWidth.floor();
        final maxHeightKey = box.maxHeight.isFinite
            ? box.maxHeight.floor()
            : -1;
        final key = _SnugCacheKey(
          text: text,
          fontSize: baseFontSize,
          fontWeight: style.fontWeight,
          fontFamily: style.fontFamily,
          fontStyle: style.fontStyle,
          height: style.height,
          letterSpacing: style.letterSpacing,
          wordSpacing: style.wordSpacing,
          scaler: scaler,
          direction: direction,
          maxLines: maxLines,
          minScale: minScale,
          balance: balance,
          maxWidth: maxWidthKey,
          maxHeight: maxHeightKey,
        );

        final cached = _snugLayoutCache.remove(key);
        if (cached != null) {
          _snugLayoutCache[key] = cached;
          return _buildFittedText(
            style,
            cached.scale,
            cached.width,
            box.maxWidth,
          );
        }

        final measureMaxWidth = maxWidthKey.toDouble();
        final measureMaxHeight = maxHeightKey < 0
            ? double.infinity
            : maxHeightKey.toDouble();

        final painter = TextPainter(
          textDirection: direction,
          textScaler: scaler,
        );
        TextStyle sized(double scale) =>
            style.copyWith(fontSize: baseFontSize * scale);
        ({int lines, double height, double width}) lay(
          TextStyle s,
          double width,
        ) {
          painter
            ..text = TextSpan(text: text, style: s)
            ..layout(maxWidth: width);
          return (
            lines: painter.computeLineMetrics().length,
            height: painter.height,
            width: painter.width,
          );
        }

        var scale = 1.0;
        var chosen = style;
        var laid = lay(chosen, measureMaxWidth);
        double? balancedWidth;

        // Fast path: if the full string already fits on a single line within
        // width and height at scale 1.0, every individual word fits too and no
        // balancing or shrinking is needed.
        final singleLineFits =
            laid.lines <= 1 &&
            laid.width <= measureMaxWidth &&
            laid.height <= measureMaxHeight;
        if (!singleLineFits) {
          // Compute widest word width once at scale 1.0 and scale linearly.
          var widestWordAtBase = 0.0;
          var start = 0;
          for (var i = 0; i <= text.length; i++) {
            if (i == text.length || text.codeUnitAt(i) == 0x20) {
              if (i > start) {
                painter
                  ..text = TextSpan(
                    text: text.substring(start, i),
                    style: style,
                  )
                  ..layout();
                if (painter.width > widestWordAtBase) {
                  widestWordAtBase = painter.width;
                }
              }
              start = i + 1;
            }
          }

          var word = widestWordAtBase;
          // Smaller than [minScale] only to keep a word whole.
          while ((scale > minScale &&
                  (laid.lines > maxLines || laid.height > measureMaxHeight)) ||
              (scale > .5 && word > measureMaxWidth)) {
            scale -= .05;
            chosen = sized(scale);
            word = widestWordAtBase * scale;
            laid = lay(chosen, measureMaxWidth);
          }

          if (balance && laid.lines > 1) {
            var low = word;
            var high = measureMaxWidth;
            while (high - low > 2) {
              final middle = (low + high) / 2;
              if (lay(chosen, middle).lines > laid.lines) {
                low = middle;
              } else {
                high = middle;
              }
            }
            balancedWidth = math.min(measureMaxWidth, high + 1);
          }
        }
        painter.dispose();

        final result = (scale: scale, width: balancedWidth);
        _snugLayoutCache[key] = result;
        if (_snugLayoutCache.length > _kSnugCacheMaxEntries) {
          _snugLayoutCache.remove(_snugLayoutCache.keys.first);
        }

        return _buildFittedText(style, scale, balancedWidth, box.maxWidth);
      },
    );
  }
}
