import 'dart:math' as math;

import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/screens/favorites/story/live_story.dart';
import 'package:chessever2/screens/favorites/story/story_face.dart';
import 'package:chessever2/screens/favorites/story/story_text.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/player_profile/widgets/lifted_row_menu.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// With this few favorites everyone gets a big card, and nothing needs a
/// search.
const kStoryAllBig = 6;

/// The Favorites page's cards: half a face, half what they did. News is big;
/// players with nothing new are small, two across.
class FavoriteStoryWall extends StatelessWidget {
  const FavoriteStoryWall({
    super.key,
    required this.stories,
    required this.suggestions,
    required this.liveBatch,
    required this.paused,
    required this.onOpen,
    required this.menu,
    required this.onSuggestion,
    required this.onAdd,
    this.allBig = false,
    this.now,
  });

  final List<FavoriteStory> stories;

  /// Who to follow next, best first; the page takes what fits it.
  final List<StorySuggestion> suggestions;
  final LiveGamesBatchKey liveBatch;

  /// Under another page: what is shown stays, and nothing is followed.
  final bool paused;
  final ValueChanged<FavoriteStory> onOpen;
  final List<LibraryMenuAction> Function(BuildContext context, FavoriteStory)
  menu;
  final ValueChanged<StorySuggestion> onSuggestion;
  final ValueChanged<StorySuggestion> onAdd;

  /// A search's matches, however many.
  final bool allBig;

  /// Optional timestamp from the [FavoriteStories] snapshot; quantized to the
  /// minute when omitted so cards do not see a fresh [DateTime] per rebuild.
  final DateTime? now;

  static double get _gap => 4.sp;

  /// Four people fill one screen, under the title and the tabs. The header
  /// folds away as the list scrolls, so it counts the screen, not the list.
  static double bigHeight(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.viewPaddingOf(context);
    final room = size.height - padding.top - padding.bottom - 104.sp;
    return (room / 4 - _gap).clamp(156.sp, 194.sp) * context.textGrowth;
  }

  static int _across(BuildContext context) =>
      ResponsiveHelper.contentMaxWidth.clamp(
            0,
            MediaQuery.sizeOf(context).width,
          ) >=
          640
      ? 2
      : 1;

  @override
  Widget build(BuildContext context) {
    final across = _across(context);
    final rawNow = this.now ?? DateTime.now();
    final now = DateTime(
      rawNow.year,
      rawNow.month,
      rawNow.day,
      rawNow.hour,
      rawNow.minute,
    );
    final everyoneBig = allBig || stories.length <= kStoryAllBig;
    var bigCount = everyoneBig
        ? stories.length
        : stories.where((s) => s.live != null || s.line.isNews).length;
    if (!everyoneBig) {
      if (bigCount < 4) bigCount = 4;
      // No hole beside the last one on a tablet.
      if (bigCount.isOdd && across == 2) bigCount++;
      bigCount = bigCount.clamp(0, stories.length);
    }
    final smallCount = stories.length - bigCount;
    final wanted = everyoneBig
        ? (stories.length < 4 ? 4 - stories.length : 1)
        : 2;
    final nextCount = math.min(wanted, suggestions.length);
    final bigTotal = bigCount + (smallCount == 0 ? nextCount : 0);

    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: 2.sp),
      sliver: SliverMainAxisGroup(
        slivers: [
          _lazyRows(
            count: bigTotal,
            across: across,
            height: bigHeight(context),
            buildItem: (index) {
              if (index < bigCount) {
                final story = stories[index];
                return _StoryCard(
                  key: ValueKey(
                    'story_${story.player.fideId ?? story.player.name}',
                  ),
                  story: story,
                  now: now,
                  faceRight: _faceRight(index, across),
                  batch: liveBatch,
                  paused: paused,
                  onTap: () => onOpen(story),
                  menu: (context) => menu(context, story),
                );
              }
              final suggestion = suggestions[index - bigCount];
              return _SuggestionCard(
                key: ValueKey('suggestion_${suggestion.player.fideId}'),
                suggestion: suggestion,
                faceRight: _faceRight(index, across),
                onTap: () => onSuggestion(suggestion),
                onAdd: () => onAdd(suggestion),
              );
            },
          ),
          if (smallCount > 0) ...[
            _lazyRows(
              count: smallCount,
              across: across * 2,
              height: 86.sp * context.textGrowth,
              buildItem: (index) {
                final story = stories[bigCount + index];
                return _SmallCard(
                  key: ValueKey(
                    'small_${story.player.fideId ?? story.player.name}',
                  ),
                  story: story,
                  onTap: () => onOpen(story),
                  menu: (context) => menu(context, story),
                );
              },
            ),
            if (nextCount > 0)
              _lazyRows(
                count: nextCount,
                across: 2,
                height: 142.sp * context.textGrowth,
                buildItem: (index) {
                  final suggestion = suggestions[index];
                  return _HalfSuggestionCard(
                    key: ValueKey('suggestion_${suggestion.player.fideId}'),
                    suggestion: suggestion,
                    onTap: () => onSuggestion(suggestion),
                    onAdd: () => onAdd(suggestion),
                  );
                },
              ),
          ],
        ],
      ),
    );
  }

  /// The face changes sides from card to card.
  static bool _faceRight(int index, int across) =>
      (index ~/ across + index % across).isOdd;

  /// Cards side by side built lazily in O(1); the last ones of an uneven row
  /// share its width.
  static Widget _lazyRows({
    required int count,
    required int across,
    required double height,
    required Widget Function(int index) buildItem,
  }) => SliverFixedExtentList.builder(
    itemExtent: height + _gap,
    itemCount: (count / across).ceil(),
    itemBuilder: (context, row) {
      final start = row * across;
      final end = math.min(start + across, count);
      return Padding(
        padding: EdgeInsets.only(bottom: _gap),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = start; index < end; index++) ...[
              if (index > start) SizedBox(width: _gap),
              Expanded(child: RepaintBoundary(child: buildItem(index))),
            ],
          ],
        ),
      );
    },
  );
}

