import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/notation/notation_token_builder.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/chessboard/widgets/board_game_title_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/board_pinch_layout.dart';
import 'package:chessever2/screens/chessboard/widgets/board_save_action_icon.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/like_flight.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/player_first_row_detail_widget.dart';
import 'package:chessever2/screens/learn/learn_classic_games.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessground/chessground.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Engine settings at their defaults, settled from the first frame: the
/// player rows read them, and a demo never loads (or writes) the reader's
/// own from the server.
class LearnBoardEngineDefaults extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() =>
      SynchronousFuture<EngineSettings>(const EngineSettings());
}

/// The providers every board demo fixes. Board theme and pieces stay the
/// reader's own (local settings, already loaded by the app).
List<Override> learnBoardSurfaceOverrides() => [
  engineSettingsProviderNew.overrideWith(LearnBoardEngineDefaults.new),
];

/// A value of the loop that tells its listeners only when it changes, so a
/// real widget fed from it rebuilds while it moves and rests while it holds.
class LearnSettledFollow extends ValueNotifier<double> {
  LearnSettledFollow(this._t, this.of) : super(of(_t.value)) {
    _t.addListener(_follow);
  }

  final ValueListenable<double> _t;
  final double Function(double t) of;

  void _follow() => value = of(_t.value);

  @override
  void dispose() {
    _t.removeListener(_follow);
    super.dispose();
  }
}

/// The keys one stage's copy of a board scene hangs on its real widgets.
/// Made by the scene's State; every GlobalKey lives there.
class LearnBoardTargets {
  /// Fills the scene's canvas: tells which stage the keys belong to.
  final GlobalKey root = GlobalKey(debugLabel: 'learn board root');

  /// The board itself, its top-left the board's a8 corner.
  final GlobalKey board = GlobalKey(debugLabel: 'learn board');
}

/// The targets of every stage showing one scene. A scene is shared by every
/// stage that shows it (a list cover and its lesson at once), so the hand
/// takes the targets laid out on its own canvas.
class LearnBoardTargetRing {
  final List<LearnBoardTargets> _all = [];

  void add(LearnBoardTargets targets) => _all.add(targets);
  void remove(LearnBoardTargets targets) => _all.remove(targets);

  /// The board's box on [find]'s canvas, or null before it lays out.
  Rect? boardOn(LearnFinder find) {
    final canvas = find.canvas;
    if (canvas.isEmpty) return null;
    for (final targets in _all) {
      final root = find.rect(targets.root);
      if (root == null) continue;
      if (root.topLeft.distance < 0.5 &&
          (root.bottomRight - Offset(canvas.width, canvas.height)).distance <
              0.5) {
        return find.rect(targets.board);
      }
    }
    return null;
  }
}

/// Lends one stage's [targets] to [ring] while it is mounted, and puts
/// [LearnBoardTargets.root] round [child], filling the canvas.
class LearnBoardTargetsHost extends StatefulWidget {
  const LearnBoardTargetsHost({
    super.key,
    required this.ring,
    required this.targets,
    required this.child,
  });

  final LearnBoardTargetRing ring;
  final LearnBoardTargets targets;
  final Widget child;

  @override
  State<LearnBoardTargetsHost> createState() => _LearnBoardTargetsHostState();
}

class _LearnBoardTargetsHostState extends State<LearnBoardTargetsHost> {
  @override
  void initState() {
    super.initState();
    widget.ring.add(widget.targets);
  }

  @override
  void didUpdateWidget(LearnBoardTargetsHost old) {
    super.didUpdateWidget(old);
    if (old.ring != widget.ring || old.targets != widget.targets) {
      old.ring.remove(old.targets);
      widget.ring.add(widget.targets);
    }
  }

  @override
  void dispose() {
    widget.ring.remove(widget.targets);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SizedBox.expand(key: widget.targets.root, child: widget.child);
}

/// One of the classic games stopped after a move: what the board, the
/// player rows and the title chip of a demo show.
@immutable
class LearnClassicPosition {
  const LearnClassicPosition._({
    required this.game,
    required this.chess,
    required this.ply,
    required this.position,
    required this.lastMove,
  });

  /// [ply] is the mainline index of the last move played (0 is White's
  /// first move).
  factory LearnClassicPosition.of(int gameIndex, int ply) {
    final chess = ChessGame.fromPgn(
      'learn-classic-$gameIndex',
      learnClassicPgns[gameIndex],
    );
    Position position = Chess.initial;
    Move? last;
    for (final move in chess.mainline.take(ply + 1)) {
      last = position.parseSan(move.san);
      position = position.play(last!);
    }
    final game = learnClassicGames()[gameIndex].copyWith(
      fen: position.fen,
      lastMove: last?.uci,
    );
    return LearnClassicPosition._(
      game: game,
      chess: chess,
      ply: ply,
      position: position,
      lastMove: last,
    );
  }

