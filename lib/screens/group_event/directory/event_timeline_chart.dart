import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/directory/event_timeline_data.dart';
import 'package:chessever2/screens/group_event/directory/event_timeline_painters.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/games_section_header.dart';
import 'package:chessever2/widgets/home_top_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The least room a title gets beside a short bar.
double _titleWidthFor() => 270.w;

/// The chart's handle for the page's tabs.
class EventTimelineChartHandle extends ChangeNotifier {
  _EventTimelineChartState? _state;
  EventPeriod _period = EventPeriod.current;
  EventPeriod? _pendingPeriod;
  double? _pendingAt;

  /// Where the viewport is against today, for the tabs.
  EventPeriod get period => _period;

  /// Takes the chart to [period]'s own place ([timelineStretch]). The tabs
  /// show it at once, before the chart has slid there.
  void goToPeriod(EventPeriod period) {
    final state = _state;
    if (state != null) {
      state._goToPeriod(period);
    } else {
      _pendingPeriod = period;
      _pendingAt = null;
    }
    _setPeriod(period);
  }

  void _attach(_EventTimelineChartState state) {
    _state = state;
    state._pendingPeriod = _pendingPeriod;
    state._pendingAt = _pendingAt;
    _pendingPeriod = null;
    _pendingAt = null;
  }

  void _detach(_EventTimelineChartState state) {
    if (!identical(_state, state)) return;
    _state = null;
    // Search results stand in for the chart; it comes back where it was.
    _pendingPeriod = state._pendingPeriod;
    _pendingAt = state._quarterAt;
  }

  void _setPeriod(EventPeriod period) {
    if (period == _period) return;
    _period = period;
    notifyListeners();
  }
}

/// One endless horizontal calendar chart of the directory's events.
class EventTimelineChart extends ConsumerStatefulWidget {
  const EventTimelineChart({
    super.key,
    required this.handle,
    required this.liveIds,
    required this.now,
    required this.endClearance,
    required this.onOpen,
  });

  final EventTimelineChartHandle handle;
  final Set<String> liveIds;
  final DateTime now;
  final double endClearance;
  final ValueChanged<EventCardData> onOpen;

  @override
  ConsumerState<EventTimelineChart> createState() => _EventTimelineChartState();
}

class _EventTimelineChartState extends ConsumerState<EventTimelineChart> {
  final _scrollController = ScrollController();
  final _offset = ValueNotifier<double>(0);
  final _pressed = ValueNotifier<TimelineEntryKey?>(null);
  final _titleCache = TimelineTitleCache();
  final Map<EventTimelineGroup, EventTimelineLanes> _laneCaches = {};
  final Map<EventTimelineGroup, int> _laneCounts = {};
  final Map<EventTimelineGroup, bool> _sectionAnimate = {};
  final Map<EventTimelineGroup, ValueNotifier<int>> _countNotifiers = {
    for (final group in EventTimelineGroup.values) group: ValueNotifier<int>(0),
  };
  final ValueNotifier<List<EventTimelineEntry>> _visibleLongRunning =
      ValueNotifier<List<EventTimelineEntry>>(const []);
  final Map<EventTimelineGroup, List<EventTimelineEntry>> _lanedEntries = {};
  Set<String> _lanedLiveIds = const {};
  final Set<EventTimelineGroup> _collapsed = {
    EventTimelineGroup.longRunning,
    EventTimelineGroup.other,
  };

  late final Listenable _repaint;

  ScrollPosition? _position;
  Timer? _settleTimer;
  Timer? _showTimer;
  (int, int)? _shownMonths;
  Object? _metricsKey;
  Map<EventTimelineGroup, List<EventTimelineEntry>> _entriesByGroup = const {};
  Map<EventTimelineGroup, int> _pendingCounts = const {};
  List<EventTimelineEntry> _pendingLongRunning = const [];
  bool _countsFlushScheduled = false;
  bool _positionFrameScheduled = false;
  bool _initScheduled = false;
  bool _geometryFixScheduled = false;
  bool _initialized = false;
  bool _settled = false;
  bool _adjusting = false;
  int _glides = 0;
  bool _suppressCentreCapture = false;
  EventPeriod? _pendingPeriod;
  double? _pendingAt;
  late int _anchorDay;
  late int _todayDay;
  double _centreDays = 0;
  double? _viewportWidth;

