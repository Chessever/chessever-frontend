import 'dart:math' as math;

import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// A player's games on one line, in the performance card's circles: white or
/// black for the pieces, the score inside. A tap opens that game; sliding
/// along the line flips the board through them.
class ScoreStrip extends StatelessWidget {
  const ScoreStrip({
    super.key,
    required this.games,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
  });

  final List<StoryGame> games;
  final int selected;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52.sp,
      child: LayoutBuilder(
        builder: (context, box) {
          final gap = 2.sp;
          final big = 34.sp;
          final room = box.maxWidth - big - gap * (games.length + 1);
          final small = games.length < 2
              ? big
              : math.min(27.sp, room / (games.length - 1));
          final width =
              big + small * (games.length - 1) + gap * (games.length + 1);
          final left = (box.maxWidth - width) / 2;

          int at(double x) {
            var edge = left;
            for (var i = 0; i < games.length; i++) {
              edge += (i == selected ? big + gap * 2 : small) + gap;
              if (x < edge) return i;
            }
            return games.length - 1;
          }

          void slide(double x) {
            final index = at(x);
            if (index == selected) return;
            HapticFeedbackService.selection();
            onSelect(index);
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (tap) => onOpen(at(tap.localPosition.dx)),
            onHorizontalDragStart: (drag) => slide(drag.localPosition.dx),
            onHorizontalDragUpdate: (drag) => slide(drag.localPosition.dx),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final (index, game) in games.indexed) ...[
                  if (index > 0) SizedBox(width: gap),
                  if (index == selected && index > 0) SizedBox(width: gap),
                  _Score(
                    game: game,
                    size: index == selected ? big : small,
                    selected: index == selected,
                    onOpen: () => onOpen(index),
                  ),
                  if (index == selected && index < games.length - 1)
                    SizedBox(width: gap),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Score extends StatelessWidget {
  const _Score({
    required this.game,
    required this.size,
    required this.selected,
    required this.onOpen,
  });

  final StoryGame game;
  final double size;
  final bool selected;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final white = game.isWhite;
    final light = context.isLightTheme;
    final live = game.result == null;
    final opponent = storySurname(game.opponent.name);
    return Semantics(
      button: true,
      selected: selected,
      label: live
          ? 'Playing $opponent now'
          : game.hidden
          ? 'Played $opponent'
          : '${storyVerb(game.result!)} $opponent',
      onTap: onOpen,
      excludeSemantics: true,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: white ? Colors.white : Colors.black,
              // The performance card's own edges.
              border: white
                  ? (light
                        ? Border.all(
                            color: context.colors.textTertiary,
                            width: 1.1,
                          )
                        : null)
                  : light
                  ? null
                  : Border.all(
                      color: Colors.white.withValues(alpha: .35),
                      width: 1.1,
                    ),
            ),
            child: live
                ? Container(
                    width: 9.sp,
                    height: 9.sp,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.colors.brand,
                    ),
                  )
                : Padding(
                    padding: EdgeInsets.all(size * .12),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        game.hidden ? '' : game.score,
                        textScaler: TextScaler.noScaling,
                        style: AppTypography.textXsBold.copyWith(
                          fontSize: selected ? 17.f : 12.f,
                          height: 1.1,
                          color: white ? Colors.black : Colors.white,
                        ),
                      ),
                    ),
                  ),
          ),
          if (selected)
            Positioned(
              bottom: -7.sp,
              child: Container(
                width: 4.sp,
                height: 4.sp,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.colors.textPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
