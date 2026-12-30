import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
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
      _archive = null;

  VersusResult.archive(List<VersusArchiveGame> archive)
    : games = List.unmodifiable(archive.map((game) => game.card)),
      score = versusScoreOfArchive(archive),
      _archive = archive;

  final List<GamesTourModel> games;
  final VersusScore score;
  final List<VersusArchiveGame>? _archive;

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
      return (
        score: versusScoreOfArchive(matches),
        games: [for (final match in matches) match.card],
      );
    }
    final shown = games
        .where((game) => narrowing.broadcast(pair, game))
        .toList();
    return (score: VersusScore.of(pair, shown), games: shown);
  }
}

const _pageSize = 500;

/// Finished archive games in both colour orders for this exact player pair.
Future<VersusResult> _archiveGames(Ref ref, VersusPair pair) async {
  final repo = ref.read(gamebaseRepositoryProvider);
  Future<String?> resolve(int fideId) async {
    final players = await repo.getPlayers(fideId: '$fideId', pageSize: 100);
    for (final p in players) {
      if (p.fideId.trim() == '$fideId' && _uuid.hasMatch(p.id.trim())) {
        return p.id.trim();
      }
    }
    return null;
  }

  final ids = await Future.wait([
    resolve(pair.a.fideId!),
    resolve(pair.b.fideId!),
  ]);
  final a = ids[0];
  final b = ids[1];
  if (a == null || b == null) return VersusResult.archive(const []);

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
  return VersusResult.archive(games);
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
  return VersusResult.broadcast(pair, games);
}

/// The games of two players from whichever source holds more of them.
final versusResultProvider = FutureProvider.autoDispose
    .family<VersusResult, VersusPair>((ref, pair) async {
      final (archive, broadcast) = await (
        AsyncValue.guard(() => _archiveGames(ref, pair)),
        AsyncValue.guard(() => _broadcastGames(ref, pair)),
      ).wait;
      final archiveCount = archive.valueOrNull?.games.length ?? 0;
      final broadcastCount = broadcast.valueOrNull?.games.length ?? 0;
      if (archiveCount > broadcastCount) return archive.requireValue;
      // Keep the live boards when coverage is equal.
      if (broadcastCount > 0) return broadcast.requireValue;
      // Only report an empty matchup once both sources answered successfully.
      if (archive.hasError) return archive.requireValue;
      return broadcast.requireValue;
    });

/// The Head to Head search's words, while the search is open.
final versusQueryProvider = StateProvider.autoDispose<String>((ref) => '');

/// The Head to Head filter sheet's choices, reset once the page is left.
final versusFilterProvider = StateProvider.autoDispose<GameFilter>(
  (ref) => GameFilter(),
);
