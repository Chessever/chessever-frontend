import 'dart:async';
import 'dart:math';
import 'package:chessever2/providers/event_video_provider.dart';

import 'package:flutter/scheduler.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';
import 'games_app_bar_provider.dart'
    show pendingRoundNavigationProvider, userSelectedRoundProvider;
import 'initial_tour_round.dart';
import 'live_rounds_id_provider.dart';
import 'live_stream_holds.dart';

import 'package:chessever2/repository/local_storage/tournament/games/games_local_storage.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart'
    show liveCatchUpProvider;
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event.dart';
import 'package:chessever2/screens/standings/standings_builder.dart'
    show standingsGamesSignature;
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/tour_game_snapshot_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

export 'live_stream_holds.dart';

// The board switcher can enable card streams while this route is covered.
// Its switch must never restart the tournament-wide safety-net poll.
final tournamentDetailVisibleProvider = StateProvider((ref) => false);
final tournamentDataActiveProvider = Provider<bool>(
  (ref) =>
      ref.watch(tournamentDetailVisibleProvider) &&
      ref.watch(shouldStreamProvider),
);
final liveGameCardsPauseReasonsProvider = StateProvider<Set<String>>(
  (ref) => const <String>{},
);
final liveGameCardsPausedProvider = Provider<bool>(
  (ref) => ref.watch(liveGameCardsPauseReasonsProvider).isNotEmpty,
);

void setLiveGameCardsPaused(
  WidgetRef ref, {
  required String reason,
  required bool paused,
}) {
  setLiveGameCardsPausedWithNotifier(
    ref.read(liveGameCardsPauseReasonsProvider.notifier),
    reason: reason,
    paused: paused,
  );
}

void setLiveGameCardsPausedWithNotifier(
  StateController<Set<String>> notifier, {
  required String reason,
  required bool paused,
}) {
  if (reason.isEmpty) return;

  // A list that closes while it still moves lets the cards go from its
  // dispose, where no provider may change: right after the frame then.
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    Future<void>(() {
      if (!notifier.mounted) return;
      setLiveGameCardsPausedWithNotifier(
        notifier,
        reason: reason,
        paused: paused,
      );
    });
    return;
  }

  final current = notifier.state;
  final hasReason = current.contains(reason);
  if (paused == hasReason) return;

  if (paused) {
    notifier.state = <String>{...current, reason};
  } else {
    notifier.state = <String>{...current}..remove(reason);
  }
}

bool _usesLiveEventData(TournamentDetailScreenMode mode) =>
    mode == TournamentDetailScreenMode.about ||
    mode == TournamentDetailScreenMode.games ||
    mode == TournamentDetailScreenMode.bracket ||
    mode == TournamentDetailScreenMode.standings ||
    mode == TournamentDetailScreenMode.players;

@visibleForTesting
List<Games> retainGamesAcrossTransientEmptyRefresh(
  List<Games> currentGames,
  List<Games> incomingGames,
) {
  if (currentGames.isNotEmpty && incomingGames.isEmpty) {
    return currentGames;
  }
  return incomingGames;
}

/// When each of an event's rounds starts, by round id: as the last visit saved
/// them until the round list is read. [GamesTourNotifier] writes it.
final eventRoundStartsProvider = StateProvider.autoDispose
    .family<Map<String, DateTime?>, String>((ref, tourId) => const {});

/// Game IDs in [tourId] that loaded at move zero in the roster and whose
/// safety-net read has since reported `last_move_time != null` (`hasBegun`).
/// Kept out of band so non-knockout events do not rebuild when a pairing
/// begins; [GamesTourNotifier] maintains it.
final begunTourGamesProvider = StateProvider.autoDispose
    .family<Set<String>, String>((ref, tourId) => const <String>{});

@visibleForTesting
Set<String> computeBegunTourGameIds({
  required Set<String> known,
  required List<Games> held,
  required Map<String, TourGameSafetyNetSnapshot> safetyById,
  required bool whole,
}) {
  final heldById = {for (final game in held) game.id: game};
  final next = <String>{};
  if (!whole) {
    for (final id in known) {
      if (safetyById.containsKey(id)) continue;
      final game = heldById[id];
      if (game != null && game.lastMove?.trim().isNotEmpty != true) {
        next.add(id);
      }
    }
  }
  for (final game in held) {
    if (game.lastMove?.trim().isNotEmpty == true) continue;
    if (safetyById[game.id]?.hasBegun ?? false) {
      next.add(game.id);
    }
  }
  return next;
}

