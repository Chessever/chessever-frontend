import 'dart:async';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/error_logger_provider.dart';
import 'package:chessever2/providers/event_pin_refresh_provider.dart';
import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/for_you_games_logic.dart';
import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/local_storage/for_you/for_you_feed_local_storage.dart';
import 'package:chessever2/repository/local_storage/tournament/games/pin_games_local_storage.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever2/screens/group_event/providers/home_live_first_provider.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_tour_id_provider.dart';
import 'package:chessever2/utils/startup_trace.dart';
import 'package:chessever2/utils/transient_request_retry.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/widgets/event_card/event_next_round_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const int kGamesPerEvent = 4;
const int _kPageSize = 20;
const Duration _kForYouStaleThreshold = Duration(minutes: 5);

/// How often Today, while on screen, asks which boards are in play.
const Duration kForYouLiveBoardCheckInterval = Duration(seconds: 20);

/// A board is in play with a move this recent; the same window
/// `get_for_you_top_games` uses to rank live boards first.
const Duration _kForYouLiveBoardWindow = Duration(minutes: 120);

/// The most live events one check covers.
const int _kForYouLiveBoardCheckEventLimit = 40;

/// Upper bound for each of the check's two light reads.
const Duration _kForYouLiveBoardCheckTimeout = Duration(seconds: 6);

/// Upper bound for one feed or board RPC. Both answer in well under a second;
/// without a bound, a request that never settles (a dead connection, or one
/// iOS froze while the app was suspended) leaves the feed loading forever,
/// and every later refresh queues behind it.
const Duration _kForYouRequestTimeout = Duration(seconds: 15);

/// A feed or board RPC that times out is sent once more before Today shows
/// its error. The usual cause is not the RPC: on some networks (TurkNet via
/// Cloudflare Istanbul, 2026-10-28) a connection to Supabase hangs ~20 s, and
/// when the hung request is the launch token refresh every request waits on
/// it. The second attempt goes out once the refresh has settled.
const List<Duration> _kForYouRetryDelays = [Duration(milliseconds: 500)];

/// A page fetch is at most two retried requests, four timed attempts. One
/// still in flight after longer than that, by the wall clock, spent the gap
/// suspended, and its timeout timer may not have caught up yet; the next
/// resume or refresh replaces it rather than waiting.
const Duration _kForYouStalledFetchAge = Duration(seconds: 65);

/// How long Today waits before asking again for a next page that failed
/// [failures] times in a row: 2 s, doubling, at most a minute. The first
/// page is never held back; the reader's refresh asks for it at once.
@visibleForTesting
Duration forYouLoadMoreBackoff(int failures) {
  const steps = [2, 4, 8, 16, 32, 60];
  return Duration(seconds: steps[(failures - 1).clamp(0, steps.length - 1)]);
}

/// Today's filters: none. Today has no filter of its own (its Filters
/// button is gone), and the Events page's ([eventAppliedFilterProvider],
/// still also exported as `forYouAppliedFilterProvider`) belong to the
/// Events page alone. Today's page fetch, the saved feed it is keyed by and
/// the events in play it counts for Live first all read these, so the
/// three always agree, whatever the Events page is filtered to.
const FilterPopupState todayFeedFilters = defaultFilterPopupState;

/// Disk budget for the saved feed at launch, where it races the network.
const Duration _kForYouLaunchCacheBudget = Duration(milliseconds: 250);

/// Disk budget after a failed fetch, when the saved feed is all there is.
const Duration _kForYouFallbackCacheBudget = Duration(seconds: 1);

enum ForYouVisibilityRefresh { topGames, fullFeed }

@visibleForTesting
ForYouVisibilityRefresh resolveForYouVisibilityRefresh({
  required DateTime? lastFeedRefreshAt,
  required DateTime now,
  required Duration maxFeedAge,
}) {
  if (lastFeedRefreshAt == null ||
      now.difference(lastFeedRefreshAt) >= maxFeedAge) {
    return ForYouVisibilityRefresh.fullFeed;
  }
  return ForYouVisibilityRefresh.topGames;
}

@visibleForTesting
List<GroupBroadcast> mergeMissingFavoriteCurrentBroadcasts({
  required List<GroupBroadcast> pageBroadcasts,
  required List<GroupBroadcast> favoriteBroadcasts,
  required List<String> favoriteIds,
}) {
  if (favoriteIds.isEmpty || favoriteBroadcasts.isEmpty) {
    return pageBroadcasts;
  }

  final existingIds = pageBroadcasts.map((broadcast) => broadcast.id).toSet();
  final favoriteById = {
    for (final broadcast in favoriteBroadcasts) broadcast.id: broadcast,
  };

  final missingFavorites = <GroupBroadcast>[];
  for (final favoriteId in favoriteIds) {
    if (existingIds.contains(favoriteId)) continue;
    final broadcast = favoriteById[favoriteId];
    if (broadcast == null) continue;
    missingFavorites.add(broadcast);
    existingIds.add(favoriteId);
  }

  if (missingFavorites.isEmpty) {
    return pageBroadcasts;
  }

  return [...missingFavorites, ...pageBroadcasts];
}

@visibleForTesting
Map<String, ForYouEventGamesSnapshot> mergeForYouTopGameSnapshots({
  required Map<String, ForYouEventGamesSnapshot> current,
  required Map<String, ForYouEventGamesSnapshot> incoming,
  required bool replace,
}) {
  var changed =
      replace && !setEquals(current.keys.toSet(), incoming.keys.toSet());
  final merged =
      replace
          ? <String, ForYouEventGamesSnapshot>{}
          : <String, ForYouEventGamesSnapshot>{...current};

  for (final entry in incoming.entries) {
    final existing = current[entry.key];
    if (existing != null &&
        areEquivalentForYouSnapshots(existing, entry.value)) {
      if (replace) merged[entry.key] = existing;
      continue;
    }

    merged[entry.key] = entry.value;
    changed = true;
  }

  return changed ? merged : current;
}

// ============================================================================
// FOR YOU EVENTS - PAGINATED WITH SUPABASE QUERIES
// ============================================================================

class ForYouState {
  final List<GroupEventCardModel> events;
  final bool isLoading;
  final bool hasMore;
  final String? error;

  /// The events Live first lifts on Today, whether it is on or not: the
  /// loaded events in play and the ones in play below the loaded pages that
  /// Today's filters ([todayFeedFilters]) let through. Empty while nothing
  /// is in play; null until
  /// the feed knows (its first page, or a live event it has not looked up
  /// yet, with no earlier answer to keep).
  final Set<String>? liveEventIds;

  const ForYouState({
    this.events = const [],
    this.isLoading = false,
    this.hasMore = true,
    this.error,
    this.liveEventIds,
  });

  ForYouState copyWith({
    List<GroupEventCardModel>? events,
    bool? isLoading,
    bool? hasMore,
    String? error,
    Set<String>? liveEventIds,
  }) {
    return ForYouState(
      events: events ?? this.events,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      error: error,
      liveEventIds: liveEventIds ?? this.liveEventIds,
    );
  }
}

class ForYouNotifier extends StateNotifier<ForYouState> {
  final Ref ref;
  final DateTime Function() _now;
  int _offset = 0;
  bool _isFetching = false;
  // Bumped per page fetch; a fetch whose number is no longer current was
  // abandoned and must not publish anything when it finally settles.
  int _fetchGeneration = 0;
  DateTime? _fetchStartedAt;
  bool _queuedFeedRefresh = false;
  // A next page that failed is not asked for again before this time, later
  // after each failure in a row ([forYouLoadMoreBackoff]). Today asks for a
  // page on every scroll, layout and size change near its end, so without
  // it a reader parked there while the server fails, or offline, would send
  // a request (and a Sentry event) per frame. A page that lands clears it.
  int _loadMoreFailures = 0;
  DateTime? _loadMoreRetryAt;
  DateTime? _lastRefreshAt;
  final Map<String, int> _sessionEventOrder = <String, int>{};
  int _nextSessionEventOrder = 0;
  bool _pendingFavoritePlayerOrderHydration = false;
  final Set<String> _handledUnknownLiveEventIds = <String>{};
  bool _isRefreshingTopGames = false;
  bool _liveFeedRefreshScheduled = false;
  bool _liveFeedRefreshPending = false;
  bool _resumeRefreshPending = false;
  final Set<String> _handledFinishedTopGameRefreshes = <String>{};
  // The live-board check ([checkLiveBoards]): each event's tours, read once
  // per feed load, and per event the boards in play a fetch was last asked
  // for, so one live set asks the server once.
  final Map<String, List<String>> _tourIdsByEvent = <String, List<String>>{};
  final Map<String, String> _liveRepickRequested = <String, String>{};
  bool _isCheckingLiveBoards = false;

