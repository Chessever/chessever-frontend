import 'package:chessever2/providers/board_engine_lines_visibility_provider.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/widgets/board_pinch_layout.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_bottom_nav_bar.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/engine_pv_layouts.dart';
import 'package:chessever2/screens/chessboard/widgets/phone_engine_settings_sheet.dart';
import 'package:chessever2/screens/learn/scenes/board_controls/board_controls_kit.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Hold the engine button: the real board with Stockfish on (its eval bar,
/// its arrows, its lines under the board, its depth under the laptop), the
/// real bar,
/// and the board's real Engine Experience sheet rising over the page, as
/// a long press opens it.
class LearnHoldEngineScene extends LearnLiveScene {
  LearnHoldEngineScene();

  final LearnTargetSets _sets = LearnTargetSets();

  @override
  late final List<Override> overrides = [
    ...learnBoardBarOverrides(),
    engineDepthStatusProvider.overrideWithValue(
      EngineDepthSnapshot(
        component: EngineComponent.principalVariation,
        progress: EngineSearchProgress(
          depth: LearnOperaLines.depth,
          kiloNodes: 0,
        ),
      ),
    ),
    boardEngineLinesVisibleProvider.overrideWith(_LinesShown.new),
  ];

  /// The sheet opens once the hold has lasted a long press.
  static const double opens = 0.30;

  /// 0 the sheet away, 1 at rest over the page.
  static double rise(double t) =>
      learnSpan(t, opens, 0.46, curve: Curves.easeOutCubic) *
      (1 - learnSpan(t, 0.82, 0.94, curve: Curves.easeInCubic));

  @override
  double canvasHeight(double width) =>
      12.sp +
      learnBoardSize(width, evalBar: true) +
      LearnOperaPvList.height +
      EnginePvListView.rowHeight * 3 * 0.3 +
      learnBarHeight +
      learnBarInset;

  @override
  Alignment get focus => Alignment.bottomCenter;

  @override
  double get stillAt => 0.6;

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _HoldEngine(driver: driver, sets: _sets);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final targets = _sets.of(find);
    final bar = targets == null ? null : find.rect(targets['bar']);
    if (bar == null) return LearnHand.none;
    final engine = Offset(learnBarSlotX(bar, 0), bar.center.dy);
    final touch = LearnHands.hold(
      t,
      engine,
      press: 0.16,
      answer: opens,
      leave: 0.4,
    );
    return LearnHand([?touch]);
  }
}

class _LinesShown extends BoardEngineLinesVisibleNotifier {
  @override
  Future<bool> build() => SynchronousFuture<bool>(true);
}

class _HoldEngine extends StatefulWidget {
  const _HoldEngine({required this.driver, required this.sets});

  final LearnSceneDriver driver;
  final LearnTargetSets sets;

  @override
  State<_HoldEngine> createState() => _HoldEngineState();
}

class _HoldEngineState extends State<_HoldEngine> {
  final LearnTargets _targets = LearnTargets();
  late final LearnFollow _rise = LearnFollow(
    widget.driver.t,
    LearnHoldEngineScene.rise,
  );
  final ValueNotifier<LearnBoardFrame> _frame = ValueNotifier(
    LearnOperaLines.base,
  );
  final ValueNotifier<Set<Shape>> _arrows = ValueNotifier(
    LearnOperaLines.arrows,
  );

  @override
  void dispose() {
    _rise.dispose();
    _frame.dispose();
    _arrows.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canvas = widget.driver.canvas;
    final sheetTheme = Theme.of(context).bottomSheetTheme;
    final barrier = sheetTheme.modalBarrierColor ?? Colors.black54;
    void noop() {}
    final sheet = BottomSheet(
      onClosing: noop,
      enableDrag: false,
      showDragHandle: true,
      backgroundColor:
          sheetTheme.modalBackgroundColor ?? sheetTheme.backgroundColor,
      elevation: sheetTheme.modalElevation ?? sheetTheme.elevation,
      constraints: ResponsiveHelper.bottomSheetConstraints,
      builder: (context) => FractionallySizedBox(
        heightFactor: .85,
        child: PhoneEngineSettingsSheetBody(
          bothAvailable: false,
          trackPersist: (_) {},
        ),
      ),
    );
    return LearnTargetsHost(
      sets: widget.sets,
      targets: _targets,
      child: Stack(
        children: [
          Column(
            children: [
              // The page under the board as far as the engine lines; a
              // taller text size only uses the room kept below them.
              Expanded(
                child: ClipRect(
                  child: OverflowBox(
                    minHeight: 0,
                    maxHeight: double.infinity,
                    alignment: Alignment.topCenter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(height: 12.sp),
                        _boardWithEvalBar(canvas.width),
                        const LearnOperaPvList(),
                      ],
                    ),
                  ),
                ),
              ),
              LearnBoardBarSlot(
                rowKey: _targets['bar'],
                bar: ChessBoardBottomNavBar(
                  gameIndex: 0,
                  isActivePage: false,
                  onFlip: noop,
                  toggleEngineVisibility: noop,
                  onEngineSettingsLongPress: noop,
                  showEngineAnalysis: true,
                  showUnseenMoveBadge: false,
                  canMoveForward: true,
                  canMoveBackward: true,
                  onRightMove: noop,
                  onLeftMove: noop,
                  onLongPressForwardStart: noop,
                  onLongPressForwardEnd: noop,
                  onLongPressBackwardStart: noop,
                  onLongPressBackwardEnd: noop,
                ),
              ),
            ],
          ),
          // The modal's barrier, fading in with the sheet.
          Positioned.fill(
            child: ValueListenableBuilder<double>(
              valueListenable: _rise,
              builder: (context, rise, _) => rise <= 0
                  ? const SizedBox.shrink()
                  : ColoredBox(
                      color: barrier.withValues(
                        alpha: barrier.a * rise.clamp(0.0, 1.0),
                      ),
                    ),
            ),
          ),
          Positioned.fill(
            child: ValueListenableBuilder<double>(
              valueListenable: _rise,
              // Laid out as the modal route lays its sheet: the full
              // width, as tall as it likes up to the screen.
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: canvas.width,
                    maxWidth: canvas.width,
                    maxHeight: canvas.height,
                  ),
                  // Rastered once; the slide only moves its layer.
                  child: RepaintBoundary(child: sheet),
                ),
              ),
              builder: (context, rise, child) => Transform.translate(
                offset: Offset(0, (1 - rise) * (canvas.height + 8)),
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The board as the board page lays it with Stockfish on and the default
  /// Evaluation Bar on (the sheet's first row): the real eval bar on its
  /// left, reading Stockfish's mate in two as the board stores it (the
  /// engine's mate score as 1000 pawns, mate 2, White's side).
  Widget _boardWithEvalBar(double width) {
    final size = learnBoardSize(width, evalBar: true);
    final base = LearnOperaLines.base;
    final best = LearnOperaLines.lines.first;
    return BoardWithEvalBarLayout(
      boardSize: size,
      evalBarWidth: learnEvalBarWidth,
      evalBar: EvaluationBarWidget(
        width: learnEvalBarWidth,
        height: size,
        isFlipped: false,
        evaluation: (best.mate ?? 0).sign * 1000.0,
        mate: best.mate,
        isEvaluating: false,
        isWhiteToMove: base.turn == Side.white,
        positionKey: base.fen,
      ),
      board: LearnBoard(
        size: size,
        frame: _frame,
        shapes: _arrows,
        animate: false,
      ),
    );
  }
}
