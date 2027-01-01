import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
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
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';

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

    final watched = presentation.layout.orderedGames.isEmpty
        ? ref.watch(whatToWatchFilterProvider)
        : null;
    if (watched != null) {
      // Some rounds are still on their way, unless they could not be read.
      final complete = ref.watch(
        whatToWatchProvider(watched.tourId).select((watch) => watch.complete),
      );
      if (!complete &&
          ref.read(gamesTourProvider(watched.tourId).notifier).catalogError ==
              null) {
        return const TourLoadingWidget();
      }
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
      // this very list. So does a filter over the boards (what to watch): the
      // tab moves the list it has ([GamesTourScreen]).
      key: ValueKey(
        'games_list_${gamesListViewMode.name}_search_$isSearchMode',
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
    const none = WhatToWatchState();
    final marks =
        marksOf == null || ref.watch(eventHidesResultsProvider(marksOf))
        ? (
            onFire: none.onFire,
            unbeaten: none.unbeaten,
            pool: none.pool,
            online: none.online,
          )
        : ref.watch(
            whatToWatchProvider(marksOf).select(
              (watch) => (
                onFire: watch.onFire,
                unbeaten: watch.unbeaten,
                pool: watch.pool,
                online: watch.online,
              ),
            ),
          );
    return EventPlayerMarks(
      onFire: marks.onFire,
      unbeaten: marks.unbeaten,
      pool: marks.pool,
      online: marks.online,
      child: list,
    );
  }
}
