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

/// How a bar reads: running live, already finished, or ahead.
enum TimelineBarState { live, past, regular }

TextStyle timelineBarTitleStyle(AppColors colors, TimelineBarState state) =>
    AppTypography.textXsMedium.copyWith(
      color: state == TimelineBarState.past
          ? colors.textSecondary
          : colors.textPrimary,
      fontSize: 12.f,
      fontWeight: state == TimelineBarState.live
          ? FontWeight.w600
          : FontWeight.w500,
      height: 1.2,
    );

const double timelineBarInset = 1.5;
const double timelineTitlePad = 8;
const double timelineDotSpace = 9;
const double timelineStickyLeft = 12;
const double timelineDotDiameter = 5;

/// How wide a title may run: a long bar gives it more room. [dayWidth] is the
/// zoom's own, not one on the way to it.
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
  required double zoomDayWidth,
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
        dayWidth: zoomDayWidth,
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

/// Draws one section's weekend tints, month and today rules and its bars.
class TimelineSectionPainter extends CustomPainter {
  TimelineSectionPainter({
    required this.group,
    required this.entries,
    required this.lanes,
    required this.anchorDay,
    required this.todayDay,
    required this.months,
    required this.liveIds,
    required this.now,
    required this.offsetListenable,
    required this.dayWidthOf,
    required this.pressedListenable,
    required this.barHeight,
    required this.lanePitch,
    required this.topPad,
    required this.titleMaxWidth,
    required this.zoomDayWidth,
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
  final bool months;
  final Set<String> liveIds;
  final DateTime now;
  final ValueListenable<double> offsetListenable;
  final double Function() dayWidthOf;
  final ValueListenable<TimelineEntryKey?> pressedListenable;
  final double barHeight;
  final double lanePitch;
  final double topPad;
  final double titleMaxWidth;
  final double zoomDayWidth;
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
    return TimelineBarState.regular;
  }

  TextStyle _styleFor(TimelineBarState state) =>
      timelineBarTitleStyle(colors, state);

  List<TimelineBarLayout> _layout(Size size) => layoutTimelineBars(
    entries: entries,
    lanes: lanes,
    anchorDay: anchorDay,
    offset: offsetListenable.value,
    dayWidth: dayWidthOf(),
    width: size.width,
    barHeight: barHeight,
    lanePitch: lanePitch,
    topPad: topPad,
    titleMaxWidth: titleMaxWidth,
    zoomDayWidth: zoomDayWidth,
    textScaler: textScaler,
    titleCache: titleCache,
    stateOf: _stateOf,
    styleFor: _styleFor,
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final offset = offsetListenable.value;
    final dayWidth = dayWidthOf();
    if (dayWidth <= 0 || size.width <= 0) {
      canvas.restore();
      return;
    }
    _paintBackground(canvas, size, offset, dayWidth);
    final bars = _layout(size);
    final pressed = pressedListenable.value;
    for (final bar in bars) {
      _paintBar(canvas, bar, pressed: pressed == bar.entry.key);
    }
    canvas.restore();
  }

  void _paintBackground(
    Canvas canvas,
    Size size,
    double offset,
    double dayWidth,
  ) {
    final width = size.width;
    final leftDay = anchorDay + (offset - width / 4) / dayWidth;
    final rightDay = anchorDay + (width + offset - width / 4) / dayWidth;
    final first = leftDay.floor() - 1;
    final last = rightDay.ceil() + 1;
    double xOf(int day) => (day - anchorDay) * dayWidth - offset + width / 4;

    if (!months) {
      final tint = Paint()..color = colors.textPrimary.withValues(alpha: 0.03);
      for (var day = first; day <= last; day++) {
        final weekday = timelineDate(day).weekday;
        if (weekday == DateTime.saturday || weekday == DateTime.sunday) {
          canvas.drawRect(
            Rect.fromLTWH(xOf(day), 0, dayWidth, size.height),
            tint,
          );
        }
      }
    }

    final monthLine = Paint()
      ..color = colors.divider.withValues(alpha: 0.85)
      ..strokeWidth = 1;
    final firstMonth = timelineMonthOfDay(first);
    final lastMonth = timelineMonthOfDay(last);
    for (var month = firstMonth; month <= lastMonth; month++) {
      final year = month ~/ 12;
      final monthOfYear = month % 12 + 1;
      final day = timelineDay(DateTime.utc(year, monthOfYear, 1));
      if (day < first || day > last) continue;
      final x = xOf(day);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), monthLine);
    }

