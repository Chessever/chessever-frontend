import 'dart:math' as math;

import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/directory/event_timeline_data.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/home_top_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart' show DateFormat;

typedef TimelineEntryKey = (String, String?);

/// How a bar reads: running live, pinned, already finished, or ahead.
enum TimelineBarState { live, pinned, past, regular }

TextStyle timelineBarTitleStyle(AppColors colors, TimelineBarState state) =>
    AppTypography.textXsMedium.copyWith(
      color: state == TimelineBarState.past
          ? colors.textSecondary
          : colors.textPrimary,
      fontSize: 12.f,
      fontWeight:
          state == TimelineBarState.live || state == TimelineBarState.pinned
          ? FontWeight.w600
          : FontWeight.w500,
      height: 1.2,
    );

/// One day's column, the same on every screen: a wider one shows more days.
/// Wide enough for a two-digit number, so a bar's ends can be read off the
/// numbers above them.
const double timelineDayWidth = 28;

const double timelineBarInset = 1.5;
const double timelineTitlePad = 8;
const double timelineDotSpace = 9;
const double timelineStickyLeft = 12;
const double timelineDotDiameter = 5;

/// How wide a title may run: a long bar gives it more room.
double timelineTitleRoom(
  EventTimelineEntry entry, {
  required double dayWidth,
  required double least,
}) {
  final bar = (entry.lastDay - entry.firstDay + 1) * dayWidth;
  final inside =
      bar - 2 * timelineBarInset - 2 * timelineTitlePad - timelineDotSpace;
  return inside.clamp(least, least * 1.8).roundToDouble();
}

/// Laid-out bar titles, kept by entry key and state until the type or theme
/// changes.
class TimelineTitleCache {
  final Map<((String, String?), int, double), TextPainter> _painters = {};

  TextPainter painterFor({
    required EventTimelineEntry entry,
    required TimelineBarState state,
    required TextStyle style,
    required TextScaler textScaler,
    required double maxWidth,
  }) {
    final key = (entry.key, state.index, maxWidth);
    final existing = _painters[key];
    if (existing != null) return existing;
    final painter = TextPainter(
      text: TextSpan(text: entry.card.title, style: style),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);
    _painters[key] = painter;
    return painter;
  }

  void clear() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }

  void dispose() => clear();
}

class TimelineBarLayout {
  const TimelineBarLayout({
    required this.entry,
    required this.state,
    required this.lane,
    required this.barRect,
    required this.titleRect,
    required this.hitRect,
    required this.titleX,
    required this.titleWidth,
    required this.radius,
    required this.titlePainter,
  });

  final EventTimelineEntry entry;
  final TimelineBarState state;
  final int lane;
  final Rect barRect;
  final Rect titleRect;
  final Rect hitRect;
  final double titleX;
  final double titleWidth;
  final double radius;
  final TextPainter titlePainter;
}

double timelineXOfDay({
  required int day,
  required int anchorDay,
  required double dayWidth,
  required double offset,
  required double width,
}) => (day - anchorDay) * dayWidth - offset + width / 4;

