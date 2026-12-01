import 'package:chessever2/screens/chessboard/widgets/engine_pv_layouts.dart';
import 'package:chessever2/screens/chessboard/widgets/engine_pv_spans.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_action_menu.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/board_controls_kit.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/board_move_menu.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/material.dart';

/// Tap into an engine line: the real board with Stockfish's arrows and the
/// board's real engine list under it, on the Opera Game after 15...Nxd7,
/// where the engine's best line is Morphy's own mate in two.
///
/// The finger first holds Rd8# and the line's real options rise (the lines
/// are settled on a position the engine has finished with). Then it taps
/// Rd8#: the board walks the line to the mate, the engine's arrows go as
/// they do in a preview, and the lines give way to the board's "Game Over"
/// row, as the board's list does on any finished position. The hold comes
/// first because after the tap there is no line left to hold.
class LearnEngineLinesScene extends LearnLiveScene {
  LearnEngineLinesScene();

  final LearnTargetSets _sets = LearnTargetSets();

  /// The hold, then the tap, both on Rd8# of the first line.
  static const double holdFrom = 0.12;
  static const double opens = 0.28;
  static const double tapAt = 0.62;

  /// The preview ends with the loop: the board is back on the position.
  static const double previewEnds = 0.95;

  /// The move of line 1 the board previews at [t] (Rd8#), or null.
  static int? previewIndex(double t) =>
      t >= tapAt && t < previewEnds ? 2 : null;

  static double rise(double t) =>
      learnSpan(t, opens, 0.36, curve: Curves.easeOutCubic) *
      (1 - learnSpan(t, 0.44, 0.52, curve: Curves.easeInCubic));

  static double _gap() => 12.sp;

  /// The stage grows text at most 1.3 times, and the list's rows grow with
  /// it: the canvas holds them at that size.
  static const double _maxTextGrowth = 1.3;

  @override
  double canvasHeight(double width) =>
      _gap() +
      learnBoardSize(width) +
      LearnOperaPvList.height +
      EnginePvListView.rowHeight * 3 * (_maxTextGrowth - 1) +
      _gap();

  @override
  Alignment get focus => Alignment.bottomCenter;

  /// The tap's answer: the mate on the board, "Game Over" under it.
  @override
  double get stillAt => 0.8;

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _EngineLines(driver: driver, sets: _sets);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final targets = _sets.of(find);
    if (targets == null) return LearnHand.none;
    // The lines stay laid out (offstage) while Game Over shows, so the
    // finger lifts from where Rd8# was.
    final moves = learnPvMoveRects(targets.root, targets['list']);
    if (moves.length < 3) return LearnHand.none;
    final rd8 = moves[2].center;
    final touch =
        LearnHands.hold(t, rd8, press: holdFrom, answer: opens, leave: 0.31) ??
        LearnHands.tap(t, rd8, press: tapAt, leave: 0.65);
    return LearnHand([?touch]);
  }
}

class _EngineLines extends StatefulWidget {
  const _EngineLines({required this.driver, required this.sets});

  final LearnSceneDriver driver;
  final LearnTargetSets sets;

  @override
  State<_EngineLines> createState() => _EngineLinesState();
}

class _EngineLinesState extends State<_EngineLines> {
  final LearnTargets _targets = LearnTargets();

  late final LearnBeat<int?> _preview = LearnBeat(
    widget.driver.t,
    LearnEngineLinesScene.previewIndex,
  );
  late final LearnBeat<LearnBoardFrame> _frame = LearnBeat(widget.driver.t, (
    t,
  ) {
    final index = LearnEngineLinesScene.previewIndex(t);
    return index == null
        ? LearnOperaLines.base
        : LearnOperaLines.preview(0, index + 1);
  });

  /// The engine's arrows, gone while a preview walks the line.
  late final LearnBeat<Set<Shape>> _arrows = LearnBeat(
    widget.driver.t,
    (t) => LearnEngineLinesScene.previewIndex(t) == null
        ? LearnOperaLines.arrows
        : const <Shape>{},
  );
  late final LearnFollow _rise = LearnFollow(
    widget.driver.t,
    LearnEngineLinesScene.rise,
  );

  @override
  void dispose() {
    _preview.dispose();
    _frame.dispose();
    _arrows.dispose();
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canvas = widget.driver.canvas;
    final gap = LearnEngineLinesScene._gap();
    final heldToken = enginePvTokens(
      LearnOperaLines.formatted(0),
    ).firstWhere((token) => token.moveIndex == 2);
    return LearnTargetsHost(
      sets: widget.sets,
      targets: _targets,
      child: Stack(
        children: [
          // Laid from the top; a taller text size only uses the room the
          // canvas keeps for it below the list.
          OverflowBox(
            alignment: Alignment.topCenter,
            maxHeight: double.infinity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(height: gap),
                LearnBoard(
                  size: learnBoardSize(canvas.width),
                  frame: _frame,
                  shapes: _arrows,
                  animate: !widget.driver.still,
                ),
                RepaintBoundary(
                  child: ValueListenableBuilder<int?>(
                    valueListenable: _preview,
                    // The previewed move mates: the board's list shows its
                    // finished-position row in place of the lines.
                    // The lines stay laid out under it, unpainted, so the
                    // hand still finds where the tapped move was.
                    builder: (context, index, _) => Stack(
                      children: [
                        Offstage(
                          offstage: index != null,
                          child: LearnOperaPvList(key: _targets['list']),
                        ),
                        if (index != null) const LearnEngineGameOverRow(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LearnBoardMoveMenu(
              rise: _rise,
              travel: canvas.height,
              title: heldToken.text,
              subtitle: 'Engine line options',
              actions: _lineActions(context),
            ),
          ),
        ],
      ),
    );
  }

  /// The rows the board's menu has for a move of an engine line, outside
  /// threats mode, in its order, labels, icons and colours.
  List<NotationActionItem> _lineActions(BuildContext context) => [
    NotationActionItem(
      icon: Icons.playlist_add_check_circle_rounded,
      label: 'Insert entire line',
      color: context.colors.accentText,
      onSelected: (_) {},
    ),
    NotationActionItem(
      icon: Icons.gps_fixed,
      label: 'Show Threats',
      color: context.isLightTheme ? context.colors.danger : Colors.red,
      onSelected: (_) {},
    ),
    NotationActionItem(
      icon: Icons.block,
      label: 'Add null move after',
      color: context.colors.accentText,
      onSelected: (_) {},
    ),
  ];
}
