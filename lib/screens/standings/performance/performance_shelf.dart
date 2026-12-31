import 'dart:math' as math;

import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show GameCardChessboard;
import 'package:chessever2/screens/favorites/story/favorite_player_cards.dart'
    show storyMove;
import 'package:chessever2/screens/favorites/story/story_text.dart';
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/material.dart';

/// The Games tab: the final positions, the game most worth opening on the big
/// board, each with the reason to open it. A sliver, so an event of forty
/// games draws only the boards on screen.
class PerformanceShelf extends StatefulWidget {
  const PerformanceShelf({
    super.key,
    required this.story,
    required this.actions,
    this.initialShown,
    this.onShow,
  });

  final PerformanceStory story;
  final PerformanceActions actions;

  /// Initial game on the big board, by ID; null for the strongest one.
  final String? initialShown;

  /// Notifies the owner of the currently shown game ID (e.g. for sharing)
  /// without forcing the parent card to rebuild on every swipe.
  final ValueChanged<String>? onShow;

  @override
  State<PerformanceShelf> createState() => _PerformanceShelfState();
}

class _PerformanceShelfState extends State<PerformanceShelf> {
  late String? _shown = widget.initialShown;
  PerformanceStory? _cachedStory;
  int _cachedAt = -1;
  List<List<PerformanceGame>> _cachedRows = const [];

  @override
  void didUpdateWidget(PerformanceShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.story, widget.story)) {
      _cachedStory = null;
      _cachedAt = -1;
    }
  }

  List<List<PerformanceGame>> _rowsFor(List<PerformanceGame> shelf, int at) {
    if (identical(_cachedStory, widget.story) && _cachedAt == at) {
      return _cachedRows;
    }
    final rest = [
      for (final (index, game) in shelf.indexed)
        if (index != at) game,
    ];
    _cachedStory = widget.story;
    _cachedAt = at;
    _cachedRows = _rows(rest);
    return _cachedRows;
  }

  @override
  Widget build(BuildContext context) {
    final shelf = widget.story.shelf;
    if (shelf.isEmpty) return const SliverToBoxAdapter();
    final at = math.max(0, shelf.indexWhere((g) => g.game.gameId == _shown));
    final rows = _rowsFor(shelf, at);
    void show(int index) {
      HapticFeedbackService.selection();
      final nextId = shelf[index % shelf.length].game.gameId;
      if (_shown == nextId) return;
      setState(() => _shown = nextId);
      widget.onShow?.call(nextId);
    }

    return SliverList.builder(
      itemCount: rows.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: performanceColumn),
              child: _Lead(
                game: shelf[at],
                number: at + 1,
                of: shelf.length,
                actions: widget.actions,
                onNext: () => show(at + 1),
                onPrevious: () => show(at + shelf.length - 1),
              ),
            ),
          );
        }
        if (index == rows.length + 1) {
          return PerformanceLinks(actions: widget.actions);
        }
        return _Row(games: rows[index - 1], actions: widget.actions);
      },
    );
  }

  /// After the big board always two in a row: every one large enough to read
  /// as a position.
  static List<List<PerformanceGame>> _rows(List<PerformanceGame> games) => [
    for (var at = 0; at < games.length; at += 2)
      games.skip(at).take(2).toList(),
  ];
}

Side _side(PerformanceGame game) => game.isWhite ? Side.white : Side.black;

class _Board extends StatelessWidget {
  const _Board({required this.game, required this.size, required this.onTap});

  final PerformanceGame game;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Open the game with ${game.surname}',
    onTap: onTap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: IgnorePointer(
        child: GameCardChessboard(
          key: ValueKey(game.game.gameId),
          fen: game.game.fen,
          lastMove: storyMove(game.game.lastMove),
          boardSize: size,
          orientation: _side(game),
          gameStatus: game.game.effectiveGameStatus,
          showCoordinates: false,
          animateEnding: false,
          grounded: false,
        ),
      ),
    ),
  );
}

class _Lead extends StatelessWidget {
  const _Lead({
    required this.game,
    required this.number,
    required this.of,
    required this.actions,
    required this.onNext,
    required this.onPrevious,
  });

