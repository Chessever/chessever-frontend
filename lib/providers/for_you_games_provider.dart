import 'dart:async';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/error_logger_provider.dart';
import 'package:chessever2/providers/event_pin_refresh_provider.dart';
import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/for_you_games_logic.dart';
import 'package:chessever2/providers/live_refresh.dart';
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
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:chessever2/widgets/event_card/event_next_round_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const int kGamesPerEvent = 4;
const int _kPageSize = 20;
const Duration _kForYouStaleThreshold = Duration(minutes: 5);

/// The same while the reader is down the list: a new first page can move the
/// rows under them, and what it brings (a new event) shows near the top.
const Duration _kForYouAwayStaleThreshold = Duration(minutes: 30);

/// The same once an event the feed does not hold has gone live.
const Duration _kForYouNewLiveEventThreshold = Duration(minutes: 1);

/// How far down the list counts as reading it, in logical pixels.
const double kForYouAwayOffset = 24;

/// The most events one re-read of the list covers. Rows loaded beyond it
/// stay as they are.
const int _kForYouRereadLimit = 60;

/// Shortest time between two board reads caused by rounds changing or
/// displayed games finishing. At the end of a big Swiss round every finished
/// board asked for its own row again.
const Duration _kForYouTopGamesGap = Duration(seconds: 30);

/// "Round N, starts in X" is asked for again this often at most: it costs two
/// requests per card on screen, three while a round is late.
const Duration _kForYouNextRoundsAge = Duration(minutes: 15);

/// A list this old, when reading it again fails, is shown as an old one.
const Duration _kForYouOldListAge = Duration(minutes: 10);

