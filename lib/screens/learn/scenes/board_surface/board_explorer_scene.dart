import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/gamebase/models/move_aggregate.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/screens/gamebase/utils/explorer_move_sort.dart';
import 'package:chessever2/screens/gamebase/widgets/move_statistics_panel.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_stage_parts.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Opening Explorer: the board page under the board, the Opera Game's moves
/// in their recessed panel. The hand swipes left on the moves, the panel
/// slides away and the real explorer table takes its place for the
/// position on the board (after 1.e4 e5), then swipes back.
///
/// The explorer's numbers are the three classic games Learn carries, so
/// every count, result and date in it is true: 2.Nf3 in the Opera Game
/// (1858) and the Evergreen (1852), 2.f4 in the Immortal (1851), all won by
/// White.
class LearnBoardExplorerScene extends LearnLiveScene {
  const LearnBoardExplorerScene();

  /// The board ranks shown above the player row.
  static const int ranksShown = 4;

  /// The panel's room, the moves' and the explorer's.
  static double panelHeight() => 196.sp;

  static double boardSize(double width) =>
      learnBoardRange(width, evalBar: false).initial;

  static double playerRowHeight() => 20.sp;

  @override
  double canvasHeight(double width) =>
      boardSize(width) * ranksShown / 8 +
      1.h +
      playerRowHeight() +
      panelHeight();

  @override
  Alignment get focus => Alignment.bottomCenter;

  @override
  double get stillAt => 0.55;

  /// Out to the explorer, then back to the moves.
  static double out(double t) => learnSpan(t, 0.12, 0.44);
  static double back(double t) => learnSpan(t, 0.68, 0.9);

  /// The pages' offset: 0 the moves, 1 the explorer.
  static double offsetAt(double t) => out(t) - back(t);

  @override
  List<Override> get overrides => learnBoardSurfaceOverrides();

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _ExplorerStage(driver: driver);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final y = size.height - panelHeight() * 0.56;
    final right = Offset(size.width * 0.82, y);
    final left = Offset(size.width * 0.2, y);
    final touch =
        LearnHands.drag(t, right, left, start: 0.12, end: 0.44, leave: 0.5) ??
        LearnHands.drag(t, left, right, start: 0.68, end: 0.9, leave: 0.93);
    return LearnHand([?touch]);
  }
}

class _ExplorerStage extends StatefulWidget {
  const _ExplorerStage({required this.driver});

  final LearnSceneDriver driver;

  @override
  State<_ExplorerStage> createState() => _ExplorerStageState();
}

class _ExplorerStageState extends State<_ExplorerStage> {
  /// After 1.e4 e5, White to play move 2.
  final LearnClassicPosition _position = LearnClassicPosition.of(0, 1);
  late final NotationTree _tree = NotationTreeBuilder.build(_position.chess);
  // Tells the pager only while the pages move.
  late final LearnSettledFollow _offset = LearnSettledFollow(
    widget.driver.t,
    LearnBoardExplorerScene.offsetAt,
  );

  /// The classics that reach 1.e4 e5, by White's reply.
  static final List<MoveAggregate> _moves = [
    // Opera Game, Paris 1858; Evergreen Game, Berlin 1852.
    MoveAggregate(
      uci: 'g1f3',
      white: 2,
      black: 0,
      draws: 0,
      total: 2,
      lastPlayed: DateTime(1858, 11, 2),
    ),
    // Immortal Game, London 1851.
    MoveAggregate(
      uci: 'f2f4',
      white: 1,
      black: 0,
      draws: 0,
      total: 1,
      lastPlayed: DateTime(1851, 6, 21),
    ),
  ];

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canvas = widget.driver.canvas;
    final board = LearnBoardExplorerScene.boardSize(canvas.width);
    final cropTop = board * (8 - LearnBoardExplorerScene.ranksShown) / 8;
    return ClipRect(
      child: Stack(
        children: [
          Positioned(
            top: -cropTop,
            left: 0,
            right: 0,
            height: canvas.height + cropTop,
            child: Column(
              children: [
                RepaintBoundary(
                  child: LearnBoardRow(
                    position: _position,
                    size: board,
                    evalBar: false,
                  ),
                ),
                SizedBox(height: 1.h),
                LearnPlayerRow(position: _position, white: true),
                Expanded(
                  child: LearnPages(
                    offset: _offset,
                    children: [_notation(context), _explorer(context)],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _notation(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      final settings =
          ref.watch(boardSettingsProviderNew).valueOrNull ??
          const BoardSettingsNew();
      return LayoutBuilder(
        builder: (context, constraints) => ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: 0,
            maxHeight: double.infinity,
            child: NotationMainlinePanel(
              tree: _tree,
              currentPointerId: '${_position.ply}',
              useFigurine: settings.useFigurine,
              pieceAssets: settings.pieceAssets,
              // The panel's own scroll slack under the moves: its surface
              // runs to the bottom of the page.
              trailing: SizedBox(height: constraints.maxHeight),
            ),
          ),
        ),
      );
    },
  );

  Widget _explorer(BuildContext context) {
    final colors = context.colors;
    const filters = GamebaseFilters();
    Widget divider() =>
        Divider(color: colors.divider, height: 1, indent: 12.sp);
    // The games chips pulse forever in the app; frozen here, at rest.
    return TickerMode(
      enabled: false,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0,
          maxHeight: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 12.sp,
                  vertical: 2.sp,
                ),
                child: ExplorerMovesHeader(
                  sort: defaultExplorerMoveSort(ExplorerMoveSortField.games),
                  onSort: (_) {},
                  onFilter: () {},
                  hasActiveFilters: false,
                ),
              ),
              Divider(color: colors.divider, height: 1),
              for (final (i, move) in _moves.indexed) ...[
                if (i > 0) divider(),
                ExplorerMoveRow(
                  aggregate: move,
                  currentFen: _position.fen,
                  exploredMoves: _position.ucis,
                  filters: filters,
                  onTap: () {},
                ),
              ],
              divider(),
              ExplorerMovesSummaryRow(
                aggregates: _moves,
                currentFen: _position.fen,
                exploredMoves: _position.ucis,
                filters: filters,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
