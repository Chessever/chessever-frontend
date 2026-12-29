import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_scroll_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_list_view.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/search_list_resume.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/group_event/widget/tour_loading_widget.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_player_marks.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_provider.dart';
import 'package:chessever2/widgets/search_no_matches.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_list_presentation_provider.dart';

class GamesTourContentBody extends ConsumerWidget {
  final GamesScreenModel gamesScreenModel;
  final GamesListViewMode gamesListViewMode;

  /// Where the list starts when it is built afresh (a search's hits giving
  /// way to every game): the reader's place before the search.
  final ListResumePoint? startAt;

  const GamesTourContentBody({
    super.key,
    required this.gamesScreenModel,
    required this.gamesListViewMode,
    this.startAt,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupedData = ref.watch(gamesTourGroupedProvider);
    if (groupedData.isLoading) {
      return const TourLoadingWidget();
    }

    final presentation = ref.watch(gamesTourListPresentationProvider);
    final gamesByRound = presentation.gamesByRound;

    final isSearchMode = gamesScreenModel.isSearchMode;
    final scopeId = ref.watch(gamesTourScrollScopeProvider);

    final orderedGamesData = gamesScreenModel.copyWith(
      gamesTourModels: presentation.layout.orderedGames,
    );

    final itemScrollController = ref.watch(gamesTourScrollProvider(scopeId));
    final itemPositionsListener = ref
        .read(gamesTourScrollProvider(scopeId).notifier)
        .itemPositionsListener;

    final watched = ref.watch(whatToWatchFilterProvider);
    if (watched != null && presentation.layout.orderedGames.isEmpty) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: SearchNoMatches(
          title: watchFilterEmpty(watched.filter),
          clearLabel: 'Show all games',
          onClear: () =>
              ref.read(whatToWatchProvider(watched.tourId).notifier).clear(),
        ),
      );
    }

    final list = GamesListView(
      // A search's hits and every game are two lists: the hits start at
      // their top, and every game comes back where the reader left it
      // ([startAt]). Opening or closing a search with nothing searched keeps
      // this very list. So does a filter over a round (what to watch).
      key: ValueKey(
        'games_list_${gamesListViewMode.name}_search_$isSearchMode'
        '_watch_${watched?.filter.name}_${watched?.roundId}',
      ),
      startAt: startAt,
      gamesByRound: gamesByRound,
      gamesData: orderedGamesData,
      gamesListViewMode: gamesListViewMode,
      itemScrollController: itemScrollController,
      itemPositionsListener: itemPositionsListener,
      isSearchMode: isSearchMode,
      layout: presentation.layout,
      onReturnFromChessboard: (returnedIndex) {
        // The scrolling is already handled in GamesListView
        // This callback can be used for additional logic if needed
      },
    );
    final marksOf = ref.watch(whatToWatchTourIdProvider);
    final marks = marksOf == null
        ? const WhatToWatchState()
        : ref.watch(whatToWatchProvider(marksOf));
    return EventPlayerMarks(
      onFire: marks.onFire,
      unbeaten: marks.unbeaten,
      pool: marks.pool,
      child: list,
    );
  }
}
