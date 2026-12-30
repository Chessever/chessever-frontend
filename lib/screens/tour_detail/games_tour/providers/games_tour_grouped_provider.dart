import 'package:chessever2/providers/live_game_ids_provider.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_live_game_ids.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_stable_order_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/lichess_pairings_fallback_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_stage_round_resolver.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class GroupedGamesData {
  final List<GamesAppBarModel> filteredRounds;
  final Map<String, List<GamesTourModel>> gamesByRound;
  final MatchHeaderModel? matchFormatHeader;
  final bool isKnockoutTournament;
  final bool isMultiStageKnockout;
  final bool isLoading;
  final List<GamesAppBarModel> rounds;
  final List<GamesTourModel> allGames;
  final int providerGameCount;

  /// Upcoming rounds whose only content is future pairings (resolved player
  /// names, no moves yet). They render as collapsible cards pinned to the
  /// BOTTOM of the Games tab, below every played round.
  final Set<String> upcomingPairingRoundIds;

  /// The next round's pairings are being asked for from Lichess for the first
  /// time: it is not known yet that there are none.
  final bool isFetchingPairings;

  /// Search mode only: each knockout round's full membership, grouped as the
  /// unfiltered list groups it, while [gamesByRound] holds the hits. Empty
  /// otherwise ([gamesByRound] is then the full membership).
  final Map<String, List<GamesTourModel>> fullGamesByRound;

  /// What the server is asked about for this list's games in play
  /// ([eventLiveGameIdsProvider]): the selected tour, and the sibling-stage
  /// tours it lists. Their answer is what Live first lifts and what its
  /// capsule counts. Empty while loading.
  final List<EventLiveGamesScope> liveScopes;

  GroupedGamesData({
    required this.filteredRounds,
    required this.gamesByRound,
    this.matchFormatHeader,
    required this.isKnockoutTournament,
    required this.isMultiStageKnockout,
    required this.isLoading,
    required this.rounds,
    required this.allGames,
    required this.providerGameCount,
    this.upcomingPairingRoundIds = const {},
    this.isFetchingPairings = false,
    this.fullGamesByRound = const {},
    this.liveScopes = const [],
  });
}

