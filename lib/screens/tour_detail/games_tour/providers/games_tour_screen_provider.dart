import 'package:chessever2/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever2/providers/event_pin_refresh_provider.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/game_display_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_priority_matching.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_stage_round_resolver.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/widgets/search/gameSearch/enhanced_game_search.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final gamesTourScreenProvider =
    StateNotifierProvider<
      GamesTourScreenProvider,
      AsyncValue<GamesScreenModel>
    >((ref) {
      // Only the selected tournament identity should recreate this notifier.
      // Live-tour/status updates are handled elsewhere and should not flash the
      // Games tab back through loading.
      final tourDetailAsync = ref.watch(
        tourDetailScreenProvider.select(_GamesTourDetailSlice.from),
      );
      // unused: final showFinishedGames = ref.watch(showFinishedGamesProvider);

      if (tourDetailAsync.isLoading) {
        return GamesTourScreenProvider.loading(ref: ref);
      }

      if (tourDetailAsync.hasError) {
        return GamesTourScreenProvider.withError(
          ref: ref,
          error: tourDetailAsync.error!,
        );
      }

      final aboutTourModel = tourDetailAsync.aboutTourModel;

      if (aboutTourModel == null) {
        return GamesTourScreenProvider.loading(ref: ref);
      }

      // The notifier will read games/pins itself and keep state in sync
      return GamesTourScreenProvider(ref: ref, aboutTourModel: aboutTourModel);
    });

// Can use this in future to maintain the state across the app
final showFinishedGamesProvider = StateProvider<bool>((ref) => true);

/// A text search of the event's games is running. The list keeps what it
/// shows (every game, or the last hits) until the new hits land, and the
/// search shows a quiet line meanwhile instead of wiping the list.
///
/// Reset whenever the screen model is rebuilt: a search still running in a
/// notifier that is gone never lands.
final gamesTourSearchPendingProvider = StateProvider<bool>((ref) {
  ref.watch(gamesTourScreenProvider.notifier);
  return false;
});

@visibleForTesting
bool shouldInitializeGamesScreen({
  required GamesScreenModel? currentScreen,
  required AsyncValue<List<Games>> nextGames,
}) {
  return currentScreen == null && nextGames.hasValue;
}

class _GamesProcessingArgs {
  final List<Games> games;
  final List<String> pinnedIds;
  final bool isSearchMode;

  _GamesProcessingArgs({
    required this.games,
    required this.pinnedIds,
    required this.isSearchMode,
  });
}

// Top-level worker function for isolate
List<GamesTourModel> _processGamesWorker(_GamesProcessingArgs args) {
  // 1. Pre-parse numbers to avoid repeated regex operations during sort
  final gameInfo = <String, (int, int)>{};

  // Helper to extract numbers (copied here to be accessible in isolate)
  int extractRound(String roundSlug) {
    final match =
        RegExp(r'round-?(\d+)', caseSensitive: false).firstMatch(roundSlug) ??
        RegExp(r'(\d+)').firstMatch(roundSlug);
    return int.tryParse(match?.group(1) ?? '0') ?? 0;
  }

  int extractGame(String roundSlug) {
    final match = RegExp(
      r'game-?(\d+)',
      caseSensitive: false,
    ).firstMatch(roundSlug);
    return int.tryParse(match?.group(1) ?? '0') ?? 0;
  }

  for (final game in args.games) {
    gameInfo[game.id] = (
      extractRound(game.roundSlug),
      extractGame(game.roundSlug),
    );
  }

  // 2. Sort games
  final sortedGames = List<Games>.from(args.games);
  final pinnedIdSet = args.pinnedIds.toSet();
  sortedGames.sort((a, b) {
    // FIRST PRIORITY: Pinned games (only in non-search mode)
    if (!args.isSearchMode) {
      final aPinned = pinnedIdSet.contains(a.id);
      final bPinned = pinnedIdSet.contains(b.id);
      if (aPinned && !bPinned) return -1;
      if (!aPinned && bPinned) return 1;
    }

    final (roundA, gameA) = gameInfo[a.id] ?? (0, 0);
    final (roundB, gameB) = gameInfo[b.id] ?? (0, 0);

    // Second, sort by round number DESCENDING
    if (roundA != roundB) return roundB.compareTo(roundA);

    // Within same round, sort by game number DESCENDING
    if (gameA != gameB) return gameB.compareTo(gameA);

    // Finally, sort by board number ASCENDING
    final aBoard = a.boardNr, bBoard = b.boardNr;
    if (aBoard != null && bBoard != null) return aBoard.compareTo(bBoard);
    if (aBoard != null) return -1;
    if (bBoard != null) return 1;
    return 0;
  });

  // 3. Map list metadata; visible cards replay their own board positions.
  final models = <GamesTourModel>[];
  for (final g in sortedGames) {
    try {
      models.add(GamesTourModel.fromGameIndex(g));
    } catch (e) {
      // In isolate we can't use debugPrint, so we just skip invalid games
      // The main thread will see a slightly shorter list
    }
  }
  return models;
}

