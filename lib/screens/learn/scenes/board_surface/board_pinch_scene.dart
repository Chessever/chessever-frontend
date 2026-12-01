import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_stage_parts.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Pinch to resize: the board page from the top player row down to the
/// moves. Two fingers pinch together on the board and it is laid out
/// smaller, its engine bar with it, the player row and the moves rising
/// into the room it gives; then they part and it grows back. The width
/// follows the board's own rule, start width times finger distance over
/// start distance, inside its pinch range.
class LearnBoardPinchScene extends LearnLiveScene {
  LearnBoardPinchScene();

  /// Where each stage showing this scene laid its board out.
  final LearnBoardTargetRing _ring = LearnBoardTargetRing();

  static double playerRowHeight() => 20.sp;

  /// Room above the top player row, so its name clears the stage's edge.
  static double topGap() => 8.sp;

  /// The moves' room under the board at its starting size: four lines of
  /// moves, ending in the panel's padding rather than through a line.
  static double notationRoom() => 104.sp;

  static double startWidth(double canvasWidth) =>
      learnBoardRange(canvasWidth).initial;

  /// Pinched in: two thirds of the start, never under the pinch minimum.
  static double smallWidth(double canvasWidth) {
    final range = learnBoardRange(canvasWidth);
    return (range.initial * 0.66).clamp(range.min, range.max);
  }

  static double together(double t) => learnSpan(t, 0.12, 0.42);
  static double apart(double t) => learnSpan(t, 0.6, 0.88);

  /// The board's width at [t].
  static double widthAt(double t, double canvasWidth) {
    final range = learnBoardRange(canvasWidth);
    return lerpDouble(
      startWidth(canvasWidth),
      smallWidth(canvasWidth),
      together(t) - apart(t),
    )!.clamp(range.min, range.max);
  }

  /// The board's centre on the canvas when it is [w] wide, before it lays
  /// out: the board and its bar are centred as a row, the bar on the left.
  static Offset boardCentre(double canvasWidth, double w) => Offset(
    canvasWidth / 2 + learnEvalBarWidth / 2,
    topGap() + playerRowHeight() + 1.h + w / 2,
  );

  @override
  double canvasHeight(double width) =>
      topGap() +
      playerRowHeight() +
      1.h +
      startWidth(width) +
      1.h +
      playerRowHeight() +
      notationRoom();

  @override
  Alignment get focus => Alignment.topCenter;

  @override
  double get stillAt => 0.52;

  @override
  List<Override> get overrides => learnBoardSurfaceOverrides();

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _PinchStage(driver: driver, ring: _ring);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final w0 = startWidth(size.width);
    final w = widthAt(t, size.width);
    // The laid-out board, when there is one: the player row above it is as
    // tall as the reader's text makes it.
    final centre = _ring.boardOn(find)?.center ?? boardCentre(size.width, w);
    // The fingers stay on the same squares: their spread scales with the
    // board, which is what makes the board follow them.
    final spreadAt0 = w0 * 0.3;
    final spread = spreadAt0 * w / w0;
    const u = Offset(0.7071, -0.7071);

    // Pinch together, lift, then apart.
    final LearnTouch? Function(double sign) finger;
    if (t < 0.52) {
      final shown = learnSpan(t, 0.04, 0.1) * (1 - learnSpan(t, 0.46, 0.52));
      if (shown <= 0) return LearnHand.none;
      final start = spreadAt0;
      finger = (sign) => LearnTouch(
        at: centre + u * spread * sign,
        from: together(t) > 0.02 ? centre + u * start * sign : null,
        down: t >= 0.1 && t <= 0.44 ? 1 : 0,
        shown: shown,
        lean: sign < 0 ? 1 : 0,
      );
    } else {
      final shown = learnSpan(t, 0.52, 0.58) * (1 - learnSpan(t, 0.9, 0.96));
      if (shown <= 0) return LearnHand.none;
      final start = spreadAt0 * smallWidth(size.width) / w0;
      finger = (sign) => LearnTouch(
        at: centre + u * spread * sign,
        from: apart(t) > 0.02 ? centre + u * start * sign : null,
        down: t >= 0.58 && t <= 0.9 ? 1 : 0,
        shown: shown,
        lean: sign < 0 ? 1 : 0,
      );
    }
    return LearnHand([?finger(1), ?finger(-1)]);
  }
}

class _PinchStage extends StatefulWidget {
  const _PinchStage({required this.driver, required this.ring});

  final LearnSceneDriver driver;
  final LearnBoardTargetRing ring;

  @override
  State<_PinchStage> createState() => _PinchStageState();
}

/// Where the current move sits in the moves, and how tall they are: fixed
/// for the stage, since the moves never change width.
typedef _MovesMetrics = ({
  double firstTop,
  double currentBottom,
  double pitch,
  double height,
});

