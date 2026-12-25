import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/learn/learn_classic_games.dart';
import 'package:chessever2/screens/learn/scenes/space/space_scene_kit.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/library/utils/load_saved_analysis.dart';
import 'package:chessever2/screens/my_likes/widgets/date_section_header.dart';
import 'package:chessever2/screens/my_likes/widgets/my_likes_game_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// Likes, the real list: the three classics liked today, each the real
/// like card. The hand swipes the Opera Game left; past the card's own
/// threshold it lets go and the real dismiss runs (the red Remove under
/// it, the slide out), then the list drops the row as Likes does once the
/// like is gone. The row is back when the loop starts again.
class LearnLikesSwipeScene extends LearnLiveScene {
  LearnLikesSwipeScene();

  final LearnKeyRings _rings = LearnKeyRings();

  static const _card = 'card';
  static const _header = 'header';
  static const _next = 'next';

  static const _tags = [
    ['Beautiful Mate'],
    ['Wild Game'],
    ['Beautiful Mate'],
  ];

  static final List<(SavedAnalysis, GamesTourModel)> likes = [
    for (final (i, pgn) in learnClassicPgns.indexed)
      () {
        final game = ChessGame.fromPgn('learn-classic-$i', pgn);
        final md = game.metadata;
        final at = DateTime.utc(2026, 12, 1, 9, 10 - i);
        final analysis = SavedAnalysis(
          id: 'learn-like-$i',
          userId: 'learn',
          folderId: 'liked',
          title: '${md['White']} vs ${md['Black']}',
          sourceGameId: 'learn-classic-$i',
          chessGame: game,
          analysisState: const {},
          variationComments: const {},
          lastViewedPosition: -1,
          tags: _tags[i],
          isFavorite: false,
          createdAt: at,
          updatedAt: at,
        );
        return (analysis, savedAnalysisToCardGame(analysis));
      }(),
  ];

  static const Map<String, int> _tagCounts = {
    'Beautiful Mate': 2,
    'Wild Game': 1,
  };

  // The beats, in loop phase.
  static const double dragStart = 0.14;
  static const double dragEnd = 0.42;
  static const double letGo = 0.43;

  /// The list drops the row once the like is gone.
  static const double dropRow = 0.58;
  static const double reset = 0.95;

  /// How far the finger carries the card, in canvas widths: past the
  /// card's own 0.28 threshold.
  static const double reach = 0.46;

  static double carried(double t) => learnSpan(t, dragStart, dragEnd);

  static bool removed(double t) => t >= dropRow && t < reset;

  @override
  double canvasHeight(double width) => width * 1.02;

  @override
  Alignment get focus => Alignment.topCenter;

  @override
  double get stillAt => 0.36;

  @override
  bool get ownMotion => true;

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _LikesStage(driver: driver, rings: _rings);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final ring = _rings.of(find);
    if (ring == null) return LearnHand.none;
    var card = find.rect(ring[_card]);
    if (card == null || card.height < 1) {
      // Dismissed, the card has no height: it stood under the header, as
      // tall as the next one.
      final header = find.rect(ring[_header]);
      final next = find.rect(ring[_next]);
      if (header == null || next == null) return LearnHand.none;
      card = Rect.fromLTWH(
        next.left,
        header.bottom + 12.h,
        next.width,
        next.height,
      );
    }
    final from = Offset(card.left + card.width * 0.8, card.center.dy);
    final to = from - Offset(find.canvas.width * reach, 0);
    final touch = LearnHands.drag(
      t,
      from,
      to,
      start: dragStart,
      end: dragEnd,
      leave: letGo + 0.04,
    );
    return LearnHand([?touch]);
  }
}

class _LikesStage extends StatefulWidget {
  const _LikesStage({required this.driver, required this.rings});

  final LearnSceneDriver driver;
  final LearnKeyRings rings;

  @override
  State<_LikesStage> createState() => _LikesStageState();
}

class _LikesStageState extends State<_LikesStage> {
  final LearnKeyRing _ring = LearnKeyRing();
  final ValueNotifier<double> _extent = ValueNotifier(0);
  final ValueNotifier<bool> _release = ValueNotifier(false);
  final ValueNotifier<bool> _removed = ValueNotifier(false);

  /// A new card each loop, so nothing of the last dismiss carries over.
  int _round = 0;

  @override
  void initState() {
    super.initState();
    widget.rings.add(_ring);
    widget.driver.t.addListener(_beat);
    _removed.value = LearnLikesSwipeScene.removed(widget.driver.t.value);
    // The card listens from its first frame; hand it the drag after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _beat();
    });
  }

  void _beat() {
    final t = widget.driver.t.value;
    final width = widget.driver.canvas.width;
    final letGo = t >= LearnLikesSwipeScene.letGo;
    final removed = LearnLikesSwipeScene.removed(t);
    if (!letGo && _release.value) {
      // The loop came round: the card back at rest, then on the page.
      _extent.value = 0;
      _release.value = false;
      _round++;
    }
    if (!letGo) {
      _extent.value =
          -width * LearnLikesSwipeScene.reach * LearnLikesSwipeScene.carried(t);
    } else if (!_release.value && !removed) {
      _extent.value = -width * LearnLikesSwipeScene.reach;
      _release.value = true;
    }
    if (_removed.value != removed) {
      if (!removed && _release.value) {
        _extent.value = 0;
        _release.value = false;
        _round++;
      }
      _removed.value = removed;
    }
  }

  @override
  void dispose() {
    widget.driver.t.removeListener(_beat);
    widget.rings.remove(_ring);
    _extent.dispose();
    _release.dispose();
    _removed.dispose();
    super.dispose();
  }

  Widget _card(int i, {Key? key}) {
    final (analysis, game) = LearnLikesSwipeScene.likes[i];
    return MyLikesGameCard(
      key: key,
      analysis: analysis,
      game: game,
      tagCounts: LearnLikesSwipeScene._tagCounts,
      onOpen: () {},
      onRemove: () async {},
      beforeContentAction: () async => false,
      demoExtent: i == 0 ? _extent : null,
      demoRelease: i == 0 ? _release : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final likes = LearnLikesSwipeScene.likes;
    return ColoredBox(
      key: _ring.root,
      color: context.colors.background,
      child: SingleChildScrollView(
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        // Likes' archive list: 16 aside, 8 above, 12 under every row.
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
        child: ValueListenableBuilder<bool>(
          valueListenable: _removed,
          builder: (context, removed, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: 12.h),
                child: DateSectionHeader(
                  key: _ring[LearnLikesSwipeScene._header],
                  dateLabel: 'Today',
                  gameCount: removed ? likes.length - 1 : likes.length,
                  isExpanded: true,
                  onToggle: () {},
                ),
              ),
              for (var i = removed ? 1 : 0; i < likes.length; i++)
                Padding(
                  key: ValueKey('learn-like-row-$i'),
                  padding: EdgeInsets.only(bottom: 12.h),
                  child: i == 0
                      ? KeyedSubtree(
                          key: _ring[LearnLikesSwipeScene._card],
                          child: _card(0, key: ValueKey(_round)),
                        )
                      : _card(
                          i,
                          key: i == 1
                              ? _ring[LearnLikesSwipeScene._next]
                              : null,
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