    final todayX = xOf(todayDay) + dayWidth / 2;
    if (todayX >= -2 && todayX <= width + 2) {
      final todayLine = Paint()
        ..color = colors.accentText.withValues(alpha: 0.5)
        ..strokeWidth = 1.5;
      canvas.drawLine(
        Offset(todayX, 0),
        Offset(todayX, size.height),
        todayLine,
      );
    }
  }

  void _paintBar(
    Canvas canvas,
    TimelineBarLayout bar, {
    required bool pressed,
  }) {
    final live = bar.state == TimelineBarState.live;
    final past = bar.state == TimelineBarState.past;
    Color fill;
    Color border;
    var borderWidth = 1.0;
    switch (group) {
      case EventTimelineGroup.major:
        final base = colors.accentText;
        final alpha = live
            ? (isLight ? 0.32 : 0.28)
            : past
            ? 0.07
            : (isLight ? 0.16 : 0.13);
        fill = base.withValues(alpha: alpha);
        border = base.withValues(alpha: live ? 0.55 : (past ? 0.16 : 0.26));
      case EventTimelineGroup.chesscom:
        final base = colors.success;
        final alpha = live
            ? (isLight ? 0.32 : 0.28)
            : past
            ? 0.07
            : (isLight ? 0.16 : 0.13);
        fill = base.withValues(alpha: alpha);
        border = base.withValues(alpha: live ? 0.55 : (past ? 0.16 : 0.26));
      case EventTimelineGroup.other:
        final neutral = colors.surfaceElevated;
        if (live) {
          fill = Color.alphaBlend(
            colors.accentText.withValues(alpha: isLight ? 0.18 : 0.2),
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
    canvas.drawRRect(rrect, Paint()..color = fill);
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
        oldDelegate.months != months ||
        !setEquals(oldDelegate.liveIds, liveIds) ||
        oldDelegate.now != now ||
        oldDelegate.offsetListenable != offsetListenable ||
        oldDelegate.dayWidthOf != dayWidthOf ||
        oldDelegate.pressedListenable != pressedListenable ||
        oldDelegate.barHeight != barHeight ||
        oldDelegate.lanePitch != lanePitch ||
        oldDelegate.topPad != topPad ||
        oldDelegate.titleMaxWidth != titleMaxWidth ||
        oldDelegate.zoomDayWidth != zoomDayWidth ||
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
final _weekdayNarrowFormat = DateFormat('EEEEE', 'en_US');

class TimelineDateHeader extends StatelessWidget {
  const TimelineDateHeader({
    super.key,
    required this.months,
    required this.width,
    required this.anchorDay,
    required this.todayDay,
    required this.offsetListenable,
    required this.dayWidthOf,
    required this.repaint,
    required this.loading,
  });

  final bool months;
  final double width;
  final int anchorDay;
  final int todayDay;
  final ValueListenable<double> offsetListenable;
  final double Function() dayWidthOf;
  final Listenable repaint;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textScaler = MediaQuery.textScalerOf(context);
    final monthStyle = AppTypography.textSmSemiBold.copyWith(
      color: colors.textPrimary,
    );
    final weekdayStyle = AppTypography.textXxsMedium.copyWith(
      color: colors.textSecondary,
    );
    final dayStyle = AppTypography.textXsMedium.copyWith(
      color: colors.textSecondary,
      fontWeight: FontWeight.w600,
    );
    final todayStyle = AppTypography.textXsBold.copyWith(
      color: colors.inkOnAccent,
    );
    final monthProbe = _measure('December 2026', monthStyle, textScaler);
    final monthRowHeight = monthProbe.height + 8.sp;
    final circle = math.max(24.sp, textScaler.scale(12.f) + 10.sp);
    final weekdayProbe = months
        ? 0.0
        : _measure('M', weekdayStyle, textScaler).height;
    final dayRowHeight = months
        ? circle + 10.sp
        : weekdayProbe + 2.sp + circle + 8.sp;
    final monthPad = 12.0;
    final cellWidth = math.max(48.0, circle + 16);

    Widget dayCircle(int day) {
      final date = timelineDate(day);
      final today = day == todayDay;
      if (today) {
        return Container(
          width: circle,
          height: circle,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.brand,
            shape: BoxShape.circle,
          ),
          child: Text('${date.day}', style: todayStyle, maxLines: 1),
        );
      }
      return SizedBox(
        width: circle,
        height: circle,
        child: Center(child: Text('${date.day}', style: dayStyle, maxLines: 1)),
      );
    }

    Widget monthLabel(String text) =>
        Text(text, style: monthStyle, maxLines: 1, softWrap: false);

    return SizedBox(
      width: width,
      child: Stack(
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: width,
                height: monthRowHeight,
                child: AnimatedBuilder(
                  animation: repaint,
                  builder: (context, _) {
                    final dayWidth = dayWidthOf();
                    if (dayWidth <= 0 || width <= 0) {
                      return const SizedBox.shrink();
                    }
                    final offset = offsetListenable.value;
                    double xOf(int day) =>
                        (day - anchorDay) * dayWidth - offset + width / 4;
                    final leftDay = anchorDay + (offset - width / 4) / dayWidth;
                    final firstMonth = timelineMonthOfDay(leftDay.floor());
                    final label = _monthLabel(firstMonth);
                    final labelWidth = _measure(
                      label,
                      monthStyle,
                      textScaler,
                    ).width;
                    final nextX =
                        xOf(_monthStartDay(firstMonth + 1)) + monthPad;
                    final stickyX = math.min(
                      monthPad,
                      nextX - labelWidth - monthPad,
                    );
                    final children = <Widget>[
                      Positioned(
                        left: stickyX,
                        top: 0,
                        bottom: 0,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: monthLabel(label),
                        ),
                      ),
                    ];
                    for (
                      var month = firstMonth + 1;
                      month < firstMonth + 36;
                      month++
                    ) {
                      final x = xOf(_monthStartDay(month)) + monthPad;
                      if (x > width) break;
                      children.add(
                        Positioned(
                          left: x,
                          top: 0,
                          bottom: 0,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: monthLabel(_monthLabel(month)),
                          ),
                        ),
                      );
                    }
                    return Stack(
                      clipBehavior: Clip.hardEdge,
                      children: children,
                    );
                  },
                ),
              ),
              SizedBox(
                width: width,
                height: dayRowHeight,
                child: AnimatedBuilder(
                  animation: repaint,
                  builder: (context, _) {
                    final dayWidth = dayWidthOf();
                    if (dayWidth <= 0 || width <= 0) {
                      return const SizedBox.shrink();
                    }
                    final offset = offsetListenable.value;
                    double xOf(int day) =>
                        (day - anchorDay) * dayWidth - offset + width / 4;
                    final leftDay = anchorDay + (offset - width / 4) / dayWidth;
                    final rightDay =
                        anchorDay + (width + offset - width / 4) / dayWidth;
                    final first = leftDay.floor();
                    final last = rightDay.ceil();
                    final children = <Widget>[];
                    if (months) {
                      for (var day = first - 7; day <= last + 7; day++) {
                        final date = timelineDate(day);
                        final isMonday = date.weekday == DateTime.monday;
                        if (!isMonday && day != todayDay) continue;
                        // Today's circle takes the place of a Monday it
                        // would touch.
                        if (day != todayDay &&
                            (day - todayDay).abs() * dayWidth < circle) {
                          continue;
                        }
                        final center = xOf(day) + dayWidth / 2;
                        if (center < -cellWidth || center > width + cellWidth) {
                          continue;
                        }
                        children.add(
                          Positioned(
                            left: center - cellWidth / 2,
                            top: 0,
                            bottom: 0,
                            width: cellWidth,
                            child: Center(child: dayCircle(day)),
                          ),
                        );
                      }
                    } else {
                      for (var day = first; day <= last; day++) {
                        final x = xOf(day);
                        if (x + dayWidth < 0 || x > width) continue;
                        final date = timelineDate(day);
                        children.add(
                          Positioned(
                            left: x,
                            top: 0,
                            bottom: 0,
                            width: dayWidth,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _weekdayNarrowFormat.format(date),
                                  style: weekdayStyle,
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                                SizedBox(height: 2.sp),
                                dayCircle(day),
                              ],
                            ),
                          ),
                        );
                      }
                    }
                    return Stack(
                      clipBehavior: Clip.hardEdge,
                      children: children,
                    );
                  },
                ),
              ),
              Container(height: 1, color: colors.divider),
            ],
          ),
          if (loading)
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
      ),
    );
  }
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

String _monthLabel(int month) {
  final year = month ~/ 12;
  final monthOfYear = month % 12 + 1;
  return _monthYearFormat.format(DateTime.utc(year, monthOfYear, 1));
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
