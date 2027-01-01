// ignore_for_file: avoid_print, empty_catches, unused_element

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_scroll_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_round_name.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_stage_round_resolver.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart'; // adjust import path if needed
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/utils/owned_stream.dart';
import 'package:chessever2/utils/string_utils.dart';

const int kUnknownGameRoundMaxRetries = 5;
const int kPublishedRoundMissingSnapshotTolerance = 5;

/// Sticky user selection
final userSelectedRoundProvider =
    StateProvider<({String id, bool userSelected})?>((ref) => null);

/// A round opened from an external/in-app reference. The tournament screen
/// consumes this once its scoped games list and scroll controller are ready.
final pendingRoundNavigationProvider = StateProvider<String?>((ref) => null);

/// Testable projections for the two upstream snapshots that own Games-tab
/// round cards. Keeping these seams public also prevents this provider from
/// reaching around its selected tour when the screen republishes state.
final gamesAppBarTourIdProvider = Provider.autoDispose<String?>((ref) {
  return ref.watch(
    tourDetailScreenProvider.select(
      (tourAsync) => tourAsync.valueOrNull?.aboutTourModel.id,
    ),
  );
});

final gamesAppBarGamesProvider = Provider.autoDispose
    .family<AsyncValue<List<Games>>, String>((ref, tourId) {
      return ref.watch(gamesTourProvider(tourId));
    });

/// Emits the changed round id for the selected tour. The repository also emits
/// once when the channel is ready, closing the initial HTTP/Realtime race.
final roundMetadataChangesProvider = StreamProvider.autoDispose
    .family<String, String>((ref, tourId) {
      return ownedStream(
        ref,
        ref.watch(roundRepositoryProvider).watchRoundMetadataChanges(tourId),
      );
    });

/// Auto-disposed optimized provider
final gamesAppBarProvider = StateNotifierProvider.autoDispose<
  _GamesAppBarNotifier,
  AsyncValue<GamesAppBarViewModel>
>((ref) {
  final tourId = ref.watch(gamesAppBarTourIdProvider);

  return _GamesAppBarNotifier(ref: ref, tourId: tourId);
});