// Optimization: Move heavy grouping, filtering, and sorting off the main UI build path.
// The UI can just watch this provider and paint.
final gamesTourGroupedProvider = Provider.autoDispose<GroupedGamesData>((ref) {
  final tourId = ref.watch(
    tourDetailScreenProvider.select(
      (tourAsync) => tourAsync.valueOrNull?.aboutTourModel.id,
    ),
  );
  final isVirtualGamebaseEvent = isVirtualGamebaseId(tourId);
  final rawGamesAsync = tourId == null
      ? const AsyncValue<List<Games>>.data(<Games>[])
      : ref.watch(gamesTourProvider(tourId));
  final rawGames = rawGamesAsync.valueOrNull ?? const <Games>[];
  final gamesAppBar = ref.watch(gamesAppBarProvider);
  final roundResolution = resolveGamesTourRounds(
    gamesAppBar: gamesAppBar,
    rawGames: rawGames,
  );
  if (roundResolution.isLoading) {
    return GroupedGamesData(
      filteredRounds: [],
      gamesByRound: {},
      isKnockoutTournament: false,
      isMultiStageKnockout: false,
      isLoading: true,
      rounds: [],
      allGames: [],
      providerGameCount: 0,
    );
  }

  final rounds = roundResolution.rounds;
  final knockoutState = ref.watch(knockoutTournamentStateProvider(tourId));
  final isKnockoutTournament = knockoutState.isKnockout;

  final screenModelAsync = ref.watch(gamesTourScreenProvider);
  final allGamesScreenModel =
      screenModelAsync.valueOrNull?.gamesTourModels ?? [];
  final isSearchMode = screenModelAsync.valueOrNull?.isSearchMode ?? false;
  final displayMode =
      screenModelAsync.valueOrNull?.gameDisplayMode ?? GameDisplayMode.all;
  final pinState = tourId == null
      ? const GamesPinState(hasResolvedAutoPins: true)
      : ref.watch(gamesPinprovider(tourId));
  final stableOrder = tourId == null
      ? null
      : ref.watch(gamesTourStableOrderProvider(tourId));

  final providerGameCount = rawGames.length;
  final modelGameCount = allGamesScreenModel.length;

  if (rawGamesAsync.isLoading && allGamesScreenModel.isEmpty) {
    return GroupedGamesData(
      filteredRounds: [],
      gamesByRound: {},
      isKnockoutTournament: isKnockoutTournament,
      isMultiStageKnockout: false,
      isLoading: true,
      rounds: rounds,
      allGames: allGamesScreenModel,
      providerGameCount: providerGameCount,
    );
  }

  if (!isSearchMode && providerGameCount > 0 && modelGameCount == 0) {
    return GroupedGamesData(
      filteredRounds: [],
      gamesByRound: {},
      isKnockoutTournament: isKnockoutTournament,
      isMultiStageKnockout: false,
      isLoading: true,
      rounds: rounds,
      allGames: allGamesScreenModel,
      providerGameCount: providerGameCount,
    );
  }

  MatchHeaderModel? matchFormatHeader;
  if (!isKnockoutTournament) {
    final tourDetail = ref.read(tourDetailScreenProvider).valueOrNull;
    final allTours = tourDetail?.tours ?? [];
    final currentTour = allTours
        .where((t) => t.tour.id == tourId)
        .firstOrNull
        ?.tour;
    final formatString = currentTour?.info.format;

    if (KnockoutMatchDetector.isMatchFormat(
      formatString,
      allGamesScreenModel,
    )) {
      final matches = KnockoutMatchDetector.groupByMatchesAcrossAllRounds(
        allGamesScreenModel,
      );
      if (matches.isNotEmpty) {
        final entry = matches.entries.first;
        matchFormatHeader = KnockoutMatchDetector.createMatchHeader(
          entry.key,
          entry.value,
          sourceStandingsByTourId: {
            if (currentTour != null) currentTour.id: currentTour.players,
          },
        );
      }
    }
  }

  final isMultiStageKnockout =
      isKnockoutTournament &&
      rounds.any((r) => r.id.startsWith('knockout-stage-'));
  final knownTourIds =
      ref
          .read(tourDetailScreenProvider)
          .valueOrNull
          ?.tours
          .map((tour) => tour.tour.id) ??
      const <String>[];
  final stageReferences = <String, KnockoutStageRoundReference>{
    if (tourId != null)
      for (final round in rounds)
        if (resolveKnockoutStageRoundReference(
              round: round,
              selectedTourId: tourId,
              knownTourIds: knownTourIds,
            )
            case final reference?)
          round.id: reference,
  };
  final stageIdBySourceRoundId = <String, String>{};
  for (final stage in rounds) {
    for (final sourceId in stage.sourceRoundIds) {
      stageIdBySourceRoundId.putIfAbsent(sourceId, () => stage.id);
    }
  }
  // The synthetic stage row a selected-tour game belongs to.
  String? stageRoundIdFor(GamesTourModel game) =>
      stageIdBySourceRoundId[game.roundId] ??
      (tourId == null ? null : roundSlugStageRoundId(tourId, game.roundSlug));

  final hasSiblingStageTours = stageReferences.values.any(
    (reference) => reference.isSiblingTour,
  );
  final begunGameIds = <String>{};
  if (isMultiStageKnockout) {
    for (final id in {
      if (tourId != null) tourId,
      for (final reference in stageReferences.values)
        if (reference.siblingTourId case final siblingId?) siblingId,
    }) {
      begunGameIds.addAll(ref.watch(begunTourGamesProvider(id)));
    }
  }

  // Groups [models] into the rounds and merges their named pairings. Run once
  // on the list the screen shows (a search's hits in search mode) and, for a
  // knockout search, once more on the whole tour: match-play matches read
  // side A, the score and their order from the full round.
  _RoundGrouping groupRounds(
    List<GamesTourModel> models, {
    required bool searchMode,
  }) {
    final gamesByRound = <String, List<GamesTourModel>>{};
    final seenGameIdsPerRound = <String, Set<String>>{};

    void ensureRoundEntry(String roundId) {
      gamesByRound.putIfAbsent(roundId, () => <GamesTourModel>[]);
      seenGameIdsPerRound.putIfAbsent(roundId, () => <String>{});
    }

    bool isShown(GamesTourModel game) =>
        isEventBoardGameShown(game, begunGameIds: begunGameIds);

    bool addGameToRound(String roundId, GamesTourModel game) {
      if (!isShown(game)) {
        return false;
      }
      ensureRoundEntry(roundId);
      if (seenGameIdsPerRound[roundId]!.add(game.gameId)) {
        gamesByRound[roundId]!.add(game);
        return true;
      }
      return false;
    }

    final roundIds = {for (final round in rounds) round.id};
    final defaultRoundId = rounds.firstOrNull?.id;

    for (final round in rounds) {
      ensureRoundEntry(round.id);
    }

    var representedSiblingIsLoading = false;
    final modelsByStageRound = <String, List<GamesTourModel>>{};
    final modelsByRound = <String, List<GamesTourModel>>{};

    if (isMultiStageKnockout && hasSiblingStageTours) {
      if (!searchMode) {
        final stageTourGames = <String, List<GamesTourModel>>{};
        for (final stageTourId
            in stageReferences.values
                .map((reference) => reference.siblingTourId)
                .whereType<String>()
                .toSet()) {
          final stageAsync = ref.watch(gamesTourProvider(stageTourId));
          representedSiblingIsLoading =
              representedSiblingIsLoading || stageAsync.isLoading;
          final rawStageGames = stageAsync.valueOrNull ?? [];
          final stageModels = <GamesTourModel>[];
          for (final game in rawStageGames) {
            try {
              final model = GamesTourModel.fromGameIndex(game);
              if (isShown(model)) stageModels.add(model);
            } catch (_) {
              // One malformed row must not hide every sibling stage game.
            }
          }
          stageTourGames[stageTourId] = stageModels;
        }

        for (final round in rounds) {
          final reference = stageReferences[round.id];
          if (reference == null) continue;
          final stageTourId = reference.siblingTourId;
          gamesByRound[round.id] = stageTourId == null
              ? models
                    .where((game) => game.tourId == tourId)
                    .toList(growable: false)
              : stageTourGames[stageTourId] ?? [];
        }
      } else {
        for (final game in models) {
          for (final entry in stageReferences.entries) {
            final representedTourId = entry.value.siblingTourId ?? tourId;
            if (game.tourId == representedTourId) {
              addGameToRound(entry.key, game);
              break;
            }
          }
        }
      }
    } else if (isMultiStageKnockout) {
      for (final game in models) {
        final roundId = stageRoundIdFor(game);
        if (roundId != null && gamesByRound.containsKey(roundId)) {
          (modelsByStageRound[roundId] ??= <GamesTourModel>[]).add(game);
          addGameToRound(roundId, game);
        }
      }
    } else {
      for (final game in models) {
        final targetRoundId = roundIds.contains(game.roundId)
            ? game.roundId
            : defaultRoundId;
        if (targetRoundId != null) {
          (modelsByRound[targetRoundId] ??= <GamesTourModel>[]).add(game);
        }
        if (!isKnockoutTournament && !_shouldIncludeGame(displayMode, game)) {
          continue;
        }
        if (targetRoundId != null) {
          addGameToRound(targetRoundId, game);
        }
      }
    }

    // Named pairings never pass isEventBoardGameVisible until a move exists,
    // so a live round would otherwise keep only the boards that have already
    // started, and a round with no moves yet would vanish entirely. Merge
    // resolved names into every open round, and mark the round pairing-only
    // only while it still has no played boards. Completed rounds are left
    // alone, "?" placeholders stay hidden, and multi-stage knockouts match
    // pairings to their synthetic stage row through its source rounds. Same
    // contract as the desktop Games view.
    final upcomingPairingRoundIds = <String>{};
    if (isMultiStageKnockout) {
      // Sibling-tour stages already list every selected-tour game unfiltered.
      if (!hasSiblingStageTours) {
        for (final round in rounds) {
          ensureRoundEntry(round.id);
          final stageModels =
              modelsByStageRound[round.id] ?? const <GamesTourModel>[];
          final policy = namedPairingPolicyForKnockoutStage(
            round: round,
            isKnockoutTournament: isKnockoutTournament,
            stageGames: () => stageModels,
          );
          final merge = resolveNamedPairingsForRound(
            roundStatus: policy.status,
            allGames: stageModels,
            roundId: round.id,
            knownRoundIds: const <String>{},
            defaultRoundId: null,
            alreadyVisibleGameIds: seenGameIdsPerRound[round.id]!,
            includeGame: policy.includeGame,
            belongsToRound: (_) => true,
          );
          for (final game in merge.gamesToAdd) {
            if (seenGameIdsPerRound[round.id]!.add(game.gameId)) {
              gamesByRound[round.id]!.add(game);
            }
          }
          if (merge.markAsPairingOnly) {
            upcomingPairingRoundIds.add(round.id);
          }
        }
      }
    } else {
      for (final round in rounds) {
        ensureRoundEntry(round.id);
        final roundModels = modelsByRound[round.id] ?? const <GamesTourModel>[];
        final merge = resolveNamedPairingsForRound(
          roundStatus: round.roundStatus,
          allGames: roundModels,
          roundId: round.id,
          knownRoundIds: roundIds,
          defaultRoundId: defaultRoundId,
          alreadyVisibleGameIds: seenGameIdsPerRound[round.id]!,
          includeGame: (game) =>
              isKnockoutTournament || _shouldIncludeGame(displayMode, game),
        );
        for (final game in merge.gamesToAdd) {
          if (seenGameIdsPerRound[round.id]!.add(game.gameId)) {
            gamesByRound[round.id]!.add(game);
          }
        }
        if (merge.markAsPairingOnly) {
          upcomingPairingRoundIds.add(round.id);
        }
      }
    }

    return _RoundGrouping(
      gamesByRound: gamesByRound,
      seenGameIdsPerRound: seenGameIdsPerRound,
      upcomingPairingRoundIds: upcomingPairingRoundIds,
      representedSiblingIsLoading: representedSiblingIsLoading,
    );
  }

  final grouping = groupRounds(allGamesScreenModel, searchMode: isSearchMode);
  final gamesByRound = grouping.gamesByRound;
  final seenGameIdsPerRound = grouping.seenGameIdsPerRound;
  final upcomingPairingRoundIds = grouping.upcomingPairingRoundIds;
  final representedSiblingIsLoading = grouping.representedSiblingIsLoading;
  var hasSupplementalPriorityGames = false;
  var isFetchingPairings = false;

  void ensureRoundEntry(String roundId) {
    gamesByRound.putIfAbsent(roundId, () => <GamesTourModel>[]);
    seenGameIdsPerRound.putIfAbsent(roundId, () => <String>{});
  }

  // Every knockout presentation reads full membership for its gate, score
  // and order, even when the screen holds a filtered or paged slice. When not
  // searching and the screen holds the full tour, reuse [gamesByRound] to
  // avoid grouping and parsing sibling stages a second time.
  final fullGamesByRound = !isKnockoutTournament
      ? const <String, List<GamesTourModel>>{}
      : (!isSearchMode &&
                allGamesScreenModel.length >= knockoutState.allGames.length
            ? gamesByRound
            : groupRounds(
                knockoutState.allGames,
                searchMode: false,
              ).gamesByRound);

  // FALLBACK: during a round break the DB may not have the next round's
  // pairings yet (backend pairing sync disabled or lagging) even though
  // Lichess has already published them. Fetch that single round straight
  // from the public Lichess API and surface it exactly like DB-backed
  // pairings; the fetch provider auto-refreshes every 90s and this branch
  // deactivates on its own once real rows exist in the DB.
  if (!isMultiStageKnockout &&
      !isVirtualGamebaseEvent &&
      !isSearchMode &&
      tourId != null) {
    final now = DateTime.now();
    GamesAppBarModel? fallbackRound;
    for (final round in rounds) {
      if (upcomingPairingRoundIds.contains(round.id)) continue;
      if (gamesByRound[round.id]?.isNotEmpty ?? false) continue;
      if (round.roundStatus == RoundStatus.completed) continue;
      final startsAt = round.startsAt;
      if (startsAt == null) continue;
      final untilStart = startsAt.difference(now);
      // Slightly wider than the top-pin display gate, plus grace for
      // late-starting broadcasts (same window the data hub sync uses).
      if (untilStart >
              upcomingRoundPromotionWindow + const Duration(minutes: 5) ||
          untilStart < const Duration(minutes: -30)) {
        continue;
      }
      if (fallbackRound == null ||
          (fallbackRound.startsAt != null &&
              startsAt.isBefore(fallbackRound.startsAt!))) {
        fallbackRound = round;
      }
    }

    if (fallbackRound != null) {
      final fetchedAsync = ref.watch(
        lichessPairingsFallbackProvider(
          LichessPairingsRequest(roundId: fallbackRound.id, tourId: tourId),
        ),
      );
      isFetchingPairings =
          fetchedAsync.isLoading &&
          !fetchedAsync.hasValue &&
          !fetchedAsync.hasError;
      final fetched = fetchedAsync.valueOrNull ?? const <Games>[];
      final fallbackModels = <GamesTourModel>[];
      for (final game in fetched) {
        try {
          final model = GamesTourModel.fromGameIndex(game);
          if (_hasResolvedPlayer(model.whitePlayer) &&
              _hasResolvedPlayer(model.blackPlayer)) {
            fallbackModels.add(model);
          }
        } catch (_) {
          // Best-effort fallback: skip malformed boards.
        }
      }
      if (fallbackModels.isNotEmpty) {
        hasSupplementalPriorityGames = true;
        ensureRoundEntry(fallbackRound.id);
        for (final model in fallbackModels) {
          if (seenGameIdsPerRound[fallbackRound.id]!.add(model.gameId)) {
            gamesByRound[fallbackRound.id]!.add(model);
          }
        }
        upcomingPairingRoundIds.add(fallbackRound.id);
      }
    }
  }

  // This is the one final ordering seam for DB games, sibling stages, and
  // Lichess fallback rows. A manually pinned board leads its round — the pin
  // used to draw an icon and nothing else, which read as a dead control.
  // Effective favorite auto-pins follow, then countrymen when enabled, and
  // authoritative board number remains the default.
  final allPriorityGamesById = <String, GamesTourModel>{
    if (hasSupplementalPriorityGames) ...{
      for (final game in allGamesScreenModel) game.gameId: game,
      for (final games in gamesByRound.values)
        for (final game in games) game.gameId: game,
    },
  };
  final favoritePriorityIds = hasSupplementalPriorityGames
      ? pinState.effectiveFavoritePriorityIdsForGames(
          allPriorityGamesById.values,
        )
      : pinState.effectiveFavoritePriorityIds;
  final countrymanPriorityIds = hasSupplementalPriorityGames
      ? pinState.effectiveCountrymanPriorityIdsForGames(
          allPriorityGamesById.values,
        )
      : pinState.effectiveCountrymanPriorityIds;
  final manualPinnedIds = pinState.effectiveManualPinIds;
  final hadGroupedGamesBeforeOrdering = gamesByRound.values.any(
    (games) => games.isNotEmpty,
  );
  // The tours whose games this list shows: the selected one and, for a
  // knockout whose stages are tours of their own, those it lists. Their
  // games in play, by the server, are what Live first lifts (and what its
  // capsule counts), watched only while it is on.
  final liveScopes = isVirtualGamebaseEvent
      ? const <EventLiveGamesScope>[]
      : eventGamesLiveScopes(
          tourId,
          siblingTourIds: isMultiStageKnockout && hasSiblingStageTours
              ? stageReferences.values
                    .map((reference) => reference.siblingTourId)
                    .whereType<String>()
              : const <String>[],
        );
  final serverLiveIds = displayMode == GameDisplayMode.hideFinishedGames
      ? watchEventServerLiveIds(ref.watch, liveScopes)
      : null;
  for (final roundId in gamesByRound.keys.toList(growable: false)) {
    final roundGames = gamesByRound[roundId]!;
    final newestBoardsFirst =
        KnockoutMatchDetector.hasRepeatedMatchupInSingleSourceRound(
          isKnockoutTournament: isKnockoutTournament,
          games: roundGames,
        ) ||
        KnockoutMatchDetector.isSinglePairingAppendRound(roundGames);
    final ordered = resolveTournamentRoundPresentationOrder(
      stableOrder: stableOrder,
      roundId: roundId,
      games: roundGames,
      isSearchMode: isSearchMode,
      hasResolvedAutoPins: pinState.hasResolvedAutoPins,
      isRefreshingAutoPins: pinState.isRefreshingAutoPins,
      favoriteGameIds: favoritePriorityIds,
      countrymanGameIds: countrymanPriorityIds,
      pinnedGameIds: manualPinnedIds,
      newestBoardsFirst: newestBoardsFirst,
    );
    // "Focus on live games" is derived here, on every rebuild, from the
    // server's set of games in play (the one the capsule counts), less any
    // board already shown as finished; until the server answers, from the
    // boards' current effective status. This provider watches both, so each
    // games update and each new answer re-runs the partition. Stable
    // priority order stays the baseline, which is what returns a finished
    // board to its normal slot instead of leaving it stranded at the top.
    gamesByRound[roundId] = displayMode == GameDisplayMode.hideFinishedGames
        ? eventLiveFocusOrder(ordered, serverLiveIds)
        : ordered;
  }

  final playedRounds = rounds
      .where(
        (round) =>
            !upcomingPairingRoundIds.contains(round.id) &&
            (gamesByRound[round.id]?.isNotEmpty ?? false),
      )
      .toList();
  final upcomingPairingRounds = sortRoundsForDisplay(
    rounds
        .where((round) => upcomingPairingRoundIds.contains(round.id))
        .toList(),
    resolveDate: (round) => round.startsAt,
  );

  // Pairing-only rounds always come last, nearest future round first.
  final filteredRounds = [...playedRounds, ...upcomingPairingRounds];
  final hasGroupedGames = gamesByRound.values.any((games) => games.isNotEmpty);
  final isPrioritySnapshotLoading = shouldKeepPrioritySnapshotLoading(
    isSearchMode: isSearchMode,
    hadGroupedGamesBeforeOrdering: hadGroupedGamesBeforeOrdering,
    hasGroupedGamesAfterOrdering: hasGroupedGames,
    hasResolvedAutoPins: pinState.hasResolvedAutoPins,
    isRefreshingAutoPins: pinState.isRefreshingAutoPins,
  );

  return GroupedGamesData(
    filteredRounds: filteredRounds,
    gamesByRound: gamesByRound,
    matchFormatHeader: matchFormatHeader,
    isKnockoutTournament: isKnockoutTournament,
    isMultiStageKnockout: isMultiStageKnockout,
    isLoading:
        isPrioritySnapshotLoading ||
        shouldKeepGroupedGamesLoading(
          representedSiblingIsLoading: representedSiblingIsLoading,
          hasGroupedGames: hasGroupedGames,
        ),
    rounds: rounds,
    allGames: allGamesScreenModel,
    providerGameCount: providerGameCount,
    upcomingPairingRoundIds: upcomingPairingRoundIds,
    isFetchingPairings: isFetchingPairings,
    fullGamesByRound: fullGamesByRound,
    liveScopes: liveScopes,
  );
});