@visibleForTesting
Set<String> pruneBegunTourGameIds({
  required Set<String> known,
  required List<Games> games,
  Map<String, TourGameSafetyNetSnapshot>? safetyById,
}) {
  if (known.isEmpty && safetyById == null) return known;
  final next = <String>{};
  for (final game in games) {
    if (game.lastMove?.trim().isNotEmpty == true) continue;
    final snapshot = safetyById?[game.id];
    if (snapshot != null) {
      if (snapshot.hasBegun) next.add(game.id);
    } else if (known.contains(game.id)) {
      next.add(game.id);
    }
  }
  return next;
}

/// Whether [saved], a whole event, is still whole once a fresh read of
/// [freshRoundIds] joins it: every other round that began is there with its
/// results. Where one is missing or was left in play, totals counted from the
/// two together would be short.
@visibleForTesting
bool savedCatalogStaysComplete({
  required List<Games> saved,
  required Set<String> freshRoundIds,
  required Map<String, DateTime?> roundStarts,
  required DateTime now,
}) {
  final isOver = <String, bool>{};
  for (final game in saved) {
    isOver[game.roundId] =
        (isOver[game.roundId] ?? true) &&
        GameStatus.fromString(game.status).isFinished;
  }
  return isOver.isNotEmpty &&
      isOver.keys.every(roundStarts.containsKey) &&
      roundStarts.entries.every(
        (round) =>
            freshRoundIds.contains(round.key) ||
            (round.value?.isAfter(now) ?? false) ||
            (isOver[round.key] ?? false),
      );
}

final gamesTourProvider =
    AutoDisposeStateNotifierProvider.family<
      GamesTourNotifier,
      AsyncValue<List<Games>>,
      String
    >((ref, tourId) => GamesTourNotifier(ref: ref, tourId: tourId));

/// Consumers calculating event totals must never use the early round preview.
/// Errors in the background catalog surface here without blanking visible games.
final completeGamesTourProvider = Provider.autoDispose
    .family<AsyncValue<List<Games>>, String>((ref, tourId) {
      final games = ref.watch(gamesTourProvider(tourId));
      final loader = ref.read(gamesTourProvider(tourId).notifier);
      if (loader.isCatalogComplete) return games;
      final error = loader.catalogError;
      if (error != null) return AsyncValue.error(error, StackTrace.current);
      return const AsyncValue.loading();
    });

/// Awaitable complete catalog for standings. The preview never resolves this
/// future, so a loading/error state cannot become a table of partial totals.
final completeGamesTourFutureProvider = FutureProvider.autoDispose
    .family<List<Games>, String>((ref, tourId) {
      ref.watch(
        completeGamesTourProvider(tourId).select(standingsGamesSignature),
      );
      final complete = ref.read(completeGamesTourProvider(tourId));
      if (complete.hasValue) return complete.requireValue;
      if (complete.hasError) {
        Error.throwWithStackTrace(complete.error!, complete.stackTrace!);
      }
      return ref
          .read(gamesTourProvider(tourId).notifier)
          .waitForCompleteCatalog();
    });

