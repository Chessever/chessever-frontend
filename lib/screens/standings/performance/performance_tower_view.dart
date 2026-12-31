import 'dart:math' as math;

import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:flutter/material.dart';

String _one(double value) =>
    performancePoints(double.parse(value.abs().toStringAsFixed(1)));

/// The Performance tab: the points against what the ratings expected, game by
/// game. Every game adds a block to the right (better) or to the left (worse).
/// A sliver so long blitz towers build their rungs lazily on scroll.
class PerformanceTowerView extends StatelessWidget {
  const PerformanceTowerView({
    super.key,
    required this.story,
    required this.actions,
    this.availableWidth,
  });

  final PerformanceStory story;
  final PerformanceActions actions;
  final double? availableWidth;

  @override
  Widget build(BuildContext context) {
    final width = math.min(
      availableWidth ?? MediaQuery.sizeOf(context).width,
      performanceColumn,
    );
    final u = math.min(width / 393, 1.4);
    // Forty blitz games would be a very tall tower: a knockout is
    // compared match by match.
    return CappedTextScale(
      maxScale: 1.1,
      child: story.isKnockout
          ? SliverToBoxAdapter(
              child: Center(
                child: SizedBox(
                  width: width,
                  child: _Matches(story: story, actions: actions, u: u),
                ),
              ),
            )
          : _TowerSlivers(
              story: story,
              actions: actions,
              width: width,
              u: u,
            ),
    );
  }
}

/// "7.9 expected of a 2594 in these 13 games" and "10 scored, 2.1 above".
class _Number extends StatelessWidget {
  const _Number({
    required this.tower,
    required this.expected,
    required this.u,
    this.alignEnd = false,
  });

  final PerformanceTower tower;
  final bool expected;
  final double u;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final quiet = AppTypography.textXsMedium.copyWith(
      fontSize: 13 * u,
      height: 1.31,
      color: colors.textSecondary,
    );
    final d = tower.difference;
    final games =
        '${tower.games == 1 ? 'in this' : 'in these ${tower.games}'} '
        '${tower.games == 1 ? 'game' : 'games'}';
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          expected
              ? tower.expected.toStringAsFixed(1)
              : performancePoints(tower.scored),
          style: AppTypography.displayXsBold.copyWith(
            fontSize: 35 * u,
            height: 38 / 35,
            letterSpacing: -.7,
            color: expected ? colors.textSecondary : colors.textPrimary,
          ),
        ),
        for (final line
            in expected
                ? [
                    TextSpan(
                      text: tower.rating == null
                          ? 'expected from the ratings'
                          : 'expected of a ${tower.rating}',
                    ),
                    TextSpan(text: games),
                  ]
                : [
                    TextSpan(
                      children: [
                        const TextSpan(text: 'scored, '),
                        if (d.abs() < .1)
                          const TextSpan(text: 'as expected')
                        else
                          TextSpan(
                            text: '${_one(d)} ${d > 0 ? 'above' : 'below'}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: d > 0 ? colors.success : colors.danger,
                            ),
                          ),
                      ],
                    ),
                    if (tower.standing.isNotEmpty)
                      TextSpan(text: tower.standing),
                  ])
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(line, maxLines: 1, style: quiet),
          ),
      ],
    );
  }
}

class _TowerSlivers extends StatelessWidget {
  const _TowerSlivers({
    required this.story,
    required this.actions,
    required this.width,
    required this.u,
  });

  final PerformanceStory story;
  final PerformanceActions actions;
  final double width;
  final double u;