class _GamesAppBarNotifier
    extends StateNotifier<AsyncValue<GamesAppBarViewModel>> {
  _GamesAppBarNotifier({required this.ref, required this.tourId})
    : _liveRounds = [],
      _roundSortMeta = {},
      super(const AsyncValue.loading()) {
    // Seed from the current value before subscribing — `ref.listen` does not
    // fire for the existing emission, so a freshly recreated notifier (e.g.
    // after a tourDetailScreenProvider republish) would otherwise compute
    // round statuses with `_liveRounds == []` and mark a currently-live
    // round as `upcoming`, hiding it from `visibleRounds`.
    final initialLiveRounds = ref.read(liveRoundsIdProvider).valueOrNull;
    if (initialLiveRounds != null && initialLiveRounds.isNotEmpty) {
      _liveRounds = List.unmodifiable(initialLiveRounds);
    }

    ref.listen<List<String>?>(
      liveRoundsIdProvider.select((a) => a.valueOrNull),
      (_, next) {
        if (next != null) _onLiveRoundsChanged(next);
      },
    );

    if (tourId != null) {
      ref.listen<AsyncValue<List<Games>>>(gamesAppBarGamesProvider(tourId!), (
        previous,
        next,
      ) {
        final games = next.valueOrNull;
        if (games == null) return;

        final signature = _roundCountSignature(games);
        if (signature == _lastRoundCountSignature) return;

        _lastRoundCountSignature = signature;
        if (isVirtualGamebaseId(tourId!)) {
          _load(showLoading: false, scrollSelection: false);
          return;
        }
        _refreshSelectionAfterGamesChange(games);
      });

      ref.listen<AsyncValue<String>>(roundMetadataChangesProvider(tourId!), (
        previous,
        next,
      ) {
        if (next.valueOrNull == null) return;
        _scheduleRoundMetadataReload();
      });

      ref.listen<KnockoutTournamentState>(
        knockoutTournamentStateProvider(tourId!),
        (previous, next) {
          if (previous == null) return;
          // Reload when knockout state changes OR when games transition from
          // empty to non-empty. This fixes a race condition where stage
          // extraction runs before games are loaded, causing all games to be
          // aggregated into a single round instead of proper stages.
          final gamesWereEmpty = previous.allGames.isEmpty;
          final gamesNowAvailable = next.allGames.isNotEmpty;
          if (previous.isKnockout != next.isKnockout ||
              previous.stageName != next.stageName ||
              (gamesWereEmpty && gamesNowAvailable)) {
            _load();
          }
        },
      );
    }

    _load();
  }

  final Ref ref;

  final String? tourId;
  List<String> _liveRounds;
  final Map<String, _RoundSortMeta> _roundSortMeta;
  List<GamesAppBarModel> _knownRoundModels = const <GamesAppBarModel>[];
  final Map<String, int> _roundMissingSnapshotCounts = <String, int>{};
  String? _lastRoundCountSignature;
  bool _selectionRefreshScheduled = false;
  bool _roundMetadataReloadInFlight = false;
  bool _roundMetadataReloadPending = false;
  Timer? _roundMetadataRetryTimer;
  Duration _roundMetadataRetryDelay = const Duration(seconds: 2);
  final Set<String> _checkedUnknownLiveRoundIds = <String>{};
  Timer? _unknownGameRoundsRetryTimer;
  Set<String> _pendingUnknownGameRoundIds = const <String>{};
  int _unknownGameRoundsRetryGeneration = 0;

  void _scheduleRoundMetadataReload() {
    _roundMetadataRetryTimer?.cancel();
    _roundMetadataRetryTimer = null;
    _roundMetadataReloadPending = true;
    if (_roundMetadataReloadInFlight) return;
    unawaited(_drainRoundMetadataReloads());
  }

  Future<void> _drainRoundMetadataReloads() async {
    _roundMetadataReloadInFlight = true;
    try {
      while (mounted && _roundMetadataReloadPending) {
        _roundMetadataReloadPending = false;
        final loaded = await _load(showLoading: false, scrollSelection: false);
        if (!mounted) return;
        if (loaded) _roundMetadataRetryDelay = const Duration(seconds: 2);
        _roundMetadataRetryTimer?.cancel();
        _roundMetadataRetryTimer = null;
        // Duplicate ingestion events no longer provide accidental retries.
        // Retry failed reads and finish the existing bounded deletion check.
        if (!loaded || _roundMissingSnapshotCounts.values.any((n) => n > 0)) {
          _roundMetadataRetryTimer = Timer(
            _roundMetadataRetryDelay,
            _scheduleRoundMetadataReload,
          );
          if (!loaded) {
            _roundMetadataRetryDelay = Duration(
              seconds: (_roundMetadataRetryDelay.inSeconds * 2).clamp(2, 30),
            );
          }
        }
      }
    } finally {
      _roundMetadataReloadInFlight = false;
    }
  }

  Future<void> _maybeReloadForUnknownLiveRounds(
    List<String> liveRoundIds,
  ) async {
    final currentTourId = tourId;
    if (currentTourId == null || isVirtualGamebaseId(currentTourId)) return;

    // _roundSortMeta holds every real round id fetched by _load; ids outside
    // it are either other tours' rounds or rounds added after our last load.
    // Check each id only once — getRoundsByIds resolves which case it is.
    final unknownIds = <String>[];
    for (final id in liveRoundIds) {
      if (_roundSortMeta.containsKey(id)) continue;
      if (_checkedUnknownLiveRoundIds.add(id)) {
        unknownIds.add(id);
      }
    }
    if (unknownIds.isEmpty) return;

    try {
      final rounds = await ref
          .read(roundRepositoryProvider)
          .getRoundsByIds(unknownIds);
      if (!mounted) return;
      final tourDetail = ref.read(tourDetailScreenProvider).valueOrNull;
      final knownTourIds =
          tourDetail?.tours.map((tour) => tour.tour.id) ?? const <String>[];
      final representedTourIds = representedTournamentIdsForDisplayRounds(
        rounds:
            state.valueOrNull?.gamesAppBarModels ?? const <GamesAppBarModel>[],
        selectedTourId: currentTourId,
        knownTourIds: knownTourIds,
      );
      final currentTour =
          tourDetail?.tours
              .where((tour) => tour.tour.id == currentTourId)
              .firstOrNull
              ?.tour;
      if (currentTour != null) {
        representedTourIds.addAll(
          filterKnockoutSiblingTours(
            selectedTour: currentTour,
            siblingTours: tourDetail!.tours.map((tour) => tour.tour),
          ).map((tour) => tour.id),
        );
      }
      if (rounds.any((round) => representedTourIds.contains(round.tourId))) {
        await _load(showLoading: false, scrollSelection: false);
        _invalidateRoundMetadataEvidence();
      }
    } catch (_) {
      // The games safety-net poll (unknown roundId on incoming games) remains
      // the fallback path for surfacing new rounds.
    }
  }

  Future<void> refresh() async {
    await _load();
    _invalidateRoundMetadataEvidence();
  }

  void select(GamesAppBarModel model) {
    // For multi-stage knockouts, dropdown selection should just scroll to that stage
    // NOT navigate to a different tour (all stages are already in the listview)
    // This matches the behavior of regular and group events

    print('🔵 select() called with round: ${model.name} (${model.id})');

    final current = state.valueOrNull;
    if (current == null) {
      print('❌ select() - current state is null, returning early');
      return;
    }

    final counts = _buildRoundGameCounts();
    var targetModel = model;

    // Never allow selecting a round with zero games.
    if (!_hasGames(targetModel.id, counts)) {
      final fallback = _selectAutoRound(current.gamesAppBarModels, counts);
      if (fallback == null) {
        print(
          '⚠️ select() - no selectable non-empty rounds, ignoring selection',
        );
        return;
      }
      print(
        '⚠️ select() - requested empty round (${targetModel.id}), redirecting to ${fallback.id}',
      );
      targetModel = fallback;
    }

    ref.read(userSelectedRoundProvider.notifier).state = (
      id: targetModel.id,
      userSelected: true,
    );

    // The container's read: the filter depends on this provider, and in debug
    // builds Riverpod refuses a provider that reads what depends on it.
    pickRoundUnderWatch(ref.container.read, targetModel.id);
    print('🔵 select() - calling _scrollToRound');
    _scrollToRound(targetModel.id);

    state = AsyncValue.data(
      GamesAppBarViewModel(
        gamesAppBarModels: current.gamesAppBarModels,
        selectedId: targetModel.id,
        userSelectedId: true,
      ),
    );
  }

  void selectSilently(GamesAppBarModel model) {
    final current = state.valueOrNull;
    if (current == null) return;

    state = AsyncValue.data(
      GamesAppBarViewModel(
        gamesAppBarModels: current.gamesAppBarModels,
        selectedId: model.id,
        userSelectedId: false,
      ),
    );
  }

  /// Public method to calculate round index (for use from widget context)
  int calculateRoundIndex(String roundId) {
    return _calculateRoundHeaderIndex(roundId);
  }

  /// Get list of visible round IDs using the same filtering logic as games_tour_content_body.dart
  /// This is used by collapse/expand all buttons to only affect visible rounds
  List<String> getVisibleRoundIds() {
    final scopeId = resolveGamesTourScrollScope(ref);
    return ref.read(gamesTourScrollProvider(scopeId).notifier).visibleRoundIds;
  }

  /// Get match keys for knockout sections that are currently visible in the list.
  /// Collapse/expand actions should follow the sections the user can currently see.
  List<String> getVisibleMatchKeys([Iterable<String>? visibleRoundIds]) {
    final knockoutState =
        tourId != null
            ? ref.read(knockoutTournamentStateProvider(tourId!))
            : const KnockoutTournamentState.empty();

    // We only care about match keys if it's a knockout tournament
    if (!knockoutState.isKnockout) {
      return [];
    }

    final targetRoundIds = (visibleRoundIds ?? getVisibleRoundIds()).toSet();
    if (targetRoundIds.isEmpty) return [];

    final matchKeys = <String>[];
    final gamesData = ref.read(gamesTourScreenProvider).valueOrNull;
    final allGames = gamesData?.gamesTourModels ?? [];
    final roundModels = state.valueOrNull?.gamesAppBarModels ?? const [];
    final knownTourIds =
        ref
            .read(tourDetailScreenProvider)
            .valueOrNull
            ?.tours
            .map((tour) => tour.tour.id) ??
        const <String>[];

    for (final roundId in targetRoundIds) {
      if (!_isKnockoutRound(roundId)) {
        continue;
      }

      List<GamesTourModel> roundGames;
      if (roundId.startsWith('$kKnockoutStagePrefix-')) {
        final round =
            roundModels.where((model) => model.id == roundId).firstOrNull;
        if (round == null || tourId == null) continue;
        roundGames = itemsForTournamentDisplayRound<GamesTourModel>(
          round: round,
          selectedTourId: tourId!,
          knownTourIds: knownTourIds,
          selectedTourItems: allGames,
          sourceRoundIdOf: (game) => game.roundId,
          siblingTourItems:
              (stageTourId) =>
                  ref
                      .read(knockoutTournamentStateProvider(stageTourId))
                      .allGames,
        );
      } else if (roundId.toLowerCase().startsWith('knockout-round-')) {
        roundGames = allGames;
      } else {
        roundGames = allGames.where((g) => g.roundId == roundId).toList();
      }

      if (roundGames.isEmpty) continue;

      final matches = KnockoutMatchDetector.groupByMatches(roundGames);
      matchKeys.addAll(matches.keys);
    }

    return matchKeys;
  }

  /// Get all rounds that currently have games in the Games tab dataset.
  /// This is used by the menu actions so "Expand all" / "Collapse all"
  /// always affect the full list dataset, not only the currently visible slice.
  List<String> getAllRoundIdsWithGames() {
    final vm = state.valueOrNull;
    final allRounds = vm?.gamesAppBarModels ?? [];
    if (allRounds.isEmpty) return [];

    final gamesByRound = _buildRoundGameCounts();

    return allRounds
        .where((round) => (gamesByRound[round.id] ?? 0) > 0)
        .map((round) => round.id)
        .toList(growable: false);
  }

  Future<void> _scrollToRound(String roundId) async {
    final scopeId = resolveGamesTourScrollScope(ref);
    print('🔵 _scrollToRound - scopeId: $scopeId');

    // Retry with increasing delays to handle category switches where games
    // haven't loaded yet. Re-compute the index each attempt since game data
    // may arrive between retries.
    const maxAttempts = 10;
    const retryDelays = [50, 100, 150, 200, 300, 400, 500, 600, 800, 1000];

    for (int attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0) {
        await Future.delayed(Duration(milliseconds: retryDelays[attempt]));
        // Closed meanwhile, or another round was picked.
        if (!mounted) return;
        final picked = ref.read(userSelectedRoundProvider);
        if (picked != null && picked.userSelected && picked.id != roundId) {
          return;
        }
      }

      final scrollProvider = ref.read(
        gamesTourScrollProvider(scopeId).notifier,
      );
      final controller = scrollProvider.state;
      final itemIndex = _calculateRoundHeaderIndex(roundId);

      print(
        '🎯 Scroll attempt ${attempt + 1}: roundId=$roundId, index=$itemIndex, attached=${controller.isAttached}',
      );

      if (itemIndex < 0) {
        // Games not loaded yet or round not found — retry
        print('⏳ _scrollToRound - index < 0, retrying...');
        continue;
      }

      if (!controller.isAttached) {
        // Controller not ready — retry
        print('⏳ _scrollToRound - controller not attached, retrying...');
        continue;
      }

      // Ready to scroll
      scrollProvider.startProgrammaticScroll(targetRoundId: roundId);

      // Small delay to ensure layout is stable
      await Future.delayed(const Duration(milliseconds: 50));

      if (controller.isAttached) {
        try {
          print('🎯 Executing jumpTo(index: $itemIndex)');
          controller.jumpTo(index: itemIndex, alignment: 0.0);
          print('✅ jumpTo completed successfully');
        } catch (e) {
          print('⚠️ jumpTo failed: $e, trying scrollTo...');
          try {
            controller.scrollTo(
              index: itemIndex,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              alignment: 0.0,
            );
          } catch (e2) {
            print('❌ scrollTo also failed: $e2');
          }
        }
      }

      scrollProvider.endProgrammaticScroll();
      return; // Success — exit retry loop
    }

    print(
      '❌ _scrollToRound - gave up after $maxAttempts attempts for roundId=$roundId',
    );
  }

  /// Extract round number from round name (e.g., "Round 9" -> 9, "round7" -> 7)
  int? _extractRoundNumber(String roundName) {
    return _parseRoundNumber(roundName);
  }

  /// Extract game number from round name (e.g., "Round 6 - Game 2" -> 2)
  int? _extractGameNumber(String roundName) {
    return _parseGameNumber(roundName);
  }

  /// Helper to check if a round ID indicates a knockout format
  bool _isKnockoutRound(String roundId) {
    final id = roundId.toLowerCase();
    return id.startsWith('$kKnockoutStagePrefix-') ||
        id.startsWith('knockout-round-');
  }

  int _calculateRoundHeaderIndex(String roundId) {
    final scopeId = resolveGamesTourScrollScope(ref);
    return ref
        .read(gamesTourScrollProvider(scopeId).notifier)
        .roundHeaderIndex(roundId);
  }

  Future<bool> _load({
    bool showLoading = true,
    bool scrollSelection = false,
  }) async {
    final visibleState = state.valueOrNull;
    if (tourId == null) {
      if (showLoading && visibleState == null) {
        state = const AsyncValue.loading();
      }
      return true;
    }

    // Reloads must never hide an already-published round snapshot. This also
    // keeps pull-to-refresh from replacing valid cards with a loading frame.
    if (showLoading && visibleState == null) {
      state = const AsyncValue.loading();
    }
    try {
      if (isVirtualGamebaseId(tourId!)) {
        final gamesAsync = ref.read(gamesAppBarGamesProvider(tourId!));
        final games = gamesAsync.valueOrNull;
        if (gamesAsync.isLoading || games == null) {
          if (showLoading) state = const AsyncValue.loading();
          return true;
        }

        _roundSortMeta.clear();
        final models = buildGameDerivedRoundModels(games);
        if (models.isEmpty) {
          _knownRoundModels = const <GamesAppBarModel>[];
          _roundMissingSnapshotCounts.clear();
          state = const AsyncValue.data(
            GamesAppBarViewModel(
              gamesAppBarModels: [],
              selectedId: '',
              userSelectedId: false,
            ),
          );
          return true;
        }

        _sortRounds(models);
        _roundMissingSnapshotCounts.clear();
        _knownRoundModels = List<GamesAppBarModel>.unmodifiable(models);
        await _applySelectionFrom(
          models,
          tourId!,
          scrollSelection: scrollSelection,
        );
        return true;
      }

      final repo = ref.read(roundRepositoryProvider);
      final rounds = await repo.getRoundsByTourId(tourId!);
      if (!mounted) return true;
      final games = gamesTourProvider(tourId!);
      if (ref.exists(games)) ref.read(games.notifier).noteRounds(rounds);

      _roundSortMeta.addEntries(
        rounds.map(
          (round) => MapEntry(round.id, _RoundSortMeta.fromRound(round)),
        ),
      );

      final models =
          rounds
              .map((r) => GamesAppBarModel.fromRound(r, _liveRounds))
              .toList();

      // Check if this is a knockout tournament and group sub-rounds
      final incomingModels = await _processKnockoutRoundsIfNeeded(
        models,
        sourceRounds: rounds,
      );
      if (!mounted) return true;
      var processedModels = mergePublishedRoundModels(
        previous: _knownRoundModels,
        incoming: incomingModels,
        liveRoundIds: _liveRounds,
        missingSnapshotCounts: _roundMissingSnapshotCounts,
      );
      processedModels = fillMissingRoundStartsFromGames(
        processedModels,
        ref.read(gamesAppBarGamesProvider(tourId!)).valueOrNull ??
            const <Games>[],
      );

      final previouslyRepresentedIds = <String>{
        for (final model in _knownRoundModels) model.id,
        for (final model in _knownRoundModels) ...model.sourceRoundIds,
      };
      final retainedRepresentedIds = <String>{
        for (final model in processedModels) model.id,
        for (final model in processedModels) ...model.sourceRoundIds,
      };
      for (final prunedId in previouslyRepresentedIds.difference(
        retainedRepresentedIds,
      )) {
        // A bounded prune must also retire its discovery evidence. If that
        // source id becomes live again later, it will be treated as unknown
        // and trigger a fresh metadata load instead of being silently skipped.
        _roundSortMeta.remove(prunedId);
        _checkedUnknownLiveRoundIds.remove(prunedId);
      }

      _sortRounds(processedModels);
      _knownRoundModels = List<GamesAppBarModel>.unmodifiable(processedModels);

      await _applySelectionFrom(
        processedModels,
        tourId!,
        scrollSelection: scrollSelection,
      );
      return true;
    } catch (e, st) {
      if (!mounted) return true;
      if (visibleState == null) {
        state = AsyncValue.error(e, st);
      } else {
        debugPrint(
          'GamesAppBarNotifier: Keeping visible round metadata after '
          'refresh error: $e',
        );
      }
      return false;
    }
  }

  /// Process knockout tournament rounds: group sub-rounds into logical tournament rounds
  /// For knockout tournaments, check if we're in a group event with multiple stages.
  /// If so, create separate dropdown items for each stage (Round 1, Round 2, etc.).
  /// Otherwise, aggregate all sub-rounds (game-1, game-2, tiebreak-*) into a single item.
  Future<List<GamesAppBarModel>> _processKnockoutRoundsIfNeeded(
    List<GamesAppBarModel> models, {
    required List<Round> sourceRounds,
  }) async {
    final knockoutState =
        tourId != null
            ? ref.read(knockoutTournamentStateProvider(tourId!))
            : const KnockoutTournamentState.empty();

    if (!knockoutState.isKnockout) return models;

    // Check if we're in a group event with multiple tours (stages)
    final tourDetail = ref.read(tourDetailScreenProvider).valueOrNull;
    final allTours = tourDetail?.tours ?? [];

    print('🔍 Total tours in tourDetail: ${allTours.length}');
    for (final t in allTours) {
      print(
        '    - ${t.tour.name} (ID: ${t.tour.id}, groupBroadcastId: ${t.tour.groupBroadcastId})',
      );
    }

    // If there are multiple tours with the same group_broadcast_id, treat each as a stage
    final currentTour =
        allTours.where((t) => t.tour.id == tourId).firstOrNull?.tour;
    final groupBroadcastId = currentTour?.groupBroadcastId;

    print('🔑 Current tour ID: $tourId, groupBroadcastId: $groupBroadcastId');

    if (groupBroadcastId != null && groupBroadcastId.isNotEmpty) {
      // Get all tours in this group that are knockout tournaments
      var groupTours =
          allTours
              .where((t) => t.tour.groupBroadcastId == groupBroadcastId)
              .toList();

      // One broadcast can contain parallel knockout lanes (for example Men
      // and Women). Reuse the same stage descriptor as the Bracket builder so
      // the Games tab never combines those independent graphs.
      if (currentTour != null) {
        final sameLaneIds =
            filterKnockoutSiblingTours(
              selectedTour: currentTour,
              siblingTours: groupTours.map((model) => model.tour),
            ).map((tour) => tour.id).toSet();
        groupTours =
            groupTours
                .where((model) => sameLaneIds.contains(model.tour.id))
                .toList();
      }

      print(
        '📊 Found ${groupTours.length} tours with groupBroadcastId: $groupBroadcastId',
      );

      if (groupTours.length > 1) {
        // Multiple stages detected - create separate dropdown items for each
        final allStageModels = <GamesAppBarModel>[];

        // Sort group tours by start date (descending - most recent first) for proper dropdown order
        groupTours.sort((a, b) {
          final aDate =
              a.tour.dates.isNotEmpty ? a.tour.dates.first : DateTime(1970);
          final bDate =
              b.tour.dates.isNotEmpty ? b.tour.dates.first : DateTime(1970);
          return bDate.compareTo(aDate); // Descending order
        });

        print(
          '🏆 Processing ${groupTours.length} tours in group broadcast (sorted by date descending)',
        );

        for (final tourModel in groupTours) {
          final tour = tourModel.tour;
          print('  📋 Tour: ${tour.name} (ID: ${tour.id})');

          // Get rounds for this specific tour first
          final repo = ref.read(roundRepositoryProvider);
          final stageRounds = await repo.getRoundsByTourId(tour.id);
          final stageRoundModels =
              stageRounds
                  .map((r) => GamesAppBarModel.fromRound(r, _liveRounds))
                  .toList();

          // Check if this tour is knockout format
          final stageKnockoutState = ref.read(
            knockoutTournamentStateProvider(tour.id),
          );

          if (!shouldIncludeNamedKnockoutStageTour(
            tour,
            detectedTeamEvent: stageKnockoutState.isTeamEvent,
          )) {
            print('    ❌ Explicit team/non-knockout stage, skipping');
            continue;
          }

          // Show ALL stages in dropdown, regardless of games (like 'about' tab does)
          final tourStatus = tourModel.roundStatus;
          print(
            '    ✓ Has ${stageRoundModels.length} rounds, ${stageKnockoutState.allGames.length} games, status: $tourStatus',
          );

          // Determine aggregated status for this stage
          RoundStatus stageStatus = tourStatus;
          if (stageRoundModels.any((m) => m.roundStatus == RoundStatus.live)) {
            stageStatus = RoundStatus.live;
          } else if (stageRoundModels.any(
            (m) => m.roundStatus == RoundStatus.ongoing,
          )) {
            stageStatus = RoundStatus.ongoing;
          } else if (stageRoundModels.isNotEmpty &&
              stageRoundModels.every(
                (m) => m.roundStatus == RoundStatus.completed,
              )) {
            stageStatus = RoundStatus.completed;
          } else if (stageRoundModels.isNotEmpty &&
              stageRoundModels.every(
                (m) => m.roundStatus == RoundStatus.upcoming,
              )) {
            stageStatus = RoundStatus.upcoming;
          }

          // Use the freshest date available to describe this stage (round or tour level)
          final stageStartsAt = _resolveStageStartDate(
            tour: tour,
            stageRoundModels: stageRoundModels,
            gameRoundIds:
                stageKnockoutState.allGames
                    .map((game) => game.roundId)
                    .toSet(),
          );

          // Show only the logical stage name. Parallel lane labels (Men,
          // Women, Open) belong to the category selector, not every round row.
          final stageName =
              parseKnockoutTourStageDescriptor(tour.name).stage?.label ??
              (tour.name.contains('|')
                  ? tour.name.split('|').last.trim()
                  : tour.name);

          print(
            '    ✅ Created stage: "$stageName" (status: $stageStatus, games: ${stageKnockoutState.allGames.length})',
          );

          final stageId = '$kKnockoutStagePrefix-${tour.id}';

          // Add metadata for this synthetic stage ID to enable proper sorting
          _roundSortMeta[stageId] = _RoundSortMeta(
            slug: tour.slug,
            createdAt: tour.createdAt,
            startsAt: stageStartsAt,
            roundNumber: _parseRoundNumber(stageName),
            gameNumber: null,
          );

          allStageModels.add(
            GamesAppBarModel(
              id: stageId,
              name: stageName,
              startsAt: stageStartsAt,
              roundStatus: stageStatus,
              sourceRoundIds:
                  stageRoundModels.map((round) => round.id).toList(),
            ),
          );
        }

        print('🎯 Total stages created: ${allStageModels.length}');
        for (final stage in allStageModels) {
          print('   - ${stage.name} (${stage.roundStatus})');
        }

        // Return all stages - dropdown shows all, listview shows current
        // When user selects different stage, navigation happens via select() method
        if (allStageModels.isNotEmpty) {
          return allStageModels;
        }
      }
    }

    // No sibling stage was discoverable and this tour has no published
    // rounds. A genuinely empty single-tour knockout has no Games-tab row yet.
    if (models.isEmpty && sourceRounds.isEmpty) {
      return const <GamesAppBarModel>[];
    }

    // Single-tour knockout: derive logical stages from every published source
    // round, not only rounds that already have games. This keeps scheduled
    // future stages visible and lets one resolved stage retain its precise
    // label (for example Round 3.1 + Round 3.2 -> Round 3).
    final allGames = knockoutState.allGames;
    final logicalStageGroups = groupSingleTourKnockoutSourceRounds(
      sourceRounds: sourceRounds,
      roundModels: models,
      gameRoundIds: allGames.map((game) => game.roundId),
      tourName: currentTour?.name,
    );

    if (logicalStageGroups.isNotEmpty) {
      print(
        '📋 Extracted ${logicalStageGroups.length} logical knockout stages: '
        '${logicalStageGroups.map((group) => group.stage.label).toList()}',
      );
      final stageRows = buildSingleTourKnockoutStageRows(
        logicalStageGroups,
        tourId: tourId ?? 'stage',
      );
      for (final row in stageRows) {
        _roundSortMeta[row.model.id] = _RoundSortMeta(
          slug: row.stageKey,
          createdAt: row.createdAt,
          startsAt: row.model.startsAt,
          roundNumber: _parseRoundNumber(row.model.name),
          gameNumber: null,
        );
      }
      return [for (final row in stageRows) row.model];
    }

    // Ultimate fallback: aggregate all rounds into one
    final roundName =
        knockoutState.stageName ??
        ref.read(tourDetailScreenProvider).value?.aboutTourModel.name ??
        'Round';

    // Determine the aggregated round status
    RoundStatus roundStatus = RoundStatus.ongoing;
    if (models.any((m) => m.roundStatus == RoundStatus.live)) {
      roundStatus = RoundStatus.live;
    } else if (models.any((m) => m.roundStatus == RoundStatus.ongoing)) {
      roundStatus = RoundStatus.ongoing;
    } else if (models.every((m) => m.roundStatus == RoundStatus.completed)) {
      roundStatus = RoundStatus.completed;
    } else if (models.every((m) => m.roundStatus == RoundStatus.upcoming)) {
      roundStatus = RoundStatus.upcoming;
    }

    // Use the latest event datetime across all sub-rounds.
    final startsAt = models
        .map((m) => m.startsAt)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (latest, date) {
          if (latest == null) return date;
          return date.isAfter(latest) ? date : latest;
        });

    // Get created date from latest sub-round
    final createdAt =
        models
            .map((m) => _roundSortMeta[m.id]?.createdAt)
            .whereType<DateTime>()
            .fold<DateTime?>(null, (latest, date) {
              if (latest == null) return date;
              return date.isAfter(latest) ? date : latest;
            }) ??
        DateTime.now();

    final logicalRoundId = '$kKnockoutStagePrefix-${tourId ?? 'stage'}';

    // Add metadata for this synthetic single-stage ID to enable proper sorting
    _roundSortMeta[logicalRoundId] = _RoundSortMeta(
      slug:
          models.firstOrNull != null
              ? _roundSortMeta[models.first.id]?.slug ?? ''
              : '',
      createdAt: createdAt,
      startsAt: startsAt,
      roundNumber: _parseRoundNumber(roundName),
      gameNumber: null,
    );

    // Create a single logical tournament round from all sub-rounds
    final logicalRound = GamesAppBarModel(
      id: logicalRoundId,
      name: roundName,
      startsAt: startsAt,
      roundStatus: roundStatus,
      sourceRoundIds:
          models.expand((round) => round.sourceRoundIds).toSet().toList(),
    );

    return [logicalRound];
  }

  /// Format stage name from slug part (e.g., "round-1" -> "Round 1", "quarterfinals" -> "Quarterfinals")
  String _formatStageName(String stagePart) {
    final lower = stagePart.toLowerCase().trim();

    // Handle common stage patterns
    if (lower.startsWith('round-')) {
      final num = lower.replaceAll('round-', '');
      return 'Round $num';
    }
    if (lower == 'quarterfinals' || lower == 'quarterfinal') {
      return 'Quarterfinals';
    }
    if (lower == 'semifinals' || lower == 'semifinal') {
      return 'Semifinals';
    }
    if (lower == 'finals' || lower == 'final') {
      return 'Finals';
    }

    // Default: capitalize each word
    return stagePart
        .split(RegExp(r'[-_\s]'))
        .where((s) => s.isNotEmpty)
        .map((s) => s[0].toUpperCase() + s.substring(1))
        .join(' ');
  }

  Map<String, int> _buildRoundGameCounts([
    List<GamesAppBarModel>? loadedModels,
  ]) {
    final isKnockout =
        tourId != null
            ? ref.read(knockoutTournamentStateProvider(tourId!)).isKnockout
            : false;

    if (isKnockout) {
      final models =
          loadedModels ??
          state.valueOrNull?.gamesAppBarModels ??
          const <GamesAppBarModel>[];
      final games =
          ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
          const <GamesTourModel>[];
      final knownTourIds =
          ref
              .read(tourDetailScreenProvider)
              .valueOrNull
              ?.tours
              .map((tour) => tour.tour.id) ??
          const <String>[];
      return <String, int>{
        for (final model in models)
          model.id:
              itemsForTournamentDisplayRound<GamesTourModel>(
                round: model,
                selectedTourId: tourId!,
                knownTourIds: knownTourIds,
                selectedTourItems: games,
                sourceRoundIdOf: (game) => game.roundId,
                siblingTourItems:
                    (stageTourId) =>
                        ref
                            .read(knockoutTournamentStateProvider(stageTourId))
                            .allGames,
              ).length,
      };
    } else {
      // Regular tournaments - count by actual round ID
      final rawGames =
          tourId == null
              ? null
              : ref.read(gamesAppBarGamesProvider(tourId!)).value;
      if (rawGames != null) {
        final counts = <String, int>{};
        for (final game in rawGames) {
          counts.update(game.roundId, (value) => value + 1, ifAbsent: () => 1);
        }
        return counts;
      }

      final games =
          ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
          const <GamesTourModel>[];

      final counts = <String, int>{};
      for (final game in games) {
        counts.update(game.roundId, (value) => value + 1, ifAbsent: () => 1);
      }
      return counts;
    }
  }

  /// Per round: whether every board is decided, and whether any board has
  /// moved or been decided. Published pairings alone are not play, so a round
  /// that holds only pairings stays the next round (see
  /// [pickUpcomingRoundForPromotion]) whatever its date says.
  _RoundProgress _buildRoundProgress(List<GamesAppBarModel> loadedModels) {
    final boardStates = _buildRoundBoardStates(loadedModels);
    return (
      completion: <String, bool>{
        for (final entry in boardStates.entries)
          entry.key:
              entry.value.isNotEmpty &&
              entry.value.every((board) => board.finished),
      },
      activity: <String, bool>{
        for (final entry in boardStates.entries)
          entry.key: entry.value.any((board) => board.finished || board.moved),
      },
    );
  }

  Map<String, List<_RoundBoardState>> _buildRoundBoardStates(
    List<GamesAppBarModel> loadedModels,
  ) {
    final isKnockout =
        tourId != null
            ? ref.read(knockoutTournamentStateProvider(tourId!)).isKnockout
            : false;

    if (isKnockout && tourId != null) {
      final games =
          ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
          const <GamesTourModel>[];
      final knownTourIds =
          ref
              .read(tourDetailScreenProvider)
              .valueOrNull
              ?.tours
              .map((tour) => tour.tour.id) ??
          const <String>[];
      return <String, List<_RoundBoardState>>{
        for (final model in loadedModels)
          model.id: [
            for (final game in itemsForTournamentDisplayRound<GamesTourModel>(
              round: model,
              selectedTourId: tourId!,
              knownTourIds: knownTourIds,
              selectedTourItems: games,
              sourceRoundIdOf: (game) => game.roundId,
              siblingTourItems:
                  (stageTourId) =>
                      ref
                          .read(knockoutTournamentStateProvider(stageTourId))
                          .allGames,
            ))
              _RoundBoardState.of(game.gameStatus, game.lastMove),
          ],
      };
    }

    final rawGames =
        tourId == null
            ? null
            : ref.read(gamesAppBarGamesProvider(tourId!)).valueOrNull;
    if (rawGames != null) {
      return <String, List<_RoundBoardState>>{
        for (final model in loadedModels)
          model.id: [
            for (final game in rawGames)
              if (model.sourceRoundIds.contains(game.roundId))
                _RoundBoardState.of(
                  GameStatus.fromString(game.status),
                  game.lastMove,
                ),
          ],
      };
    }

    final games =
        ref.read(gamesTourScreenProvider).valueOrNull?.gamesTourModels ??
        const <GamesTourModel>[];
    return <String, List<_RoundBoardState>>{
      for (final model in loadedModels)
        model.id: [
          for (final game in games)
            if (model.sourceRoundIds.contains(game.roundId))
              _RoundBoardState.of(game.gameStatus, game.lastMove),
        ],
    };
  }

  bool _hasGames(String roundId, Map<String, int> counts) =>
      (counts[roundId] ?? 0) > 0;

  GamesAppBarModel? _pickRoundModelByStatus(
    List<GamesAppBarModel> models,
    Map<String, int> counts,
    RoundStatus status,
  ) {
    final candidates =
        models
            .where((m) => m.roundStatus == status && _hasGames(m.id, counts))
            .toList();
    if (candidates.isEmpty) return null;

    final bool ascending = status == RoundStatus.upcoming;
    candidates.sort((a, b) => _compareByStart(a, b, ascending));
    return candidates.first;
  }

  int _compareByStart(GamesAppBarModel a, GamesAppBarModel b, bool ascending) =>
      compareRoundsByStart(
        a,
        b,
        ascending: ascending,
        resolveDate: _roundEventDateTime,
      );

  DateTime? _roundEventDateTime(GamesAppBarModel model) {
    final meta = _roundSortMeta[model.id];
    return meta?.startsAt ?? model.startsAt ?? meta?.createdAt;
  }

  /// [roundEventDate] for this event's rows: a stray round the feed added
  /// with no start and no boards must not read as started when it was
  /// created and sit above the round being played (Turkish Championship 2026,
  /// "Tiebreak 1 | Game 2").
  RoundDateResolver _eventDateResolver(Map<String, int> counts) {
    return (model) {
      final meta = _roundSortMeta[model.id];
      return roundEventDate(
        model,
        metaStartsAt: meta?.startsAt,
        createdAt: meta?.createdAt,
        hasGames: _hasGames(model.id, counts),
      );
    };
  }

  bool _hasConfiguredStartTime(GamesAppBarModel model) {
    final meta = _roundSortMeta[model.id];
    return meta?.startsAt != null || model.startsAt != null;
  }

  GamesAppBarModel? _selectAutoRound(
    List<GamesAppBarModel> models,
    Map<String, int> counts,
  ) {
    final progress = _buildRoundProgress(models);
    return pickPreferredRoundForSelection(
      models,
      resolveDate: _eventDateResolver(counts),
      hasGames: (model) => _hasGames(model.id, counts),
      isRoundFullyPlayed: (model) => progress.completion[model.id] ?? false,
      hasStartedActivity: (model) => progress.activity[model.id] ?? false,
    );
  }

  void _sortRounds(List<GamesAppBarModel> models) {
    final counts = _buildRoundGameCounts(models);
    final progress = _buildRoundProgress(models);
    final sorted = sortRoundsForDisplay(
      models,
      resolveDate: _eventDateResolver(counts),
      hasGames: (model) => _hasGames(model.id, counts),
      isRoundFullyPlayed: (model) => progress.completion[model.id] ?? false,
      hasStartedActivity: (model) => progress.activity[model.id] ?? false,
    );
    models
      ..clear()
      ..addAll(sorted);
  }

  void _refreshSelectionAfterGamesChange(List<Games> games) {
    if (_selectionRefreshScheduled) return;
    _selectionRefreshScheduled = true;

    Future.microtask(() async {
      _selectionRefreshScheduled = false;
      if (!mounted || tourId == null) return;

      final current = state.valueOrNull;
      final unknownRoundIds = unknownGameRoundIds(
        gameRoundIds: games.map((game) => game.roundId),
        displayRounds: current?.gamesAppBarModels ?? const <GamesAppBarModel>[],
      );
      if (unknownRoundIds.isNotEmpty) {
        _startUnknownGameRoundReloads(unknownRoundIds);
      }

      if (current == null) return;
      final reordered = fillMissingRoundStartsFromGames(
        current.gamesAppBarModels,
        games,
      );
      _sortRounds(reordered);
      final sticky = ref.read(userSelectedRoundProvider);
      final stickyId = sticky?.id;
      final counts = _buildRoundGameCounts(reordered);
      final autoSelected = _selectAutoRound(reordered, counts);
      final stickyIsValid =
          sticky?.userSelected == true &&
          stickyId != null &&
          reordered.any((round) => round.id == stickyId) &&
          _hasGames(stickyId, counts);
      final nextSelectedId =
          stickyIsValid ? stickyId : autoSelected?.id ?? current.selectedId;
      state = AsyncValue.data(
        GamesAppBarViewModel(
          gamesAppBarModels: reordered,
          selectedId: nextSelectedId,
          userSelectedId: stickyIsValid,
        ),
      );
    });
  }

  void _startUnknownGameRoundReloads(Set<String> unknownRoundIds) {
    if (setEquals(_pendingUnknownGameRoundIds, unknownRoundIds) &&
        _unknownGameRoundsRetryTimer?.isActive == true) {
      return;
    }
    _pendingUnknownGameRoundIds = Set<String>.unmodifiable(unknownRoundIds);
    _unknownGameRoundsRetryTimer?.cancel();
    final generation = ++_unknownGameRoundsRetryGeneration;
    unawaited(_reloadUnknownGameRounds(generation, 0));
  }

  Future<void> _reloadUnknownGameRounds(int generation, int attempt) async {
    if (!mounted || generation != _unknownGameRoundsRetryGeneration) return;
    await _load(showLoading: false, scrollSelection: false);
    if (!mounted || generation != _unknownGameRoundsRetryGeneration) return;

    final remaining = unknownGameRoundIds(
      gameRoundIds: _pendingUnknownGameRoundIds,
      displayRounds:
          state.valueOrNull?.gamesAppBarModels ?? const <GamesAppBarModel>[],
    );
    if (remaining.isEmpty || attempt >= kUnknownGameRoundMaxRetries) {
      if (remaining.isEmpty) {
        _invalidateRoundMetadataEvidence();
      }
      _pendingUnknownGameRoundIds = const <String>{};
      _unknownGameRoundsRetryTimer = null;
      return;
    }

    _pendingUnknownGameRoundIds = Set<String>.unmodifiable(remaining);
    _unknownGameRoundsRetryTimer = Timer(
      unknownGameRoundRetryDelay(attempt),
      () => unawaited(_reloadUnknownGameRounds(generation, attempt + 1)),
    );
  }

  void _invalidateRoundMetadataEvidence() {
    final currentTourId = tourId;
    if (currentTourId == null || currentTourId.isEmpty) return;
    final request = resolveKnockoutRoundMetadataRequest(
      tourDetail: ref.read(tourDetailScreenProvider).valueOrNull,
      tourId: currentTourId,
    );
    ref.invalidate(knockoutRoundMetadataEvidenceProvider(request));
  }

  /// Recompute statuses on live-rounds change, update selection only if the user
  /// hasn’t made a sticky pick.
  ///
  /// **Transient-empty guard:** `settings` is in the realtime publication, so
  /// reconnect snapshots and momentary empty re-emits can arrive. Treating
  /// empty-after-non-empty as "no rounds are live" would flip every live
  /// round out and back. Drop empty-after-non-empty unless backend
  /// corroborates emptiness on a subsequent emission.
  /// See docs/superpowers/specs/2026-05-29-realtime-live-games-implementation-plan.md
  /// change #3.
  void _onLiveRoundsChanged(List<String> newLive) {
    if (newLive.isEmpty && _liveRounds.isNotEmpty) {
      return;
    }
    if (setEquals(_liveRounds.toSet(), newLive.toSet())) {
      return;
    }
    _liveRounds = List.unmodifiable(newLive);

    // A live round we've never fetched may be a round that was created after
    // this notifier loaded (its games may not exist yet, so the games-change
    // listener can't catch it either). Check whether it belongs to this tour
    // and reload the round list if so.
    unawaited(_maybeReloadForUnknownLiveRounds(newLive));

    final current = state.valueOrNull;
    if (current == null) return;

    final updated =
        current.gamesAppBarModels
            .map(
              (m) => GamesAppBarModel(
                id: m.id,
                name: m.name,
                startsAt: m.startsAt,
                roundStatus: roundStatusForLiveSourceRounds(
                  model: m,
                  liveRoundIds: _liveRounds,
                ),
                sourceRoundIds: m.sourceRoundIds,
              ),
            )
            .toList();

    _sortRounds(updated);
    final liveIds = _liveRounds.toSet();
    for (final model in updated) {
      if (model.sourceRoundIds.any(liveIds.contains)) {
        _roundMissingSnapshotCounts[model.id] = 0;
      }
    }
    // Keep the monotonic snapshot cache in lockstep with the state shown to
    // the user. Otherwise the next metadata fetch can resurrect stale status
    // values even though the live-id stream already advanced to a new round.
    _knownRoundModels = List<GamesAppBarModel>.unmodifiable(updated);

    final sticky = ref.read(userSelectedRoundProvider);
    final counts = _buildRoundGameCounts(updated);
    final nextSelected = selectRoundIdAfterLiveRoundsChanged(
      models: updated,
      currentSelectedId: current.selectedId,
      stickySelection: sticky,
      hasGames: (roundId) => _hasGames(roundId, counts),
      resolveDate: _eventDateResolver(counts),
    );
    final selectedIsSticky =
        sticky?.userSelected == true &&
        sticky?.id == nextSelected &&
        nextSelected.isNotEmpty;

    state = AsyncValue.data(
      GamesAppBarViewModel(
        gamesAppBarModels: updated,
        selectedId: nextSelected,
        userSelectedId: selectedIsSticky,
      ),
    );
  }

  Future<void> _applySelectionFrom(
    List<GamesAppBarModel> models,
    String tourId, {
    bool scrollSelection = true,
  }) async {
    // 1) Respect sticky user selection if still present
    final sticky = ref.read(userSelectedRoundProvider);
    final stickyId = sticky?.id;
    final counts = _buildRoundGameCounts(models);
    if (sticky?.userSelected == true &&
        stickyId != null &&
        models.any((m) => m.id == stickyId) &&
        _hasGames(stickyId, counts)) {
      state = AsyncValue.data(
        GamesAppBarViewModel(
          gamesAppBarModels: models,
          selectedId: stickyId,
          userSelectedId: true,
        ),
      );
      if (scrollSelection) {
        _scrollToRound(stickyId);
      }
      return;
    }

    // 2) Prefer live round first (highest priority for real-time viewing)
    final liveModel = _pickRoundModelByStatus(models, counts, RoundStatus.live);
    if (liveModel != null) {
      state = AsyncValue.data(
        GamesAppBarViewModel(
          gamesAppBarModels: models,
          selectedId: liveModel.id,
          userSelectedId: false,
        ),
      );
      if (scrollSelection) {
        _scrollToRound(liveModel.id);
      }
      return;
    }

    // The next round, once every started round is played out and its boards
    // are published, sits on top of the list; land on it whether or not the
    // rounds carry start times ("start after previous" rounds have none).
    final resolveDate = _eventDateResolver(counts);
    final allHaveStartTimes = models
        .where((m) => _hasGames(m.id, counts))
        .every((m) => resolveDate(m) != null);
    final progress = _buildRoundProgress(models);
    bool hasGames(GamesAppBarModel model) => _hasGames(model.id, counts);
    bool isRoundFullyPlayed(GamesAppBarModel model) =>
        progress.completion[model.id] ?? false;
    bool hasStartedActivity(GamesAppBarModel model) =>
        progress.activity[model.id] ?? false;
    final preconfiguredFocus =
        allHaveStartTimes
            ? pickPreferredRoundForSelection(
              models,
              resolveDate: resolveDate,
              hasGames: hasGames,
              isRoundFullyPlayed: isRoundFullyPlayed,
              hasStartedActivity: hasStartedActivity,
            )
            : pickUpcomingRoundForPromotion(
              models,
              resolveDate: resolveDate,
              hasGames: hasGames,
              isRoundFullyPlayed: isRoundFullyPlayed,
              hasStartedActivity: hasStartedActivity,
            );
    if (preconfiguredFocus != null) {
      state = AsyncValue.data(
        GamesAppBarViewModel(
          gamesAppBarModels: models,
          selectedId: preconfiguredFocus.id,
          userSelectedId: false,
        ),
      );
      if (scrollSelection) {
        _scrollToRound(preconfiguredFocus.id);
      }
      return;
    }

    // 3) Try to get the latest round by last move activity
    // This ensures consistency with For You tab which also uses latest round
    GamesAppBarModel? latestByActivityModel;
    try {
      final repo = ref.read(roundRepositoryProvider);
      final latest = await repo.getLatestRoundByLastMove(tourId);
      if (latest != null &&
          models.any((m) => m.id == latest.id) &&
          _hasGames(latest.id, counts)) {
        latestByActivityModel = models.firstWhere((m) => m.id == latest.id);
      }
    } catch (e) {}

    // 4) If we have a recent round by activity, prefer it.
    // But don't jump to upcoming rounds while there are started rounds with games.
    final hasStartedRoundsWithGames = models.any(
      (m) => m.roundStatus != RoundStatus.upcoming && _hasGames(m.id, counts),
    );
    if (latestByActivityModel != null) {
      final activityIsUpcoming =
          latestByActivityModel.roundStatus == RoundStatus.upcoming;
      if (activityIsUpcoming && hasStartedRoundsWithGames) {
        latestByActivityModel = null;
      }
    }

    if (latestByActivityModel != null) {
      state = AsyncValue.data(
        GamesAppBarViewModel(
          gamesAppBarModels: models,
          selectedId: latestByActivityModel.id,
          userSelectedId: false,
        ),
      );
      if (scrollSelection) {
        _scrollToRound(latestByActivityModel.id);
      }
      return;
    }

    // 5) Fall back to auto-select (ongoing → completed → upcoming)
    final autoModel = _selectAutoRound(models, counts);
    final fallbackId = autoModel?.id ?? '';
    state = AsyncValue.data(
      GamesAppBarViewModel(
        gamesAppBarModels: models,
        selectedId: fallbackId,
        userSelectedId: false,
      ),
    );
    if (fallbackId.isNotEmpty) {
      if (scrollSelection) {
        _scrollToRound(fallbackId);
      }
    }
  }

  @override
  void dispose() {
    _roundMetadataRetryTimer?.cancel();
    _unknownGameRoundsRetryTimer?.cancel();
    _unknownGameRoundsRetryGeneration++;
    super.dispose();
  }
}