/// Notifier that manages the list of games for a tournament.
///
/// **Architecture:**
/// - A complete round paints first, followed by the complete tour catalog
/// - It does NOT maintain individual Supabase Realtime streams per game
/// - Its safety net periodically fetches standings fields without PGN/FEN;
///   a full snapshot is fetched only when game membership changes
/// - Individual game cards use `liveGameCardProvider` with `.autoDispose`
///   to get realtime updates only for VISIBLE games
/// - When a game card scrolls out of view, its stream is disposed
///
/// This approach minimizes Supabase Realtime connections while still
/// providing instant updates for games the user is actively viewing.
class GamesTourNotifier extends StateNotifier<AsyncValue<List<Games>>> {
  GamesTourNotifier({required this.ref, required this.tourId})
    : super(const AsyncValue.loading()) {
    // Kept as long as the games are.
    ref.listen(eventRoundStartsProvider(tourId), (_, _) {});
    ref.listen(begunTourGamesProvider(tourId), (_, _) {});
    _loadFinished = _loadInitialGames();
    ref.onCancel(() {
      _observed = false;
      _stopPeriodicRefresh();
    });
    ref.onResume(() {
      _observed = true;
      _startPeriodicRefresh();
    });

    // Listen to shouldStreamProvider changes
    _shouldStreamListener = ref.listen<bool>(tournamentDataActiveProvider, (
      previous,
      next,
    ) {
      if (next && _isEventDataTabVisible) {
        _startPeriodicRefresh();
      } else {
        _stopPeriodicRefresh();
      }
    });
    _selectedModeListener = ref.listen<TournamentDetailScreenMode>(
      selectedTourModeProvider,
      (_, next) {
        if (_usesLiveEventData(next) &&
            ref.read(tournamentDataActiveProvider)) {
          _startPeriodicRefresh();
        } else {
          _stopPeriodicRefresh();
        }
      },
    );
    _primaryTourListener = ref.listen<String?>(
      tourDetailScreenProvider.select(
        (value) => value.valueOrNull?.aboutTourModel.id,
      ),
      (previous, next) {
        if (previous == next || !_shouldRunSafetyNet) return;
        _startPeriodicRefresh();
      },
    );
    // Entering or leaving the Combined list changes this tour's cadence.
    _combinedListener = ref.listen<Set<String>>(combinedLiveTourIdsProvider, (
      previous,
      next,
    ) {
      final wasCombined = previous?.contains(tourId) ?? false;
      if (wasCombined == next.contains(tourId)) return;
      // Riverpod calls this while it is still flushing the providers that
      // turned Combined on or off. Reading them from here (the safety-net
      // checks do) re-enters that flush: "Concurrent modification during
      // iteration" on leaving Combined. Act once the flush is done.
      Future.microtask(() {
        if (!mounted || !_shouldRunSafetyNet) return;
        _startPeriodicRefresh();
      });
    });
  }

  final Ref ref;
  final String tourId;
  late Future<void> _loadFinished;
  bool isCatalogComplete = false;
  Object? catalogError;
  int _loadGeneration = 0;
  ProviderSubscription? _shouldStreamListener;
  ProviderSubscription? _selectedModeListener;
  ProviderSubscription? _primaryTourListener;
  ProviderSubscription? _combinedListener;
  Timer? _refreshTimer;
  bool _refreshLoopActive = false;
  bool _safetyNetRefreshInFlight = false;
  int _refreshGeneration = 0;
  int _resultRevision = 0;
  bool _observed = true;
  bool _reconcilePending = false;
  StreamSubscription<TourGameSafetyNetSnapshot?>? _standingsSubscription;
  Timer? _reconcileTimer;

  /// The event's rounds as the last full load had them.
  Map<String, DateTime?> get _roundStarts =>
      ref.read(eventRoundStartsProvider(tourId));
  set _roundStarts(Map<String, DateTime?> starts) =>
      ref.read(eventRoundStartsProvider(tourId).notifier).state = starts;
  final Map<String, DateTime> _followRoundUntil = <String, DateTime>{};
  int _checksUntilWholeEvent = 0;
  DateTime? _wholeEventReadAt;

  /// Whether the server has listed the whole event on this visit: not this
  /// phone's copy, and not the opening round alone.
  bool get hasReadWholeEvent => _wholeEventReadAt != null;

  /// Live rounds that a whole read did not find in this event.
  final Set<String> _otherLiveRounds = <String>{};

  /// The event's rounds, whenever the round list has read them. A new one, such
  /// as a tie-break, is worth a look at the whole event.
  void noteRounds(Iterable<Round> rounds) {
    final known = _roundStarts;
    final isNew = rounds.any((round) => !known.containsKey(round.id));
    final starts = {for (final round in rounds) round.id: round.startsAt};
    if (!mapEquals(starts, known)) {
      _roundStarts = starts;
      unawaited(ref.read(gamesLocalStorage).saveRoundStarts(tourId, starts));
    }
    if (isNew) _checksUntilWholeEvent = 0;
  }