class _RoundGrouping {
  const _RoundGrouping({
    required this.gamesByRound,
    required this.seenGameIdsPerRound,
    required this.upcomingPairingRoundIds,
    required this.representedSiblingIsLoading,
  });

  final Map<String, List<GamesTourModel>> gamesByRound;
  final Map<String, Set<String>> seenGameIdsPerRound;
  final Set<String> upcomingPairingRoundIds;
  final bool representedSiblingIsLoading;
}

typedef GamesTourRoundResolution = ({
  List<GamesAppBarModel> rounds,
  bool isLoading,
});

/// Resolves the round metadata required to group already-fetched games.
///
/// Kept as a pure seam so the loading transition can be replayed without a
/// running app or backend.
@visibleForTesting
GamesTourRoundResolution resolveGamesTourRounds({
  required AsyncValue<GamesAppBarViewModel> gamesAppBar,
  required List<Games> rawGames,
}) {
  final appBarRounds =
      gamesAppBar.valueOrNull?.gamesAppBarModels ?? const <GamesAppBarModel>[];
  final gameDerivedRounds = buildGameDerivedRoundModels(rawGames);
  if (appBarRounds.isNotEmpty) {
    return (
      rounds: fillMissingRoundStartsFromGames(appBarRounds, rawGames),
      isLoading: false,
    );
  }

  // Games and round metadata are fetched independently. A slow or stalled
  // round request must not cover boards that have already arrived with an
  // endless shimmer. The game rows carry enough round identity for a complete
  // temporary grouping; canonical metadata replaces it on the next rebuild.
  if (gameDerivedRounds.isNotEmpty) {
    return (rounds: gameDerivedRounds, isLoading: false);
  }

  if (gamesAppBar.isLoading || !gamesAppBar.hasValue) {
    return (rounds: const <GamesAppBarModel>[], isLoading: true);
  }

  return (rounds: const <GamesAppBarModel>[], isLoading: false);
}

