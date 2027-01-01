import 'dart:async';
import 'dart:convert';
import '../services/watch_companion_service.dart';
import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/repository/favorites/favorite_metadata.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/screens/favorites/favorite_players_provider.dart';
import 'package:chessever2/screens/favorites/story/favorite_stories_provider.dart'
    show favoriteStoryCacheProvider;
import 'package:chessever2/screens/my_space/actions/space_player_actions.dart'
    show spaceForgetUnfollowedPlayer;
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/utils/favorite_constants.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Provider for managing player favorites
/// Business logic lives here, not in a separate repository
typedef PlayerStarFlow =
    Future<void> Function(
      Future<void> Function(bool notificationsEnabled) save,
    );

final favoritePlayersProviderNew =
    AsyncNotifierProvider<FavoritePlayersNotifierNew, List<FavoritePlayer>>(
      FavoritePlayersNotifierNew.new,
    );

/// [fideId] when it names a player. Rosters write "0" for a player without
/// one, so "0" and blanks are none: many players share them.
String? usableFideId(String? fideId) {
  final trimmed = fideId?.trim();
  final number = int.tryParse(trimmed ?? '');
  return number != null && number > 0 ? trimmed : null;
}

bool favoritePlayerMatchesIdentity(
  FavoritePlayer favorite, {
  String? fideId,
  required String playerName,
  String? memorialSourceIdentity,
}) {
  final requestedMemorialIdentity = memorialSourceIdentity?.trim();
  if (requestedMemorialIdentity != null &&
      requestedMemorialIdentity.isNotEmpty) {
    final storedMemorialIdentity = favorite.metadata['memorialSourceIdentity']
        ?.toString()
        .trim();
    if (storedMemorialIdentity != null && storedMemorialIdentity.isNotEmpty) {
      return storedMemorialIdentity.toLowerCase() ==
          requestedMemorialIdentity.toLowerCase();
    }
    final normalizedFideId = usableFideId(fideId);
    return normalizedFideId != null && favorite.fideId == normalizedFideId;
  }

  final normalizedFideId = usableFideId(fideId);
  if (normalizedFideId != null) {
    return favorite.fideId == normalizedFideId;
  }
  return favorite.playerName == playerName &&
      favorite.metadata['memorialSourceIdentity'] == null;
}

/// Every row to delete when this player is removed: the rows that match, and
/// the doubles older builds stored with the title in the name, which share
/// the FIDE ID of a matching row.
List<FavoritePlayer> favoriteRowsToRemove(
  List<FavoritePlayer> favorites, {
  String? fideId,
  required String playerName,
  String? memorialSourceIdentity,
}) {
  final matched = {
    for (final favorite in favorites)
      if (favoritePlayerMatchesIdentity(
        favorite,
        fideId: fideId,
        playerName: playerName,
        memorialSourceIdentity: memorialSourceIdentity,
      ))
        favorite.id,
  };
  final fideIds = {
    for (final favorite in favorites)
      if (matched.contains(favorite.id) &&
          usableFideId(favorite.fideId) != null)
        usableFideId(favorite.fideId),
  };
  return [
    for (final favorite in favorites)
      if (matched.contains(favorite.id) ||
          fideIds.contains(usableFideId(favorite.fideId)))
        favorite,
  ];
}

class FavoritePlayersNotifierNew extends AsyncNotifier<List<FavoritePlayer>> {
  static const String _cacheKeyPrefix = 'cached_favorite_players_';

  SupabaseClient get _supabase => Supabase.instance.client;

  /// Guards concurrent calls to _loadFavorites so only one Supabase
  /// request + cache write happens at a time.
  Completer<List<FavoritePlayer>>? _loadCompleter;
  String? _loadCompleterUserId;
  bool _backgroundRefreshRunning = false;

  /// How many times [refresh] ran. It follows every heart, so a read that
  /// began before the last one may miss a player and is not shown.
  int _refreshes = 0;

  /// The last heart on its way to the server; the next one waits for it.
  Future<void> _lastAdd = Future<void>.value();

