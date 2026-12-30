import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/group_event_match_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/round_header_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/search_list_resume.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_list_end.dart';
import 'package:chessever2/utils/scroll_cache.dart';
import 'package:chessever2/widgets/positioned_list_scrollbar.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/group_event/widget/tour_loading_widget.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_scroll_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_expansion_provider.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

class GroupEventGamesTourContentBody extends ConsumerStatefulWidget {
  final GamesScreenModel gamesScreenModel;
  final GamesListViewMode gamesListViewMode;
  final void Function(int)? onReturnFromChessboard;

  /// Where the list starts when it is built afresh (a search's hits giving
  /// way to every matchup): the reader's place before the search.
  final ListResumePoint? startAt;

  const GroupEventGamesTourContentBody({
    super.key,
    required this.gamesScreenModel,
    required this.gamesListViewMode,
    this.onReturnFromChessboard,
    this.startAt,
  });

  @override
  ConsumerState<GroupEventGamesTourContentBody> createState() =>
      _GroupEventGamesTourContentBodyState();
}

class _GroupEventGamesTourContentBodyState
    extends ConsumerState<GroupEventGamesTourContentBody> {
  @override
  Widget build(BuildContext context) {
    final layout = ref.watch(groupEventFlattenedLayoutProvider);
    if (layout.isLoading) {
      return const TourLoadingWidget();
    }
    final entries = layout.entries;
    if (entries.isEmpty) {
      return const SizedBox.shrink();
    }

    final orderedGamesData = widget.gamesScreenModel.copyWith(
      gamesTourModels: layout.orderedGames,
    );
    final isSearchMode = widget.gamesScreenModel.isSearchMode;

    // Get scroll controller and listener from provider
    final scopeId = ref.watch(gamesTourScrollScopeProvider);
    final shouldStream = ref.watch(tournamentDataActiveProvider);
    final streamEnabled = shouldStream;
    final allowStockfishFallback = streamEnabled;
    final scrollController = ref.watch(gamesTourScrollProvider(scopeId));
    final itemPositionsListener = ref
        .watch(gamesTourScrollProvider(scopeId).notifier)
        .itemPositionsListener;

    final listItemCount = entries.length;
    final start = listItemCount == 0
        ? null
        : widget.startAt?.clampedTo(listItemCount);
    return GamesTourScrollActivityDetector(
      scopeId: scopeId,
      child: PositionedListScrollbar(
        itemPositionsListener: itemPositionsListener,
        itemScrollController: scrollController,
        // Matches ScrollablePositionedList's trailing EventGamesListEnd spacer.
        itemCount: listItemCount + 1,
        thumbWidth: 4.sp,
        padding: EdgeInsets.only(
          top: 0,
          bottom: MediaQuery.viewPaddingOf(context).bottom + 8.sp,
        ),
        child: ScrollablePositionedList.builder(
          // The hits and every matchup are two lists: the hits start at
          // their top, every matchup comes back where the reader left it.
          key: ValueKey('team_matchups_search_$isSearchMode'),
          itemScrollController: scrollController,
          itemPositionsListener: itemPositionsListener,
          initialScrollIndex: start?.index ?? 0,
          initialAlignment: start?.alignment ?? 0,
          minCacheExtent: listCacheExtentPixels(context),
          // The bottom is the last row's: [EventGamesListEnd].
          padding: EdgeInsets.only(left: 16.sp, right: 16.sp, top: 8.sp),
          // The matchups, then where the list ends.
          itemCount: listItemCount + 1,
          itemBuilder: (context, index) {
            // Clear of the floating buttons, giving way with them as the
            // search opens, as every Games list ends.
            if (index == listItemCount) return const EventGamesListEnd();
            final entry = entries[index];
            final nextEntry = index + 1 < listItemCount
                ? entries[index + 1]
                : null;
            final nextIsRoundHeader = nextEntry is GroupEventRoundHeaderEntry;

            switch (entry) {
              case GroupEventRoundHeaderEntry():
                return Padding(
                  padding: EdgeInsets.only(bottom: 16.sp),
                  child: RoundHeader(
                    round: entry.round,
                    roundGames: entry.roundGames,
                    isExpanded: entry.isExpanded,
                    onToggle: isSearchMode
                        ? null
                        : () {
                            ref
                                .read(roundExpansionProvider.notifier)
                                .toggleRound(entry.roundId);
                          },
                  ),
                );
              case GroupEventMatchHeaderEntry():
                final double bottomGap;
                if (entry.isExpanded && entry.games.isNotEmpty) {
                  bottomGap = 10.h;
                } else {
                  bottomGap = nextIsRoundHeader ? 20.sp : 12.sp;
                }
                return Padding(
                  padding: EdgeInsets.only(bottom: bottomGap),
                  child: GroupEventMatchHeader(
                    roundTitle: entry.roundTitle,
                    games: entry.games,
                    isExpanded: entry.isExpanded,
                  ),
                );
              case GroupEventMatchBoardRowEntry():
                final bottomGap = entry.isLastInMatch
                    ? (nextIsRoundHeader ? 20.sp : 12.sp)
                    : 0.0;
                return Padding(
                  padding: EdgeInsets.only(bottom: bottomGap),
                  child: GroupEventMatchBoardRow(
                    match1: entry.match1,
                    match2: entry.match2,
                    gamesData: orderedGamesData,
                    gamesListViewMode: widget.gamesListViewMode,
                    liveBatchKeyByGameId: layout.liveBatchKeyByGameId,
                    isNamedMatch: entry.isNamedMatch,
                    isLastInMatch: entry.isLastInMatch,
                    allowStockfishFallback: allowStockfishFallback,
                    streamEnabled: streamEnabled,
                    onReturnFromChessboard: widget.onReturnFromChessboard,
                  ),
                );
            }
          },
        ),
      ),
    );
  }
}