/// Keep the empty state suppressed while a represented sibling stage is still
/// resolving, but never cover a stage that has already produced games.
bool shouldKeepGroupedGamesLoading({
  required bool representedSiblingIsLoading,
  required bool hasGroupedGames,
}) => representedSiblingIsLoading && !hasGroupedGames;

@visibleForTesting
bool shouldKeepPrioritySnapshotLoading({
  required bool isSearchMode,
  required bool hadGroupedGamesBeforeOrdering,
  required bool hasGroupedGamesAfterOrdering,
  required bool hasResolvedAutoPins,
  required bool isRefreshingAutoPins,
}) {
  if (isSearchMode || !hadGroupedGamesBeforeOrdering) return false;
  if (!hasResolvedAutoPins) return true;
  return isRefreshingAutoPins && !hasGroupedGamesAfterOrdering;
}

@visibleForTesting
List<GamesTourModel> sortTournamentRoundGamesByBoard(
  Iterable<GamesTourModel> games,
) {
  return sortTournamentRoundGamesByPriority(games: games);
}

bool _shouldIncludeGame(GameDisplayMode mode, GamesTourModel game) {
  switch (mode) {
    // Focus-on-live is sort-only; never drop finished boards from the list.
    // finished boards from the Games list.
    case GameDisplayMode.hideFinishedGames:
      return true;
    case GameDisplayMode.showfinishedGame:
      return game.gameStatus.isFinished;
    case GameDisplayMode.all:
      return true;
  }
}