/// Reconciles a newly fetched round page with rounds already published by this
/// notifier. Broadcast ingestion can briefly return a partial page while a new
/// round and its settings row are hydrating; absence from one response is not
/// evidence that a previously visible round was deleted. Missing rows are
/// retained for a bounded number of successful snapshots (and for as long as
/// they are still live), so a transient partial response cannot make a round
/// card blink while genuinely deleted rows do not remain forever.
@visibleForTesting
List<GamesAppBarModel> mergePublishedRoundModels({
  required Iterable<GamesAppBarModel> previous,
  required Iterable<GamesAppBarModel> incoming,
  Iterable<String> liveRoundIds = const <String>[],
  Map<String, int>? missingSnapshotCounts,
  int missingSnapshotTolerance = kPublishedRoundMissingSnapshotTolerance,
  bool snapshotIsAuthoritativelyComplete = false,
}) {
  final previousModels = previous.toList(growable: false);
  final incomingModels = incoming.toList(growable: false);
  final liveIds = liveRoundIds.toSet();

  GamesAppBarModel withCurrentStatus(GamesAppBarModel model) => model.copyWith(
    roundStatus: roundStatusForLiveSourceRounds(
      model: model,
      liveRoundIds: liveIds,
    ),
  );

  if (previousModels.isEmpty) {
    missingSnapshotCounts?.clear();
    return incomingModels.map(withCurrentStatus).toList();
  }

  bool usesSyntheticStages(Iterable<GamesAppBarModel> models) =>
      models.any((model) => model.id.startsWith('$kKnockoutStagePrefix-'));

  // Knockout detection can legitimately replace raw source-round rows with
  // synthetic stage rows. Do not retain the incompatible representation.
  if (incomingModels.isNotEmpty &&
      usesSyntheticStages(previousModels) !=
          usesSyntheticStages(incomingModels)) {
    missingSnapshotCounts?.clear();
    return incomingModels.map(withCurrentStatus).toList();
  }

  final previousById = <String, GamesAppBarModel>{
    for (final model in previousModels) model.id: model,
  };
  final incomingIds = <String>{};
  final merged = <GamesAppBarModel>[];

  for (final next in incomingModels) {
    incomingIds.add(next.id);
    missingSnapshotCounts?.remove(next.id);
    final current = previousById[next.id];
    if (current == null) {
      merged.add(withCurrentStatus(next));
      continue;
    }

    final reconciled = GamesAppBarModel(
      id: next.id,
      name: next.name.trim().isEmpty ? current.name : next.name,
      startsAt: next.startsAt ?? current.startsAt,
      roundStatus: next.roundStatus,
      sourceRoundIds: <String>{
        ...current.sourceRoundIds,
        ...next.sourceRoundIds,
      }.toList(growable: false),
    );
    // Recompute after metadata reconciliation. An incoming partial row can
    // have startsAt=null and therefore carry `upcoming`, while the cached
    // canonical startsAt proves that the same round is ongoing/live.
    merged.add(withCurrentStatus(reconciled));
  }

  for (final current in previousModels) {
    if (incomingIds.contains(current.id)) continue;

    final isStillLive = current.sourceRoundIds.any(liveIds.contains);
    if (isStillLive && !snapshotIsAuthoritativelyComplete) {
      // Do not let misses accumulated during a backend hydration gap consume
      // the post-live grace window. Once the live signal moves on, this round
      // still receives the full bounded tolerance before it can be pruned.
      if (missingSnapshotCounts != null) {
        missingSnapshotCounts[current.id] = 0;
      }
      merged.add(withCurrentStatus(current));
      continue;
    }
    final misses = (missingSnapshotCounts?[current.id] ?? 0) + 1;
    if (missingSnapshotCounts != null) {
      missingSnapshotCounts[current.id] = misses;
    }
    final shouldPrune =
        snapshotIsAuthoritativelyComplete ||
        (missingSnapshotTolerance >= 0 && misses > missingSnapshotTolerance);
    if (shouldPrune) {
      missingSnapshotCounts?.remove(current.id);
      continue;
    }
    merged.add(withCurrentStatus(current));
  }
  return merged;
}

