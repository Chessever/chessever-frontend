import 'dart:math' as math;

import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/widgets.dart';

/// The widths a pinch may size the board to, and the width it starts at.
typedef BoardPinchWidthRange = ({double min, double max, double initial});

/// The board's pinch range in a column [columnWidth] wide on a screen
/// [screenWidth] wide, beside an eval bar [sideBarWidth] wide (0 when there
/// is none, counted twice with a [rightGauge]).
///
/// The widest board fills the column (capped by [maxSize]); the narrowest is
/// a third of the screen; a board nobody has pinched yet starts
/// [horizontalMargin] (16.sp a side) narrower than the widest. The board
/// shows `(chosen ?? initial).clamp(min, max)`.
BoardPinchWidthRange boardPinchWidthRange({
  required double columnWidth,
  required double sideBarWidth,
  required double screenWidth,
  double? maxSize,
  bool rightGauge = false,
  double? horizontalMargin,
}) {
  final margin = horizontalMargin ?? 16.sp * 2;
  final maxBoardWidth = math.max(
    1.0,
    math.min(
      columnWidth - sideBarWidth * (rightGauge ? 2 : 1),
      maxSize ?? double.infinity,
    ),
  );
  final minBoardWidth = math.min(maxBoardWidth, screenWidth / 3);
  return (
    min: minBoardWidth,
    max: maxBoardWidth,
    initial: math.max(minBoardWidth, maxBoardWidth - margin),
  );
}

/// The board and its eval bar as the board page lays them out: centred at
/// the top of the column, the bar ([evalBar], [evalBarWidth] wide and as
/// tall as the board) on the left, then [board], then an optional
/// [rightGauge].
class BoardWithEvalBarLayout extends StatelessWidget {
  const BoardWithEvalBarLayout({
    super.key,
    required this.boardSize,
    required this.board,
    this.evalBar,
    this.evalBarWidth = 0,
    this.rightGauge,
  });

  final double boardSize;
  final Widget board;
  final Widget? evalBar;
  final double evalBarWidth;
  final Widget? rightGauge;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (evalBar != null)
            SizedBox(width: evalBarWidth, height: boardSize, child: evalBar),
          board,
          if (rightGauge != null) rightGauge!,
        ],
      ),
    );
  }
}
