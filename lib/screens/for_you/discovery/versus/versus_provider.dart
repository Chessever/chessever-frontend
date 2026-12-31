import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/player_profile/utils/player_game_recency.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Side A and side B, by slot (0 and 1), kept while Head to Head is open
/// (a reader who steps into a game comes back to the same matchup) and
/// reset once it is left.
final versusSideProvider = StateProvider.autoDispose.family<VersusSide?, int>(
  (ref, slot) => null,
);

/// Every game of a matchup and the score over them.
class VersusResult {
  VersusResult.broadcast(VersusPair pair, List<GamesTourModel> broadcasts)
    : games = List.unmodifiable(broadcasts),
      score = VersusScore.of(pair, broadcasts),
      _archive = null,
      _fresh = const [];

  /// The archive's games and, on top of them, the [broadcasts] it does not
  /// have yet: this week's games, and today's.
  factory VersusResult.archiveWith(
    VersusPair pair,
    List<VersusArchiveGame> archive,
    List<GamesTourModel> broadcasts, {
    Set<String> event = const {},
  }) {
    final fresh = versusGamesNotInArchive(
      pair,
      archive,
      broadcasts,
      event: event,
    );
    return VersusResult._players(archive, fresh, VersusScore.of(pair, fresh));
  }

  VersusResult._players(
    List<VersusArchiveGame> archive,
    List<GamesTourModel> fresh,
    VersusScore freshScore,
  ) : games = List.unmodifiable(
        _newestFirst([...fresh, ...archive.map((game) => game.card)]),
      ),
      score = versusScoreOfArchive(archive) + freshScore,
      _archive = archive,
      _fresh = fresh;

  VersusResult._raw({
    required this.games,
    required this.score,
    required this._archive,
    required this._fresh,
  });

  final List<GamesTourModel> games;
  final VersusScore score;
  final List<VersusArchiveGame>? _archive;

  /// The games of [games] that are no archive cards, beside an [_archive].
  final List<GamesTourModel> _fresh;

  /// This result oriented from side B instead of side A.
  VersusResult flipped() {
    final archive = _archive;
    return VersusResult._raw(
      games: games,
      score: score.flipped(),
      archive: archive == null
          ? null
          : [for (final row in archive) row.flipped()],
      fresh: _fresh,
    );
  }

  /// This result with the games of an event that is open on screen, as they
  /// stand now: a game that finished since the score was read counts at once,
  /// and never twice.
  VersusResult withEventGames(VersusPair pair, List<GamesTourModel> event) {
    if (event.isEmpty) return this;
    final archive = _archive;
    final byId = {
      for (final game in archive == null ? games : _fresh) game.gameId: game,
      for (final game in event) game.gameId: game,
    };
    return archive == null
        ? VersusResult.broadcast(pair, _newestFirst(byId.values.toList()))
        : VersusResult.archiveWith(
            pair,
            archive,
            byId.values.toList(),
            event: {for (final game in event) game.gameId},
          );
  }

  /// The games [narrowing]'s search and filter sheet leave, counted once for
  /// every choice the card offers on top of them.
  VersusFacets facets(VersusPair pair, VersusNarrowing narrowing) =>
      VersusFacets.of(
        pair,
        narrowing,
        archive: _archive ?? const [],
        broadcasts: _archive == null ? games : _fresh,
      );

  ({VersusScore score, List<GamesTourModel> games}) narrowed(
    VersusPair pair,
    VersusNarrowing narrowing,
  ) {
    if (narrowing.isNone && narrowing.chess960) {
      return (score: score, games: games);
    }
    final archive = _archive;
    if (archive != null) {
      final matches = archive.where(narrowing.archive).toList();
      final fresh = _fresh
          .where((game) => narrowing.broadcast(pair, game))
          .toList();
      final kept = {
        for (final match in matches) match.id,
        for (final game in fresh) game.gameId,
      };
      return (
        score: versusScoreOfArchive(matches) + VersusScore.of(pair, fresh),
        games: [
          for (final game in games)
            if (kept.contains(game.gameId)) game,
        ],
      );
    }
    final shown = games
        .where((game) => narrowing.broadcast(pair, game))
        .toList();
    return (score: VersusScore.of(pair, shown), games: shown);
  }
}

