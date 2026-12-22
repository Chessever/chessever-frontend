import 'dart:convert';
import 'dart:isolate';

import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const kForYouFeedCacheMaxAge = Duration(minutes: 5);

/// How old a saved feed may be when the server could not be reached. An older
/// page beats the error screen; the next refresh replaces it.
const kForYouFeedFallbackCacheMaxAge = Duration(hours: 12);

String forYouFeedCacheFilterKey(FilterPopupState filters) {
  final formatsAndStates =
      filters.formatsAndStates
          .map((value) => value.toLowerCase())
          .toSet()
          .toList()
        ..sort();
  return jsonEncode({
    'formatsAndStates': formatsAndStates,
    'minElo': filters.hasEloFilter ? filters.minElo : null,
    'maxElo': filters.hasEloFilter ? filters.maxElo : null,
  });
}

class ForYouFeedCacheEntry {
  const ForYouFeedCacheEntry({
    required this.filterKey,
    required this.cachedAt,
    required this.broadcasts,
    required this.gamesByEventId,
    required this.hasMore,
  });

  final String filterKey;
  final DateTime cachedAt;
  final List<GroupBroadcast> broadcasts;
  final Map<String, List<Games>> gamesByEventId;
  final bool hasMore;

  bool isFreshFor(String requestedFilterKey, DateTime now) {
    final age = now.difference(cachedAt);
    return isFallbackFor(requestedFilterKey, now) &&
        age <= kForYouFeedCacheMaxAge &&
        cachedAt.toLocal().year == now.toLocal().year &&
        cachedAt.toLocal().month == now.toLocal().month &&
        cachedAt.toLocal().day == now.toLocal().day;
  }

  /// Whether this page may stand in for a feed request that failed.
  bool isFallbackFor(String requestedFilterKey, DateTime now) {
    final age = now.difference(cachedAt);
    return filterKey == requestedFilterKey &&
        age >= Duration.zero &&
        age <= kForYouFeedFallbackCacheMaxAge;
  }

  Map<String, dynamic> toJson() => {
    'filterKey': filterKey,
    'cachedAt': cachedAt.toIso8601String(),
    'hasMore': hasMore,
    'broadcasts': broadcasts.map((broadcast) => broadcast.toJson()).toList(),
    'gamesByEventId': {
      for (final entry in gamesByEventId.entries)
        entry.key: entry.value.map((game) => game.toJson()).toList(),
    },
  };

  factory ForYouFeedCacheEntry.fromJson(Map<String, dynamic> json) {
    return ForYouFeedCacheEntry(
      filterKey: json['filterKey'] as String,
      cachedAt: DateTime.parse(json['cachedAt'] as String),
      hasMore: json['hasMore'] as bool,
      broadcasts: [
        for (final row in json['broadcasts'] as List)
          GroupBroadcast.fromJson(Map<String, dynamic>.from(row as Map)),
      ],
      gamesByEventId: {
        for (final entry in (json['gamesByEventId'] as Map).entries)
          entry.key as String: [
            for (final row in entry.value as List)
              Games.fromJson(Map<String, dynamic>.from(row as Map)),
          ],
      },
    );
  }
}

final forYouFeedLocalStorageProvider = Provider<ForYouFeedLocalStorage>(
  (ref) => ForYouFeedLocalStorage(ref.read(appDatabaseProvider)),
);

/// One bounded first page of public broadcast data. Favorites, pins and live
/// indicators are resolved for the current session, never restored from disk.
///
/// The page is stored under [_pageKey] and its filter and time under a small
/// key of their own ([_metaKey]), read first: a page too old or for other
/// filters (most cold starts) is never read or decoded (M7a). A large page is
/// decoded and encoded on a background isolate, off the frames Home draws.
class ForYouFeedLocalStorage {
  ForYouFeedLocalStorage(this.database, {this.decode = decodeForYouFeedCache});

  final AppDatabase database;
  final Future<ForYouFeedCacheEntry> Function(String value) decode;
  static const _pageKey = 'for_you_first_page_v2';
  static const _metaKey = 'for_you_first_page_meta_v2';

  /// Where builds before 40.8.14 kept the page, filter and time in one blob.
  static const _legacyKey = 'for_you_first_page_v1';
  static bool _legacyRemoved = false;