@visibleForTesting
String selectRoundIdAfterLiveRoundsChanged({
  required List<GamesAppBarModel> models,
  required String currentSelectedId,
  required ({String id, bool userSelected})? stickySelection,
  required bool Function(String roundId) hasGames,
  required RoundDateResolver resolveDate,
}) {
  final stickyId = stickySelection?.id;
  if (stickySelection?.userSelected == true &&
      stickyId != null &&
      models.any((m) => m.id == stickyId) &&
      hasGames(stickyId)) {
    return stickyId;
  }

  final liveRounds =
      models
          .where((m) => m.roundStatus == RoundStatus.live && hasGames(m.id))
          .toList()
        ..sort((a, b) => _compareResolvedDate(a, b, false, resolveDate));
  if (liveRounds.isNotEmpty) {
    return liveRounds.first.id;
  }

  final currentStillValid =
      currentSelectedId.isNotEmpty &&
      models.any((m) => m.id == currentSelectedId) &&
      hasGames(currentSelectedId);
  if (currentStillValid) {
    return currentSelectedId;
  }

  final autoModel = pickPreferredRoundForSelection(
    models,
    resolveDate: resolveDate,
    hasGames: (model) => hasGames(model.id),
  );
  return autoModel?.id ?? '';
}

int _compareResolvedDate(
  GamesAppBarModel a,
  GamesAppBarModel b,
  bool ascending,
  RoundDateResolver resolveDate,
) => compareRoundsByStart(
  a,
  b,
  ascending: ascending,
  resolveDate: resolveDate,
);