/// Every bar whose body or title can reach the viewport, in viewport
/// coordinates.
List<TimelineBarLayout> layoutTimelineBars({
  required List<EventTimelineEntry> entries,
  required EventTimelineLanes lanes,
  required int anchorDay,
  required double offset,
  required double dayWidth,
  required double width,
  required double barHeight,
  required double lanePitch,
  required double topPad,
  required double titleMaxWidth,
  required TextScaler textScaler,
  required TimelineTitleCache titleCache,
  required TimelineBarState Function(EventTimelineEntry) stateOf,
  required TextStyle Function(TimelineBarState) styleFor,
}) {
  if (entries.isEmpty || dayWidth <= 0 || width <= 0) {
    return const <TimelineBarLayout>[];
  }
  final out = <TimelineBarLayout>[];
  final dayZeroX = -anchorDay * dayWidth - offset + width / 4;
  for (final entry in entries) {
    final rawLeft = entry.firstDay * dayWidth + dayZeroX;
    final rawRight = (entry.lastDay + 1) * dayWidth + dayZeroX;
    if (rawLeft > width) continue;
    if (rawRight < -titleMaxWidth * 1.8 - 48) continue;
    final state = stateOf(entry);
    final live = state == TimelineBarState.live;
    final barLeft = rawLeft + timelineBarInset;
    final barRight = math.max(barLeft + 1, rawRight - timelineBarInset);
    final painter = titleCache.painterFor(
      entry: entry,
      state: state,
      style: styleFor(state),
      textScaler: textScaler,
      maxWidth: timelineTitleRoom(
        entry,
        dayWidth: dayWidth,
        least: titleMaxWidth,
      ),
    );
    final titleWidth = painter.width;
    final textStart = (live ? timelineDotSpace : 0) + timelineTitlePad;
    final natural = barLeft + textStart;
    var titleX = natural;
    if (barLeft < 0) {
      // Only as far as the bar has room: past its end the lane may already
      // hold the next bar.
      final sticky = math.min(
        timelineStickyLeft,
        barRight - timelineTitlePad - titleWidth,
      );
      if (sticky > natural) titleX = sticky;
    }
    final lane = lanes.laneOf(entry);
    final laneTop = topPad + lane * lanePitch;
    final barTop = laneTop + (lanePitch - barHeight) / 2;
    final radius = math.min(6.0, (barRight - barLeft) / 2);
    final barRect = Rect.fromLTRB(
      barLeft,
      barTop,
      barRight,
      barTop + barHeight,
    );
    final titleRect = Rect.fromLTWH(titleX, barTop, titleWidth, barHeight);
    final hitRect = Rect.fromLTRB(
      math.min(barLeft, titleX),
      laneTop,
      math.max(barRight, titleX + titleWidth),
      laneTop + lanePitch,
    );
    out.add(
      TimelineBarLayout(
        entry: entry,
        state: state,
        lane: lane,
        barRect: barRect,
        titleRect: titleRect,
        hitRect: hitRect,
        titleX: titleX,
        titleWidth: titleWidth,
        radius: radius,
        titlePainter: painter,
      ),
    );
  }
  return out;
}

