import 'dart:math' as math;

import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show storyPlace, storySurname;
import 'package:chessever2/screens/favorites/story/story_text.dart';
import 'package:chessever2/screens/standings/performance/performance_event.dart';
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Where a place stands across the lane: 1st at the left. The front of the
/// field gets more room, since there one place is worth more.
double Function(int place) performanceLane(
  Iterable<int> places, {
  required double from,
  required double to,
  int least = 46,
}) {
  final most = places.fold(least, math.max);
  final best = places.fold(most, math.min);
  final power = math.min(1.0, .5 + .8 * best / most);
  final span = math.pow(most, power) - 1;
  return (place) => from + (to - from) * (math.pow(place, power) - 1) / span;
}

/// The Place tab: the place after every round, first on the left, with that
/// round's game beside it. A sliver so the opponent lanes below mount rows
/// lazily as the reader scrolls.
class PerformancePath extends StatelessWidget {
  const PerformancePath({
    super.key,
    required this.story,
    required this.actions,
    required this.now,
    this.availableWidth,
  });

  final PerformanceStory story;
  final PerformanceActions actions;
  final DateTime now;
  final double? availableWidth;

  static List<PerformanceGame> _laneGames(
    PerformanceStory story,
    double score,
  ) {
    final seen = <String>{};
    return [
      for (final game in story.games)
        if (game.counts &&
            game.score == score &&
            game.opponentEntry != null &&
            seen.add(performancePlainName(game.opponent.name)))
          game,
    ]..sort((a, b) => a.opponentEntry!.place.compareTo(b.opponentEntry!.place));
  }

  @override
  Widget build(BuildContext context) {
    final lanes = [
      ('Beat', _laneGames(story, 1)),
      ('Drew with', _laneGames(story, .5)),
      ('Lost to', _laneGames(story, 0)),
    ];
    final hasLanes = lanes.any((lane) => lane.$2.isNotEmpty);
    final maxLaneRows = hasLanes
        ? lanes.fold(0, (most, lane) => math.max(most, lane.$2.length))
        : 0;

    final width = math.min(
      availableWidth ?? MediaQuery.sizeOf(context).width,
      performanceColumn,
    );
    return CappedTextScale(
      maxScale: 1.15,
      child: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Center(
              child: SizedBox(
                width: width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: 4.sp),
                    _Map(
                      story: story,
                      actions: actions,
                      now: now,
                      width: width,
                    ),
                    _End(story: story),
                    if (hasLanes) _LanesHeader(lanes: lanes),
                  ],
                ),
              ),
            ),
          ),
          if (maxLaneRows > 0)
            SliverList.builder(
              itemCount: maxLaneRows,
              itemBuilder: (context, rowIndex) => Center(
                child: SizedBox(
                  width: width,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20.sp),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (colIndex, (_, games)) in lanes.indexed) ...[
                          if (colIndex > 0) SizedBox(width: 12.sp),
                          Expanded(
                            child: rowIndex < games.length
                                ? _LanePerson(
                                    game: games[rowIndex],
                                    actions: actions,
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          SliverToBoxAdapter(child: PerformanceLinks(actions: actions)),
        ],
      ),
    );
  }
}

class _Map extends StatelessWidget {
  const _Map({
    required this.story,
    required this.actions,
    required this.now,
    required this.width,
  });

  final PerformanceStory story;
  final PerformanceActions actions;
  final DateTime now;
  final double width;

