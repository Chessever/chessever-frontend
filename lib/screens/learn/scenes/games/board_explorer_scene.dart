import 'dart:math' as math;

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_bottom_navbar.dart';
import 'package:chessever2/screens/gamebase/models/move_aggregate.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/screens/gamebase/utils/explorer_move_sort.dart';
import 'package:chessever2/screens/gamebase/widgets/board_workspace_controls.dart';
import 'package:chessever2/screens/gamebase/widgets/move_statistics_panel.dart';
import 'package:chessever2/screens/gamebase/widgets/position_games_sheet.dart'
    show explorerSheetSurface;
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show PageBackButton, SearchHeaderMetrics;
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Profile's Board: the Opening Explorer on its own board, laid out as its
/// phone page lays it out (the bar with the view toggle, the board, the move
/// table on its sheet, the board's own bottom bar). The hand plays 1.e4 and
/// 1...e5 with the explorer's taps, and the real move rows follow each
/// position; then it holds the back arrow and the line steps back to the
/// start.
///
/// The table counts the three classic games Learn carries, so every number,
/// result and date in it is true: all three open 1.e4 e5, then 2.Nf3 in the
/// Opera Game (1858) and the Evergreen (1852), 2.f4 in the Immortal (1851),
/// each won by White.
class LearnBoardExplorerGamesScene extends LearnLiveScene {
  LearnBoardExplorerGamesScene();

  /// The line, a move at a time: (uci, played at, taken back at).
  static const List<(String, double, double)> line = [
    ('e2e4', 0.24, 0.86),
    ('e7e5', 0.48, 0.8),
  ];

  /// The moves played by [t].
  static int depthAt(double t) {
    var depth = 0;
    for (final (_, on, off) in line) {
      if (t >= on && t < off) depth++;
    }
    return depth;
  }

  static final DateTime _opera = DateTime(1858, 11, 2);

  /// The classics' moves from each position of the line.
  static final List<List<MoveAggregate>> tables = [
    [
      MoveAggregate(
        uci: 'e2e4',
        white: 3,
        black: 0,
        draws: 0,
        total: 3,
        lastPlayed: _opera,
      ),
    ],
    [
      MoveAggregate(
        uci: 'e7e5',
        white: 3,
        black: 0,
        draws: 0,
        total: 3,
        lastPlayed: _opera,
      ),
    ],
    [
      // Opera Game, Paris 1858; Evergreen Game, Berlin 1852.
      MoveAggregate(
        uci: 'g1f3',
        white: 2,
        black: 0,
        draws: 0,
        total: 2,
        lastPlayed: _opera,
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
    ],
  ];

  @override
  bool get ownMotion => true;

  @override
  double canvasHeight(double width) => width * 1.84;

  @override
  Alignment get focus => const Alignment(0, -0.62);

  @override
  double get stillAt => 0.64;

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _ExplorerStage(driver: driver);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final g = _ExplorerGeometry.of(size);
    final touch =
        LearnHands.tap(t, g.square('e2'), press: 0.14, leave: 0.17) ??
        LearnHands.tap(t, g.square('e4'), press: 0.24, leave: 0.3) ??
        LearnHands.tap(t, g.square('e7'), press: 0.4, leave: 0.43) ??
        LearnHands.tap(t, g.square('e5'), press: 0.48, leave: 0.56) ??
        LearnHands.hold(t, g.back, press: 0.74, answer: 0.86, leave: 0.88);
    return LearnHand([?touch]);
  }
}

/// Where the explorer page puts things on a canvas, by its phone layout.
class _ExplorerGeometry {
  _ExplorerGeometry._(this.board, this.back, this.barTop);

  factory _ExplorerGeometry.of(Size canvas) {
    const appBar = kToolbarHeight;
    const bar = kBottomNavigationBarHeight;
    final body = canvas.height - appBar - bar;
    final evalBar = 20.sp;
    final size = math.max(
      1.0,
      math.min(canvas.width - 48.sp - evalBar - 4.sp, body - 48.sp - 240.h),
    );
    final rowWidth = evalBar + 4.sp + size;
    final left = (canvas.width - rowWidth) / 2 + evalBar + 4.sp;
    final board = Rect.fromLTWH(left, appBar + 24.sp, size, size);
    final button = canvas.width / 4;
    final barTop = canvas.height - bar;
    return _ExplorerGeometry._(
      board,
      Offset(button * 2.5, barTop + bar / 2),
      barTop,
    );
  }

  final Rect board;

  /// The back arrow's middle.
  final Offset back;
  final double barTop;

  Offset square(String name) {
    final s = Square.fromName(name);
    final side = board.width / 8;
    return Offset(
      board.left + (s.file + 0.5) * side,
      board.top + (7 - s.rank + 0.5) * side,
    );
  }
}

class _ExplorerStage extends ConsumerStatefulWidget {
  const _ExplorerStage({required this.driver});

  final LearnSceneDriver driver;

  @override
  ConsumerState<_ExplorerStage> createState() => _ExplorerStageState();
}