/// Draws one section's bars. The day columns behind them are
/// [TimelineDayColumnsPainter]'s.
class TimelineSectionPainter extends CustomPainter {
  TimelineSectionPainter({
    required this.group,
    required this.entries,
    required this.lanes,
    required this.anchorDay,
    required this.todayDay,
    required this.liveIds,
    required this.now,
    required this.offsetListenable,
    required this.dayWidth,
    required this.pressedListenable,
    required this.barHeight,
    required this.lanePitch,
    required this.topPad,
    required this.titleMaxWidth,
    required this.textScaler,
    required this.colors,
    required this.isLight,
    required this.titleCache,
    required this.onOpen,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final EventTimelineGroup group;
  final List<EventTimelineEntry> entries;
  final EventTimelineLanes lanes;
  final int anchorDay;
  final int todayDay;
  final Set<String> liveIds;
  final DateTime now;
  final ValueListenable<double> offsetListenable;
  final double dayWidth;
  final ValueListenable<TimelineEntryKey?> pressedListenable;
  final double barHeight;
  final double lanePitch;
  final double topPad;
  final double titleMaxWidth;
  final TextScaler textScaler;
  final AppColors colors;
  final bool isLight;
  final TimelineTitleCache titleCache;
  final ValueChanged<EventCardData> onOpen;

  TimelineBarState _stateOf(EventTimelineEntry entry) {
    if (entry.card.isLiveAmong(liveIds)) return TimelineBarState.live;
    if (entry.card.state == 'past' || entry.lastDay < todayDay) {
      return TimelineBarState.past;
    }
    if (entry.card.pinnedAt != null) return TimelineBarState.pinned;
    return TimelineBarState.regular;
  }

  TextStyle _styleFor(TimelineBarState state) =>
      timelineBarTitleStyle(colors, state);

  List<TimelineBarLayout> _layout(Size size) => layoutTimelineBars(
    entries: entries,
    lanes: lanes,
    anchorDay: anchorDay,
    offset: offsetListenable.value,
    dayWidth: dayWidth,
    width: size.width,
    barHeight: barHeight,
    lanePitch: lanePitch,
    topPad: topPad,
    titleMaxWidth: titleMaxWidth,
    textScaler: textScaler,
    titleCache: titleCache,
    stateOf: _stateOf,
    styleFor: _styleFor,
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (dayWidth <= 0 || size.width <= 0) {
      canvas.restore();
      return;
    }
    final bars = _layout(size);
    final pressed = pressedListenable.value;
    for (final bar in bars) {
      _paintBar(canvas, bar, pressed: pressed == bar.entry.key);
    }
    canvas.restore();
  }

  void _paintBar(
    Canvas canvas,
    TimelineBarLayout bar, {
    required bool pressed,
  }) {
    final live = bar.state == TimelineBarState.live;
    final pinned = bar.state == TimelineBarState.pinned;
    final past = bar.state == TimelineBarState.past;
    Color fill;
    Color border;
    var borderWidth = 1.0;
    switch (group) {
      case EventTimelineGroup.major:
        final base = colors.accentText;
        final alpha = live
            ? (isLight ? 0.32 : 0.28)
            : pinned
            ? (isLight ? 0.22 : 0.19)
            : past
            ? 0.07
            : (isLight ? 0.16 : 0.13);
        fill = base.withValues(alpha: alpha);
        border = base.withValues(
          alpha: live || pinned ? 0.55 : (past ? 0.16 : 0.26),
        );
      case EventTimelineGroup.chesscom:
        final base = colors.success;
        final alpha = live
            ? (isLight ? 0.32 : 0.28)
            : pinned
            ? (isLight ? 0.22 : 0.19)
            : past
            ? 0.07
            : (isLight ? 0.16 : 0.13);
        fill = base.withValues(alpha: alpha);
        border = base.withValues(
          alpha: live || pinned ? 0.55 : (past ? 0.16 : 0.26),
        );
      case EventTimelineGroup.longRunning:
      case EventTimelineGroup.other:
        final neutral = colors.surfaceElevated;
        if (live) {
          fill = Color.alphaBlend(
            colors.accentText.withValues(alpha: isLight ? 0.18 : 0.2),
            neutral,
          );
          border = colors.accentText.withValues(alpha: 0.55);
        } else if (pinned) {
          fill = Color.alphaBlend(
            colors.accentText.withValues(alpha: isLight ? 0.14 : 0.16),
            neutral,
          );
          border = colors.accentText.withValues(alpha: 0.55);
        } else if (past) {
          fill = neutral.withValues(alpha: 0.55);
          border = colors.divider.withValues(alpha: 0.55);
        } else {
          fill = neutral;
          border = colors.divider;
        }
    }
    if (pressed) {
      fill = Color.alphaBlend(colors.accentText.withValues(alpha: 0.16), fill);
      border = colors.accentText.withValues(alpha: 0.85);
      borderWidth = 1.5;
    }
    final rrect = RRect.fromRectAndRadius(
      bar.barRect,
      Radius.circular(math.max(0, bar.radius)),
    );
    // Opaque, so the day columns do not show through as stripes.
    canvas.drawRRect(
      rrect,
      Paint()..color = Color.alphaBlend(fill, colors.background),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..color = border,
    );
    if (live) {
      canvas.drawCircle(
        Offset(bar.titleX - 6.5, bar.barRect.center.dy),
        timelineDotDiameter / 2,
        Paint()..color = colors.accentText,
      );
    }
    final painter = bar.titlePainter;
    final top = bar.barRect.top + (bar.barRect.height - painter.height) / 2;
    painter.paint(canvas, Offset(bar.titleX, top));
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
    final bars = _layout(size);
    final result = <CustomPainterSemantics>[];
    final visible = Offset.zero & size;
    for (final bar in bars) {
      final rect = bar.hitRect.intersect(visible);
      if (rect.width <= 0 || rect.height <= 0) continue;
      final start =
          eventDirectoryCalendarDay(
            bar.entry.card.start ?? bar.entry.card.startsAt,
          ) ??
          _localDateOfDay(bar.entry.firstDay);
      final end =
          eventDirectoryCalendarDay(bar.entry.card.end) ??
          _localDateOfDay(bar.entry.lastDay);
      final dates = TimeUtils.shortDateRange(start, end, now: now);
      final title = bar.entry.card.title;
      result.add(
        CustomPainterSemantics(
          key: ValueKey(bar.entry.key),
          rect: rect,
          properties: SemanticsProperties(
            label: dates.isEmpty ? title : '$title, $dates',
            textDirection: TextDirection.ltr,
            button: true,
            onTap: () => onOpen(bar.entry.card),
          ),
        ),
      );
    }
    return result;
  };

  @override
  bool shouldRepaint(covariant TimelineSectionPainter oldDelegate) {
    return oldDelegate.group != group ||
        oldDelegate.entries != entries ||
        oldDelegate.lanes != lanes ||
        oldDelegate.anchorDay != anchorDay ||
        oldDelegate.todayDay != todayDay ||
        !setEquals(oldDelegate.liveIds, liveIds) ||
        oldDelegate.now != now ||
        oldDelegate.offsetListenable != offsetListenable ||
        oldDelegate.dayWidth != dayWidth ||
        oldDelegate.pressedListenable != pressedListenable ||
        oldDelegate.barHeight != barHeight ||
        oldDelegate.lanePitch != lanePitch ||
        oldDelegate.topPad != topPad ||
        oldDelegate.titleMaxWidth != titleMaxWidth ||
        oldDelegate.textScaler.scale(12) != textScaler.scale(12) ||
        oldDelegate.colors != colors ||
        oldDelegate.isLight != isLight ||
        oldDelegate.titleCache != titleCache ||
        oldDelegate.onOpen != onOpen;
  }

  @override
  bool shouldRebuildSemantics(covariant TimelineSectionPainter oldDelegate) =>
      true;
}

DateTime _localDateOfDay(int day) {
  final date = timelineDate(day);
  return DateTime(date.year, date.month, date.day);
}

final _monthYearFormat = DateFormat.yMMMM('en_US');
final _shortMonthYearFormat = DateFormat.yMMM('en_US');
final _shortMonthFormat = DateFormat.MMM('en_US');
const _weekdayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// 1970-01-01 was a Thursday; Monday is 0.
int _weekdayOf(int day) => (day + 3) % 7;

/// The days a [width] wide view shows at [offset].
(int, int) _daysInView({
  required int anchorDay,
  required double offset,
  required double dayWidth,
  required double width,
}) => (
  (anchorDay + (offset - width / 4) / dayWidth).floor(),
  (anchorDay + (width * 3 / 4 + offset) / dayWidth).ceil(),
);

Paint _monthRule(AppColors colors) => Paint()
  ..color = colors.textSecondary.withValues(alpha: 0.45)
  ..strokeWidth = 1;

/// The days behind every section, under the numbers of the date header:
/// weekends lightly shaded, today softly tinted, a thin line where a month
/// begins.
class TimelineDayColumnsPainter extends CustomPainter {
  TimelineDayColumnsPainter({
    required this.anchorDay,
    required this.todayDay,
    required this.offsetListenable,
    required this.dayWidth,
    required this.colors,
    required this.isLight,
  }) : super(repaint: offsetListenable);

  final int anchorDay;
  final int todayDay;
  final ValueListenable<double> offsetListenable;
  final double dayWidth;
  final AppColors colors;
  final bool isLight;

  @override
  void paint(Canvas canvas, Size size) {
    if (dayWidth <= 0 || size.isEmpty) return;
    final offset = offsetListenable.value;
    final (first, last) = _daysInView(
      anchorDay: anchorDay,
      offset: offset,
      dayWidth: dayWidth,
      width: size.width,
    );
    double xOf(int day) =>
        (day - anchorDay) * dayWidth - offset + size.width / 4;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final weekend = Paint()
      ..color = colors.textPrimary.withValues(alpha: isLight ? 0.045 : 0.05);
    final today = Paint()
      ..color = colors.brand.withValues(alpha: isLight ? 0.18 : 0.16);
    final month = _monthRule(colors);
    for (var day = first; day <= last; day++) {
      final x = xOf(day);
      final column = Rect.fromLTWH(x, 0, dayWidth, size.height);
      if (day == todayDay) {
        canvas.drawRect(column, today);
      } else if (_weekdayOf(day) >= 5) {
        canvas.drawRect(column, weekend);
      }
      if (timelineDate(day).day == 1) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), month);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant TimelineDayColumnsPainter oldDelegate) =>
      oldDelegate.anchorDay != anchorDay ||
      oldDelegate.todayDay != todayDay ||
      oldDelegate.offsetListenable != offsetListenable ||
      oldDelegate.dayWidth != dayWidth ||
      oldDelegate.colors != colors ||
      oldDelegate.isLight != isLight;
}

/// The month names, and every day's weekday letter and number. It stays in
/// place above the sections.
class TimelineDateHeader extends StatefulWidget {
  const TimelineDateHeader({
    super.key,
    required this.anchorDay,
    required this.todayDay,
    required this.offsetListenable,
    required this.dayWidth,
    required this.loading,
  });