/// Undated games stay after the dated ones. Within a day the newest round
/// comes first: a game relayed without move times has only its day, and the
/// second game of a final stood above the third. Else a day keeps its order.
List<GamesTourModel> _newestFirst(List<GamesTourModel> games) {
  int at(GamesTourModel g) =>
      (g.gameDay ?? g.lastMoveTime ?? g.dateStart)?.millisecondsSinceEpoch ?? 0;
  final indexed = games.indexed.toList()
    ..sort((x, y) {
      final byDay = at(y.$2).compareTo(at(x.$2));
      if (byDay != 0) return byDay;
      final a = x.$2.dayPlace?.roundStart, b = y.$2.dayPlace?.roundStart;
      final byRound = a != null && b != null
          ? b.compareTo(a)
          : a == null && b == null
          ? compareRoundsNewestFirst(x.$2, y.$2)
          : 0;
      return byRound != 0 ? byRound : x.$1.compareTo(y.$1);
    });
  return [for (final (_, game) in indexed) game];
}

const _pageSize = 500;
const _versusCacheTtl = Duration(minutes: 5);

class _GamebasePlayerIdCache {
  static const _maxEntries = 500;
  final _resolved = <int, String>{};
  final _inFlight = <int, Future<String?>>{};

  Future<String?> resolve(GamebaseRepository repo, int fideId) {
    final hit = _resolved[fideId];
    if (hit != null) {
      // Refresh LRU order.
      _resolved.remove(fideId);
      _resolved[fideId] = hit;
      return Future.value(hit);
    }
    return _inFlight[fideId] ??= () async {
      try {
        final players = await repo.getPlayers(fideId: '$fideId', pageSize: 100);
        for (final p in players) {
          if (p.fideId.trim() == '$fideId' && _uuid.hasMatch(p.id.trim())) {
            final id = p.id.trim();
            if (_resolved.length >= _maxEntries) {
              _resolved.remove(_resolved.keys.first);
            }
            _resolved[fideId] = id;
            return id;
          }
        }
        return null;
      } finally {
        _inFlight.remove(fideId);
      }
    }();
  }
}

final _gamebasePlayerIdCacheProvider = Provider<_GamebasePlayerIdCache>(
  (ref) => _GamebasePlayerIdCache(),
);

class _VersusResultCache {
  static const _maxEntries = 60;
  final _entries = <String, ({VersusResult result, DateTime fetchedAt})>{};
  final _inFlight = <String, Future<VersusResult>>{};

  VersusResult? getFresh(String key, DateTime now) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (now.difference(entry.fetchedAt) >= _versusCacheTtl) {
      _entries.remove(key);
      return null;
    }
    _entries.remove(key);
    _entries[key] = entry;
    return entry.result;
  }

  void put(String key, VersusResult result, DateTime now) {
    _entries.remove(key);
    if (_entries.length >= _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    _entries[key] = (result: result, fetchedAt: now);
  }

  void invalidate(String key) {
    _entries.remove(key);
  }
}

final _versusResultCacheProvider = Provider<_VersusResultCache>(
  (ref) => _VersusResultCache(),
);

/// Whether [pair] already has a fresh cached result (in either side order).
bool hasCachedVersusResult(WidgetRef ref, VersusPair pair) =>
    ref
        .read(_versusResultCacheProvider)
        .getFresh(pair.canonicalKey, DateTime.now()) !=
    null;

/// Clears the cached entry for [pair] (in either side order) and invalidates
/// the provider for [pair].
void invalidateVersusResult(WidgetRef ref, VersusPair pair) {
  ref.read(_versusResultCacheProvider).invalidate(pair.canonicalKey);
  ref.invalidate(versusResultProvider(pair));
}