/// Maps a game's round slug to the synthetic stage round id that
/// gamesAppBarProvider builds for round-slug derived knockout stages
/// (`knockout-stage-<tourId>-<stage>`). Only a stage-bearing slug is accepted;
/// generic legs such as `game-1` and `tiebreak-1-rapid-1` are deliberately not
/// promoted into independent tournament stages. New synthetic models use
/// [GamesAppBarModel.sourceRoundIds] and do not need this legacy fallback.
@visibleForTesting
String? roundSlugStageRoundId(String tourId, String? roundSlug) {
  final slug = roundSlug?.trim();
  if (slug == null || slug.isEmpty) return null;
  final stage = resolveLogicalKnockoutStage('', slug);
  return stage == null ? null : '$kKnockoutStagePrefix-$tourId-${stage.key}';
}

/// Whether a game row is renderable as an event board. Shared by the event
/// Games tab and the For You feed: placeholder rows (unresolved "?" players
/// or an unstarted position) must never surface as boards on either screen.
bool isEventBoardGameVisible(GamesTourModel game) {
  if (!_hasResolvedPlayer(game.whitePlayer) ||
      !_hasResolvedPlayer(game.blackPlayer)) {
    return false;
  }

  // A decided result is enough proof the game is real, even with no moves
  // (no-show / forfeit / defaulted boards) and even for virtual Gamebase
  // header-only PGN rows. Unstarted named pairings stay hidden via ongoing
  // status + start FEN.
  if (game.gameStatus.isFinished) {
    return true;
  }

  if (_hasPlayedPosition(game)) {
    return true;
  }

  // Do not turn unstarted pairings/placeholders into playable event boards.
  // Open rounds merge those pairings via [resolveNamedPairingsForRound].
  return false;
}