class GamesTourScreenProvider
    extends StateNotifier<AsyncValue<GamesScreenModel>> {
  GamesTourScreenProvider({
    required this.ref,
    required this.aboutTourModel,
    this.error,
  }) : super(const AsyncValue.loading()) {
    _setupListeners();
    _initialize();
  }

  // Constructor for loading state
  GamesTourScreenProvider.loading({required this.ref})
    : aboutTourModel = null,
      error = null,
      super(const AsyncValue.loading());

  // Constructor for error state
  GamesTourScreenProvider.withError({
    required this.ref,
    required Object this.error,
  }) : aboutTourModel = null,
       super(AsyncValue.error(error, StackTrace.current));

  final Ref ref;
  final AboutTourModel? aboutTourModel;
  final Object? error;
  int _recomputeGeneration = 0;

  /// Moves on whenever a text search starts, lands or is cleared. A search
  /// still running when the reader closes it (or types on) must not land
  /// after that, behind a closed field or over newer hits; a list computed
  /// before a search's hits arrived must not replace them.
  int _searchGeneration = 0;

  /// The list as it stood when a search's hits replaced it. Closing the
  /// search puts it back at once (the list returns exactly where the reader
  /// left it, with nothing to wait for), then refreshes it from every game.
  GamesScreenModel? _beforeSearch;

  /// Says whether a text search is running ([gamesTourSearchPendingProvider]).
  void _setSearchPending(bool pending) {
    if (!mounted) return;
    final controller = ref.read(gamesTourSearchPendingProvider.notifier);
    if (controller.state != pending) controller.state = pending;
  }

  Future<void> _setupListeners() async {
    // The display-mode provider lives outside this notifier so it survives
    // recreations triggered by tourDetailScreenProvider (category change,
    // live tour ID pushes). Republish state when it changes externally —
    // e.g. after the notifier is rebuilt and reads the persisted value.
    ref.listen<GameDisplayMode>(gameDisplayModeProvider(aboutTourModel!.id), (
      previous,
      next,
    ) {
      if (previous == next) return;
      final current = state.valueOrNull;
      if (current != null && !current.isSearchMode) {
        // Keep the screen model in sync with the persisted preference.
        // The grouped provider does the actual display filtering off
        // gameDisplayMode, so we just need to mirror it onto the model.
        if (mounted) {
          state = AsyncValue.data(current.copyWith(gameDisplayMode: next));
        }
      }
    });

    // Recompute when games list changes (but do not break active search view)
    ref.listen<AsyncValue<List<Games>>>(gamesTourProvider(aboutTourModel!.id), (
      previous,
      next,
    ) {
      final current = state.valueOrNull;

      // Only recompute if the games list actually changed
      final previousGames = previous?.valueOrNull ?? [];
      final nextGames = next.valueOrNull ?? [];

      // Loading -> data is an initial result even when the result is empty.
      // Ignoring an empty first result leaves this provider in AsyncLoading
      // forever, so the Games tab never reaches its empty state.
      if (shouldInitializeGamesScreen(
        currentScreen: current,
        nextGames: next,
      )) {
        debugPrint(
          '🎮 GamesTourScreen: Initial data load - triggering recompute with ${nextGames.length} games',
        );
        _recompute();
        return;
      }

      if (previousGames.length == nextGames.length) {
        // Check if any game data actually changed (more than just clock updates)
        bool significantChange = false;
        for (int i = 0; i < nextGames.length; i++) {
          final prev = i < previousGames.length ? previousGames[i] : null;
          final next = nextGames[i];

          if (prev == null ||
              prev.id != next.id ||
              !haveSameRawGamePriorityInputs(prev, next) ||
              prev.boardNr != next.boardNr ||
              prev.fen != next.fen ||
              prev.pgn != next.pgn ||
              prev.isPgnDeferred != next.isPgnDeferred ||
              prev.lastMove != next.lastMove ||
              prev.status != next.status ||
              // What a game's rating list is read from. A list cached by an
              // older build has no section label or name until this swap.
              prev.timeControlText != next.timeControlText ||
              prev.fideTimeControl != next.fideTimeControl ||
              prev.sectionName != next.sectionName) {
            significantChange = true;
            break;
          }
        }

        if (!significantChange) {
          // Only clock/time updates, no need to recompute the entire screen
          return;
        }
      }

      // During search / finished-only filter mode, re-apply only filters that
      // still hide rows. Focus-on-live ordering is derived by the grouped
      // provider from each status update and never filters rows.
      if (current?.isSearchMode == true) {
        final displayMode = current?.gameDisplayMode;
        if (displayMode == GameDisplayMode.showfinishedGame) {
          bool statusChanged = false;
          for (
            int i = 0;
            i < nextGames.length && i < previousGames.length;
            i++
          ) {
            if (previousGames[i].status != nextGames[i].status) {
              statusChanged = true;
              break;
            }
          }

          if (statusChanged) {
            debugPrint(
              '🎮 GamesTourScreen: Game status changed during finished-only filter - re-applying',
            );
            showFinishedGames();
          }
        }
        // Text search keeps its current results.
        return;
      }
      _recompute();
    });

    ref.listen<GamesPinState>(gamesPinprovider(aboutTourModel!.id), (
      previous,
      pins,
    ) {
      final current = state.valueOrNull;
      final allPins = pins.allPins;
      if (current == null || listEquals(current.pinnedGamedIs, allPins)) {
        return;
      }

      // Pin changes do not require reparsing and sorting every game in an
      // isolate. The grouped presentation owns stable priority placement;
      // this model only needs the latest ids for pin icons and navigation.
      if (mounted) {
        state = AsyncValue.data(current.copyWith(pinnedGamedIs: allPins));
      }
    });
  }

  Future<void> _initialize() async {
    if (aboutTourModel == null) return;

    // Wait until gamesTourProvider emits a value
    final games = ref.read(gamesTourProvider(aboutTourModel!.id));

    if (games.isLoading || games.hasError || games.value == null) {
      // Games not ready yet - the listener will trigger _recompute when they load.
      // But to be safe, schedule an immediate recompute attempt after a short delay
      // in case the listener doesn't fire due to timing issues.
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted && state.valueOrNull == null) {
          _recompute();
        }
      });
      return;
    }

    await _recompute();
  }

  Future<void> _recompute({
    bool? isSearchModeOverride,
    String? searchQueryOverride,
    List<String>? pinnedIdsOverride, // allow optimistic pins
  }) async {
    if (aboutTourModel == null) return;

    int? generation;
    final searchGeneration = _searchGeneration;
    try {
      final gamesAsync = ref.read(gamesTourProvider(aboutTourModel!.id));
      if (gamesAsync.isLoading) {
        return;
      }
      generation = ++_recomputeGeneration;
      final pins = ref.read(gamesPinprovider(aboutTourModel!.id));

      final allGames = gamesAsync.value ?? <Games>[];
      final pinnedIds = pinnedIdsOverride ?? pins.allPins;

      final current = state.valueOrNull;
      final isSearchMode =
          isSearchModeOverride ?? (current?.isSearchMode ?? false);
      final searchQuery = searchQueryOverride ?? current?.searchQuery;

      // Pre-parse numbers to avoid repeated regex operations
      final gameInfo = <String, (int, int)>{};
      for (final game in allGames) {
        final roundNum = _extractRoundNumber(game.roundSlug);
        final gameNum = _extractGameNumber(game.roundSlug);
        gameInfo[game.id] = (roundNum, gameNum);
      }

      // Check if there are any live games
      final hasLiveGames = allGames.any((g) => g.status == "*");

      debugPrint(
        '🎮 GamesTourScreen: Total games: ${allGames.length}, Live games: ${allGames.where((g) => g.status == "*").length}',
      );
      if (allGames.where((g) => g.status == "*").isNotEmpty) {
        debugPrint(
          '🎮 GamesTourScreen: Live game rounds: ${allGames.where((g) => g.status == "*").map((g) => g.roundSlug).join(", ")}',
        );
      }

      // Find the upcoming round if no live games exist
      int? upcomingRoundNumber;
      if (!hasLiveGames && allGames.isNotEmpty) {
        // Find the highest round number with all games finished
        final roundNumbers =
            gameInfo.values.map((info) => info.$1).toSet().toList()..sort();
        if (roundNumbers.isNotEmpty) {
          final maxRound = roundNumbers.last;
          // The upcoming round is the next one
          upcomingRoundNumber = maxRound + 1;

          // Check if this round actually exists in our games
          final upcomingRoundExists = allGames.any((g) {
            final roundNum = gameInfo[g.id]?.$1 ?? 0;
            return roundNum == upcomingRoundNumber;
          });

          if (!upcomingRoundExists) {
            upcomingRoundNumber = null; // No upcoming round available
          }
        }
      }

      // Offload heavy sorting and mapping to background isolate
      final models = await compute(
        _processGamesWorker,
        _GamesProcessingArgs(
          games: allGames,
          pinnedIds: pinnedIds,
          isSearchMode: isSearchMode,
        ),
      );

      if (!mounted ||
          generation != _recomputeGeneration ||
          searchGeneration != _searchGeneration) {
        return;
      }

      // Read the persisted display mode so it survives notifier recreations
      // (category change, live-tour-id push). `current?.gameDisplayMode` is
      // null on a freshly recreated notifier, which is what produced the
      // "Focus on live games → Show all games" snap-back. The provider is
      // family-keyed by tourId so state can't bleed across tournaments.
      final persistedDisplayMode = ref.read(
        gameDisplayModeProvider(aboutTourModel!.id),
      );

      final latestPinnedIds =
          pinnedIdsOverride ??
          ref.read(gamesPinprovider(aboutTourModel!.id)).allPins;
      state = AsyncValue.data(
        GamesScreenModel(
          gamesTourModels: models,
          // Show pins even in search mode for correct icon state.
          pinnedGamedIs: latestPinnedIds,
          isSearchMode: isSearchMode,
          searchQuery: searchQuery,
          gameDisplayMode: persistedDisplayMode,
        ),
      );
    } catch (e, st) {
      if (mounted &&
          (generation == null || generation == _recomputeGeneration) &&
          searchGeneration == _searchGeneration) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  Future<void> togglePinGame(
    String gameId, {
    required String sourceTourId,
  }) async {
    final tourId = aboutTourModel?.id;
    if (tourId == null) return;
    await ref
        .read(gamesPinprovider(tourId).notifier)
        .togglePin(gameId: gameId, sourceTourId: sourceTourId);
    bumpEventPinRefreshSignal(
      ref,
      ref.read(selectedBroadcastModelProvider)?.id,
    );
  }

  void clearSearch() {
    if (aboutTourModel == null) return;
    // Ends any search still running, so its hits cannot land after this.
    _searchGeneration++;
    _setSearchPending(false);
    final pins = ref.read(gamesPinprovider(aboutTourModel!.id)).allPins;
    final before = _beforeSearch;
    _beforeSearch = null;
    final current = state.valueOrNull;
    if (before != null && current != null && current.isSearchMode) {
      // The list the hits replaced, back in the same frame; the recompute
      // below brings in whatever changed while the search was open.
      state = AsyncValue.data(
        GamesScreenModel(
          gamesTourModels: before.gamesTourModels,
          pinnedGamedIs: pins,
          isSearchMode: false,
          gameDisplayMode: ref.read(
            gameDisplayModeProvider(aboutTourModel!.id),
          ),
        ),
      );
    }
    _recompute(
      isSearchModeOverride: false,
      searchQueryOverride: null,
      pinnedIdsOverride: pins, // ensure immediate pin state after clearing
    );
  }

  Future<void> unpinAllGames() async {
    if (aboutTourModel == null) return;
    try {
      final pins = ref.read(gamesPinprovider(aboutTourModel!.id).notifier);
      // Manual pins and auto-pins are two separate stores; clearing only one
      // leaves boards pinned after "Unpin all".
      await pins.disableAutoPin();
      await pins.clearManualPins();
      // Immediate UI update
      await _recompute(pinnedIdsOverride: const <String>[]);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<void> enableAutoPin() async {
    if (aboutTourModel == null) return;
    try {
      await ref
          .read(gamesPinprovider(aboutTourModel!.id).notifier)
          .enableAutoPin();
      // Immediate UI update with new pins
      final pins = ref.read(gamesPinprovider(aboutTourModel!.id)).allPins;
      await _recompute(pinnedIdsOverride: pins);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<void> disableAutoPin() async {
    if (aboutTourModel == null) return;
    try {
      await ref
          .read(gamesPinprovider(aboutTourModel!.id).notifier)
          .disableAutoPin();
      // Immediate UI update with updated pins (manual pins only)
      final pins = ref.read(gamesPinprovider(aboutTourModel!.id)).allPins;
      await _recompute(pinnedIdsOverride: pins);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  Future<void> toggleFinishedGames() async {
    final currentMode = state.valueOrNull?.gameDisplayMode;

    if (currentMode != null) {
      if (currentMode == GameDisplayMode.all) {
        await hideFinishedGames();
      } else if (currentMode == GameDisplayMode.hideFinishedGames) {
        await showFinishedGames();
      } else if (currentMode == GameDisplayMode.showfinishedGame) {
        await showAllGames();
      } else {
        await showAllGames();
      }
    }
  }

  String getTitle() {
    final currentMode = state.valueOrNull?.gameDisplayMode;

    if (currentMode != null) {
      if (currentMode == GameDisplayMode.all) {
        return 'Hide Finished Games';
      } else if (currentMode == GameDisplayMode.hideFinishedGames) {
        return 'Show Finished Games';
      } else if (currentMode == GameDisplayMode.showfinishedGame) {
        return 'Show All Games';
      } else {
        return 'Show All Games';
      }
    }
    return 'Show All Games';
  }

  Future<void> showFinishedGames() async {
    if (aboutTourModel == null) return;

    final tourId = aboutTourModel!.id;
    final pinnedIds = ref.read(gamesPinprovider(tourId)).allPins;
    final allGames = _collectGamesAcrossVisibleStages();
    final finishedGames = allGames.where((g) => g.status != '*').toList();
    final sortedGames = _sortGamesForFilters(finishedGames, pinnedIds);
    final models = _mapGamesToModels(sortedGames);

    ref.read(gameDisplayModeProvider(tourId).notifier).state =
        GameDisplayMode.showfinishedGame;

    state = AsyncValue.data(
      GamesScreenModel(
        gamesTourModels: models,
        pinnedGamedIs: pinnedIds,
        isSearchMode: false,
        gameDisplayMode: GameDisplayMode.showfinishedGame,
      ),
    );
  }

  /// Activates "Focus on live games": every board stays visible, boards that
  /// are currently live lead, and each board returns to its normal order as
  /// soon as it finishes.
  Future<void> hideFinishedGames() async {
    if (aboutTourModel == null) return;

    final tourId = aboutTourModel!.id;
    final pinnedIds = ref.read(gamesPinprovider(tourId)).allPins;
    final allGames = _collectGamesAcrossVisibleStages();
    // Full membership — focus mode must not drop finished boards.
    final sortedGames = _sortGamesForFilters(allGames, pinnedIds);
    final models = _mapGamesToModels(sortedGames);

    ref.read(gameDisplayModeProvider(tourId).notifier).state =
        GameDisplayMode.hideFinishedGames;

    state = AsyncValue.data(
      GamesScreenModel(
        gamesTourModels: models,
        pinnedGamedIs: pinnedIds,
        isSearchMode: false,
        gameDisplayMode: GameDisplayMode.hideFinishedGames,
      ),
    );
  }

  Future<void> showAllGames() async {
    if (aboutTourModel == null) return;

    final tourId = aboutTourModel!.id;
    final pinnedIds = ref.read(gamesPinprovider(tourId)).allPins;
    final allGames = _collectGamesAcrossVisibleStages();
    final sortedGames = _sortGamesForFilters(allGames, pinnedIds);
    final models = _mapGamesToModels(sortedGames);

    ref.read(gameDisplayModeProvider(tourId).notifier).state =
        GameDisplayMode.all;

    state = AsyncValue.data(
      GamesScreenModel(
        gamesTourModels: models,
        pinnedGamedIs: pinnedIds,
        isSearchMode: false,
        gameDisplayMode: GameDisplayMode.all,
      ),
    );
  }

  List<Games> _collectGamesAcrossVisibleStages() {
    if (aboutTourModel == null) {
      return const <Games>[];
    }

    final baseGames =
        ref.read(gamesTourProvider(aboutTourModel!.id)).value ??
        const <Games>[];
    final gamesAppBar = ref.read(gamesAppBarProvider);

    if (!gamesAppBar.hasValue) {
      return baseGames;
    }

    final rounds =
        gamesAppBar.value?.gamesAppBarModels ?? const <GamesAppBarModel>[];
    final knownTourIds =
        ref
            .read(tourDetailScreenProvider)
            .valueOrNull
            ?.tours
            .map((tour) => tour.tour.id) ??
        const <String>[];
    final stageTourIds = siblingKnockoutStageTourIds(
      rounds: rounds,
      selectedTourId: aboutTourModel!.id,
      knownTourIds: knownTourIds,
    ).toSet();

    if (stageTourIds.isEmpty) {
      return baseGames;
    }

    final aggregatedGames = <Games>[];
    final seenGameIds = <String>{};

    void addGames(List<Games> games) {
      for (final game in games) {
        if (seenGameIds.add(game.id)) {
          aggregatedGames.add(game);
        }
      }
    }

    addGames(baseGames);

    for (final stageTourId in stageTourIds) {
      if (stageTourId == aboutTourModel!.id) continue;
      final stageGames = ref.read(gamesTourProvider(stageTourId)).value;
      if (stageGames != null && stageGames.isNotEmpty) {
        addGames(stageGames);
      }
    }

    return aggregatedGames.isEmpty ? baseGames : aggregatedGames;
  }

  List<Games> _sortGamesForFilters(List<Games> games, List<String> pinnedIds) {
    if (games.isEmpty) return const <Games>[];

    final gameInfo = <String, (int, int)>{};
    for (final game in games) {
      gameInfo[game.id] = (
        _extractRoundNumber(game.roundSlug),
        _extractGameNumber(game.roundSlug),
      );
    }

    final sortedGames = List<Games>.from(games);
    final pinnedIdSet = pinnedIds.toSet();
    sortedGames.sort((a, b) {
      final aPinned = pinnedIdSet.contains(a.id);
      final bPinned = pinnedIdSet.contains(b.id);
      if (aPinned && !bPinned) return -1;
      if (!aPinned && bPinned) return 1;

      final (roundA, gameA) = gameInfo[a.id] ?? (0, 0);
      final (roundB, gameB) = gameInfo[b.id] ?? (0, 0);

      if (roundA != roundB) return roundB.compareTo(roundA);
      if (gameA != gameB) return gameB.compareTo(gameA);

      final aBoard = a.boardNr, bBoard = b.boardNr;
      if (aBoard != null && bBoard != null) return aBoard.compareTo(bBoard);
      if (aBoard != null) return -1;
      if (bBoard != null) return 1;
      return 0;
    });

    return sortedGames;
  }

  List<GamesTourModel> _mapGamesToModels(List<Games> games) {
    if (games.isEmpty) return const <GamesTourModel>[];

    final models = <GamesTourModel>[];
    int skippedCount = 0;
    for (final game in games) {
      try {
        models.add(GamesTourModel.fromGameIndex(game));
      } catch (e) {
        skippedCount++;
        debugPrint(
          '⚠️ _mapGamesToModels: Failed to parse game ${game.id} (${game.name ?? 'unnamed'}): $e',
        );
      }
    }
    if (skippedCount > 0) {
      debugPrint(
        '⚠️ _mapGamesToModels: Skipped $skippedCount games due to parsing errors',
      );
    }
    return models;
  }

  /// Gamebase-only virtual events load their games straight from the gamebase
  /// event view into [gamesTourProvider] and never touch the Supabase-backed
  /// games cache, so searching that cache by a `gamebasev2::` id always came
  /// back empty. Search the games already on screen for those instead.
  Future<EnhancedGameSearchResult> _searchTourGames(
    String tourId,
    String query,
  ) async {
    if (isVirtualGamebaseId(tourId)) {
      final loaded =
          ref.read(gamesTourProvider(tourId)).valueOrNull ?? const <Games>[];
      return searchGamesInList(loaded, query);
    }
    return ref
        .read(gamesLocalStorage)
        .searchGamesWithScoring(tourId: tourId, query: query);
  }

  Future<void> searchGamesEnhanced(String query) async {
    if (aboutTourModel == null) return;

    final searchGeneration = ++_searchGeneration;
    try {
      if (query.isEmpty) {
        clearSearch();
        return;
      }
      // The list stays as it is until the hits land; the page says the
      // search is running.
      _setSearchPending(true);

      // Current pins for correct pin UI in search mode
      final pinnedIds = ref.read(gamesPinprovider(aboutTourModel!.id)).allPins;

      // Search in main tournament
      final mainSearchResult = await _searchTourGames(
        aboutTourModel!.id,
        query,
      );
      final allResults = <GameSearchResult>[...mainSearchResult.results];

      // Check if this is a multi-stage knockout tournament and search all stages
      final gamesAppBar = ref.read(gamesAppBarProvider);
      if (gamesAppBar.hasValue) {
        final rounds = gamesAppBar.value?.gamesAppBarModels ?? [];
        final knownTourIds =
            ref
                .read(tourDetailScreenProvider)
                .valueOrNull
                ?.tours
                .map((tour) => tour.tour.id) ??
            const <String>[];
        final stageTourIds = siblingKnockoutStageTourIds(
          rounds: rounds,
          selectedTourId: aboutTourModel!.id,
          knownTourIds: knownTourIds,
        ).toList(growable: false);

        // Search each stage
        for (final stageTourId in stageTourIds) {
          try {
            final stageSearchResult = await _searchTourGames(
              stageTourId,
              query,
            );
            allResults.addAll(stageSearchResult.results);
          } catch (e) {
            debugPrint('Error searching stage $stageTourId: $e');
          }
        }
      }

      final games = allResults.map((r) => r.game).toList();

      final models = <GamesTourModel>[];
      for (final g in games) {
        try {
          models.add(GamesTourModel.fromGameIndex(g));
        } catch (_) {}
      }

      debugPrint(
        '🔍 Search completed: Found ${models.length} games across all stages for query "$query"',
      );

      // Closed or overtaken by a newer query while it ran: drop it.
      if (!mounted || searchGeneration != _searchGeneration) return;
      // The hits are on screen now; a list computed before them is stale.
      _searchGeneration++;
      final replaced = state.valueOrNull;
      if (replaced != null && !replaced.isSearchMode) _beforeSearch = replaced;
      _setSearchPending(false);
      state = AsyncValue.data(
        GamesScreenModel(
          gamesTourModels: models,
          pinnedGamedIs: pinnedIds, // show accurate pins in search
          isSearchMode: true,
          searchQuery: query,
          gameDisplayMode:
              state.valueOrNull?.gameDisplayMode ?? GameDisplayMode.all,
        ),
      );
    } catch (e, st) {
      if (mounted && searchGeneration == _searchGeneration) {
        _setSearchPending(false);
        state = AsyncValue.error(e, st);
      }
    }
  }

  Future<void> refreshGames() async {
    if (aboutTourModel == null) return;
    final current = state.valueOrNull;
    final query = current != null && current.isSearchMode
        ? (current.searchQuery ?? '').trim()
        : '';
    try {
      if (query.isNotEmpty) {
        // Pulled while searching: the search stays. The hits stay on screen
        // while the games refresh, then the query runs again over them,
        // unless the reader has typed (or closed) meanwhile.
        final generation = _searchGeneration;
        await ref
            .read(gamesTourProvider(aboutTourModel!.id).notifier)
            .refreshGames();
        if (mounted && generation == _searchGeneration) {
          await searchGamesEnhanced(query);
        }
        return;
      }
      clearSearch();
      await ref
          .read(gamesTourProvider(aboutTourModel!.id).notifier)
          .refreshGames();
      await _recompute();
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  // Helper method to extract round number from round slug.
  // Named knockout stages get high numbers so they sort after numbered rounds.
  int _extractRoundNumber(String roundSlug) {
    final slug = roundSlug.toLowerCase();
    if (slug.contains('final') &&
        !slug.contains('quarter') &&
        !slug.contains('semi')) {
      return 10000;
    }
    if (slug.contains('semifinal') || slug.contains('semi-final')) {
      return 9000;
    }
    if (slug.contains('quarterfinal') || slug.contains('quarter-final')) {
      return 8000;
    }
    final match =
        RegExp(r'round-?(\d+)', caseSensitive: false).firstMatch(roundSlug) ??
        RegExp(r'(\d+)').firstMatch(roundSlug);
    return int.tryParse(match?.group(1) ?? '0') ?? 0;
  }

  // Helper method to extract game number from round slug (e.g., "round-6--game-2" -> 2)
  int _extractGameNumber(String roundSlug) {
    final match = RegExp(
      r'game-?(\d+)',
      caseSensitive: false,
    ).firstMatch(roundSlug);
    return int.tryParse(match?.group(1) ?? '0') ?? 0;
  }
}

class _GamesTourDetailSlice {
  const _GamesTourDetailSlice({
    required this.isLoading,
    required this.error,
    required this.aboutTourModel,
  });

  factory _GamesTourDetailSlice.from(AsyncValue<TourDetailViewModel> value) {
    return _GamesTourDetailSlice(
      isLoading: value.isLoading,
      error: value.error,
      aboutTourModel: value.valueOrNull?.aboutTourModel,
    );
  }

  final bool isLoading;
  final Object? error;
  final AboutTourModel? aboutTourModel;

  bool get hasError => error != null;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is _GamesTourDetailSlice &&
            other.isLoading == isLoading &&
            other.error == error &&
            other.aboutTourModel == aboutTourModel;
  }

  @override
  int get hashCode => Object.hash(isLoading, error, aboutTourModel);
}