/// The time the round picker and selection order a round by: its start, else
/// (only when it has games) the time its row was created. A round with no
/// start and no games has no time, so it can never sit above a real round.
@visibleForTesting
DateTime? roundEventDate(
  GamesAppBarModel model, {
  required DateTime? metaStartsAt,
  required DateTime? createdAt,
  required bool hasGames,
}) {
  return metaStartsAt ?? model.startsAt ?? (hasGames ? createdAt : null);
}

/// The time a sibling-tour stage row sorts by ([knockoutStageSortTime]),
/// falling back to the tour's first day. Neither the tour's last day nor the
/// day its row was created says when its games were played.
DateTime? _resolveStageStartDate({
  required Tour tour,
  required List<GamesAppBarModel> stageRoundModels,
  required Set<String> gameRoundIds,
}) {
  return knockoutStageSortTime([
        for (final model in stageRoundModels)
          (
            startsAt: model.startsAt,
            hasGames: gameRoundIds.contains(model.id),
          ),
      ]) ??
      (tour.dates.isEmpty ? null : tour.dates.first);
}

/// One logical stage row of a single-tour knockout, with what its sort
/// metadata needs.
typedef SingleTourKnockoutStageRow =
    ({GamesAppBarModel model, String stageKey, DateTime createdAt});