/// Whether [game] should be shown on the board list, including move-zero
/// pairings whose safety-net snapshot already reported `hasBegun`.
@visibleForTesting
bool isEventBoardGameShown(
  GamesTourModel game, {
  Set<String> begunGameIds = const <String>{},
}) =>
    isEventBoardGameVisible(game) ||
    (begunGameIds.contains(game.gameId) &&
        _hasResolvedPlayer(game.whitePlayer) &&
        _hasResolvedPlayer(game.blackPlayer));

/// Named pairings that belong on an open round even when some boards have
/// already started. Without this, one first move hides the rest of a live
/// team field (club cups, Olympiads, league matches).
@visibleForTesting
NamedPairingMerge resolveNamedPairingsForRound({
  required RoundStatus roundStatus,
  required Iterable<GamesTourModel> allGames,
  required String roundId,
  required Set<String> knownRoundIds,
  required String? defaultRoundId,
  required Set<String> alreadyVisibleGameIds,
  required bool Function(GamesTourModel game) includeGame,
  bool Function(GamesTourModel game)? belongsToRound,
}) {
  if (roundStatus == RoundStatus.completed) {
    return const NamedPairingMerge(gamesToAdd: [], markAsPairingOnly: false);
  }

  final hadVisiblePlayedGames = alreadyVisibleGameIds.isNotEmpty;
  final pairings =
      allGames
          .where(
            (game) =>
                (belongsToRound?.call(game) ??
                    pairingBelongsToRound(
                      game: game,
                      roundId: roundId,
                      knownRoundIds: knownRoundIds,
                      defaultRoundId: defaultRoundId,
                    )) &&
                includeGame(game) &&
                _hasResolvedPlayer(game.whitePlayer) &&
                _hasResolvedPlayer(game.blackPlayer),
          )
          .toList(growable: false)
        ..sort(_comparePairingsByBoardThenId);

  final gamesToAdd = [
    for (final game in pairings)
      if (!alreadyVisibleGameIds.contains(game.gameId)) game,
  ];

  return NamedPairingMerge(
    gamesToAdd: gamesToAdd,
    markAsPairingOnly: !hadVisiblePlayedGames && gamesToAdd.isNotEmpty,
  );
}

