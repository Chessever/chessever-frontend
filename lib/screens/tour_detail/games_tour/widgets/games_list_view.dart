import 'package:chessever2/screens/tour_detail/combined/combined_group_expansion.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show BoardNavigationListPolicy;
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_scroll_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_flattened_layout.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/match_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/grid_game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/round_header_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/match_header_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/match_time_control_segments_view.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/match_time_controls.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/search_list_resume.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_list_end.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/scroll_cache.dart';
import 'package:chessever2/widgets/positioned_list_scrollbar.dart';
import 'package:dartchess/dartchess.dart';
import 'package:chessever2/widgets/games_section_header.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/widgets/paywall/past_event_access.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

// RoundStatus is already imported via games_app_bar_view_model.dart

class GamesListView extends ConsumerWidget {
  const GamesListView({
    super.key,
    required this.gamesByRound,
    required this.gamesData,
    required this.gamesListViewMode,
    required this.itemScrollController,
    required this.itemPositionsListener,
    this.isSearchMode = false,
    this.onReturnFromChessboard,
    required this.layout,
    this.roundHeaderBuilder,
    this.onPinToggle,
    this.navigationListPolicy,
    this.startAt,
  });

  final Map<String, List<GamesTourModel>> gamesByRound;
  final GamesScreenModel gamesData;
  final GamesListViewMode gamesListViewMode;
  final ItemScrollController itemScrollController;
  final ItemPositionsListener itemPositionsListener;
  final bool isSearchMode;
  final void Function(int)? onReturnFromChessboard;
  final GamesTourFlattenedLayout layout;

  /// Replaces the round header. The Combined list names the category each
  /// round belongs to; the single-category list keeps [RoundHeader].
  final Widget Function(
    BuildContext context,
    GamesTourRoundHeaderEntry entry,
    bool isExpanded,
    VoidCallback? onToggle,
  )?
  roundHeaderBuilder;

  /// Replaces the pin action. Defaults to the selected tour's pin store; a
  /// list spanning several tours pins each board into its own tour.
  final Future<void> Function(GamesTourModel game)? onPinToggle;

  /// Which games the board screen pages through. Defaults to the policy the
  /// selected tour's list implies.
  final BoardNavigationListPolicy? navigationListPolicy;

  /// Where a list built afresh starts: the reader's place before a search,
  /// once the search has gone (`SearchListResume`). Null starts at the top.
  /// A list already on screen keeps its own place.
  final ListResumePoint? startAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Expansion states for rounds and matches
    // In search mode, override expansion to show everything
    final scopeId = ref.watch(gamesTourScrollScopeProvider);
    final shouldStream = ref.watch(tournamentDataActiveProvider);
    final streamEnabled = shouldStream;
    final allowStockfishFallback = streamEnabled;
    final orderedGamesList = layout.orderedGames;

    // Realtime fan-in: instead of one Supabase channel PER card (which blows
    // the per-client channel rate limit — `ChannelRateLimitReached` — and
    // silently kills live updates, leaving only the slow poll), every mounted
    // live Supabase game in a round shares a batched `.inFilter` channel. Each
    // card still rebuilds individually (it selects only its own gameId from
    // the shared update map), so updates stay per-card and instant. Chunked so
    // one channel's `in` filter never grows unbounded on huge rounds.
    final liveBatchKeyByGameId = ref.watch(
      _liveBatchKeysProvider(_LiveGamesByRound(gamesByRound)),
    );

    // No Spoilers is stored per event under the tour the menu writes —
    // `aboutTourModel.id` (tournament_menu_button.dart). Keying off a game's
    // own `tourId` instead would miss every multi-stage knockout, because
    // those rounds are filled from sibling tours, so the setting would hide
    // nothing on exactly the events that have match headers. Read once here
    // rather than per row: it is one value for the whole list, and this keeps
    // the provider's first touch (which does sqlite I/O) out of the lazy
    // sliver layout pass.
    final eventTourId = ref.watch(
      tourDetailScreenProvider.select(
        (state) => state.valueOrNull?.aboutTourModel.id,
      ),
    );
    // Hide while the stored value is still loading too, so a score can never
    // flash before the setting resolves.
    final hideMatchScores = eventTourId == null || eventTourId.isEmpty
        ? false
        : ref.watch(
            eventNoSpoilersProvider(
              eventTourId,
            ).select((state) => state.isLoading || state.enabled),
          );

