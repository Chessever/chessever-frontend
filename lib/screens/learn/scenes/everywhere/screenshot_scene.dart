import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart'
    show kGameEndingRedColor;
import 'package:chessever2/screens/chessboard/notation/notation_pointer.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/utils/game_share_utils.dart';
import 'package:chessever2/screens/chessboard/widgets/board_fallen_king_overlay.dart';
import 'package:chessever2/screens/chessboard/widgets/board_pinch_layout.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/share_game_screen.dart';
import 'package:chessever2/screens/learn/scenes/board_surface/board_stage_parts.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Screenshot a game to share it: the Opera Game's last position on the
/// board page, both side buttons pressed (the screenshot), and the app's own
/// share screen ([ShareGameScreen], which the screenshot nudge pushes) over
/// the board: the card of the game with its quick actions.
///
/// The canvas is a phone's screen at the reader's own width, so the share
/// screen lays out exactly as it does on their phone. The board page under
/// it is assembled from the board's own parts (app bar, player rows, the
/// board with its engine bar and its game-end king, the move list on the
/// last move): the page itself runs the engine and cannot sit on a stage.
///
/// The share data is what the board hands the share screen for this game
/// at its end: the game's PGN, [buildGameShareSnapshot] of it, no link (an
/// imported game has none, [buildGameShareUrl]) and the checkmate's
/// evaluation as the board sets it (+100, mate 0).
class LearnScreenshotScene extends LearnLiveScene {
  const LearnScreenshotScene();

  // The beats, in loop phase.
  static const double press = 0.12;
  static const double flash = press + 0.05;
  static const double opens = press + 0.07;

  /// The share screen's route fades in over 300 ms and out on close.
  static const double closes = 0.86;
  static const double gone = 0.92;
  static final double _fade = 300 / kLearnLoop.inMilliseconds;

  /// The board's evaluation at a checkmate White gave
  /// ([ChessBoardState.evaluation] at game over).
  static const double mateEvaluation = 100;

  /// How far the share screen is shown: 0 before the screenshot and after
  /// it closes.
  static double share(double t) {
    if (t < opens || t >= gone) return 0;
    if (t >= closes) {
      return 1 - learnSpan(t, closes, gone, curve: Curves.easeIn);
    }
    return learnSpan(
      t,
      opens,
      opens + _fade,
      curve: Curves.easeOut,
    ).clamp(0.02, 1.0);
  }

  /// The system's screenshot flash: a quick white wash and gone.
  static double flashAt(double t) {
    if (t < flash || t > flash + 0.07) return 0;
    final k = (t - flash) / 0.07;
    return 0.6 * (k < 0.25 ? k / 0.25 : 1 - (k - 0.25) / 0.75);
  }

  /// A phone's screen: the share screen's card and actions with a margin.
  @override
  double canvasHeight(double width) => width * 1.62;

  /// A cover keeps the answer: the share card's foot with its quick
  /// actions (Share Image, Share GIF, Copy FEN).
  @override
  Alignment get focus => const Alignment(0, 0.72);

  @override
  double get stillAt => 0.6;

  @override
  bool get ownMotion => true;

  /// The player rows read the engine settings: defaults, never the
  /// reader's own from the server.
  @override
  List<Override> get overrides => learnBoardSurfaceOverrides();

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _ScreenshotStage(driver: driver);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    // The side button on the right edge, volume up on the left: pressed
    // together.
    final right = LearnHands.tap(
      t,
      Offset(size.width - 7, size.width * 0.58),
      press: press,
      leave: press + 0.1,
    );
    final left = LearnHands.tap(
      t,
      Offset(7, size.width * 0.48),
      press: press,
      leave: press + 0.1,
    );
    return LearnHand([
      ?right,
      if (left != null)
        LearnTouch(
          at: left.at,
          down: left.down,
          shown: left.shown,
          taps: left.taps,
          lean: 1,
        ),
    ]);
  }
}

class _ScreenshotStage extends StatefulWidget {
  const _ScreenshotStage({required this.driver});

  final LearnSceneDriver driver;

  @override
  State<_ScreenshotStage> createState() => _ScreenshotStageState();
}

