import 'dart:async';
import 'dart:convert';
import 'package:chessever2/utils/confirmed_saved_row_edit.dart';
import '../services/watch_companion_service.dart';
import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/repository/favorites/favorite_metadata.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/tournament_telemetry.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Provider for managing event favorites
/// Business logic lives here, not in a separate repository
final favoriteEventsProvider =
    AsyncNotifierProvider<FavoriteEventsNotifier, List<FavoriteEvent>>(
      FavoriteEventsNotifier.new,
    );

class FavoriteEventsNotifier extends AsyncNotifier<List<FavoriteEvent>> {
  static const String _cacheKey = 'cached_favorite_events';

  SupabaseClient get _supabase => Supabase.instance.client;

  String? _getCurrentUserId() => _supabase.auth.currentUser?.id;
  String? get smartEventEditUserId => _getCurrentUserId();

  /// Guards concurrent fetches so only one Supabase request + cache write
  /// happens at a time.
  Completer<List<FavoriteEvent>>? _fetchCompleter;

  /// Counts the stars given and taken, each when it is tapped and again when
  /// the server has it. A read that began before the last one may miss it.
  int _writes = 0;

  /// [_writes] when [_fetchCompleter]'s read began.
  int _fetchWrites = 0;
  int _confirmedEditEpoch = 0;
  int _confirmedEdits = 0;
  String? _confirmedEditUserId;

  /// False between an invalidation and the next build, when `state` is shut.
  bool _alive = true;

  @override
  Future<List<FavoriteEvent>> build() async {
    _alive = true;
    ref.onDispose(() => _alive = false);
    // Starred or unstarred on another phone meanwhile.
    ref.listen(appResumedSignalProvider, (_, _) => unawaited(fetchChanges()));
    return await _loadFavorites();
  }

  Future<List<FavoriteEvent>> _loadFavorites() async {
    try {
      final cached = await _getCachedEvents();
      if (cached.isNotEmpty) {
        unawaited(_refreshFromSupabase());
        return cached;
      }

      return await _fetchFavoritesFromSupabase();
    } catch (e, st) {
      debugPrint('[FavoriteEvents] Error fetching from Supabase: $e');
      debugPrint('[FavoriteEvents] Stack: $st');

      // Fallback to local cache
      return await _getCachedEvents();
    }
  }

  Future<List<FavoriteEvent>> _fetchFavoritesFromSupabase() async {
    final editEpoch = _confirmedEditEpoch;
    // Deduplicate concurrent calls (build + unawaited refresh racing), but
    // never answer a read after a write with one from before it.
    final running = _fetchCompleter;
    if (running != null && _fetchWrites == _writes) return running.future;

    final completer = _fetchCompleter = Completer<List<FavoriteEvent>>();
    final writes = _fetchWrites = _writes;
    try {
      final userId = _getCurrentUserId();
      if (userId == null) {
        debugPrint('[FavoriteEvents] No user logged in, returning empty list');
        final result = <FavoriteEvent>[];
        completer.complete(result);
        return result;
      }

      // Fetch from Supabase (source of truth)
      final response = await _supabase
          .from('user_favorite_events')
          .select()
          .eq('user_id', userId)
          .order('created_at', ascending: false);

      final events = (response as List)
          .map((json) => FavoriteEvent.fromSupabase(json))
          .toList();

      // Cache locally in background (Supabase stays primary path)
      if (_confirmedEdits == 0 &&
          editEpoch == _confirmedEditEpoch &&
          writes == _writes) {
        unawaited(_cacheEvents(events, userId));
      }

      debugPrint(
        '[FavoriteEvents] Fetched ${events.length} events from Supabase',
      );
      completer.complete(events);
      return events;
    } catch (e) {
      final cached = await _getCachedEvents();
      completer.complete(cached);
      return cached;
    } finally {
      if (identical(_fetchCompleter, completer)) _fetchCompleter = null;
    }
  }

