import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/local_storage/tournament/tour_local_storage.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart'
    show visibleEventCategories;
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart'
    show tournamentDataActiveProvider;
import 'package:chessever2/screens/tour_detail/provider/interface/itour_detail_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/event_section_visits.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_category_ordering.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Seeds [tourDetailScreenProvider] with already-resolved data for widget tests.
@visibleForTesting
Override tourDetailScreenProviderOverride(
  TourDetailViewModel viewModel, {
  bool refreshMetadata = false,
}) {
  return tourDetailScreenProvider.overrideWith(
    (ref) => _TourDetailScreenNotifier.seeded(
      ref: ref,
      viewModel: viewModel,
      refreshMetadata: refreshMetadata,
    ),
  );
}

final tourDetailScreenProvider = StateNotifierProvider<
  _TourDetailScreenNotifier,
  AsyncValue<TourDetailViewModel>
>((ref) {
  // Key the notifier on the broadcast ID only — the notifier consumes just
  // `groupBroadcast.id`. The selected broadcast can be re-set with an
  // equal-id-but-new instance while the event view is live (e.g. the For You
  // card's delayed background upgrade at for_you_tournament_card.dart, or a
  // deep link), and `GroupBroadcast` has no value equality. Watching the whole
  // object would recreate this StateNotifier — re-emitting AsyncLoading and
  // wiping every tab's page/scroll state. Selecting the id makes those equal-id
  // re-sets a no-op.
  final broadcastId = ref.watch(
    selectedBroadcastModelProvider.select((b) => b?.id),
  );

  // Handle null case - return a notifier that will show loading/error state
  if (broadcastId == null || broadcastId.isEmpty) {
    return _TourDetailScreenNotifier.loading(ref);
  }

  final groupBroadcast = ref.read(selectedBroadcastModelProvider)!;
  return _TourDetailScreenNotifier(ref: ref, groupBroadcast: groupBroadcast);
});