/// Finished archive games in both colour orders for this exact player pair.
Future<List<VersusArchiveGame>> _archiveGames(Ref ref, VersusPair pair) async {
  final repo = ref.read(gamebaseRepositoryProvider);
  final idCache = ref.read(_gamebasePlayerIdCacheProvider);

  final ids = await Future.wait([
    idCache.resolve(repo, pair.a.fideId!),
    idCache.resolve(repo, pair.b.fideId!),
  ]);
  final a = ids[0];
  final b = ids[1];
  if (a == null || b == null) return const [];

  final games = <VersusArchiveGame>[];
  final seen = <String>{};
  for (var page = 0; ; page++) {
    final response = await repo.getPlayerGames(
      playerId: a,
      opponentId: b,
      pageNumber: page,
      pageSize: _pageSize,
    );
    final rows = response['data'] as List;
    for (final row in rows.whereType<Map<String, dynamic>>()) {
      final game = VersusArchiveGame.fromRow(row);
      if (game != null && seen.add(game.id)) games.add(game);
    }
    if (rows.isEmpty || response['metadata']?['hasMore'] != true) break;
  }
  return games;
}

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

Future<VersusResult> _broadcastGames(Ref ref, VersusPair pair) async {
  final repo = ref.read(gameRepositoryProvider);
  final games = <GamesTourModel>[];
  final seen = <String>{};
  var offset = 0;
  do {
    final page = await repo.getHeadToHeadGamesPage(
      fideIds: [pair.a.fideId!, pair.b.fideId!],
      limit: _pageSize,
      offset: offset,
    );
    for (final row in page.games) {
      if (!seen.add(row.id)) continue;
      try {
        final game = GamesTourModel.fromGameIndex(row);
        if (pair.a.holds(game.whitePlayer) && pair.b.holds(game.blackPlayer) ||
            pair.b.holds(game.whitePlayer) && pair.a.holds(game.blackPlayer)) {
          games.add(game);
        }
      } catch (_) {
        // A row with no readable players is no head-to-head game.
      }
    }
    offset += page.rawFetched;
    if (page.rawFetched < _pageSize) break;
  } while (true);
  return VersusResult.broadcast(pair, _newestFirst(games));
}

Future<VersusResult> _fetchVersusCanonical(
  Ref ref,
  VersusPair canonical,
) async {
  final (archive, broadcast) = await (
    AsyncValue.guard(() => _archiveGames(ref, canonical)),
    AsyncValue.guard(() => _broadcastGames(ref, canonical)),
  ).wait;
  final broadcastCount = broadcast.valueOrNull?.score.total.games ?? 0;
  // The archive is a few days late: this week's games come on top of it.
  if (archive.valueOrNull case final rows? when rows.isNotEmpty) {
    final both = VersusResult.archiveWith(
      canonical,
      rows,
      broadcast.valueOrNull?.games ?? const [],
    );
    if (both.score.total.games > broadcastCount) return both;
  }
  // Keep the live boards when coverage is equal.
  if (broadcast.valueOrNull?.games.isNotEmpty ?? false) {
    return broadcast.requireValue;
  }
  // Only report an empty matchup once both sources answered successfully.
  if (archive.hasError) {
    Error.throwWithStackTrace(archive.error!, archive.stackTrace!);
  }
  return broadcast.requireValue;
}

/// The games of two players: the archive's with this week's on top, or the
/// broadcasts alone when they hold as many. Fetched canonically by sorted
/// FIDE ids and cached for 5 minutes so (A, B) and (B, A) share one fetch.
final versusResultProvider = FutureProvider.autoDispose
    .family<VersusResult, VersusPair>((ref, pair) async {
      final cache = ref.read(_versusResultCacheProvider);
      final canonical = pair.canonical;
      final reversed = pair.isReversedCanonical;
      final key = pair.canonicalKey;

      final hit = cache.getFresh(key, DateTime.now());
      if (hit != null) return reversed ? hit.flipped() : hit;

      final pending = cache._inFlight[key];
      if (pending != null) {
        final result = await pending;
        return reversed ? result.flipped() : result;
      }

      final request = () async {
        final result = await _fetchVersusCanonical(ref, canonical);
        cache.put(key, result, DateTime.now());
        return result;
      }();
      cache._inFlight[key] = request;
      try {
        final result = await request;
        return reversed ? result.flipped() : result;
      } finally {
        if (identical(cache._inFlight[key], request)) {
          cache._inFlight.remove(key);
        }
      }
    });

/// The Head to Head search's words, while the search is open.
final versusQueryProvider = StateProvider.autoDispose<String>((ref) => '');

/// The Head to Head filter sheet's choices, reset once the page is left.
final versusFilterProvider = StateProvider.autoDispose<GameFilter>(
  (ref) => GameFilter(),
);