  Future<void> _refreshFromSupabase() async {
    final epoch = _confirmedEditEpoch;
    final writes = _writes;
    try {
      final events = await _fetchFavoritesFromSupabase();
      if (_confirmedEdits > 0 || epoch != _confirmedEditEpoch) return;
      // A star given or taken since: the refresh after it shows the list.
      if (writes != _writes || !_alive) return;
      state = AsyncValue.data(events);
      _syncFavoriteCountAnalytics(events.length);
    } catch (e, st) {
      debugPrint('[FavoriteEvents] Refresh error: $e');
      debugPrint('[FavoriteEvents] Stack: $st');
    }
  }

  /// Fresh, fail-closed read for an explicit saved Smart Event edit. Unlike
  /// ordinary first paint this must never interpret an unavailable cache as
  /// an intentional unstar. No source data is changed by reading.
  Future<List<FavoriteEvent>> readForSmartEventEdit() async {
    await future;
    final uid = _getCurrentUserId();
    if (_confirmedEdits > 0 && uid != _confirmedEditUserId) {
      throw const SavedRowConflict();
    }
    if (uid == null) return const [];
    final rows = await _supabase
        .from('user_favorite_events')
        .select()
        .eq('user_id', uid)
        .order('created_at', ascending: false);
    if (_getCurrentUserId() != uid) throw const SavedRowConflict();
    final events = [for (final row in rows) FavoriteEvent.fromSupabase(row)];
    state = AsyncData(events);
    await _cacheEvents(events, uid);
    return events;
  }

  /// Scope stale background refresh suppression across the coordinator's
  /// forward writes AND compensation. Unrelated rows are always re-read.
  void beginConfirmedSmartEventEdit() {
    if (_confirmedEdits == 0) _confirmedEditUserId = _getCurrentUserId();
    _confirmedEdits++;
    _confirmedEditEpoch++;
  }

  void endConfirmedSmartEventEdit() {
    _confirmedEdits--;
    _confirmedEditEpoch++;
  }

  Future<void> writeSmartEventEdit(
    FavoriteEvent? before,
    FavoriteEvent? after,
  ) async {
    final uid = _getCurrentUserId();
    if (uid == null) throw const SavedRowConflict();
    if (_confirmedEdits > 0 && uid != _confirmedEditUserId) {
      throw const SavedRowConflict();
    }
    Map<String, dynamic>? fields(FavoriteEvent? row) => row == null
        ? null
        : {
            'event_id': row.eventId,
            'event_name': row.eventName,
            'metadata': row.metadata,
          };
    for (final row in [before, after]) {
      if (row != null &&
          (row.userId != uid ||
              (row.metadata['type'] != 'smart_event' &&
                  !row.eventId.startsWith('smart_event:')))) {
        throw const SavedRowConflict();
      }
    }
    await writeConfirmedSavedRow(
      client: _supabase,
      userId: uid,
      table: 'user_favorite_events',
      keyColumns: const ['event_id'],
      before: fields(before),
      after: fields(after),
    );
    await readForSmartEventEdit();
    WatchCompanionService.instance.scheduleSync();
  }

