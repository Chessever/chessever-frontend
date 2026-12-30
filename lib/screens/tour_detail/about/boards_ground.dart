import 'dart:math' as math;

import 'package:chessever2/screens/tour_detail/about/event_pieces.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Columns and rows of the wall.
(int, int) boardsGrid(Size size) {
  final columns = math.max(2, (size.width / 220).floor());
  final rows = (size.height / 112).floor().clamp(2, 5);
  return (columns, rows);
}

/// A round as a wall of matches: the winner of a board takes the larger part
/// of it, a game still on stands even.
class BoardsGround extends StatelessWidget {
  const BoardsGround({
    super.key,
    required this.boards,
    required this.at,
    required this.nameOf,
    required this.isLoved,
    required this.onGame,
  });

  final EventBoards boards;
  final double at;
  final String Function(PlayerCard player) nameOf;
  final bool Function(PlayerCard player) isLoved;
  final ValueChanged<GamesTourModel> onGame;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final (columns, rows) = boardsGrid(box.biggest);
      final cell = Size(box.maxWidth / columns, box.maxHeight / rows);
      final from = math.max(1, math.min(at.floor(), boards.last));
      final way = at < 1 ? 0.0 : at - from;
      Widget? tile(int step, int i) {
        final games = boards.games[step] ?? const [];
        return i < games.length
            ? _Board(
                key: ValueKey(games[i].gameId),
                game: games[i],
                nameOf: nameOf,
                isLoved: isLoved,
                onTap: () => onGame(games[i]),
              )
            : null;
      }

      return Stack(
        children: [
          for (var i = 0; i < columns * rows; i++)
            Positioned(
              left: cell.width * (i % columns) + 1.5,
              top: cell.height * (i ~/ columns) + 1.5,
              width: cell.width - 3,
              height: cell.height - 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ?tile(from, i),
                  // The next round rises over this one, board after board.
                  if (way > 0)
                    if (glide(way * 1.7 - i * .09) case final part
                        when part > 0)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: ClipRect(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            heightFactor: part,
                            child: SizedBox(
                              width: cell.width - 3,
                              height: cell.height - 3,
                              child:
                                  tile(from + 1, i) ??
                                  ColoredBox(color: context.colors.background),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _Board extends StatelessWidget {
  const _Board({
    super.key,
    required this.game,
    required this.nameOf,
    required this.isLoved,
    required this.onTap,
  });

  final GamesTourModel game;
  final String Function(PlayerCard player) nameOf;
  final bool Function(PlayerCard player) isLoved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final status = game.effectiveGameStatus;
    final white = switch (status) {
      GameStatus.whiteWins => 1.0,
      GameStatus.blackWins => 0.0,
      GameStatus.draw => .5,
      _ => null,
    };
    final share = switch (white) {
      1.0 => .64,
      0.0 => .36,
      _ => .5,
    };
    final a = game.whitePlayer;
    final b = game.blackPlayer;
    return Semantics(
      button: true,
      label: '${a.name} against ${b.name}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, box) => TweenAnimationBuilder<double>(
            tween: Tween(end: share),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeInOut,
            builder: (context, share, _) {
              final line = box.maxWidth * share;
              return Stack(
                children: [
                  Positioned(
                    left: 0,
                    width: line - .5,
                    top: 0,
                    bottom: 0,
                    child: EventFace(
                      player: a,
                      name: nameOf(a),
                      faded: white == 0,
                      loved: isLoved(a),
                    ),
                  ),
                  Positioned(
                    left: line + .5,
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: EventFace(
                      player: b,
                      name: nameOf(b),
                      faded: white == 1,
                      loved: isLoved(b),
                    ),
                  ),
                  if (white == null)
                    Positioned(
                      left: line - 1.25,
                      width: 2.5,
                      top: 0,
                      bottom: 0,
                      child: ColoredBox(color: context.colors.brand),
                    )
                  else
                    Positioned(
                      left: line - 30,
                      width: 60,
                      top: 6,
                      child: Center(
                        child: ScorePill(
                          white == 1
                              ? '1–0'
                              : white == 0
                              ? '0–1'
                              : '½–½',
                          quiet: true,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
