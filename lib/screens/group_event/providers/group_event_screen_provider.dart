import 'dart:async';

import 'package:chessever2/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/group_event/providers/home_live_first_provider.dart';
import 'package:chessever2/screens/group_event/providers/interfaces/igroup_event_screen_controller.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/event_filter_matching.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:flutter/cupertino.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/utils/own_route.dart';
import 'package:chessever2/widgets/paywall/past_event_access.dart';

export 'package:chessever2/screens/group_event/widget/filter_popup/event_filter_matching.dart'
    show filterBroadcastsByPopupState;

final selectedPlayerNameProvider = StateProvider<String?>((ref) => null);
final isSearchingProvider = StateProvider<bool>((ref) => false);
final searchQueryProvider = StateProvider<String>((ref) => '');
final liveBroadcastIdsProvider = StateProvider<List<String>>((ref) => []);

/// Debounced search query - only updates after user stops typing for 400ms
/// This prevents heavy search operations on every keystroke
final debouncedSearchQueryProvider = StateProvider<String>((ref) => '');

class _SearchDebounceController {
  _SearchDebounceController(this._ref);

  final Ref _ref;
  Timer? _timer;
  bool _disposed = false;

  void schedule(String query) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 400), () {
      if (_disposed) return;
      _ref.read(debouncedSearchQueryProvider.notifier).state = query;
    });
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _disposed = true;
    cancel();
  }
}

_SearchDebounceController? _activeDebounceController;

final _searchDebounceControllerProvider = Provider<_SearchDebounceController>((
  ref,
) {
  final controller = _SearchDebounceController(ref);
  _activeDebounceController = controller;
  ref.onDispose(() {
    controller.dispose();
    if (identical(_activeDebounceController, controller)) {
      _activeDebounceController = null;
    }
  });
  return controller;
});

/// Call this to update the debounced search query with debouncing
void updateDebouncedSearchQuery(WidgetRef ref, String query) {
  final controller = ref.read(_searchDebounceControllerProvider);
  _activeDebounceController = controller;
  controller.schedule(query);
}

/// Cancel any pending debounce timer
void cancelSearchDebounce() {
  _activeDebounceController?.cancel();
}

final supabaseSearchProvider =
    FutureProvider.family<List<GroupBroadcast>, String>((ref, query) async {
      return ref
          .read(groupBroadcastRepositoryProvider)
          .searchGroupBroadcastsFromSupabase(query);
    });

/// Whether [broadcast] still belongs on Upcoming at [now]: it has not
/// started yet.
///
/// The upcoming view can lag behind the clock (test data still carries August
/// rows under `group_broadcasts_upcoming`), so a row whose start has already
/// passed is dropped rather than listed as upcoming; it belongs to Current or
/// Past. An undated row stays (it sorts last) unless its end has passed too.
bool isStillUpcoming(GroupBroadcast broadcast, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final start = broadcast.dateStart;
  if (start != null) return start.isAfter(at);
  final end = broadcast.dateEnd;
  return end == null || !end.isBefore(at);
}

/// [broadcasts] without the rows [isStillUpcoming] rejects, order kept.
List<GroupBroadcast> dropStartedUpcomingBroadcasts(
  Iterable<GroupBroadcast> broadcasts, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  return [
    for (final broadcast in broadcasts)
      if (isStillUpcoming(broadcast, now: at)) broadcast,
  ];
}

