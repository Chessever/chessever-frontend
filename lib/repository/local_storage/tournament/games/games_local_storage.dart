import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final gamesLocalStorage = AutoDisposeProvider<GamesLocalStorage>((ref) {
  return GamesLocalStorage(ref);
});

// ============================================================================
// ISOLATE WORKERS — all heavy JSON/gzip work runs off the main thread
// ============================================================================

/// Marker prefix for gzip-compressed cache entries.
const _gzipPrefix = 'gz:';

/// Isolate worker: `List<Games>` -> compressed string ready for SQLite storage.
/// Gzip + base64 keeps the row well under Android's 2 MB CursorWindow limit.
String _encodeAndCompress(List<Games> games) {
  final jsonStrings = games.map((g) => json.encode(g.toJson())).toList();
  final fullJson = json.encode(jsonStrings);
  final compressed = gzip.encode(utf8.encode(fullJson));
  return '$_gzipPrefix${base64.encode(compressed)}';
}

/// Isolate worker: compressed (or legacy raw) cache string -> `List<Games>`.
/// Skips individual corrupted entries instead of throwing away the whole cache.
List<Games> _decompressAndDecode(String cached) {
  String jsonString;
  if (cached.startsWith(_gzipPrefix)) {
    final b64 = cached.substring(_gzipPrefix.length);
    jsonString = utf8.decode(gzip.decode(base64.decode(b64)));
  } else {
    // Legacy uncompressed entry — backwards compatible
    jsonString = cached;
  }

  final jsonList = json.decode(jsonString) as List;
  final games = <Games>[];
  for (final item in jsonList) {
    try {
      games.add(Games.fromJson(json.decode(item as String)));
    } catch (_) {
      // Skip individual corrupted game entries rather than losing all
    }
  }
  return games;
}

class _SearchArguments {
  final List<Games> games;
  final String query;
  _SearchArguments(this.games, this.query);
}

class _RecentTourFetch {
  const _RecentTourFetch({required this.games, required this.fetchedAt});

  final List<Games> games;
  final DateTime fetchedAt;
}

List<Games> _searchGamesWorker(_SearchArguments args) {
  final queryLower = args.query.toLowerCase().trim();
  final List<MapEntry<Games, double>> gameScores = [];

  for (final game in args.games) {
    double score = 0.0;
    final searchTerms = game.search ?? [];

    for (final term in searchTerms) {
      final termLower = term.toLowerCase();
      if (termLower == queryLower) {
        score += 120.0;
        break;
      } else if (termLower.startsWith(queryLower)) {
        score += 100.0;
      } else if (termLower.contains(queryLower)) {
        score += 80.0;
      }
    }

    if (score > 0) {
      gameScores.add(MapEntry(game, score));
    }
  }

  gameScores.sort((a, b) => b.value.compareTo(a.value));
  const maxResults = 20;
  return gameScores.take(maxResults).map((e) => e.key).toList();
}

// ============================================================================
// GAMES LOCAL STORAGE
// ============================================================================

class GamesLocalStorage {
  GamesLocalStorage(this.ref);

  final Ref ref;
  static const Duration _recentTourFetchReuseWindow = Duration(seconds: 2);
  static const int _maxRecentTourFetches = 80;
  static final Map<String, Future<List<Games>>> _inFlightTourFetches =
      <String, Future<List<Games>>>{};
  static final Map<String, _RecentTourFetch> _recentTourFetches =
      <String, _RecentTourFetch>{};

  String _getCacheKey(String tourId) => 'games_$tourId';

  List<Games>? _getReusableRecentFetch(String tourId) {
    final recent = _recentTourFetches[tourId];
    if (recent == null) return null;

    if (DateTime.now().difference(recent.fetchedAt) <=
        _recentTourFetchReuseWindow) {
      return recent.games;
    }

    _recentTourFetches.remove(tourId);
    return null;
  }

  void _rememberRecentTourFetch(String tourId, List<Games> games) {
    final recent = _RecentTourFetch(games: games, fetchedAt: DateTime.now());
    _recentTourFetches[tourId] = recent;
    Timer(_recentTourFetchReuseWindow, () {
      if (identical(_recentTourFetches[tourId], recent)) {
        _recentTourFetches.remove(tourId);
      }
    });

    while (_recentTourFetches.length > _maxRecentTourFetches) {
      _recentTourFetches.remove(_recentTourFetches.keys.first);
    }
  }

  Future<({bool found, List<Games> games})> _readCachedGames(
    String tourId,
  ) async {
    final db = ref.read(appDatabaseProvider);
    final entry = await db.getCache(key: _getCacheKey(tourId));
    if (entry == null) {
      return (found: false, games: <Games>[]);
    }

    final games = await compute(_decompressAndDecode, entry.value);
    return (found: true, games: games);
  }

  /// Fetch games from Supabase, return immediately, compress+cache in background.
  Future<List<Games>> fetchAndSaveGames(
    String tourId, {
    bool forceRefresh = false,
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
    bool rethrowErrors = false,
  }) async {
    final existingFetch = _inFlightTourFetches[tourId];
    if (existingFetch != null) {
      return existingFetch;
    }

    if (!forceRefresh) {
      final recentGames = _getReusableRecentFetch(tourId);
      if (recentGames != null) {
        return recentGames;
      }
    }

    final fetch = _fetchAndSaveGames(
      tourId,
      priorityRoundId: priorityRoundId,
      onPriorityRound: onPriorityRound,
      afterPriorityRound: afterPriorityRound,
      rethrowErrors: rethrowErrors,
    );
    _inFlightTourFetches[tourId] = fetch;
    try {
      return await fetch;
    } finally {
      if (identical(_inFlightTourFetches[tourId], fetch)) {
        _inFlightTourFetches.remove(tourId);
      }
    }
  }

