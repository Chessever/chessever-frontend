import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/head_to_head/player_ground.dart' show sized;
import 'package:chessever2/screens/head_to_head/shirt_color.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

const _move = Duration(milliseconds: 700);
const _curve = Cubic(.3, .7, .2, 1);

final _monthYear = DateFormat('MMM yyyy');

/// How often two players met and who won: each side's ground is their share
/// of all the points. It is the same bar while a game is being played, and
/// moves when a result comes in; a green +1 marks what this game added.
class ScoreBar extends StatelessWidget {
  const ScoreBar({
    super.key,
    required this.history,
    required this.aGround,
    required this.bGround,
    required this.aName,
    required this.bName,
    required this.aRating,
    required this.bRating,
    this.unit = 'game',
    this.compact = false,
    this.onAllGames,
    this.top,
  });

  static double get height => sized(114);
  static double get compactHeight => sized(92);

  /// Null while the past is loading.
  final HeadToHeadHistory? history;
  final Color aGround;
  final Color bGround;
  final String aName;
  final String bName;
  final int aRating;
  final int bRating;

  /// What the added games are: this "game" or this "match".
  final String unit;
  final bool compact;
  final VoidCallback? onAllGames;

  /// The line over the bar, for a page whose headline already says part of
  /// the usual one.
  final String? top;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final past = history;
    final small = AppTypography.textXsRegular.copyWith(
      fontSize: 13.f,
      height: 17 / 13,
      color: colors.textSecondary,
    );
    final boxHeight = compact ? compactHeight : height;
    if (past == null) {
      return SizedBox(
        height: boxHeight,
        child: Center(
          child: Container(
            height: sized(42),
            margin: const EdgeInsets.only(top: 4),
            color: colors.surface,
          ),
        ),
      );
    }

    final total = past.total;
    final met = total.games > 0;
    final expected = met ? null : expectedScore(aRating, bRating);
    if (!met && expected == null) {
      return SizedBox(
        height: boxHeight,
        child: Center(
          child: Text(
            this.top ?? 'Their first game',
            style: AppTypography.textSmBold.copyWith(color: colors.textPrimary),
          ),
        ),
      );
    }
    final share = met ? total.aPoints / total.games : expected!;
    final percent = (share * 100).round();
    final added = past.added;
    final last = past.last;
    final classical = classicalText(past);

    final top =
        this.top ??
        (met ? metText(past) : 'Their first game. What the ratings expect:');
    final foot = !met
        ? '$aRating against $bRating'
        : added.games > 0
        ? null
        : [
            if (last != null)
              last.points == .5
                  ? 'Last time a draw, ${_monthYear.format(last.day)}'
                  : 'Last time ${last.points == 1 ? aName : bName} won, '
                        '${_monthYear.format(last.day)}',
            ?classical,
          ].join('\n');

