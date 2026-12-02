import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Side A and side B of each Versus tab, kept while the app runs so a
/// reader who steps into a game comes back to the same matchup. Countries
/// starts with the reader's own country (the one Countrymen shows) on the
/// left, so one pick makes a matchup. It is the provider's first value,
/// never written from a widget's lifecycle.
final versusSideProvider = StateProvider.family<VersusSide?, (VersusKind, int)>(
  (ref, key) {
    if (key != (VersusKind.countries, 0)) return null;
    final iso2 = ref.read(countryDropdownProvider).valueOrNull?.countryCode;
    if (iso2 == null || iso2.isEmpty) return null;
    final code = CountryUtils.toFideCode(iso2);
    return CountryUtils.fideCodeToCountryName.containsKey(code)
        ? VersusSide.country(code)
        : null;
  },
);

/// What one Versus matchup holds: its games, newest first, and its score.
class VersusResult {
  const VersusResult({
    required this.games,
    required this.score,
    required this.capped,
  });

  final List<GamesTourModel> games;
  final VersusScore score;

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

/// Every broadcast game between the two sides of [pair], with the score.
final versusResultProvider = FutureProvider.autoDispose
    .family<VersusResult, VersusPair>((ref, pair) async {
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
      return VersusResult(
        games: List.unmodifiable(games),
        score: VersusScore.of(pair, games),
        capped: capped,
      );
    });