    final itemCount = layout.itemCount;

    if (itemCount == 0) {
      return const SizedBox.shrink();
    }
    final start = startAt?.clampedTo(itemCount);

    // Tablet-optimized horizontal padding
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 16.sp,
      tablet: 24.sp,
    );

    // The rows read these where they are built, through the list's own
    // [context]: depended on here, a new theme, window or text size builds
    // the list, and with it a fresh set of rows.
    Theme.of(context);
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    final cacheExtent = listCacheExtentPixels(context);

    // Every row uses the list's [context], never the sliver's: a row outlives
    // the element it was first asked for from, and its taps open pages.
    Widget buildRow(int index, double? itemWidth) {
      // Clear of the floating buttons, giving way with them as the
      // search opens, as every Games list ends.
      if (index == itemCount) return const EventGamesListEnd();
      final lookup = layout.entryAt(index);

      if (lookup == null) {
        return const SizedBox.shrink();
      }

      if (lookup is GamesTourMatchFormatHeaderEntry) {
        return Padding(
          padding: EdgeInsets.only(bottom: 16.sp),
          child: MatchHeader(
            match: lookup.matchHeader,
            hideScores: hideMatchScores,
            isExpanded: true,
            onToggle: null,
          ),
        );
      }

      if (lookup is GamesTourRoundHeaderEntry) {
        final isRoundExpanded = isSearchMode
            ? true
            : ref.watch(roundExpansionStateProvider(lookup.round.id));
        final VoidCallback? onToggleRound = isSearchMode
            ? null // Disable toggle in search mode
            : () {
                ref
                    .read(roundExpansionProvider.notifier)
                    .toggleRound(lookup.round.id);
              };
        return Padding(
          // Combined (the only roundHeaderBuilder) puts its group
          // labels right under an open round, so keep those tight.
          padding: EdgeInsets.only(
            bottom: roundHeaderBuilder != null && isRoundExpanded
                ? 2.sp
                : GamesSectionHeader.gap,
          ),
          child:
              roundHeaderBuilder?.call(
                context,
                lookup,
                isRoundExpanded,
                onToggleRound,
              ) ??
              RoundHeader(
                round: lookup.round,
                roundGames: lookup.roundGames,
                isExpanded: isRoundExpanded,
                onToggle: onToggleRound,
              ),
        );
      }

      if (lookup is GamesTourSourceHeaderEntry) {
        // One category's boards inside a Combined round.
        return Padding(
          padding: EdgeInsets.only(bottom: 8.sp),
          child: Semantics(
            header: true,
            expanded: lookup.isExpanded,
            child: InkWell(
              onTap: isSearchMode
                  ? null
                  : () => ref
                        .read(combinedGroupExpansionProvider.notifier)
                        .toggle(lookup.roundId!),
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: context.colors.divider,
                      width: 0.5,
                    ),
                  ),
                ),
                child: Padding(
                  // Same columns as the heading above it
                  // (GamesSectionHeader): the label starts where the
                  // round title starts (2sp + accent bar + gap) and
                  // the chevron sits in the heading's chevron column.
                  padding: EdgeInsets.fromLTRB(2.sp, 10.sp, 2.sp, 8.sp),
                  child: Row(
                    children: [
                      SizedBox(width: 4.w + 12.w),
                      Expanded(
                        child: Text(
                          lookup.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w500,
                            color: context.colors.textPrimaryMuted,
                          ),
                        ),
                      ),
                      if (!isSearchMode) ...[
                        SizedBox(width: 8.w),
                        Icon(
                          lookup.isExpanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 20.sp,
                          color: context.textInk(0.5),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }

      if (lookup is GamesTourMatchHeaderEntry) {
        final matchKey = lookup.matchHeader.matchKey;
        final isExpanded = isSearchMode
            ? true
            : ref.watch(matchExpansionStateProvider(matchKey));

        return Padding(
          padding: EdgeInsets.only(bottom: 12.sp),
          child: MatchHeader(
            match: lookup.matchHeader,
            hideScores: hideMatchScores,
            isExpanded: isExpanded,
            onToggle: isSearchMode
                ? null // Disable toggle in search mode
                : () {
                    ref
                        .read(matchExpansionProvider.notifier)
                        .toggleMatch(matchKey);
                  },
          ),
        );
      }

      if (lookup is GamesTourGameRowEntry) {
        Widget rowContent = Padding(
          padding: EdgeInsets.only(
            bottom: lookup.isLastInSection ? 20.sp : 12.sp,
          ),
          child: gamesListViewMode == GamesListViewMode.chessBoardGrid
              ? _buildGridRow(
                  context,
                  ref,
                  lookup,
                  orderedGamesList,
                  liveBatchKeyByGameId,
                  allowStockfishFallback,
                  streamEnabled,
                )
              : _buildCardRow(
                  context,
                  ref,
                  lookup,
                  orderedGamesList,
                  liveBatchKeyByGameId,
                  allowStockfishFallback,
                  streamEnabled,
                ),
        );
        // A match that changes clocks (SCC: 5+1, 3+1, 1+1) opens
        // each run of its boards with a quiet divider. Card rows
        // only: a grid row can straddle two runs.
        final matchPlayMatch = lookup.matchPlayMatch;
        final matchPlayGameIds = lookup.matchPlayGameIds;
        if (matchPlayMatch != null &&
            matchPlayGameIds != null &&
            gamesListViewMode != GamesListViewMode.chessBoardGrid) {
          rowContent = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MatchSegmentDividerSlot(
                match: matchPlayMatch,
                gameId: lookup.game1.gameId,
                gameIds: matchPlayGameIds,
                hideScore: hideMatchScores,
              ),
              rowContent,
            ],
          );
        }
        // TABLET: Wrap with SizedBox to provide bounded width
        if (itemWidth != null) {
          if (gamesListViewMode != GamesListViewMode.chessBoardGrid &&
              ResponsiveHelper.isTablet) {
            // Compact List View for Tablet
            rowContent = SizedBox(
              width: itemWidth,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600.0),
                  child: rowContent,
                ),
              ),
            );
          } else {
            rowContent = SizedBox(width: itemWidth, child: rowContent);
          }
        }
        return rowContent;
      }

      return const SizedBox.shrink();
    }

    // The rows of this build. The list lays out again on every step of the
    // bars folding (and of a search opening), which asks for every live row
    // again: the same widget back means the row is not built again. Whatever
    // changes a row builds this list, and so starts a new set.
    final rows = <int, Widget>{};
    Widget? list;
    double? listWidth;

    Widget listContent = PositionedListScrollbar(
      itemPositionsListener: itemPositionsListener,
      itemScrollController: itemScrollController,
      // Matches ScrollablePositionedList's trailing EventGamesListEnd spacer.
      itemCount: itemCount + 1,
      thumbWidth: 4.sp,
      padding: EdgeInsets.only(
        top: 0,
        bottom: MediaQuery.viewPaddingOf(context).bottom + 8.sp,
      ),
      // Its width counts on a tablet alone, but it stands on a phone too: an
      // iPhone Duo folding must find the same list there, at its place.
      child: LayoutBuilder(
        builder: (_, outerConstraints) {
          // TABLET FIX: Capture the available width from LayoutBuilder
          // and pass it to items to ensure they have bounded width.
          // ScrollablePositionedList can give unbounded width to items,
          // which breaks nested Expanded widgets.
          final itemWidth = ResponsiveHelper.isTablet
              ? outerConstraints.maxWidth
              : null;
          // Only the height changed: the very same list, nothing to build.
          final current = list;
          if (current != null && itemWidth == listWidth) return current;
          listWidth = itemWidth;
          rows.clear();

          return list = ScrollablePositionedList.builder(
            itemScrollController: itemScrollController,
            itemPositionsListener: itemPositionsListener,
            // The rows, then where the list ends ([EventGamesListEnd]).
            itemCount: itemCount + 1,
            initialScrollIndex: start?.index ?? 0,
            initialAlignment: start?.alignment ?? 0,
            minCacheExtent: cacheExtent,
            itemBuilder: (_, index) =>
                rows[index] ??= buildRow(index, itemWidth),
            // The bottom is the last row's: [EventGamesListEnd].
            padding: EdgeInsets.only(
              left: horizontalPadding,
              right: horizontalPadding,
              top: 8.sp,
            ),
          );
        },
      ),
    );

    // Note: Tablet max-width constraint is applied by parent TournamentDetailScreen
    // Applying it here would create nested Center > ConstrainedBox which can cause
    // layout issues on tablet landscape with PageView animations.
    return GamesTourScrollActivityDetector(
      scopeId: scopeId,
      child: listContent,
    );
  }

  Widget _buildGridRow(
    BuildContext context,
    WidgetRef ref,
    GamesTourGameRowEntry item,
    List<GamesTourModel> orderedGamesList,
    Map<String, LiveGamesBatchKey> liveBatchKeyByGameId,
    bool allowStockfishFallback,
    bool streamEnabled,
  ) {
    final game1Widget = _buildGridGame(
      context,
      ref,
      item.game1,
      item.globalIndex1,
      orderedGamesList,
      item.fixedBottomSide1,
      liveBatchKeyByGameId,
      allowStockfishFallback,
      streamEnabled,
    );

    final game2Widget = item.game2 != null
        ? _buildGridGame(
            context,
            ref,
            item.game2!,
            item.globalIndex2!,
            orderedGamesList,
            item.fixedBottomSide2,
            liveBatchKeyByGameId,
            allowStockfishFallback,
            streamEnabled,
          )
        : null;

    // On tablet, use Expanded to give children bounded width constraints.
    // Without this, Row with spaceBetween gives children unbounded width,
    // which breaks nested Expanded widgets in PlayerFirstRowDetailWidget.
    if (ResponsiveHelper.isTablet) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: game1Widget),
          SizedBox(width: 16.sp),
          Expanded(child: game2Widget ?? const SizedBox()),
        ],
      );
    }

    // On phone, keep original spaceBetween layout
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [game1Widget, if (game2Widget != null) game2Widget],
    );
  }

  Widget _buildGridGame(
    BuildContext context,
    WidgetRef ref,
    GamesTourModel game,
    int globalIndex,
    List<GamesTourModel> orderedGamesList,
    Side? fixedBottomSide,
    Map<String, LiveGamesBatchKey> liveBatchKeyByGameId,
    bool allowStockfishFallback,
    bool streamEnabled,
  ) {
    final card = GridGameCardWrapperWidget(
      key: ValueKey('game_${game.gameId}'),
      game: game,
      liveBatchKey: liveBatchKeyByGameId[game.gameId],
      orderedGames: orderedGamesList,
      gameIndex: globalIndex,
      onChangedWithLiveGames: (updatedGames) async {
        final allowed = await ensureEventGameAccess(
          context,
          tourId: game.tourId,
        );
        if (!allowed || !context.mounted) return;
        ref
            .read(gameCardWrapperProvider)
            .navigateToChessBoard(
              context: context,
              orderedGames: updatedGames,
              gameIndex: globalIndex,
              onReturnFromChessboard: (returnedIndex) {
                _scrollToGameIndex(returnedIndex);
                onReturnFromChessboard?.call(returnedIndex);
              },
              listPolicy:
                  navigationListPolicy ??
                  boardNavigationListPolicyForGamesData(gamesData),
            );
      },
      pinnedIds: gamesData.pinnedGamedIs,
      fixedBottomSide: fixedBottomSide,
      allowStockfishFallback: allowStockfishFallback,
      streamEnabled: streamEnabled,
      onPinToggle: (_) async => onPinToggle != null
          ? await onPinToggle!(game)
          : await ref
                .read(gamesTourScreenProvider.notifier)
                .togglePinGame(game.gameId, sourceTourId: game.tourId),
    );
    // The list paints each row apart, but two boards share one here: a move
    // or a clock on one is not drawn again with the other.
    return RepaintBoundary(
      key: ValueKey('game_layer_${game.gameId}'),
      child: card,
    );
  }

  Widget _buildCardRow(
    BuildContext context,
    WidgetRef ref,
    GamesTourGameRowEntry item,
    List<GamesTourModel> orderedGamesList,
    Map<String, LiveGamesBatchKey> liveBatchKeyByGameId,
    bool allowStockfishFallback,
    bool streamEnabled,
  ) {
    // Create modified gamesData with correct orderedGames for multi-stage knockouts
    final modifiedGamesData = GamesScreenModel(
      gamesTourModels: orderedGamesList,
      pinnedGamedIs: gamesData.pinnedGamedIs,
    );

    return GameCardWrapperWidget(
      // As in the grid: another game in this row is another card, so its board
      // does not play the way there from the last one.
      key: ValueKey('game_${item.game1.gameId}'),
      game: item.game1,
      liveBatchKey: liveBatchKeyByGameId[item.game1.gameId],
      gamesData: modifiedGamesData,
      gameIndex: item.globalIndex1,
      isChessBoardVisible: gamesListViewMode == GamesListViewMode.chessBoard,
      onPinToggle: onPinToggle,
      navigationListPolicy:
          navigationListPolicy ??
          boardNavigationListPolicyForGamesData(gamesData),
      fixedBottomSide: item.fixedBottomSide1,
      // Match-play knockouts keep the match's first player on the left in
      // every game and mark colours instead; every other row is unchanged.
      comparison: item.anchorIsWhite1 == null
          ? MatchComparison.sameOrder
          : matchComparisonForSelectedTeamSide(
              selectedTeamIsWhite: item.anchorIsWhite1!,
            ),
      showPieceColorMarks: item.anchorIsWhite1 != null,
      allowStockfishFallback: allowStockfishFallback,
      streamEnabled: streamEnabled,
      onBeforeOpen: () =>
          ensureEventGameAccess(context, tourId: item.game1.tourId),
      onReturnFromChessboard: (returnedIndex) {
        _scrollToGameIndex(returnedIndex);
        onReturnFromChessboard?.call(returnedIndex);
      },
    );
  }

  void _scrollToGameIndex(int gameIndex) {
    final listIndex = layout.itemIndexForOrderedGameIndex(gameIndex);
    if (listIndex != null) {
      itemScrollController.scrollTo(
        index: listIndex,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    }
  }
}