  final int anchorDay;
  final int todayDay;
  final ValueListenable<double> offsetListenable;
  final double dayWidth;
  final bool loading;

  @override
  State<TimelineDateHeader> createState() => _TimelineDateHeaderState();
}

class _TimelineDateHeaderState extends State<TimelineDateHeader> {
  final _labels = _HeaderLabels();

  @override
  void dispose() {
    _labels.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textScaler = MediaQuery.textScalerOf(context);
    final dayStyle = AppTypography.textXsMedium.copyWith(
      color: colors.textSecondary,
      fontWeight: FontWeight.w600,
      height: 1.2,
    );
    // The column does not grow, so past its width the numbers stop growing.
    final size = dayStyle.fontSize ?? 12;
    final widest = _measure('28', dayStyle, textScaler).width;
    final fit = math.min(1.0, (widget.dayWidth - 9) / widest);
    final dayScaler = TextScaler.linear(textScaler.scale(size) / size * fit);
    _labels.update(
      monthStyle: AppTypography.textSmSemiBold.copyWith(
        color: colors.textPrimary,
      ),
      weekdayStyle: dayStyle.copyWith(fontSize: size * 0.8),
      dayStyle: dayStyle,
      todayStyle: dayStyle.copyWith(
        color: colors.inkOnAccent,
        fontWeight: FontWeight.w700,
      ),
      monthScaler: textScaler,
      dayScaler: dayScaler,
    );
    final monthRow =
        _measure('December 2026', _labels.monthStyle!, textScaler).height +
        6.sp;
    final weekdayRow =
        _measure('W', _labels.weekdayStyle!, dayScaler).height + 3.sp;
    final circle = widget.dayWidth - 4;
    final painter = _TimelineHeaderPainter(
      anchorDay: widget.anchorDay,
      todayDay: widget.todayDay,
      offsetListenable: widget.offsetListenable,
      dayWidth: widget.dayWidth,
      labels: _labels,
      labelsVersion: _labels.version,
      colors: colors,
      monthRow: monthRow,
      weekdayRow: weekdayRow,
      circle: circle,
    );
    return Stack(
      children: [
        RepaintBoundary(
          child: CustomPaint(
            size: Size(
              double.infinity,
              monthRow + weekdayRow + circle + 7.sp + 1,
            ),
            painter: painter,
          ),
        ),
        if (widget.loading)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 2,
            child: IgnorePointer(
              child: LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: Colors.transparent,
                color: colors.accentText,
              ),
            ),
          ),
      ],
    );
  }
}

