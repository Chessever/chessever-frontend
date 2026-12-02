import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Side A and side B of each Versus tab, kept while Head to Head is open
/// (a reader who steps into a game comes back to the same matchup) and
/// reset once it is left. Countries
/// starts with the reader's own country (the one Countrymen shows) on the
/// left, so one pick makes a matchup. It is the provider's first value,
/// never written from a widget's lifecycle.
final versusSideProvider = StateProvider.autoDispose
    .family<VersusSide?, (VersusKind, int)>((ref, key) {
      if (key != (VersusKind.countries, 0)) return null;
      final iso2 = ref.read(countryDropdownProvider).valueOrNull?.countryCode;
      if (iso2 == null || iso2.isEmpty) return null;
      final code = CountryUtils.toFideCode(iso2);
      return CountryUtils.fideCodeToCountryName.containsKey(code)
          ? VersusSide.country(code)
          : null;
    });

/// Where a Versus score comes from.
enum VersusSource {
  /// The game archive (gamebase: TWIC since 1994 plus every broadcast):
  /// two players' whole history.
  archive,

  /// ChessEver's broadcasts (since 2022): two countries, or two players the
  /// archive does not know.
  broadcast,
}

/// What one Versus matchup holds: its broadcast games, newest first, and
/// its score.
class VersusResult {
  const VersusResult({
    required this.games,
    required this.score,
    required this.capped,
    this.source = VersusSource.broadcast,
    this.archive,
  });

  /// The broadcast games, the ones with a board to open.
  final List<GamesTourModel> games;
  final VersusScore score;
  final VersusSource source;

  /// The archive's games, when [source] is the archive.
  final List<VersusArchiveGame>? archive;

  /// The score and games [narrowing] leaves: the search and filters narrow
  /// both alike.
  ({VersusScore score, List<GamesTourModel> games}) narrowed(
    VersusPair pair,
    VersusNarrowing narrowing,
  ) {
    if (narrowing.isNone) return (score: score, games: games);
    final shown = [
      for (final game in games)
        if (narrowing.broadcast(pair, game)) game,
    ];
    final archive = this.archive;
    return (
      score: archive == null
          ? VersusScore.of(pair, shown)
          : versusScoreOfArchive(archive.where(narrowing.archive)),
      games: shown,
    );
  }

  /// Whether more games exist than were read ([versusGameCap]): the score
  /// then covers the newest [games] only.
  final bool capped;
}

/// How many games a matchup reads at most. Two players rarely meet more
/// than a few dozen times on broadcast; two federations can meet thousands
/// of times, so their score is over the newest games.
@visibleForTesting
int versusGameCap(VersusKind kind) => kind == VersusKind.players ? 1000 : 3000;

const _pageSize = 500;

/// Two players' score over every game the archive holds between them, or
/// null when the archive does not know one of them (or does not answer):
/// the score then falls back to the broadcasts.
Future<List<VersusArchiveGame>?> _archiveGames(Ref ref, VersusPair pair) async {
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

  try {
    final ids = await Future.wait([
      resolve(pair.a.fideId!),
      resolve(pair.b.fideId!),
    ]);
    final a = ids[0];
    final b = ids[1];
    if (a == null || b == null) return null;
    final rows = <Map<String, dynamic>>[];
    for (var page = 0; page < _archiveMaxPages; page++) {
      final response = await repo.getPlayerGames(
        playerId: a,
        opponentId: b,
        pageNumber: page,
        pageSize: _archivePageSize,
      );
      final data = response['data'];
      if (data is! List || data.isEmpty) break;
      rows.addAll(data.whereType<Map>().map(Map<String, dynamic>.from));
      final metadata = response['metadata'];
      if (metadata is! Map || metadata['hasMore'] != true) break;
    }
    final games = versusArchiveGames(rows);
    return games.isEmpty ? null : games;
  } catch (error) {
    debugPrint('[Versus] archive score failed: $error');
    return null;
  }
}

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);
const _archivePageSize = 500;
const _archiveMaxPages = 10;

/// Every broadcast game between the two sides of [pair], with the score:
/// two players' from the archive when it knows both, else the broadcasts'.
final versusResultProvider = FutureProvider.autoDispose
    .family<VersusResult, VersusPair>((ref, pair) async {
      final archive = pair.a.kind == VersusKind.players
          ? _archiveGames(ref, pair)
          : Future<List<VersusArchiveGame>?>.value();
      final repo = ref.read(gameRepositoryProvider);
      final cap = versusGameCap(pair.a.kind);
      final players = pair.a.kind == VersusKind.players;
      final ids = players ? [pair.a.fideId!, pair.b.fideId!] : null;
      final feds = players ? null : [pair.a.id, pair.b.id];
      final games = <GamesTourModel>[];
      final seen = <String>{};
      var offset = 0;
      var capped = false;
      while (true) {
        final page = await repo.getHeadToHeadGamesPage(
          fideIds: ids,
          federations: feds,
          limit: _pageSize,
          offset: offset,
        );
        for (final row in page.games) {
          if (!seen.add(row.id)) continue;
          try {
            final game = GamesTourModel.fromGameIndex(row);
            // Both sides on the board: a federation pair can also match a
            // board whose `player_feds` holds a third flag.
            final a =
                pair.a.holds(game.whitePlayer) ||
                pair.a.holds(game.blackPlayer);
            final b =
                pair.b.holds(game.whitePlayer) ||
                pair.b.holds(game.blackPlayer);
            if (a && b) games.add(game);
          } catch (_) {
            // A row with no readable players is no head-to-head game.
          }
        }
        offset += page.rawFetched;
        if (page.rawFetched < _pageSize) break;
        if (offset >= cap) {
          capped = true;
          break;
        }
      }
      final archived = await archive;
      return VersusResult(
        games: List.unmodifiable(games),
        score: archived == null
            ? VersusScore.of(pair, games)
            : versusScoreOfArchive(archived),
        archive: archived,
        capped: archived == null && capped,
        source: archived == null
            ? VersusSource.broadcast
            : VersusSource.archive,
      );
    });

/// The Head to Head search's words, while the search is open.
final versusQueryProvider = StateProvider.autoDispose<String>((ref) => '');

/// The Head to Head filter sheet's choices, for both tabs, reset once the
/// page is left.
final versusFilterProvider = StateProvider.autoDispose<GameFilter>(
  (ref) => GameFilter(),
);