  /// The width the position was last set for.
  double? _placedWidth;
  int? _lastVisibleFirst;
  int? _lastVisibleLast;

  @override
  void initState() {
    super.initState();
    _anchorDay = timelineDay(widget.now);
    _todayDay = _anchorDay;
    _repaint = Listenable.merge([_offset, _pressed]);
    widget.handle._attach(this);
    _scheduleInitialize();
  }

  @override
  void didUpdateWidget(covariant EventTimelineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.handle != widget.handle) {
      oldWidget.handle._detach(this);
      widget.handle._attach(this);
    }
    if (oldWidget.now != widget.now) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _todayDay = timelineDay(widget.now);
        _updatePeriod();
      });
    }
  }

  @override
  void dispose() {
    widget.handle._detach(this);
    _settleTimer?.cancel();
    _showTimer?.cancel();
    _position?.removeListener(_onPositionChanged);
    _scrollController.dispose();
    _offset.dispose();
    _pressed.dispose();
    for (final notifier in _countNotifiers.values) {
      notifier.dispose();
    }
    _visibleLongRunning.dispose();
    _titleCache.dispose();
    super.dispose();
  }

  /// The day at a quarter of the width, with its fraction.
  double? get _quarterAt {
    final pos = _position;
    if (pos == null || !pos.hasPixels) return _pendingAt;
    return _anchorDay + pos.pixels / timelineDayWidth;
  }

  /// The scroll position of [period]'s own place in a [width] wide view.
  double _placeOf(EventPeriod period, double width) {
    final left = timelineStretch(
      period,
      today: _todayDay,
      width: width,
      dayWidth: timelineDayWidth,
    ).left;
    return (left - _anchorDay) * timelineDayWidth + width / 4;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textScaler = MediaQuery.textScalerOf(context);
    final titleFontSize = 12.f;
    final maxTitleWidth = _titleWidthFor();
    final metricsKey = (
      textScaler.scale(titleFontSize),
      maxTitleWidth,
      titleFontSize,
      context.isLightTheme,
      colors,
    );
    if (_metricsKey != metricsKey) {
      _metricsKey = metricsKey;
      _titleCache.clear();
      _laneCaches.clear();
      _lanedEntries.clear();
    }

    _todayDay = timelineDay(widget.now);
    final timeline = ref.watch(eventTimelineProvider);
    final entriesByGroup = <EventTimelineGroup, List<EventTimelineEntry>>{
      for (final group in EventTimelineGroup.values)
        group: timeline.entries[group] ?? const <EventTimelineEntry>[],
    };
    _entriesByGroup = entriesByGroup;

    final barHeight = textScaler.scale(titleFontSize) + 12.h;
    final lanePitch = barHeight + 6.h;
    final topPad = 2.h;
    final bottomPad = 12.h;

    for (final group in EventTimelineGroup.values) {
      if (group == EventTimelineGroup.longRunning) continue;
      final entries = entriesByGroup[group]!;
      final lanes = _laneCaches.putIfAbsent(group, EventTimelineLanes.new);
      if (!identical(_lanedEntries[group], entries) ||
          !setEquals(_lanedLiveIds, widget.liveIds)) {
        lanes.clear();
        lanes.add(
          _liveFirst(entries),
          extentOf: (entry) =>
              _extentOf(entry, context, textScaler, maxTitleWidth),
        );
        _lanedEntries[group] = entries;
        _lastVisibleFirst = null;
        _lastVisibleLast = null;
      }
    }
    _lanedLiveIds = Set<String>.of(widget.liveIds);

    _applyVisibleDerived(fromBuild: true, settled: _settled);
    _scheduleInitialize();

    final painterBarHeight = barHeight;
    final painterLanePitch = lanePitch;
    final painterTopPad = topPad;

    Widget sectionArea(EventTimelineGroup group, {required bool expanded}) {
      if (!expanded) return const SizedBox.shrink();
      if (group == EventTimelineGroup.longRunning) {
        return _longRunningArea(context, timeline);
      }
      final entries = entriesByGroup[group]!;
      final lanes = _laneCaches[group]!;
      final laneCount = _laneCounts[group] ?? 1;
      final height = painterTopPad + laneCount * painterLanePitch + bottomPad;
      final animate = _sectionAnimate[group] ?? false;
      final painter = TimelineSectionPainter(
        group: group,
        entries: entries,
        lanes: lanes,
        anchorDay: _anchorDay,
        todayDay: _todayDay,
        liveIds: widget.liveIds,
        now: widget.now,
        offsetListenable: _offset,
        dayWidth: timelineDayWidth,
        pressedListenable: _pressed,
        barHeight: painterBarHeight,
        lanePitch: painterLanePitch,
        topPad: painterTopPad,
        titleMaxWidth: maxTitleWidth,
        textScaler: textScaler,
        colors: colors,
        isLight: context.isLightTheme,
        titleCache: _titleCache,
        onOpen: widget.onOpen,
        repaint: _repaint,
      );
      return AnimatedContainer(
        key: ValueKey('timeline_section_${group.name}'),
        duration: animate ? const Duration(milliseconds: 180) : Duration.zero,
        curve: Curves.easeOutCubic,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapDown: (details) => _press(group, details.localPosition),
              onTapUp: (details) =>
                  _releaseAndOpen(group, details.localPosition),
              onTapCancel: _clearPressed,
              child: CustomPaint(painter: painter),
            ),
            ValueListenableBuilder<int>(
              valueListenable: _countNotifiers[group]!,
              builder: (context, count, _) {
                if (count > 0 || timeline.loading || !_initialized) {
                  return const SizedBox.shrink();
                }
                return IgnorePointer(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: HomeTopBarMetrics.horizontalPadding,
                      ),
                      child: Text(
                        'No events on these days',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.textXsMedium.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      );
    }

    Widget sectionHeader(EventTimelineGroup group, {required bool expanded}) {
      return Padding(
        padding: EdgeInsets.only(bottom: expanded ? 6.sp : 2.sp),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: HomeTopBarMetrics.horizontalPadding,
          ),
          child: ValueListenableBuilder<int>(
            valueListenable: _countNotifiers[group]!,
            builder: (context, count, _) => GamesSectionHeader(
              title: group.label,
              gameCount: count,
              countNoun: 'event',
              isExpanded: expanded,
              toggleLabel: group.label,
              onToggle: () => _toggleGroup(group),
            ),
          ),
        ),
      );
    }

    Widget buildContent() {
      final slivers = <Widget>[];
      for (final group in EventTimelineGroup.values) {
        final expanded = !_collapsed.contains(group);
        slivers.add(
          SliverToBoxAdapter(child: sectionHeader(group, expanded: expanded)),
        );
        if (expanded) {
          slivers.add(
            SliverToBoxAdapter(child: sectionArea(group, expanded: true)),
          );
        }
      }
      slivers.add(
        SliverToBoxAdapter(child: SizedBox(height: widget.endClearance)),
      );

      return Column(
        children: [
          TimelineDateHeader(
            anchorDay: _anchorDay,
            todayDay: _todayDay,
            offsetListenable: _offset,
            dayWidth: timelineDayWidth,
            loading: timeline.loading,
          ),
          if (timeline.failed)
            TimelineFailedRow(
              onRetry: () {
                HapticFeedbackService.buttonPress();
                ref.read(eventTimelineProvider.notifier).retry();
              },
            ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: TimelineDayColumnsPainter(
                      anchorDay: _anchorDay,
                      todayDay: _todayDay,
                      offsetListenable: _offset,
                      dayWidth: timelineDayWidth,
                      colors: colors,
                      isLight: context.isLightTheme,
                    ),
                  ),
                ),
                CustomScrollView(
                  primary: true,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: slivers,
                ),
              ],
            ),
          ),
        ],
      );
    }

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) =>
          notification.metrics.axis == Axis.horizontal,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: Scrollable(
          axisDirection: AxisDirection.right,
          controller: _scrollController,
          physics: const ClampingScrollPhysics(),
          scrollBehavior: ScrollConfiguration.of(
            context,
          ).copyWith(scrollbars: false, overscroll: false),
          viewportBuilder: (context, offset) => TimelineViewport(
            offset: offset,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                _noteWidth(width);
                return buildContent();
              },
            ),
          ),
        ),
      ),
    );
  }

  ({double leftDay, double rightDay, int firstDay, int lastDay})?
  _visibleDays() {
    final pos = _position;
    final width = _viewportWidth;
    if (pos == null || !pos.hasViewportDimension || width == null) {
      return null;
    }
    final offset = pos.pixels;
    final leftDay = _anchorDay + (offset - width / 4) / timelineDayWidth;
    final rightDay =
        _anchorDay + (width + offset - width / 4) / timelineDayWidth;
    final first = leftDay.floor();
    final last = math.max(first, rightDay.ceil() - 1);
    return (
      leftDay: leftDay,
      rightDay: rightDay,
      firstDay: first,
      lastDay: last,
    );
  }

  void _applyVisibleDerived({required bool fromBuild, required bool settled}) {
    final visible = _visibleDays();
    if (visible == null) return;
    if (!fromBuild &&
        !settled &&
        visible.firstDay == _lastVisibleFirst &&
        visible.lastDay == _lastVisibleLast) {
      return;
    }
    _lastVisibleFirst = visible.firstDay;
    _lastVisibleLast = visible.lastDay;
    final counts = <EventTimelineGroup, int>{};
    final longRunning = <EventTimelineEntry>[];
    var changed = false;
    for (final group in EventTimelineGroup.values) {
      final entries = _entriesByGroup[group] ?? const <EventTimelineEntry>[];
      final lanes = _laneCaches[group];
      var count = 0;
      var highest = 1;
      for (final entry in entries) {
        if (entry.firstDay <= visible.lastDay &&
            entry.lastDay >= visible.firstDay) {
          count++;
          if (group == EventTimelineGroup.longRunning) longRunning.add(entry);
          final lane = (lanes?.laneOf(entry) ?? 0) + 1;
          if (lane > highest) highest = lane;
        }
      }
      counts[group] = count;
      final current = _laneCounts[group] ?? 1;
      if (highest > current) {
        _laneCounts[group] = highest;
        _sectionAnimate[group] = false;
        changed = true;
      } else if (highest < current && settled) {
        _laneCounts[group] = highest;
        _sectionAnimate[group] = true;
        changed = true;
      }
    }
    _pendingLongRunning = _liveFirst(longRunning);
    _setCounts(counts, fromBuild: fromBuild);
    if (changed && !fromBuild && mounted) {
      setState(() {});
    }
  }

  void _setCounts(
    Map<EventTimelineGroup, int> counts, {
    required bool fromBuild,
  }) {
    _pendingCounts = counts;
    if (!fromBuild) {
      _flushCounts();
      return;
    }
    if (_countsFlushScheduled) return;
    _countsFlushScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _countsFlushScheduled = false;
      if (!mounted) return;
      _flushCounts();
    });
  }

  void _flushCounts() {
    for (final group in EventTimelineGroup.values) {
      final notifier = _countNotifiers[group]!;
      final value = _pendingCounts[group] ?? 0;
      if (notifier.value != value) notifier.value = value;
    }
    final longRunning = _pendingLongRunning;
    if (!_sameKeys(longRunning, _visibleLongRunning.value)) {
      _visibleLongRunning.value = longRunning;
    }
  }

  bool _sameKeys(List<EventTimelineEntry> a, List<EventTimelineEntry> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].key != b[i].key) return false;
    }
    return true;
  }

  /// Places live-via-stream entries right after pinned ones, keeping the
  /// importance order everywhere else.
  List<EventTimelineEntry> _liveFirst(List<EventTimelineEntry> entries) {
    final pinned = <EventTimelineEntry>[];
    final live = <EventTimelineEntry>[];
    final rest = <EventTimelineEntry>[];
    for (final entry in entries) {
      if (entry.card.pinnedAt != null) {
        pinned.add(entry);
      } else if (entry.card.isLiveAmong(widget.liveIds)) {
        live.add(entry);
      } else {
        rest.add(entry);
      }
    }
    if (live.isEmpty) return entries;
    return [...pinned, ...live, ...rest];
  }

  ({double left, double right}) _extentOf(
    EventTimelineEntry entry,
    BuildContext context,
    TextScaler textScaler,
    double maxTitleWidth,
  ) {
    final state = _barStateOf(entry);
    final painter = _titleCache.painterFor(
      entry: entry,
      state: state,
      style: timelineBarTitleStyle(context.colors, state),
      textScaler: textScaler,
      maxWidth: timelineTitleRoom(
        entry,
        dayWidth: timelineDayWidth,
        least: maxTitleWidth,
      ),
    );
    final left = entry.firstDay * timelineDayWidth;
    final barRight = (entry.lastDay + 1) * timelineDayWidth;
    final textStart =
        (state == TimelineBarState.live ? timelineDotSpace : 0) +
        timelineTitlePad;
    final titleRight = left + timelineBarInset + textStart + painter.width;
    return (left: left, right: math.max(barRight, titleRight) + 8);
  }

  TimelineBarState _barStateOf(EventTimelineEntry entry) {
    if (entry.card.isLiveAmong(widget.liveIds)) return TimelineBarState.live;
    if (entry.card.state == 'past' || entry.lastDay < _todayDay) {
      return TimelineBarState.past;
    }
    if (entry.card.pinnedAt != null) return TimelineBarState.pinned;
    return TimelineBarState.regular;
  }

  Widget _longRunningArea(BuildContext context, EventTimelineState timeline) {
    final colors = context.colors;
    return ValueListenableBuilder<List<EventTimelineEntry>>(
      valueListenable: _visibleLongRunning,
      builder: (context, entries, _) {
        if (entries.isEmpty) {
          if (timeline.loading || !_initialized) {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: HomeTopBarMetrics.horizontalPadding,
              vertical: 12.h,
            ),
            child: Text(
              'No events on these days',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.textXsMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
          );
        }
        final rows = <Widget>[];
        for (var i = 0; i < entries.length; i++) {
          final entry = entries[i];
          final card = entry.card;
          final start =
              eventDirectoryCalendarDay(card.start ?? card.startsAt) ??
              _localDateOfDay(entry.firstDay);
          final end =
              eventDirectoryCalendarDay(card.end) ??
              _localDateOfDay(entry.lastDay);
          final dates = TimeUtils.shortDateRange(start, end, now: widget.now);
          final isPast = card.state == 'past' || entry.lastDay < _todayDay;
          final live = card.isLiveAmong(widget.liveIds);
          if (i > 0) rows.add(SizedBox(height: 6.h));
          rows.add(
            Semantics(
              button: true,
              label: dates.isEmpty ? card.title : '${card.title}, $dates',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedbackService.cardTap();
                  widget.onOpen(card);
                },
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 8.h,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(8.br),
                    border: context.isLightTheme
                        ? Border.all(
                            color: colors.divider.withValues(alpha: 0.4),
                          )
                        : null,
                  ),
                  child: Row(
                    children: [
                      if (live) ...[
                        Container(
                          width: 6.sp,
                          height: 6.sp,
                          decoration: BoxDecoration(
                            color: colors.accentText,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 6.w),
                      ],
                      Expanded(
                        child: Text(
                          card.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.textXsMedium.copyWith(
                            color: isPast
                                ? colors.textSecondary
                                : colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(width: 8.w),
                      Text(
                        dates,
                        maxLines: 1,
                        style: AppTypography.textXsMedium.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.fromLTRB(
            HomeTopBarMetrics.horizontalPadding,
            2.h,
            HomeTopBarMetrics.horizontalPadding,
            12.h,
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        );
      },
    );
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.horizontal) return false;
    switch (notification) {
      case ScrollStartNotification():
        if (!_adjusting) {
          _settled = false;
          _settleTimer?.cancel();
          _settleTimer = null;
        }
      case ScrollEndNotification():
        if (!_adjusting) _scheduleSettle();
      case UserScrollNotification(direction: ScrollDirection.idle):
        if (!_adjusting) _scheduleSettle();
      default:
        break;
    }
    return true;
  }

  void _scheduleSettle() {
    _settleTimer?.cancel();
    _settleTimer = Timer(const Duration(milliseconds: 200), () {
      _settleTimer = null;
      if (!mounted) return;
      _onSettled();
    });
  }

  void _onSettled() {
    if (!mounted) return;
    _settled = true;
    _applyVisibleDerived(fromBuild: false, settled: true);
    _updatePeriod();
    _callShow();
    if (mounted) setState(() {});
  }

  void _callShow() {
    final visible = _visibleDays();
    if (visible == null) return;
    final first = visible.leftDay.floor() - 14;
    final last = visible.rightDay.ceil() + 14;
    _shownMonths = (timelineMonthOfDay(first), timelineMonthOfDay(last));
    ref
        .read(eventTimelineProvider.notifier)
        .show(
          firstMonth: timelineMonthOfDay(first),
          lastMonth: timelineMonthOfDay(last),
          includeOther: !_collapsed.contains(EventTimelineGroup.other),
        );
  }

  void _toggleGroup(EventTimelineGroup group) {
    HapticFeedbackService.buttonPress();
    final willExpand = _collapsed.contains(group);
    setState(() {
      if (willExpand) {
        _collapsed.remove(group);
      } else {
        _collapsed.add(group);
      }
    });
    if (willExpand && group == EventTimelineGroup.other) {
      _schedulePostFrame(_callShow);
    }
  }

  void _press(EventTimelineGroup group, Offset local) {
    final entry = _barAt(group, local);
    _pressed.value = entry?.key;
  }

  void _clearPressed() {
    _pressed.value = null;
  }

  void _releaseAndOpen(EventTimelineGroup group, Offset local) {
    final entry = _barAt(group, local);
    _pressed.value = null;
    if (entry == null) return;
    HapticFeedbackService.cardTap();
    widget.onOpen(entry.card);
  }

  EventTimelineEntry? _barAt(EventTimelineGroup group, Offset local) {
    final width = _viewportWidth;
    if (width == null) return null;
    final entries = _entriesByGroup[group] ?? const <EventTimelineEntry>[];
    if (entries.isEmpty) return null;
    final lanes = _laneCaches[group];
    if (lanes == null) return null;
    final textScaler = MediaQuery.textScalerOf(context);
    final titleFontSize = 12.f;
    final maxTitleWidth = _titleWidthFor();
    final barHeight = textScaler.scale(titleFontSize) + 12.h;
    final lanePitch = barHeight + 6.h;
    final bars = layoutTimelineBars(
      entries: entries,
      lanes: lanes,
      anchorDay: _anchorDay,
      offset: _position?.pixels ?? _offset.value,
      dayWidth: timelineDayWidth,
      width: width,
      barHeight: barHeight,
      lanePitch: lanePitch,
      topPad: 2.h,
      titleMaxWidth: maxTitleWidth,
      textScaler: textScaler,
      titleCache: _titleCache,
      stateOf: _barStateOf,
      styleFor: (state) => timelineBarTitleStyle(context.colors, state),
    );
    for (final bar in bars) {
      if (bar.hitRect.contains(local)) return bar.entry;
    }
    return null;
  }

  void _onPositionChanged() {
    final pos = _position;
    if (pos == null || !pos.hasPixels) return;
    if (_inFrame) {
      if (_positionFrameScheduled) return;
      _positionFrameScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _positionFrameScheduled = false;
        if (!mounted) return;
        _handlePositionChange();
      });
      return;
    }
    _handlePositionChange();
  }

  bool get _inFrame {
    final phase = SchedulerBinding.instance.schedulerPhase;
    return phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks;
  }

  void _handlePositionChange() {
    final pos = _position;
    if (pos == null || !pos.hasPixels || !pos.hasViewportDimension) return;
    final pixels = pos.pixels;
    if (_offset.value != pixels) _offset.value = pixels;
    final width = _viewportWidth;
    if (!_suppressCentreCapture && width != null) {
      _centreDays = (pixels + width / 4) / timelineDayWidth;
    }
    _updatePeriod();
    _applyVisibleDerived(fromBuild: false, settled: false);
    _showWhileMoving();
  }

  /// A long fling asks for the months it reaches before it stops, a few
  /// times a second at most; the ones it only passed are dropped again.
  void _showWhileMoving() {
    final shown = _shownMonths;
    final visible = _visibleDays();
    if (shown == null || visible == null || _showTimer != null) return;
    if (timelineMonthOfDay(visible.firstDay) >= shown.$1 &&
        timelineMonthOfDay(visible.lastDay) <= shown.$2) {
      return;
    }
    _showTimer = Timer(const Duration(milliseconds: 350), () {
      _showTimer = null;
      if (mounted) _callShow();
    });
  }

  /// The tab for a [width] wide view at [pixels]: Current holds until most of
  /// today's column has left the view.
  EventPeriod _periodAt(double pixels, double width) {
    final todayCentre =
        (_todayDay + 0.5 - _anchorDay) * timelineDayWidth - pixels + width / 4;
    if (todayCentre < 0) return EventPeriod.upcoming;
    if (todayCentre > width) return EventPeriod.past;
    return EventPeriod.current;
  }

  void _updatePeriod() {
    // A slide to a tab passes others without picking them, and a new width
    // is not a move: [_applyGeometryFix] keeps the tab.
    if (_glides > 0 || _geometryFixScheduled) return;
    final pos = _position;
    final width = _viewportWidth;
    if (pos == null || !pos.hasViewportDimension || width == null) return;
    final next = _periodAt(pos.pixels, width);
    if (widget.handle._period == next) return;
    if (_inFrame) {
      _schedulePostFrame(_updatePeriod);
    } else {
      widget.handle._setPeriod(next);
    }
  }

  void _noteWidth(double width) {
    if (_viewportWidth == width) return;
    final hadWidth = _viewportWidth != null;
    _viewportWidth = width;
    if (hadWidth && _initialized) {
      _scheduleGeometryFix();
    }
  }

  void _scheduleGeometryFix() {
    if (_geometryFixScheduled) return;
    _geometryFixScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _geometryFixScheduled = false;
      if (!mounted) return;
      _applyGeometryFix();
    });
  }

  void _applyGeometryFix() {
    final pos = _position;
    final width = _viewportWidth;
    if (pos == null || !pos.hasViewportDimension || width == null) {
      return;
    }
    // On a tab's own place the chart takes that tab's place in the new width.
    // Anywhere else the middle day stays, unless that would change the tab.
    final period = widget.handle.period;
    final placedWidth = _placedWidth ?? width;
    var target = _centreDays * timelineDayWidth - width / 4;
    if (_glides > 0 ||
        (pos.pixels - _placeOf(period, placedWidth)).abs() < 1 ||
        _periodAt(target, width) != period) {
      target = _placeOf(period, width);
    }
    _placedWidth = width;
    if ((target - pos.pixels).abs() > 0.5) {
      _suppressCentreCapture = true;
      _adjusting = true;
      _scrollController.jumpTo(target);
      _adjusting = false;
      _suppressCentreCapture = false;
      if (_offset.value != pos.pixels) _offset.value = pos.pixels;
    }
    _centreDays = (pos.pixels + width / 4) / timelineDayWidth;
    _settled = true;
    _onSettled();
  }

  void _goToPeriod(EventPeriod period) {
    if (!mounted) return;
    final pos = _position;
    if (pos == null || !pos.hasViewportDimension) {
      _pendingPeriod = period;
      _pendingAt = null;
      return;
    }
    final width = pos.viewportDimension;
    final target = _placeOf(period, width);
    final delta = target - pos.pixels;
    if (delta.abs() < 0.5 && !pos.isScrollingNotifier.value) {
      _schedulePostFrame(_onSettled);
      return;
    }
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _suppressCentreCapture = true;
      _adjusting = true;
      _scrollController.jumpTo(target);
      _adjusting = false;
      _suppressCentreCapture = false;
      _offset.value = target;
      _schedulePostFrame(_onSettled);
      return;
    }
    _glides++;
    if (delta.abs() > width * 3) {
      final near = target - delta.sign * width * 0.6;
      _adjusting = true;
      _scrollController.jumpTo(near);
      _adjusting = false;
    }
    unawaited(
      _scrollController
          .animateTo(
            target,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            _glides--;
            if (mounted) _updatePeriod();
          }),
    );
  }

  void _scheduleInitialize() {
    if (_initialized || _initScheduled) return;
    _initScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initScheduled = false;
      if (!mounted || _initialized) return;
      _initialize();
      if (!_initialized) _scheduleInitialize();
    });
  }

  void _initialize() {
    if (!mounted || _initialized) return;
    final pos = _scrollController.hasClients
        ? _scrollController.position
        : null;
    if (pos == null || !pos.hasViewportDimension) return;
    _initialized = true;
    _position = pos;
    pos.addListener(_onPositionChanged);
    final width = pos.viewportDimension;
    _viewportWidth = width;
    _offset.value = pos.pixels;
    final target = switch ((_pendingPeriod, _pendingAt)) {
      (final period?, _) => _placeOf(period, width),
      (_, final at?) => (at - _anchorDay) * timelineDayWidth,
      _ => null,
    };
    _pendingPeriod = null;
    _pendingAt = null;
    _placedWidth = width;
    if (target != null) {
      _suppressCentreCapture = true;
      _adjusting = true;
      _scrollController.jumpTo(target);
      _adjusting = false;
      _suppressCentreCapture = false;
      _offset.value = pos.pixels;
    }
    _centreDays = (pos.pixels + width / 4) / timelineDayWidth;
    _settled = true;
    _onSettled();
  }

  void _schedulePostFrame(VoidCallback callback) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) callback();
    });
  }
}

DateTime _localDateOfDay(int day) {
  final date = timelineDate(day);
  return DateTime(date.year, date.month, date.day);
}