class _TourDetailScreenNotifier
    extends StateNotifier<AsyncValue<TourDetailViewModel>>
    implements
        ITourDetailProvider,
        ITourProcessor,
        ITourSelector,
        IViewModelFactory,
        IStateManager,
        ILiveTourListener {
  _TourDetailScreenNotifier({required this.ref, required this.groupBroadcast})
    : super(const AsyncValue.loading()) {
    setupLiveTourIdListener();
    _setupMetadataRefresh();
    loadTourDetails();
  }

  // Loading constructor for when broadcast is not yet available
  _TourDetailScreenNotifier.loading(this.ref)
    : groupBroadcast = GroupBroadcast(
        id: '',
        createdAt: DateTime.now(),
        name: '',
        search: [],
      ),
      super(const AsyncValue.loading());

  /// Seeds already-resolved tournament-detail state. Skips network load so
  /// widget tests can pump the real success chrome and About tab.
  _TourDetailScreenNotifier.seeded({
    required this.ref,
    required TourDetailViewModel viewModel,
    required bool refreshMetadata,
  }) : groupBroadcast = GroupBroadcast(
         id:
             viewModel.aboutTourModel.groupBroadcastId ??
             viewModel.aboutTourModel.id,
         createdAt: DateTime.now(),
         name: viewModel.aboutTourModel.name,
         search: const [],
       ),
       super(AsyncValue.data(viewModel)) {
    _currentLiveTourIds = viewModel.liveTourIds;
    if (refreshMetadata) _setupMetadataRefresh();
  }

  final Ref ref;
  final GroupBroadcast groupBroadcast;
  List<String> _currentLiveTourIds = [];
  Timer? _metadataRefreshTimer;
  bool _loadingTours = false;
  Timer? _resultRefreshTimer;
  Timer? _aggregateRetryTimer;

  void _setupMetadataRefresh() {
    // Board updates do not carry tours.players or officialTeamStandings.
    // Those aggregates can land after the final board update, so refresh on
    // a clock even when no further result changes arrive. Scope it to the
    // visible, foreground event just like the game catalog safety net.
    if (isVirtualGamebaseId(groupBroadcast.id)) return;
    void setActive(bool active, {bool refreshNow = false}) {
      _metadataRefreshTimer?.cancel();
      _metadataRefreshTimer = null;
      if (!active) {
        _resultRefreshTimer?.cancel();
        _aggregateRetryTimer?.cancel();
        return;
      }
      if (refreshNow) unawaited(refreshTourDetails());
      _metadataRefreshTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(refreshTourDetails()),
      );
    }

    ref.listen<bool>(tournamentDataActiveProvider, (previous, active) {
      setActive(active, refreshNow: true);
    });
    ref.onCancel(() => setActive(false));
    ref.onResume(() {
      setActive(ref.read(tournamentDataActiveProvider), refreshNow: true);
    });
    setActive(ref.read(tournamentDataActiveProvider));
  }

  /// Results and derived rosters are separate writes. Fetch after a burst of
  /// results, then again after the writer has had time to publish its aggregate.
  /// The periodic refresh also catches independently published official tables.
  void scheduleStandingsRefresh() {
    if (!mounted ||
        groupBroadcast.id.isEmpty ||
        !ref.read(tournamentDataActiveProvider)) {
      return;
    }
    if (_resultRefreshTimer?.isActive == true) return;
    _resultRefreshTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      unawaited(refreshTourDetails());
      _aggregateRetryTimer?.cancel();
      _aggregateRetryTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) unawaited(refreshTourDetails());
      });
    });
  }

  @override
  void dispose() {
    _metadataRefreshTimer?.cancel();
    _resultRefreshTimer?.cancel();
    _aggregateRetryTimer?.cancel();
    super.dispose();
  }

  @override
  void setupLiveTourIdListener() {
    ref.listen<AsyncValue<List<String>>>(liveTourIdProvider, (previous, next) {
      next.whenData((newLiveTourIds) {
        final normalizedLiveTourIds = _normalizeLiveTourIds(newLiveTourIds);
        if (listsAreEqual(_currentLiveTourIds, normalizedLiveTourIds)) {
          return;
        }

        _currentLiveTourIds = normalizedLiveTourIds;

        final currentState = state.valueOrNull;
        if (currentState != null) {
          updateStateWithNewLiveTourIds(currentState, normalizedLiveTourIds);
        }
      });
    });
  }

  @override
  bool listsAreEqual(List<String> list1, List<String> list2) {
    final normalized1 = _normalizeLiveTourIds(list1);
    final normalized2 = _normalizeLiveTourIds(list2);
    if (normalized1.length != normalized2.length) return false;
    for (var i = 0; i < normalized1.length; i++) {
      if (normalized1[i] != normalized2[i]) return false;
    }
    return true;
  }

  @override
  void updateStateWithNewLiveTourIds(
    TourDetailViewModel currentState,
    List<String> newLiveTourIds,
  ) {
    try {
      final relevantLiveTourIds = _liveTourIdsForTours(
        newLiveTourIds,
        currentState.tours,
      );

      // `live_tour_ids` is global. Ignore IDs from other events, otherwise every
      // settings tick for another live tournament recreates this event view.
      if (listsAreEqual(currentState.liveTourIds, relevantLiveTourIds)) {
        return;
      }

      final now = DateTime.now();
      final restatusedTourModels =
          currentState.tours.map((tourModel) {
            final tour = tourModel.tour;

            // Handle tours with empty dates (common for TCEC, CCC, and some imports)
            if (tour.dates.isEmpty) {
              final newRoundStatus =
                  relevantLiveTourIds.contains(tour.id)
                      ? RoundStatus.live
                      : RoundStatus.completed;
              return TourModel(tour: tour, roundStatus: newRoundStatus);
            }

            final startDate = tour.dates.first;
            final endDate = tour.dates.last;
            final newRoundStatus = calculateRoundStatus(
              tour.id,
              now,
              startDate,
              endDate,
              relevantLiveTourIds,
            );

            return TourModel(tour: tour, roundStatus: newRoundStatus);
          }).toList();

      // What is live just changed, and with it the order: a section that has
      // ended goes below the ones still to come.
      final updatedTourModels = sortTourCategoriesForDisplay(
        restatusedTourModels,
        liveTourIds: relevantLiveTourIds,
        now: now,
      );

      final currentSelectedTourId = currentState.aboutTourModel.id;
      final updatedSelectedTourModel = findTourModel(
        updatedTourModels,
        currentSelectedTourId,
      );

      final selectedTour =
          updatedSelectedTourModel?.tour ??
          findBestTour(updatedTourModels, relevantLiveTourIds).tour;

      final updatedViewModel = TourDetailViewModel(
        aboutTourModel: AboutTourModel.fromTour(selectedTour),
        liveTourIds: relevantLiveTourIds,
        tours: updatedTourModels,
      );

      setDataState(updatedViewModel);
    } catch (e, st) {
      setErrorState(e, st);
    }
  }

  @override
  Future<void> loadTourDetails() async {
    if (_loadingTours || !mounted) return;
    _loadingTours = true;
    try {
      final tours =
          isVirtualGamebaseId(groupBroadcast.id)
              ? await _loadVirtualTours(groupBroadcast.id)
              : await ref
                  .read(tourLocalStorageProvider)
                  .getTours(groupBroadcast.id);

      if (tours.isEmpty) {
        setDataState(
          TourDetailViewModel(
            aboutTourModel: AboutTourModel.empty(),
            liveTourIds: const <String>[],
            tours: [],
          ),
        );
        return;
      }

      var knownLiveTourIds = ref.read(liveTourIdProvider).valueOrNull;
      if (knownLiveTourIds == null && tours.length > 1) {
        // Which section is live decides which one opens; the first answer is
        // usually a moment away.
        try {
          knownLiveTourIds = await ref
              .read(liveTourIdProvider.future)
              .timeout(const Duration(milliseconds: 1500));
        } catch (_) {}
        if (!mounted) return;
      }
      final liveTourIds = _normalizeLiveTourIds(
        knownLiveTourIds ?? _currentLiveTourIds,
      );
      _currentLiveTourIds = liveTourIds;

      final tourModels = await processTours(tours, liveTourIds);
      final relevantLiveTourIds = _liveTourIdsForTours(liveTourIds, tourModels);

      if (tourModels.isEmpty) {
        setDataState(
          TourDetailViewModel(
            aboutTourModel: AboutTourModel.empty(),
            liveTourIds: const <String>[],
            tours: [],
          ),
        );
        return;
      }

      final selectedTour = await determineSelectedTour(
        tourModels,
        relevantLiveTourIds,
      );
      final tourDetailViewModel = createViewModel(
        selectedTour,
        tourModels,
        relevantLiveTourIds,
      );

      setDataState(tourDetailViewModel);
    } catch (e, st) {
      setErrorState(e, st);
    } finally {
      _loadingTours = false;
    }
  }

  /// Tours for a synthesized gamebase-only event (sentinel broadcast id).
  /// Returns one synthetic tour built from the cached gamebase event view.
  Future<List<Tour>> _loadVirtualTours(String broadcastId) async {
    final virtualKey = virtualEventKeyFromId(broadcastId);
    if (virtualKey == null) return const <Tour>[];
    final view = await ref.read(
      gamebaseEventViewProvider(
        GamebaseEventViewRequest(
          eventName: virtualKey.eventName,
          site: virtualKey.site,
          slug: virtualKey.slug,
        ),
      ).future,
    );
    if (view == null) return const <Tour>[];
    return virtualToursFromView(view, virtualId: broadcastId);
  }

  @override
  Future<void> updateSelection(String tourId) async {
    final currentState = state.valueOrNull;
    if (currentState == null) {
      logWarning('Cannot update selection: current state is null');
      return;
    }

    try {
      final selectedTourModel = findTourModel(currentState.tours, tourId);
      if (selectedTourModel == null) {
        logWarning('Cannot find tour with ID: $tourId');
        return;
      }

      // This call records the pick synchronously in the app-scoped repository
      // before its SQLite await. Update the visible selection immediately;
      // leaving and re-entering while Android storage is still busy will read
      // that session value instead of the older value still on disk.
      final persistence = ref
          .read(tourDetailRepoProvider)
          .saveSelectedTourId(groupEventId: groupBroadcast.id, tourId: tourId);
      ref.read(eventSectionVisitsProvider).picked(groupBroadcast.id, tourId);
      showSection(groupBroadcast.id, tourId);

      try {
        await persistence;
      } catch (e) {
        logWarning('Failed to persist selected tour: $e');
      }
    } catch (e, st) {
      setErrorState(e, st);
    }
  }

  /// Shows a section of the loaded event without it being a pick.
  void showSection(String eventId, String tourId) {
    final current = state.valueOrNull;
    if (current == null || eventId != groupBroadcast.id) return;
    if (current.aboutTourModel.id == tourId) return;
    final tour = findTourById(current.tours, tourId);
    if (tour == null) return;
    setDataState(
      createViewModelFromExisting(
        current,
        tour,
        _liveTourIdsForTours(_currentLiveTourIds, current.tours),
      ),
    );
  }

  @override
  Future<void> refreshTourDetails() async {
    if (!mounted || _loadingTours) return;
    if (!state.hasValue || isVirtualGamebaseId(groupBroadcast.id)) {
      await loadTourDetails();
      return;
    }
    _loadingTours = true;
    try {
      final tours = await ref
          .read(tourLocalStorageProvider)
          .getTours(groupBroadcast.id)
          .timeout(const Duration(seconds: 12));
      if (!mounted || tours.isEmpty) return;

      // Do not redo default selection/activity queries for a metadata refresh.
      // Read the selection AFTER the request: the user may switch Open/Women
      // while it is in flight. Preserve the whole last good view on failures.
      final current = state.valueOrNull;
      if (current == null) return;
      if (mapEquals(
        {for (final tour in tours) tour.id: jsonEncode(tour.toJson())},
        {
          for (final model in current.tours)
            model.tour.id: jsonEncode(model.tour.toJson()),
        },
      )) {
        return;
      }
      final tourModels = await processTours(tours, _currentLiveTourIds);
      if (!mounted || tourModels.isEmpty) return;
      final selectedId = state.valueOrNull?.aboutTourModel.id;
      final selected = findTourModel(tourModels, selectedId ?? '')?.tour;
      // A transient partial catalog must not bounce the user to another tour.
      if (selected == null) return;
      setDataState(
        createViewModel(
          selected,
          tourModels,
          _liveTourIdsForTours(_currentLiveTourIds, tourModels),
        ),
      );
    } catch (e) {
      logWarning('Tournament metadata refresh failed: $e');
    } finally {
      _loadingTours = false;
    }
  }

  @override
  Future<List<TourModel>> processTours(
    List<Tour> tours,
    List<String> liveTourIds,
  ) async {
    final tourModels = <TourModel>[];
    final now = DateTime.now();

    for (final tour in tours) {
      try {
        final tourModel = processSingleTour(tour, now, liveTourIds);
        if (tourModel != null) {
          tourModels.add(tourModel);
        }
      } catch (e) {
        logWarning('Error processing tour ${tour.id}: $e');
      }
    }

    // The repository orders by average rating, which scrambles an event's own
    // chronology (Playoffs landing under its group stage). The dropdown reads
    // this list top to bottom, so settle the display order here — it covers the
    // Supabase, SQLite-cache and virtual-gamebase paths alike.
    return sortTourCategoriesForDisplay(
      visibleEventCategories(tourModels),
      liveTourIds: liveTourIds,
      now: now,
    );
  }

  @override
  TourModel? processSingleTour(
    Tour tour,
    DateTime now,
    List<String> liveTourIds,
  ) {
    // Handle tours with empty dates - still show them with a computed status
    // This is common for computer chess events (TCEC, CCC) and some imports
    if (tour.dates.isEmpty) {
      logWarning('Tour ${tour.id} has empty dates, using fallback status');
      // Check if it's live first, otherwise mark as completed (most likely scenario)
      final roundStatus =
          liveTourIds.contains(tour.id)
              ? RoundStatus.live
              : RoundStatus.completed;
      return TourModel(tour: tour, roundStatus: roundStatus);
    }

    final startDate = tour.dates.first;
    final endDate = tour.dates.last;
    final roundStatus = calculateRoundStatus(
      tour.id,
      now,
      startDate,
      endDate,
      liveTourIds,
    );

    return TourModel(tour: tour, roundStatus: roundStatus);
  }

  @override
  RoundStatus calculateRoundStatus(
    String tourId,
    DateTime now,
    DateTime startDate,
    DateTime endDate,
    List<String> liveTourIds,
  ) {
    return calculateTourRoundStatus(
      tourId: tourId,
      now: now,
      startDate: startDate,
      endDate: endDate,
      liveTourIds: liveTourIds,
    );
  }

  @override
  Future<Tour> determineSelectedTour(
    List<TourModel> tourModels,
    List<String> liveTourIds,
  ) async {
    SectionPick? pick;
    try {
      pick = await ref.read(tourDetailRepoProvider).getPick(groupBroadcast.id);
    } catch (_) {}

    // Only sections without dates need to be asked about.
    String? activityTourId;
    if (tourModels.length > 1 &&
        tourModels.every((model) => model.tour.dates.isEmpty)) {
      try {
        activityTourId = await ref
            .read(gameRepositoryProvider)
            .getMostRelevantTourId(
              tourIds: tourModels.map((m) => m.tour.id).toList(),
            );
      } catch (_) {}
    }

    final visits = ref.read(eventSectionVisitsProvider);
    return selectDefaultTour(
      tourModels: tourModels,
      liveTourIds: liveTourIds,
      linkTourId: visits.linkedSection(groupBroadcast.id),
      lastVisit: visits.lastVisit(groupBroadcast.id),
      pick: pick,
      activityTourId: activityTourId,
    );
  }

  @override
  TourModel findBestTour(List<TourModel> tourModels, List<String> liveTourIds) {
    final best = selectDefaultTour(
      tourModels: tourModels,
      liveTourIds: liveTourIds,
    );
    return tourModels.firstWhere((model) => model.tour.id == best.id);
  }

  @override
  TourModel? findTourModel(List<TourModel> tourModels, String tourId) {
    final tour = findTourById(tourModels, tourId);
    if (tour == null) {
      return null;
    }
    return tourModels.where((model) => model.tour.id == tour.id).firstOrNull;
  }

  @override
  TourDetailViewModel createViewModel(
    Tour selectedTour,
    List<TourModel> tourModels,
    List<String> liveTourIds,
  ) {
    return TourDetailViewModel(
      aboutTourModel: AboutTourModel.fromTour(selectedTour),
      liveTourIds: liveTourIds,
      tours: tourModels,
    );
  }

  @override
  TourDetailViewModel createViewModelFromExisting(
    TourDetailViewModel currentState,
    Tour selectedTour,
    List<String> liveTourIds,
  ) {
    return TourDetailViewModel(
      aboutTourModel: AboutTourModel.fromTour(selectedTour),
      liveTourIds: liveTourIds,
      tours: currentState.tours,
    );
  }

  @override
  void setDataState(TourDetailViewModel viewModel) {
    if (!mounted) return;
    state = AsyncValue.data(viewModel);
    if (viewModel.tours.isEmpty) return;
    ref
        .read(eventSectionVisitsProvider)
        .shown(groupBroadcast.id, viewModel.aboutTourModel.id);
  }

  @override
  void setErrorState(Object error, [StackTrace? stackTrace]) {
    if (mounted) {
      state = AsyncValue.error(
        error is String ? Exception(error) : error,
        stackTrace ?? StackTrace.current,
      );
    }
  }

  @override
  void logWarning(String message) {
    debugPrint('TourDetailScreenNotifier: $message');
  }
}

List<String> _normalizeLiveTourIds(Iterable<String> ids) {
  final unique =
      <String>{
        for (final id in ids)
          if (id.trim().isNotEmpty) id.trim(),
      }.toList();
  unique.sort();
  return List<String>.unmodifiable(unique);
}

List<String> _liveTourIdsForTours(
  Iterable<String> liveTourIds,
  Iterable<TourModel> tours,
) {
  final knownTourIds = {for (final tourModel in tours) tourModel.tour.id};
  return _normalizeLiveTourIds(
    liveTourIds.where((id) => knownTourIds.contains(id)),
  );
}