class _ExplorerStageState extends ConsumerState<_ExplorerStage> {
  late final LearnFollow _depthFollow = LearnFollow(
    widget.driver.t,
    (t) => LearnBoardExplorerGamesScene.depthAt(t).toDouble(),
  );
  late int _depth = _depthFollow.value.round();
  late final ChessboardController _board = ChessboardController(
    game: _gameData(_depth),
  );

  /// The positions of the line, and the uci into each.
  static final List<(Position, Move?)> _positions = () {
    Position at = Chess.initial;
    final out = <(Position, Move?)>[(at, null)];
    for (final (uci, _, _) in LearnBoardExplorerGamesScene.line) {
      final move = Move.parse(uci)!;
      at = at.play(move);
      out.add((at, move));
    }
    return out;
  }();

  @override
  void initState() {
    super.initState();
    _depthFollow.addListener(_step);
  }

  @override
  void dispose() {
    _depthFollow.removeListener(_step);
    _depthFollow.dispose();
    _board.dispose();
    super.dispose();
  }

  void _step() {
    final next = _depthFollow.value.round();
    if (next == _depth) return;
    _board.updatePosition(_gameData(next));
    setState(() => _depth = next);
  }

  GameData _gameData(int depth) {
    final (position, move) = _positions[depth];
    return GameData(
      fen: position.fen,
      playerSide: PlayerSide.none,
      sideToMove: position.turn,
      validMoves: const {},
      lastMove: move,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final canvas = widget.driver.canvas;
    final g = _ExplorerGeometry.of(canvas);
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final fen = _positions[_depth].$1.fen;
    final explored = [
      for (final (uci, _, _) in LearnBoardExplorerGamesScene.line.take(_depth))
        uci,
    ];
    final moves = LearnBoardExplorerGamesScene.tables[_depth];
    const filters = GamebaseFilters();
    Widget divider() =>
        Divider(color: colors.divider, height: 1, indent: 12.sp);
    final button = canvas.width / 4;

    return ColoredBox(
      color: colors.surface,
      child: Stack(
        children: [
          // The bar: back, and the view toggle on Explorer.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: kToolbarHeight,
            child: Row(
              children: [
                SizedBox(
                  width:
                      SearchHeaderMetrics.leadingInset +
                      SearchHeaderMetrics.backTarget,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: SearchHeaderMetrics.leadingInset,
                    ),
                    child: Center(child: PageBackButton(onPressed: () {})),
                  ),
                ),
                Flexible(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ExplorerViewToggle(
                      currentPage: 0,
                      onSelected: (_) {},
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned.fromRect(
            rect: g.board,
            child: RepaintBoundary(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4.br),
                child: Chessboard(
                  size: g.board.width,
                  controller: _board,
                  orientation: Side.white,
                  onMove: (_, {viaDragAndDrop}) {},
                  settings: ChessboardSettings(
                    enableCoordinates: settings.showCoordinates,
                    animationDuration: const Duration(milliseconds: 200),
                    colorScheme: settings.colorScheme,
                    pieceAssets: settings.pieceAssets,
                    pieceShiftMethod: PieceShiftMethod.tapTwoSquares,
                    autoQueenPromotionOnPremove: false,
                    enablePremoves: false,
                  ),
                ),
              ),
            ),
          ),
          // The sheet under the board, with the move table.
          Positioned(
            left: 0,
            right: 0,
            top: g.board.bottom + 24.sp,
            bottom: kBottomNavigationBarHeight,
            child: Container(
              decoration: BoxDecoration(
                color: explorerSheetSurface(context),
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(16.br),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              // The games chips pulse forever in the app; at rest here.
              child: TickerMode(
                enabled: false,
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
                          sort: defaultExplorerMoveSort(
                            ExplorerMoveSortField.games,
                          ),
                          onSort: (_) {},
                          onFilter: () {},
                          hasActiveFilters: false,
                        ),
                      ),
                      Divider(color: colors.divider, height: 1),
                      for (final (i, move) in moves.indexed) ...[
                        if (i > 0) divider(),
                        ExplorerMoveRow(
                          key: ValueKey('learn-explorer-${move.uci}'),
                          aggregate: move,
                          currentFen: fen,
                          exploredMoves: explored,
                          filters: filters,
                          onTap: () {},
                        ),
                      ],
                      if (moves.length > 1) ...[
                        divider(),
                        ExplorerMovesSummaryRow(
                          aggregates: moves,
                          currentFen: fen,
                          exploredMoves: explored,
                          filters: filters,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          // The board's bottom bar: engine, flip, back, forward.
          Positioned(
            left: 0,
            right: 0,
            top: g.barTop,
            height: kBottomNavigationBarHeight,
            child: ColoredBox(
              color: colors.background,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ChessSvgBottomNavbar(
                    width: button,
                    svgPath: SvgAsset.laptop,
                    onPressed: () {},
                  ),
                  ChessSvgBottomNavbar(
                    width: button,
                    svgPath: SvgAsset.refresh,
                    onPressed: () {},
                  ),
                  ChessSvgBottomNavbarWithLongPress(
                    svgPath: SvgAsset.left_arrow,
                    width: button,
                    onPressed: _depth > 0 ? () {} : null,
                  ),
                  ChessSvgBottomNavbarWithLongPress(
                    svgPath: SvgAsset.right_arrow,
                    width: button,
                    onPressed: null,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