/// Builds the Games-tab rows of a single-tour knockout from its stage groups.
///
/// A row's time is [knockoutStageSortTime]: the latest round in it that has
/// games, never a scheduled slot with no boards. Turkish Championship 2026
/// (tour `iSldnVU7`): the Finals tiebreak slot set for 16:00 lifted a row of
/// old tiebreaks above the final being played at 11:15.
@visibleForTesting
List<SingleTourKnockoutStageRow> buildSingleTourKnockoutStageRows(
  List<SingleTourKnockoutStageGroup> groups, {
  required String tourId,
}) {
  return [
    for (final group in groups)
      (
        model: GamesAppBarModel(
          id: '$kKnockoutStagePrefix-$tourId-${group.stage.key}',
          name: group.stage.label,
          startsAt: knockoutStageSortTime([
            for (final round in group.roundModels)
              (
                startsAt: round.startsAt,
                hasGames: group.gameRoundIds.contains(round.id),
              ),
          ]),
          roundStatus: _aggregateRoundStatus(group.roundModels),
          sourceRoundIds: group.sourceRounds
              .map((round) => round.id)
              .toList(growable: false),
        ),
        stageKey: group.stage.key,
        createdAt:
            _latestDate(
              group.sourceRounds
                  .where((round) => group.gameRoundIds.contains(round.id))
                  .map((round) => round.createdAt),
            ) ??
            _latestDate(group.sourceRounds.map((round) => round.createdAt)) ??
            DateTime.now(),
      ),
  ];
}

