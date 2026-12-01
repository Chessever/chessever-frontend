import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/player_first_row_detail_widget.dart';
import 'package:chessever2/screens/feed/models/feed_models.dart';
import 'package:chessever2/screens/feed/providers/feed_provider.dart';
import 'package:chessever2/screens/feed/widgets/feed_action_row.dart';
import 'package:chessever2/screens/feed/widgets/feed_deck.dart';
import 'package:chessever2/screens/feed/widgets/feed_layout.dart';
import 'package:chessever2/screens/feed/widgets/feed_live_board.dart';
import 'package:chessever2/screens/feed/widgets/feed_move_strip.dart';
import 'package:chessever2/screens/feed/widgets/feed_post_header.dart';
import 'package:chessever2/screens/feed/widgets/feed_scrub.dart';
import 'package:chessever2/screens/learn/learn_classic_games.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Feed: two real game posts, one over the other as the Feed pages them,
/// each built from the post's own pieces on the post's own geometry
/// ([FeedLayout]): the header, the player rows, the eval bar and the live
/// board, the evaluation chart, the scrub line with the speed button, and
/// the action rail. The Immortal Game replays around 18.Bd6; the hand swipes
/// up to the Opera Game, replaying from move 4, then back down.
///
/// A stand-in for the post itself ([FeedClip] owns playback, the engine and
/// the reader's likes); every piece on screen is the real widget. The
/// classics carry no evaluation, so the bar and chart show none, as a post
/// does before its engine answers.
class LearnFeedScene extends LearnLiveScene {
  LearnFeedScene();

  /// The Immortal Game, 17.Nd5 to 18...Bxg1.
  static const int immortal = 1;
  static const List<int> immortalPlies = [33, 34, 35, 36];

  /// The Opera Game, 3...Bg4 to 5.Qxf3.
  static const int opera = 0;
  static const List<int> operaPlies = [6, 7, 8, 9];

  /// The post on screen steps a move each beat while it is in view.
  static int immortalAt(double t) {
    // Out of view from 0.44, it goes back to its first move for the return.
    if (t >= 0.55) return immortalPlies.first;
    final step = (t / 0.12).floor().clamp(0, immortalPlies.length - 1);
    return immortalPlies[step];
  }

  static int operaAt(double t) {
    if (t < 0.48 || t >= 0.92) return operaPlies.first;
    final step = ((t - 0.48) / 0.08).floor().clamp(0, operaPlies.length - 1);
    return operaPlies[step];
  }

  /// Up to the next post, then back.
  static double _up(double t) => learnSpan(t, 0.14, 0.44);
  static double _down(double t) => learnSpan(t, 0.66, 0.9);

  @override
  bool get ownMotion => true;

  @override
  double canvasHeight(double width) => width * 1.56;

  @override
  Alignment get focus => const Alignment(0, -0.3);

  @override
  double get stillAt => 0.6;

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _FeedPages(driver: driver);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final size = find.canvas;
    if (size.isEmpty) return LearnHand.none;
    // On the board's left half, clear of the hold-to-speed right third.
    final low = Offset(size.width * 0.38, size.height * 0.6);
    final high = Offset(size.width * 0.38, size.height * 0.22);
    final touch =
        LearnHands.drag(t, low, high, start: 0.14, end: 0.44, leave: 0.5) ??
        LearnHands.drag(t, high, low, start: 0.66, end: 0.9, leave: 0.92);
    return LearnHand([?touch]);
  }
}

class _FeedPages extends StatefulWidget {
  const _FeedPages({required this.driver});

  final LearnSceneDriver driver;

  @override
  State<_FeedPages> createState() => _FeedPagesState();
}

class _FeedPagesState extends State<_FeedPages> {
  late final LearnFollow _offset = LearnFollow(
    widget.driver.t,
    (t) => LearnFeedScene._up(t) - LearnFeedScene._down(t),
  );
  late final LearnFollow _immortal = LearnFollow(
    widget.driver.t,
    (t) => LearnFeedScene.immortalAt(t).toDouble(),
  );
  late final LearnFollow _opera = LearnFollow(
    widget.driver.t,
    (t) => LearnFeedScene.operaAt(t).toDouble(),
  );
  late final List<FeedItem> _items = [
    for (final i in [LearnFeedScene.immortal, LearnFeedScene.opera])
      feedWatchItem(learnClassicGames()[i], learnClassicPgns[i])!,
  ];