class _ScreenshotStageState extends State<_ScreenshotStage> {
  /// The Opera Game after 17.Rd8#, its last move.
  late final LearnClassicPosition _end = () {
    final opera = LearnClassicPosition.of(0, 0);
    return LearnClassicPosition.of(0, opera.chess.mainline.length - 1);
  }();
  late final NotationTree _tree = NotationTreeBuilder.build(_end.chess);
  late final ResolvedGameShareData _share = ResolvedGameShareData(
    pgn: _end.game.pgn!,
    shareUrl: buildGameShareUrl(game: _end.game),
    snapshot: buildGameShareSnapshot(game: _end.game, pgn: _end.game.pgn!),
    evaluation: LearnScreenshotScene.mateEvaluation,
    mate: 0,
    isFlipped: false,
    isAtGameEnd: true,
  );
  late final LearnFollow _shown = LearnFollow(
    widget.driver.t,
    LearnScreenshotScene.share,
  );
  late final LearnFollow _flash = LearnFollow(
    widget.driver.t,
    LearnScreenshotScene.flashAt,
  );

  @override
  void dispose() {
    _shown.dispose();
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: _BoardPage(position: _end, tree: _tree),
        ),
        // The share screen exists only while it is shown, so each loop
        // opens a fresh one (its card and rows coming in on their own
        // springs, the king toppling); each frame only fades the route.
        ValueListenableBuilder<double>(
          valueListenable: _shown,
          child: PopupGlassNoFrost(
            child: ShareGameScreen(game: _end.game, shareData: _share),
          ),
          builder: (context, shown, screen) => shown <= 0
              ? const SizedBox.shrink()
              : Opacity(opacity: shown.clamp(0.0, 1.0), child: screen),
        ),
        IgnorePointer(
          child: ValueListenableBuilder<double>(
            valueListenable: _flash,
            builder: (context, flash, _) => flash <= 0
                ? const SizedBox.shrink()
                : ColoredBox(color: Colors.white.withValues(alpha: flash)),
          ),
        ),
      ],
    );
  }
}

/// The board page under the share screen, from the board's own parts: the
/// app bar with the game's title chip, the players, the board at its
/// starting width beside the engine bar (the reader's own board look), the
/// mated king fallen on its red square as the board shows a won game's end,
/// and the move list on the last move.
class _BoardPage extends ConsumerWidget {
  const _BoardPage({required this.position, required this.tree});

  final LearnClassicPosition position;
  final NotationTree tree;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final width = MediaQuery.sizeOf(context).width;
    final size = learnBoardRange(width).initial;
    final last = tree.mainline.length - 1;
    return ColoredBox(
      color: context.colors.background,
      child: Column(
        children: [
          LearnBoardAppBar(games: [position.game], index: 0),
          LearnPlayerRow(position: position, white: false),
          SizedBox(height: 1.h),
          BoardWithEvalBarLayout(
            boardSize: size,
            evalBarWidth: learnEvalBarWidth,
            // As the board feeds its bar at a checkmate White gave.
            evalBar: EvaluationBarWidget(
              width: learnEvalBarWidth,
              height: size,
              isFlipped: false,
              evaluation: LearnScreenshotScene.mateEvaluation,
              mate: 0,
              isEvaluating: false,
              isWhiteToMove: position.turn == Side.white,
              positionKey: position.fen,
            ),
            board: SizedBox.square(
              dimension: size,
              child: Stack(
                children: [
                  LearnBoard(position: position, size: size),
                  ?_fallenKing(settings, size),
                ],
              ),
            ),
          ),
          SizedBox(height: 1.h),
          LearnPlayerRow(position: position, white: true),
          SizedBox(height: 8.sp),
          // The panel stays put; its moves are scrolled to the last one.
          Expanded(
            child: NotationPanelSurface(
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.bottomCenter,
                  maxHeight: double.infinity,
                  child: LearnMainlineMoves(
                    tree: tree,
                    currentPointerId: NotationPointer.encode([last]),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The loser's king tipped over on its red square, as the board marks a
  /// won game at its last move.
  Widget? _fallenKing(BoardSettingsNew settings, double size) {
    final board = position.position.board;
    final loser = position.turn;
    final square = board.kingOf(loser);
    final image =
        settings.pieceAssets[loser == Side.white
            ? PieceKind.whiteKing
            : PieceKind.blackKing];
    if (!position.position.isCheckmate || square == null || image == null) {
      return null;
    }
    final file = square.file;
    final rank = 7 - square.rank;
    final scheme = settings.colorScheme;
    return BoardFallenKingOverlay(
      left: file * size / 8,
      top: rank * size / 8,
      squareSize: size / 8,
      pieceImage: image,
      squareColor: Color.alphaBlend(
        kGameEndingRedColor,
        (file + rank).isEven ? scheme.lightSquare : scheme.darkSquare,
      ),
    );
  }
}