@visibleForTesting
class SingleTourKnockoutStageGroup {
  const SingleTourKnockoutStageGroup({
    required this.stage,
    required this.sourceRounds,
    required this.roundModels,
    required this.gameRoundIds,
  });

  final LogicalKnockoutStage stage;
  final List<Round> sourceRounds;
  final List<GamesAppBarModel> roundModels;

  /// Source round IDs that currently contain at least one published game.
  final Set<String> gameRoundIds;

  bool get hasGames => gameRoundIds.isNotEmpty;
}

@visibleForTesting
bool shouldIncludeNamedKnockoutStageTour(
  Tour tour, {
  required bool detectedTeamEvent,
}) {
  final format = tour.info.format;
  final lowerFormat = (format ?? '').toLowerCase();
  if (detectedTeamEvent ||
      lowerFormat.contains('team') ||
      formatRulesOutKnockout(format)) {
    return false;
  }
  return parseKnockoutTourStageDescriptor(tour.name).stage != null;
}

@visibleForTesting
RoundStatus roundStatusForLiveSourceRounds({
  required GamesAppBarModel model,
  required Iterable<String> liveRoundIds,
}) {
  final liveIds = liveRoundIds.toSet();
  if (model.sourceRoundIds.any(liveIds.contains)) {
    return RoundStatus.live;
  }
  return GamesAppBarModel.status(
    currentId: model.id,
    startsAt: model.startsAt,
    liveRound: liveIds.toList(growable: false),
  );
}

/// Groups every published source round into a logical knockout stage.
///
/// Games are deliberately metadata only: they report which stages have
/// content but never decide whether a published stage exists. This prevents a
/// scheduled empty stage from disappearing and preserves a sole trustworthy
/// stage descriptor instead of falling back to the detector's coarse label.
@visibleForTesting
List<SingleTourKnockoutStageGroup> groupSingleTourKnockoutSourceRounds({
  required List<Round> sourceRounds,
  required List<GamesAppBarModel> roundModels,
  required Iterable<String> gameRoundIds,
  String? tourName,
}) {
  final modelByRoundId = <String, GamesAppBarModel>{
    for (final model in roundModels) model.id: model,
  };
  final publishedGameRoundIds = gameRoundIds.toSet();
  final stages = <String, LogicalKnockoutStage>{};
  final roundsByStage = <String, List<Round>>{};
  final modelsByStage = <String, List<GamesAppBarModel>>{};
  final unresolvedRounds = <Round>[];
  final unresolvedModels = <GamesAppBarModel>[];

  for (final round in sourceRounds) {
    final model = modelByRoundId[round.id];
    if (model == null) continue;
    final stage = resolveLogicalKnockoutStage(
      round.name,
      round.slug,
      tourName: tourName,
    );
    // Same rule as the bracket (`_singleTourStageSeeds`): a round no stage
    // owns, with no game and no start, is a leftover the feed abandoned
    // (Turkish Championship 2026, "Tiebreak 1 | Game 2"). It opens no row.
    if (stage == null &&
        round.startsAt == null &&
        !publishedGameRoundIds.contains(round.id)) {
      continue;
    }
    if (stage == null) {
      unresolvedRounds.add(round);
      unresolvedModels.add(model);
      continue;
    }

    stages[stage.key] = stage;
    final stageRounds = roundsByStage.putIfAbsent(stage.key, () => <Round>[]);
    if (!stageRounds.any((existing) => existing.id == round.id)) {
      stageRounds.add(round);
      modelsByStage
          .putIfAbsent(stage.key, () => <GamesAppBarModel>[])
          .add(model);
    }
  }

  if (stages.length == 1 && unresolvedRounds.isNotEmpty) {
    final soleKey = stages.keys.single;
    roundsByStage[soleKey]!.addAll(unresolvedRounds);
    modelsByStage[soleKey]!.addAll(unresolvedModels);
  } else if (stages.length > 1 && unresolvedRounds.isNotEmpty) {
    // Never an "Other pairings" pile (contract §4.2-4.3). A bare leg
    // ("Armageddon", "Tiebreak 1 | Game 2") joins the stage whose time
    // window holds it; any other name is a stage of its own, as written.
    final stageTimes = {
      for (final entry in roundsByStage.entries)
        entry.key: [
          for (final round in entry.value) round.startsAt ?? round.createdAt,
        ],
    };
    for (var index = 0; index < unresolvedRounds.length; index++) {
      final round = unresolvedRounds[index];
      final model = unresolvedModels[index];
      final isBareLeg = parseKnockoutRoundName(round.name).isBareLeg;
      final key =
          isBareLeg
              ? stageForBareLegByTime(
                round.startsAt ?? round.createdAt,
                stageTimes,
              )
              : null;
      if (key != null) {
        roundsByStage[key]!.add(round);
        modelsByStage[key]!.add(model);
        continue;
      }
      final own = unplacedRoundStage(round.name);
      stages[own.key] = own;
      roundsByStage.putIfAbsent(own.key, () => <Round>[]).add(round);
      modelsByStage.putIfAbsent(own.key, () => <GamesAppBarModel>[]).add(model);
    }
  }

  final keys =
      stages.keys.toList()..sort((left, right) {
        final semantic = stages[left]!.sortOrder.compareTo(
          stages[right]!.sortOrder,
        );
        if (semantic != 0) return semantic;
        final leftDate = roundsByStage[left]!.first.createdAt;
        final rightDate = roundsByStage[right]!.first.createdAt;
        return leftDate.compareTo(rightDate);
      });

  return List<SingleTourKnockoutStageGroup>.unmodifiable(
    keys.map((key) {
      final stageRounds = List<Round>.unmodifiable(roundsByStage[key]!);
      return SingleTourKnockoutStageGroup(
        stage: stages[key]!,
        sourceRounds: stageRounds,
        roundModels: List<GamesAppBarModel>.unmodifiable(modelsByStage[key]!),
        gameRoundIds: Set<String>.unmodifiable(
          stageRounds
              .map((round) => round.id)
              .where(publishedGameRoundIds.contains),
        ),
      );
    }),
  );
}