/// The page before anything is known: the same cards, empty.
class FavoriteStorySkeleton extends StatelessWidget {
  const FavoriteStorySkeleton({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final across = FavoriteStoryWall._across(context);
    final height = FavoriteStoryWall.bigHeight(context);
    final gap = FavoriteStoryWall._gap;
    final total = count.clamp(1, across == 2 ? 6 : 4);
    final rowCount = (total / across).ceil();
    return SkeletonWidget(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 2.sp),
        child: Column(
          children: [
            for (var row = 0; row < rowCount; row++)
              Padding(
                padding: EdgeInsets.only(bottom: gap),
                child: Row(
                  children: [
                    for (
                      var col = 0;
                      col < math.min(across, total - row * across);
                      col++
                    ) ...[
                      if (col > 0) SizedBox(width: gap),
                      Expanded(
                        child: Bone(
                          width: double.infinity,
                          height: height,
                          borderRadius: BorderRadius.circular(14.br),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A card that is one button, over everything drawn on it.
class _Pressable extends StatelessWidget {
  const _Pressable({
    required this.label,
    required this.radius,
    required this.tone,
    required this.onTap,
    required this.child,
    this.menu,
  });

  final String label;
  final double radius;
  final Color tone;
  final VoidCallback onTap;
  final Widget child;
  final List<LibraryMenuAction> Function(BuildContext context)? menu;

  @override
  Widget build(BuildContext context) {
    final card = Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: tone,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            InkWell(
              onTap: () {
                HapticFeedbackService.selection();
                onTap();
              },
            ),
          ],
        ),
      ),
    );
    if (menu case final menu?) {
      return LiftedRowMenu(
        surfaceColor: Colors.transparent,
        onPreviewTap: onTap,
        actions: menu,
        child: card,
      );
    }
    return card;
  }
}

/// Half face, half words, sides as told.
class _Halves extends StatelessWidget {
  const _Halves({
    required this.face,
    required this.words,
    required this.faceRight,
  });

  final Widget face;
  final Widget words;
  final bool faceRight;

  @override
  Widget build(BuildContext context) {
    final halves = [
      Expanded(child: face),
      Expanded(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16.sp, 13.sp, 10.sp, 12.sp),
          child: words,
        ),
      ),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: faceRight ? halves.reversed.toList() : halves,
    );
  }
}

TextStyle _headline(Color color, {double size = 22}) =>
    AppTypography.textXlBold.copyWith(
      fontSize: size.f,
      height: 25 / 22,
      letterSpacing: -.2,
      color: color,
    );

TextStyle _quiet(Color color) => AppTypography.textXsRegular.copyWith(
  fontSize: 13.f,
  height: 18 / 13,
  letterSpacing: 0,
  color: color,
);

/// The name on top, the news at the bottom, the quiet line under it.
class _Words extends StatelessWidget {
  const _Words({
    required this.player,
    required this.text,
    this.detail,
    this.nameColor,
    this.quiet,
    this.size = 22,
  });

  final StoryPlayer player;
  final String text;
  final Widget? detail;
  final Color? nameColor;
  final Color? quiet;
  final double size;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      StoryName(player: player, color: nameColor, quiet: quiet),
      SizedBox(height: 4.sp),
      Expanded(
        child: Align(
          alignment: Alignment.bottomLeft,
          child: SnugText(
            text,
            maxLines: 3,
            balance: true,
            style: _headline(
              nameColor ?? context.colors.textPrimary,
              size: size,
            ),
          ),
        ),
      ),
      if (detail case final detail?) ...[SizedBox(height: 5.sp), detail],
    ],
  );
}

class _StoryCard extends StatelessWidget {
  const _StoryCard({
    super.key,
    required this.story,
    required this.now,
    required this.faceRight,
    required this.batch,
    required this.paused,
    required this.onTap,
    required this.menu,
  });

  final FavoriteStory story;
  final DateTime now;
  final bool faceRight;
  final LiveGamesBatchKey batch;
  final bool paused;
  final VoidCallback onTap;
  final List<LibraryMenuAction> Function(BuildContext context) menu;

  @override
  Widget build(BuildContext context) {
    final player = story.player;
    final quiet = context.colors.textPrimary.withValues(alpha: .7);

    Widget card(String text, {String? detail, StoryGame? live}) => _Pressable(
      label: [player.fullName, text, ?detail].join('. '),
      radius: 14.br,
      tone: storyTone(context, player.fideId),
      onTap: onTap,
      menu: menu,
      child: _Halves(
        faceRight: faceRight,
        face: StoryFace(
          name: player.name,
          fideId: player.fideId,
          player: player,
        ),
        words: _Words(
          player: player,
          text: text,
          detail: live != null
              ? RepaintBoundary(child: _LiveDetail(game: live))
              : detail == null
              ? null
              : SnugText(detail, style: _quiet(quiet), maxLines: 2),
        ),
      ),
    );

    final live = story.live;
    if (live == null) {
      return card(story.line.text, detail: storyDetail(context, story, now));
    }
    return LiveStory(
      game: live,
      batch: batch,
      paused: paused,
      builder: (context, game, text) => game.result == null
          ? card(text, live: game)
          : card(text, detail: 'Just now'),
    );
  }
}

/// While they play: their clock, and the way in.
class _LiveDetail extends StatelessWidget {
  const _LiveDetail({required this.game});

  final StoryGame game;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = _quiet(
      colors.textPrimary.withValues(alpha: .7),
    ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final g = game.game;
    final hasClock =
        (game.isWhite ? g.whiteClockSeconds : g.blackClockSeconds) != null ||
        (game.isWhite ? g.whiteClockCentiseconds : g.blackClockCentiseconds) >
            0;
    return Row(
      children: [
        Container(
          width: 7.sp,
          height: 7.sp,
          margin: EdgeInsets.only(right: 7.sp),
          decoration: BoxDecoration(
            color: colors.brand,
            shape: BoxShape.circle,
          ),
        ),
        Expanded(
          child: hasClock
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: StoryClock(
                    game: game,
                    isWhite: game.isWhite,
                    style: style,
                  ),
                )
              : Text('Live', style: style),
        ),
        Padding(
          padding: EdgeInsets.only(right: 4.sp),
          child: Text(
            'Watch',
            style: style.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.accentText,
            ),
          ),
        ),
      ],
    );
  }
}

class _SmallCard extends StatelessWidget {
  const _SmallCard({
    super.key,
    required this.story,
    required this.onTap,
    required this.menu,
  });