  @override
  Widget build(BuildContext context) {
    final tower = story.tower;
    final middle = 17 * u;
    final side = width / 2 - middle;
    final up = tower.difference >= 0;
    final style = AppTypography.textSmBold.copyWith(fontSize: 15 * u);

    // The largest scale at which every name and number still fits.
    final names = {
      for (final rung in tower.rungs)
        if (rung.game case final game?)
          game:
              performanceTextWidth(
                context,
                '${game.opponent.title} ${game.surname}',
                style,
              ) +
              24 * u,
    };
    final unit = [60.0, 48.0, 38.0, 30.0, 24.0, 18.0]
        .map((size) => size * u)
        .firstWhere(
          (unit) => tower.rungs.every((rung) {
            final out =
                math.max(
                  0.0,
                  math.max(rung.side * rung.from, rung.side * rung.to),
                ) *
                unit;
            final back =
                math.max(
                  0.0,
                  math.max(-rung.side * rung.from, -rung.side * rung.to),
                ) *
                unit;
            final keep = _kept(rung).abs() * unit;
            return out <= side - 5 * u &&
                (out + 40 * u <= side || keep >= 44 * u) &&
                back + 10 * u + (names[rung.game] ?? 100 * u) * .82 <=
                    side - 7 * u;
          }),
          orElse: () => 14 * u,
        );

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Center(
            child: SizedBox(
              width: width,
              child: Column(
                children: [
                  SizedBox(height: 16.sp),
                  SizedBox(
                    height: context.textExtent(76 * u),
                    child: Stack(
                      children: [
                        Positioned(
                          left: side,
                          width: middle * 2,
                          top: 0,
                          bottom: 0,
                          child: ColoredBox(color: context.colors.surface),
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  left: performanceGutter,
                                  right: 10 * u,
                                ),
                                child: _Number(
                                  tower: tower,
                                  expected: up,
                                  u: u,
                                  alignEnd: true,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: middle * 2,
                              child: CustomPaint(
                                painter: _ArrowPainter(
                                  color: context.colors.textTertiary,
                                  u: u,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  left: 10 * u,
                                  right: performanceGutter,
                                ),
                                child: _Number(
                                  tower: tower,
                                  expected: !up,
                                  u: u,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverList.builder(
          itemCount: tower.rungs.length,
          itemBuilder: (context, index) => Center(
            child: SizedBox(
              width: width,
              child: _Rung(
                rung: tower.rungs[index],
                actions: actions,
                width: width,
                side: side,
                middle: middle,
                unit: unit,
                u: u,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(child: PerformanceLinks(actions: actions)),
      ],
    );
  }
}

/// The part of the tower this game stands on.
double _kept(PerformanceRung rung) => rung.from * rung.to > 0
    ? (rung.from.abs() < rung.to.abs() ? rung.from : rung.to)
    : 0;

class _Rung extends StatelessWidget {
  const _Rung({
    required this.rung,
    required this.actions,
    required this.width,
    required this.side,
    required this.middle,
    required this.unit,
    required this.u,
  });

  final PerformanceRung rung;
  final PerformanceActions actions;
  final double width;

  /// The room on each side of the middle column.
  final double side;
  final double middle;
  final double unit;
  final double u;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final game = rung.game;
    final change = rung.change;
    final right = side + 34 * u;
    final kept = _kept(rung);
    final loud = change.abs() >= .45;

    // A block from [a] to [b] on one side of the level.
    Widget block(double a, double b, Color color, {double inset = 0}) {
      final low = math.min(a, b), high = math.max(a, b);
      return Stack(
        children: [
          if (high > 0)
            Positioned(
              left: right + math.max(0, low) * unit,
              width: (high - math.max(0, low)) * unit,
              top: inset,
              bottom: inset,
              child: ColoredBox(color: color),
            ),
          if (low < 0)
            Positioned(
              left: side + low * unit,
              width: (math.min(0, high) - low) * unit,
              top: inset,
              bottom: inset,
              child: ColoredBox(color: color),
            ),
        ],
      );
    }

    Color faint(Color color) =>
        Color.alphaBlend(color.withValues(alpha: .28), colors.background);
    final out =
        math.max(0.0, math.max(rung.side * rung.from, rung.side * rung.to)) *
        unit;
    final back =
        math.max(0.0, math.max(-rung.side * rung.from, -rung.side * rung.to)) *
        unit;
    final outside = out + 40 * u <= side;
    final numberAt = outside ? out + 8 * u : kept.abs() * unit - 7 * u - 40 * u;
    final number = change.abs() < .05
        ? '0'
        : performanceSigned(change, digits: 1);
    final numberOnRight = rung.side > 0;
    final namesOnLeft = rung.side > 0;

    final numberText = Text(
      number,
      maxLines: 1,
      textAlign: outside == numberOnRight ? TextAlign.left : TextAlign.right,
      style: (loud ? AppTypography.textXsBold : AppTypography.textXsMedium)
          .copyWith(
            fontSize: 13 * u,
            color: loud || !outside ? colors.textPrimary : colors.textSecondary,
          ),
    );
    final sub = AppTypography.textXsMedium.copyWith(
      fontSize: 12.5 * u,
      height: 1.28,
      color: colors.textTertiary,
    );
    final round = rung.round == null
        ? game?.title ?? ''
        : 'Round ${rung.round}';

    return SizedBox(
      height: 44 * u,
      child: Stack(
        children: [
          Positioned(
            left: side,
            width: middle * 2,
            top: 0,
            bottom: 0,
            child: ColoredBox(color: colors.surface),
          ),
          if (kept != 0)
            Positioned.fill(
              child: block(
                0,
                kept,
                faint(kept > 0 ? colors.success : colors.danger),
              ),
            ),
          if (change != 0)
            Positioned.fill(
              child: block(
                rung.from,
                rung.to,
                change > 0 ? colors.success : colors.danger,
                inset: 1 * u,
              ),
            ),
          if (game != null)
            Positioned.fill(
              child: Semantics(
                button: true,
                label:
                    'Open the game: $round against ${game.opponent.name}, '
                    '$number against expected',
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: () => actions.openGame(game)),
                ),
              ),
            ),
          Center(
            child: IgnorePointer(
              child: game == null
                  ? Container(
                      width: 6 * u,
                      height: 6 * u,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.dividerStrong,
                      ),
                    )
                  : PerformanceDisc(game, size: 27 * u),
            ),
          ),
          if (game != null && !game.unplayed && game.expected != null)
            Positioned(
              left: numberOnRight ? right + numberAt : null,
              right: numberOnRight ? null : right + numberAt,
              width: 40 * u,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Align(
                  alignment: outside == numberOnRight
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: numberText,
                ),
              ),
            ),
          Positioned(
            left: namesOnLeft ? 0 : right + back + 2 * u,
            right: namesOnLeft ? right + back + 2 * u : 0,
            top: 0,
            bottom: 0,
            child: Align(
              alignment: namesOnLeft
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: Semantics(
                button: game != null,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: game == null
                      ? null
                      : () => actions.openOpponent(game.opponent),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8 * u),
                    child: Column(
                      mainAxisSize: MainAxisSize.max,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: namesOnLeft
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.start,
                      children: [
                        if (game != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PerformanceFlag(
                                game.opponent.countryCode,
                                height: 12 * u,
                              ),
                              SizedBox(width: 6 * u),
                              Flexible(
                                child: PerformanceName(
                                  title: game.opponent.title,
                                  name: game.surname,
                                  minScale: .74,
                                  style:
                                      (loud
                                              ? AppTypography.textSmBold
                                              : AppTypography.textSmMedium)
                                          .copyWith(
                                            fontSize: 15 * u,
                                            height: 1.2,
                                            color: colors.textPrimary,
                                          ),
                                ),
                              ),
                            ],
                          ),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: round,
                                style: TextStyle(color: colors.textSecondary),
                              ),
                              TextSpan(
                                text:
                                    '\u2002${game == null
                                        ? 'no game'
                                        : game.unplayed
                                        ? 'not played'
                                        : game.opponentRating > 0
                                        ? '${game.opponentRating}'
                                        : 'no rating'}',
                              ),
                            ],
                          ),
                          maxLines: 1,
                          style: sub,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter({required this.color, required this.u});

  final Color color;
  final double u;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2 * u
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final x = size.width / 2, end = size.height - 6 * u;
    canvas
      ..drawLine(Offset(x, 18 * u), Offset(x, end), paint)
      ..drawPath(
        Path()
          ..moveTo(x - 6 * u, end - 6 * u)
          ..lineTo(x, end)
          ..lineTo(x + 6 * u, end - 6 * u),
        paint,
      );
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.color != color || old.u != u;
}

/// The same comparison for a knockout, one bar per match.
class _Matches extends StatelessWidget {
  const _Matches({required this.story, required this.actions, required this.u});

  final PerformanceStory story;
  final PerformanceActions actions;
  final double u;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: 18 * u),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Number(tower: story.tower, expected: true, u: u),
                  ),
                  SizedBox(width: 12 * u),
                  Expanded(
                    child: _Number(tower: story.tower, expected: false, u: u),
                  ),
                ],
              ),
              SizedBox(height: 6 * u),
              for (final match in story.matches)
                if (match.finished > 0 && match.expected > 0)
                  PerformancePanel(
                    u: u,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PerformanceMatchTop(
                          match: match,
                          u: u,
                          end: performanceMatchResult(match, withScore: true),
                          endColor: colors.textSecondary,
                        ),
                        PerformanceMatchOpponent(
                          match: match,
                          u: u,
                          actions: actions,
                        ),
                        SizedBox(height: 4 * u),
                        LayoutBuilder(
                          builder: (context, box) {
                            final n = match.finished;
                            final mine = math.min(1.0, match.mine / n);
                            final mark = math.min(1.0, match.expected / n);
                            final below = match.mine < match.expected;
                            final points = performancePoints(match.mine);
                            final bold = AppTypography.textSmBold.copyWith(
                              fontSize: 15 * u,
                            );
                            // A short bar has its number beside it.
                            final filled = box.maxWidth * mine;
                            final inside =
                                filled >=
                                performanceTextWidth(context, points, bold) +
                                    18 * u;
                            final label =
                                'expected ${match.expected.toStringAsFixed(1)}';
                            final style = AppTypography.textXsMedium.copyWith(
                              fontSize: 13 * u,
                              color: colors.textSecondary,
                            );
                            final wide = performanceTextWidth(
                              context,
                              label,
                              style,
                            );
                            final at = math.max(
                              0.0,
                              math.min(
                                box.maxWidth * mark - wide / 2,
                                box.maxWidth - wide,
                              ),
                            );
                            return SizedBox(
                              height: context.textExtent(54 * u),
                              child: Stack(
                                children: [
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    top: 0,
                                    height: 28 * u,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        6 * u,
                                      ),
                                      child: ColoredBox(
                                        color: context.isLightTheme
                                            ? colors.surfaceRecessed
                                            : const Color(0xFF252527),
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: FractionallySizedBox(
                                            widthFactor: mine,
                                            heightFactor: 1,
                                            child: ColoredBox(
                                              color: below
                                                  ? colors.danger
                                                  : colors.success,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 9 * u + (inside ? 0 : filled),
                                    top: 0,
                                    height: 28 * u,
                                    child: Center(
                                      child: Text(
                                        points,
                                        style: bold.copyWith(
                                          color: !inside
                                              ? colors.textPrimary
                                              : below || context.isLightTheme
                                              ? Colors.white
                                              : const Color(0xFF04160A),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: math.min(
                                      math.max(0.0, box.maxWidth * mark - 1),
                                      box.maxWidth - 2,
                                    ),
                                    top: -2 * u,
                                    height: 34 * u,
                                    width: 2,
                                    child: ColoredBox(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  Positioned(
                                    left: at,
                                    top: 36 * u,
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      style: style,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        PerformanceLinks(actions: actions),
      ],
    );
  }
}

/// A match on its own ground.
class PerformancePanel extends StatelessWidget {
  const PerformancePanel({super.key, required this.u, required this.child});

  final double u;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.only(top: 12 * u),
    padding: EdgeInsets.fromLTRB(12 * u, 13 * u, 12 * u, 14 * u),
    decoration: BoxDecoration(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(14 * u),
    ),
    child: child,
  );
}

/// "Won 14–7", "Lost", "3–2 now"; empty before the first game.
String performanceMatchResult(
  PerformanceMatch match, {
  bool withScore = false,
}) {
  final score =
      '${performancePoints(match.mine)}–${performancePoints(match.theirs)}';
  if (match.won == null) {
    return match.isLive
        ? 'Now'
        : match.hasStarted
        ? withScore
              ? score
              : ''
        : 'Next';
  }
  final word = match.won! ? 'Won' : 'Lost';
  return withScore ? '$word $score' : word;
}

class PerformanceMatchTop extends StatelessWidget {
  const PerformanceMatchTop({
    super.key,
    required this.match,
    required this.u,
    required this.end,
    required this.endColor,
    this.endBold = false,
  });

  final PerformanceMatch match;
  final double u;
  final String end;
  final Color endColor;
  final bool endBold;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.textSmMedium.copyWith(
      fontSize: 14 * u,
      height: 1.36,
      color: context.colors.textSecondary,
    );
    return Row(
      children: [
        Expanded(
          child: Text(
            match.stage,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        Text(
          end,
          style: style.copyWith(
            color: endColor,
            fontWeight: endBold ? FontWeight.w700 : null,
          ),
        ),
      ],
    );
  }
}

class PerformanceMatchOpponent extends StatelessWidget {
  const PerformanceMatchOpponent({
    super.key,
    required this.match,
    required this.u,
    required this.actions,
    this.end,
  });

  final PerformanceMatch match;
  final double u;
  final PerformanceActions actions;
  final Widget? end;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => actions.openOpponent(match.opponent),
      child: SizedBox(
        height: 44 * u,
        child: Row(
          children: [
            PerformanceFlag(match.opponent.countryCode, height: 15 * u),
            SizedBox(width: 8 * u),
            Expanded(
              child: PerformanceName(
                title: match.opponent.title,
                name: match.games.first.surname,
                rating: match.opponentRating,
                minScale: .7,
                style: AppTypography.textMdBold.copyWith(
                  fontSize: 17 * u,
                  color: context.colors.textPrimary,
                ),
              ),
            ),
            if (end != null) ...[SizedBox(width: 8 * u), end!],
          ],
        ),
      ),
    ),
  );
}