/// How long the first page may take before Today shows the last list it had
/// instead of placeholders. The request carries on.
const Duration _kForYouSlowAnswer = Duration(seconds: 4);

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
/// the events in play it fetches below its pages all read these, so they
/// always agree, whatever the Events page is filtered to.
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

  /// When the list on screen was read, while it is an old one from this
  /// device because the server has not answered yet. Null for a list from the
  /// server, or one saved minutes ago.
  final DateTime? savedAt;

  const ForYouState({
    this.events = const [],
    this.isLoading = false,
    this.hasMore = true,
    this.error,
    this.savedAt,
  });

  ForYouState copyWith({
    List<GroupEventCardModel>? events,
    bool? isLoading,
    bool? hasMore,
    String? error,
    DateTime? savedAt,
  }) {
    return ForYouState(
      events: events ?? this.events,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      error: error,
      savedAt: savedAt ?? this.savedAt,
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
  // When the server last said which boards are in play.
  DateTime? _boardsConfirmedAt;
  // When the saved list shown at launch was read.
  DateTime? _savedPageAt;
  final Map<String, int> _sessionEventOrder = <String, int>{};
  int _nextSessionEventOrder = 0;
  bool _pendingFavoritePlayerOrderHydration = false;
  final Set<String> _handledUnknownLiveEventIds = <String>{};
  bool _isRefreshingTopGames = false;
  // The page fetch on its way that nobody asked for ([refreshIfStale]).
  Future<void>? _inPlaceFetch;
  // The reader reached the end of the list during a fetch.
  bool _loadMoreRequested = false;
  // Waits after failed reads of the list and of the rows' boards, and the
  // one timer that tries the list again when its wait is over.
  final LiveRetryGate _listGate = LiveRetryGate();
  final LiveRetryGate _boardGate = LiveRetryGate();
  Timer? _listRetryTimer;
  Timer? _slowAnswerTimer;
  // Events gone live that the list did not hold, with the list reads each may
  // still hurry: one, and one more when that answer came too early for it.
  final Map<String, int> _newLiveIds = <String, int>{};
  DateTime? _nextRoundsAt;
  // Events whose boards are to be read again, together, once
  // [_kForYouTopGamesGap] since the last such read is over.
  final Set<String> _queuedTopGameIds = <String>{};
  Timer? _queuedTopGamesTimer;
  DateTime? _topGamesReadAt;

  /// Whether the reader is down the list. Set by the feed's widget. The order
  /// holds still meanwhile ([_present]) and catches up back at the top, after
  /// the scroll that got there.
  bool get readerAway => _readerAway;
  bool _readerAway = false;
  set readerAway(bool away) {
    if (away == _readerAway) return;
    _readerAway = away;
    if (!away) Future.microtask(_catchUp);
  }
  final Set<String> _handledFinishedTopGameRefreshes = <String>{};
  // The live-board check ([checkLiveBoards]): each event's tours, read once
  // per feed load, and per event the boards in play a fetch was last asked
  // for, so one live set asks the server once.
  final Map<String, List<String>> _tourIdsByEvent = <String, List<String>>{};
  final Map<String, String> _liveRepickRequested = <String, String>{};
  bool _isCheckingLiveBoards = false;

  // [state]'s events are [_sessionEvents], the feed in its session order,
  // with the live events laid on top by [homeEventsOrder]. The session order
  // itself never changes for it.
  List<GroupEventCardModel> _sessionEvents = const <GroupEventCardModel>[];
  // Events in play that the loaded pages do not hold: the feed pages
  // [_kPageSize] events at a time by rating, and a live event can rank well
  // below them. Fetched by id whenever the live set changes and shown in the
  // live block; a page that later brings one in takes it over. The current
  // events the reader starred are kept here the same way, so a star puts any
  // of them on top, however far down the feed ranks it.
  List<GroupEventCardModel> _liveExtras = const <GroupEventCardModel>[];
  // Live ids fetched once and not shown in this feed (its filters keep them
  // out, or no event answers to them): never fetched again.
  final Set<String> _unlistedLiveIds = <String>{};
  // When each starred id was last asked for ([_starredIdsToFetch]).
  final Map<String, DateTime> _starsAskedAt = <String, DateTime>{};
  int _starsAskRound = 0;
  // Stars the last answer did not have among the current events.
  final Set<String> _starsNotCurrent = <String>{};
  // The stars Today was last laid out for ([_present]). A sign-out or a
  // re-read of the favorites passes through a moment without any, so what came
  // before is no measure.
  Set<String> _appliedStars = const <String>{};
  Future<void>? _liveExtrasLoad;
  bool _liveExtrasAgain = false;

  ForYouNotifier(this.ref, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const ForYouState(isLoading: true)) {
    _setupListeners();
    _loadInitial();
  }

  @override
  void dispose() {
    _listRetryTimer?.cancel();
    _slowAnswerTimer?.cancel();
    _queuedTopGamesTimer?.cancel();
    super.dispose();
  }

  void _setupListeners() {
    // Nothing waits on a timer while Today is not on screen. Back on it,
    // [forYouLiveBoardCheckProvider] checks the list at once and
    // [refreshForVisibility] the boards.
    ref.listen<bool>(forYouSurfaceVisibleProvider, (_, isVisible) {
      if (isVisible) return;
      _listRetryTimer?.cancel();
      _queuedTopGamesTimer?.cancel();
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
        if (_refreshLiveCategories(liveIds)) _requestLiveTopGames();
        if (_hasUnknownLiveEvents(liveIds)) {
          if (_surfaceVisible) unawaited(refreshIfStale());
        }
        // Today lists an event that just went live wherever the feed ranks
        // it, loaded or not.
        unawaited(_loadLiveExtras());
      });
    });

    ref.listen<AsyncValue<List<String>>>(liveRoundsIdProvider, (
      previous,
      next,
    ) {
      final liveRoundIds = next.valueOrNull;
      if (liveRoundIds == null) return;
      // The first value is no change: the page load reads the same boards.
      final before = previous?.valueOrNull;
      if (before == null || _sameStringSet(before, liveRoundIds)) return;
      _requestLiveTopGames();
    });

    ref.listen<AsyncValue<List<String>>>(liveTourIdProvider, (previous, next) {
      final liveTourIds = next.valueOrNull;
      if (liveTourIds == null) return;
      final before = previous?.valueOrNull;
      if (before == null || _sameStringSet(before, liveTourIds)) return;
      _requestLiveTopGames();
    });

    // The frozen "Round N · starts in X" line is the first thing to go stale
    // while backgrounded; re-resolve it even when the list is fresh enough.
    // The list itself is checked as soon as Today is visible again
    // ([forYouLiveBoardCheckProvider]).
    ref.listen<int>(appResumedSignalProvider, (_, __) {
      _invalidateNextRoundLines(olderThan: _kForYouNewLiveEventThreshold);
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
    ref.listen(favoriteEventsProvider, (_, next) {
      final favorites = next.valueOrNull;
      if (favorites == null) return;
      if (setEquals(_starIds(favorites), _appliedStars)) return;
      _reapplySessionOrderForFavoriteChange(starred: true);
      unawaited(_loadLiveExtras());
    });
  }

  bool get _surfaceVisible => ref.read(forYouSurfaceVisibleProvider);

  /// A live event id we've never rendered usually means a brand-new event
  /// started while this feed was sitting on already-fetched pages — re-read
  /// the list soon so it can enter it. Guarded per-id so ids that legitimately
  /// never enter the personalized feed (e.g. filtered out) don't refetch on
  /// every live-ids emission.
  bool _hasUnknownLiveEvents(List<String> liveIds) {
    if (state.isLoading || state.events.isEmpty) return false;

    final knownIds = state.events.map((event) => event.id).toSet();
    var hasNewUnknownId = false;
    for (final id in liveIds) {
      if (knownIds.contains(id)) continue;
      if (_handledUnknownLiveEventIds.add(id)) {
        _newLiveIds[id] = 2;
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
      // Today follows the live set even when no card changed state.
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
    _slowAnswerTimer = Timer(_kForYouSlowAnswer, () {
      if (!mounted || state.events.isNotEmpty || !state.isLoading) return;
      unawaited(
        _showCachedFeed(budget: _kForYouFallbackCacheBudget, fallback: true),
      );
    });
    await _showCachedFeed(budget: _kForYouLaunchCacheBudget);
    await fetch;
  }

  /// Shows the saved feed for the current filter while Today has no events
  /// and is loading or failed. A newer server page always wins. A [fallback]
  /// read, after a slow or failed fetch, also accepts an older page, and shows
  /// none of its boards as still being played: whether they are, only the
  /// server knows. A board that is shows live again with its first update.
  /// Events are live by today's live ids, never by saved ones. [budget] bounds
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
        final old = !cached.isFreshFor(filterKey, DateTime.now());
        ref.read(forYouTopGamesSnapshotCacheProvider.notifier).state = {
          for (final model in models)
            model.id: buildForYouTopGamesSnapshot(
              eventId: model.id,
              games: cached.gamesByEventId[model.id] ?? const <Games>[],
              maxGames: kGamesPerEvent,
            ),
        };
        if (old) _showNoBoardAsLive();
        _savedPageAt = cached.cachedAt;
        // Do not freeze session order from provisional cached data. The fresh
        // page still receives the usual personalized ranking.
        state = state.copyWith(
          events: _present(_sortLikeCurrentTab(models)),
          hasMore: cached.hasMore,
          error: state.error,
          savedAt: old ? cached.cachedAt : null,
        );
        StartupTrace.mark('today:cache:published');
      }
    } catch (_) {
      // An unavailable cache leaves the normal network load in charge.
    }
  }

  /// The boards on screen are too old to say which are still being played: no
  /// clock runs on them. One that is shows live again with its next update.
  void _showNoBoardAsLive() {
    final boards = ref.read(forYouTopGamesSnapshotCacheProvider.notifier);
    boards.state = {
      for (final MapEntry(key: eventId, value: row) in boards.state.entries)
        eventId: ForYouEventGamesSnapshot(
          eventId: row.eventId,
          tourId: row.tourId,
          visibleGames: [
            for (final game in row.visibleGames)
              game.gameStatus.isOngoing
                  ? game.copyWith(gameStatus: GameStatus.unknown)
                  : game,
          ],
          pinnedIds: row.pinnedIds,
          manualPinnedIds: row.manualPinnedIds,
          autoPinnedIds: row.autoPinnedIds,
          unpinnedOverrideIds: row.unpinnedOverrideIds,
        ),
    };
  }

  /// After a failed read: a list that has become old meanwhile says so,
  /// unless its boards are still being confirmed.
  void _markListOld() {
    final readAt = _lastRefreshAt ?? _savedPageAt;
    if (readAt == null || state.events.isEmpty) return;
    final now = _now();
    bool old(DateTime at) => now.difference(at).abs() >= _kForYouOldListAge;
    if (!old(readAt) || !old(_boardsConfirmedAt ?? readAt)) return;
    _showNoBoardAsLive();
    // The line saying so would push the rows down under a reader.
    if (state.savedAt == null && !readerAway) {
      state = state.copyWith(error: state.error, savedAt: readAt);
    }
  }

  /// One feed or board RPC: bounded by [_kForYouRequestTimeout] per attempt
  /// and retried once on a timeout or dropped connection. No retry once the
  /// fetch was replaced, or once it outlived [_kForYouStalledFetchAge]: that
  /// one was frozen across a suspension, and `_fetchPage` restarts it whole.
  /// A read nobody is waiting for ([retry] false) is sent once: its own wait
  /// ([_listGate]) brings the next one.
  Future<T> _feedRequest<T>(
    Future<T> Function() request, {
    bool Function()? isCurrent,
    bool retry = true,
  }) {
    return retryTransientRead(
      () => request().timeout(_kForYouRequestTimeout),
      delays: retry ? _kForYouRetryDelays : const [],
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
    final underWay = _inPlaceFetch;
    if (_isFetching && underWay != null) {
      // As new as a second read would be. With nothing to show (Retry on the
      // error page), show that it is loading.
      if (state.events.isEmpty) state = state.copyWith(isLoading: true);
      await underWay;
      return;
    }
    if (_isFetching) {
      _queuedFeedRefresh = true;
      return;
    }
    _invalidateNextRoundLines();
    state = state.copyWith(isLoading: true, error: null);
    await _fetchPage(isInitial: true);
  }

  /// Re-resolves the "Round N · starts in X" line for every event currently
  /// in the feed. `eventNextRoundProvider` is deliberately kept alive
  /// (see its doc) and by itself only follows the event going live and back
  /// and a late round, so a pre-play `starts_at`
  /// ingestion estimate would otherwise stay frozen for the whole session.
  /// Piggybacking on the already-throttled refresh paths keeps it honest
  /// without extra polling; consumers keep the previous value while the
  /// future re-resolves, so this never flips cards back to shimmer.
  void _invalidateNextRoundLines({Duration olderThan = Duration.zero}) {
    final now = _now();
    final last = _nextRoundsAt;
    if (last != null && now.difference(last).abs() < olderThan) return;
    _nextRoundsAt = now;
    for (final event in state.events) {
      ref.invalidate(eventNextRoundProvider(event.id));
    }
  }

  /// Whether the list on screen is due to be read again.
  bool _listDue(DateTime now) {
    // Nothing from the server yet: a saved list, or none.
    final lastRefreshAt = _lastRefreshAt;
    if (lastRefreshAt != null && now.isBefore(lastRefreshAt)) return true;
    return resolveForYouVisibilityRefresh(
          lastFeedRefreshAt: lastRefreshAt,
          now: now,
          maxFeedAge: readerAway
              ? _kForYouAwayStaleThreshold
              : _newLiveIds.isNotEmpty
              ? _kForYouNewLiveEventThreshold
              : _kForYouStaleThreshold,
        ) ==
        ForYouVisibilityRefresh.fullFeed;
  }

  /// Re-reads the event list in place when it is old, or when the last read
  /// failed and the wait after that failure is over ([_listGate]). The rows
  /// stay while it runs and if it fails.
  ///
  /// Called every [kForYouLiveBoardCheckInterval] while Today is on screen
  /// and at once when it returns to it ([forYouLiveBoardCheckProvider]), so
  /// time spent suspended is caught up on the first check.
  Future<void> refreshIfStale() async {
    if (!mounted) return;
    _abandonStalledFetch();
    if (_isFetching) return;
    final now = _now();
    // Still loading here: the read it waited for was dropped as stalled.
    if (!state.isLoading && !_listDue(now)) return;
    if (!_listGate.isOpen(now)) {
      _retryListLater();
      return;
    }
    _invalidateNextRoundLines(olderThan: _kForYouNextRoundsAge);
    _loadMoreRequested = false;
    final before = _lastRefreshAt;
    await (_inPlaceFetch = _fetchPage(isInitial: true, inPlace: true));
    // Only after a list that landed: a failed read has its own wait.
    final landed = !identical(before, _lastRefreshAt);
    if (mounted && landed && _loadMoreRequested) unawaited(loadMore());
  }

  /// Tries the list again when the wait after its last failure is over, if
  /// Today is still on screen then.
  void _retryListLater() {
    _listRetryTimer?.cancel();
    if (!_surfaceVisible) return;
    _listRetryTimer = Timer(
      _listGate.remaining(_now()) + const Duration(milliseconds: 50),
      () {
        if (mounted && _surfaceVisible) unawaited(refreshIfStale());
      },
    );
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
    _inPlaceFetch = null;
    _fetchStartedAt = null;
    _queuedFeedRefresh = false;
    return true;
  }

  /// Asks for the next page, unless one is on its way, none can follow, or
  /// the last one failed too recently ([forYouLoadMoreBackoff]). Below a
  /// saved list none can: the first page comes first ([refreshIfStale]).
  Future<void> loadMore() async {
    if (_isFetching) _loadMoreRequested = true;
    if (_isFetching || !state.hasMore || state.isLoading) return;
    if (_lastRefreshAt == null) return;
    final retryAt = _loadMoreRetryAt;
    if (retryAt != null && _now().isBefore(retryAt)) return;
    await _fetchPage(isInitial: false);
  }

  /// Catches up when Today becomes visible: the whole list if it is due
  /// ([refreshIfStale]), else the boards of its live events, unless they were
  /// read moments ago.
  Future<void> refreshForVisibility() async {
    _abandonStalledFetch();
    if (_isFetching || state.isLoading) return;
    if (_listDue(_now())) {
      await refreshIfStale();
      return;
    }
    if (_topGamesWait(_now()) == Duration.zero) {
      _requestLiveTopGames();
    } else {
      _requestTopGames(const <String>[]);
    }
  }

  /// Rounds started or ended somewhere, or a loaded event went live: the
  /// boards the live events show may be others now.
  void _requestLiveTopGames() => _requestTopGames([
    for (final event in _topGamesRefreshCandidates(state.events)) event.id,
  ]);

  /// What is left before the boards may be read again for a change.
  Duration _topGamesWait(DateTime now) {
    final last = _topGamesReadAt;
    final since = last == null ? null : now.difference(last);
    final gap = since == null || since.isNegative || since > _kForYouTopGamesGap
        ? Duration.zero
        : _kForYouTopGamesGap - since;
    final retry = _boardGate.remaining(now);
    return retry > gap ? retry : gap;
  }

  /// Reads the boards of [eventIds], now or together with whatever else asks
  /// before [_topGamesWait] is over. While Today is not on screen they only
  /// queue; [refreshForVisibility] sends them.
  void _requestTopGames(Iterable<String> eventIds) {
    _queuedTopGameIds.addAll(eventIds);
    _queuedTopGamesTimer?.cancel();
    if (_queuedTopGameIds.isEmpty || !_surfaceVisible) return;
    // A list read on its way brings every row's boards.
    final wait = _isRefreshingTopGames || _isFetching
        ? const Duration(seconds: 1)
        : _topGamesWait(_now());
    if (wait > Duration.zero) {
      _queuedTopGamesTimer = Timer(wait, () {
        if (mounted) _requestTopGames(const <String>[]);
      });
      return;
    }
    unawaited(_readQueuedTopGames());
  }

  Future<void> _readQueuedTopGames() async {
    final events = [
      for (final event in state.events)
        if (_queuedTopGameIds.contains(event.id)) event,
    ];
    _queuedTopGameIds.clear();
    if (events.isEmpty) return;
    _topGamesReadAt = _now();
    _isRefreshingTopGames = true;
    try {
      await _prefetchTopGames(
        events,
        replace: false,
        refreshFavoritePlayerCounts: false,
        retry: false,
      );
      if (!mounted) return;
      _boardGate.reset();
      _boardsConfirmedAt = _now();
    } catch (e, stack) {
      if (!mounted) return;
      _boardGate.failed(_now());
      _queuedTopGameIds.addAll(events.map((event) => event.id));
      if (e is! NetworkException && !isTransientReadRequestError(e)) {
        _logErrorToSentry(e, stack);
      }
    } finally {
      _isRefreshingTopGames = false;
    }
    // Asked for meanwhile, or failed: again once the wait is over.
    if (mounted) _requestTopGames(const <String>[]);
  }

  void refreshTopGamesForEvent(
    String eventId, {
    String? finishedGameId,
    String? finishedStatus,
  }) {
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

    _requestTopGames([eventId]);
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
        !_boardGate.isOpen(_now()) ||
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
      if (needed.isEmpty) {
        _boardsConfirmedAt = _now();
        // This light read says nothing about a boards read that failed and
        // still waits its turn.
        if (_queuedTopGameIds.isEmpty) _boardGate.reset();
        return;
      }
      // Another top-games read started during the check; the next check
      // looks again.
      if (_isRefreshingTopGames || _isFetching) return;

      for (final eventId in needed) {
        _liveRepickRequested[eventId] = forYouLiveBoardsSignature(
          liveByEvent[eventId]!,
        );
      }
      debugPrint('[ForYou] Boards in play changed for $needed; fetching rows');
      _topGamesReadAt = _now();
      _isRefreshingTopGames = true;
      try {
        await _prefetchTopGames(
          [
            for (final event in events)
              if (needed.contains(event.id)) event,
          ],
          replace: false,
          refreshFavoritePlayerCounts: false,
          retry: false,
        );
        _boardGate.reset();
        _boardsConfirmedAt = _now();
      } catch (_) {
        // The rows still show the old boards, so the same boards in play must
        // be asked for again: otherwise a finished round stayed on screen
        // until the next start or finish.
        needed.forEach(_liveRepickRequested.remove);
        rethrow;
      } finally {
        _isRefreshingTopGames = false;
      }
    } catch (e, stack) {
      _boardGate.failed(_now());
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

  /// Reads the first page ([isInitial]) or the next one. [inPlace] re-reads
  /// what is loaded behind the rows on screen: no loading state, the rows
  /// loaded beyond [_kForYouRereadLimit] stay, and a failure changes nothing
  /// the reader sees.
  Future<void> _fetchPage({
    required bool isInitial,
    bool inPlace = false,
  }) async {
    if (_isFetching) return;
    _isFetching = true;
    _listRetryTimer?.cancel();
    final loaded = inPlace ? _offset : 0;
    final offset = isInitial ? 0 : _offset;
    final limit = inPlace
        ? loaded.clamp(_kPageSize, _kForYouRereadLimit)
        : _kPageSize;
    // A first page brings the boards of its rows; no need to ask twice.
    final queuedBoards = isInitial ? {..._queuedTopGameIds} : const <String>{};
    if (isInitial) _queuedTopGameIds.clear();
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

      final answer = await _feedRequest(
        () => repo.getForYouGroupBroadcasts(
          // One more than is loaded tells whether anything follows.
          limit: inPlace ? limit + 1 : limit,
          offset: offset,
          timeControlFilters: formatFilters.isNotEmpty ? formatFilters : null,
          minElo: hasEloFilter ? minElo : null,
          maxElo: hasEloFilter ? maxElo : null,
          statusFilters: statusFilters.isNotEmpty ? statusFilters : null,
        ),
        isCurrent: isCurrent,
        retry: !inPlace,
      );
      if (!isCurrent()) return;
      final filteredBroadcasts = answer.take(limit).toList();
      if (inPlace && filteredBroadcasts.isEmpty && state.events.isNotEmpty) {
        // Today always has events; an empty answer over a full list is a
        // backend in trouble.
        throw GenericApiException('Today answered with no events');
      }
      final keepsTail = loaded > limit;
      final dbHasMore = keepsTail
          ? state.hasMore
          : inPlace
          ? answer.length > limit
          : answer.length >= limit;

      debugPrint(
        '[ForYou] Fetched ${filteredBroadcasts.length} from RPC '
        '(offset: $offset, filters: format=$formatFilters, '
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
      // every event it does not hold. Today still lists the live ones among
      // those, so their boards are fetched along with the page's.
      final keptLive = isInitial
          ? _liveRowsOutside(models)
          : const <GroupEventCardModel>[];
      final gamesByEventId = await _prefetchTopGames(
        [...models, ...keptLive],
        replace: isInitial && !inPlace,
        // The hearts of events already in the list do not change by time.
        refreshFavoritePlayerCounts:
            !inPlace ||
            models.any((event) => !_sessionEventOrder.containsKey(event.id)),
        isCurrent: isCurrent,
        retry: !inPlace,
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

      // Only now: a page whose boards failed was not shown, and the next
      // request has to cover it again.
      _offset = keepsTail ? loaded : offset + filteredBroadcasts.length;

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
        final sorted = _sortPageOnceForSession(models);
        final read = {for (final event in models) event.id};
        final session = [
          ...sorted,
          // Beyond the re-read, or ranked below it now. Only the finished
          // ones go.
          if (keepsTail)
            for (final event in _sessionEvents)
              if (!read.contains(event.id) &&
                  event.tourEventCategory != TourEventCategory.completed)
                event,
        ];
        _liveExtras = [
          for (final event in _liveRowsOutside(session))
            event.withLiveIds(currentLiveIds),
        ];
        // The reader asked for a fresh list: that holds for starred events
        // below it too.
        if (!inPlace) {
          _starsAskedAt.clear();
          _starsAskRound++;
        }
        final hasBoards = gamesByEventId.values.any(
          (games) => games.isNotEmpty,
        );
        final next = ForYouState(
          events: _present(session),
          isLoading: false,
          hasMore: dbHasMore,
          // The boards on screen are then still the saved ones.
          savedAt: hasBoards ? null : state.savedAt,
        );
        if (state.isLoading ||
            state.error != null ||
            state.savedAt != null ||
            state.hasMore != next.hasMore ||
            !listEquals(state.events, next.events)) {
          state = next;
        }
        StartupTrace.mark('today:published');
        _slowAnswerTimer?.cancel();
        final readAt = _now();
        _topGamesReadAt = readAt;
        _nextRoundsAt ??= readAt;
        if (hasBoards || models.isEmpty) {
          _lastRefreshAt = readAt;
          _boardsConfirmedAt = readAt;
          _newLiveIds
            ..updateAll((_, reads) => reads - 1)
            ..removeWhere((id, reads) => reads <= 0 || read.contains(id));
          _listGate.reset();
          _boardGate.reset();
        } else {
          // Events but not one board: there was no session at that moment.
          // Nothing would show, so ask again as after a failure.
          _listGate.failed(readAt);
          _retryListLater();
        }
        // A new stage can add a tour to an event.
        _tourIdsByEvent.clear();
        // Events that went live below the first page since, and boards for
        // live rows kept while this page was in flight.
        unawaited(_loadLiveExtras());
        _maybeFinalizePendingFavoritePlayerOrder();
        // A page without boards never replaces the one saved before.
        if (hasBoards) {
          final firstPage = filteredBroadcasts.take(_kPageSize).toList();
          unawaited(
            ref
                .read(forYouFeedLocalStorageProvider)
                .write(
                  ForYouFeedCacheEntry(
                    filterKey: forYouFeedCacheFilterKey(appliedFilters),
                    cachedAt: readAt,
                    broadcasts: firstPage,
                    gamesByEventId: {
                      for (final event in firstPage)
                        event.id: ?gamesByEventId[event.id],
                    },
                    hasMore:
                        dbHasMore ||
                        filteredBroadcasts.length > firstPage.length,
                  ),
                ),
          );
        }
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
        if (state.events.isEmpty || state.isLoading) {
          _queuedFeedRefresh = true;
        } else if (isInitial) {
          // Rows are on screen: again in place, so none of them go.
          _retryListLater();
        }
        _queuedTopGameIds.addAll(queuedBoards);
        return;
      }
      // One report per outage, not one per try.
      final firstFailure = !_listGate.failing;
      if (isInitial) {
        _listGate.failed(_now());
      } else {
        // Not again until the back-off ends, however often the reader's end
        // of the list asks ([loadMore]).
        _loadMoreFailures++;
        _loadMoreRetryAt = _now().add(forYouLoadMoreBackoff(_loadMoreFailures));
      }
      debugPrint('[ForYou] Error: $e');
      debugPrint('[ForYou] Stack: $stack');
      if (firstFailure) _logErrorToSentry(e, stack);
      // Prefer the saved feed to the error page. The error stays recorded,
      // so the next visibility or resume refresh fetches again.
      if (state.events.isEmpty) {
        await _showCachedFeed(
          budget: _kForYouFallbackCacheBudget,
          fallback: true,
        );
        if (!isCurrent()) return;
      }
      // A failed re-read leaves a list that has rows as it is.
      if (!inPlace || state.events.isEmpty || state.isLoading) {
        state = state.copyWith(isLoading: false, error: e.toString());
      }
      if (isInitial) {
        _markListOld();
        _retryListLater();
        _requestTopGames(queuedBoards);
      }
    } finally {
      // An abandoned fetch no longer owns the flags; its replacement does.
      if (generation == _fetchGeneration) {
        _isFetching = false;
        _inPlaceFetch = null;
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
  /// reshuffle the rest of the feed. Today's order ([homeEventsOrder]) is
  /// laid over it, with the live events below the loaded pages included.
  ///
  /// While the reader is down the list ([readerAway]) what is on screen keeps
  /// its place and new events join at the end; the order is laid out again
  /// back at the top. A star the reader just pressed ([starred]) moves its
  /// event at once, and nothing else.
  List<GroupEventCardModel> _present(
    List<GroupEventCardModel> session, {
    bool starred = false,
  }) {
    _sessionEvents = session;
    final liveIds = _liveIds();
    _appliedStars = _starIds(ref.read(favoriteEventsProvider).valueOrNull);
    final isStarred = _starTest();
    final keeps = _extraTest(liveIds, isStarred);
    final loaded = {for (final event in session) event.id};
    final events = [
      ...session,
      for (final event in _liveExtras)
        if (!loaded.contains(event.id) && keeps(event)) event,
    ];
    final starredIds = {
      for (final event in events)
        if (isStarred(event)) event.id,
    };
    if (readerAway && state.events.isNotEmpty) {
      final waiting = {for (final event in events) event.id: event};
      final held = [
        for (final shown in state.events) ?waiting.remove(shown.id),
        ...waiting.values,
      ];
      if (!starred) return held;
      return [
        for (final event in held)
          if (starredIds.contains(event.id)) event,
        for (final event in held)
          if (!starredIds.contains(event.id)) event,
      ];
    }
    final players = ref.read(eventFavoritePlayersCacheProvider);
    return homeEventsOrder(
      events,
      liveIds: liveIds,
      starredIds: starredIds,
      heartedIds: {
        for (final event in events)
          if (players[event.id]?.hasFavorites ?? false) event.id,
      },
    );
  }

  static Set<String> _starIds(List<FavoriteEvent>? favorites) => {
    for (final favorite in favorites ?? const <FavoriteEvent>[])
      if (favorite.eventId.isNotEmpty) favorite.eventId,
  };

  /// Whether the reader starred an event, matched as its card's star is.
  bool Function(GroupEventCardModel event) _starTest() {
    final starredAt = favoriteEventStars(
      ref.read(favoriteEventsProvider).valueOrNull ?? const <FavoriteEvent>[],
    );
    return (event) => starredAt([event.id], event.title) != null;
  }

  /// Whether an event below the loaded pages is still listed: while it is in
  /// play or starred, and after that until a reader down the list is back at
  /// the top. Whether a starred one is over is for the server to say
  /// ([_starsNotCurrent]): Current also holds events between two rounds, whose
  /// dates alone say completed.
  bool Function(GroupEventCardModel event) _extraTest(
    Set<String> liveIds,
    bool Function(GroupEventCardModel event) isStarred,
  ) =>
      (event) =>
          isLiveEvent(event, liveIds) ||
          isStarred(event) && !_starsNotCurrent.contains(event.id) ||
          readerAway && state.events.any((shown) => shown.id == event.id);

  /// Back at the top: the order as it stands now, and what is due below it.
  void _catchUp() {
    if (!mounted) return;
    _republish();
    unawaited(_loadLiveExtras());
  }

  /// Shows the session order again, laid out in Today's order as it stands.
  void _republish() {
    if (!mounted) return;
    final next = _present(_sessionEvents);
    if (listEquals(next, state.events)) return;
    state = state.copyWith(events: next, error: state.error);
  }

  /// The live and starred events, loaded or kept below the pages, that [page]
  /// does not hold: what a first page would otherwise drop from the top.
  List<GroupEventCardModel> _liveRowsOutside(List<GroupEventCardModel> page) {
    final keeps = _extraTest(_liveIds(), _starTest());
    final seen = {for (final event in page) event.id};
    return [
      for (final event in [..._sessionEvents, ..._liveExtras])
        if (keeps(event) && seen.add(event.id)) event,
    ];
  }

  /// Fetches, by id, the events in play that no loaded page holds, keeps the
  /// ones Today's filters let through ([todayFeedFilters], none: so every
  /// one; [liveEventPassesForYouFilters]) in [_liveExtras] with their boards,
  /// and shows them in Today's live block. The starred events that are on now
  /// ([_starredIdsToFetch]) come the same way and lead Today.
  ///
  /// One run at a time. A call during a run gets another run once it ends,
  /// against the live set as it is then, and its future completes after that
  /// run.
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

  /// The broadcasts among the reader's hundred newest stars that no loaded
  /// page ([loaded]) holds and that are due: one listed below the pages every
  /// ten minutes, one that was not current every hour, as it may have started.
  List<String> _starredIdsToFetch(Set<String> loaded) {
    final favorites = [
      ...?ref.read(favoriteEventsProvider).valueOrNull,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final now = _now();
    final kept = {for (final event in _liveExtras) event.id};
    bool due(String id) {
      final asked = _starsAskedAt[id];
      return asked == null ||
          now.difference(asked) >
              (kept.contains(id)
                  ? const Duration(minutes: 10)
                  : const Duration(hours: 1));
    }

    final ids = {
      for (final favorite in favorites)
        for (final id in [
          favorite.eventId,
          favorite.metadata['source_event_id'] as String? ?? '',
        ])
          if (id.isNotEmpty &&
              !isNonEventFavoriteId(id) &&
              !isSyntheticFavoriteEventId(id))
            id,
    }.take(100);
    return [
      for (final id in ids)
        if (!loaded.contains(id) && due(id)) id,
    ];
  }

  Future<void> _fetchLiveExtras() async {
    final liveIds = _liveIds();
    // Before the first page there is nothing to be below; it asks again.
    if (_sessionEvents.isEmpty && state.isLoading) return;
    // Kept events that are neither in play nor starred any more go.
    final keeps = _extraTest(liveIds, _starTest());
    _liveExtras = [
      for (final event in _liveExtras)
        if (keeps(event)) event,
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
        // Asked again on the next live change.
        debugPrint('[ForYou] Live events below the loaded pages: $error');
        if (!mounted) return;
      }
    }

    final starred = _starredIdsToFetch({
      for (final event in _sessionEvents) event.id,
      for (final event in found) event.id,
    });
    if (starred.isNotEmpty) {
      final round = _starsAskRound;
      try {
        final broadcasts = await ref
            .read(groupBroadcastRepositoryProvider)
            .getCurrentGroupBroadcastsByIds(starred)
            .timeout(_kForYouRequestTimeout);
        if (!mounted) return;
        // The live set may have moved on while this was asked.
        final liveNow = _liveIds();
        final liveIdList = liveNow.toList(growable: false);
        final current = {
          for (final broadcast in broadcasts)
            broadcast.id: GroupEventCardModel.fromGroupBroadcast(
              broadcast,
              liveIdList,
            ),
        };
        for (final id in starred) {
          current.containsKey(id)
              ? _starsNotCurrent.remove(id)
              : _starsNotCurrent.add(id);
          // A refresh meanwhile wants its own answer.
          if (round == _starsAskRound) _starsAskedAt[id] = _now();
        }
        final kept = {for (final event in _liveExtras) event.id};
        found = [
          ...found,
          for (final event in current.values)
            if (!kept.contains(event.id)) event,
        ];
        final keeps = _extraTest(liveNow, _starTest());
        _liveExtras = [
          for (final event in _liveExtras)
            if (current[event.id] ?? event case final row when keeps(row)) row,
        ];
      } catch (error) {
        // Asked again on the next run.
        debugPrint('[ForYou] Starred events below the loaded pages: $error');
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
        for (final event in found) {
          _starsAskedAt.remove(event.id);
        }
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
    bool retry = true,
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
      retry: retry,
    );
    if (!mounted || (isCurrent != null && !isCurrent())) {
      return gamesByEventId;
    }

    final snapshots = <String, ForYouEventGamesSnapshot>{
      for (final model in models)
        // No boards at all is the answer without a session; it must not hide
        // the sections on screen.
        if (gamesByEventId.isNotEmpty || !notifier.state.containsKey(model.id))
          model.id: buildForYouTopGamesSnapshot(
            eventId: model.id,
            games: gamesByEventId[model.id] ?? const <Games>[],
            maxGames: kGamesPerEvent,
          ),
    };

    final merged = mergeForYouTopGameSnapshots(
      current: notifier.state,
      incoming: snapshots,
      replace: replace && gamesByEventId.isNotEmpty,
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
    } else {
      _republish();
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
    } else {
      // A player was followed or unfollowed, or the account changed.
      _republish();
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

  /// Re-rank when the starred id set changes. Even when the session order is
  /// already correct, the presented order (stars laid over it) can differ, so
  /// it is published again at once.
  void _reapplySessionOrderForFavoriteChange({bool starred = false}) {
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
    if (!orderChanged) {
      final next = _present(_sessionEvents, starred: starred);
      if (!listEquals(next, state.events)) {
        state = state.copyWith(events: next);
      }
      return;
    }

    _sessionEventOrder
      ..clear()
      ..addEntries(
        sortedEvents.indexed.map((entry) => MapEntry(entry.$2.id, entry.$1)),
      );
    _nextSessionEventOrder = sortedEvents.length;
    state = state.copyWith(events: _present(sortedEvents, starred: starred));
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

/// Whether the For You feed's own query would list [broadcast], an event in
/// play, under [filters]: the time-control, Elo and status clauses of
/// `get_for_you_group_broadcasts`, which a page fetch sends as parameters.
/// Today fetches events below the loaded pages by id, so it applies them
/// itself.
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

/// Keeps Today current: runs [ForYouNotifier.refreshIfStale] and
/// [ForYouNotifier.checkLiveBoards] every [kForYouLiveBoardCheckInterval]
/// while something watches it and Today is on screen with the app in the
/// foreground ([forYouSurfaceVisibleProvider] is false once the app is
/// inactive, paused or hidden), and once at once when that starts. Never
/// polls in the background.
///
/// Watched by `ForYouGamesWidget` while Today is drawn.
final forYouLiveBoardCheckProvider = Provider.autoDispose<void>((ref) {
  if (!ref.watch(forYouSurfaceVisibleProvider)) return;
  if (!ref.watch(shouldStreamProvider)) return;
  void check() {
    // Read each time: applying a filter on the Events page replaces it.
    final notifier = ref.read(forYouEventsProvider.notifier);
    if (!notifier.mounted) return;
    // First: a list read on its way brings the boards too.
    unawaited(notifier.refreshIfStale());
    unawaited(notifier.checkLiveBoards());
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