/// How a multi-stage knockout's stage row merges named pairings: the status
/// it merges with, and which named boards it may add.
typedef KnockoutStagePairingPolicy = ({
  RoundStatus status,
  bool Function(GamesTourModel game) includeGame,
});

bool _includeEveryPairing(GamesTourModel game) => true;

/// The named-pairing policy of a multi-stage knockout's stage row.
///
/// A match-play stage (Speed Chess Championship: one round file, one match a
/// day for a month) drops out of the live round list between match days and
/// turns `completed` 24 hours after its scheduled start. A completed row
/// merges no pairings, which would hide every match still to be played. Such
/// a row stays open while one of its match-play matches has not been played
/// at all (no result, no move) or is being played, and then merges only the
/// boards of those matches. A stale 0-move board beside a match that is
/// already decided (Women's Speed Chess Championship quarterfinals) stays
/// hidden. Every other row, and every completed stage without such a match,
/// keeps its own status and merges as before.
@visibleForTesting
KnockoutStagePairingPolicy namedPairingPolicyForKnockoutStage({
  required GamesAppBarModel round,
  required bool isKnockoutTournament,
  required Iterable<GamesTourModel> Function() stageGames,
}) {
  final asIs = (status: round.roundStatus, includeGame: _includeEveryPairing);
  if (round.roundStatus != RoundStatus.completed) return asIs;
  if (!isKnockoutTournament || !round.id.startsWith('$kKnockoutStagePrefix-')) {
    return asIs;
  }
  final named = stageGames()
      .where(
        (game) =>
            _hasResolvedPlayer(game.whitePlayer) &&
            _hasResolvedPlayer(game.blackPlayer),
      )
      .toList(growable: false);
  if (!named.any((game) => !game.effectiveGameStatus.isFinished)) return asIs;
  final matchPlayKeys = KnockoutMatchDetector.matchPlayMatchKeys(
    isKnockoutTournament: true,
    games: named,
  );
  if (matchPlayKeys.isEmpty) return asIs;

  final openGameIds = <String>{};
  for (final entry in KnockoutMatchDetector.groupByMatches(named).entries) {
    if (!matchPlayKeys.contains(entry.key)) continue;
    final games = entry.value;
    final notStarted = games.every(
      (game) =>
          !game.effectiveGameStatus.isFinished &&
          !KnockoutMatchDetector.matchPlayGameHasMoves(game),
    );
    if (notStarted || games.any(KnockoutMatchDetector.isMatchPlayGameLive)) {
      openGameIds.addAll(games.map((game) => game.gameId));
    }
  }
  if (openGameIds.isEmpty) return asIs;
  return (
    status: RoundStatus.ongoing,
    includeGame: (game) => openGameIds.contains(game.gameId),
  );
}