  Future<void> _loadInitialGames() async {
    final generation = ++_loadGeneration;
    _stopPeriodicRefresh();
    bool isCurrent() => mounted && generation == _loadGeneration;
    final visibleGames = state.valueOrNull ?? const <Games>[];
    var networkFinished = false;
    var roundPublished = false;
    catalogError = null;
    try {
      // Gamebase-only event (sentinel tour id): build games from the cached
      // gamebase event view; these are finished games with no live feed, so
      // skip the Supabase fetch/cache and the periodic refresh entirely.
      if (isVirtualGamebaseId(tourId)) {
        final virtualKey = virtualEventKeyFromId(tourId);
        final view = virtualKey == null
            ? null
            : await ref.read(
                gamebaseEventViewProvider(
                  GamebaseEventViewRequest(
                    eventName: virtualKey.eventName,
                    site: virtualKey.site,
                    slug: virtualKey.slug,
                  ),
                ).future,
              );
        if (isCurrent()) {
          isCatalogComplete = true;
          state = AsyncValue.data(
            view == null
                ? const <Games>[]
                : virtualGamesFromView(view, virtualId: tourId),
          );
        }
        return;
      }

      final gamesLocalStorageProvider = ref.read(gamesLocalStorage);
      if (visibleGames.isEmpty) {
        // Its rounds' starts come with it: the flames need their order.
        unawaited(
          gamesLocalStorageProvider.getRoundStarts(tourId).then((starts) {
            if (isCurrent() && starts.isNotEmpty && _roundStarts.isEmpty) {
              _roundStarts = starts;
            }
          }),
        );
        // A saved complete roster can paint while the fresh request runs.
        // Never let a slow disk read replace a newer network result.
        unawaited(
          gamesLocalStorageProvider.getCachedGames(tourId).then((cached) {
            if (isCurrent() &&
                !networkFinished &&
                !roundPublished &&
                cached.isNotEmpty) {
              isCatalogComplete = true;
              state = AsyncValue.data(cached);
            }
          }),
        );
      }
      String? priorityRoundId;
      try {
        final rounds = await ref
            .read(roundRepositoryProvider)
            .getRoundsByTourId(tourId);
        if (!isCurrent()) return;
        noteRounds(rounds);
        final selection = ref.read(userSelectedRoundProvider);
        priorityRoundId = initialTourRoundId(
          rounds: rounds,
          now: DateTime.now(),
          requestedRoundId:
              ref.read(pendingRoundNavigationProvider) ??
              (selection?.userSelected == true ? selection!.id : null),
          liveRoundIds: ref.exists(liveRoundsIdProvider)
              ? ref.read(liveRoundsIdProvider).valueOrNull ?? const []
              : const [],
        );
        // Fetch metadata while the roster loads, with the opening round first.
        ref.read(eventVideoMetadataProvider.notifier).prefetch([
          if (priorityRoundId != null)
            EventVideoKey(tourId: tourId, roundId: priorityRoundId),
          for (final round in rounds)
            EventVideoKey(tourId: tourId, roundId: round.id),
        ]);
        priorityRoundId ??=
            (await ref
                    .read(roundRepositoryProvider)
                    .getLatestRoundByLastMove(tourId))
                ?.id;
      } catch (_) {
        // Round metadata is an optimization, not a prerequisite for the catalog.
      }
      if (!isCurrent()) return;
      final games = await gamesLocalStorageProvider.fetchAndSaveGames(
        tourId,
        priorityRoundId: priorityRoundId,
        rethrowErrors: true,
        onPriorityRound: (roundGames) {
          if (!isCurrent()) return;
          roundPublished = true;
          final current = state.valueOrNull ?? const <Games>[];
          final roundIds = roundGames.map((game) => game.roundId).toSet();
          isCatalogComplete =
              isCatalogComplete &&
              savedCatalogStaysComplete(
                saved: current,
                freshRoundIds: roundIds,
                roundStarts: _roundStarts,
                now: clock.now(),
              );
          state = AsyncValue.data([
            ...roundGames,
            ...current.where((game) => !roundIds.contains(game.roundId)),
          ]);
        },
        // Yield a frame after publishing the preview before starting the
        // remaining catalog and its correctness fallbacks.
        afterPriorityRound: () => SchedulerBinding.instance.endOfFrame,
      );
      networkFinished = true;

      if (isCurrent()) {
        if (games.isEmpty &&
            !isCatalogComplete &&
            (state.valueOrNull?.isNotEmpty ?? false)) {
          throw StateError(
            'Complete catalog unavailable; retaining round preview',
          );
        }
        isCatalogComplete = true;
        _wholeEventReadAt = clock.now();
        _otherLiveRounds.addAll(_liveRoundIds);
        final retained = retainGamesAcrossTransientEmptyRefresh(
          state.valueOrNull ?? visibleGames,
          games,
        );
        state = AsyncValue.data(retained);
        _setBegun(
          pruneBegunTourGameIds(
            known: ref.read(begunTourGamesProvider(tourId)),
            games: retained,
          ),
        );

        // Only start periodic refresh if streaming is enabled
        if (_shouldRunSafetyNet) {
          _startPeriodicRefresh();
        }
      }
    } catch (error, stackTrace) {
      if (isCurrent()) {
        catalogError = error;
        // A manual or automatic refresh must not blank already-visible boards
        // because one request failed. Initial-load errors still surface.
        if ((state.valueOrNull ?? visibleGames).isEmpty) {
          state = AsyncValue.error(error, stackTrace);
        } else {
          state = AsyncValue.data(state.valueOrNull ?? visibleGames);
          debugPrint(
            '🔥 GamesTourNotifier: Keeping visible games after refresh error: '
            '$error',
          );
        }
      }
    } finally {
      networkFinished = true;
    }
  }

