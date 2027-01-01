import 'dart:math' as math;

import 'package:chessever2/screens/head_to_head/player_ground.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_schedule.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/event_card/event_card.dart'
    show EventPlaceholderArtwork;
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:chessever2/widgets/whole_narrow_picture.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// The event's own picture, or its name on a ground of its own.
class EventPicture extends StatelessWidget {
  const EventPicture({
    super.key,
    required this.url,
    required this.name,
    required this.place,
    this.country = '',
  });

  final String url;
  final String name;
  final String place;
  final String country;

  @override
  Widget build(BuildContext context) {
    // Without a picture the country's flag, as on the event's card.
    final written = Stack(
      fit: StackFit.expand,
      children: [
        if (country.isEmpty)
          const ColoredBox(color: Color(0xFF153754))
        else
          EventPlaceholderArtwork(title: name, countryCode: country),
        // The words are white on any flag, and in both themes.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x33000000), Color(0xB3000000)],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(18),
          child: LayoutBuilder(builder: _words),
        ),
      ],
    );
    if (url.isEmpty) return written;
    final width =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .toInt();
    return RetryingNetworkImage(
      imageUrl: url,
      memCacheWidth: width,
      imageBuilder: WholeNarrowPicture.builder(width),
      placeholder: (context) => ColoredBox(color: context.colors.surface),
      errorWidget: (_) => written,
    );
  }

  /// The name over the place. Where the days leave it little room the name is
  /// set smaller, then the place goes: neither is cut through its letters.
  Widget _words(BuildContext context, BoxConstraints box) {
    // A long name breaks before its section.
    final title = name.replaceAll(' | ', '\n');
    TextStyle nameStyle(int size) => AppTypography.textXlBold.copyWith(
      fontSize: size.f,
      height: 1.2,
      color: Colors.white,
    );
    final placeStyle = AppTypography.textSmMedium.copyWith(
      color: Colors.white.withValues(alpha: .85),
    );
    double heightOf(String text, TextStyle style, int lines) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: lines,
        ellipsis: '…',
      )..layout(maxWidth: box.maxWidth);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final placeHeight = place.isEmpty ? 0 : 6 + heightOf(place, placeStyle, 1);
    final (size, lines, withPlace) =
        [
          for (final withPlace in [if (place.isNotEmpty) true, false])
            for (final size in const [24, 21, 18, 16, 14]) (size, 3, withPlace),
          (14, 2, false),
        ].firstWhere(
          (set) =>
              heightOf(title, nameStyle(set.$1), set.$2) +
                  (set.$3 ? placeHeight : 0) <=
              box.maxHeight,
          orElse: () => (14, 1, false),
        );
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
          style: nameStyle(size),
        ),
        if (withPlace) ...[
          const SizedBox(height: 6),
          Text(
            place,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: placeStyle,
          ),
        ],
      ],
    );
  }
}

/// Every day of the event before anybody is known to play: a day with rounds
/// tells when they start, the others are days of rest.
class EventDays extends StatelessWidget {
  const EventDays({
    super.key,
    required this.days,
    required this.picked,
    required this.onPick,
  });

  final List<EventScheduleDay> days;
  final int? picked;
  final ValueChanged<int> onPick;

  /// The days on the page; a long event leaves its days of rest out.
  static List<(DateTime, List<int>)> cellsOf(List<EventScheduleDay> days) {
    if (days.isEmpty) return const [];
    final byDate = <DateTime, List<int>>{};
    for (final (i, day) in days.indexed) {
      (byDate[day.date] ??= []).add(i);
    }
    final dates = byDate.keys.toList()..sort();
    final span = (dates.last.difference(dates.first).inHours / 24).round() + 1;
    if (span > 16) return [for (final date in dates) (date, byDate[date]!)];
    return [
      for (var i = 0; i < span; i++)
        if (DateTime(dates.first.year, dates.first.month, dates.first.day + i)
            case final date)
          (date, byDate[date] ?? const []),
    ];
  }