/// The header's texts, laid out once and kept until the type or theme
/// changes.
class _HeaderLabels {
  final Map<Object, TextPainter> _painters = {};
  TextStyle? monthStyle;
  TextStyle? weekdayStyle;
  TextStyle? dayStyle;
  TextStyle? todayStyle;
  TextScaler _monthScaler = TextScaler.noScaling;
  TextScaler _dayScaler = TextScaler.noScaling;
  int version = 0;

  void update({
    required TextStyle monthStyle,
    required TextStyle weekdayStyle,
    required TextStyle dayStyle,
    required TextStyle todayStyle,
    required TextScaler monthScaler,
    required TextScaler dayScaler,
  }) {
    if (this.monthStyle == monthStyle &&
        this.weekdayStyle == weekdayStyle &&
        this.dayStyle == dayStyle &&
        this.todayStyle == todayStyle &&
        _monthScaler == monthScaler &&
        _dayScaler == dayScaler) {
      return;
    }
    dispose();
    this.monthStyle = monthStyle;
    this.weekdayStyle = weekdayStyle;
    this.dayStyle = dayStyle;
    this.todayStyle = todayStyle;
    _monthScaler = monthScaler;
    _dayScaler = dayScaler;
    version++;
  }

  TextPainter _of(
    Object key,
    String text,
    TextStyle? style,
    TextScaler scaler,
  ) => _painters[key] ??= TextPainter(
    text: TextSpan(text: text, style: style),
    maxLines: 1,
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();

  TextPainter weekday(int weekday) => _of(
    ('weekday', weekday),
    _weekdayLetters[weekday],
    weekdayStyle,
    _dayScaler,
  );

  TextPainter day(int number, {required bool today}) => _of(
    (today, number),
    '$number',
    today ? todayStyle : dayStyle,
    _dayScaler,
  );

  /// "December 2026", or the longest shorter form that fits [room].
  TextPainter month(int month, {double room = double.infinity}) {
    final date = DateTime.utc(month ~/ 12, month % 12 + 1);
    late TextPainter painter;
    for (final (form, format) in [
      _monthYearFormat,
      _shortMonthYearFormat,
      _shortMonthFormat,
    ].indexed) {
      painter = _of(
        ('month', month, form),
        format.format(date),
        monthStyle,
        _monthScaler,
      );
      if (painter.width <= room) break;
    }
    return painter;
  }

  void dispose() {
    for (final painter in _painters.values) {
      painter.dispose();
    }
    _painters.clear();
  }
}

class _TimelineHeaderPainter extends CustomPainter {
  _TimelineHeaderPainter({
    required this.anchorDay,
    required this.todayDay,
    required this.offsetListenable,
    required this.dayWidth,
    required this.labels,
    required this.labelsVersion,
    required this.colors,
    required this.monthRow,
    required this.weekdayRow,
    required this.circle,
  }) : super(repaint: offsetListenable);