class _PinchStageState extends State<_PinchStage> {
  final LearnClassicPosition _position = LearnMateInOne.opera();
  final LearnBoardTargets _targets = LearnBoardTargets();
  final GlobalKey _movesKey = GlobalKey();
  final GlobalKey _currentKey = GlobalKey();
  final GlobalKey _firstKey = GlobalKey();
  final ValueNotifier<_MovesMetrics?> _metrics = ValueNotifier(null);
  late final NotationTree _tree = NotationTreeBuilder.build(_position.chess);

  /// Tells the board only while it changes size.
  late final LearnSettledFollow _width = LearnSettledFollow(
    widget.driver.t,
    (t) => LearnBoardPinchScene.widthAt(t, widget.driver.canvas.width),
  );

  /// The moves, built once; only their scroll offset follows the board.
  late final Widget _moves = LearnMainlineMoves(
    key: _movesKey,
    tree: _tree,
    currentPointerId: '${_position.ply}',
    currentKey: _currentKey,
    firstKey: _firstKey,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted) return;
    final moves = _movesKey.currentContext?.findRenderObject();
    final current = _currentKey.currentContext?.findRenderObject();
    final first = _firstKey.currentContext?.findRenderObject();
    if (moves is! RenderBox || current is! RenderBox || first is! RenderBox) {
      return;
    }
    if (!moves.hasSize || !current.hasSize || !first.hasSize) return;
    final firstTop = first.localToGlobal(Offset.zero, ancestor: moves).dy;
    final currentTop = current.localToGlobal(Offset.zero, ancestor: moves).dy;
    // Every line of moves is one chip tall, a run's spacing apart.
    final lines = ((currentTop - firstTop) / (current.size.height + 3.sp))
        .round();
    _metrics.value = (
      firstTop: firstTop,
      currentBottom: currentTop + current.size.height,
      pitch: lines > 0
          ? (currentTop - firstTop) / lines
          : current.size.height + 3.sp,
      height: moves.size.height,
    );
  }

  @override
  void dispose() {
    _width.dispose();
    _metrics.dispose();
    super.dispose();
  }

  /// Run spacing between two lines of moves (NotationMoveRun).
  static double get _runGap => 3.sp;

  /// While the moves are scrolled, the panel shows them from this far below
  /// its top, so the edge falls in the gap between two lines.
  static double get _inset => 8.sp;

  /// The moves' scroll offset in a viewport [viewport] tall while the board
  /// is [w] wide. The board scrolls the current move into the panel when it
  /// opens; a resize keeps that offset, pulled back only as far as the end
  /// of the moves needs. Opened, the moves start on a whole line with room
  /// above it and under the current move, so no line is sliced.
  double _scrolled(_MovesMetrics? m, double viewport, double w) {
    if (m == null) return 0;
    final content = m.height + 16.h;
    final w0 = LearnBoardPinchScene.startWidth(widget.driver.canvas.width);
    final viewportAtOpen = viewport - (w0 - w);
    final needed = m.currentBottom + 10.sp - viewportAtOpen;
    var opened = 0.0;
    if (needed > 0) {
      final lines = ((needed + _runGap + _inset - m.firstTop) / m.pitch).ceil();
      opened = math.max(0.0, m.firstTop + lines * m.pitch - _runGap - _inset);
    }
    return opened.clamp(0.0, math.max(0.0, content - viewport)).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final notation = NotationPanelSurface(
      child: LayoutBuilder(
        builder: (context, constraints) => ValueListenableBuilder(
          valueListenable: _metrics,
          builder: (context, metrics, child) {
            final scrolled = _scrolled(
              metrics,
              constraints.maxHeight,
              _width.value,
            );
            return ClipRect(
              clipper: _TopInset(math.min(_inset, scrolled)),
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: 0,
                maxHeight: double.infinity,
                child: Transform.translate(
                  offset: Offset(0, -scrolled),
                  child: child,
                ),
              ),
            );
          },
          child: _moves,
        ),
      ),
    );
    return LearnBoardTargetsHost(
      ring: widget.ring,
      targets: _targets,
      child: Column(
        children: [
          SizedBox(height: LearnBoardPinchScene.topGap()),
          LearnPlayerRow(position: _position, white: false),
          SizedBox(height: 1.h),
          ValueListenableBuilder<double>(
            valueListenable: _width,
            builder: (context, w, _) => RepaintBoundary(
              child: LearnBoardRow(
                position: _position,
                size: w,
                boardKey: _targets.board,
              ),
            ),
          ),
          SizedBox(height: 1.h),
          LearnPlayerRow(position: _position, white: true),
          Expanded(child: notation),
        ],
      ),
    );
  }
}

/// Clips [top] off the top of a box.
class _TopInset extends CustomClipper<Rect> {
  const _TopInset(this.top);

  final double top;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, top, size.width, size.height);

  @override
  bool shouldReclip(_TopInset old) => old.top != top;
}