  Future<List<Games>> _fetchAndSaveGames(
    String tourId, {
    String? priorityRoundId,
    void Function(List<Games>)? onPriorityRound,
    Future<void> Function()? afterPriorityRound,
    bool rethrowErrors = false,
  }) async {
    // The board can close during the network read or the cache write.
    final cacheLifetime = ref.keepAlive();
    try {
      ref.read(loggerProvider).logInfo('Fetching games for tourId: $tourId');

      final games = await ref
          .read(gameRepositoryProvider)
          .getTourGamePreviews(
            tourId,
            priorityRoundId: priorityRoundId,
            onPriorityRound: onPriorityRound,
            afterPriorityRound: afterPriorityRound,
          );

      _rememberRecentTourFetch(tourId, games);

      // Return the games now and release storage after compression and SQLite.
      unawaited(
        compute(_encodeAndCompress, games)
            .then(
              (compressed) => ref
                  .read(appDatabaseProvider)
                  .setCache(key: _getCacheKey(tourId), value: compressed),
            )
            .catchError((Object error, StackTrace stack) {
              ref
                  .read(loggerProvider)
                  .logError('Failed to cache games: $error', stack);
            })
            .whenComplete(cacheLifetime.close),
      );

      return games;
    } catch (error, st) {
      cacheLifetime.close();
      ref.read(loggerProvider).logError(error, st);
      if (rethrowErrors) rethrow;
      return <Games>[];
    }
  }

  /// Read games from cache. Falls through to network fetch on any failure.
  Future<List<Games>> getGames(String tourId) async {
    try {
      final cachedGames = await _readCachedGames(tourId);
      if (cachedGames.found) {
        return cachedGames.games;
      }
      return await fetchAndSaveGames(tourId);
    } catch (error) {
      // Cache corrupt / CursorWindow overflow / decode failure —
      // fall through to fresh network fetch. The next save will write
      // a proper compressed entry, self-healing the cache.
      try {
        return await fetchAndSaveGames(tourId);
      } catch (_) {
        return <Games>[];
      }
    }
  }

  /// Read only cached games. Never falls through to the network.
  Future<List<Games>> getCachedGames(String tourId) async {
    try {
      return (await _readCachedGames(tourId)).games;
    } catch (error) {
      return <Games>[];
    }
  }

  String _roundStartsKey(String tourId) => 'round_starts_$tourId';

  /// Keeps when the rounds of [tourId] start, by round id, beside its games.
  Future<void> saveRoundStarts(
    String tourId,
    Map<String, DateTime?> starts,
  ) async {
    try {
      await ref
          .read(appDatabaseProvider)
          .setCache(
            key: _roundStartsKey(tourId),
            value: json.encode({
              for (final MapEntry(key: id, value: start) in starts.entries)
                id: start?.toUtc().toIso8601String(),
            }),
          );
    } catch (error) {
      debugPrint('Round starts not saved: $error');
    }
  }

  /// The round starts of the last visit; empty when there was none.
  Future<Map<String, DateTime?>> getRoundStarts(String tourId) async {
    try {
      final entry = await ref
          .read(appDatabaseProvider)
          .getCache(key: _roundStartsKey(tourId));
      if (entry == null) return const {};
      return {
        for (final MapEntry(key: id, value: start)
            in (json.decode(entry.value) as Map<String, dynamic>).entries)
          id: start is String ? DateTime.parse(start) : null,
      };
    } catch (_) {
      return const {};
    }
  }

  Future<List<Games>> fetchAndSaveCountrymanGames(String countryCode) async {
    try {
      final games = await ref
          .read(gameRepositoryProvider)
          .getGamesByCountryCode(countryCode);
      return games;
    } catch (error) {
      return <Games>[];
    }
  }

  Future<List<Games>> getCountrymanGames(String countryCode) async {
    try {
      final loadNow = 25;

      final gameJsonList = await ref
          .read(gameRepositoryProvider)
          .getGamesByCountryCode(countryCode)
          .then((games) => games.map((g) => json.encode(g.toJson())).toList());

      if (gameJsonList.length <= loadNow) {
        return gameJsonList.map((e) => Games.fromJson(json.decode(e))).toList();
      }

      final initial = gameJsonList.take(loadNow).toList();
      final remaining = gameJsonList.skip(loadNow).toList();

      final initialParsed =
          initial.map((e) => Games.fromJson(json.decode(e))).toList();

      compute(_decodeGamesInIsolate, remaining).then((parsedRemaining) {
        final all = [...initialParsed, ...parsedRemaining];
        ref.read(fullGamesProvider.notifier).state = all;
      });

      return initialParsed;
    } catch (error) {
      return <Games>[];
    }
  }

  Future<List<Games>> refresh(String tourId) async {
    try {
      return await fetchAndSaveGames(tourId, forceRefresh: true);
    } catch (error) {
      return <Games>[];
    }
  }

  Future<List<Games>> searchGamesByName({
    required String tourId,
    required String query,
  }) async {
    try {
      final games = await getGames(tourId);

      if (query.isEmpty) {
        return games;
      }

      return await compute(_searchGamesWorker, _SearchArguments(games, query));
    } catch (e) {
      return <Games>[];
    }
  }
}

final fullGamesProvider = StateProvider<List<Games>>((ref) => []);

List<Games> _decodeGamesInIsolate(List<String> gameJsonList) {
  return gameJsonList.map((e) {
    final decoded = json.decode(e) as Map<String, dynamic>;
    return Games.fromJson(decoded);
  }).toList();
}