  // Live first (Trello #1420), the flag the home tabs share
  // ([homeEventsLiveFirstProvider]). [state]'s events are [_sessionEvents],
  // the feed in its session order, with the live events laid on top while it
  // is on; the session order itself never changes for it, so turning it off
  // shows that order again exactly.
  bool _liveFirst = false;
  List<GroupEventCardModel> _sessionEvents = const <GroupEventCardModel>[];
  // Events in play that the loaded pages do not hold: the feed pages
  // [_kPageSize] events at a time by rating, and a live event can rank well
  // below them. Fetched by id whenever the live set changes, so Live first's
  // count ([ForYouState.liveEventIds]) names them too, and shown only while
  // it is on, in the live block; a page that later brings one in takes it
  // over.
  List<GroupEventCardModel> _liveExtras = const <GroupEventCardModel>[];
  // Live ids fetched once and not shown in this feed (its filters keep them
  // out, or no event answers to them): never fetched again.
  final Set<String> _unlistedLiveIds = <String>{};
  Future<void>? _liveExtrasLoad;
  bool _liveExtrasAgain = false;

  ForYouNotifier(this.ref, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const ForYouState(isLoading: true)) {
    _liveFirst = ref.read(homeEventsLiveFirstProvider);
    _setupListeners();
    _loadInitial();
  }

  /// Every state the feed publishes carries the events Live first would
  /// lift as it stands ([ForYouState.liveEventIds]), so the count on Today's
  /// capsule always names exactly the events a press brings to the top.
  @override
  set state(ForYouState value) {
    final live = _liveEventIdsFor(value);
    super.state =
        identical(live, value.liveEventIds) ||
            (live != null &&
                value.liveEventIds != null &&
                setEquals(live, value.liveEventIds))
        ? value
        : ForYouState(
            events: value.events,
            isLoading: value.isLoading,
            hasMore: value.hasMore,
            error: value.error,
            liveEventIds: live,
          );
  }

  /// The events Live first lifts for [next]: every loaded event in play and
  /// every one kept below the pages ([_liveExtras]). Null while the first
  /// page is still loading, or while an event in play has not been looked up
  /// yet and there is no earlier answer to keep.
  Set<String>? _liveEventIdsFor(ForYouState next) {
    final liveIds = _liveIds();
    if (liveIds.isEmpty) return const <String>{};
    if (_sessionEvents.isEmpty && _liveExtras.isEmpty && next.isLoading) {
      return null;
    }
    final held = <String>{};
    final live = <String>{};
    for (final event in [..._sessionEvents, ..._liveExtras]) {
      held
        ..add(event.id)
        ..add(event.title);
      if (isLiveEvent(event, liveIds)) live.add(event.id);
    }
    final unresolved = liveIds.any(
      (id) => !held.contains(id) && !_unlistedLiveIds.contains(id),
    );
    // A live event not looked up yet: the lookup is on its way
    // ([_loadLiveExtras]); until it answers, the last answer stands.
    if (unresolved) return state.liveEventIds;
    return live;
  }

  void _setupListeners() {
    ref.listen<bool>(homeEventsLiveFirstProvider, (_, on) => _setLiveFirst(on));

    ref.listen<bool>(forYouSurfaceVisibleProvider, (_, isVisible) {
      if (!isVisible) return;
      if (_liveFeedRefreshPending) {
        _liveFeedRefreshPending = false;
        _resumeRefreshPending = false;
        _refreshFeedForLiveChange();
        return;
      }
      if (_resumeRefreshPending) {
        _resumeRefreshPending = false;
        unawaited(refreshIfStale());
      }
    });

    // Match the Current tab's behavior: when a tour transitions ongoing→live
    // (or live→completed), re-derive tourEventCategory on every existing card
    // so the _NextRoundLine flips from "starts in…" to "LIVE" without waiting
    // for a full refetch.
    ref.listen<AsyncValue<List<String>>>(liveGroupBroadcastIdsProvider, (
      _,
      next,
    ) {
      next.whenData((liveIds) {
        final liveCategoryChanged = _refreshLiveCategories(liveIds);
        final hasUnknownLiveEvent = _hasUnknownLiveEvents(liveIds);
        if (liveCategoryChanged || hasUnknownLiveEvent) {
          _refreshFeedForLiveChange();
        }
        // Live first lists an event that just went live wherever the feed
        // ranks it, loaded or not, and its count names it before a press.
        unawaited(_loadLiveExtras());
      });
    });

    ref.listen<AsyncValue<List<String>>>(liveRoundsIdProvider, (
      previous,
      next,
    ) {
      final liveRoundIds = next.valueOrNull;
      if (liveRoundIds == null) return;
      if (_sameStringSet(previous?.valueOrNull, liveRoundIds)) return;
      _refreshTopGamesAfterLiveSelectionChange();
    });

    ref.listen<AsyncValue<List<String>>>(liveTourIdProvider, (previous, next) {
      final liveTourIds = next.valueOrNull;
      if (liveTourIds == null) return;
      if (_sameStringSet(previous?.valueOrNull, liveTourIds)) return;
      _refreshTopGamesAfterLiveSelectionChange();
    });

    // Catch up on events that started while the app was backgrounded; the
    // 5-minute staleness gate keeps quick app switches cheap.
    ref.listen<int>(appResumedSignalProvider, (_, __) {
      // The frozen "Round N · starts in X" line is the first thing to go
      // stale while backgrounded; re-resolve it even when the staleness gate
      // below skips the full feed refetch.
      _invalidateNextRoundLines();
      if (ref.read(forYouSurfaceVisibleProvider)) {
        unawaited(refreshIfStale());
      } else {
        _resumeRefreshPending = true;
      }
    });

    ref.listen(favoritePlayersProviderNew, (_, next) {
      final shouldFinalizeOrder =
          _pendingFavoritePlayerOrderHydration &&
          _favoriteFideIdsFrom(
            next.valueOrNull ?? const <FavoritePlayer>[],
          ).isNotEmpty;

      if (next.hasValue && !shouldFinalizeOrder) {
        _pendingFavoritePlayerOrderHydration = false;
      }

      unawaited(
        _refreshVisibleFavoritePlayerCounts(
          finalizeOrderAfterRefresh: shouldFinalizeOrder,
        ),
      );
    });

    // Only re-rank when the starred *set* changes (not on metadata/timestamp
    // refreshes). Session freeze stays for live-feed jitter; star is the
    // deliberate exception so cards bubble without pull-to-refresh.
    ref.listen(favoriteEventsProvider, (previous, next) {
      final nextList = next.valueOrNull;
      if (nextList == null) return;
      final prevList = previous?.valueOrNull;
      if (identical(prevList, nextList)) return;
      if (_sameFavoriteEventIdSet(prevList, nextList)) return;
      _reapplySessionOrderForFavoriteChange();
    });
  }

  /// A live event id we've never rendered usually means a brand-new event
  /// started while this feed was sitting on already-fetched pages — refetch
  /// page 0 so it can enter the list. Guarded per-id so ids that legitimately
  /// never enter the personalized feed (e.g. filtered out) don't refetch on
  /// every live-ids emission.
  bool _hasUnknownLiveEvents(List<String> liveIds) {
    if (state.isLoading || state.events.isEmpty) return false;

    final knownIds = state.events.map((event) => event.id).toSet();
    var hasNewUnknownId = false;
    for (final id in liveIds) {
      if (knownIds.contains(id)) continue;
      if (_handledUnknownLiveEventIds.add(id)) {
        hasNewUnknownId = true;
      }
    }
    return hasNewUnknownId;
  }