  final FavoriteStory story;
  final VoidCallback onTap;
  final List<LibraryMenuAction> Function(BuildContext context) menu;

  @override
  Widget build(BuildContext context) {
    final player = story.player;
    return _Pressable(
      label: '${player.fullName}. ${story.line.text}',
      radius: 12.br,
      tone: storyTone(context, player.fideId),
      onTap: onTap,
      menu: menu,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 70.sp,
            child: StoryFace(
              name: player.name,
              fideId: player.fideId,
              small: true,
              player: player,
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(10.sp, 6.sp, 6.sp, 6.sp),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StoryName(player: player, size: 14, lastOnly: true),
                  SizedBox(height: 1.sp),
                  Flexible(
                    child: SnugText(
                      story.line.text,
                      maxLines: 3,
                      style: _quiet(
                        context.colors.textPrimary.withValues(alpha: .8),
                      ).copyWith(height: 16 / 13),
                    ),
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

StoryPlayer _asPlayer(StorySuggestion suggestion) => StoryPlayer(
  name: suggestion.player.name,
  fideId: suggestion.player.fideId,
  federation: suggestion.player.countryCode.isNotEmpty
      ? suggestion.player.countryCode
      : suggestion.player.federation,
);

/// Someone to follow next: the same card without color, and an open heart.
class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    super.key,
    required this.suggestion,
    required this.faceRight,
    required this.onTap,
    required this.onAdd,
  });

  final StorySuggestion suggestion;
  final bool faceRight;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final player = _asPlayer(suggestion);
    return Stack(
      fit: StackFit.expand,
      children: [
        _Pressable(
          label: 'Suggested: ${player.fullName}. ${suggestion.text}',
          radius: 14.br,
          tone: _suggestionTone(context),
          onTap: onTap,
          child: _Halves(
            faceRight: faceRight,
            face: StoryFace(
              name: player.name,
              fideId: player.fideId,
              muted: true,
              player: player,
            ),
            words: _Words(
              player: player,
              text: suggestion.text,
              nameColor: colors.textPrimary.withValues(alpha: .8),
              quiet: colors.textSecondary,
              detail: suggestion.detail == null
                  ? null
                  : Text(
                      suggestion.detail!,
                      style: _quiet(colors.textSecondary),
                    ),
            ),
          ),
        ),
        Align(
          alignment: faceRight ? Alignment.topRight : Alignment.topCenter,
          child: Padding(
            // On the face's own corner, whichever half it is.
            padding: EdgeInsets.only(right: faceRight ? 2.sp : 56.sp),
            child: _OpenHeart(name: player.fullName, onTap: onAdd),
          ),
        ),
      ],
    );
  }
}

/// At the end of a long page: the same person in half the width.
class _HalfSuggestionCard extends StatelessWidget {
  const _HalfSuggestionCard({
    super.key,
    required this.suggestion,
    required this.onTap,
    required this.onAdd,
  });