  /// Add event to favorites (optimistic update).
  ///
  /// Stores a notification-matchable id whenever possible:
  /// - Current / For You Lichess cards already pass `group_broadcasts.id`
  /// - Calendar `cal_event_*` ids are remapped to a matching broadcast id
  ///   when one exists under the same name so round push dispatch can find
  ///   the star. The original synthetic id is kept in metadata for UI aliasing.
  Future<void> addFavorite({
    required String eventId,
    required String eventName,
    String? timeControl,
    int? maxAvgElo,
    String? dates,
    Map<String, dynamic>? extraMetadata,
  }) async {
    final userId = _getCurrentUserId();
    if (userId == null) {
      throw Exception('User must be logged in to favorite events');
    }

    final analyticsEpoch = AnalyticsService.instance.identityEpoch;
    final resolved = await _resolveCanonicalEventId(
      eventId: eventId,
      eventName: eventName,
    );
    final storeId = resolved.storeId;
    // A collection or a smart event is not a tournament: it carries no
    // calendar alias, so its star never stands in for a same-named event.
    final isEvent = !isNonEventFavoriteId(eventId);

    final metadata = <String, dynamic>{
      if (timeControl != null) 'timeControl': timeControl,
      if (maxAvgElo != null) 'maxAvgElo': maxAvgElo,
      if (dates != null) 'dates': dates,
      if (isEvent)
        'cal_event_alias': calendarEventFavoriteIdFromName(eventName),
      if (resolved.sourceEventId != null)
        'source_event_id': resolved.sourceEventId,
      ...?extraMetadata,
    };

    // Create optimistic event
    final optimisticEvent = FavoriteEvent(
      id: 'temp_${DateTime.now().millisecondsSinceEpoch}',
      userId: userId,
      eventId: storeId,
      eventName: eventName,
      metadata: metadata,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    // STEP 1: Optimistic update - update state immediately
    final currentEvents = state.valueOrNull ?? [];
    // Drop any alias rows for the same tournament so we don't keep both a
    // cal_event_* and a GBID star for one event.
    final withoutAliases = currentEvents
        .where((e) => !_matchesFavorite(e, eventId, eventName: eventName))
        .where((e) => !_matchesFavorite(e, storeId, eventName: eventName))
        .toList();
    final wasFollowed = state.asData == null
        ? null
        : withoutAliases.length != currentEvents.length;
    final updatedEvents = [...withoutAliases, optimisticEvent];
    _writes++;
    state = AsyncValue.data(updatedEvents);

    // Cache immediately
    await _cacheEvents(updatedEvents, userId);

    try {
      // Remove alias rows first (calendar id vs remapped GBID) so one star
      // remains, keyed by the dispatch-matchable id.
      final aliasIds = favoriteEventIdCandidates(eventId, eventName: eventName)
        ..add(storeId);
      for (final id in aliasIds) {
        if (id == storeId) continue;
        await _supabase
            .from('user_favorite_events')
            .delete()
            .eq('user_id', userId)
            .eq('event_id', id);
      }

      // STEP 2: Sync to Supabase (upsert prevents duplicates)
      await _supabase
          .from('user_favorite_events')
          .upsert(
            {
              'user_id': userId,
              'event_id': storeId,
              'event_name': eventName,
              'metadata': metadata,
            },
            onConflict: 'user_id,event_id',
            ignoreDuplicates: true,
          );

      debugPrint(
        '[FavoriteEvents] Added event $storeId to Supabase '
        '(requested=$eventId)',
      );

      _writes++;
      // STEP 3: Fetch fresh data from Supabase (without loading state)
      final freshEvents = await _loadFavorites();
      state = AsyncValue.data(freshEvents);
      WatchCompanionService.instance.scheduleSync();
      if (analyticsEpoch != AnalyticsService.instance.identityEpoch) return;
      _syncFavoriteCountAnalytics(freshEvents.length);
      recordTournamentFollow(
        requestedId: eventId,
        storedId: storeId,
        before: wasFollowed,
        after: freshEvents.any((event) => event.eventId == storeId),
        adding: true,
      );
    } catch (e, st) {
      debugPrint('[FavoriteEvents] Error adding event: $e');
      debugPrint('[FavoriteEvents] Stack: $st');

      // STEP 4: Take this star back on error, and only this one: others may
      // have been given or taken since.
      await _putBack(
        currentEvents.where((event) => !withoutAliases.contains(event)),
        instead: optimisticEvent,
        userId: userId,
      );
      rethrow;
    }
  }

  /// Remove event from favorites (optimistic update).
  ///
  /// Deletes every stored row that aliases to [eventId] (GBID, cal_event_*,
  /// or metadata bridges) so Calendar / For You / Current share one unstar.
  Future<void> removeFavorite(String eventId, {String? eventName}) async {
    final analyticsEpoch = AnalyticsService.instance.identityEpoch;
    final userId = _getCurrentUserId();
    if (userId == null) {
      throw Exception('User must be logged in to remove favorites');
    }

    // STEP 1: Optimistic update - update state immediately
    final currentEvents = state.valueOrNull ?? [];
    final removed = currentEvents
        .where((e) => _matchesFavorite(e, eventId, eventName: eventName))
        .toList();
    final wasFollowed = state.asData == null ? null : removed.isNotEmpty;
    final updatedEvents = currentEvents
        .where((e) => !_matchesFavorite(e, eventId, eventName: eventName))
        .toList();
    _writes++;
    state = AsyncValue.data(updatedEvents);

    // Cache immediately
    await _cacheEvents(updatedEvents, userId);

    try {
      // STEP 2: Sync to Supabase — delete all alias ids for this star
      final idsToDelete = <String>{
        eventId,
        for (final e in removed) e.eventId,
        // Older collection and smart-event rows carry a calendar alias they
        // were never an alias of; following it would unstar a real event.
        for (final e in removed)
          if (!isNonEventFavoriteId(e.eventId) &&
              e.metadata['cal_event_alias'] is String)
            e.metadata['cal_event_alias'] as String,
        for (final e in removed)
          if (!isNonEventFavoriteId(e.eventId) &&
              e.metadata['source_event_id'] is String)
            e.metadata['source_event_id'] as String,
        if (!isNonEventFavoriteId(eventId) &&
            eventName != null &&
            eventName.trim().isNotEmpty)
          calendarEventFavoriteIdFromName(eventName),
      };
      for (final id in idsToDelete) {
        await _supabase
            .from('user_favorite_events')
            .delete()
            .eq('user_id', userId)
            .eq('event_id', id);
      }

      debugPrint('[FavoriteEvents] Removed event $eventId from Supabase');
      WatchCompanionService.instance.scheduleSync();

      _writes++;
      // STEP 3: Fetch fresh data from Supabase (without loading state)
      final freshEvents = await _loadFavorites();
      state = AsyncValue.data(freshEvents);
      if (analyticsEpoch != AnalyticsService.instance.identityEpoch) return;
      _syncFavoriteCountAnalytics(freshEvents.length);
      recordTournamentFollow(
        requestedId: eventId,
        storedId: removed.firstOrNull?.eventId ?? eventId,
        before: wasFollowed,
        after: freshEvents.any((event) => idsToDelete.contains(event.eventId)),
        adding: false,
      );
    } catch (e, st) {
      debugPrint('[FavoriteEvents] Error removing event: $e');
      debugPrint('[FavoriteEvents] Stack: $st');

      // STEP 4: Give this star back on error
      await _putBack(removed, userId: userId);
      rethrow;
    }
  }

  /// Undoes one star that did not reach the server: [events] are back, but
  /// for those starred again meanwhile, and [instead] is gone.
  Future<void> _putBack(
    Iterable<FavoriteEvent> events, {
    FavoriteEvent? instead,
    required String userId,
  }) async {
    if (!_alive || _getCurrentUserId() != userId) return;
    final now = [
      for (final event in state.valueOrNull ?? const <FavoriteEvent>[])
        if (event.eventId != instead?.eventId) event,
    ];
    now.addAll([
      for (final event in events)
        if (!now.any((other) => other.eventId == event.eventId)) event,
    ]);
    _writes++;
    state = AsyncValue.data(now);
    await _cacheEvents(now, userId);
  }

  final _metadataWrites = FavoriteMetadataWrites();

  /// Merge [patch] into a saved favorite's `metadata` JSONB (optimistic local
  /// update + Supabase UPDATE). No-op if the event isn't currently saved.
  ///
  /// Used to persist per-smart-event configuration (e.g. hidden tournaments)
  /// on the owning favorite row, so it syncs across devices and is deleted with
  /// the event — no separate, content-keyed local store to drift or orphan.
  Future<void> updateMetadata(
    String eventId,
    Map<String, dynamic> patch,
  ) async {
    final userId = _getCurrentUserId();
    if (userId == null) return;
    final star = state.valueOrNull
        ?.where((e) => e.eventId == eventId)
        .firstOrNull;
    if (star == null) return; // not saved — nothing to update

    try {
      await _metadataWrites.write(
        eventId,
        current: star.metadata,
        patch: patch,
        show: (changes) {
          if (!_alive || _getCurrentUserId() != userId) return;
          final next = [
            for (final e in state.valueOrNull ?? const <FavoriteEvent>[])
              e.eventId == eventId
                  ? e.copyWith(
                      metadata: {...e.metadata, ...changes},
                      updatedAt: DateTime.now(),
                    )
                  : e,
          ];
          state = AsyncValue.data(next);
          unawaited(_cacheEvents(next, userId));
        },
        send: () => patchFavoriteMetadata(
          _supabase,
          table: 'user_favorite_events',
          userId: userId,
          column: 'event_id',
          value: eventId,
          patch: patch,
        ),
      );
      debugPrint('[FavoriteEvents] Updated metadata for $eventId');
      WatchCompanionService.instance.scheduleSync();
    } catch (e, st) {
      debugPrint('[FavoriteEvents] Error updating metadata: $e');
      debugPrint('[FavoriteEvents] Stack: $st');
      rethrow;
    }
  }

  /// Toggle event favorite status
  Future<bool> toggleFavorite({
    required String eventId,
    required String eventName,
    String? timeControl,
    int? maxAvgElo,
    String? dates,
    Map<String, dynamic>? extraMetadata,
  }) async {
    if (isFavorited(eventId, eventName: eventName)) {
      await removeFavorite(eventId, eventName: eventName);
      return false;
    } else {
      await addFavorite(
        eventId: eventId,
        eventName: eventName,
        timeControl: timeControl,
        maxAvgElo: maxAvgElo,
        dates: dates,
        extraMetadata: extraMetadata,
      );
      return true;
    }
  }

  /// Check if event is favorited (matches GBID, cal_event alias, metadata).
  bool isFavorited(String eventId, {String? eventName}) {
    final currentState = state.valueOrNull;
    if (currentState == null) return false;
    return currentState.any(
      (e) => _matchesFavorite(e, eventId, eventName: eventName),
    );
  }

  bool _matchesFavorite(
    FavoriteEvent favorite,
    String candidateId, {
    String? eventName,
  }) {
    if (favoriteEventMatchesId(
      storedEventId: favorite.eventId,
      candidateId: candidateId,
      eventName: favorite.eventName,
      metadata: favorite.metadata,
    )) {
      return true;
    }
    // Collections and smart events match by id alone (see
    // [isNonEventFavoriteId]); the name bridges below are for tournaments.
    if (isNonEventFavoriteId(favorite.eventId) ||
        isNonEventFavoriteId(candidateId)) {
      return false;
    }
    // Also match when the card is a cal_event_* alias of the stored name
    // or the stored row's cal_event_alias equals the candidate.
    if (eventName != null && eventName.trim().isNotEmpty) {
      if (favoriteEventMatchesId(
        storedEventId: favorite.eventId,
        candidateId: calendarEventFavoriteIdFromName(eventName),
        eventName: favorite.eventName,
        metadata: favorite.metadata,
      )) {
        return true;
      }
      // Stored cal_event / name vs card GBID: same display name.
      if (!isSyntheticFavoriteEventId(candidateId) &&
          favorite.eventName.trim().toLowerCase() ==
              eventName.trim().toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  /// When a calendar/community id is used, prefer a live `group_broadcasts.id`
  /// with the same name so round notifications can resolve the star.
  Future<({String storeId, String? sourceEventId})> _resolveCanonicalEventId({
    required String eventId,
    required String eventName,
  }) async {
    if (!isSyntheticFavoriteEventId(eventId)) {
      return (storeId: eventId, sourceEventId: null);
    }
    try {
      final response = await _supabase
          .from('group_broadcasts')
          .select('id')
          .ilike('name', eventName.trim())
          .limit(1)
          .maybeSingle();
      final gbid = response?['id'] as String?;
      if (gbid != null && gbid.isNotEmpty) {
        debugPrint(
          '[FavoriteEvents] Remapped $eventId → $gbid for notifications',
        );
        return (storeId: gbid, sourceEventId: eventId);
      }
    } catch (e) {
      debugPrint('[FavoriteEvents] Canonical id lookup failed: $e');
    }
    return (storeId: eventId, sourceEventId: null);
  }

  /// Refresh favorites from Supabase
  Future<void> refresh() async {
    state = const AsyncValue<List<FavoriteEvent>>.loading().copyWithPrevious(
      state,
    );
    state = await AsyncValue.guard(() => _loadFavorites());
  }

  /// Shows what another device changed. The list stays as it is until then,
  /// and when the account cannot be read.
  Future<void> fetchChanges() async {
    try {
      await future;
      final userId = _getCurrentUserId();
      if (userId == null) return;
      final untouched = _metadataWrites.untouched();
      final epoch = _confirmedEditEpoch;
      final writes = _writes;
      final rows = await _supabase
          .from('user_favorite_events')
          .select()
          .eq('user_id', userId)
          .order('created_at', ascending: false);
      if (!_alive || !untouched() || _getCurrentUserId() != userId) return;
      if (_confirmedEdits > 0 || epoch != _confirmedEditEpoch) return;
      if (writes != _writes) return;
      final events = [for (final row in rows) FavoriteEvent.fromSupabase(row)];
      String mark(FavoriteEvent event) => '${event.id} ${event.updatedAt}';
      if (listEquals(
        state.valueOrNull?.map(mark).toList(),
        events.map(mark).toList(),
      )) {
        return;
      }
      state = AsyncValue.data(events);
      unawaited(_cacheEvents(events, userId));
    } catch (e) {
      debugPrint('[FavoriteEvents] Not reloaded: $e');
    }
  }

  /// Sync favorites from Supabase to local cache
  Future<void> syncFromSupabase() async {
    debugPrint('[FavoriteEvents] Starting sync...');
    try {
      await refresh();
      debugPrint('[FavoriteEvents] Sync complete');
    } catch (e, st) {
      debugPrint('[FavoriteEvents] Error syncing: $e');
      debugPrint('[FavoriteEvents] Stack: $st');
    }
  }

  // Cache management
  Future<void> _cacheEvents(List<FavoriteEvent> events, String? userId) async {
    try {
      final db = AppDatabase.instance;
      final json = jsonEncode(events.map((e) => e.toSupabase()).toList());
      await db.setCache(key: _cacheKey, value: json, userId: userId);
      debugPrint('[FavoriteEvents] Cached ${events.length} events locally');
    } catch (e) {
      debugPrint('[FavoriteEvents] Error caching events: $e');
    }
  }

  Future<List<FavoriteEvent>> _getCachedEvents() async {
    try {
      final db = AppDatabase.instance;
      final userId = _getCurrentUserId();
      final entry = await db.getCache(key: _cacheKey, userId: userId);
      if (entry == null) return [];

      final list = jsonDecode(entry.value) as List;
      return list.map((json) => FavoriteEvent.fromSupabase(json)).toList();
    } catch (e) {
      debugPrint('[FavoriteEvents] Error getting cached events: $e');
      return [];
    }
  }

  /// Clears what the phone keeps for [userId], the account that is left: by
  /// now the session is already gone, or somebody else's.
  Future<void> clearCache(String? userId) async {
    try {
      final db = AppDatabase.instance;
      await db.removeCache(key: _cacheKey, userId: userId);
      debugPrint('[FavoriteEvents] Cleared cache');
    } catch (e) {
      debugPrint('[FavoriteEvents] Error clearing cache: $e');
    }
  }

  void _syncFavoriteCountAnalytics(int count) {
    unawaited(
      AnalyticsService.instance.setUserProperties({
        'favorite_event_count': count,
      }),
    );
  }
}

/// Provider to check if a specific event is favorited (alias-aware).
final isEventFavoritedProvider = Provider.family<bool, String>((ref, eventId) {
  final favorites = ref.watch(favoriteEventsProvider);
  return favorites.maybeWhen(
    data: (events) => events.any(
      (e) => favoriteEventMatchesId(
        storedEventId: e.eventId,
        candidateId: eventId,
        eventName: e.eventName,
        metadata: e.metadata,
      ),
    ),
    orElse: () => false,
  );
});