/// Upcoming order: events the user starred first, then admin pins (newest pin
/// first, as on Current), then everything by start date, soonest first.
/// Undated events sink to the end of their group; ties break on Elo
/// (strongest first) then title so a refresh never reshuffles.
List<GroupEventCardModel> sortUpcomingEvents(
  Iterable<GroupEventCardModel> events, {
  Set<String> starredIds = const <String>{},
}) {
  int bySoonestStart(GroupEventCardModel a, GroupEventCardModel b) {
    final aStart = a.startDate;
    final bStart = b.startDate;
    if (aStart != null && bStart != null) {
      final byStart = aStart.compareTo(bStart);
      if (byStart != 0) return byStart;
    } else if (aStart != null) {
      return -1;
    } else if (bStart != null) {
      return 1;
    }
    final byElo = b.maxAvgElo.compareTo(a.maxAvgElo);
    if (byElo != 0) return byElo;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  final starred = <GroupEventCardModel>[];
  final rest = <GroupEventCardModel>[];
  for (final event in events) {
    (starredIds.contains(event.id) ? starred : rest).add(event);
  }
  starred.sort(bySoonestStart);
  rest.sort(bySoonestStart);
  return prioritizePinnedTours([...starred, ...rest], starredIds);
}

final groupEventScreenProvider =
    AutoDisposeStateNotifierProvider<
      _GroupEventScreenController,
      AsyncValue<List<GroupEventCardModel>>
    >((ref) {
      final tourEventCategory = ref.watch(selectedGroupCategoryProvider);

      // Watch filter state for the event lists so provider rebuilds on filter change
      FilterPopupState appliedFilter = defaultFilterPopupState;
      if (tourEventCategory == GroupEventCategory.current ||
          tourEventCategory == GroupEventCategory.past ||
          tourEventCategory == GroupEventCategory.upcoming) {
        appliedFilter = ref.watch(currentPastAppliedFilterProvider);
      }

      return _GroupEventScreenController(
        ref: ref,
        tourEventCategory: tourEventCategory,
        appliedFilter: appliedFilter,
      );
    });

final tournamentNavigationProvider = Provider<TournamentNavigationController>(
  (ref) => TournamentNavigationController(ref),
);

class TournamentNavigationController {
  TournamentNavigationController(this.ref);

  final Ref ref;

  /// [analyticsSource] overrides the `category` label on 'Tournament Opened'
  /// for surfaces outside the Events lists (For You), so their taps stay
  /// distinguishable from Events > Current/Past/Upcoming.
  Future<void> openTournament({
    required BuildContext context,
    required String id,
    required GroupEventCategory category,
    Iterable<GroupBroadcast> knownBroadcasts = const <GroupBroadcast>[],
    String? analyticsSource,
  }) async {
    GroupBroadcast? selectedBroadcast;
    for (final broadcast in knownBroadcasts) {
      if (broadcast.id == id) {
        selectedBroadcast = broadcast;
        break;
      }
    }

    selectedBroadcast ??= await ref
        .read(groupBroadcastRepositoryProvider)
        .getGroupBroadcastById(id);

    if (!context.mounted || !isPageOnTop(context)) return;

    // A Past card always asks; a search hit asks when its dates are past.
    // Current and Upcoming open as before.
    if ((category == GroupEventCategory.past ||
            category == GroupEventCategory.search) &&
        !await ensurePastEventAccess(
          context,
          broadcast: selectedBroadcast,
          past: category == GroupEventCategory.past,
        )) {
      return;
    }
    if (!context.mounted) return;

    ref.read(selectedBroadcastModelProvider.notifier).state = selectedBroadcast;
    ref.read(selectedTourModeProvider.notifier).state =
        TournamentDetailScreenMode.games;

    unawaited(
      AnalyticsService.instance.trackEvent(
        'Tournament Opened',
        properties: {
          'tournament_id': id,
          'tournament_name': selectedBroadcast.name,
          'category': analyticsSource ?? category.name,
          'is_live': ref.read(liveBroadcastIdsProvider).contains(id),
          'time_control': selectedBroadcast.timeControl,
        },
      ),
    );
    Navigator.pushNamed(context, '/tournament_detail_screen');
  }
}

class _GroupEventScreenController
    extends StateNotifier<AsyncValue<List<GroupEventCardModel>>>
    implements IGroupEventScreenController {
  _GroupEventScreenController({
    required this.ref,
    required this.tourEventCategory,
    this.appliedFilter = defaultFilterPopupState,
  }) : super(const AsyncValue.loading()) {
    loadTours();
    _listenToLiveIds();
    _listenToFavorites();
    _listenToAppResume();
  }

  @override
  final Ref ref;
  @override
  final GroupEventCategory tourEventCategory;
  final FilterPopupState appliedFilter;
  bool get isFetchingMore => _pastIsFetching;

  int _pastOffset = 50;
  final int _pastLimit = 50;
  bool _pastIsFetching = false;
  bool pastHasMore = true;
  // A past page that failed is not asked for again before this time (2 s,
  // doubling up to a minute, per failure in a row): the list asks on every
  // scroll and size change near its end, so a failing server would
  // otherwise be asked again at that rate. A page that lands clears it.
  int _pastFailures = 0;
  DateTime? _pastRetryAt;
  final Set<String> _handledUnknownLiveEventIds = <String>{};
  bool _silentRefreshInFlight = false;

  var _groupBroadcastList = <GroupBroadcast>[];

  bool get _isFilterActive {
    if (appliedFilter.formatsAndStates.isNotEmpty) {
      return true;
    }
    if (appliedFilter.hasEloFilter) {
      return true;
    }
    if (!appliedFilter.eco.isAll) {
      return true;
    }
    return false;
  }

  /// Upcoming rows as the tab may list them: never one that has already
  /// started ([dropStartedUpcomingBroadcasts]). Other categories pass through.
  List<GroupBroadcast> _withoutStartedUpcoming(List<GroupBroadcast> rows) {
    if (tourEventCategory != GroupEventCategory.upcoming) return rows;
    return dropStartedUpcomingBroadcasts(rows);
  }

  List<GroupBroadcast> _applyClientFilter(
    List<GroupBroadcast> broadcasts, {
    List<String>? liveIds,
  }) {
    return filterBroadcastsByPopupState(
      broadcasts,
      appliedFilter,
      liveIds: liveIds ?? ref.read(liveBroadcastIdsProvider),
    );
  }

  void _listenToLiveIds() {
    ref.listen<AsyncValue<List<String>>>(liveGroupBroadcastIdsProvider, (
      previous,
      next,
    ) {
      next.whenData((liveIds) {
        // Only update if live IDs actually changed
        if (ref.read(liveBroadcastIdsProvider).length != liveIds.length ||
            !ref
                .read(liveBroadcastIdsProvider)
                .every((id) => liveIds.contains(id))) {
          ref.read(liveBroadcastIdsProvider.notifier).state = liveIds;
          _updateLiveStatusInExistingModels();
        }
        _maybeRefreshForUnknownLiveEvents(liveIds);
      });
    });
  }

  void _listenToAppResume() {
    if (tourEventCategory != GroupEventCategory.current) return;
    ref.listen<int>(appResumedSignalProvider, (_, __) {
      unawaited(_refreshFromServerSilently());
    });
  }

  /// A live event id we've never loaded usually means a brand-new event
  /// started while this list was serving the local cache — refetch from the
  /// server so it can appear. Guarded per-id so ids that stay outside this
  /// list (e.g. filtered out) don't refetch on every live-ids emission.
  void _maybeRefreshForUnknownLiveEvents(List<String> liveIds) {
    if (tourEventCategory != GroupEventCategory.current) return;
    if (liveIds.isEmpty || _groupBroadcastList.isEmpty) return;

    final knownIds = _groupBroadcastList
        .map((broadcast) => broadcast.id)
        .toSet();
    var hasNewUnknownId = false;
    for (final id in liveIds) {
      if (knownIds.contains(id)) continue;
      if (_handledUnknownLiveEventIds.add(id)) {
        hasNewUnknownId = true;
      }
    }
    if (!hasNewUnknownId) return;

    unawaited(_refreshFromServerSilently());
  }

  /// Refetches the event list from the server (bypassing the local-storage
  /// TTL) without flashing the loading state, so newly started events appear
  /// while the tab stays interactive.
  Future<void> _refreshFromServerSilently() async {
    if (_silentRefreshInFlight) return;
    _silentRefreshInFlight = true;
    try {
      final refreshed = await ref
          .read(groupBroadcastLocalStorage(tourEventCategory))
          .refresh();
      // An empty result after a non-empty list is more likely a transient
      // failure than a genuinely empty Current tab — keep what we have.
      if (!mounted || refreshed.isEmpty) return;

      _groupBroadcastList = refreshed;
      final strictLiveIds = await _getLiveIdsSnapshot();

      var toDisplay = refreshed;
      if (_isFilterActive) {
        toDisplay = _applyClientFilter(refreshed, liveIds: strictLiveIds);
      }

      final models = toDisplay
          .map((t) => GroupEventCardModel.fromGroupBroadcast(t, strictLiveIds))
          .toList();

      if (!mounted) return;
      state = AsyncValue.data(
        _sortForCategory(
          models,
          eventFavoritePlayersMap: ref.read(eventFavoritePlayersCacheProvider),
        ),
      );
    } catch (_) {
      // Keep the current list; the next resume/live-ids signal retries.
    } finally {
      _silentRefreshInFlight = false;
    }
  }

  void _listenToFavorites() {
    ref.listen(favoriteEventsProvider, (previous, next) {
      // When favorites change, re-sort the current list
      next.whenData((favorites) {
        final currentModels = state.valueOrNull;
        if (currentModels == null || currentModels.isEmpty) return;

        // Get cached favorite player data for proper sorting
        final eventFavoritePlayersMap = ref.read(
          eventFavoritePlayersCacheProvider,
        );

        // Re-sort with updated favorites and heart data
        state = AsyncValue.data(
          _sortForCategory(
            currentModels,
            eventFavoritePlayersMap: eventFavoritePlayersMap,
            favoriteEventIds: _eventIdsOf(favorites),
          ),
        );
      });
    });
  }

  /// The list order for this controller's category: Past by date, Upcoming
  /// soonest first with starred events and pins on top, Current in Today's
  /// order (starred, hearted, pins, other live, the rest), Search by Elo
  /// with favourites on top.
  List<GroupEventCardModel> _sortForCategory(
    List<GroupEventCardModel> models, {
    Map<String, EventFavoritePlayers>? eventFavoritePlayersMap,
    Set<String>? favoriteEventIds,
  }) {
    final sortingService = ref.read(tournamentSortingServiceProvider);
    switch (tourEventCategory) {
      case GroupEventCategory.upcoming:
        return sortUpcomingEvents(
          models,
          starredIds:
              favoriteEventIds ??
              _eventIdsOf(ref.read(favoriteEventsProvider).valueOrNull),
        );
      case GroupEventCategory.past:
        return sortingService.sortPastTours(
          models,
          eventFavoritePlayersMap: eventFavoritePlayersMap,
          prioritizeFavorites: false,
        );
      case GroupEventCategory.current:
        final Map<String, EventFavoritePlayers> favoritePlayers =
            eventFavoritePlayersMap ??
            ref.read(eventFavoritePlayersCacheProvider);
        final ranked = sortingService.sortAllTours(
          models,
          eventFavoritePlayersMap: favoritePlayers,
          prioritizePins: true,
        );
        return homeEventsOrder(
          ranked,
          liveIds: homeLiveEventIds(
            strict: ref.read(liveGroupBroadcastIdsProvider).valueOrNull,
            mirror: ref.read(liveBroadcastIdsProvider),
          ),
          starredIds:
              favoriteEventIds ??
              _eventIdsOf(ref.read(favoriteEventsProvider).valueOrNull),
          heartedIds: {
            for (final entry in favoritePlayers.entries)
              if (entry.value.count > 0) entry.key,
          },
        );
      case GroupEventCategory.search:
        return sortingService.sortAllTours(
          models,
          eventFavoritePlayersMap: eventFavoritePlayersMap,
          prioritizePins: false,
        );
    }
  }

  static Set<String> _eventIdsOf(List<FavoriteEvent>? favorites) {
    if (favorites == null) return const <String>{};
    return {
      for (final favorite in favorites)
        if (favorite.eventId.isNotEmpty) favorite.eventId,
    };
  }

  Future<List<String>> _getLiveIdsSnapshot() async {
    final cached = ref.read(liveGroupBroadcastIdsProvider).valueOrNull;
    if (cached != null) {
      return cached;
    }

    try {
      return await ref.read(liveGroupBroadcastIdsProvider.future);
    } catch (_) {
      return const <String>[];
    }
  }

  // Update live status without rebuilding the entire state
  void _updateLiveStatusInExistingModels() {
    final currentModels = state.valueOrNull;
    if (currentModels == null || currentModels.isEmpty) return;

    // Create updated models with new live status
    final updatedModels = currentModels.map((model) {
      return GroupEventCardModel.fromGroupBroadcast(
        _groupBroadcastList.firstWhere(
          (broadcast) => broadcast.id == model.id,
          orElse: () => _groupBroadcastList.first,
        ),
        ref.read(liveBroadcastIdsProvider),
      );
    }).toList();

    // Only update state if there are actual changes in live status
    bool hasChanges = false;
    for (int i = 0; i < currentModels.length; i++) {
      if (currentModels[i].tourEventCategory !=
          updatedModels[i].tourEventCategory) {
        hasChanges = true;
        break;
      }
    }

    if (hasChanges) {
      // Current puts an event that just went live (or stopped) where it now
      // belongs; the other lists keep their order and only the cards' live
      // state changes.
      state = AsyncValue.data(
        tourEventCategory == GroupEventCategory.current
            ? _sortForCategory(
                updatedModels,
                eventFavoritePlayersMap: ref.read(
                  eventFavoritePlayersCacheProvider,
                ),
              )
            : updatedModels,
      );
    }
  }

  @override
  Future<void> loadTours({
    List<GroupBroadcast>? inputBroadcast,
    List<String>? liveIds,
  }) async {
    try {
      state = const AsyncValue.loading();

      List<GroupBroadcast> tour = <GroupBroadcast>[];

      if (inputBroadcast != null) {
        tour = inputBroadcast;
      } else if (_isFilterActive) {
        // When filters are active, refresh from server to ensure we have
        // latest time_control / elo data for accurate filtering.
        tour = await ref
            .read(groupBroadcastLocalStorage(tourEventCategory))
            .refresh();
      } else {
        tour = await ref
            .read(groupBroadcastLocalStorage(tourEventCategory))
            .fetchGroupBroadcasts();
      }
      tour = _withoutStartedUpcoming(tour);
      if (tour.isEmpty) {
        if (!mounted) return;
        state = AsyncValue.data(<GroupEventCardModel>[]);
        return;
      }

      _groupBroadcastList = tour;

      final strictLiveIds = liveIds ?? await _getLiveIdsSnapshot();

      // The local cache has a TTL, so a list served from it can predate an
      // event that started while the app was backgrounded or on another tab.
      // If a live event is missing from what we loaded, refetch silently.
      if (inputBroadcast == null) {
        _maybeRefreshForUnknownLiveEvents(strictLiveIds);
      }

      // Apply client-side filter if active
      if (inputBroadcast == null && _isFilterActive) {
        tour = _applyClientFilter(tour, liveIds: strictLiveIds);
      }

      final tourEventCardModel = tour
          .map((t) => GroupEventCardModel.fromGroupBroadcast(t, strictLiveIds))
          .toList();

      if (!mounted) return;
      state = AsyncValue.data(_sortForCategory(tourEventCardModel));
    } catch (error, stackTrace) {
      // The screen may have been disposed mid-load; setting state after dispose
      // throws "Tried to use _GroupEventScreenController after dispose"
      // (Sentry CHESSEVER-16Q).
      if (!mounted) return;
      state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<void> loadMorePast() async {
    if (_pastIsFetching || !pastHasMore) return;
    final retryAt = _pastRetryAt;
    if (retryAt != null && DateTime.now().isBefore(retryAt)) return;
    _pastIsFetching = true;
    state = AsyncValue.data(state.valueOrNull ?? []);
    try {
      final repo = ref.read(groupBroadcastRepositoryProvider);
      final broadcasts = await repo.getPastGroupBroadcasts(
        limit: _pastLimit,
        offset: _pastOffset,
      );
      final strictLiveIds = await _getLiveIdsSnapshot();

      // Apply client-side filter to new batch if active
      var filteredBroadcasts = broadcasts;
      if (_isFilterActive) {
        filteredBroadcasts = _applyClientFilter(
          broadcasts,
          liveIds: strictLiveIds,
        );
      }

      final existingIds = state.valueOrNull?.map((e) => e.id).toSet() ?? {};
      final newBroadcasts = filteredBroadcasts
          .where((broadcast) => !existingIds.contains(broadcast.id))
          .toList(growable: false);
      final newModels = newBroadcasts
          .map((b) => GroupEventCardModel.fromGroupBroadcast(b, strictLiveIds))
          .toList();

      final knownIds = _groupBroadcastList
          .map((broadcast) => broadcast.id)
          .toSet();
      _groupBroadcastList = [
        ..._groupBroadcastList,
        ...newBroadcasts.where((broadcast) => !knownIds.contains(broadcast.id)),
      ];

      final current = state.valueOrNull ?? [];
      final totalEvents = [...current, ...newModels];

      final sortedEvents = ref
          .read(tournamentSortingServiceProvider)
          .sortPastTours(totalEvents, prioritizeFavorites: false);

      state = AsyncValue.data(sortedEvents);

      _pastOffset += broadcasts.length;
      pastHasMore = broadcasts.length == _pastLimit;
      _pastFailures = 0;
      _pastRetryAt = null;
    } catch (_) {
      const backoffSeconds = [2, 4, 8, 16, 32, 60];
      final step = _pastFailures.clamp(0, backoffSeconds.length - 1);
      _pastFailures++;
      _pastRetryAt = DateTime.now().add(
        Duration(seconds: backoffSeconds[step]),
      );
    } finally {
      _pastIsFetching = false;
    }
  }

  @override
  Future<void> setFilteredModels(List<GroupBroadcast> filterBroadcast) async {
    await loadTours(inputBroadcast: filterBroadcast);
  }

  @override
  Future<void> resetFilters() async {
    await loadTours();
  }

  @override
  Future<void> onRefresh() async {
    try {
      state = const AsyncValue.loading();

      final refreshed = _withoutStartedUpcoming(
        await ref.read(groupBroadcastLocalStorage(tourEventCategory)).refresh(),
      );

      _groupBroadcastList = refreshed;
      final strictLiveIds = await _getLiveIdsSnapshot();

      // Apply client-side filter if active
      var toDisplay = refreshed;
      if (_isFilterActive) {
        toDisplay = _applyClientFilter(refreshed, liveIds: strictLiveIds);
      }

      final tourEventCardModel = toDisplay
          .map((t) => GroupEventCardModel.fromGroupBroadcast(t, strictLiveIds))
          .toList();

      if (!mounted) return;
      state = AsyncValue.data(_sortForCategory(tourEventCardModel));
    } catch (err, stk) {
      if (!mounted) return;
      state = AsyncValue.error(err, stk);
    }
  }

  @override
  void onSelectTournament({
    required BuildContext context,
    required String id,
  }) async {
    try {
      await ref
          .read(tournamentNavigationProvider)
          .openTournament(
            context: context,
            id: id,
            category: tourEventCategory,
            knownBroadcasts: _groupBroadcastList,
          );
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error('Tournament not found: $id', st);
    }
  }

  @override
  void onSelectPlayer({
    required BuildContext context,
    required SearchPlayer player,
  }) async {
    if (!context.mounted || _groupBroadcastList.isEmpty) return;
    final selectedBroadcast = _groupBroadcastList.firstWhere(
      (broadcast) => broadcast.id == player.tournamentId,
      orElse: () => _groupBroadcastList.first,
    );

    if (!await ensurePastEventAccess(
          context,
          broadcast: selectedBroadcast,
          past: tourEventCategory == GroupEventCategory.past,
        ) ||
        !context.mounted ||
        !mounted) {
      return;
    }

    ref.read(selectedBroadcastModelProvider.notifier).state = selectedBroadcast;

    ref.read(selectedPlayerNameProvider.notifier).state = player.name;

    ref.invalidate(gamesAppBarProvider);
    ref.invalidate(gamesTourScreenProvider);
    ref.invalidate(playerTourScreenProvider);
    ref.invalidate(tourDetailScreenProvider);

    if (ref.read(selectedBroadcastModelProvider) != null) {
      Navigator.pushNamed(context, '/tournament_detail_screen');
    }
  }

  @override
  Future<void> searchForTournament(
    String query,
    GroupEventCategory tourEventCategory,
  ) async {
    if (query.isEmpty) {
      await loadTournaments(tourEventCategory);
      return;
    }

    state = const AsyncValue.loading();

    try {
      final broadcasts = await ref.read(supabaseSearchProvider(query).future);
      final strictLiveIds = await _getLiveIdsSnapshot();

      final tourEventCardModel = broadcasts
          .map((b) => GroupEventCardModel.fromGroupBroadcast(b, strictLiveIds))
          .toList();

      state = AsyncValue.data(tourEventCardModel);
      unawaited(
        AnalyticsService.instance.trackEvent(
          'Tournament Search',
          properties: {
            'query': query,
            'query_length': query.length,
            'result_count': tourEventCardModel.length,
            'category': tourEventCategory.name,
          },
        ),
      );
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }

  @override
  Future<void> loadTournaments(GroupEventCategory tourEventCategory) async {
    state = const AsyncValue.loading();

    try {
      final groupBroadcast = await ref
          .read(groupBroadcastLocalStorage(tourEventCategory))
          .getGroupBroadcasts();
      final strictLiveIds = await _getLiveIdsSnapshot();

      final filteredTournaments = groupBroadcast
          .map((e) => GroupEventCardModel.fromGroupBroadcast(e, strictLiveIds))
          .where((tour) {
            if (tourEventCategory == GroupEventCategory.current) {
              return true;
            } else if (tourEventCategory == GroupEventCategory.upcoming) {
              return tour.tourEventCategory == TourEventCategory.upcoming;
            } else {
              return true;
            }
          })
          .toList();

      state = AsyncValue.data(filteredTournaments);
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }

  @override
  Future<List<SearchPlayer>> getAllPlayersFromCurrentTournaments() async {
    try {
      final allPlayers = <SearchPlayer>[];
      for (final broadcast in _groupBroadcastList) {
        final players = await _fetchPlayersFromTournament(broadcast.id);
        allPlayers.addAll(players);
      }
      return allPlayers;
    } catch (e) {
      return [];
    }
  }

  @override
  Future<List<SearchPlayer>> searchPlayersOnly(String query) async {
    if (query.isEmpty) return [];
    try {
      final allPlayers = await getAllPlayersFromCurrentTournaments();
      final queryLower = query.toLowerCase().trim();
      return allPlayers.where((player) {
        return player.name.toLowerCase().contains(queryLower);
      }).toList()..sort((a, b) {
        final aExact = a.name.toLowerCase() == queryLower;
        final bExact = b.name.toLowerCase() == queryLower;
        if (aExact && !bExact) return -1;
        if (!aExact && bExact) return 1;
        final aStarts = a.name.toLowerCase().startsWith(queryLower);
        final bStarts = b.name.toLowerCase().startsWith(queryLower);
        if (aStarts && !bStarts) return -1;
        if (!aStarts && bStarts) return 1;
        return a.name.compareTo(b.name);
      });
    } catch (e) {
      return [];
    }
  }

  Future<List<SearchPlayer>> _fetchPlayersFromTournament(
    String tournamentId,
  ) async {
    try {
      final broadcast = _groupBroadcastList.firstWhere(
        (b) => b.id == tournamentId,
        orElse: () => throw Exception('Tournament not found'),
      );

      final players = <SearchPlayer>[];
      for (final searchTerm in broadcast.search) {
        if (_isPlayerName(searchTerm)) {
          players.add(
            SearchPlayer.fromSearchTerm(
              searchTerm,
              tournamentId,
              broadcast.name,
            ),
          );
        }
      }
      return players;
    } catch (e) {
      return [];
    }
  }

  bool _isPlayerName(String searchTerm) {
    final lowerTerm = searchTerm.toLowerCase();
    if (lowerTerm.contains('chess') ||
        lowerTerm.contains('tournament') ||
        lowerTerm.contains('championship') ||
        lowerTerm.contains('festival') ||
        lowerTerm.contains('open') ||
        lowerTerm.contains('classic')) {
      return false;
    }
    final words = searchTerm.trim().split(' ');
    if (words.length == 1 || (words.length >= 2 && words.length <= 4)) {
      return words.every((w) => w.isNotEmpty && w[0] == w[0].toUpperCase());
    }
    return false;
  }
}