  /// Get user-specific cache key to prevent cross-user cache pollution
  String get _cacheKey {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return '${_cacheKeyPrefix}anonymous';
    return '$_cacheKeyPrefix$userId';
  }

  /// False between an invalidation and the next build, when `state` is shut.
  bool _alive = true;

  @override
  Future<List<FavoritePlayer>> build() async {
    _alive = true;
    ref.onDispose(() => _alive = false);
    // Followed on another phone meanwhile: Home went on saying "Follow
    // players" until Favorites was opened or the app closed.
    ref.listen(appResumedSignalProvider, (_, _) => unawaited(fetchChanges()));
    return await _loadFavorites();
  }

  Future<List<FavoritePlayer>> _loadFavorites() async {
    final userId = _supabase.auth.currentUser?.id;
    // Deduplicate concurrent builds for the same signed-in user.
    final pending = _loadCompleter;
    if (pending != null && _loadCompleterUserId == userId) {
      return pending.future;
    }

    final completer = _loadCompleter = Completer<List<FavoritePlayer>>();
    _loadCompleterUserId = userId;
    try {
      if (userId == null) {
        debugPrint('[FavoritePlayers] No user logged in, returning empty list');
        if (ref.exists(favoriteStoryCacheProvider)) {
          ref.read(favoriteStoryCacheProvider).clear();
        }
        final result = <FavoritePlayer>[];
        completer.complete(result);
        return result;
      }

      final cached = await _getCachedPlayers();
      if (cached.isNotEmpty) {
        debugPrint(
          '[FavoritePlayers] Loaded ${cached.length} players from cache (cache-first)',
        );
        completer.complete(cached);
        unawaited(_refreshInBackground(userId, cached));
        return cached;
      }

      final players = await _fetchFromSupabase(userId);
      completer.complete(players);
      return players;
    } catch (e, st) {
      debugPrint('[FavoritePlayers] Error fetching from Supabase: $e');
      debugPrint('[FavoritePlayers] Stack: $st');

      // Fallback to local cache
      final cached = await _getCachedPlayers();
      completer.complete(cached);
      return cached;
    } finally {
      if (identical(_loadCompleter, completer)) {
        _loadCompleter = null;
        _loadCompleterUserId = null;
      }
    }
  }

  Future<List<FavoritePlayer>> _fetchFromSupabase(String userId) async {
    final players = await _readFromSupabase(userId);
    // Cache locally in background (Supabase stays primary path)
    if (_supabase.auth.currentUser?.id == userId) {
      unawaited(_cachePlayers(players));
    }
    return players;
  }

  Future<List<FavoritePlayer>> _readFromSupabase(String userId) async {
    final response = await _supabase
        .from('user_favorite_players')
        .select()
        .eq('user_id', userId)
        .order('created_at', ascending: false);

    final players = (response as List)
        .map((json) => FavoritePlayer.fromSupabase(json))
        .toList();
    debugPrint(
      '[FavoritePlayers] Fetched ${players.length} players from Supabase',
    );
    return players;
  }

  Future<void> _refreshInBackground(
    String userId,
    List<FavoritePlayer> currentPlayers,
  ) async {
    if (_backgroundRefreshRunning) return;
    _backgroundRefreshRunning = true;
    final refreshes = _refreshes;
    try {
      final fresh = await _readFromSupabase(userId);
      if (refreshes != _refreshes ||
          !_alive ||
          _supabase.auth.currentUser?.id != userId) {
        return;
      }
      unawaited(_cachePlayers(fresh));
      if (_hasDifferentPlayers(currentPlayers, fresh)) {
        state = AsyncValue.data(fresh);
      }
    } catch (_) {
      // Background refresh is best-effort; keep cached state.
    } finally {
      _backgroundRefreshRunning = false;
    }
  }

  bool _hasDifferentPlayers(
    List<FavoritePlayer> current,
    List<FavoritePlayer> next,
  ) {
    if (current.length != next.length) return true;
    for (var i = 0; i < current.length; i++) {
      final a = current[i];
      final b = next[i];
      if (a.id != b.id ||
          a.updatedAt != b.updatedAt ||
          a.playerName != b.playerName ||
          a.fideId != b.fideId) {
        return true;
      }
    }
    return false;
  }