  @override
  Widget build(BuildContext context) {
    final u = math.min(width / 393, 1.4);
    final event = story.event!;
    final entry = story.entry!;
    final steps = story.steps;
    final tone = story.tone;
    final line = tone == PerformanceTone.none
        ? context.colors.textTertiary
        : tone.ink(context);
    final row = 40 * u, start = 34 * u, names = 134 * u;
    final lane = performanceLane(
      [entry.seed, for (final step in steps) step.place, entry.place],
      from: 36 * u,
      to: 103 * u,
    );
    final chip = AppTypography.textXsBold.copyWith(fontSize: 13 * u, height: 1);
    final last = chip.copyWith(fontSize: 18 * u);
    final leftEarly = story.leftEarly;

    final points = <Offset>[Offset(lane(entry.seed), start / 2)];
    final chips = <({Rect box, int place, bool last})>[];
    var y = start;
    for (final (index, step) in steps.indexed) {
      final isLast = index == steps.length - 1 && !leftEarly;
      final label = storyPlace(step.place);
      final wide =
          performanceTextWidth(context, label, isLast ? last : chip) +
          (isLast ? 20 : 14) * u;
      final height = row + (isLast ? 8 * u : 0);
      final x = math.min(lane(step.place), 127 * u - wide / 2);
      points.add(Offset(x, y + height / 2));
      chips.add((
        box: Rect.fromCenter(
          center: Offset(x, y + height / 2),
          width: wide,
          height: (isLast ? 34 : 22) * u,
        ),
        place: step.place,
        last: isLast,
      ));
      y += height;
    }
    final showsNext = story.live && !leftEarly;
    final endTop = y;
    if (leftEarly) y += 52 * u;
    if (showsNext) y += 62 * u;

    final body = AppTypography.textSmMedium.copyWith(
      fontSize: 15 * u,
      height: 1.3,
      color: context.colors.textPrimary,
    );
    final quiet = body.copyWith(color: context.colors.textSecondary);
    final small = quiet.copyWith(fontSize: 14 * u);

    Widget at(double top, double height, List<Widget> children) => Positioned(
      left: 0,
      right: 0,
      top: top,
      height: height,
      child: Stack(children: children),
    );

    return SizedBox(
      height: y,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: PerformancePathPainter(
                  points: points,
                  color: line,
                  stroke: 2.5 * u,
                  turns: [
                    for (var i = 0; i < steps.length; i++) start + row * i,
                  ],
                  bend: 10 * u,
                  tail: showsNext ? 18 * u : 0,
                ),
              ),
            ),
          ),
          at(0, start, [
            Positioned(
              left: names,
              right: 16 * u,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Seeded ${storyPlace(entry.seed)} of ${event.table.length}',
                  style: body,
                ),
              ),
            ),
          ]),
          Positioned(
            left: points.first.dx - 6.5 * u,
            top: points.first.dy - 6.5 * u,
            child: Container(
              width: 13 * u,
              height: 13 * u,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tone == PerformanceTone.none
                    ? context.colors.textPrimary
                    : line,
              ),
            ),
          ),
          for (final (index, step) in steps.indexed)
            _round(
              context,
              step: step,
              chip: chips[index],
              top: index == 0 ? start : start + row * index,
              height: row + (chips[index].last ? 8 * u : 0),
              names: names,
              u: u,
              body: body,
              quiet: quiet,
              small: small,
              chipStyle: chips[index].last ? last : chip,
            ),
          if (leftEarly)
            at(endTop, 52 * u, [
              Positioned(
                left: names,
                right: 16 * u,
                top: 0,
                bottom: 0,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${story.live ? 'Now' : 'Finished'} '
                    '${storyPlace(entry.place)}',
                    style: body,
                  ),
                ),
              ),
            ]),
          if (showsNext)
            at(endTop, 62 * u, [
              Positioned(
                left: names,
                right: 16 * u,
                top: 6 * u,
                bottom: 0,
                child: _Next(story: story, actions: actions, now: now, u: u),
              ),
            ]),
        ],
      ),
    );
  }

  Widget _round(
    BuildContext context, {
    required PerformanceStep step,
    required ({Rect box, int place, bool last}) chip,
    required double top,
    required double height,
    required double names,
    required double u,
    required TextStyle body,
    required TextStyle quiet,
    required TextStyle small,
    required TextStyle chipStyle,
  }) {
    final game = step.game;
    final own = performancePlaceColors(context, step.place);
    final tone = story.tone;
    final (fill, ink) =
        own ??
        (chip.last
            ? (tone.ink(context), tone.onInk(context))
            : (
                context.isLightTheme
                    ? context.colors.surfaceRecessed
                    : const Color(0xFF252527),
                context.colors.textPrimary,
              ));
    return Positioned(
      left: 0,
      right: 0,
      top: top,
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              button: game != null,
              label: game == null
                  ? 'Round ${step.round}, ${step.bye ? 'bye' : 'no game'}, '
                        '${storyPlace(step.place)} after it'
                  : 'Round ${step.round}, ${_did(game)} ${game.surname}, '
                        '${storyPlace(step.place)} after it. Open the game',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: game == null ? null : () => actions.openGame(game),
                ),
              ),
            ),
          ),
          Positioned(
            left: chip.box.left,
            top: chip.box.top - top,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Container(
                  width: chip.box.width,
                  height: chip.box.height,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: fill,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    storyPlace(step.place),
                    style: chipStyle.copyWith(color: ink),
                  ),
                ),
              ),
            ),
          ),
          if (game == null)
            Positioned(
              left: names,
              top: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment.centerLeft,
                child: ExcludeSemantics(
                  child: Text(step.bye ? 'Bye' : 'No game', style: quiet),
                ),
              ),
            )
          else
            Positioned(
              left: names,
              right: 16 * u,
              top: 0,
              bottom: 0,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => actions.openOpponent(game.opponent),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PerformanceFlag(
                              game.opponent.countryCode,
                              height: 14 * u,
                            ),
                            SizedBox(width: 8 * u),
                            Flexible(
                              child: SizedBox(
                                height: height,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: 1,
                                  child: PerformanceName(
                                    title: game.opponent.title,
                                    name: game.surname,
                                    style: body,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 6 * u),
                  IgnorePointer(
                    child: Row(
                      children: [
                        if (game.opponentRating > 0)
                          Text('${game.opponentRating}', style: small),
                        SizedBox(width: 9 * u),
                        PerformanceDisc(game, size: 23 * u),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _did(PerformanceGame game) => switch (game.score) {
    1 => 'beat',
    0 => 'lost to',
    .5 => 'drew with',
    _ => 'against',
  };
}

/// What comes after the last finished round of an event that is still on.
class _Next extends StatelessWidget {
  const _Next({
    required this.story,
    required this.actions,
    required this.now,
    required this.u,
  });

  final PerformanceStory story;
  final PerformanceActions actions;
  final DateTime now;
  final double u;

  @override
  Widget build(BuildContext context) {
    final event = story.event!;
    final round = event.roundsDone + 1;
    final total = event.totalRounds;
    final game = story.games
        .where((g) => g.round == round && !g.isDecider)
        .firstOrNull;
    final start = event.nextRoundStart?.toLocal();
    final when = game?.isPlaying ?? false
        ? 'Playing ${game!.surname} now'
        : game?.score != null
        ? 'Played, others are still playing'
        : start == null || (total != null && round > total)
        ? null
        : performanceWhen(context, start, now);
    if (when == null && game == null) return const SizedBox.shrink();
    final style = AppTypography.textSmBold.copyWith(
      fontSize: 15 * u,
      height: 1.3,
      color: context.colors.textPrimary,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: game == null || !game.game.hasStarted
          ? null
          : () => actions.openGame(game),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            game != null && game.score == null && !game.isPlaying
                ? 'Round $round, ${game.surname}'
                : 'Round $round',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          if (when != null)
            SnugText(
              when,
              style: style.copyWith(
                fontSize: 13.5 * u,
                fontWeight: FontWeight.w500,
                color: context.colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

final _weekdayFormat = DateFormat('EEEE');
final _monthDayFormat = DateFormat('MMMM d');

/// "Today at 3:00 PM", "Tomorrow at 15:00", "Friday at 3:00 PM".
String performanceWhen(BuildContext context, DateTime at, DateTime now) {
  final here = now.toLocal();
  final days = DateTime.utc(
    at.year,
    at.month,
    at.day,
  ).difference(DateTime.utc(here.year, here.month, here.day)).inDays;
  final clock = storyClock(context, at);
  return switch (days) {
    0 => 'Today at $clock',
    1 => 'Tomorrow at $clock',
    < 7 => '${_weekdayFormat.format(at)} at $clock',
    _ => '${_monthDayFormat.format(at)} at $clock',
  };
}

/// One line through all places: straight down through a round, across between
/// two of them.
class PerformancePathPainter extends CustomPainter {
  const PerformancePathPainter({
    required this.points,
    required this.color,
    required this.stroke,
    this.turns = const [],
    this.bend = 0,
    this.tail = 0,
  });

  final List<Offset> points;
  final Color color;
  final double stroke;

  /// Where each round begins, the height at which the line goes across. Without
  /// them it bends softly all the way, for rows too low to stand in.
  final List<double> turns;

  /// How far above and below that height a turn reaches.
  final double bend;

  /// Dots after the last place: the event goes on.
  final double tail;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final from = points[i - 1].dx, to = points[i].dx;
      if (turns.isEmpty) {
        final a = points[i - 1].dy, b = points[i].dy, reach = (b - a) * .55;
        path.cubicTo(from, a + reach, to, b - reach, to, b);
        continue;
      }
      final y = turns[i - 1];
      if ((to - from).abs() < .5) continue;
      path.lineTo(from, y - bend);
      if ((to - from).abs() < bend * 2.4) {
        path.cubicTo(from, y, to, y, to, y + bend);
      } else {
        final side = to > from ? bend : -bend;
        path
          ..quadraticBezierTo(from, y, from + side, y)
          ..lineTo(to - side, y)
          ..quadraticBezierTo(to, y, to, y + bend);
      }
    }
    path.lineTo(points.last.dx, points.last.dy);
    canvas.drawPath(path, paint);
    if (tail <= 0) return;
    final from = points.last;
    final dotPaint = Paint()..color = color;
    for (var d = 0.0; d <= tail; d += stroke * 3) {
      canvas.drawCircle(
        Offset(from.dx, from.dy + 26 * stroke / 2.5 + d),
        stroke / 2,
        dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(PerformancePathPainter old) =>
      old.color != color ||
      old.stroke != stroke ||
      old.tail != tail ||
      old.bend != bend ||
      !listEquals(old.points, points) ||
      !listEquals(old.turns, turns);
}

class _End extends StatelessWidget {
  const _End({required this.story});

  final PerformanceStory story;

  @override
  Widget build(BuildContext context) {
    final score = story.pathScore;
    if (score == null) return const SizedBox.shrink();
    final note = story.pathNote;
    final diff = story.ratingDiff;
    final quiet = AppTypography.textSmMedium.copyWith(
      fontSize: 15.f,
      height: 1.4,
      color: context.colors.textSecondary,
    );
    final points = diff == null
        ? null
        : diff == 0
        ? 'Rating unchanged'
        : '${diff > 0 ? 'Gained' : 'Lost'} '
              '${story.estimate ? '≈' : ''}${diff.abs()} rating '
              '${diff.abs() == 1 ? 'point' : 'points'}';
    return Padding(
      padding: EdgeInsets.fromLTRB(20.sp, 20.sp, 20.sp, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            score,
            style: AppTypography.textMdBold.copyWith(
              fontSize: 17.f,
              height: 1.35,
              color: context.colors.textPrimary,
            ),
          ),
          SizedBox(height: 4.sp),
          if (note != null)
            Text(
              note,
              style: quiet.copyWith(color: context.colors.textPrimary),
            ),
          if (story.performance != null)
            Text(
              'Performance ${story.estimate ? '≈' : ''}${story.performance}'
              '${story.tower.rating == null ? '' : ', rated ${story.tower.rating}'}',
              style: quiet,
            ),
          if (points != null)
            Text('$points${story.live ? ' so far' : ''}', style: quiet),
        ],
      ),
    );
  }
}

/// Column headers for who was beaten, drawn, or lost to; rows render lazily
/// below via [SliverList.builder].
class _LanesHeader extends StatelessWidget {
  const _LanesHeader({required this.lanes});

  final List<(String, List<PerformanceGame>)> lanes;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20.sp, 28.sp, 20.sp, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, (title, games)) in lanes.indexed) ...[
            if (index > 0) SizedBox(width: 12.sp),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: AppTypography.textSmMedium.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                  Text(
                    games.isEmpty ? 'nobody' : '${games.length}',
                    style: AppTypography.textXlBold.copyWith(
                      fontSize: games.isEmpty ? 17.f : 24.f,
                      height: games.isEmpty ? 28 / 17 : 28 / 24,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  Divider(
                    height: 17.sp,
                    thickness: .7,
                    color: context.colors.divider,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LanePerson extends StatelessWidget {
  const _LanePerson({required this.game, required this.actions});

  final PerformanceGame game;
  final PerformanceActions actions;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${game.opponent.name}, ${storyPlace(game.opponentEntry!.place)}',
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => actions.openOpponent(game.opponent),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 6.sp),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                PerformanceFace(
                  fideId: game.opponent.fideId,
                  initials: performanceInitials(game.opponent.name),
                  size: 34.sp,
                ),
                SizedBox(width: 8.sp),
                Flexible(
                  child: SnugText(
                    storyPlace(game.opponentEntry!.place),
                    style: AppTypography.textSmBold.copyWith(
                      fontSize: 15.f,
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 5.sp),
            Row(
              children: [
                PerformanceFlag(game.opponent.countryCode, height: 11.sp),
                SizedBox(width: 5.sp),
                Expanded(
                  child: SnugText(
                    storySurname(game.opponent.name),
                    style: AppTypography.textXsMedium.copyWith(
                      fontSize: 13.f,
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