@visibleForTesting
Set<String> unknownGameRoundIds({
  required Iterable<String> gameRoundIds,
  required Iterable<GamesAppBarModel> displayRounds,
}) {
  final knownRoundIds =
      displayRounds
          .expand((model) => <String>[model.id, ...model.sourceRoundIds])
          .toSet();
  return gameRoundIds.where((id) => !knownRoundIds.contains(id)).toSet();
}

@visibleForTesting
Duration unknownGameRoundRetryDelay(int attempt) {
  final boundedAttempt = attempt.clamp(0, kUnknownGameRoundMaxRetries - 1);
  return Duration(milliseconds: 250 * (1 << boundedAttempt));
}

RoundStatus _aggregateRoundStatus(List<GamesAppBarModel> rounds) {
  if (rounds.any((round) => round.roundStatus == RoundStatus.live)) {
    return RoundStatus.live;
  }
  if (rounds.any((round) => round.roundStatus == RoundStatus.ongoing)) {
    return RoundStatus.ongoing;
  }
  if (rounds.every((round) => round.roundStatus == RoundStatus.completed)) {
    return RoundStatus.completed;
  }
  if (rounds.every((round) => round.roundStatus == RoundStatus.upcoming)) {
    return RoundStatus.upcoming;
  }
  return RoundStatus.ongoing;
}

DateTime? _latestDate(Iterable<DateTime?> dates) {
  DateTime? latest;
  for (final date in dates) {
    if (date != null && (latest == null || date.isAfter(latest))) {
      latest = date;
    }
  }
  return latest;
}

int? _stageHierarchyRank(String name) {
  final lower = name.toLowerCase();

  if (lower.contains('quarter')) return 2;
  if (lower.contains('semi')) return 1;
  if (lower.contains('final')) return 0;

  final roundNumber = _parseRoundNumber(name);
  if (roundNumber != null) {
    return 100 - roundNumber;
  }

  return null;
}

int _compareStageRanks(int? a, int? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

typedef _RoundProgress =
    ({Map<String, bool> completion, Map<String, bool> activity});

class _RoundBoardState {
  const _RoundBoardState({required this.finished, required this.moved});

  factory _RoundBoardState.of(GameStatus status, String? lastMove) =>
      _RoundBoardState(
        finished: status.isFinished,
        moved: lastMove?.trim().isNotEmpty ?? false,
      );

  final bool finished;
  final bool moved;
}

class _RoundSortMeta {
  const _RoundSortMeta({
    required this.slug,
    required this.createdAt,
    required this.startsAt,
    required this.roundNumber,
    required this.gameNumber,
  });

  final String slug;
  final DateTime createdAt;
  final DateTime? startsAt;
  final int? roundNumber;
  final int? gameNumber;

  factory _RoundSortMeta.fromRound(Round round) {
    return _RoundSortMeta(
      slug: round.slug,
      createdAt: round.createdAt,
      startsAt: round.startsAt,
      roundNumber:
          _parseRoundNumber(round.name) ?? _parseRoundNumber(round.slug),
      gameNumber: _parseGameNumber(round.name) ?? _parseGameNumber(round.slug),
    );
  }
}

int? _parseRoundNumber(String? value) {
  if (value == null || value.isEmpty) return null;

  final lower = value.toLowerCase();

  // Handle special knockout stage names with high numbers for correct sorting
  // Finals should appear first (highest), then Semifinals, then Quarterfinals
  if (lower.contains('final') &&
      !lower.contains('semifinal') &&
      !lower.contains('quarterfinal')) {
    return 300; // Finals - highest priority
  }
  if (lower.contains('semifinal')) {
    return 200; // Semifinals
  }
  if (lower.contains('quarterfinal')) {
    return 100; // Quarterfinals
  }

  // Handle numbered rounds (Round 1, Round 2, etc.)
  final match =
      RegExp(r'round[\s_\-:]*?(\d+)', caseSensitive: false).firstMatch(value) ??
      RegExp(r'\b(\d{1,3})\b').firstMatch(value);
  return match != null ? int.tryParse(match.group(1)!) : null;
}

int? _parseGameNumber(String? value) {
  if (value == null || value.isEmpty) return null;
  final match = RegExp(
    r'(?:game|board|match)[\s_\-:]*?(\d+)',
    caseSensitive: false,
  ).firstMatch(value);
  return match != null ? int.tryParse(match.group(1)!) : null;
}

String _roundCountSignature(List<Games> games) {
  if (games.isEmpty) return '';

  final statuses = <String, List<String>>{};
  for (final game in games) {
    statuses
        .putIfAbsent(game.roundId, () => <String>[])
        .add((game.status ?? '').trim());
  }

  final entries =
      statuses.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
  return entries
      .map((entry) {
        entry.value.sort();
        return '${entry.key}:${entry.value.join(',')}';
      })
      .join('|');
}

List<GamesAppBarModel> buildGameDerivedRoundModels(List<Games> games) {
  if (games.isEmpty) return const <GamesAppBarModel>[];

  final roundsById = <String, List<Games>>{};
  for (final game in games) {
    roundsById.putIfAbsent(game.roundId, () => <Games>[]).add(game);
  }

  var fallbackRoundNumber = 0;
  return roundsById.entries.map((entry) {
    fallbackRoundNumber++;
    final roundGames = entry.value;
    final firstGame = roundGames.first;
    final startsAt = _earliestGameDate(roundGames);
    final hasOngoingGame = roundGames.any(
      (game) => (game.status ?? '').trim() == '*',
    );
    return GamesAppBarModel(
      id: entry.key,
      name:
          firstGame.roundSlug.trim().isNotEmpty
              ? StringUtils.formatRoundLabel(firstGame.roundSlug.trim())
              : 'Round $fallbackRoundNumber',
      startsAt: startsAt,
      roundStatus: hasOngoingGame ? RoundStatus.ongoing : RoundStatus.completed,
      sourceRoundIds: <String>[entry.key],
    );
  }).toList();
}

/// Adds direct game-activity evidence only where canonical round metadata has
/// no start time yet. This keeps every Games-tab consumer (headers and both
/// dropdown variants) consistent while a newly-live round row is hydrating.
/// A later canonical timestamp always wins because non-null values are kept.
List<GamesAppBarModel> fillMissingRoundStartsFromGames(
  Iterable<GamesAppBarModel> rounds,
  List<Games> games,
) {
  final roundModels = rounds.toList();
  if (roundModels.isEmpty || games.isEmpty) return roundModels;

  final gameRoundsById = {
    for (final round in buildGameDerivedRoundModels(games)) round.id: round,
  };
  return roundModels.map((round) {
    if (round.startsAt != null) return round;

    GamesAppBarModel? evidence = gameRoundsById[round.id];
    if (evidence == null) {
      for (final sourceRoundId in round.sourceRoundIds) {
        evidence = gameRoundsById[sourceRoundId];
        if (evidence != null) break;
      }
    }
    final gameStart = evidence?.startsAt;
    return gameStart == null ? round : round.copyWith(startsAt: gameStart);
  }).toList();
}

DateTime? _earliestGameDate(List<Games> games) {
  DateTime? earliest;
  for (final game in games) {
    // A last-move timestamp is direct evidence that this round is underway.
    // Pairing/dateStart metadata can be published before play, so it is only a
    // final fallback when the canonical round start is unavailable.
    final date = game.lastMoveTime ?? game.gameDay ?? game.dateStart;
    if (date == null) continue;
    if (earliest == null || date.isBefore(earliest)) {
      earliest = date;
    }
  }
  return earliest;
}