  // Per-MOVE updates for visible games come from batched Supabase Realtime
  // channels (see liveGameCardProvider / LiveGamesBatchKey), NOT this poll.
  // This timer is only a slow safety net for set-level changes the per-game
  // streams don't cover: newly added games, round rollovers, completions that
  // arrive while a card is off-screen. Keep the selected tour responsive, but
  // avoid starting a synchronized network loop for every sibling stage in
  // multi-stage events.
  //
  // The Combined list shows every category of the event at once, so each of
  // its tours is on screen without being the selected one. They poll between
  // the two: often enough that a new round in any category shows up promptly,
  // staggered so a dozen categories do not fire in the same second.
  //
  // Most checks read only the rounds a result can come to now
  // ([_changingRounds]); one in about a minute reads the whole event for
  // corrections, new pairings and boards that moved to another round.
  static const Duration _primarySafetyNetInterval = Duration(seconds: 10);
  static const Duration _combinedSafetyNetInterval = Duration(seconds: 12);
  static const Duration _siblingSafetyNetInterval = Duration(seconds: 45);
  static const Duration _primaryFirstSafetyNetDelay = Duration(seconds: 2);
  static const Duration _combinedFirstSafetyNetDelayBase = Duration(seconds: 3);
  static const Duration _siblingFirstSafetyNetDelayBase = Duration(seconds: 24);
  static const Duration _wholeEventInterval = Duration(minutes: 1);

  /// A round whose last game ended is still followed this long: a correction
  /// or a late board most often comes right then.
  static const Duration _followFinishedRound = Duration(minutes: 10);

  bool get _isPrimaryTour {
    final primaryTourId = ref
        .read(tourDetailScreenProvider)
        .valueOrNull
        ?.aboutTourModel
        .id;
    return primaryTourId != null &&
        primaryTourId.isNotEmpty &&
        primaryTourId == tourId;
  }

  bool get _isEventDataTabVisible =>
      _usesLiveEventData(ref.read(selectedTourModeProvider));

  bool get _shouldRunSafetyNet =>
      _observed &&
      ref.read(tournamentDataActiveProvider) &&
      _isEventDataTabVisible;

  int get _stableTourJitterSeconds {
    var hash = 0;
    for (final codeUnit in tourId.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0x7fffffff;
    }
    return hash % 12;
  }

  bool get _isCombinedTour =>
      ref.read(combinedLiveTourIdsProvider).contains(tourId);

  Duration get _safetyNetInterval {
    if (_isPrimaryTour) return _primarySafetyNetInterval;
    return _isCombinedTour
        ? _combinedSafetyNetInterval
        : _siblingSafetyNetInterval;
  }

  Duration get _firstSafetyNetDelay {
    if (_isPrimaryTour) return _primaryFirstSafetyNetDelay;
    final jitter = Duration(seconds: _stableTourJitterSeconds);
    return _isCombinedTour
        ? _combinedFirstSafetyNetDelayBase + jitter
        : _siblingFirstSafetyNetDelayBase + jitter;
  }