  bool _refreshLiveCategories(List<String> liveIds) {
    _liveExtras = [for (final event in _liveExtras) event.withLiveIds(liveIds)];
    final current = _sessionEvents;
    if (current.isEmpty) {
      _republish();
      return false;
    }

    final updated = current.map((e) => e.withLiveIds(liveIds)).toList();

    bool changed = false;
    for (var i = 0; i < current.length; i++) {
      if (current[i].tourEventCategory != updated[i].tourEventCategory) {
        changed = true;
        break;
      }
    }
    if (!changed) {
      // Live first follows the live set even when no card changed state.
      _republish();
      return false;
    }

    if (mounted) state = state.copyWith(events: _present(updated));
    return true;
  }

  Future<void> _loadInitial() async {
    // Start the server request immediately. A slow disk read must not delay it,
    // and a late cache read must never overwrite a successful server response.
    StartupTrace.mark('today:rpc:start');
    final fetch = _fetchPage(isInitial: true);
    await _showCachedFeed(budget: _kForYouLaunchCacheBudget);
    await fetch;
  }

  /// Shows the saved feed for the current filter while Today has no events
  /// and is loading or failed. A newer server page always wins. A [fallback]
  /// read, after a failed fetch, also accepts an older page. [budget] bounds
  /// the disk; a page whose decode ends late is still shown, unless the
  /// server answered first.
  Future<void> _showCachedFeed({
    required Duration budget,
    bool fallback = false,
  }) async {
    final storage = ref.read(forYouFeedLocalStorageProvider);
    final filterKey = forYouFeedCacheFilterKey(todayFeedFilters);
    try {
      final cached = await storage.read(
        filterKey: filterKey,
        fallback: fallback,
        budget: budget,
      );
      if (mounted &&
          cached != null &&
          cached.broadcasts.isNotEmpty &&
          state.events.isEmpty &&
          (state.isLoading || state.error != null) &&
          filterKey == forYouFeedCacheFilterKey(todayFeedFilters)) {
        final liveIds = _getLiveIdsSnapshot();
        final models = cached.broadcasts
            .map(
              (broadcast) =>
                  GroupEventCardModel.fromGroupBroadcast(broadcast, liveIds),
            )
            .toList();
        ref.read(forYouTopGamesSnapshotCacheProvider.notifier).state = {
          for (final model in models)
            model.id: buildForYouTopGamesSnapshot(
              eventId: model.id,
              games: cached.gamesByEventId[model.id] ?? const <Games>[],
              maxGames: kGamesPerEvent,
            ),
        };
        // Do not freeze session order from provisional cached data. The fresh
        // page still receives the usual personalized ranking.
        state = state.copyWith(
          events: _present(_sortLikeCurrentTab(models)),
          hasMore: cached.hasMore,
        );
        StartupTrace.mark('today:cache:published');
      }
    } catch (_) {
      // An unavailable cache leaves the normal network load in charge.
    }
  }

  /// One feed or board RPC: bounded by [_kForYouRequestTimeout] per attempt
  /// and retried once on a timeout or dropped connection. No retry once the
  /// fetch was replaced, or once it outlived [_kForYouStalledFetchAge]: that
  /// one was frozen across a suspension, and `_fetchPage` restarts it whole.
  Future<T> _feedRequest<T>(
    Future<T> Function() request, {
    bool Function()? isCurrent,
  }) {
    return retryTransientRead(
      () => request().timeout(_kForYouRequestTimeout),
      delays: _kForYouRetryDelays,
      canRetry: () {
        if (!mounted || !(isCurrent?.call() ?? true)) return false;
        final startedAt = _fetchStartedAt;
        return startedAt == null ||
            _now().difference(startedAt) < _kForYouStalledFetchAge;
      },
    );
  }

  Future<void> refresh() async {
    _abandonStalledFetch();
    if (_isFetching) {
      _queuedFeedRefresh = true;
      return;
    }
    _invalidateNextRoundLines();
    _offset = 0;
    // A new stage can add a tour to an event.
    _tourIdsByEvent.clear();
    state = state.copyWith(isLoading: true, error: null);
    await _fetchPage(isInitial: true);
  }

  /// Re-resolves the "Round N · starts in X" line for every event currently
  /// in the feed. `eventNextRoundProvider` is deliberately non-autoDispose
  /// (see its doc) and nothing else invalidates it, so a pre-play `starts_at`
  /// ingestion estimate would otherwise stay frozen for the whole session.
  /// Piggybacking on the already-throttled refresh paths keeps it honest
  /// without extra polling; consumers keep the previous value while the
  /// future re-resolves, so this never flips cards back to shimmer.
  void _invalidateNextRoundLines() {
    for (final event in state.events) {
      ref.invalidate(eventNextRoundProvider(event.id));
    }
  }

  Future<void> refreshIfStale({
    Duration maxAge = _kForYouStaleThreshold,
  }) async {
    if (_abandonStalledFetch()) {
      await refresh();
      return;
    }
    if (_isFetching || state.isLoading) return;
    final lastRefreshAt = _lastRefreshAt;
    if (lastRefreshAt == null || _now().difference(lastRefreshAt) >= maxAge) {
      await refresh();
    }
  }

  /// Drops a page fetch that has been in flight past [_kForYouStalledFetchAge]
  /// so the caller can start a fresh one. Returns whether one was dropped.
  ///
  /// The wall clock keeps running while iOS suspends the app, so this catches
  /// a request frozen across a suspension even before its own timeout fires.
  /// Without it, a feed that began loading before a suspension stayed on its
  /// loading state, and every later refresh waited behind it.
  bool _abandonStalledFetch() {
    final startedAt = _fetchStartedAt;
    if (!_isFetching || startedAt == null) return false;
    if (_now().difference(startedAt) < _kForYouStalledFetchAge) return false;
    _fetchGeneration++;
    _isFetching = false;
    _fetchStartedAt = null;
    _queuedFeedRefresh = false;
    return true;
  }

  /// Asks for the next page, unless one is on its way, none can follow, or
  /// the last one failed too recently ([forYouLoadMoreBackoff]).
  Future<void> loadMore() async {
    if (_isFetching || !state.hasMore || state.isLoading) return;
    final retryAt = _loadMoreRetryAt;
    if (retryAt != null && _now().isBefore(retryAt)) return;
    await _fetchPage(isInitial: false);
  }

  /// Refresh board membership when For You becomes visible. The heavier
  /// ordered event page is fetched only when the existing feed is older than
  /// [_kForYouStaleThreshold]. Live-set listeners handle in-place transitions.
  Future<void> refreshForVisibility({
    Duration maxFeedAge = _kForYouStaleThreshold,
  }) async {
    if (_abandonStalledFetch()) {
      await this.refresh();
      return;
    }
    if (_isFetching ||
        state.isLoading ||
        _liveFeedRefreshPending ||
        _liveFeedRefreshScheduled) {
      return;
    }

    final refresh = resolveForYouVisibilityRefresh(
      lastFeedRefreshAt: _lastRefreshAt,
      now: _now(),
      maxFeedAge: maxFeedAge,
    );
    if (refresh == ForYouVisibilityRefresh.fullFeed) {
      await this.refresh();
      return;
    }

    await refreshVisibleTopGames();
  }

  void _refreshTopGamesAfterLiveSelectionChange() {
    // A new live round can change both preview membership and which existing
    // personalized event should bubble. Re-run the existing client ranking;
    // do not move user-specific stars/favorite-player logic into the RPC.
    _refreshFeedForLiveChange();
  }

  void _refreshFeedForLiveChange() {
    if (!ref.read(forYouSurfaceVisibleProvider)) {
      _liveFeedRefreshPending = true;
      return;
    }
    _liveFeedRefreshPending = false;
    if (_liveFeedRefreshScheduled) return;
    _liveFeedRefreshScheduled = true;
    Future.microtask(() {
      _liveFeedRefreshScheduled = false;
      if (!mounted) return;
      if (!ref.read(forYouSurfaceVisibleProvider)) {
        _liveFeedRefreshPending = true;
        return;
      }
      unawaited(refresh());
    });
  }

  Future<void> refreshVisibleTopGames() async {
    if (state.events.isEmpty) return;
    if (_isRefreshingTopGames) return;

    _isRefreshingTopGames = true;
    try {
      final visibleEvents = _topGamesRefreshCandidates(state.events);
      if (visibleEvents.isNotEmpty) {
        await _prefetchTopGames(
          visibleEvents,
          replace: false,
          refreshFavoritePlayerCounts: false,
        );
      }
    } finally {
      _isRefreshingTopGames = false;
    }
  }