  final StorySuggestion suggestion;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final player = _asPlayer(suggestion);
    return Stack(
      fit: StackFit.expand,
      children: [
        _Pressable(
          label: 'Suggested: ${player.fullName}. ${suggestion.text}',
          radius: 12.br,
          tone: _suggestionTone(context),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(12.sp, 12.sp, 8.sp, 11.sp),
            child: _Words(
              player: player,
              text: suggestion.text,
              size: 18,
              nameColor: colors.textPrimary.withValues(alpha: .8),
              quiet: colors.textSecondary,
              detail: suggestion.detail == null
                  ? null
                  : Text(
                      suggestion.detail!,
                      style: _quiet(colors.textSecondary),
                    ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.topRight,
          child: _OpenHeart(name: player.fullName, onTap: onAdd),
        ),
      ],
    );
  }
}

Color _suggestionTone(BuildContext context) => context.isLightTheme
    ? Color.alphaBlend(
        context.colors.textPrimary.withValues(alpha: .05),
        context.colors.background,
      )
    : const Color(0xFF161618);

class _OpenHeart extends StatelessWidget {
  const _OpenHeart({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Add $name to favorites',
    onTap: onTap,
    excludeSemantics: true,
    child: Material(
      type: MaterialType.transparency,
      child: InkResponse(
        radius: 26.sp,
        onTap: () {
          HapticFeedbackService.selection();
          onTap();
        },
        child: SizedBox.square(
          dimension: 52.sp,
          child: Icon(
            Icons.favorite_border_rounded,
            size: 28.ic,
            color: context.colors.textPrimary,
          ),
        ),
      ),
    ),
  );
}