  static const _monthPad = 6.0;
  static const _edgePad = 12.0;

  final int anchorDay;
  final int todayDay;
  final ValueListenable<double> offsetListenable;
  final double dayWidth;
  final _HeaderLabels labels;
  final int labelsVersion;
  final AppColors colors;
  final double monthRow;
  final double weekdayRow;
  final double circle;

  @override
  void paint(Canvas canvas, Size size) {
    if (dayWidth <= 0 || size.isEmpty) return;
    final offset = offsetListenable.value;
    final (first, last) = _daysInView(
      anchorDay: anchorDay,
      offset: offset,
      dayWidth: dayWidth,
      width: size.width,
    );
    double xOf(int day) =>
        (day - anchorDay) * dayWidth - offset + size.width / 4;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final firstMonth = timelineMonthOfDay(first);
    for (var month = firstMonth; ; month++) {
      final start = xOf(_monthStartDay(month));
      if (month > firstMonth && start > size.width) break;
      final end = xOf(_monthStartDay(month + 1)) - _monthPad;
      if (start >= 0) {
        canvas.drawLine(
          Offset(start, 0),
          Offset(start, size.height),
          _monthRule(colors),
        );
      }
      // The month at the left edge stays in view until the next one's line
      // pushes it out.
      final left = math.max(start + _monthPad, _edgePad);
      final label = labels.month(month, room: end - left);
      final x = math.min(left, end - label.width);
      label.paint(canvas, Offset(x, (monthRow - label.height) / 2));
    }

    final numberCentre = monthRow + weekdayRow + circle / 2;
    for (var day = first; day <= last; day++) {
      final centre = xOf(day) + dayWidth / 2;
      final today = day == todayDay;
      if (today) {
        canvas.drawCircle(
          Offset(centre, numberCentre),
          circle / 2,
          Paint()..color = colors.brand,
        );
      }
      final letter = labels.weekday(_weekdayOf(day));
      letter.paint(canvas, Offset(centre - letter.width / 2, monthRow));
      final number = labels.day(timelineDate(day).day, today: today);
      number.paint(
        canvas,
        Offset(centre - number.width / 2, numberCentre - number.height / 2),
      );
    }

    canvas.drawRect(
      Rect.fromLTWH(0, size.height - 1, size.width, 1),
      Paint()..color = colors.divider,
    );
    canvas.restore();
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (Size size) {
    final (first, last) = _daysInView(
      anchorDay: anchorDay,
      offset: offsetListenable.value,
      dayWidth: dayWidth,
      width: size.width,
    );
    final format = DateFormat.yMMMMd('en_US');
    return [
      CustomPainterSemantics(
        rect: Offset.zero & size,
        properties: SemanticsProperties(
          label:
              '${format.format(timelineDate(first))} to '
              '${format.format(timelineDate(last - 1))}',
          textDirection: TextDirection.ltr,
        ),
      ),
    ];
  };

  @override
  bool shouldRebuildSemantics(covariant _TimelineHeaderPainter oldDelegate) =>
      true;

  @override
  bool shouldRepaint(covariant _TimelineHeaderPainter oldDelegate) =>
      oldDelegate.anchorDay != anchorDay ||
      oldDelegate.todayDay != todayDay ||
      oldDelegate.offsetListenable != offsetListenable ||
      oldDelegate.dayWidth != dayWidth ||
      oldDelegate.labelsVersion != labelsVersion ||
      oldDelegate.colors != colors ||
      oldDelegate.monthRow != monthRow ||
      oldDelegate.weekdayRow != weekdayRow ||
      oldDelegate.circle != circle;
}

class TimelineFailedRow extends StatelessWidget {
  const TimelineFailedRow({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        HomeTopBarMetrics.horizontalPadding,
        4.sp,
        8.sp,
        4.sp,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              "Couldn't load some events",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.textXsMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: Size(0, 36.sp),
              padding: EdgeInsets.symmetric(horizontal: 10.sp),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: onRetry,
            child: Text(
              'Retry',
              style: AppTypography.textSmMedium.copyWith(
                color: colors.accentText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TimelineViewport extends SingleChildRenderObjectWidget {
  const TimelineViewport({
    super.key,
    required this.offset,
    required super.child,
  });

  final ViewportOffset offset;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderTimelineViewport(offset);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTimelineViewport renderObject,
  ) {
    renderObject.offset = offset;
  }
}

class RenderTimelineViewport extends RenderProxyBox {
  RenderTimelineViewport(this._offset);

  ViewportOffset _offset;
  set offset(ViewportOffset value) {
    if (identical(value, _offset)) return;
    _offset = value;
    _appliedWidth = null;
    _appliedContent = false;
    markNeedsLayout();
  }

  double? _appliedWidth;
  bool _appliedContent = false;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    final child = this.child;
    if (child != null) {
      child.layout(constraints, parentUsesSize: true);
      size = child.size;
    } else {
      size = constraints.biggest;
    }
    if (_appliedWidth != size.width || !_appliedContent) {
      _offset.applyViewportDimension(size.width);
      _offset.applyContentDimensions(double.negativeInfinity, double.infinity);
      _appliedWidth = size.width;
      _appliedContent = true;
    }
  }
}

int _monthStartDay(int month) {
  final year = month ~/ 12;
  final monthOfYear = month % 12 + 1;
  return timelineDay(DateTime.utc(year, monthOfYear, 1));
}

Size _measure(String text, TextStyle style, TextScaler textScaler) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    maxLines: 1,
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout();
  final size = Size(painter.width, painter.height);
  painter.dispose();
  return size;
}