  static int _columns(int count, bool wide) => wide
      ? count.clamp(1, 7)
      : switch (count) {
          <= 1 => 1,
          <= 4 => 2,
          <= 6 => 3,
          <= 8 => 4,
          <= 15 => 5,
          <= 18 => 6,
          _ => 7,
        };

  /// What a day's three lines take with the reader's text size, its number
  /// set at [number] and [edge] kept free above and below.
  static double _tall(TextScaler scaler, (int number, double edge) set) =>
      scaler.scale(12.f) * 15 / 12 * 2 +
      scaler.scale(set.$1.f) * 1.2 +
      set.$2 * 2;

  static const (int, double) _smallest = (17, 3);

  static double _least(TextScaler scaler) =>
      math.max(sized(62), _tall(scaler, _smallest).ceilToDouble());

  /// The height every day needs to be readable, on a page [width] wide.
  static double heightFor(
    List<EventScheduleDay> days,
    double width,
    TextScaler scaler,
  ) {
    final count = cellsOf(days).length;
    return (count / _columns(count, width > 600)).ceil() * _least(scaler);
  }

  @override
  Widget build(BuildContext context) {
    final cells = cellsOf(days);
    final count = cells.length;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > 600;
        final columns = _columns(count, wide);
        final rows = (count / columns).ceil();
        final scaler = MediaQuery.textScalerOf(context);
        final least = _least(scaler);
        final height = math.max(least, box.maxHeight / rows);
        final set =
            [
              if (count <= 4 || height > sized(92)) ...const [
                (26, 6.0),
                (26, 3.0),
              ],
              const (20, 6.0),
            ].firstWhere(
              (set) => _tall(scaler, set) <= height,
              orElse: () => _smallest,
            );
        final grid = Wrap(
          children: [
            for (final (i, (date, rounds)) in cells.indexed)
              SizedBox(
                width: box.maxWidth / columns - .01,
                height: height,
                child: _Day(
                  date: date,
                  days: [for (final day in rounds) days[day]],
                  month:
                      i == 0 ||
                      cells[i - 1].$1.month != date.month ||
                      count <= 4,
                  large: count <= 4,
                  set: set,
                  picked: rounds.contains(picked),
                  onTap: rounds.isEmpty ? null : () => onPick(rounds.first),
                ),
              ),
          ],
        );
        return rows * least > box.maxHeight + 1
            ? SingleChildScrollView(child: grid)
            : grid;
      },
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({
    required this.date,
    required this.days,
    required this.month,
    required this.large,
    required this.set,
    required this.picked,
    required this.onTap,
  });

  final DateTime date;
  final List<EventScheduleDay> days;
  final bool month;
  final bool large;

  /// The size of its number, and the room above and below its lines.
  final (int, double) set;
  final bool picked;
  final VoidCallback? onTap;

  static final DateFormat _dayMonthFormat = DateFormat('EEE, MMM');
  static final DateFormat _dayOnlyFormat = DateFormat('EEE');

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final rest = days.isEmpty;
    final ink = rest ? colors.textTertiary : colors.textPrimary;
    final said = days.map((day) => day.summary).toSet().join(', ');
    return Semantics(
      button: onTap != null,
      selected: picked,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: picked ? colors.surfaceElevated : colors.surface,
            border: Border.all(
              color: picked ? colors.brand : colors.background,
              width: picked ? 1.5 : .75,
            ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: large ? 14 : 8,
              vertical: set.$2,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SnugText(
                  (month ? _dayMonthFormat : _dayOnlyFormat).format(date),
                  style: AppTypography.textXsRegular.copyWith(
                    height: 15 / 12,
                    color: rest ? colors.textTertiary : colors.textSecondary,
                  ),
                ),
                Text(
                  '${date.day}',
                  style: AppTypography.textLgBold.copyWith(
                    fontSize: set.$1.f,
                    height: 1.2,
                    color: ink,
                  ),
                ),
                SnugText(
                  rest ? 'Rest day' : said,
                  least: .82,
                  style: AppTypography.textXsMedium.copyWith(
                    height: 15 / 12,
                    color: ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
