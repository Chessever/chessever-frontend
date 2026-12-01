import 'package:chessever2/screens/learn/scenes/board_surface/board_stage_parts.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Swipe between games: two board pages of one round side by side, as the
/// board's games pager holds them, each with its own app bar and title chip
/// ("Morphy vs Isouard", "Anderssen vs Kieseritzky"), players, engine bar
/// and board. The hand swipes across the board to the next game and back.
///
/// The page column is assembled from the board's own parts (the page itself
/// owns the engine, the like flight and the share capture); every game is a
/// classic at its mate in one, so the engine bar's #1 is true.
class LearnBoardSwipeGamesScene extends LearnLiveScene {
  const LearnBoardSwipeGamesScene();

  static double playerRowHeight() => 20.sp;

  static double boardSize(double width) => learnBoardRange(width).initial;

  /// The board's centre line, from the top of a page.
  static double boardCentreY(double width) =>
      LearnBoardAppBar.height + playerRowHeight() + 1.h + boardSize(width) / 2;

  @override
  double canvasHeight(double width) =>
      LearnBoardAppBar.height +
      2 * (playerRowHeight() + 1.h) +
      boardSize(width) +
      10.sp;

  @override
  Alignment get focus => Alignment.topCenter;

  @override
  double get stillAt => 0.55;

  static double out(double t) => learnSpan(t, 0.12, 0.44);
  static double back(double t) => learnSpan(t, 0.66, 0.9);
  static double offsetAt(double t) => out(t) - back(t);

  @override
  List<Override> get overrides => learnBoardSurfaceOverrides();

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _SwipeGamesStage(driver: driver);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    // On the board's upper half, so the 4:3 cover (cropped from the top)
    // keeps the finger on the board as it swipes.
    final y = boardCentreY(size.width) - boardSize(size.width) * 0.2;
    final right = Offset(size.width * 0.84, y);
    final left = Offset(size.width * 0.18, y);
    final touch =
        LearnHands.drag(t, right, left, start: 0.12, end: 0.44, leave: 0.5) ??
        LearnHands.drag(t, left, right, start: 0.66, end: 0.9, leave: 0.93);
    return LearnHand([?touch]);
  }
}

class _SwipeGamesStage extends StatefulWidget {
  const _SwipeGamesStage({required this.driver});

  final LearnSceneDriver driver;

  @override
  State<_SwipeGamesStage> createState() => _SwipeGamesStageState();
}

class _SwipeGamesStageState extends State<_SwipeGamesStage> {
  /// The round: the three classics, each at White's mate in one.
  final List<LearnClassicPosition> _round = [
    LearnMateInOne.opera(),
    LearnMateInOne.immortal(),
    LearnMateInOne.evergreen(),
  ];
  // Tells the pager only while the pages move.
  late final LearnSettledFollow _offset = LearnSettledFollow(
    widget.driver.t,
    LearnBoardSwipeGamesScene.offsetAt,
  );

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final games = [for (final p in _round) p.game];
    final board = LearnBoardSwipeGamesScene.boardSize(
      widget.driver.canvas.width,
    );
    return LearnPages(
      offset: _offset,
      children: [
        for (final (i, position) in _round.take(2).indexed)
          ColoredBox(
            color: context.colors.background,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: 0,
                maxHeight: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LearnBoardAppBar(games: games, index: i),
                    LearnPlayerRow(position: position, white: false),
                    SizedBox(height: 1.h),
                    LearnBoardRow(position: position, size: board),
                    SizedBox(height: 1.h),
                    LearnPlayerRow(position: position, white: true),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
