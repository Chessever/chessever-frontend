import 'dart:math' as math;

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/provider/board_eval_restart_policy.dart';
import 'package:chessever2/screens/chessboard/utils/engine_pv_arrows.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/chessboard/utils/engine_pv_palette.dart';
import 'package:chessever2/screens/chessboard/widgets/engine_pv_layouts.dart';
import 'package:chessever2/screens/chessboard/widgets/engine_pv_spans.dart';
import 'package:chessever2/screens/chessboard/widgets/board_fallen_king_overlay.dart';
import 'package:chessever2/screens/chessboard/widgets/board_pinch_layout.dart';
import 'package:chessever2/screens/feed/widgets/feed_board.dart'
    show kFeedFallenSquare;
import 'package:chessever2/screens/learn/learn_classic_games.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/services/discovery_dots/discovery_dots_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Morphy's Opera Game (Paris, 1858), the board lessons' game.
final ChessGame learnOperaGame = ChessGame.fromPgn(
  'learn-classic-0',
  learnClassicPgns[0],
);

/// One position on a demo board: what the board's controller is handed.
@immutable
class LearnBoardFrame {
  LearnBoardFrame(this.fen, {this.lastMove}) {
    final position = Position.setupPosition(Rule.chess, Setup.parseFen(fen));
    turn = position.turn;
    check = position.isCheck ? position.board.kingOf(position.turn) : null;
  }

  /// The position after [ply] moves of the Opera Game (0 is the start).
  factory LearnBoardFrame.opera(int ply) {
    if (ply <= 0) return LearnBoardFrame(learnOperaGame.startingFen);
    final move = learnOperaGame.mainline[ply - 1];
    return LearnBoardFrame(move.fen, lastMove: Move.parse(move.uci));
  }

  final String fen;
  final Move? lastMove;
  late final Side turn;
  late final Square? check;

  /// The board's non-interactive game data, check square included, as the
  /// board builds it for a position it only shows.
  GameData get game => GameData(
    fen: fen,
    playerSide: PlayerSide.none,
    sideToMove: turn,
    validMoves: const {},
    lastMove: lastMove,
    kingSquareInCheck: check,
  );

  @override
  bool operator ==(Object other) =>
      other is LearnBoardFrame &&
      other.fen == fen &&
      other.lastMove == lastMove;

  @override
  int get hashCode => Object.hash(fen, lastMove);
}

/// A value read off the loop that only notifies when it changes: the
/// discrete beats of a demo (which position, which menu), so the widgets
/// they drive rebuild a few times a loop, never every frame.
class LearnBeat<T> extends ChangeNotifier implements ValueListenable<T> {
  LearnBeat(this._t, this.of) : _value = of(_t.value);

  final ValueListenable<double> _t;
  final T Function(double t) of;
  T _value;

  @override
  T get value => _value;

  void _tick() {
    final next = of(_t.value);
    if (next == _value) return;
    _value = next;
    notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) {
      _value = of(_t.value);
      _t.addListener(_tick);
    }
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) _t.removeListener(_tick);
  }

  @override
  void dispose() {
    _t.removeListener(_tick);
    super.dispose();
  }
}

/// The phone board's width in a column [width] wide, before any pinch:
/// the board page's own range ([boardPinchWidthRange]), beside the eval bar
/// when [evalBar] is on (the board page's 20.sp side bar).
double learnBoardSize(double width, {bool evalBar = false}) =>
    boardPinchWidthRange(
      columnWidth: width,
      sideBarWidth: evalBar ? learnEvalBarWidth : 0,
      screenWidth: width,
      horizontalMargin: 16.sp * 2,
    ).initial;

/// The board page's eval bar width on a phone.
double get learnEvalBarWidth => 20.sp;

/// The board page's board: chessground's [Chessboard] on the reader's own
/// board theme, pieces and coordinates, with the settings the analysis
/// board passes it, driven by a controller fed [frame]. [fallen] lays the
/// board's fallen-king overlay on that side's king, as the board does at
/// the end of a decisive game.
class LearnBoard extends ConsumerStatefulWidget {
  const LearnBoard({
    super.key,
    required this.size,
    required this.frame,
    this.shapes,
    this.fallen,
    this.animate = true,
  });