  Future<void> refreshTopGamesForEvent(
    String eventId, {
    String? finishedGameId,
    String? finishedStatus,
  }) async {
    if (eventId.isEmpty) return;

    final normalizedFinishedStatus = finishedStatus?.trim();
    if (finishedGameId != null &&
        finishedGameId.isNotEmpty &&
        normalizedFinishedStatus != null &&
        normalizedFinishedStatus.isNotEmpty) {
      final refreshKey = '$eventId:$finishedGameId:$normalizedFinishedStatus';
      if (!_handledFinishedTopGameRefreshes.add(refreshKey)) {
        return;
      }
    }

    GroupEventCardModel? model;
    for (final event in state.events) {
      if (event.id == eventId) {
        model = event;
        break;
      }
    }
    if (model == null) return;

    await _prefetchTopGames(
      [model],
      replace: false,
      refreshFavoritePlayerCounts: false,
    );
  }

  /// Fetches again the rows whose boards in play changed under them.
  ///
  /// `get_for_you_top_games` picks one round per event, and nothing else
  /// says when another match of the same event starts: in a match-play stage
  /// or an arena the event and its round were already live, so neither live
  /// id set changes, and the realtime channel only covers the boards the row
  /// shows. Run by [forYouLiveBoardCheckProvider] while Today is on screen
  /// and the app in the foreground: one light read of ids for every live
  /// event in the feed, and a top-games fetch only for the events
  /// [forYouEventsNeedingLiveRepick] names. The rows stay as the server
  /// orders them.
  Future<void> checkLiveBoards({DateTime? now}) async {
    if (!mounted ||
        _isCheckingLiveBoards ||
        _isFetching ||
        _isRefreshingTopGames ||
        !ref.read(shouldStreamProvider) ||
        !ref.read(forYouSurfaceVisibleProvider)) {
      return;
    }
    final events = state.events
        .where((event) => event.id.isNotEmpty)
        .where((event) => event.eventSource == EventSource.lichessBroadcast)
        .where(
          (event) =>
              event.tourEventCategory == TourEventCategory.live ||
              event.tourEventCategory == TourEventCategory.ongoing,
        )
        .take(_kForYouLiveBoardCheckEventLimit)
        .toList(growable: false);
    if (events.isEmpty) return;

    _isCheckingLiveBoards = true;
    try {
      final unknown = <String>[
        for (final event in events)
          if (!_tourIdsByEvent.containsKey(event.id)) event.id,
      ];
      if (unknown.isNotEmpty) {
        final fetched = await ref
            .read(groupBroadcastRepositoryProvider)
            .getTourIdsByGroupBroadcastIds(unknown)
            .timeout(_kForYouLiveBoardCheckTimeout);
        if (!mounted) return;
        for (final eventId in unknown) {
          _tourIdsByEvent[eventId] = fetched[eventId] ?? const <String>[];
        }
      }

      final eventByTour = <String, String>{
        for (final event in events)
          for (final tourId in _tourIdsByEvent[event.id] ?? const <String>[])
            tourId: event.id,
      };
      if (eventByTour.isEmpty) return;

      final boards = await ref
          .read(gameRepositoryProvider)
          .getForYouLiveBoardRefs(
            tourIds: eventByTour.keys.toList(growable: false),
            activeSince: (now ?? _now()).subtract(_kForYouLiveBoardWindow),
          )
          .timeout(_kForYouLiveBoardCheckTimeout);
      if (!mounted) return;

      final liveByEvent = <String, Set<String>>{
        for (final event in events) event.id: <String>{},
      };
      for (final board in boards) {
        final eventId = eventByTour[board.tourId];
        if (eventId != null) liveByEvent[eventId]!.add(board.gameId);
      }
      final needed = forYouEventsNeedingLiveRepick(
        liveBoards: [
          for (final entry in liveByEvent.entries)
            (eventId: entry.key, liveGameIds: entry.value),
        ],
        snapshots: ref.read(forYouTopGamesSnapshotCacheProvider),
        lastRequested: _liveRepickRequested,
        maxGames: kGamesPerEvent,
      );
      if (needed.isEmpty) return;
      // Another top-games read started during the check; the next check
      // looks again.
      if (_isRefreshingTopGames || _isFetching) return;

      for (final eventId in needed) {
        _liveRepickRequested[eventId] = forYouLiveBoardsSignature(
          liveByEvent[eventId]!,
        );
      }
      debugPrint('[ForYou] Boards in play changed for $needed; fetching rows');
      _isRefreshingTopGames = true;
      try {
        await _prefetchTopGames(
          [
            for (final event in events)
              if (needed.contains(event.id)) event,
          ],
          replace: false,
          refreshFavoritePlayerCounts: false,
        );
      } finally {
        _isRefreshingTopGames = false;
      }
    } catch (e, stack) {
      if (e is NetworkException || isTransientReadRequestError(e)) return;
      debugPrint('[ForYou] Live board check failed: $e');
      _logErrorToSentry(e, stack);
    } finally {
      _isCheckingLiveBoards = false;
    }
  }

  List<GroupEventCardModel> _topGamesRefreshCandidates(
    List<GroupEventCardModel> events,
  ) {
    if (events.isEmpty) return const <GroupEventCardModel>[];

    final cachedSnapshots = ref.read(forYouTopGamesSnapshotCacheProvider);
    return events
        .where((event) {
          if (event.eventSource != EventSource.lichessBroadcast) {
            return false;
          }
          if (event.tourEventCategory == TourEventCategory.completed) {
            return false;
          }
          if (event.tourEventCategory == TourEventCategory.live ||
              event.tourEventCategory == TourEventCategory.ongoing) {
            return true;
          }
          return cachedSnapshots[event.id]?.hasGames ?? false;
        })
        .toList(growable: false);
  }

