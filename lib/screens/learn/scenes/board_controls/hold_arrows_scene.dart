import 'package:chessever2/screens/chessboard/widgets/chess_board_bottom_nav_bar.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/board_controls_kit.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Hold the arrows: the real board and the real bar under it. The finger
/// holds forward and the board jumps to the Opera Game's last move, Black's
/// king falls; it holds back and the board is at the first position again.
/// The bar's arrows ink and mute as the board's own routing has them.
class LearnHoldArrowsScene extends LearnLiveScene {
  LearnHoldArrowsScene();

  final LearnTargetSets _sets = LearnTargetSets();

  @override
  late final List<Override> overrides = learnBoardBarOverrides();

  /// The board jumps when each hold has lasted a long press.
  static const double jumpToEnd = 0.30;
  static const double jumpToStart = 0.74;

  /// The fallen king follows the jump by the board's 220 ms.
  static const double kingFalls = jumpToEnd + 220 / 3400;

  static bool atEnd(double t) => t >= jumpToEnd && t < jumpToStart;

  static double _gap() => 12.sp;

  @override
  double canvasHeight(double width) =>
      _gap() + learnBoardSize(width) + _gap() + learnBarHeight + learnBarInset;

  @override
  Alignment get focus => Alignment.bottomCenter;

  @override
  double get stillAt => 0.4;

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _HoldArrows(driver: driver, sets: _sets);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final targets = _sets.of(find);
    final bar = targets == null ? null : find.rect(targets['bar']);
    if (bar == null) return LearnHand.none;
    Offset slot(int i) => Offset(learnBarSlotX(bar, i), bar.center.dy);
    final touch =
        LearnHands.hold(
          t,
          slot(3),
          press: 0.12,
          answer: jumpToEnd,
          leave: 0.44,
        ) ??
        LearnHands.hold(
          t,
          slot(2),
          press: 0.56,
          answer: jumpToStart,
          leave: 0.86,
        );
    return LearnHand([?touch]);
  }
}

class _HoldArrows extends StatefulWidget {
  const _HoldArrows({required this.driver, required this.sets});

  final LearnSceneDriver driver;
  final LearnTargetSets sets;

  @override
  State<_HoldArrows> createState() => _HoldArrowsState();
}

class _HoldArrowsState extends State<_HoldArrows> {
  final LearnTargets _targets = LearnTargets();
  late final LearnBoardFrame _start = LearnBoardFrame.opera(0);
  late final LearnBoardFrame _end = LearnBoardFrame.opera(
    learnOperaGame.mainline.length,
  );
  late final LearnBeat<bool> _atEnd = LearnBeat(
    widget.driver.t,
    LearnHoldArrowsScene.atEnd,
  );
  late final LearnBeat<LearnBoardFrame> _frame = LearnBeat(
    widget.driver.t,
    (t) => LearnHoldArrowsScene.atEnd(t) ? _end : _start,
  );
  late final LearnBeat<Side?> _fallen = LearnBeat(
    widget.driver.t,
    (t) =>
        t >= LearnHoldArrowsScene.kingFalls &&
            t < LearnHoldArrowsScene.jumpToStart
        ? Side.black
        : null,
  );

  @override
  void dispose() {
    _atEnd.dispose();
    _frame.dispose();
    _fallen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = widget.driver.canvas.width;
    final gap = LearnHoldArrowsScene._gap();
    return LearnTargetsHost(
      sets: widget.sets,
      targets: _targets,
      child: Column(
        children: [
          SizedBox(height: gap),
          LearnBoard(
            size: learnBoardSize(width),
            frame: _frame,
            fallen: _fallen,
            animate: !widget.driver.still,
          ),
          const Spacer(),
          LearnBoardBarSlot(
            rowKey: _targets['bar'],
            bar: ValueListenableBuilder<bool>(
              valueListenable: _atEnd,
              builder: (context, atEnd, _) => _bar(atEnd),
            ),
          ),
        ],
      ),
    );
  }

  /// The bar as the board routes its arrows: at the last move forward has
  /// neither a step nor a jump (muted), at the first position back has
  /// neither.
  Widget _bar(bool atEnd) {
    void noop() {}
    return ChessBoardBottomNavBar(
      gameIndex: 0,
      isActivePage: false,
      onFlip: noop,
      toggleEngineVisibility: noop,
      onEngineSettingsLongPress: noop,
      showEngineAnalysis: false,
      showUnseenMoveBadge: false,
      canMoveForward: !atEnd,
      canMoveBackward: atEnd,
      onRightMove: atEnd ? null : noop,
      onLeftMove: atEnd ? noop : null,
      onLongPressForwardStart: atEnd ? null : noop,
      onLongPressForwardEnd: noop,
      onLongPressBackwardStart: atEnd ? noop : null,
      onLongPressBackwardEnd: noop,
    );
  }
}