  @override
  void dispose() {
    _offset.dispose();
    _immortal.dispose();
    _opera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final l = FeedLayout.resolve(
          constraints,
          MediaQuery.textScalerOf(context),
          evalWidth: 20.w,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            // The deck stays still under the pages, as in Feed.
            Positioned(
              left: 0,
              right: 0,
              top: l.deckTop,
              bottom: 0,
              child: const FeedBottomDeck(),
            ),
            LearnPages(
              axis: Axis.vertical,
              offset: _offset,
              children: [
                _FeedPost(item: _items[0], ply: _immortal),
                _FeedPost(item: _items[1], ply: _opera),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// One post, its pieces placed as [FeedClip] places them.
class _FeedPost extends StatefulWidget {
  const _FeedPost({required this.item, required this.ply});

  final FeedItem item;

  /// The ply on the board, as a double to ride a [LearnFollow].
  final ValueListenable<double> ply;

  @override
  State<_FeedPost> createState() => _FeedPostState();
}

class _FeedPostState extends State<_FeedPost> {
  final GlobalKey _likeIconKey = GlobalKey();
  late int _shown = widget.ply.value.round();
  late final ChessboardController _board = ChessboardController(
    game: _gameData(_shown),
  );

  @override
  void initState() {
    super.initState();
    widget.ply.addListener(_step);
    // One rebuild after the first frame tells the bar no evaluation is
    // coming, so it shows none instead of waiting.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.ply.removeListener(_step);
    _board.dispose();
    super.dispose();
  }

  void _step() {
    final next = widget.ply.value.round();
    if (next == _shown) return;
    _board.updatePosition(_gameData(next));
    setState(() => _shown = next);
  }

  GameData _gameData(int ply) {
    final at = widget.item.plies[ply];
    final position = Chess.fromSetup(Setup.parseFen(at.fen));
    final uci = at.uci;
    return GameData(
      fen: at.fen,
      playerSide: PlayerSide.none,
      sideToMove: position.turn,
      validMoves: const {},
      lastMove: uci == null ? null : Move.parse(uci),
      kingSquareInCheck: position.isCheck
          ? position.board.kingOf(position.turn)
          : null,
    );
  }

  Widget _row(FeedLayout l, {required bool white}) {
    final turn = widget.item.plies[_shown].fen.split(' ')[1] == 'b'
        ? Side.black
        : Side.white;
    return SizedBox(
      height: l.rowHeight,
      child: Align(
        alignment: Alignment.centerLeft,
        child: PlayerFirstRowDetailWidget(
          gamesTourModel: widget.item.game,
          isWhitePlayer: white,
          isCurrentPlayer: turn == (white ? Side.white : Side.black),
          playerView: PlayerView.listView,
          showClock: widget.item.game.hasStarted,
          replayMoveTimes: const [],
          replayMoveIndex: _shown - 1,
          nameMenu: false,
          fontSizeOverride: FeedLayout.playerFontSize,
          revealResult: false,
          ignoreNoSpoilers: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return LayoutBuilder(
      builder: (context, constraints) {
        final l = FeedLayout.resolve(
          constraints,
          MediaQuery.textScalerOf(context),
          evalWidth: 20.w,
        );
        final event = item.eventLabel?.trim() ?? '';
        final opening = item.game.openingName?.trim() ?? '';
        final position = Chess.fromSetup(
          Setup.parseFen(item.plies[_shown].fen),
        );
        return Stack(
          children: [
            Positioned(
              left: l.contentLeft,
              top: l.headerTop,
              width: l.contentWidth,
              height: l.headerHeight,
              child: FeedPostHeader(
                height: l.headerHeight,
                parts: [
                  if (event.isNotEmpty)
                    FeedHeaderPart(
                      id: 'event',
                      pieces: [FeedHeaderPiece.text(event)],
                      shrinkable: true,
                    ),
                  if (opening.isNotEmpty)
                    FeedHeaderPart(
                      id: 'opening',
                      pieces: [
                        FeedHeaderPiece.text(
                          opening,
                          tone: FeedHeaderTone.secondary,
                        ),
                      ],
                      shrinkable: true,
                    ),
                ],
              ),
            ),
            Positioned(
              left: l.contentLeft,
              top: l.blackRowTop,
              width: l.contentWidth,
              height: l.rowHeight,
              child: _row(l, white: false),
            ),
            Positioned(
              left: l.contentLeft,
              top: l.boardTop,
              width: l.contentWidth,
              height: l.board,
              child: Row(
                children: [
                  EvaluationBarWidget(
                    width: l.evalWidth,
                    height: l.board,
                    isFlipped: false,
                    evaluation: null,
                    mate: null,
                    isEvaluating: false,
                    isWhiteToMove: position.turn == Side.white,
                    positionKey: null,
                  ),
                  RepaintBoundary(
                    child: FeedLiveBoard(
                      controller: _board,
                      size: l.board,
                      onMove: (_, {viaDragAndDrop}) {},
                      onTouchedSquare: (_) {},
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: l.contentLeft,
              top: l.whiteRowTop,
              width: l.contentWidth,
              height: l.rowHeight,
              child: _row(l, white: true),
            ),
            Positioned(
              left: l.contentLeft,
              top: l.graphTop,
              width: l.contentWidth,
              height: l.graphHeight,
              child: FeedEvaluationGraph(
                item: item,
                ply: _shown,
                height: l.graphHeight,
                runEndInset: l.railReserve,
                onSeek: (_) {},
                onStart: (_) {},
                onUpdate: (_) {},
                onEnd: () {},
              ),
            ),
            Positioned(
              left: 0,
              top: l.scrubTop,
              width: l.leftColumnRight,
              height: FeedLayout.scrubHeight,
              child: Row(
                children: [
                  Expanded(
                    child: FeedScrubStrip(
                      progress: item.plyCount <= 0 ? 1 : _shown / item.plyCount,
                      scrubbing: false,
                      inset: l.contentLeft,
                      onStart: (_) {},
                      onUpdate: (_) {},
                      onEnd: () {},
                    ),
                  ),
                  FeedSpeedButton(
                    labelOffset: const Offset(
                      0,
                      FeedLayout.scrubTrackCenter - FeedLayout.scrubHeight / 2,
                    ),
                    speed: 1,
                    onTap: () {},
                  ),
                ],
              ),
            ),
            Positioned(
              left: l.railLeft,
              top: l.railTop,
              width: FeedLayout.railWidth,
              height: l.railHeight,
              child: FeedActionRail(
                cellHeight: l.railCell,
                liked: false,
                // No frosted plate: the stage draws no backdrop blur.
                backing: false,
                likeIconKey: _likeIconKey,
                onLike: () {},
                onShare: () {},
                onSave: () {},
                onAnalyze: () {},
              ),
            ),
          ],
        );
      },
    );
  }
}