  Future<void> _fetchPage({required bool isInitial}) async {
    if (_isFetching) return;
    _isFetching = true;
    final startedAt = _now();
    _fetchStartedAt = startedAt;
    final generation = ++_fetchGeneration;
    // False once the notifier is disposed (hot restart, a filter change) or
    // this fetch was abandoned as stalled; such a fetch publishes nothing.
    bool isCurrent() => mounted && generation == _fetchGeneration;

    try {
      // Today's filters: none, never the Events page's ([todayFeedFilters]).
      const appliedFilters = todayFeedFilters;

      // Parse filters
      final formatFilters =
          appliedFilters.formatsAndStates
              .where(
                (f) => ['blitz', 'rapid', 'standard'].contains(f.toLowerCase()),
              )
              .map((f) => f.toLowerCase())
              .toList();

      final statusFilters =
          appliedFilters.formatsAndStates
              .where((f) => ['live', 'completed'].contains(f.toLowerCase()))
              .map((f) => f.toLowerCase())
              .toSet();

      final minElo = appliedFilters.minElo;
      final maxElo = appliedFilters.maxElo;
      final hasEloFilter = appliedFilters.hasEloFilter;

      // Query Supabase with filters
      final repo = ref.read(groupBroadcastRepositoryProvider);

      final filteredBroadcasts = await _feedRequest(
        () => repo.getForYouGroupBroadcasts(
          limit: _kPageSize,
          offset: _offset,
          timeControlFilters: formatFilters.isNotEmpty ? formatFilters : null,
          minElo: hasEloFilter ? minElo : null,
          maxElo: hasEloFilter ? maxElo : null,
          statusFilters: statusFilters.isNotEmpty ? statusFilters : null,
        ),
        isCurrent: isCurrent,
      );
      if (!isCurrent()) return;
      final dbHasMore = filteredBroadcasts.length >= _kPageSize;
      _offset += filteredBroadcasts.length;

      debugPrint(
        '[ForYou] Fetched ${filteredBroadcasts.length} from RPC '
        '(offset: $_offset, filters: format=$formatFilters, '
        'status=$statusFilters, elo=$hasEloFilter)',
      );

      // Prefer cached live IDs so For You can render after app resume even
      // while the realtime settings stream is reconnecting.
      final liveIds = _getLiveIdsSnapshot();

      // Convert to models
      var models = filteredBroadcasts
          .map((b) => GroupEventCardModel.fromGroupBroadcast(b, liveIds))
          .toList();

      // A first page replaces the loaded ones, and with them the boards of
      // every event it does not hold. Live first still lists (and counts)
      // the live ones among those, so their boards are fetched along with
      // the page's.
      final keptLive = isInitial
          ? _liveRowsOutside(models)
          : const <GroupEventCardModel>[];
      final gamesByEventId = await _prefetchTopGames(
        [...models, ...keptLive],
        replace: isInitial,
        isCurrent: isCurrent,
      );

      // Bail out if the notifier was disposed while we were awaiting (e.g.
      // hot restart, or the tab/provider being torn down mid-fetch) or this
      // fetch was replaced. Writing `state` after dispose throws "used after
      // dispose"; a replaced fetch would overwrite the newer page.
      if (!isCurrent()) return;

      // Live IDs may have arrived while the board RPC was pending. Publish
      // their latest categories rather than overwriting them with the earlier
      // startup snapshot.
      final currentLiveIds = _getLiveIdsSnapshot();
      models = models.map((model) => model.withLiveIds(currentLiveIds)).toList();

      // A page landed: the next one may be asked for at once.
      _loadMoreFailures = 0;
      _loadMoreRetryAt = null;

      // Update state
      if (isInitial) {
        final hasGenuinelyNewEvent =
            _sessionEventOrder.isNotEmpty &&
            models.any((event) => !_sessionEventOrder.containsKey(event.id));
        if (hasGenuinelyNewEvent) {
          // Preserve the established order for metadata-only refreshes, but a
          // genuinely new card must enter through the full personalized sort.
          // Appending it after every known card would bury a newly starred
          // event (or one containing favorite players) at the bottom.
          _sessionEventOrder.clear();
          _nextSessionEventOrder = 0;
        }
        _liveExtras = _liveRowsOutside(models);
        state = ForYouState(
          events: _present(_sortPageOnceForSession(models)),
          isLoading: false,
          hasMore: dbHasMore,
        );
        StartupTrace.mark('today:published');
        _lastRefreshAt = _now();
        // Events that went live below the first page since, and boards for
        // live rows kept while this page was in flight.
        unawaited(_loadLiveExtras());
        _maybeFinalizePendingFavoritePlayerOrder();
        unawaited(
          ref
              .read(forYouFeedLocalStorageProvider)
              .write(
                ForYouFeedCacheEntry(
                  filterKey: forYouFeedCacheFilterKey(appliedFilters),
                  cachedAt: _lastRefreshAt!,
                  broadcasts: filteredBroadcasts,
                  gamesByEventId: gamesByEventId,
                  hasMore: dbHasMore,
                ),
              ),
        );
      } else {
        final existingIds = _sessionEvents.map((event) => event.id).toSet();
        final newModels =
            models.where((event) => !existingIds.contains(event.id)).toList();
        final sortedNewModels = _sortPageOnceForSession(newModels);
        state = state.copyWith(
          events: _present([..._sessionEvents, ...sortedNewModels]),
          hasMore: dbHasMore,
        );
        _maybeFinalizePendingFavoritePlayerOrder();
      }
    } catch (e, stack) {
      if (!isCurrent()) return;
      // The timeout of a request frozen while the app was suspended fires on
      // resume. Nothing failed from the user's side, so fetch again instead
      // of flashing the error page before the resume refresh.
      if (e is TimeoutException &&
          _now().difference(startedAt) >= _kForYouStalledFetchAge) {
        _queuedFeedRefresh = true;
        return;
      }
      if (!isInitial) {
        // Not again until the back-off ends, however often the reader's end
        // of the list asks ([loadMore]).
        _loadMoreFailures++;
        _loadMoreRetryAt = _now().add(forYouLoadMoreBackoff(_loadMoreFailures));
      }
      debugPrint('[ForYou] Error: $e');
      debugPrint('[ForYou] Stack: $stack');
      _logErrorToSentry(e, stack);
      // Prefer the saved feed to the error page. The error stays recorded,
      // so the next visibility or resume refresh fetches again.
      if (state.events.isEmpty) {
        await _showCachedFeed(
          budget: _kForYouFallbackCacheBudget,
          fallback: true,
        );
        if (!isCurrent()) return;
      }
      state = state.copyWith(isLoading: false, error: e.toString());
    } finally {
      // An abandoned fetch no longer owns the flags; its replacement does.
      if (generation == _fetchGeneration) {
        _isFetching = false;
        _fetchStartedAt = null;
        if (_queuedFeedRefresh && mounted) {
          _queuedFeedRefresh = false;
          Future.microtask(refresh);
        }
      }
    }
  }

  List<GroupEventCardModel> _sortLikeCurrentTab(
    List<GroupEventCardModel> models,
  ) {
    return ref
        .read(tournamentSortingServiceProvider)
        .sortAllTours(
          models,
          eventFavoritePlayersMap: ref.read(eventFavoritePlayersCacheProvider),
        );
  }

  List<GroupEventCardModel> _sortPageOnceForSession(
    List<GroupEventCardModel> models,
  ) {
    if (models.isEmpty) return models;

    final knownEvents = <GroupEventCardModel>[];
    final newEvents = <GroupEventCardModel>[];
    for (final model in models) {
      if (_sessionEventOrder.containsKey(model.id)) {
        knownEvents.add(model);
      } else {
        newEvents.add(model);
      }
    }

    knownEvents.sort(
      (a, b) => _sessionEventOrder[a.id]!.compareTo(_sessionEventOrder[b.id]!),
    );

    final sortedNewEvents = _sortLikeCurrentTab(newEvents);
    for (final event in sortedNewEvents) {
      _sessionEventOrder[event.id] = _nextSessionEventOrder++;
    }

    return [...knownEvents, ...sortedNewEvents];
  }

  /// The ids of the events in play, read as the home tabs read them
  /// ([homeLiveEventIds]).
  Set<String> _liveIds() => homeLiveEventIds(
    strict: ref.read(liveGroupBroadcastIdsProvider).valueOrNull,
    mirror: ref.read(liveBroadcastIdsProvider),
  );

  /// Keep the base session order separate so pinning and unpinning never
  /// reshuffle the rest of the feed. Live first still takes priority.
  List<GroupEventCardModel> _present(List<GroupEventCardModel> session) {
    _sessionEvents = session;
    if (!_liveFirst) return _withPinnedEvents(session);
    final liveIds = _liveIds();
    final loaded = {for (final event in session) event.id};
    final extras = [
      for (final event in _liveExtras)
        if (!loaded.contains(event.id) && isLiveEvent(event, liveIds)) event,
    ];
    return liveEventsFirst(
      _withPinnedEvents(extras.isEmpty ? session : [...session, ...extras]),
      liveIds,
    );
  }

  List<GroupEventCardModel> _withPinnedEvents(List<GroupEventCardModel> events) {
    if (!events.any((event) => event.pinnedAt != null)) return events;
    final favorites = ref.read(favoriteEventsProvider).valueOrNull;
    final starred = {
      for (final event in favorites ?? const <FavoriteEvent>[]) event.eventId,
    };
    return prioritizePinnedTours(events, starred);
  }

  /// Shows the session order again, laid out for Live first as it stands,
  /// and what Live first would lift ([ForYouState.liveEventIds]).
  void _republish() {
    if (!mounted) return;
    final next = _present(_sessionEvents);
    final live = _liveEventIdsFor(state);
    final sameLive =
        identical(live, state.liveEventIds) ||
        (live != null &&
            state.liveEventIds != null &&
            setEquals(live, state.liveEventIds));
    if (listEquals(next, state.events) && sameLive) return;
    state = state.copyWith(events: next, error: state.error);
  }

  /// The live events, loaded or kept for Live first, that [page] does not
  /// hold: what a first page would otherwise drop from the live block.
  List<GroupEventCardModel> _liveRowsOutside(List<GroupEventCardModel> page) {
    final liveIds = _liveIds();
    final seen = {for (final event in page) event.id};
    return [
      for (final event in [..._sessionEvents, ..._liveExtras])
        if (isLiveEvent(event, liveIds) && seen.add(event.id)) event,
    ];
  }

  /// Off, the session order shows again exactly; the live events kept
  /// below the pages stay kept (unshown), as the count still names them.
  void _setLiveFirst(bool on) {
    if (on == _liveFirst) return;
    _liveFirst = on;
    _republish();
    if (on) unawaited(_loadLiveExtras());
  }