  void _startPeriodicRefresh() {
    // Gamebase-only events are finished with no live feed; never poll Supabase
    // for them (it would return nothing and wipe the synthesized games).
    if (isVirtualGamebaseId(tourId) ||
        !_shouldRunSafetyNet ||
        !isCatalogComplete ||
        state.valueOrNull == null) {
      return;
    }

    _stopPeriodicRefresh();

    final interval = _safetyNetInterval;
    final firstDelay = _firstSafetyNetDelay;
    // At random within the first minute, so that open apps do not ask together,
    // but at once on a return after a longer time elsewhere.
    final readAt = _wholeEventReadAt;
    final isRecent =
        readAt != null &&
        clock.now().difference(readAt).abs() < _wholeEventInterval;
    _checksUntilWholeEvent = isRecent
        ? 1 + Random().nextInt(_checksPerWholeEvent - 1)
        : 0;
    _refreshLoopActive = true;
    final generation = ++_refreshGeneration;

    // Games has visible-card streams already, and About only needs the slow
    // safety-net poll so a 200-player Blitz round does not stream move-level
    // Postgres changes to clients watching the race picture. Aggregate tabs
    // keep the channel for instant result updates across every board.
    final mode = ref.read(selectedTourModeProvider);
    if (mode != TournamentDetailScreenMode.games &&
        mode != TournamentDetailScreenMode.about) {
      _standingsSubscription = ref
          .read(gameRepositoryProvider)
          .watchTourStandingsChanges(tourId)
          .listen(
            (fresh) {
              if (!_isRefreshActive(generation)) return;
              final games = state.valueOrNull;
              if (games == null) return;
              final index = fresh == null
                  ? -1
                  : games.indexWhere((game) => game.id == fresh.id);
              if (index < 0) {
                _scheduleReconciliation(generation);
                return;
              }
              if (!fresh!.differsFrom(games[index])) return;
              _resultRevision++;
              state = AsyncValue.data([
                for (var i = 0; i < games.length; i++)
                  i == index ? _mergeResult(games[i], fresh) : games[i],
              ]);
              _refreshSourceStandings();
            },
            onError: (Object error) {
              // Polling repairs missed events while the channel reconnects.
              if (_isRefreshActive(generation)) {
                _scheduleReconciliation(generation);
              }
            },
          );
    }

    _refreshTimer = Timer(firstDelay, () async {
      await _checkForNewGames(generation);
      if (!_isRefreshActive(generation)) return;

      _refreshTimer = Timer.periodic(interval, (_) async {
        if (!_isRefreshActive(generation)) return;
        await _checkForNewGames(generation);
      });
    });

    debugPrint(
      '🔥 GamesTourNotifier: Started safety-net refresh '
      '(${interval.inSeconds}s interval, first in ${firstDelay.inSeconds}s) '
      'for tour $tourId',
    );
  }

  void _refreshSourceStandings() {
    ref.read(tourDetailScreenProvider.notifier).scheduleStandingsRefresh();
  }

  void _scheduleReconciliation(int generation) {
    // Coalesce a batch of newly paired boards into one paginated snapshot.
    if (_reconcileTimer?.isActive == true) return;
    _reconcileTimer = Timer(const Duration(milliseconds: 200), () {
      _reconcilePending = true;
      unawaited(_checkForNewGames(generation));
    });
  }

  void _stopPeriodicRefresh() {
    _refreshLoopActive = false;
    _refreshGeneration += 1;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _reconcileTimer?.cancel();
    _reconcileTimer = null;
    _reconcilePending = false;
    final subscription = _standingsSubscription;
    _standingsSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    debugPrint(
      '🔥 GamesTourNotifier: Stopped periodic refresh for tour $tourId',
    );
  }

  bool _isRefreshActive(int generation) =>
      mounted &&
      _refreshLoopActive &&
      generation == _refreshGeneration &&
      _shouldRunSafetyNet;

  int get _checksPerWholeEvent => max(
    2,
    (_wholeEventInterval.inSeconds / _safetyNetInterval.inSeconds).round(),
  );

  /// A league can publish every pairing of the season, and a board can stay
  /// without a result for good: neither changes every few seconds.
  static bool _isPlayedAround(DateTime start, DateTime now) =>
      start.isAfter(now.subtract(const Duration(hours: 18))) &&
      start.isBefore(now.add(const Duration(hours: 2)));

