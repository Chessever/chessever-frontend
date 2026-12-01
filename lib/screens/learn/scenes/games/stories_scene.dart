import 'dart:math' as math;

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/widgets/board_game_title_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/player_first_row_detail_widget.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/feed/providers/feed_eval_provider.dart'
    show FeedEval, feedPositionEvalProvider;
import 'package:chessever2/screens/learn/learn_classic_games.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/stories/story_models.dart';
import 'package:chessever2/screens/stories/story_pages.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show PageBackButton, SearchHeaderMetrics;
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Stories: the real story face ([StoryCollectionPage]) on the three games
/// Learn keeps, its first story the Opera Game's 16.Qb8+, the queen given
/// for mate. The hand swipes up: the face gives a little, as it does, and
/// the game opens on its board at that move, as the pushed board screen
/// does (its title chip, its player rows, the board and the move list at
/// 16.Qb8+). The hand taps back and the story returns.
class LearnStoriesScene extends LearnLiveScene {
  LearnStoriesScene();

  static const String slug = 'learn-classic-games';

  /// The three classics, as the app keeps them, each told by its own
  /// moments; no puzzles, so every page is a moment.
  late final Collection collection = Collection(
    id: slug,
    slug: slug,
    kind: CollectionKind.book,
    title: 'Classic games',
    gameCount: learnClassicPgns.length,
    contentVersion: 'learn-1',
    access: CollectionAccess.free,
  );

  late final List<GamesTourModel> games = learnClassicGames();

  late final StoryBatch batch = () {
    final stories = [
      for (final (i, pgn) in learnClassicPgns.indexed)
        buildStoryGame(
          _gameOf(games[i]),
          pgn: pgn,
          segments: pickStorySegments(parseStoryPgn(pgn)!, maxPuzzles: 0),
        ),
    ];
    return StoryBatch(
      games: stories,
      ordered: [for (final s in stories) s.game],
      gameCount: stories.length,
      signature: storySignature(collection),
    );
  }();

  /// The first story's moment: the Opera Game's 16.Qb8+.
  StorySegment get moment => batch.frameAt(0)!.position;

  static CollectionGame _gameOf(GamesTourModel game) {
    CollectionPlayerSide side(PlayerCard p) =>
        CollectionPlayerSide(name: p.name, key: 'name:${p.name.toLowerCase()}');
    return CollectionGame.fromPreviewCard(
      CollectionGameCard(
        id: game.gameId,
        white: side(game.whitePlayer),
        black: side(game.blackPlayer),
        result: '1-0',
      ),
    )!;
  }

  @override
  late final List<Override> overrides = [
    storyBatchProvider.overrideWith((ref, slug) => batch),
    // Belt and braces: an inactive face never asks for an evaluation, and
    // no engine may run here.
    feedPositionEvalProvider.overrideWith(
      (ref, request) => Stream.value(FeedEval.none),
    ),
  ];

  @override
  double canvasHeight(double width) => width * 1.72;

  @override
  Alignment get focus => const Alignment(0, -0.25);

  @override
  double get stillAt => 0.64;

  /// The story's run: the bar fills and the move lands early in it.
  static double progress(double t) => math.min(1, t / 0.5) * 0.55;

  /// The face's give under the finger, as the viewer rubber-bands an
  /// upward drag: 0.3 of the travel, at most 64.
  static double give(double t, double travel) {
    final pull = learnSpan(t, 0.12, 0.38, curve: Curves.easeOut);
    final back = learnSpan(t, 0.4, 0.5, curve: Curves.easeOutBack);
    return -math.min(64.sp, 0.3 * travel * pull) * (1 - back);
  }

  /// The board's page: in after the release, out after back.
  static double board(double t) =>
      learnSpan(t, 0.4, 0.5, curve: Curves.easeOutCubic) *
      (1 - learnSpan(t, 0.8, 0.92, curve: Curves.easeInOutCubic));

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _StoriesStage(scene: this, driver: driver);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    final low = Offset(size.width * 0.5, size.height * 0.62);
    final high = Offset(size.width * 0.5, size.height * 0.3);
    final back = Offset(
      SearchHeaderMetrics.leadingInset + SearchHeaderMetrics.backTarget / 2,
      kToolbarHeight / 2,
    );
    final touch =
        LearnHands.drag(t, low, high, start: 0.12, end: 0.38, leave: 0.44) ??
        LearnHands.tap(t, back, press: 0.76, leave: 0.84);
    return LearnHand([?touch]);
  }
}

class _StoriesStage extends StatefulWidget {
  const _StoriesStage({required this.scene, required this.driver});