    return Semantics(
      container: true,
      button: onAllGames != null && met,
      label: met
          ? '$top. $aName ${total.aWins} wins, ${total.draws} draws, '
                '$bName ${total.bWins} wins'
          : '$top $aName $percent%, $bName ${100 - percent}%',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: met ? onAllGames : null,
        excludeFromSemantics: true,
        child: ExcludeSemantics(
          child: SizedBox(
            height: boxHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: sized(compact ? 26 : 31),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Align(
                      alignment: const Alignment(-1, .5),
                      child: Text(
                        top,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.textSmMedium.copyWith(
                          height: 18 / 14,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: sized(compact ? 38 : 42),
                  child: _Ground(
                    share: share.clamp(.24, .76),
                    left: lifted(aGround),
                    right: lifted(bGround),
                    a: met
                        ? _Number(
                            '${total.aWins}',
                            total.aWins == 1 ? 'win' : 'wins',
                            added.aWins,
                          )
                        : _Number('$percent%', '', 0),
                    b: met
                        ? _Number(
                            '${total.bWins}',
                            total.bWins == 1 ? 'win' : 'wins',
                            added.bWins,
                            mirrored: true,
                          )
                        : _Number('${100 - percent}%', '', 0, mirrored: true),
                    draws: total.draws,
                    newDraws: added.draws,
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 5, 14, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: foot == null
                              ? Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: '+${added.games}',
                                        style: small.copyWith(
                                          color: colors.success,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      TextSpan(text: ' from this $unit'),
                                    ],
                                  ),
                                  style: small,
                                )
                              : Text(
                                  foot,
                                  style: small,
                                  maxLines: compact ? 1 : 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                        ),
                        if (met && total.games > 1 && onAllGames != null)
                          Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: Text(
                              'All games',
                              style: small.copyWith(
                                color: colors.accentText,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                      ],
                    ),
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

class _Ground extends StatelessWidget {
  const _Ground({
    required this.share,
    required this.left,
    required this.right,
    required this.a,
    required this.b,
    required this.draws,
    required this.newDraws,
  });

  final double share;
  final Color left;
  final Color right;
  final Widget a;
  final Widget b;
  final int draws;
  final int newDraws;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = still ? Duration.zero : _move;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Painted and not laid out: the bar moves for most of a second.
        RepaintBoundary(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: share),
            duration: duration,
            curve: _curve,
            builder: (context, at, _) => CustomPaint(
              painter: _BarPainter(
                share: at,
                left: left,
                right: right,
                line: context.colors.background,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              a,
              // Between the numbers, near the line, never over either.
              Expanded(
                child: draws == 0
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: AnimatedAlign(
                          duration: duration,
                          curve: _curve,
                          alignment: Alignment(
                            ((share - .5) * 3).clamp(-1, 1),
                            0,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _Draws(draws: draws, added: newDraws),
                          ),
                        ),
                      ),
              ),
              b,
            ],
          ),
        ),
      ],
    );
  }
}

/// Each side's ground up to its share, and the gap between them.
class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.share,
    required this.left,
    required this.right,
    required this.line,
  });

  final double share;
  final Color left;
  final Color right;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final at = size.width * share;
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = right)
      ..drawRect(Rect.fromLTWH(0, 0, at, size.height), Paint()..color = left)
      ..drawRect(
        Rect.fromLTWH(at - 1, 0, 2, size.height),
        Paint()..color = line,
      );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.share != share ||
      old.left != left ||
      old.right != right ||
      old.line != line;
}

class _Draws extends StatelessWidget {
  const _Draws({required this.draws, required this.added});

  final int draws;
  final int added;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xFF0C0C0E),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$draws ${draws == 1 ? 'draw' : 'draws'}',
          style: AppTypography.textXsBold.copyWith(
            height: 16 / 12,
            color: Colors.white,
          ),
        ),
        _Plus(added, size: 12, left: 5),
      ],
    ),
  );
}

class _Number extends StatelessWidget {
  const _Number(this.value, this.word, this.added, {this.mirrored = false});

  final String value;
  final String word;
  final int added;
  final bool mirrored;

  @override
  Widget build(BuildContext context) {
    final parts = <Widget>[
      Text(
        value,
        style: AppTypography.textXlBold.copyWith(
          fontSize: 24.f,
          height: 1,
          color: Colors.white,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      if (word.isNotEmpty)
        Text(
          word,
          style: AppTypography.textXsRegular.copyWith(
            fontSize: 13.f,
            height: 1,
            color: const Color(0xC4FFFFFF),
          ),
        ),
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      spacing: 5,
      children: mirrored ? [_Plus(added), ...parts] : [...parts, _Plus(added)],
    );
  }
}

/// "+1" in green, landing as its result comes in.
class _Plus extends StatelessWidget {
  const _Plus(this.count, {this.size = 13, this.left = 0});

  final int count;
  final double size;
  final double left;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      key: ValueKey(count),
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 600),
      curve: Curves.easeOutBack,
      builder: (context, t, _) => Transform.scale(
        scale: 2.2 - 1.2 * t,
        child: Padding(
          padding: EdgeInsets.only(left: left),
          child: Text(
            '+$count',
            style: AppTypography.textXsBold.copyWith(
              fontSize: size.f,
              height: 1,
              // On the players' own dark grounds in both themes. The ink
              // itself comes in, with no layer around it.
              color: AppColors.dark.success.withValues(alpha: t.clamp(0, 1)),
            ),
          ),
        ),
      ),
    );
  }
}

/// The result of a finished game as a chess result, the left player first.
String resultText(double aPoints, {bool unplayed = false}) {
  final text = aPoints == 1
      ? '1–0'
      : aPoints == 0
      ? '0–1'
      : '½–½';
  return unplayed ? '$text forfeit' : text;
}
