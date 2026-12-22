import 'dart:async';

import 'package:chessever2/screens/tour_detail/before_start/event_before_start_provider.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_schedule.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_star_reminder.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart'
    show combinedRoundsKey, combinedRoundsProvider;
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/event_time_control.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// The Games tab before the first pairings: when play starts, a star that
/// brings the alerts with it, and the days of play.
class EventBeforeStartView extends ConsumerStatefulWidget {
  const EventBeforeStartView({
    super.key,
    required this.event,
    this.listsPairings = true,
  });

  final EventBeforeStart event;

  /// The list this page stands in for shows pairings before play. Combined
  /// waits for the boards themselves, so the page promises nothing there.
  final bool listsPairings;

  @override
  ConsumerState<EventBeforeStartView> createState() =>
      _EventBeforeStartViewState();
}

class _EventBeforeStartViewState extends ConsumerState<EventBeforeStartView> {
  /// The group picked on this page; null follows the selected category.
  String? _lane;
  (DateTime, TimeControlBucket?)? _openDay;

  @override
  void didUpdateWidget(EventBeforeStartView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event.selectedTourId != widget.event.selectedTourId) {
      _lane = null;
      _openDay = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    // The start was moved: the rounds were too.
    ref.listen(eventBeforeStartProvider, (previous, next) {
      if (previous == null ||
          next == null ||
          previous.startsAt == next.startsAt ||
          !listEquals(previous.tourIds, next.tourIds)) {
        return;
      }
      ref.invalidate(combinedRoundsProvider(combinedRoundsKey(next.tourIds)));
    });
    final broadcast = ref.watch(selectedBroadcastModelProvider);
    final about = ref.watch(
      tourDetailScreenProvider.select(
        (detail) => detail.valueOrNull?.aboutTourModel,
      ),
    );
    final rounds = ref
        .watch(combinedRoundsProvider(combinedRoundsKey(event.tourIds)))
        .valueOrNull;
    final lanes = rounds == null
        ? const <EventScheduleLane>[]
        : buildEventSchedule(
            categories: event.categories,
            roundsByTourId: rounds,
            groupName: broadcast?.name,
          );
    final lane =
        lanes.firstWhereOrNull((lane) => lane.label == _lane) ??
        lanes.firstWhereOrNull(
          (lane) => lane.tourIds.contains(event.selectedTourId),
        ) ??
        lanes.firstOrNull;
    // Rounds timed in the past while the event is still ahead were never
    // corrected: their days say nothing, and the event's own date is counted
    // to instead.
    final now = DateTime.now();
    bool ahead(EventScheduleRound round) =>
        round.startsAt?.add(kEventStartGrace).isAfter(now) ?? false;
    final days = [
      for (final day in lane?.days ?? const <EventScheduleDay>[])
        if (day.rounds.any(ahead)) day,
    ];
    final first = days.firstOrNull?.rounds.firstWhereOrNull(ahead);
    final startsAt = first?.startsAt ?? event.startsAt.toLocal();
    final place = about?.location.trim() ?? '';

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(20.sp, 14.h, 20.sp, 40.h),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: ResponsiveHelper.contentMaxWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [
                  TimeUtils.formatDateRange(
                    startsAt,
                    days.lastOrNull?.date ?? startsAt,
                  ),
                  if (place.isNotEmpty) place,
                ].join(' · '),
                style: AppTypography.textSmRegular.copyWith(
                  color: context.colors.textPrimaryMuted,
                ),
              ),
              SizedBox(height: 14.h),
              _StartsIn(startsAt: startsAt, roundName: first?.name),
              if (broadcast != null) ...[
                SizedBox(height: 16.h),
                EventStarReminder(
                  broadcast: broadcast,
                  kinds: {
                    for (final lane in lanes)
                      for (final day in lane.days)
                        if (day.kind case final kind?) kind,
                  },
                ),
              ],
              EventCountdown(
                startsAt: startsAt,
                builder: (context, left) =>
                    !widget.listsPairings || left > const Duration(days: 1)
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: EdgeInsets.only(top: 16.h),
                        child: _PairingsNote(roundName: first?.name),
                      ),
              ),
              if (days.isNotEmpty) ...[
                SizedBox(height: 22.h),
                _ScheduleHeader(
                  lanes: lanes,
                  selected: lanes.indexOf(lane!),
                  onSelected: (index) => setState(() {
                    HapticFeedbackService.selection();
                    _lane = lanes[index].label;
                    _openDay = null;
                  }),
                ),
                SizedBox(height: 10.h),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: BorderRadius.circular(12.br),
                  ),
                  child: Column(
                    children: [
                      for (final (index, day) in days.indexed) ...[
                        if (index > 0)
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: context.colors.divider,
                          ),
                        _DayRow(
                          day: day,
                          open: _openDay == (day.date, day.kind),
                          onToggle: () => setState(() {
                            final key = (day.date, day.kind);
                            _openDay = _openDay == key ? null : key;
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(height: 10.h),
                Text(
                  'Times are shown in your time zone.',
                  style: AppTypography.textXsRegular.copyWith(
                    color: context.colors.textPrimaryMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _clock(BuildContext context, DateTime time) => DateFormat(
  MediaQuery.alwaysUse24HourFormatOf(context) ? 'HH:mm' : 'h:mm a',
).format(time);

bool _isToday(DateTime time) => DateUtils.isSameDay(time, DateTime.now());

/// Rebuilds as the time to [startsAt] runs down: once a minute, then once a
/// second on the last day. It rests while its tab is hidden and once play
/// was due.
class EventCountdown extends StatefulWidget {
  const EventCountdown({
    super.key,
    required this.startsAt,
    required this.builder,
  });

  final DateTime startsAt;

  /// Never handed a negative duration.
  final Widget Function(BuildContext context, Duration left) builder;

  @override
  State<EventCountdown> createState() => _EventCountdownState();
}

class _EventCountdownState extends State<EventCountdown> {
  Timer? _timer;

  Duration get _left {
    final left = widget.startsAt.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  void _schedule() {
    _timer?.cancel();
    final left = _left;
    if (left == Duration.zero || !TickerMode.valuesOf(context).enabled) return;
    final step = left > const Duration(days: 1)
        ? Duration.microsecondsPerMinute
        : Duration.microsecondsPerSecond;
    _timer = Timer(Duration(microseconds: left.inMicroseconds % step + 1), () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(EventCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startsAt != widget.startsAt) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _left);
}

/// The countdown in its frame, and the first round's day and time beside it
/// (under it, once large text needs the width).
class _StartsIn extends StatelessWidget {
  const _StartsIn({required this.startsAt, required this.roundName});

  final DateTime startsAt;
  final String? roundName;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final day = _isToday(startsAt)
        ? 'Today'
        : DateFormat('E, MMM d').format(startsAt);
    return Wrap(
      spacing: 14.sp,
      runSpacing: 10.h,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: EdgeInsets.symmetric(horizontal: 14.sp, vertical: 9.h),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              colors.brand.withValues(alpha: 0.14),
              colors.background,
            ),
            borderRadius: BorderRadius.circular(8.br),
            border: Border.all(color: colors.brand.withValues(alpha: 0.5)),
          ),
          child: EventCountdown(startsAt: startsAt, builder: _left),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${roundName ?? 'Play'} starts',
              style: AppTypography.textXsRegular.copyWith(
                color: colors.textPrimaryMuted,
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              '$day, ${_clock(context, startsAt)}',
              style: AppTypography.textSmBold.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _left(BuildContext context, Duration left) {
    final colors = context.colors;
    final number = AppTypography.textXlBold.copyWith(
      color: colors.textPrimary,
      fontSize: 24.f,
      height: 1.25,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (left == Duration.zero) {
      return Text(
        'Starting now',
        style: number.copyWith(fontSize: 18.f, height: 1.65),
      );
    }
    final unit = AppTypography.textXsMedium.copyWith(color: colors.accentText);
    final days = left.inDays;
    final hours = left.inHours % 24;
    final minutes = left.inMinutes % 60;
    final seconds = left.inSeconds % 60;
    String two(int value) => value.toString().padLeft(2, '0');
    final parts = days > 0
        ? [('$days', 'd'), (two(hours), 'h'), (two(minutes), 'm')]
        : hours > 0
        ? [('$hours', 'h'), (two(minutes), 'm'), (two(seconds), 's')]
        : [('$minutes', 'm'), (two(seconds), 's')];
    String spoken(int value, String name) =>
        '$value $name${value == 1 ? '' : 's'}';
    return Text.rich(
      TextSpan(
        children: [
          for (final (index, (value, name)) in parts.indexed) ...[
            if (index > 0) TextSpan(text: '  ', style: unit),
            TextSpan(text: value, style: number),
            TextSpan(text: ' $name', style: unit),
          ],
        ],
      ),
      // The seconds would be read out again and again.
      semanticsLabel:
          'Starts in ${[if (days > 0) spoken(days, 'day'), if (hours > 0) spoken(hours, 'hour'), spoken(minutes, 'minute')].join(' ')}',
    );
  }
}

class _PairingsNote extends StatelessWidget {
  const _PairingsNote({required this.roundName});

  final String? roundName;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 12.h),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12.br),
        border: Border.all(color: context.colors.dividerStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            roundName == null ? 'Pairings' : '$roundName pairings',
            style: AppTypography.textSmMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            'They appear here as soon as they are published.',
            style: AppTypography.textXsRegular.copyWith(
              color: context.colors.textPrimaryMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Schedule", with the groups to choose between when they play at different
/// times: two short names beside the title, any others in a strip under it.
class _ScheduleHeader extends StatelessWidget {
  const _ScheduleHeader({
    required this.lanes,
    required this.selected,
    required this.onSelected,
  });

  final List<EventScheduleLane> lanes;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final title = Semantics(
      header: true,
      child: Text(
        'Schedule',
        style: AppTypography.textMdBold.copyWith(
          color: context.colors.textPrimary,
        ),
      ),
    );
    if (lanes.length < 2) return title;
    final labels = [for (final lane in lanes) lane.label ?? 'All'];
    final switcher = SegmentedSwitcher(
      key: ValueKey(labels.join('|')),
      options: labels,
      currentSelection: selected,
      initialSelection: selected,
      onSelectionChanged: onSelected,
      backgroundColor: context.colors.surface,
      selectedBackgroundColor: context.isLightTheme
          ? context.colors.surfaceRecessed
          : context.colors.dividerStrong,
      isScrollable: labels.length > 3,
      height: context.textExtent(44),
    );
    final beside =
        labels.length == 2 &&
        labels.every((label) => label.length <= 8) &&
        context.textGrowth <= 1.3;
    if (beside) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: title),
          SizedBox(width: 168.sp, child: switcher),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        SizedBox(height: 10.h),
        switcher,
      ],
    );
  }
}

/// One day of play; tapped, the time of each of its rounds.
class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.day,
    required this.open,
    required this.onToggle,
  });

  final EventScheduleDay day;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final muted = AppTypography.textXsRegular.copyWith(
      color: colors.textPrimaryMuted,
    );
    final timed = [
      for (final round in day.rounds)
        if (round.startsAt != null) round,
    ];
    final expands = timed.length > 1;
    final (glyph, kind) = switch (day.kind) {
      TimeControlBucket.classical => (PngAsset.classicalIcon, 'Classical'),
      TimeControlBucket.rapid => (PngAsset.rapidIcon, 'Rapid'),
      TimeControlBucket.blitz => (PngAsset.blitzIcon, 'Blitz'),
      null => (null, null),
    };
    // Large text leaves no width for both: the time goes under the rounds.
    final stacked = context.textGrowth > 1.5;
    final time = Text(
      _clock(context, day.startsAt),
      style: AppTypography.textSmMedium.copyWith(
        color: colors.textPrimary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 58),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12.sp, 8.h, 12.sp, 8.h),
        child: Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(minWidth: 38.sp),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _isToday(day.date)
                        ? 'Today'
                        : DateFormat('E').format(day.date),
                    style: muted,
                  ),
                  Text(
                    '${day.date.day}',
                    style: AppTypography.textMdBold.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 12.sp),
            if (glyph != null) ...[
              TimeControlGlyph(glyph, size: 20.sp),
              SizedBox(width: 12.sp),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    kind ?? day.summary,
                    style: AppTypography.textSmMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  if (kind != null) Text(day.summary, style: muted),
                  if (stacked) time,
                ],
              ),
            ),
            if (!stacked) ...[SizedBox(width: 8.sp), time],
            SizedBox(width: 4.sp),
            SizedBox.square(
              dimension: 20.sp,
              child: expands
                  ? AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 20.sp,
                        color: colors.iconSecondary,
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
    if (!expands) return MergeSemantics(child: row);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            button: true,
            expanded: open,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: row,
            ),
          ),
        ),
        if (open)
          Padding(
            padding: EdgeInsets.fromLTRB(62.sp, 0, 16.sp, 12.h),
            child: _RoundTimes(rounds: timed),
          ),
      ],
    );
  }
}

/// The rounds of an opened day, in two columns while the text fits them.
class _RoundTimes extends StatelessWidget {
  const _RoundTimes({required this.rounds});

  final List<EventScheduleRound> rounds;

  @override
  Widget build(BuildContext context) {
    final columns = context.textGrowth > 1.2 ? 1 : 2;
    final perColumn = (rounds.length / columns).ceil();
    Widget entry(EventScheduleRound round) => Padding(
      padding: EdgeInsets.symmetric(vertical: 3.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              round.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.textXsRegular.copyWith(
                color: context.colors.textPrimaryMuted,
              ),
            ),
          ),
          SizedBox(width: 6.sp),
          Text(
            _clock(context, round.startsAt!),
            style: AppTypography.textXsMedium.copyWith(
              color: context.colors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    // Read down, then across.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var column = 0; column < columns; column++) ...[
          if (column > 0) SizedBox(width: 18.sp),
          Expanded(
            child: Column(
              children: [
                for (final round
                    in rounds.skip(column * perColumn).take(perColumn))
                  entry(round),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