  /// Whether the feed has an event in play ([isLiveEvent]) that it draws
  /// (one with boards), loaded or not: what Today's count names.
  ///
  /// Answered from the loaded events when one of them is live, or when no
  /// event is live anywhere. Otherwise the live events below the loaded pages
  /// are fetched first ([_loadLiveExtras]), so Live first, turned on after a
  /// yes, lists them at once. Before the first page, the live set alone
  /// answers, as it does for the Events bar before its list loads.
  Future<bool> hasLiveEvent() async {
    // A section with no boards hides itself: lifting it would show nothing.
    bool drawn(GroupEventCardModel event) =>
        ref.read(forYouTopGamesSnapshotCacheProvider)[event.id]?.hasGames !=
        false;
    final liveIds = _liveIds();
    if (anyLiveEvent(
      liveIds: liveIds,
      currentEvents: [
        for (final event in [..._sessionEvents, ..._liveExtras])
          if (drawn(event)) event,
      ],
    )) {
      return true;
    }
    if (liveIds.isEmpty) return false;
    if (_sessionEvents.isEmpty && state.isLoading) return true;
    await _loadLiveExtras();
    if (!mounted) return false;
    final now = _liveIds();
    return _liveExtras.any((event) => isLiveEvent(event, now) && drawn(event));
  }

  /// Fetches, by id, the events in play that no loaded page holds, keeps the
  /// ones Today's filters let through ([todayFeedFilters], none: so every
  /// one; [liveEventPassesForYouFilters]) in
  /// [_liveExtras] with their boards, counts them in
  /// [ForYouState.liveEventIds], and shows them while Live first is on.
  ///
  /// One run at a time. A call during a run gets another run once it ends,
  /// against the live set and the flag as they are then, and its future
  /// completes after that run.
  Future<void> _loadLiveExtras() {
    final running = _liveExtrasLoad;
    if (running != null) {
      _liveExtrasAgain = true;
      return running;
    }
    return _liveExtrasLoad = () async {
      try {
        do {
          _liveExtrasAgain = false;
          await _fetchLiveExtras();
        } while (_liveExtrasAgain && mounted);
      } finally {
        _liveExtrasLoad = null;
      }
    }();
  }

  Future<void> _fetchLiveExtras() async {
    final liveIds = _liveIds();
    if (liveIds.isEmpty) {
      // Nothing in play: the count says so at once.
      _republish();
      return;
    }
    // Before the first page there is nothing to be below; it asks again.
    if (_sessionEvents.isEmpty && state.isLoading) return;
    // Kept events whose play has ended are neither shown nor counted.
    _liveExtras = [
      for (final event in _liveExtras)
        if (isLiveEvent(event, liveIds)) event,
    ];

    // A live id names an event by id, or by name for a few configured ones.
    final held = <String>{
      for (final event in [..._sessionEvents, ..._liveExtras]) ...[
        event.id,
        event.title,
      ],
    };
    final missing = [
      for (final id in liveIds)
        if (!held.contains(id) && !_unlistedLiveIds.contains(id)) id,
    ];
    var found = <GroupEventCardModel>[];
    if (missing.isNotEmpty) {
      try {
        final broadcasts = await ref
            .read(groupBroadcastRepositoryProvider)
            .getGroupBroadcastsByIdsOrNames(missing)
            .timeout(_kForYouRequestTimeout);
        if (!mounted) return;
        const filters = todayFeedFilters;
        final liveIdList = liveIds.toList(growable: false);
        found = [
          for (final broadcast in broadcasts)
            if (liveEventPassesForYouFilters(broadcast, filters))
              GroupEventCardModel.fromGroupBroadcast(broadcast, liveIdList),
        ];
        final answered = {
          for (final event in found) ...[event.id, event.title],
        };
        _unlistedLiveIds.addAll(missing.where((id) => !answered.contains(id)));
      } catch (error) {
        // Asked again on the next live change or press.
        debugPrint('[ForYou] Live events below the loaded pages: $error');
        if (!mounted) return;
      }
    }

    final boards = ref.read(forYouTopGamesSnapshotCacheProvider);
    final boardless = [
      for (final event in [..._liveExtras, ...found])
        if (!boards.containsKey(event.id)) event,
    ];
    if (boardless.isNotEmpty) {
      try {
        await _prefetchTopGames(boardless, replace: false);
      } catch (error) {
        debugPrint('[ForYou] Boards of live events below the pages: $error');
        // A section without its boards would load forever: the new ones
        // wait for the next run instead.
        found = const <GroupEventCardModel>[];
      }
      if (!mounted) return;
    }

    if (found.isNotEmpty) {
      final kept = {for (final event in _liveExtras) event.id};
      _liveExtras = [
        ..._liveExtras,
        ..._sortLikeCurrentTab([
          for (final event in found)
            if (kept.add(event.id)) event,
        ]),
      ];
    }
    _republish();
  }

  void _logErrorToSentry(dynamic error, StackTrace stackTrace) {
    if (!mounted) return;
    unawaited(ref.read(errorLoggerProvider).logError(error, stackTrace));
  }

  // The strict resolver can remain pending during a settings outage. Its
  // listener updates categories when it recovers; it is never a load gate.
  List<String> _getLiveIdsSnapshot() =>
      ref.read(liveGroupBroadcastIdsProvider).valueOrNull ?? const <String>[];

