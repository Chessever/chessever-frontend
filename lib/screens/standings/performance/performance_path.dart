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

  /// Everybody met, by the place they came in, with every game against them.
  static List<List<PerformanceGame>> _met(PerformanceStory story) {
    final by = <String, List<PerformanceGame>>{};
    for (final game in story.games) {
      if (!game.counts || game.score == null || game.opponentEntry == null) {
        continue;
      }
      (by[performancePlainName(game.opponent.name)] ??= []).add(game);
    }
    return by.values.toList()..sort(
      (a, b) =>
          a.first.opponentEntry!.place.compareTo(b.first.opponentEntry!.place),
    );
  }

  @override
  Widget build(BuildContext context) {
    final met = _met(story);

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
                    if (met.isNotEmpty) _MetHeader(met: met),
                  ],
                ),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: met.length,
            itemBuilder: (context, index) => Center(
              child: SizedBox(
                width: width,
                child: _MetPerson(games: met[index], actions: actions),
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
      from: 48 * u,
      to: 106 * u,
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
    final small = quiet.copyWith(
      fontSize: 14 * u,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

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
              right: 20 * u,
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
              right: 20 * u,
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
    // The performance and the rating stand in the tabs right above.
    final note = story.pathNote;
    final quiet = AppTypography.textSmMedium.copyWith(
      fontSize: 15.f,
      height: 1.4,
      color: context.colors.textPrimary,
    );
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
          if (note != null) ...[
            SizedBox(height: 4.sp),
            Text(note, style: quiet),
          ],
        ],
      ),
    );
  }
}

/// "Who they met", and how it went in a line.
class _MetHeader extends StatelessWidget {
  const _MetHeader({required this.met});

  final List<List<PerformanceGame>> met;

  @override
  Widget build(BuildContext context) {
    final games = met.expand((games) => games);
    int count(double score) => games.where((g) => g.score == score).length;
    final line = [
      if (count(1) case final n when n > 0) 'beat $n',
      if (count(.5) case final n when n > 0) 'drew with $n',
      if (count(0) case final n when n > 0) 'lost to $n',
    ].join(', ');
    return Padding(
      padding: EdgeInsets.fromLTRB(
        performanceGutter,
        28.sp,
        performanceGutter,
        8.sp,
      ),
      // Large text puts the line under the heading instead of breaking it.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12.sp,
        children: [
          Text(
            'Who they met',
            style: AppTypography.textMdBold.copyWith(
              fontSize: 17.f,
              color: context.colors.textPrimary,
            ),
          ),
          Text(
            '${line.substring(0, 1).toUpperCase()}${line.substring(1)}',
            style: AppTypography.textSmMedium.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetPerson extends StatelessWidget {
  const _MetPerson({required this.games, required this.actions});

  final List<PerformanceGame> games;
  final PerformanceActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final game = games.first;
    final place = storyPlace(game.opponentEntry!.place);
    return Semantics(
      button: true,
      label: '${game.opponent.name}, $place',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => actions.openOpponent(game.opponent),
        child: SizedBox(
          height: context.textExtent(48.sp),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: performanceGutter),
            child: Row(
              children: [
                SizedBox(
                  width: 38.sp,
                  child: Text(
                    place,
                    style: AppTypography.textSmMedium.copyWith(
                      fontSize: 14.f,
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                PerformanceFace(
                  fideId: game.opponent.fideId,
                  initials: performanceInitials(game.opponent.name),
                  size: 34.sp,
                ),
                SizedBox(width: 12.sp),
                PerformanceFlag(game.opponent.countryCode, height: 13.sp),
                SizedBox(width: 8.sp),
                Expanded(
                  child: PerformanceName(
                    title: game.opponent.title,
                    name: storySurname(game.opponent.name),
                    style: AppTypography.textSmBold.copyWith(
                      fontSize: 15.f,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                for (final game in games) ...[
                  SizedBox(width: 6.sp),
                  PerformanceDisc(game, size: 26.sp),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