  final PerformanceGame game;
  final int number;
  final int of;
  final PerformanceActions actions;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final edge = performanceGutter;
    return LayoutBuilder(
      builder: (context, box) {
        // On a wide, low screen the board leaves room for its caption.
        final board = math
            .min(box.maxWidth, MediaQuery.sizeOf(context).height * .7)
            .floorToDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 4.sp),
            SizedBox(
              height: context.textExtent(44.sp),
              child: Row(
                children: [
                  SizedBox(width: edge),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Semantics(
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => actions.openOpponent(game.opponent),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PerformanceFlag(
                                game.opponent.countryCode,
                                height: 14.sp,
                              ),
                              SizedBox(width: 8.sp),
                              Flexible(
                                child: PerformanceName(
                                  title: game.opponent.title,
                                  name: _fullName(game),
                                  rating: game.opponentRating,
                                  style: AppTypography.textMdBold.copyWith(
                                    fontSize: 16.f,
                                    color: colors.textPrimary,
                                  ),
                                  minScale: .72,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (of > 1)
                    Semantics(
                      button: true,
                      label: 'Game $number of $of, show the next',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: onNext,
                        child: Container(
                          height: double.infinity,
                          padding: EdgeInsets.only(left: 12.sp, right: 12.sp),
                          child: Row(
                            children: [
                              Text(
                                '$number of $of',
                                style: AppTypography.textSmMedium.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 20.ic,
                                color: colors.accentText,
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SizedBox(width: edge),
                ],
              ),
            ),
            Center(
              // Sliding over the board goes through the games; anywhere else
              // it goes to the next player, as on the whole card.
              child: GestureDetector(
                onHorizontalDragEnd: of < 2
                    ? null
                    : (drag) {
                        final speed = drag.primaryVelocity ?? 0;
                        if (speed < -80) onNext();
                        if (speed > 80) onPrevious();
                      },
                child: _Board(
                  game: game,
                  size: board,
                  onTap: () => actions.openGame(game),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => actions.openGame(game),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(edge, 12.sp, 0, 0),
                      // Flipping through the games must not move what is
                      // under them.
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: context.textExtent(100.sp),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SnugText(
                              PerformanceStory.says(game),
                              maxLines: 2,
                              minScale: .66,
                              balance: true,
                              style: AppTypography.textXlBold.copyWith(
                                fontSize: 25.f,
                                height: 1.14,
                                letterSpacing: -.3,
                                color: colors.textPrimary,
                              ),
                            ),
                            SizedBox(height: 6.sp),
                            Text(
                              PerformanceStory.facts(game, lead: true),
                              style: AppTypography.textSmMedium.copyWith(
                                height: 1.36,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(14.sp, 14.sp, edge, 0),
                  child: Column(
                    children: [
                      _Round(
                        label: 'Open the game',
                        onTap: () => actions.openGame(game),
                        fill: colors.brand,
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 30.ic,
                          color: colors.inkOnAccent,
                        ),
                      ),
                      SizedBox(height: 4.sp),
                      if (!game.isPlaying)
                        _Round(
                          label: 'Share a picture of this game',
                          onTap: () => actions.shareGame(game),
                          child: Icon(
                            Icons.ios_share_rounded,
                            size: 21.ic,
                            color: colors.accentText,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

String _fullName(PerformanceGame game) {
  final name = game.opponent.name;
  final comma = name.indexOf(',');
  if (comma <= 0) return name;
  return '${name.substring(comma + 1).trim()} ${name.substring(0, comma)}'
      .trim();
}

class _Round extends StatelessWidget {
  const _Round({
    required this.label,
    required this.onTap,
    required this.child,
    this.fill,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;
  final Color? fill;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      color: fill ?? Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(
          dimension: 48.sp,
          child: Center(child: child),
        ),
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.games, required this.actions});

  final List<PerformanceGame> games;
  final PerformanceActions actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final gap = 10.sp;
      final room =
          math.min(box.maxWidth, performanceColumn) - performanceGutter * 2;
      final width = ((room - gap) / 2).floorToDouble();
      return Padding(
        padding: EdgeInsets.only(top: 16.sp),
        child: Center(
          child: SizedBox(
            width: room,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, game) in games.indexed) ...[
                  if (index > 0) SizedBox(width: gap),
                  SizedBox(
                    width: width,
                    child: _Small(game: game, width: width, actions: actions),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _Small extends StatelessWidget {
  const _Small({
    required this.game,
    required this.width,
    required this.actions,
  });

  final PerformanceGame game;
  final double width;
  final PerformanceActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final quiet = AppTypography.textXsMedium.copyWith(
      fontSize: 13.f,
      height: 1.3,
      color: colors.textSecondary,
    );
    void open() => actions.openGame(game);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => actions.openOpponent(game.opponent),
            child: Padding(
              padding: EdgeInsets.fromLTRB(0, 10.sp, 0, 5.sp),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      PerformanceFlag(game.opponent.countryCode, height: 10.sp),
                      SizedBox(width: 4.sp),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              if (game.opponent.title.isNotEmpty)
                                TextSpan(
                                  text: '${game.opponent.title} ',
                                  style: TextStyle(color: colors.titleAccent),
                                ),
                              if (game.opponentRating > 0)
                                TextSpan(text: '${game.opponentRating}'),
                            ],
                          ),
                          maxLines: 1,
                          style: quiet.copyWith(fontSize: 12.f, height: 1.25),
                        ),
                      ),
                    ],
                  ),
                  SnugText(
                    game.surname,
                    minScale: .75,
                    style: AppTypography.textSmBold.copyWith(
                      fontSize: 16.f,
                      height: 1.13,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _Board(game: game, size: width, onTap: open),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: SizedBox(
            width: width,
            child: Padding(
              padding: EdgeInsets.only(top: 5.sp),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SnugText(
                    PerformanceStory.says(game),
                    maxLines: 3,
                    balance: true,
                    style: AppTypography.textMdBold.copyWith(
                      fontSize: 15.f,
                      height: 1.22,
                      color: colors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 4.sp),
                  Text(PerformanceStory.facts(game), style: quiet),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