  /// Add player to favorites
  Future<void> addFavorite({
    String? fideId,
    required String playerName,
    String? countryCode,
    int? rating,
    String? title,
    String? gamebasePlayerId,
    String? memorialSourceIdentity,
    String? memorialRouteId,
    PlayerStarFlow? starFlow,
    bool? notificationsEnabled,
  }) async {
    if (starFlow != null) {
      return starFlow(
        (enabled) => addFavorite(
          fideId: fideId,
          playerName: playerName,
          countryCode: countryCode,
          rating: rating,
          title: title,
          gamebasePlayerId: gamebasePlayerId,
          memorialSourceIdentity: memorialSourceIdentity,
          memorialRouteId: memorialRouteId,
          notificationsEnabled: enabled,
        ),
      );
    }
    // One at a time: the free limit is counted on the server, and two hearts
    // tapped together each counted without the other.
    final add = _lastAdd.then(
      (_) => _addFavorite(
        fideId: fideId,
        playerName: playerName,
        countryCode: countryCode,
        rating: rating,
        title: title,
        gamebasePlayerId: gamebasePlayerId,
        memorialSourceIdentity: memorialSourceIdentity,
        memorialRouteId: memorialRouteId,
        notificationsEnabled: notificationsEnabled,
      ),
    );
    // The next one waits for its answer, but not for ever.
    _lastAdd = add
        .timeout(const Duration(seconds: 15))
        .catchError((Object _) {});
    return add;
  }