  List<String> get _liveRoundIds =>
      // Only while something else keeps it: reading it alone would open and
      // close a live channel at every check.
      ref.exists(liveRoundsIdProvider)
      ? ref.read(liveRoundsIdProvider).valueOrNull ?? const <String>[]
      : const <String>[];

  /// The rounds a new result, pairing or board can come to now.
  Set<String> _changingRounds(List<Games> games) {
    final now = clock.now();
    final roundStarts = _roundStarts;
    final withGames = <String>{};
    for (final game in games) {
      withGames.add(game.roundId);
      if (GameStatus.fromString(game.status).isFinished) continue;
      final start = roundStarts[game.roundId];
      if (start == null || _isPlayedAround(start, now)) {
        _followRoundUntil[game.roundId] = now.add(_followFinishedRound);
      }
    }
    _followRoundUntil.removeWhere((_, until) => !until.isAfter(now));
    return {
      ..._followRoundUntil.keys,
      // The server knows, whatever this phone's clock or a start time says.
      ..._liveRoundIds.where(
        (id) => withGames.contains(id) || roundStarts.containsKey(id),
      ),
      // Its pairings can be published any moment.
      for (final MapEntry(key: id, value: start) in roundStarts.entries)
        if (!withGames.contains(id) &&
            start != null &&
            _isPlayedAround(start, now))
          id,
    };
  }

  Future<void> _checkForNewGames(int generation) async {
    if (!_isRefreshActive(generation) || _safetyNetRefreshInFlight) return;
    final currentGames = state.valueOrNull;
    if (currentGames == null) return;
    // A round can be live before this page has heard of it.
    final unknownLive = _liveRoundIds
        .where(
          (id) =>
              !_otherLiveRounds.contains(id) &&
              !_roundStarts.containsKey(id) &&
              !currentGames.any((game) => game.roundId == id),
        )
        .toList(growable: false);
    final whole =
        _reconcilePending ||
        _checksUntilWholeEvent <= 0 ||
        unknownLive.isNotEmpty;
    final rounds = whole ? null : _changingRounds(currentGames);
    _checksUntilWholeEvent = whole
        ? _checksPerWholeEvent - 1
        : _checksUntilWholeEvent - 1;
    if (rounds != null && rounds.isEmpty) return;
    _safetyNetRefreshInFlight = true;
    _reconcilePending = false;
    final revision = _resultRevision;
    try {
      final safetySnapshots = await ref
          .read(gameRepositoryProvider)
          .getTourGamesSafetyNet(tourId, roundIds: rounds)
          .timeout(const Duration(seconds: 12));
      if (whole) {
        _wholeEventReadAt = clock.now();
        _otherLiveRounds.addAll(unknownLive);
      }
      if (!_isRefreshActive(generation)) return;
      ref.read(liveCatchUpProvider).noteBegun([
        for (final snapshot in safetySnapshots)
          if (snapshot.hasBegun) snapshot.id,
      ]);
      // A result received after this HTTP read began is newer than its snapshot.
      if (revision != _resultRevision) {
        if (whole) _reconcilePending = true;
        return;
      }

      final currentById = {for (final game in currentGames) game.id: game};
      final safetyById = {
        for (final snapshot in safetySnapshots) snapshot.id: snapshot,
      };
      final asked = rounds == null
          ? currentGames
          : currentGames.where((game) => rounds.contains(game.roundId));
      if (rounds != null &&
          asked.any((game) => !safetyById.containsKey(game.id))) {
        // Gone from its round: only the whole event tells where to.
        _checksUntilWholeEvent = 0;
      }
      final membershipChanged =
          (rounds == null && safetyById.length != currentById.length) ||
          safetyById.keys.any((id) => !currentById.containsKey(id));

      if (membershipChanged) {
        await _refreshAfterMembershipChange(
          currentGames,
          generation,
          revision,
          safetyById: safetyById,
        );
        return;
      }

      var hasChanges = false;
      final mergedGames = <Games>[];
      for (final current in currentGames) {
        final fresh = safetyById[current.id];
        if (fresh == null) {
          if (rounds != null) mergedGames.add(current);
          continue;
        }
        if (fresh.differsFrom(current)) {
          hasChanges = true;
        }
        mergedGames.add(_mergeResult(current, fresh));
      }

      if (!_isRefreshActive(generation)) return;
      _noteBegun(
        hasChanges ? mergedGames : currentGames,
        safetyById,
        whole: whole,
      );
      if (hasChanges) {
        state = AsyncValue.data(mergedGames);
        _refreshSourceStandings();
      }
    } catch (error) {
      // Suppress noise from races where the notifier is disposed mid-await.
      if (!mounted) return;
      // At the check after the next: results come first when only the large
      // read fails.
      if (whole) _checksUntilWholeEvent = 1;
      debugPrint('🔥 GamesTourNotifier: Error checking for new games: $error');
    } finally {
      _safetyNetRefreshInFlight = false;
      if (_reconcilePending && _shouldRunSafetyNet) {
        _scheduleReconciliation(_refreshGeneration);
      }
    }
  }