/// The status [namedPairingPolicyForKnockoutStage] merges a stage row with.
@visibleForTesting
RoundStatus namedPairingStatusForKnockoutStage({
  required GamesAppBarModel round,
  required bool isKnockoutTournament,
  required Iterable<GamesTourModel> Function() stageGames,
}) => namedPairingPolicyForKnockoutStage(
  round: round,
  isKnockoutTournament: isKnockoutTournament,
  stageGames: stageGames,
).status;

/// Mirrors the main grouping loop: a game whose round id matches no known
/// round is shown under the first round.
@visibleForTesting
bool pairingBelongsToRound({
  required GamesTourModel game,
  required String roundId,
  required Set<String> knownRoundIds,
  required String? defaultRoundId,
}) {
  if (game.roundId == roundId) return true;
  return defaultRoundId != null &&
      roundId == defaultRoundId &&
      !knownRoundIds.contains(game.roundId);
}

int _comparePairingsByBoardThenId(GamesTourModel left, GamesTourModel right) {
  final leftBoard = left.boardNr;
  final rightBoard = right.boardNr;
  if (leftBoard != null && rightBoard != null) {
    return leftBoard.compareTo(rightBoard);
  }
  if (leftBoard != null) return -1;
  if (rightBoard != null) return 1;
  return left.gameId.compareTo(right.gameId);
}

@immutable
class NamedPairingMerge {
  const NamedPairingMerge({
    required this.gamesToAdd,
    required this.markAsPairingOnly,
  });

  final List<GamesTourModel> gamesToAdd;
  final bool markAsPairingOnly;
}

bool _hasResolvedPlayer(PlayerCard player) {
  final normalized = player.name.trim().toLowerCase();
  if (normalized.isEmpty) return false;
  return normalized != '?' &&
      normalized != '??' &&
      normalized != 'tbd' &&
      normalized != 'tba' &&
      normalized != 'unknown';
}

bool _hasPlayedPosition(GamesTourModel game) {
  if (game.lastMove?.trim().isNotEmpty == true) return true;
  if (_pgnContainsMoves(game.pgn)) return true;
  final fen = game.fen?.trim();
  if (fen == null || fen.isEmpty) return false;
  return !_isInitialFen(fen);
}

final RegExp _pgnMoveNumberRe = RegExp(r'\b\d+\s*\.');
final RegExp _pgnUciMoveRe = RegExp(
  r'\b[a-h][1-8][a-h][1-8][qrbn]?\b',
  caseSensitive: false,
);
final RegExp _whitespaceRe = RegExp(r'\s+');

bool _pgnContainsMoves(String? pgn) {
  final text = pgn?.trim();
  if (text == null || text.isEmpty) return false;
  final withoutHeaders = text
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('['))
      .join(' ')
      .trim();
  return _pgnMoveNumberRe.hasMatch(withoutHeaders) ||
      _pgnUciMoveRe.hasMatch(withoutHeaders);
}

bool _isInitialFen(String fen) {
  final board = fen.split(_whitespaceRe).first;
  return board == 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR';
}