/// The time-control divider above one board of a match-play match, when a
/// segment starts at that board; nothing otherwise (every match that keeps
/// one clock).
class MatchSegmentDividerSlot extends ConsumerWidget {
  const MatchSegmentDividerSlot({
    super.key,
    required this.match,
    required this.gameId,
    required this.gameIds,
    this.hideScore = false,
  });

  final MatchHeaderModel match;
  final String gameId;

  /// The match's listed boards, in render order.
  final List<String> gameIds;
  final bool hideScore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final segment = matchTimeControlDividerBefore(
      gameId,
      gameIds,
      watchMatchTimeControlSegments(ref, match),
    );
    if (segment == null) return const SizedBox.shrink();
    return MatchSegmentDivider(segment: segment, hideScore: hideScore);
  }
}

/// The games of a list that can still go live, by round. Equal while the same
/// games are live in the same order, whatever their moves and clocks: every
/// update of the games is a new map holding, mostly, the same ones.
@immutable
class _LiveGamesByRound {
  _LiveGamesByRound(Map<String, List<GamesTourModel>> gamesByRound)
    : this._({
        for (final MapEntry(key: roundId, value: games) in gamesByRound.entries)
          roundId: games.where(shouldSubscribeToLiveGame).toList(),
      });

  _LiveGamesByRound._(this.rounds)
    : _ids = [
        for (final MapEntry(key: roundId, value: games) in rounds.entries)
          if (games.isNotEmpty) ...[
            // No game has an empty id: it parts one round from the next.
            '',
            roundId,
            for (final game in games) game.gameId,
          ],
      ];

  final Map<String, List<GamesTourModel>> rounds;
  final List<String> _ids;

  @override
  bool operator ==(Object other) =>
      other is _LiveGamesByRound && listEquals(other._ids, _ids);

  @override
  late final int hashCode = Object.hashAll(_ids);
}

/// Builds the gameId → shared [LiveGamesBatchKey] map for the whole list.
///
/// Every live Supabase game in a round is assigned a chunked batch key so the
/// round's visible live games share a handful of realtime channels instead of
/// one channel per card. Finished/static cards remain display-only.
///
/// Built once for each set of live games, not on every build of the list nor
/// on every move in it.
final _liveBatchKeysProvider = Provider.autoDispose
    .family<Map<String, LiveGamesBatchKey>, _LiveGamesByRound>((ref, live) {
      final result = <String, LiveGamesBatchKey>{};
      for (final MapEntry(key: roundId, value: games) in live.rounds.entries) {
        result.addAll(
          liveBatchKeysForGames(
            games: games,
            scopePrefix: 'tour_round:$roundId',
          ),
        );
      }
      return result;
    });