  /// Pages longer than this (in characters) are decoded and encoded on a
  /// background isolate. A real first page is hundreds of KB; spawning an
  /// isolate costs more than a small one takes inline.
  static const int isolateThreshold = 48 * 1024;

  /// The saved first page for [filterKey]. With [fallback], an older page is
  /// accepted too (see [ForYouFeedCacheEntry.isFallbackFor]).
  ///
  /// [budget] bounds the disk reads only. A page that came off the disk in
  /// time is always decoded and returned: the decode runs on an isolate, and
  /// a slow phone would otherwise lose the page it already has.
  Future<ForYouFeedCacheEntry?> read({
    required String filterKey,
    bool fallback = false,
    Duration? budget,
  }) async {
    try {
      bool usable(String storedFilterKey, DateTime cachedAt) {
        final probe = ForYouFeedCacheEntry(
          filterKey: storedFilterKey,
          cachedAt: cachedAt,
          broadcasts: const [],
          gamesByEventId: const {},
          hasMore: false,
        );
        final now = DateTime.now();
        return fallback
            ? probe.isFallbackFor(filterKey, now)
            : probe.isFreshFor(filterKey, now);
      }

      Future<String?> readPage() async {
        final meta = await database.getCache(key: _metaKey);
        if (meta == null) {
          // The first launch after an update from before 40.8.14: until a
          // feed is saved, the old build's page is the only one there is.
          if (!fallback) return null;
          return (await database.getCache(key: _legacyKey))?.value;
        }
        final metaJson = jsonDecode(meta.value) as Map<String, dynamic>;
        if (!usable(
          metaJson['filterKey'] as String,
          DateTime.parse(metaJson['cachedAt'] as String),
        )) {
          return null;
        }
        return (await database.getCache(key: _pageKey))?.value;
      }

      final page = budget == null
          ? await readPage()
          : await readPage().timeout(budget);
      if (page == null) return null;
      final entry = await decode(page);
      return usable(entry.filterKey, entry.cachedAt) ? entry : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> write(ForYouFeedCacheEntry entry) async {
    try {
      // The page first: a meta row never names a page not written yet.
      await database.setCache(
        key: _pageKey,
        value: await encodeForYouFeedCache(entry),
      );
      await database.setCache(
        key: _metaKey,
        value: jsonEncode({
          'filterKey': entry.filterKey,
          'cachedAt': entry.cachedAt.toIso8601String(),
        }),
      );
    } catch (_) {
      // Local storage must never turn a successful feed request into an error.
      return;
    }
    if (!_legacyRemoved) {
      _legacyRemoved = true;
      try {
        await database.removeCache(key: _legacyKey);
      } catch (_) {}
    }
  }
}

ForYouFeedCacheEntry _decodeForYouFeedCache(String value) =>
    ForYouFeedCacheEntry.fromJson(jsonDecode(value) as Map<String, dynamic>);

String _encodeForYouFeedCache(ForYouFeedCacheEntry entry) =>
    jsonEncode(entry.toJson());

/// Decodes a saved page, on a background isolate when it is large. Should
/// the isolate fail, it decodes inline rather than lose the page.
Future<ForYouFeedCacheEntry> decodeForYouFeedCache(String value) async {
  if (value.length > ForYouFeedLocalStorage.isolateThreshold) {
    try {
      return await Isolate.run(() => _decodeForYouFeedCache(value));
    } on FormatException {
      rethrow;
    } catch (_) {}
  }
  return _decodeForYouFeedCache(value);
}

/// Encodes a page, on a background isolate when it holds many events.
Future<String> encodeForYouFeedCache(ForYouFeedCacheEntry entry) async {
  final games = entry.gamesByEventId.values.fold<int>(
    0,
    (sum, list) => sum + list.length,
  );
  // About 1 KB a game or event, the size [ForYouFeedLocalStorage.read]
  // decodes off the UI isolate.
  if (entry.broadcasts.length + games > 48) {
    try {
      return await Isolate.run(() => _encodeForYouFeedCache(entry));
    } catch (_) {}
  }
  return _encodeForYouFeedCache(entry);
}