  final LearnStoriesScene scene;
  final LearnSceneDriver driver;

  @override
  State<_StoriesStage> createState() => _StoriesStageState();
}

class _StoriesStageState extends State<_StoriesStage> {
  late final LearnFollow _progress = LearnFollow(
    widget.driver.t,
    LearnStoriesScene.progress,
  );
  late final LearnFollow _give = LearnFollow(
    widget.driver.t,
    (t) => LearnStoriesScene.give(t, widget.driver.canvas.height * 0.32),
  );
  late final LearnFollow _board = LearnFollow(
    widget.driver.t,
    LearnStoriesScene.board,
  );

  @override
  void dispose() {
    _progress.dispose();
    _give.dispose();
    _board.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scene = widget.scene;
    final face = StoryCollectionPage(
      collection: scene.collection,
      storyIndex: 0,
      progress: _ListenableAnimation(_progress),
      chrome: kAlwaysCompleteAnimation,
      backdrop: colors.background,
      onClose: () {},
      onOpenGame: () {},
      onOpenCollection: () {},
      onRetry: () {},
      // Not the viewer's live face: it subscribes to no evaluation (the
      // classics record none, so the bar shows none either way), reports
      // no reading or puzzle state and makes no screen-reader announcement.
      active: false,
    );
    return ColoredBox(
      color: colors.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: Listenable.merge([_give, _board]),
            builder: (context, child) => Transform.translate(
              // The board's page pushes the story a little left, as a
              // pushed route's parallax does.
              offset: Offset(
                -0.3 * widget.driver.canvas.width * _board.value,
                _give.value,
              ),
              child: child,
            ),
            child: RepaintBoundary(child: face),
          ),
          AnimatedBuilder(
            animation: _board,
            builder: (context, child) {
              final shown = _board.value;
              if (shown <= 0) return const SizedBox.shrink();
              return FractionalTranslation(
                translation: Offset(1 - shown, 0),
                child: child,
              );
            },
            child: RepaintBoundary(
              child: _BoardPage(
                game: scene.games.first,
                pgn: learnClassicPgns.first,
                moment: scene.moment,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A [ValueListenable] as the [Animation] the story face takes.
class _ListenableAnimation extends Animation<double> {
  _ListenableAnimation(this._source);

  final ValueListenable<double> _source;

  @override
  double get value => _source.value;

  @override
  AnimationStatus get status => AnimationStatus.forward;

  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _source.removeListener(listener);

  @override
  void addStatusListener(AnimationStatusListener listener) {}

  @override
  void removeStatusListener(AnimationStatusListener listener) {}
}

/// The game on its board at the story's move, as the board screen opens it:
/// the bar with its back chevron and title chip, the player rows around the
/// board, and the move list with the move current.
class _BoardPage extends ConsumerWidget {
  const _BoardPage({
    required this.game,
    required this.pgn,
    required this.moment,
  });

  final GamesTourModel game;
  final String pgn;
  final StorySegment moment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final tree = NotationTreeBuilder.build(ChessGame.fromPgn(game.gameId, pgn));
    final turn = moment.fenAfter.split(' ')[1] == 'b' ? Side.black : Side.white;
    Widget row(bool white) => Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 6.sp),
      child: PlayerFirstRowDetailWidget(
        gamesTourModel: game,
        isWhitePlayer: white,
        isCurrentPlayer: turn == (white ? Side.white : Side.black),
        playerView: PlayerView.boardView,
        showClock: false,
        nameMenu: false,
        ignoreNoSpoilers: true,
      ),
    );
    return ColoredBox(
      color: colors.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final boardSize = constraints.maxWidth;
          return SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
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
                          child: Center(
                            child: PageBackButton(onPressed: () {}),
                          ),
                        ),
                      ),
                      SizedBox(width: 4.sp),
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: BoardGameTitleChip(
                            games: [game],
                            currentGameIndex: 0,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                row(false),
                StaticChessboard(
                  size: boardSize,
                  orientation: Side.white,
                  fen: moment.fenAfter,
                  lastMove: moment.move,
                  settings: StaticChessboardSettings(
                    colorScheme: settings.colorScheme,
                    pieceAssets: settings.pieceAssets,
                    enableCoordinates: settings.showCoordinates,
                  ),
                ),
                row(true),
                NotationMainlinePanel(
                  tree: tree,
                  // The mainline's pointer is its move index: 16.Qb8+ is
                  // the 31st move, index 30.
                  currentPointerId: '${moment.ply - 1}',
                  pieceAssets: settings.pieceAssets,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