  Future<Map<String, List<Games>>> _prefetchTopGames(
    List<GroupEventCardModel> models, {
    required bool replace,
    bool refreshFavoritePlayerCounts = true,
    bool Function()? isCurrent,
  }) async {
    final notifier = ref.read(forYouTopGamesSnapshotCacheProvider.notifier);

    if (models.isEmpty) {
      if (replace) notifier.state = const <String, ForYouEventGamesSnapshot>{};
      return const {};
    }

    final eventIds = models
        .map((model) => model.id)
        .where((eventId) => eventId.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (eventIds.isEmpty) {
      if (replace) notifier.state = const <String, ForYouEventGamesSnapshot>{};
      return const {};
    }

    final gameRepository = ref.read(gameRepositoryProvider);
    if (refreshFavoritePlayerCounts) {
      unawaited(
        _prefetchFavoritePlayerMatches(
          gameRepository: gameRepository,
          eventIds: eventIds,
          allowOrderHydrationFinalize: replace && _sessionEventOrder.isEmpty,
        ),
      );
    }

    final gamesByEventId = await _feedRequest(
      () => gameRepository.getForYouTopGamesByEventIds(
        eventIds: eventIds,
        boardsPerEvent: kGamesPerEvent,
      ),
      isCurrent: isCurrent,
    );
    if (!mounted || (isCurrent != null && !isCurrent())) {
      return gamesByEventId;
    }

    final snapshots = <String, ForYouEventGamesSnapshot>{
      for (final model in models)
        model.id: buildForYouTopGamesSnapshot(
          eventId: model.id,
          games: gamesByEventId[model.id] ?? const <Games>[],
          maxGames: kGamesPerEvent,
        ),
    };

    final merged = mergeForYouTopGameSnapshots(
      current: notifier.state,
      incoming: snapshots,
      replace: replace,
    );
    if (!identical(merged, notifier.state)) {
      notifier.state = merged;
    }
    return gamesByEventId;
  }

  Future<void> _prefetchFavoritePlayerMatches({
    required GameRepository gameRepository,
    required List<String> eventIds,
    required bool allowOrderHydrationFinalize,
  }) async {
    final matches = await _loadFavoritePlayerMatches(
      gameRepository: gameRepository,
      eventIds: eventIds,
      allowOrderHydrationFinalize: allowOrderHydrationFinalize,
    );
    if (!mounted) return;
    _cacheFavoritePlayerMatches(eventIds: eventIds, matchesByEventId: matches);
    if (allowOrderHydrationFinalize) {
      _reapplySessionOrderForFavoriteChange();
    }
  }

  Future<void> _refreshVisibleFavoritePlayerCounts({
    bool finalizeOrderAfterRefresh = false,
  }) async {
    final eventIds = state.events
        .map((event) => event.id)
        .where((eventId) => eventId.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (eventIds.isEmpty) return;

    final matchesByEventId = await _loadFavoritePlayerMatches(
      gameRepository: ref.read(gameRepositoryProvider),
      eventIds: eventIds,
    );
    if (!mounted) return;

    _cacheFavoritePlayerMatches(
      eventIds: eventIds,
      matchesByEventId: matchesByEventId,
    );

    if (finalizeOrderAfterRefresh) {
      _finalizeSessionOrderAfterFavoriteHydration();
    }
  }

  Future<Map<String, List<int>>> _loadFavoritePlayerMatches({
    required GameRepository gameRepository,
    required List<String> eventIds,
    bool allowOrderHydrationFinalize = false,
  }) async {
    try {
      final favoriteFideIds = await _favoriteFideIdsSnapshot(
        allowOrderHydrationFinalize: allowOrderHydrationFinalize,
      );
      if (!mounted || favoriteFideIds.isEmpty) {
        return <String, List<int>>{};
      }

      return await gameRepository.getForYouFavoritePlayerFideIdsByEventIds(
        eventIds: eventIds,
        favoriteFideIds: favoriteFideIds,
      );
    } catch (e, stack) {
      debugPrint('[ForYou] Favorite player count prefetch failed: $e');
      debugPrint('[ForYou] Favorite player count stack: $stack');
      _logErrorToSentry(e, stack);
      return <String, List<int>>{};
    }
  }

  Future<List<int>> _favoriteFideIdsSnapshot({
    bool allowOrderHydrationFinalize = false,
  }) async {
    final favoritePlayersState = ref.read(favoritePlayersProviderNew);
    final loadedFavorites = favoritePlayersState.valueOrNull;
    if (loadedFavorites != null) {
      return _favoriteFideIdsFrom(loadedFavorites);
    }

    // The listener hydrates counts and ranking when favorites arrive. Missing
    // personalization must never delay the event/board request on startup.
    if (mounted && allowOrderHydrationFinalize) {
      _pendingFavoritePlayerOrderHydration = true;
    }
    return const <int>[];
  }

  void _cacheFavoritePlayerMatches({
    required List<String> eventIds,
    required Map<String, List<int>> matchesByEventId,
  }) {
    final cacheEntries = <String, EventFavoritePlayers>{};
    for (final eventId in eventIds) {
      final fideIds = matchesByEventId[eventId] ?? const <int>[];
      cacheEntries[eventId] = EventFavoritePlayers(
        count: fideIds.length,
        fideIds: List<int>.unmodifiable(fideIds),
      );
    }

    ref
        .read(eventFavoritePlayersCacheProvider.notifier)
        .updateCacheBatch(cacheEntries);
  }

  void _finalizeSessionOrderAfterFavoriteHydration() {
    if (!_pendingFavoritePlayerOrderHydration || state.events.isEmpty) return;

    final sortedEvents = _sortLikeCurrentTab(_sessionEvents);
    _sessionEventOrder
      ..clear()
      ..addEntries(
        sortedEvents.indexed.map((entry) => MapEntry(entry.$2.id, entry.$1)),
      );
    _nextSessionEventOrder = sortedEvents.length;
    _pendingFavoritePlayerOrderHydration = false;

    if (mounted) {
      state = state.copyWith(events: _present(sortedEvents));
    }
  }

  /// Re-rank only when the starred id set changes. Cheap no-op when order is
  /// already correct (avoids rebuilds / session-map churn).
  void _reapplySessionOrderForFavoriteChange() {
    if (!mounted || state.events.isEmpty) return;

    final sortedEvents = _sortLikeCurrentTab(_sessionEvents);
    final previous = _sessionEvents;
    var orderChanged = previous.length != sortedEvents.length;
    if (!orderChanged) {
      for (var i = 0; i < previous.length; i++) {
        if (previous[i].id != sortedEvents[i].id) {
          orderChanged = true;
          break;
        }
      }
    }
    if (!orderChanged) return;

    _sessionEventOrder
      ..clear()
      ..addEntries(
        sortedEvents.indexed.map((entry) => MapEntry(entry.$2.id, entry.$1)),
      );
    _nextSessionEventOrder = sortedEvents.length;
    state = state.copyWith(events: _present(sortedEvents));
  }

  void _maybeFinalizePendingFavoritePlayerOrder() {
    if (!_pendingFavoritePlayerOrderHydration || state.events.isEmpty) return;

    final favoriteFideIds = _favoriteFideIdsFrom(
      ref.read(favoritePlayersProviderNew).valueOrNull ??
          const <FavoritePlayer>[],
    );
    if (favoriteFideIds.isEmpty) return;

    unawaited(
      _refreshVisibleFavoritePlayerCounts(finalizeOrderAfterRefresh: true),
    );
  }
}

List<int> _favoriteFideIdsFrom(Iterable<FavoritePlayer> favorites) {
  final fideIds = <int>{};
  for (final favorite in favorites) {
    final fideId = int.tryParse(favorite.fideId ?? '');
    if (fideId != null && fideId > 0) {
      fideIds.add(fideId);
    }
  }
  return fideIds.toList(growable: false);
}

/// Same starred ids (order ignored). Skips re-sort on metadata-only refreshes.
bool _sameFavoriteEventIdSet(
  List<FavoriteEvent>? previous,
  List<FavoriteEvent> next,
) {
  if (previous == null) return next.isEmpty;
  if (previous.length != next.length) return false;
  return setEquals(
    {for (final f in previous) if (f.eventId.isNotEmpty) f.eventId},
    {for (final f in next) if (f.eventId.isNotEmpty) f.eventId},
  );
}

/// Whether the For You feed's own query would list [broadcast], an event in
/// play, under [filters]: the time-control, Elo and status clauses of
/// `get_for_you_group_broadcasts`, which a page fetch sends as parameters.
/// Live first fetches events below the loaded pages by id, so it applies
/// them itself.
@visibleForTesting
bool liveEventPassesForYouFilters(
  GroupBroadcast broadcast,
  FilterPopupState filters,
) {
  final picked = {
    for (final value in filters.formatsAndStates) value.toLowerCase(),
  };
  final formats = picked.intersection(const {'blitz', 'rapid', 'standard'});
  if (formats.isNotEmpty &&
      !formats.contains(broadcast.timeControl?.toLowerCase())) {
    return false;
  }
  final statuses = picked.intersection(const {'live', 'completed'});
  if (statuses.isNotEmpty && !statuses.contains('live')) return false;
  final minElo = filters.minElo;
  final maxElo = filters.maxElo;
  final elo = broadcast.maxAvgElo;
  if ((minElo != null || maxElo != null) && elo == null) return false;
  if (minElo != null && elo! < minElo) return false;
  if (maxElo != null && elo! > maxElo) return false;
  return true;
}

bool _sameStringSet(List<String>? previous, List<String> next) {
  if (previous == null || previous.length != next.length) return false;
  final previousSet = previous.toSet();
  if (previousSet.length != next.toSet().length) return false;
  for (final id in next) {
    if (!previousSet.contains(id)) return false;
  }
  return true;
}

final forYouEventsProvider =
    StateNotifierProvider.autoDispose<ForYouNotifier, ForYouState>((ref) {
      ref.keepAlive();
      return ForYouNotifier(ref);
    });

/// Runs [ForYouNotifier.checkLiveBoards] every
/// [kForYouLiveBoardCheckInterval] while something watches it and Today is
/// on screen with the app in the foreground ([forYouSurfaceVisibleProvider]
/// is false once the app is inactive, paused or hidden), and once at once
/// when that starts. Never polls in the background.
///
/// Watched by `ForYouGamesWidget` while Today is drawn.
final forYouLiveBoardCheckProvider = Provider.autoDispose<void>((ref) {
  if (!ref.watch(forYouSurfaceVisibleProvider)) return;
  if (!ref.watch(shouldStreamProvider)) return;
  final notifier = ref.read(forYouEventsProvider.notifier);
  void check() {
    if (notifier.mounted) unawaited(notifier.checkLiveBoards());
  }

  final first = Timer(Duration.zero, check);
  final timer = Timer.periodic(kForYouLiveBoardCheckInterval, (_) => check());
  ref.onDispose(() {
    first.cancel();
    timer.cancel();
  });
});

/// True only while the personalized feed (For You > Today) is the visible page
/// on the current foreground route. The notifier keeps its cache alive, but
/// expensive catch-up work must wait for this signal instead of running behind
/// any screen. Published by `ForYouGamesWidget`.
final forYouSurfaceVisibleProvider = StateProvider<bool>((ref) => false);

final forYouTopGamesSnapshotCacheProvider =
    StateProvider<Map<String, ForYouEventGamesSnapshot>>(
      (ref) => const <String, ForYouEventGamesSnapshot>{},
    );

abstract class ForYouPinStorage {
  Future<List<String>> getPinnedGameIds(String tourId);

  Future<void> addPinnedGameId(String tourId, String gameId);

  Future<void> removePinnedGameId(String tourId, String gameId);

  Future<List<String>> getUnpinnedGameIds(String tourId);

  Future<void> addUnpinnedGameId(String tourId, String gameId);

  Future<void> removeUnpinnedGameId(String tourId, String gameId);
}

class _RiverpodForYouPinStorage implements ForYouPinStorage {
  const _RiverpodForYouPinStorage(this._ref);

  final Ref _ref;

  @override
  Future<List<String>> getPinnedGameIds(String tourId) {
    return _ref.read(pinGameLocalStorage).getPinnedGameIds(tourId);
  }

  @override
  Future<void> addPinnedGameId(String tourId, String gameId) {
    return _ref.read(pinGameLocalStorage).addPinnedGameId(tourId, gameId);
  }

  @override
  Future<void> removePinnedGameId(String tourId, String gameId) {
    return _ref.read(pinGameLocalStorage).removePinnedGameId(tourId, gameId);
  }

  @override
  Future<List<String>> getUnpinnedGameIds(String tourId) {
    return _ref.read(pinGameLocalStorage).getUnpinnedGameIds(tourId);
  }

  @override
  Future<void> addUnpinnedGameId(String tourId, String gameId) {
    return _ref.read(pinGameLocalStorage).addUnpinnedGameId(tourId, gameId);
  }

  @override
  Future<void> removeUnpinnedGameId(String tourId, String gameId) {
    return _ref.read(pinGameLocalStorage).removeUnpinnedGameId(tourId, gameId);
  }
}

final forYouPinStorageProvider = Provider<ForYouPinStorage>((ref) {
  return _RiverpodForYouPinStorage(ref);
});

abstract class ForYouPinAction {
  Future<void> togglePin({
    required String eventId,
    required String gameId,
    required String tourId,
  });
}

final forYouPinActionProvider = Provider.autoDispose<ForYouPinAction>(
  (ref) => _ForYouPinActionController(ref),
);

class _ForYouPinActionController implements ForYouPinAction {
  const _ForYouPinActionController(this._ref);

  final Ref _ref;

  @override
  Future<void> togglePin({
    required String eventId,
    required String gameId,
    required String tourId,
  }) async {
    final storage = _ref.read(forYouPinStorageProvider);
    final snapshot =
        _ref.read(forYouEventSnapshotProvider(eventId)).valueOrNull;
    final mode = resolvePinToggleMode(
      isManualPinned:
          snapshot?.manualPinnedIds.contains(gameId) ??
          (await storage.getPinnedGameIds(tourId)).contains(gameId),
      isAutoPinned: snapshot?.autoPinnedIds.contains(gameId) ?? false,
      isOverridden:
          snapshot?.unpinnedOverrideIds.contains(gameId) ??
          (await storage.getUnpinnedGameIds(tourId)).contains(gameId),
    );

    switch (mode) {
      case PinToggleMode.unpinManualOnly:
        await storage.removePinnedGameId(tourId, gameId);
        break;
      case PinToggleMode.unpinWithOverride:
        await Future.wait([
          storage.removePinnedGameId(tourId, gameId),
          storage.addUnpinnedGameId(tourId, gameId),
        ]);
        break;
      case PinToggleMode.repin:
        await Future.wait([
          storage.removeUnpinnedGameId(tourId, gameId),
          storage.addPinnedGameId(tourId, gameId),
        ]);
        break;
    }

    final selectedBroadcast = _ref.read(selectedBroadcastModelProvider);
    final selectedTourId =
        _ref.read(tourDetailScreenProvider).valueOrNull?.aboutTourModel.id;

    if (selectedBroadcast?.id == eventId &&
        selectedTourId != null &&
        selectedTourId.isNotEmpty) {
      _ref.invalidate(gamesPinprovider(selectedTourId));
      _ref.invalidate(gamesTourScreenProvider);
    }

    bumpEventPinRefreshSignal(_ref, eventId);
  }
}

// ============================================================================
// LIVE GAME WATCHER - AUTO-REFRESH WHEN GAMES FINISH
// ============================================================================

/// Watches displayed live games so each visible For You section refreshes its
/// RPC-selected preview boards when a rendered live game finishes.
///
/// The card widgets consume their own live row data, but this wrapper keeps the
/// section subscribed to the same rendered live rows and refreshes the snapshot
/// as soon as a displayed game finishes.
final forYouEventGamesWithAutoRefreshProvider = Provider.autoDispose.family<
  AsyncValue<ForYouEventGamesSnapshot>,
  String
>((ref, eventId) {
  final snapshotAsync = ref.watch(forYouEventSnapshotProvider(eventId));

  return snapshotAsync.when(
    data: (snapshot) {
      final displayedGames = snapshot.visibleGames.take(kGamesPerEvent);
      final displayedLiveGames = displayedGames
          .where(shouldSubscribeToLiveGame)
          .toList(growable: false);

      if (displayedLiveGames.isNotEmpty) {
        final shouldWatchLiveFinishes = ref.watch(shouldStreamProvider);
        if (!shouldWatchLiveFinishes) {
          return AsyncValue.data(snapshot);
        }

        final watchedGameIds = displayedLiveGames
            .map((game) => game.gameId)
            .toList(growable: false);
        final updatesAsync = ref.watch(
          gameUpdatesBatchStreamProvider(
            LiveGamesBatchKey(
              scopeId: 'for_you:$eventId:${snapshot.tourId}',
              gameIds: displayedLiveGames.map((game) => game.gameId),
            ),
          ).select(
            (async) => async.whenData(
              (updates) => _LiveGameStatusProjection.fromUpdates(
                watchedGameIds,
                updates,
              ),
            ),
          ),
        );

        updatesAsync.whenData((updates) {
          for (final status in updates.statuses) {
            if (status.status != null && _isFinishedStatus(status.status!)) {
              Future.microtask(() {
                try {
                  ref
                      .read(forYouEventsProvider.notifier)
                      .refreshTopGamesForEvent(
                        eventId,
                        finishedGameId: status.gameId,
                        finishedStatus: status.status!,
                      );
                } on StateError {
                  // The section can be disposed while a stream event is queued.
                }
              });
            }
          }
        });
      }

      return AsyncValue.data(snapshot);
    },
    loading: () => const AsyncValue.loading(),
    error: (e, st) => AsyncValue.error(e, st),
  );
});

@immutable
class _LiveGameStatusProjection {
  const _LiveGameStatusProjection(this.statuses);

  factory _LiveGameStatusProjection.fromUpdates(
    List<String> gameIds,
    Map<String, LiveGameUpdate> updates,
  ) {
    return _LiveGameStatusProjection(
      List<_LiveGameStatus>.unmodifiable(
        gameIds.map(
          (gameId) => _LiveGameStatus(gameId, updates[gameId]?.status),
        ),
      ),
    );
  }

  final List<_LiveGameStatus> statuses;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _LiveGameStatusProjection) return false;
    return listEquals(statuses, other.statuses);
  }

  @override
  int get hashCode => Object.hashAll(statuses);
}

@immutable
class _LiveGameStatus {
  const _LiveGameStatus(this.gameId, this.status);

  final String gameId;
  final String? status;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is _LiveGameStatus &&
            other.gameId == gameId &&
            other.status == status;
  }

  @override
  int get hashCode => Object.hash(gameId, status);
}

/// Read-only snapshot alias for non-rendering code paths.
final forYouEventSnapshotProvider = Provider.autoDispose
    .family<AsyncValue<ForYouEventGamesSnapshot>, String>((ref, eventId) {
      final snapshot = ref.watch(
        forYouTopGamesSnapshotCacheProvider.select((cache) => cache[eventId]),
      );
      return snapshot == null
          ? const AsyncValue.loading()
          : AsyncValue.data(snapshot);
    });

bool _isFinishedStatus(String status) {
  return GameStatus.fromString(status).isFinished;
}

// ============================================================================
// BACKWARD COMPATIBILITY
// ============================================================================

final convertedForYouGamesProvider = Provider.autoDispose<List<GamesTourModel>>(
  (ref) {
    return const [];
  },
);