  Future<void> _addFavorite({
    required String? fideId,
    required String playerName,
    required String? countryCode,
    required int? rating,
    required String? title,
    required String? gamebasePlayerId,
    required String? memorialSourceIdentity,
    required String? memorialRouteId,
    required bool? notificationsEnabled,
  }) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        throw Exception('User must be logged in to favorite players');
      }
      final analyticsEpoch = AnalyticsService.instance.identityEpoch;

      // Enforce free-tier favorite cap. The count comes from a fresh
      // server-side COUNT, NOT from `state.valueOrNull?.length`, because
      // the AsyncNotifier reflects the cached Supabase realtime stream
      // which lags behind the latest INSERT by the round-trip time. The
      // same race let users slip past the saved-games cap before — same
      // pattern, same fix.
      final isSubscribed = await RevenueCatService().isSubscribed();
      if (!isSubscribed) {
        final currentCount = await _supabase
            .from('user_favorite_players')
            .count(CountOption.exact)
            .eq('user_id', userId);
        if (currentCount >= kFreeFavoriteLimit) {
          debugPrint(
            '[FavoritePlayers] Free user at limit ($kFreeFavoriteLimit), blocking add',
          );
          throw FavoriteLimitExceededException(kFreeFavoriteLimit);
        }
      }

      // Check if already exists by fide_id to prevent duplicates
      final knownFideId = usableFideId(fideId);
      if (knownFideId != null) {
        final existing = await _supabase
            .from('user_favorite_players')
            .select('id')
            .eq('user_id', userId)
            .eq('fide_id', knownFideId)
            .limit(1)
            .maybeSingle();

        if (existing != null) {
          debugPrint(
            '[FavoritePlayers] Player $playerName already favorited (fide_id: $fideId)',
          );
          return;
        }
      }

      final metadata = <String, dynamic>{
        if (notificationsEnabled != null)
          'starAlertsOptIn': notificationsEnabled,
        if (countryCode != null) 'countryCode': countryCode,
        if (rating != null) 'rating': rating,
        if (title != null) 'title': title,
        if (gamebasePlayerId != null) 'gamebasePlayerId': gamebasePlayerId,
        if (memorialSourceIdentity != null)
          'memorialSourceIdentity': memorialSourceIdentity,
        if (memorialRouteId != null) 'memorialRouteId': memorialRouteId,
      };

      // Insert to Supabase (upsert prevents duplicates by player_name as fallback)
      await _supabase
          .from('user_favorite_players')
          .upsert(
            {
              'user_id': userId,
              'fide_id': knownFideId,
              'player_name': playerName,
              'metadata': metadata,
            },
            onConflict: 'user_id,player_name',
            ignoreDuplicates: true,
          );

      debugPrint('[FavoritePlayers] Added player $playerName to Supabase');
      WatchCompanionService.instance.scheduleSync();

      // Refresh state
      await refresh();
      // Keep legacy provider in sync for remaining consumers
      ref.invalidate(favoritePlayersNotifierProvider);
      _syncFavoritePlayerCountAnalytics(analyticsEpoch);
    } catch (e, st) {
      debugPrint('[FavoritePlayers] Error adding player: $e');
      debugPrint('[FavoritePlayers] Stack: $st');
      rethrow;
    }
  }

  /// Remove player from favorites
  Future<void> removeFavorite(
    String playerName, {
    String? fideId,
    String? memorialSourceIdentity,
  }) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        throw Exception('User must be logged in to remove favorites');
      }
      final analyticsEpoch = AnalyticsService.instance.identityEpoch;

      final currentPlayers = state.valueOrNull ?? const <FavoritePlayer>[];
      final matches = favoriteRowsToRemove(
        currentPlayers,
        fideId: fideId,
        playerName: playerName,
        memorialSourceIdentity: memorialSourceIdentity,
      );

      if (matches.isNotEmpty) {
        await _supabase
            .from('user_favorite_players')
            .delete()
            .eq('user_id', userId)
            .inFilter('id', [for (final match in matches) match.id]);
      } else if (usableFideId(fideId) != null ||
          (memorialSourceIdentity?.trim().isNotEmpty ?? false)) {
        // An identity-scoped removal must never degrade to deleting every row
        // with the same display name.
        return;
      } else {
        await _supabase
            .from('user_favorite_players')
            .delete()
            .eq('user_id', userId)
            .eq('player_name', playerName);
      }

      debugPrint('[FavoritePlayers] Removed player $playerName from Supabase');
      WatchCompanionService.instance.scheduleSync();
      // Unfollowed means gone from My Space's faces too, even where the
      // player's Prep profile drew the face.
      unawaited(
        spaceForgetUnfollowedPlayer(ref, matches.firstOrNull?.fideId ?? fideId),
      );

      // Refresh state
      await refresh();
      // Keep legacy provider in sync for remaining consumers
      ref.invalidate(favoritePlayersNotifierProvider);
      _syncFavoritePlayerCountAnalytics(analyticsEpoch);
    } catch (e, st) {
      debugPrint('[FavoritePlayers] Error removing player: $e');
      debugPrint('[FavoritePlayers] Stack: $st');
      rethrow;
    }
  }

  final _metadataWrites = FavoriteMetadataWrites();

  /// Merges [patch] into a favorite's `metadata`, as
  /// `FavoriteEventsNotifier.updateMetadata` does for a starred event.
  Future<void> updateMetadata(String id, Map<String, dynamic> patch) async {
    final userId = _supabase.auth.currentUser?.id;
    final player = state.valueOrNull?.where((p) => p.id == id).firstOrNull;
    if (userId == null || player == null) return;
    await _metadataWrites.write(
      id,
      current: player.metadata,
      patch: patch,
      show: (changes) {
        if (!_alive || _supabase.auth.currentUser?.id != userId) return;
        final next = [
          for (final p in state.valueOrNull ?? const <FavoritePlayer>[])
            p.id == id
                ? p.copyWith(
                    metadata: {...p.metadata, ...changes},
                    updatedAt: DateTime.now(),
                  )
                : p,
        ];
        state = AsyncValue.data(next);
        unawaited(_cachePlayers(next));
      },
      send: () => patchFavoriteMetadata(
        _supabase,
        table: 'user_favorite_players',
        userId: userId,
        column: 'id',
        value: id,
        patch: patch,
      ),
    );
  }

  /// Toggle player favorite status
  Future<bool> toggleFavorite({
    String? fideId,
    required String playerName,
    String? countryCode,
    int? rating,
    String? title,
    String? gamebasePlayerId,
    String? memorialSourceIdentity,
    String? memorialRouteId,
    PlayerStarFlow? starFlow,
    String analyticsSource = 'player_favorites',
  }) async {
    final currentState = state.valueOrNull ?? [];
    FavoritePlayer? favorite;
    for (final candidate in currentState) {
      if (favoritePlayerMatchesIdentity(
        candidate,
        fideId: fideId,
        playerName: playerName,
        memorialSourceIdentity: memorialSourceIdentity,
      )) {
        favorite = candidate;
        break;
      }
    }

    final isFavorited = favorite == null;
    await setFavorite(
      isFavorited: isFavorited,
      fideId: fideId,
      playerName: playerName,
      countryCode: countryCode,
      rating: rating,
      title: title,
      gamebasePlayerId: gamebasePlayerId,
      memorialSourceIdentity: memorialSourceIdentity,
      memorialRouteId: memorialRouteId,
      starFlow: starFlow,
      analyticsSource: analyticsSource,
    );
    return isFavorited;
  }

  /// Applies the user's explicit choice and reports it after the save and
  /// optional notification flow complete.
  Future<void> setFavorite({
    required bool isFavorited,
    String? fideId,
    required String playerName,
    String? countryCode,
    int? rating,
    String? title,
    String? gamebasePlayerId,
    String? memorialSourceIdentity,
    String? memorialRouteId,
    PlayerStarFlow? starFlow,
    String analyticsSource = 'player_favorites',
  }) async {
    final id =
        fideId ??
        (isFavorited
            ? null
            : state.valueOrNull
                  ?.where(
                    (favorite) => favoritePlayerMatchesIdentity(
                      favorite,
                      playerName: playerName,
                      memorialSourceIdentity: memorialSourceIdentity,
                    ),
                  )
                  .firstOrNull
                  ?.fideId);
    bool? membership() => state.asData?.value.any(
      (favorite) => favoritePlayerMatchesIdentity(
        favorite,
        fideId: id,
        playerName: playerName,
        memorialSourceIdentity: memorialSourceIdentity,
      ),
    );
    final before = membership();
    final epoch = AnalyticsService.instance.identityEpoch;
    if (isFavorited) {
      await addFavorite(
        fideId: fideId,
        playerName: playerName,
        countryCode: countryCode,
        rating: rating,
        title: title,
        gamebasePlayerId: gamebasePlayerId,
        memorialSourceIdentity: memorialSourceIdentity,
        memorialRouteId: memorialRouteId,
        starFlow: starFlow,
      );
    } else {
      await removeFavorite(
        playerName,
        fideId: fideId,
        memorialSourceIdentity: memorialSourceIdentity,
      );
    }
    // A duplicate add, missing removal or dismissed save can return normally.
    // Only report a toggle when the observed state supports the action.
    if (epoch != AnalyticsService.instance.identityEpoch) return;
    final after = membership();
    if (before == isFavorited || after != isFavorited) return;
    AnalyticsService.instance.trackEventDetached(
      'Player Favorite Toggled',
      properties: {
        'player_id': id,
        'fide_id': id,
        'player_name': playerName,
        'country_code': countryCode,
        'rating': rating,
        'title': title,
        'is_favorited': isFavorited,
        'state_change_observed': before != null,
        'favorite_player_count': state.asData?.value.length,
        'source': analyticsSource,
      },
    );
  }

  /// Check if player is favorited
  bool isFavorited(String playerName) {
    final currentState = state.valueOrNull;
    if (currentState == null) return false;
    return currentState.any((p) => p.playerName == playerName);
  }

  /// Refresh favorites from Supabase
  Future<void> refresh() async {
    // Keep the current list attached to the loading state. A bare
    // `AsyncValue.loading()` drops the data, and every heart in the app then
    // paints "not followed" for the length of the round trip — the
    // `skipLoadingOnRefresh` flags consumers pass only spare them when the
    // loading state still carries the previous value.
    state = const AsyncValue<List<FavoritePlayer>>.loading().copyWithPrevious(
      state,
    );
    final read = ++_refreshes;
    final userId = _supabase.auth.currentUser?.id;
    List<FavoritePlayer> players;
    try {
      players = userId == null ? const [] : await _readFromSupabase(userId);
      // Another account signed in meanwhile: its own list is on the way.
      if (read != _refreshes ||
          !_alive ||
          _supabase.auth.currentUser?.id != userId) {
        return;
      }
      if (userId != null) unawaited(_cachePlayers(players));
    } catch (e) {
      debugPrint('[FavoritePlayers] Not refreshed: $e');
      players = await _getCachedPlayers();
      if (read != _refreshes || !_alive) return;
    }
    state = AsyncValue.data(players);
  }

  /// Shows what another device changed. The list stays as it is until then,
  /// and when the account cannot be read.
  Future<void> fetchChanges() async {
    try {
      await future;
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) return;
      final untouched = _metadataWrites.untouched();
      final refreshes = _refreshes;
      final fresh = await _readFromSupabase(userId);
      if (!_alive || !untouched() || refreshes != _refreshes) return;
      if (_supabase.auth.currentUser?.id != userId) return;
      unawaited(_cachePlayers(fresh));
      if (_hasDifferentPlayers(state.valueOrNull ?? const [], fresh)) {
        state = AsyncValue.data(fresh);
      }
    } catch (e) {
      debugPrint('[FavoritePlayers] Not reloaded: $e');
    }
  }

  /// Sync favorites from Supabase to local cache
  Future<void> syncFromSupabase() async {
    debugPrint('[FavoritePlayers] Starting sync...');
    try {
      await refresh();
      debugPrint('[FavoritePlayers] Sync complete');
    } catch (e, st) {
      debugPrint('[FavoritePlayers] Error syncing: $e');
      debugPrint('[FavoritePlayers] Stack: $st');
    }
  }

  // Cache management
  Future<void> _cachePlayers(List<FavoritePlayer> players) async {
    try {
      final db = AppDatabase.instance;
      final userId = _supabase.auth.currentUser?.id;
      final json = jsonEncode(players.map((p) => p.toSupabase()).toList());
      await db.setCache(key: _cacheKey, value: json, userId: userId);
      debugPrint('[FavoritePlayers] Cached ${players.length} players locally');
    } catch (e) {
      debugPrint('[FavoritePlayers] Error caching players: $e');
    }
  }

  Future<List<FavoritePlayer>> _getCachedPlayers() async {
    try {
      final db = AppDatabase.instance;
      final userId = _supabase.auth.currentUser?.id;
      final entry = await db.getCache(key: _cacheKey, userId: userId);
      if (entry == null) return [];

      final list = jsonDecode(entry.value) as List;
      return list.map((json) => FavoritePlayer.fromSupabase(json)).toList();
    } catch (e) {
      debugPrint('[FavoritePlayers] Error getting cached players: $e');
      return [];
    }
  }

  /// Clears what the phone keeps for [userId], the account that is left: by
  /// now the session is already gone, or somebody else's.
  Future<void> clearCache(String? userId) async {
    if (ref.exists(favoriteStoryCacheProvider)) {
      ref.read(favoriteStoryCacheProvider).clear();
    }
    try {
      final db = AppDatabase.instance;
      await db.removeCache(key: _cacheKey, userId: userId);
      debugPrint('[FavoritePlayers] Cleared cache');
    } catch (e) {
      debugPrint('[FavoritePlayers] Error clearing cache: $e');
    }
  }

  void _syncFavoritePlayerCountAnalytics(int epoch) {
    if (epoch != AnalyticsService.instance.identityEpoch) return;
    final count = state.asData?.value.length;
    if (count == null) return;
    unawaited(
      AnalyticsService.instance.setUserProperties({
        'favorite_player_count': count,
      }),
    );
  }
}

/// Provider to check if a specific player is favorited
final isPlayerFavoritedProvider = Provider.family<bool, String>((
  ref,
  playerName,
) {
  final favorites = ref.watch(favoritePlayersProviderNew);
  return favorites.maybeWhen(
    data: (players) => players.any((p) => p.playerName == playerName),
    orElse: () => false,
  );
});