  final GamesTourModel game;
  final ChessGame chess;
  final int ply;
  final Position position;
  final Move? lastMove;

  String get fen => position.fen;
  Side get turn => position.turn;

  /// The mainline moves up to here, as the explorer receives them.
  List<String> get ucis => [
    for (final move in chess.mainline.take(ply + 1)) move.uci,
  ];
}

/// Three positions every demo of the board can show truthfully: in each,
/// White has a mate in one, so the engine bar's "#1" is a fact, not a
/// reading.
abstract final class LearnMateInOne {
  /// Opera Game, after 16...Nxb8: 17.Rd8#.
  static LearnClassicPosition opera() => LearnClassicPosition.of(0, 31);

  /// Immortal Game, after 22...Nxf6: 23.Be7#.
  static LearnClassicPosition immortal() => LearnClassicPosition.of(1, 43);

  /// Evergreen Game, after 23...Kf8: 24.Bxe7#.
  static LearnClassicPosition evergreen() => LearnClassicPosition.of(2, 45);
}

/// The board's sizes at a canvas [width], from the board's own pinch math:
/// the engine bar's column, and the range a pinch moves in.
BoardPinchWidthRange learnBoardRange(double width, {bool evalBar = true}) =>
    boardPinchWidthRange(
      columnWidth: width,
      sideBarWidth: evalBar ? learnEvalBarWidth : 0,
      screenWidth: width,
    );

double get learnEvalBarWidth => 20.sp;

/// The real chessground board, read-only, with the reader's own board theme
/// and pieces, as the analysis board sets it up.
class LearnBoard extends ConsumerStatefulWidget {
  const LearnBoard({super.key, required this.position, required this.size});

  final LearnClassicPosition position;
  final double size;

  @override
  ConsumerState<LearnBoard> createState() => _LearnBoardState();
}

class _LearnBoardState extends ConsumerState<LearnBoard> {
  late final ChessboardController _controller = ChessboardController(
    game: _data(widget.position),
  );

  static GameData _data(LearnClassicPosition p) => GameData(
    fen: p.fen,
    playerSide: PlayerSide.none,
    sideToMove: p.turn,
    validMoves: const {},
    lastMove: p.lastMove,
    kingSquareInCheck: p.position.isCheck
        ? p.position.board.kingOf(p.turn)
        : null,
  );

  @override
  void didUpdateWidget(LearnBoard old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      _controller.updatePosition(_data(widget.position), animate: false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    return MediaQuery.withNoTextScaling(
      child: Chessboard(
        size: widget.size,
        controller: _controller,
        settings: ChessboardSettings(
          enableCoordinates: settings.showCoordinates,
          animationDuration: const Duration(milliseconds: 200),
          dragFeedbackScale: 1,
          dragTargetKind: DragTargetKind.none,
          pieceShiftMethod: PieceShiftMethod.tapTwoSquares,
          autoQueenPromotionOnPremove: false,
          enablePremoves: false,
          pieceOrientationBehavior: PieceOrientationBehavior.facingUser,
          colorScheme: settings.colorScheme,
          pieceAssets: settings.pieceAssets,
        ),
        orientation: Side.white,
      ),
    );
  }
}

/// The engine bar beside the board, showing White's mate in one.
class LearnMateBar extends StatelessWidget {
  const LearnMateBar({super.key, required this.position, required this.height});

  final LearnClassicPosition position;
  final double height;

  @override
  Widget build(BuildContext context) => EvaluationBarWidget(
    width: learnEvalBarWidth,
    height: height,
    isFlipped: false,
    // The board's bar reads a mate as a full bar for the side that mates,
    // labelled "#1".
    evaluation: 10,
    mate: 1,
    isEvaluating: false,
    isWhiteToMove: position.turn == Side.white,
    positionKey: position.fen,
  );
}

/// The board with its engine bar, as the board page lays them out.
class LearnBoardRow extends StatelessWidget {
  const LearnBoardRow({
    super.key,
    required this.position,
    required this.size,
    this.evalBar = true,
    this.boardKey,
    this.overlay,
  });

  final LearnClassicPosition position;
  final double size;
  final bool evalBar;
  final Key? boardKey;

  /// Laid over the board alone, as the like burst is.
  final Widget? overlay;

  @override
  Widget build(BuildContext context) => BoardWithEvalBarLayout(
    boardSize: size,
    evalBarWidth: evalBar ? learnEvalBarWidth : 0,
    evalBar: evalBar ? LearnMateBar(position: position, height: size) : null,
    board: SizedBox(
      key: boardKey,
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          LearnBoard(position: position, size: size),
          if (overlay != null) Positioned.fill(child: overlay!),
        ],
      ),
    ),
  );
}