  final double size;
  final ValueListenable<LearnBoardFrame> frame;
  final ValueListenable<Set<Shape>>? shapes;
  final ValueListenable<Side?>? fallen;

  /// Pieces slide 200 ms between positions, as on the board; off under
  /// reduced motion.
  final bool animate;

  @override
  ConsumerState<LearnBoard> createState() => _LearnBoardState();
}

class _LearnBoardState extends ConsumerState<LearnBoard> {
  late final ChessboardController _controller = ChessboardController(
    game: widget.frame.value.game,
  );

  @override
  void initState() {
    super.initState();
    widget.frame.addListener(_onFrame);
  }

  @override
  void didUpdateWidget(LearnBoard old) {
    super.didUpdateWidget(old);
    if (old.frame != widget.frame) {
      old.frame.removeListener(_onFrame);
      widget.frame.addListener(_onFrame);
      _onFrame();
    }
  }

  void _onFrame() {
    final next = widget.frame.value;
    if (next.game.fen == _controller.fen &&
        next.lastMove == _controller.lastMove) {
      return;
    }
    _controller.updatePosition(next.game, animate: widget.animate);
  }

  @override
  void dispose() {
    widget.frame.removeListener(_onFrame);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.colorScheme ?? const BoardSettingsNew().colorScheme,
      ),
    );
    final pieceAssets = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.pieceAssets ?? const BoardSettingsNew().pieceAssets,
      ),
    );
    final showCoordinates = ref.watch(
      boardSettingsProviderNew.select(
        (s) => s.valueOrNull?.showCoordinates ?? true,
      ),
    );
    final size = widget.size;
    final settings = ChessboardSettings(
      enableCoordinates: showCoordinates,
      animationDuration: widget.animate
          ? const Duration(milliseconds: 200)
          : Duration.zero,
      dragFeedbackScale: 1,
      dragTargetKind: DragTargetKind.none,
      pieceShiftMethod: PieceShiftMethod.tapTwoSquares,
      autoQueenPromotionOnPremove: false,
      enablePremoves: false,
      pieceOrientationBehavior: PieceOrientationBehavior.facingUser,
      colorScheme: colorScheme,
      pieceAssets: pieceAssets,
    );
    Widget board(Set<Shape> shapes) => Chessboard(
      size: size,
      controller: _controller,
      settings: settings,
      orientation: Side.white,
      shapes: shapes,
    );
    final shapes = widget.shapes;
    final plain = shapes == null
        ? board(const <Shape>{})
        : ValueListenableBuilder<Set<Shape>>(
            valueListenable: shapes,
            builder: (context, value, _) => board(value),
          );
    final fallen = widget.fallen;
    return RepaintBoundary(
      child: MediaQuery.withNoTextScaling(
        child: SizedBox.square(
          dimension: size,
          child: fallen == null
              ? plain
              : ValueListenableBuilder<Side?>(
                  valueListenable: fallen,
                  child: plain,
                  builder: (context, loser, child) {
                    final square = loser == null
                        ? null
                        : Position.setupPosition(
                            Rule.chess,
                            Setup.parseFen(widget.frame.value.fen),
                          ).board.kingOf(loser);
                    final image = loser == null
                        ? null
                        : pieceAssets[loser == Side.white
                              ? PieceKind.whiteKing
                              : PieceKind.blackKing];
                    // The board keeps its place in the tree either way, so
                    // it is never rebuilt when the king falls or stands.
                    if (square == null || image == null) {
                      return Stack(children: [child!]);
                    }
                    final squareSize = size / 8;
                    final file = square.file;
                    final rank = 7 - square.rank;
                    final light = (file + rank) % 2 == 0;
                    return Stack(
                      children: [
                        child!,
                        BoardFallenKingOverlay(
                          left: file * squareSize,
                          top: rank * squareSize,
                          squareSize: squareSize,
                          pieceImage: image,
                          squareColor: Color.alphaBlend(
                            kFeedFallenSquare,
                            light
                                ? colorScheme.lightSquare
                                : colorScheme.darkSquare,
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

/// The x centre of the [index]th of [count] buttons in the board's bottom
/// bar laid in [bar], by the bar's own arithmetic (phone: equal slots
/// across the width; tablet: capped slots, centred).
double learnBarSlotX(Rect bar, int index, {int count = 4}) {
  final full = bar.width;
  final tablet = ResponsiveHelper.isTablet;
  final content = !tablet
      ? full
      : ResponsiveHelper.isLandscape
      ? math.min(full, 800.0)
      : math.min(full * 0.85, 720.0);
  final slot = tablet ? math.min(content / count, 140.0) : content / count;
  final left = bar.left + (full - slot * count) / 2;
  return left + slot * (index + 0.5);
}

/// The board bar's height: the bar's own (56, 70 on a tablet).
double get learnBarHeight => ResponsiveHelper.isTablet
    ? kBottomNavigationBarHeight + 14.0
    : kBottomNavigationBarHeight;

/// The screen's bottom inset under the bar (a phone's home indicator),
/// which the bar's own SafeArea keeps clear.
double get learnBarInset => 16.sp;

/// The board's bottom bar at the foot of a demo: [bar] over the screen's
/// bottom inset, as on a phone. [rowKey] marks the buttons' row.
class LearnBoardBarSlot extends StatelessWidget {
  const LearnBoardBarSlot({super.key, required this.rowKey, required this.bar});

  final GlobalKey rowKey;
  final Widget bar;

  @override
  Widget build(BuildContext context) {
    final inset = learnBarInset;
    return SizedBox(
      height: learnBarHeight + inset,
      child: Stack(
        children: [
          Positioned.fill(
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: EdgeInsets.only(bottom: inset),
                viewPadding: EdgeInsets.only(bottom: inset),
              ),
              child: bar,
            ),
          ),
          // The buttons' row, for the hand to aim at.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: learnBarHeight,
            child: IgnorePointer(child: SizedBox.expand(key: rowKey)),
          ),
        ],
      ),
    );
  }
}

/// Engine settings at their defaults, settled from the first frame, so a
/// demo never reads (or writes) the reader's own.
class LearnDefaultEngineSettings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() =>
      SynchronousFuture<EngineSettings>(const EngineSettings());
}

/// No discovery dots: a demo's buttons never light one.
class LearnNoDiscoveryDots extends DiscoveryDotsNotifier {
  @override
  DiscoveryDotsState build() => const DiscoveryDotsState();
}

/// The providers the board's bottom bar reads, fixed for a demo: default
/// engine settings, no search depth, no discovery dots.
List<Override> learnBoardBarOverrides() => [
  engineSettingsProviderNew.overrideWith(LearnDefaultEngineSettings.new),
  engineDepthStatusProvider.overrideWithValue(null),
  discoveryDotsProvider.overrideWith(LearnNoDiscoveryDots.new),
];

/// The keys one stage's copy of a scene hangs on its real widgets so the
/// hand can aim at them. Made by the scene's State (every GlobalKey lives in
/// a State) and lent to the scene while it is mounted.
class LearnTargets {
  /// Fills the scene's whole canvas: tells which stage the keys belong to.
  final GlobalKey root = GlobalKey(debugLabel: 'learn targets root');
  final Map<String, GlobalKey> _keys = {};

  /// The key named [id], made on first use.
  GlobalKey operator [](String id) =>
      _keys.putIfAbsent(id, () => GlobalKey(debugLabel: 'learn $id'));
}

/// The targets of every stage showing one scene. A scene is shared by every
/// stage that shows it (a list cover and its lesson at once), so the hand
/// asks for the targets laid out on its own canvas.
class LearnTargetSets {
  final List<LearnTargets> _sets = [];

  void add(LearnTargets targets) => _sets.add(targets);
  void remove(LearnTargets targets) => _sets.remove(targets);

  /// The targets whose root covers exactly [find]'s canvas.
  LearnTargets? of(LearnFinder find) {
    final canvas = find.canvas;
    if (canvas.isEmpty) return null;
    for (final targets in _sets) {
      final rect = find.rect(targets.root);
      if (rect == null) continue;
      if (rect.topLeft.distance < 0.5 &&
          (rect.bottomRight - Offset(canvas.width, canvas.height)).distance <
              0.5) {
        return targets;
      }
    }
    return null;
  }
}

/// Registers [targets] with [sets] for as long as it is mounted, and puts
/// [LearnTargets.root] round [child], filling the canvas.
class LearnTargetsHost extends StatefulWidget {
  const LearnTargetsHost({
    super.key,
    required this.sets,
    required this.targets,
    required this.child,
  });

  final LearnTargetSets sets;
  final LearnTargets targets;
  final Widget child;

  @override
  State<LearnTargetsHost> createState() => _LearnTargetsHostState();
}

class _LearnTargetsHostState extends State<LearnTargetsHost> {
  @override
  void initState() {
    super.initState();
    widget.sets.add(widget.targets);
  }

  @override
  void dispose() {
    widget.sets.remove(widget.targets);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox.expand(key: widget.targets.root, child: widget.child);
}

/// The Opera Game after 15...Nxd7 (ply 30), White to move, and the three
/// lines Stockfish gives there: the app's Stockfish 19 build, with the app's
/// options (one thread, 32 MB hash, MultiPV 3), depth 20, run once offline
/// and kept as its own moves. Never an engine running in the app.
abstract final class LearnOperaLines {
  /// Plies played: 15...Nxd7 is the 30th.
  static const int ply = 30;

  /// The lines as the engine printed them (UCI), best first.
  static const List<(List<String> ucis, double? eval, int? mate)> raw = [
    (['b3b8', 'd7b8', 'd1d8'], null, 2),
    (
      [
        'b3b7', 'f7f6', 'b7c8', 'e8e7', 'g5e3', 'g7g6', //
        'c8c7', 'e7e8', 'e3a7', 'f6f5', 'a2a4', 'f8e7',
      ],
      4.30,
      null,
    ),
    (
      [
        'b3c3', 'f7f6', 'c3c8', 'e8e7', 'g5e3', 'g7g6', //
        'c8c7', 'e7e8', 'e3a7', 'f6f5', 'a2a4', 'f8e7',
      ],
      4.30,
      null,
    ),
  ];

  /// The depth that run reached: what the engine button's depth reads.
  static const int depth = 20;

  /// The position the lines start from.
  static final LearnBoardFrame base = LearnBoardFrame.opera(ply);

  /// The move number the lines start at (16), White to move.
  static int get moveNumber => Setup.parseFen(base.fen).fullmoves;

  /// Line [variant] as the board writes it: move numbers and moves.
  static List<String> formatted(int variant) => formatEnginePvNotation(
    lines[variant].sanMoves,
    moveNumber,
    base.turn == Side.white,
  );

  /// The lines as the board holds them: moves, SAN and the evaluation.
  static final List<AnalysisLine> lines = [
    for (final (ucis, eval, mate) in raw) _line(ucis, eval, mate),
  ];

  static AnalysisLine _line(List<String> ucis, double? eval, int? mate) {
    var position = Position.setupPosition(Rule.chess, Setup.parseFen(base.fen));
    final moves = <Move>[];
    final sans = <String>[];
    for (final uci in ucis) {
      final move = Move.parse(uci)!;
      final (next, san) = position.makeSan(move);
      moves.add(move);
      sans.add(san);
      position = next;
    }
    return AnalysisLine(
      moves: moves,
      sanMoves: sans,
      evaluation: eval,
      mate: mate,
    );
  }

  /// The board after the first [count] moves of line [variant] (the PV
  /// preview's position for move index count-1).
  static LearnBoardFrame preview(int variant, int count) {
    var position = Position.setupPosition(Rule.chess, Setup.parseFen(base.fen));
    Move? last;
    for (final move in lines[variant].moves.take(count)) {
      position = position.play(move);
      last = move;
    }
    return LearnBoardFrame(position.fen, lastMove: last);
  }

  /// The engine's arrows on [base]: the first move of each line, as the
  /// board draws them with Show Arrows on (three at most by default).
  static final Set<Shape> arrows = buildEnginePvArrows(
    firstMoveUcis: [for (final (ucis, _, _) in raw) ucis.first],
    maxArrows: const EngineSettings().getMaxArrowsOnBoard(),
    legalForFen: base.fen,
    colorMode: EngineArrowColorMode.variantPalette,
  ).toSet();
}

/// The boxes of the moves of one engine line drawn by the board's engine
/// list under [list], in canvas coordinates ([root] fills the canvas):
/// move index i is entry i. The [row]th line's move text is the
/// [row]th paragraph holding widgets (its moves) under the list.
List<Rect> learnPvMoveRects(GlobalKey root, GlobalKey list, {int row = 0}) {
  final rootBox = root.currentContext?.findRenderObject();
  final listBox = list.currentContext?.findRenderObject();
  if (rootBox is! RenderBox || listBox is! RenderBox) return const [];
  if (!rootBox.attached || !listBox.attached) return const [];
  final lines = <RenderParagraph>[];
  void walk(RenderObject node) {
    if (node is RenderParagraph) {
      var hasWidgets = false;
      node.visitChildren((_) => hasWidgets = true);
      if (hasWidgets) {
        lines.add(node);
        return;
      }
    }
    node.visitChildren(walk);
  }

  walk(listBox);
  if (row >= lines.length) return const [];
  final rects = <Rect>[];
  lines[row].visitChildren((child) {
    if (child is RenderBox && child.hasSize) {
      rects.add(
        MatrixUtils.transformRect(
          child.getTransformTo(rootBox),
          Offset.zero & child.size,
        ),
      );
    }
  });
  return rects;
}

/// The board's engine list (its default phone layout, as the board pads
/// it under the board) with [LearnOperaLines], move [previewIndex] of the
/// first line highlighted. [cursor] marks that move, as the board's cursor
/// key does, and its row scrolls to it.
class LearnOperaPvList extends ConsumerWidget {
  const LearnOperaPvList({super.key, this.previewIndex, this.cursor});

  final int? previewIndex;
  final GlobalKey? cursor;

  /// The list's height at the default text size: three rows and their
  /// dividers, with the board's padding round them.
  static double get height => 8.sp + EnginePvListView.rowHeight * 3 + 2 + 4.h;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final items = <EnginePvItem>[
      for (final (i, line) in LearnOperaLines.lines.indexed)
        () {
          final previewing = i == 0 && previewIndex != null;
          final value = line.isMate
              ? (line.mate ?? 0).toDouble()
              : (line.evaluation ?? 0);
          return EnginePvItem(
            evalText: enginePvEvalLabel(line),
            moveSpans: buildEnginePvMoveSpans(
              context,
              tokens: enginePvTokens(LearnOperaLines.formatted(i)),
              previewMoveIndex: previewing ? previewIndex : null,
              useFigurine: settings.useFigurine,
              pieceAssets: settings.pieceAssets,
              selectedMoveKey: previewing ? cursor : null,
            ),
            accentColor: enginePvVariantColor(i, isSelected: true),
            isWhiteWinning: value > 0,
            isBlackWinning: value < 0,
            isPrimary: i == 0,
            scrollTargetKey: previewing ? cursor : null,
          );
        }(),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(16.sp, 8.sp, 16.sp, 4.h),
      child: EnginePvListView(
        items: items,
        slotCount: items.length,
        maxRows: 3,
        trailingDivider: false,
      ),
    );
  }
}

/// What the board's engine lines show instead of the lines when the board
/// is on a finished position (a previewed mate among them): the board's
/// own "Game Over" row, as `_buildPvListLayout` draws it. That row is
/// private markup in the board; this is the same icon, text and spacing.
class LearnEngineGameOverRow extends StatelessWidget {
  const LearnEngineGameOverRow({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.sp, 8.sp, 16.sp, 8.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.flag_outlined,
            color: context.colors.accentText,
            size: 20.sp,
          ),
          SizedBox(width: 8.w),
          Text(
            'Game Over',
            style: TextStyle(
              color: context.colors.textPrimary,
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
