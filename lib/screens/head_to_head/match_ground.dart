import 'dart:math' as math;

import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/head_to_head/player_ground.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

/// A match on the players' own grounds. The line between them starts in the
/// middle at the bottom and leans, game by game, away from whoever wins: the
/// ground each one holds is their lead.
class MatchGround extends StatelessWidget {
  const MatchGround({
    super.key,
    required this.a,
    required this.b,
    required this.aName,
    required this.bName,
    required this.aGround,
    required this.bGround,
    required this.results,
    required this.reached,
    required this.labelOf,
    required this.onGame,
    this.trying = false,
    this.out,
    this.nowLabel,
    this.onReveal,
  });

  final PlayerCard a;
  final PlayerCard b;
  final String aName;
  final String bName;
  final Color aGround;
  final Color bGround;

  /// Points of [a] in every finished game, first game first.
  final List<double> results;

  /// How many of [results] the page has reached.
  final int reached;

  /// The last of [results] is only what the reader tries.
  final bool trying;

  /// Who won the match (true for [a]), once it is over.
  final bool? out;

  /// "Game 4, now", while a game is being played.
  final String? nowLabel;
  final String Function(int index) labelOf;
  final ValueChanged<int> onGame;

  /// No Spoilers hides finished games: shows them.
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _match(context, box.biggest));

  /// Everything that stands still while the line moves is made here, once for
  /// a match of this size: the two grounds with their photos, the hearts and
  /// the labels. The frames of the move only place them.
  Widget _match(BuildContext context, Size size) {
    final leads = <double>[0];
    for (final points in results) {
      leads.add(leads.last + (points - .5) * 2);
    }
    final now = nowLabel != null && !trying;
    final rows = results.length + (now ? 1 : 0);
    final span = [
      2.0,
      for (final lead in leads)
        lead.abs() + (now && lead == leads.last ? 1 : 0),
    ].reduce(math.max);
    final width = size.width;
    final height = size.height;
    double x(double lead) => width * (.5 + .215 * lead / span);
    // The faces get what the games leave them, within limits.
    final names = (height - (60 + rows * sized(46))).clamp(
      height * (height < 250 ? .42 : .5),
      height * .7,
    );
    final bottom = height - 22;
    final step = rows == 0 ? 0.0 : (bottom - names - 36) / rows;
    double y(num index) => bottom - index * step;
    final started = results.isNotEmpty || nowLabel != null;
    final roomy = step >= 18;

    // The photos are as wide as the sides are where the line comes to rest:
    // one that grew with the line would be fitted again on every frame.
    final rest = x(leads[reached.clamp(0, results.length)]);
    final aSide = _side(a, aGround, rest, width, names, out == false);
    final bSide = _side(b, bGround, width - rest, width, names, out == true);
    final aHeart = PlayerHeart(player: a);
    final bHeart = PlayerHeart(player: b);
    final breath = RepaintBoundary(child: _Now(color: context.colors.brand));
    // The scores and labels change only as the line passes a game.
    final passed = <int, (Widget, Widget, List<Widget>)>{};
    (Widget, Widget, List<Widget>) at(int shown) => passed[shown] ??= () {
      var aPoints = 0.0;
      for (var i = 0; i < shown; i++) {
        aPoints += results[i];
      }
      return (
        _Score(
          player: a,
          name: aName,
          points: started && onReveal == null ? aPoints : null,
          faded: out == false,
          large: names > 150,
        ),
        _Score(
          player: b,
          name: bName,
          points: started && onReveal == null ? shown - aPoints : null,
          faded: out == true,
          large: names > 150,
          right: true,
        ),
        [
          if (roomy)
            for (var i = 1; i <= results.length; i++)
              if (!(trying && i == results.length))
                _label(
                  context,
                  text: results[i - 1] == .5
                      ? '${labelOf(i - 1)} drawn'
                      : 'Won ${_lower(labelOf(i - 1))}',
                  // A win is told on the winner's side; a draw where the
                  // ground is wider.
                  left: results[i - 1] == .5
                      ? leads[i] >= 0
                      : results[i - 1] == 1,
                  strong: results[i - 1] != .5,
                  line: x(leads[i]),
                  y: y(i),
                  width: width,
                  visible: i <= shown,
                  onTap: () => onGame(i - 1),
                ),
        ],
      );
    }();

    return TweenAnimationBuilder<double>(
      tween: Tween(end: reached.toDouble()),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 520),
      curve: Curves.easeInOut,
      builder: (context, position, _) {
        final whole = position.floor().clamp(0, results.length);
        final part = position - whole;
        final next = math.min(whole + 1, results.length);
        final lead = leads[whole] + (leads[next] - leads[whole]) * part;
        final line = x(lead);

        final path = Path()
          ..moveTo(x(0), height + 4)
          ..lineTo(x(0), bottom);
        var from = Offset(x(0), bottom);
        void curveTo(Offset to) {
          final middle = (from.dy + to.dy) / 2;
          path.cubicTo(from.dx, middle, to.dx, middle, to.dx, to.dy);
          from = to;
        }

        for (var i = 1; i <= whole; i++) {
          curveTo(Offset(x(leads[i]), y(i)));
        }
        if (part > 0 && next > whole) curveTo(Offset(line, y(whole + part)));
        path.lineTo(line, -4);

        final shown = position.round().clamp(0, results.length);
        final (aScore, bScore, labels) = at(shown);

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The right ground goes under the whole line, wherever it leans.
              ColoredBox(color: out == true ? fadedGround(bGround) : bGround),
              ClipRect(
                clipper: _Between(line, width),
                child: Transform.translate(
                  // Each photo stands in the middle of its side.
                  offset: Offset(line / 2, 0),
                  child: bSide,
                ),
              ),
              ClipPath(
                clipper: _LeftOf(
                  path,
                  at: position,
                  results: results,
                  rows: rows,
                  width: width,
                  height: height,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: out == false ? fadedGround(aGround) : aGround,
                    ),
                    ClipRect(
                      clipper: _Between(0, line),
                      child: Transform.translate(
                        offset: Offset((line - width) / 2, 0),
                        child: aSide,
                      ),
                    ),
                  ],
                ),
              ),
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _LinePainter(
                      path: path,
                      at: position,
                      color: context.colors.brand,
                      dotted: !started,
                      dots: [
                        for (var i = 1; i <= shown; i++)
                          (Offset(x(leads[i]), y(i)), results[i - 1] == .5),
                      ],
                      big: !roomy ? 4.0 : 6.5,
                      small: !roomy ? 2.6 : 4.6,
                    ),
                  ),
                ),
              ),
              Positioned(left: 0, top: 0, child: aHeart),
              Positioned(right: 0, top: 0, child: bHeart),
              Positioned(
                left: 14,
                width: math.max(0, line - 24),
                bottom: height - names - 8,
                child: aScore,
              ),
              Positioned(
                right: 14,
                width: math.max(0, width - line - 24),
                bottom: height - names - 8,
                child: bScore,
              ),
              ...labels,
              if (now) ...[
                if (shown == results.length)
                  Positioned(left: line - 10, top: y(rows) - 10, child: breath),
                _label(
                  context,
                  text: nowLabel!,
                  left: leads.last < 0,
                  strong: true,
                  line: x(leads.last),
                  y: y(rows),
                  width: width,
                  visible: shown == results.length,
                  near: true,
                  onTap: () => onGame(results.length),
                ),
              ],
              if (onReveal case final reveal?)
                Positioned(
                  left: 0,
                  right: 0,
                  top: names + 24,
                  child: Center(
                    child: ResultPill(text: 'Show results', onTap: reveal),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// A side's ground over the full [width] of the match, its photo in the
  /// middle and as wide as a side of [side] wants it.
  Widget _side(
    PlayerCard player,
    Color ground,
    double side,
    double width,
    double names,
    bool faded,
  ) => RepaintBoundary(
    child: PlayerGround(
      player: player,
      ground: ground,
      faded: faded,
      photoHeight: names * 1.1,
      photoWidth: math.max(side * 1.02, names * .86),
    ),
  );

  Widget _label(
    BuildContext context, {
    required String text,
    required bool left,
    required bool strong,
    required double line,
    required double y,
    required double width,
    required bool visible,
    required VoidCallback onTap,
    bool near = false,
  }) {
    // Wins stand at the edge of the winner's ground, the rest at the line.
    final edge = strong && !near;
    return Positioned(
      top: y - 20,
      height: 40,
      left: left ? 14 : line + 16,
      right: left ? width - line + 16 : 14,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Align(
                alignment: left == edge
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    text,
                    style: AppTypography.textXsMedium.copyWith(
                      fontSize: 13.f,
                      height: 1.2,
                      color: Colors.white.withValues(alpha: strong ? 1 : .72),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _lower(String text) =>
      text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);
}

class _Score extends StatelessWidget {
  const _Score({
    required this.player,
    required this.name,
    required this.points,
    required this.faded,
    this.right = false,
    this.large = true,
  });

  final PlayerCard player;
  final String name;

  /// Smaller where the faces have little height.
  final bool large;
  final double? points;
  final bool faded;
  final bool right;

  @override
  Widget build(BuildContext context) {
    final ink = Colors.white.withValues(alpha: faded ? .55 : 1);
    final federation = player.countryCode.trim().isNotEmpty
        ? player.countryCode
        : player.federation;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: right
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (points case final score?)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              pointsText(score),
              textScaler: TextScaler.noScaling,
              style: AppTypography.displayLgBold.copyWith(
                fontSize: large ? sized(44) : 32,
                height: 1.05,
                color: ink,
                shadows: const [
                  Shadow(color: Color(0x99000000), blurRadius: 14),
                ],
              ),
            ),
          ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (federation.trim().isNotEmpty) ...[
                FederationFlag(
                  federation: federation,
                  width: 18,
                  height: 13.5,
                  borderRadius: BorderRadius.circular(1.5),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                name,
                maxLines: 1,
                style: AppTypography.textMdBold.copyWith(
                  fontSize: 17.f,
                  height: 22 / 17,
                  color: ink,
                  shadows: const [
                    Shadow(color: Color(0x99000000), blurRadius: 10),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The game being played: a dot that breathes on the line.
class _Now extends StatefulWidget {
  const _Now({required this.color});

  final Color color;

  @override
  State<_Now> createState() => _NowState();
}

class _NowState extends State<_Now> with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _breath.stop();
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: .9, end: .4).animate(_breath),
    child: CircleAvatar(radius: 10, backgroundColor: widget.color),
  );
}

/// The full height between two upright lines.
class _Between extends CustomClipper<Rect> {
  const _Between(this.left, this.right);

  final double left;
  final double right;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(left, 0, right, size.height);

  @override
  bool shouldReclip(_Between old) => old.left != left || old.right != right;
}

class _LeftOf extends CustomClipper<Path> {
  const _LeftOf(
    this.line, {
    required this.at,
    required this.results,
    required this.rows,
    required this.width,
    required this.height,
  });

  final Path line;
  final double at;

  /// What bends the line: the results themselves, since another outcome of
  /// the same game leaves every number below as it was.
  final List<double> results;

  /// How many games share the height.
  final int rows;
  final double width;
  final double height;

  @override
  Path getClip(Size size) => Path.from(line)
    ..lineTo(-4, -4)
    ..lineTo(-4, size.height + 4)
    ..close();

  @override
  bool shouldReclip(_LeftOf old) =>
      old.at != at ||
      old.rows != rows ||
      old.width != width ||
      old.height != height ||
      !listEquals(old.results, results);
}

class _LinePainter extends CustomPainter {
  const _LinePainter({
    required this.path,
    required this.at,
    required this.color,
    required this.dotted,
    required this.dots,
    required this.big,
    required this.small,
  });

  final Path path;
  final double at;
  final Color color;
  final bool dotted;

  /// Where each game stands on the line, and whether it was a draw.
  final List<(Offset, bool)> dots;
  final double big;
  final double small;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    if (dotted) {
      // Nothing was played, so the line is upright in the middle.
      final x = size.width / 2;
      for (var y = size.height + 4; y > -4; y -= 9) {
        canvas.drawLine(Offset(x, y), Offset(x, math.max(y - 2, -4)), stroke);
      }
    } else {
      canvas.drawPath(path, stroke);
    }
    final drawnDot = Paint()..color = const Color(0xFF9A9AA0);
    final wonDot = Paint()..color = Colors.white;
    for (final (i, (at, drawn)) in dots.indexed) {
      final last = i == dots.length - 1;
      canvas.drawCircle(at, last ? big : small, drawn ? drawnDot : wonDot);
      if (last) canvas.drawCircle(at, big, stroke);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.at != at ||
      old.color != color ||
      old.dotted != dotted ||
      old.big != big ||
      old.small != small ||
      !listEquals(old.dots, dots);
}