/// A player row above or below the board, as the board page draws it, with
/// nothing to tap and no clock.
class LearnPlayerRow extends StatelessWidget {
  const LearnPlayerRow({
    super.key,
    required this.position,
    required this.white,
  });

  final LearnClassicPosition position;
  final bool white;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: PlayerFirstRowDetailWidget(
      playerView: PlayerView.boardView,
      isWhitePlayer: white,
      isCurrentPlayer: (position.turn == Side.white) == white,
      gamesTourModel: position.game,
      showClock: false,
      nameMenu: false,
      ignoreNoSpoilers: true,
    ),
  );
}

/// The board page's app bar as a game shows it: back, the title chip, then
/// event info, the save slot and the menu. Nothing in it answers a tap.
class LearnBoardAppBar extends StatelessWidget {
  const LearnBoardAppBar({
    super.key,
    required this.games,
    required this.index,
    this.liked = false,
    this.phase = LikeFlightPhase.idle,
    this.heartBadgeKey,
  });

  final List<GamesTourModel> games;
  final int index;
  final bool liked;
  final LikeFlightPhase phase;
  final Key? heartBadgeKey;

  static const double height = kToolbarHeight;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      height: height,
      child: AppBar(
        elevation: 0,
        primary: false,
        automaticallyImplyLeading: false,
        backgroundColor: colors.background,
        surfaceTintColor: colors.background,
        leadingWidth:
            SearchHeaderMetrics.leadingInset + SearchHeaderMetrics.backTarget,
        titleSpacing: 4.sp,
        leading: Padding(
          padding: EdgeInsetsDirectional.only(
            start: SearchHeaderMetrics.leadingInset,
          ),
          child: Center(child: PageBackButton(onPressed: () {})),
        ),
        title: BoardGameTitleChip(games: games, currentGameIndex: index),
        // The board's action row at rest: a 4.sp gutter each side of
        // event info, the save slot and the menu.
        actions: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 4.sp),
              IconButton(
                icon: Icon(
                  Icons.info_outline_rounded,
                  color: colors.textPrimary,
                  size: 20.sp,
                ),
                tooltip: 'Event info',
                onPressed: () {},
              ),
              IconButton(
                icon: BoardSaveActionIcon(
                  status: AutoSaveStatus.idle,
                  liked: liked,
                  phase: phase,
                  heartBadgeKey: heartBadgeKey,
                ),
                tooltip: 'Save analysis',
                onPressed: () {},
              ),
              IconButton(
                icon: Icon(
                  Icons.more_vert,
                  color: colors.textPrimary,
                  size: 22.sp,
                ),
                tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                onPressed: () {},
              ),
              SizedBox(width: 4.sp),
            ],
          ),
        ],
      ),
    );
  }
}

/// The moves of a game's main line as the board's panel scrolls them: the
/// same chips, run and body as [NotationMainlinePanel], without the panel's
/// surface, which stays put while its moves scroll under it.
class LearnMainlineMoves extends StatelessWidget {
  const LearnMainlineMoves({
    super.key,
    required this.tree,
    required this.currentPointerId,
    this.currentKey,
    this.firstKey,
  });

  final NotationTree tree;
  final String currentPointerId;

  /// Put on the current move's chip.
  final Key? currentKey;

  /// Put on the first move's chip.
  final Key? firstKey;

  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      final settings =
          ref.watch(boardSettingsProviderNew).valueOrNull ??
          const BoardSettingsNew();
      final pointerMap = <String, NotationMoveNode>{};
      final tokens = buildNotationTokens(
        tree.mainline,
        depth: 0,
        startingPly: tree.startingPly,
        pointerMap: pointerMap,
        forcedOpenIds: const <String>{},
        variationComments: const <String, String>{},
        lichessAnnotations: const {},
        collapsedVariationIds: const <String>{},
        expandedVariationIds: const <String>{},
      );
      final currentPly = pointerMap[currentPointerId]?.ply ?? -1;
      return NotationMovesBody(
        rows: [
          NotationMoveRun(
            children: [
              for (final token in tokens)
                if (token.type == NotationTokenType.move ||
                    token.type == NotationTokenType.ellipsis)
                  NotationMoveChip(
                    key: token.pointerId == currentPointerId
                        ? currentKey
                        : token.pointerId == '0'
                        ? firstKey
                        : null,
                    token: token,
                    currentPly: currentPly,
                    isCurrent: token.pointerId == currentPointerId,
                    nags: token.node?.move.nags ?? const <int>[],
                    useFigurine: settings.useFigurine,
                    pieceAssets: settings.pieceAssets,
                  ),
            ],
          ),
        ],
      );
    },
  );
}