  void _setBegun(Set<String> next) {
    final controller = ref.read(begunTourGamesProvider(tourId).notifier);
    if (setEquals(next, controller.state)) return;
    controller.state = Set<String>.unmodifiable(next);
  }

  void _noteBegun(
    List<Games> held,
    Map<String, TourGameSafetyNetSnapshot> safetyById, {
    required bool whole,
  }) {
    _setBegun(
      computeBegunTourGameIds(
        known: ref.read(begunTourGamesProvider(tourId)),
        held: held,
        safetyById: safetyById,
        whole: whole,
      ),
    );
  }

  Future<void> _refreshAfterMembershipChange(
    List<Games> currentGames,
    int generation,
    int revision, {
    required Map<String, TourGameSafetyNetSnapshot> safetyById,
  }) async {
    final freshGames = await ref
        .read(gamesLocalStorage)
        .fetchAndSaveGames(tourId, forceRefresh: true, rethrowErrors: true)
        .timeout(const Duration(seconds: 12));
    if (!_isRefreshActive(generation)) return;
    if (revision != _resultRevision) {
      _reconcilePending = true;
      return;
    }

    debugPrint(
      '🔥 GamesTourNotifier: Detected game count change! Current: '
      '${currentGames.length}, Fresh: ${freshGames.length}',
    );
    final currentById = {for (final game in currentGames) game.id: game};
    final mergedGames = freshGames
        .map((fresh) {
          final current = currentById[fresh.id];
          if (current == null) return fresh;
          return _mergeResult(
            current,
            TourGameSafetyNetSnapshot(
              id: fresh.id,
              roundId: fresh.roundId,
              roundSlug: fresh.roundSlug,
              status: fresh.status,
              players: fresh.players,
              boardNr: fresh.boardNr,
            ),
            freshGame: fresh,
          );
        })
        .toList(growable: false);
    final retained = retainGamesAcrossTransientEmptyRefresh(
      currentGames,
      mergedGames,
    );
    state = AsyncValue.data(retained);
    _setBegun(
      pruneBegunTourGameIds(
        known: ref.read(begunTourGamesProvider(tourId)),
        games: retained,
        safetyById: safetyById,
      ),
    );
    _refreshSourceStandings();
  }

  Games _mergeResult(
    Games current,
    TourGameSafetyNetSnapshot update, {
    Games? freshGame,
  }) {
    if (update.status != null && update.status != current.status) {
      // A mounted card's snapshot predates the result (or its correction).
      final snapshot = tourGameSnapshotProvider(current.id);
      if (ref.exists(snapshot)) ref.invalidate(snapshot);
      if (GameStatus.fromString(update.status).isFinished &&
          !GameStatus.fromString(current.status).isFinished) {
        // The result-only poll can finish a pairing still at move zero in
        // the roster. Let visible cards fetch the played position.
        return freshGame ??
            update.mergeInto(current).copyWith(isPgnDeferred: true);
      }
    }
    return update.mergeInto(current);
  }

  Future<List<Games>> waitForCompleteCatalog() async {
    await _loadFinished;
    if (!mounted) throw StateError('Tournament closed while loading');
    if (!isCatalogComplete) {
      throw catalogError ?? StateError('Catalog unavailable');
    }
    return state.requireValue;
  }

  Future<void> refreshGames() async {
    await _loadFinished;
    if (!mounted) return;
    _loadFinished = _loadInitialGames();
    await _loadFinished;
  }

  @override
  void dispose() {
    _stopPeriodicRefresh();
    _shouldStreamListener?.close();
    _selectedModeListener?.close();
    _primaryTourListener?.close();
    _combinedListener?.close();
    super.dispose();
  }
}
