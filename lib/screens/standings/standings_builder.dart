import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/playoff_round.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// PostgREST `in` filters blow up URL size (and can hang on some release HTTP
/// stacks) when hundreds of FIDE ids are packed into one request. Match the
/// chunk size used by [ChessPlayerRepository].
const int kStandingsFideEloInFilterChunkSize = 150;

/// Wall-clock budget for the optional FIDE Elo enrichment pass. Standings must
/// still paint if this is slow or stuck — rating-diff is nice-to-have.
const Duration kStandingsFideEloFetchTimeout = Duration(seconds: 8);

/// Shared standings computation used by the tournament detail "Standings" tab
/// and the smart event per-event standings sections. Extracted from
/// [PlayerTourScreenNotifier] so both surfaces produce identical numbers.

/// Uses the standings feed's played count when it is available. A zero value
/// represents a missing/unavailable count in [TournamentPlayer], so only then
/// do we fall back to the number of finished games found locally.
int resolveStandingsPlayedCount({
  required int sourcePlayed,
  required int countedFinishedGames,
  bool officialRow = false,
}) => officialRow || sourcePlayed > 0 ? sourcePlayed : countedFinishedGames;

final _standingsWhitespace = RegExp(r'\s+');
final _standingsWhiteEloPatterns = [
  RegExp(r'\[WhiteElo "(\d+(?:\.\d+)?)"\]'),
  RegExp(r'\[WhiteElo (\d+(?:\.\d+)?)\]'),
  RegExp(r'WhiteElo\s+(\d+(?:\.\d+)?)'),
];
final _standingsBlackEloPatterns = [
  RegExp(r'\[BlackElo "(\d+(?:\.\d+)?)"\]'),
  RegExp(r'\[BlackElo (\d+(?:\.\d+)?)\]'),
  RegExp(r'BlackElo\s+(\d+(?:\.\d+)?)'),
];

/// Compact streaming 96-bit hash accumulator (three independent 32-bit lanes)
/// so [standingsGamesSignature] returns a short hex string without allocating
/// megabytes of concatenated game data on every live tick.
class _CompactHash {
  int _h1 = 0x811c9dc5;
  int _h2 = 0x01000193;
  int _h3 = 0x9e3779b9;

  void addInt(int value) {
    final v = value & 0xffffffff;
    _h1 = ((_h1 ^ v) * 0x01000193) & 0xffffffff;
    _h2 = (((_h2 << 5) + _h2 + v) ^ (_h2 >> 13)) & 0xffffffff;
    _h3 = ((_h3 ^ (v * 0x85ebca6b)) * 0xc2b2ae35) & 0xffffffff;
  }

  void addNullableInt(int? value) {
    if (value == null) {
      addInt(0x7fffffff);
      return;
    }
    addInt(1);
    addInt(value);
  }

  void addNullableNum(num? value) {
    if (value == null) {
      addInt(0x7ffffffe);
      return;
    }
    addInt(2);
    addInt(value.hashCode);
  }

  void addString(String? value) {
    if (value == null) {
      addInt(0x7ffffffd);
      return;
    }
    final len = value.length;
    addInt(len);
    for (var i = 0; i < len; i++) {
      addInt(value.codeUnitAt(i));
    }
  }

  String finish(int count) =>
      '$count:${_h1.toRadixString(16)}:${_h2.toRadixString(16)}:${_h3.toRadixString(16)}';
}

/// Signature over the parts of live games that can change standings. Watching
/// `gamesTourProvider(tourId).select(standingsGamesSignature)` means move and
/// clock ticks don't rebuild standings, but new games or result changes do.
String standingsGamesSignature(AsyncValue<List<Games>> gamesAsync) {
  final games = gamesAsync.valueOrNull;
  if (games == null) {
    return gamesAsync.isLoading ? 'loading' : 'error';
  }

  final hash = _CompactHash();
  for (final game in games) {
    hash
      ..addInt(0x1f)
      ..addString(game.id)
      ..addString(game.roundId)
      ..addString(game.tourId)
      ..addString(game.status ?? '')
      ..addNullableInt(game.boardNr)
      ..addString(game.timeControl ?? '')
      // The rating list is read from the section's clock, label and
      // name too.
      ..addString(game.timeControlText ?? '')
      ..addString(game.fideTimeControl ?? '')
      ..addString(game.sectionName ?? '');
    final players = game.players;
    if (players != null) {
      hash.addInt(players.length);
      for (final player in players) {
        hash
          ..addString(player.name)
          ..addString(player.title)
          ..addNullableInt(player.rating)
          ..addNullableInt(player.fideId)
          ..addString(player.fed)
          ..addString(player.team)
          ..addNullableNum(player.customPoints);
      }
    } else {
      hash.addInt(-1);
    }
  }
  return hash.finish(games.length);
}

Future<List<PlayerStandingModel>> buildStandingsFromData({
  required SupabaseClient supabase,
  required List<TournamentPlayer> tournamentPlayers,
  required List<GamesTourModel> gamesTourModels,
  bool useExternalOrder = false,
  bool singleTourScope = true,
}) async {
  // A playoff after the last round decides the title, not the points.
  final hasPlayoff = hasPlayoffAfterRounds(
    gamesTourModels.map((game) => game.roundSlug),
  );
  if (hasPlayoff && !useExternalOrder) {
    tournamentPlayers = _withoutPlayoffPoints(
      tournamentPlayers,
      gamesTourModels,
    );
  }

  // A published table owns both its membership and its tied ranks. Boards
  // can include withdrawn/obsolete names absent from that table; adding them
  // here invents official rows. Optional FIDE enrichment must not delay an
  // already complete source table either.
  final rankedSource = tournamentPlayers
      .where(
        (p) =>
            p.rank != null &&
            p.rank! > 0 &&
            p.score != null &&
            p.score!.isFinite,
      )
      .toList();
  final hasPublishedOrder =
      singleTourScope &&
      rankedSource.isNotEmpty &&
      (useExternalOrder ||
          (rankedSource.length == tournamentPlayers.length &&
              rankedSource.any((p) => p.played > 0)));
  if (hasPublishedOrder) {
    final indexed = rankedSource.indexed.toList()
      ..sort((a, b) {
        final rankOrder = a.$2.rank!.compareTo(b.$2.rank!);
        return rankOrder == 0 ? a.$1.compareTo(b.$1) : rankOrder;
      });
    return [
      for (final entry in indexed)
        PlayerStandingModel.fromPlayer(
          entry.$2,
        ).copyWith(overallRank: entry.$2.rank),
    ];
  }

  final players = mergeTournamentRosterWithGamePlayers(
    tournamentPlayers: tournamentPlayers,
    gamesTourModels: gamesTourModels,
  );

  // Use the same identity for roster merging, results and opponent scores.
  final identities = _StandingsIdentities(tournamentPlayers, gamesTourModels);
  final gamesByPlayerKey = <String, List<_PlayerGameRef>>{};
  final playoffPoints = <String, double>{};

  for (final game in gamesTourModels) {
    if (hasPlayoff && isPlayoffRound(game.roundSlug)) {
      for (final ref in _expandGameRefs(game, identities)) {
        final points = standardResultValueForSide(
          game.gameStatus,
          isWhite: ref.isWhite,
        );
        playoffPoints[ref.key] = (playoffPoints[ref.key] ?? 0) + (points ?? 0);
      }
      continue;
    }
    for (final ref in _expandGameRefs(game, identities)) {
      if (ref.key.isEmpty) continue;
      gamesByPlayerKey.putIfAbsent(ref.key, () => []).add(ref);
    }
  }

  // Batch-fetch FIDE per-time-control K-factors for every player
  // with a fideId. This lets us apply the authoritative K (e.g. rapid_k=10
  // for someone who hit 2400 in rapid, not the hardcoded 20) instead of
  // guessing. One round-trip, all players at once.
  final fideIds = <int>{};
  for (final player in players) {
    final id = player.fideId;
    if (id != null && id > 0) fideIds.add(id);
  }
  // Include players discovered in games but absent from the source roster.
  for (final game in gamesTourModels) {
    for (final card in [game.whitePlayer, game.blackPlayer]) {
      final id = card.fideId;
      if (id != null && id > 0) fideIds.add(id);
    }
  }
  final fideEloByFideId = await _fetchFideEloBatch(supabase, fideIds.toList());

  // Enrich player data and compute match results
  final enrichedPlayers = <TournamentPlayer>[];

  for (final player in players) {
    final key = identities.key(player.name, player.fideId, player.team);
    final playerGames = gamesByPlayerKey[key] ?? const <_PlayerGameRef>[];
    final referenceCard = playerGames.isNotEmpty
        ? playerGames.first.playerCard
        : null;

    final updatedPlayer = player.copyWith(
      federation: (player.federation?.trim().isNotEmpty ?? false)
          ? player.federation
          : _nonEmpty(referenceCard?.federation) ?? player.federation,
      title: (player.title?.trim().isNotEmpty ?? false)
          ? player.title
          : _nonEmpty(referenceCard?.title) ?? player.title,
      rating: (player.rating != null && player.rating! > 0)
          ? player.rating
          : _positive(referenceCard?.rating) ?? player.rating,
      fideId: (player.fideId != null && player.fideId! > 0)
          ? player.fideId
          : referenceCard?.fideId ?? player.fideId,
    );

    var calculatedScore = 0.0;
    var gamesPlayed = 0;
    var totalRatingDiff = 0.0;
    var ratedGames = 0;
    var unplayedGames = 0;
    final ratingPools = <String>{};

    for (final gameRef in playerGames) {
      final status = gameRef.game.gameStatus;
      if (status == GameStatus.ongoing || status == GameStatus.unknown) {
        continue;
      }

      gamesPlayed++;
      final points = aggregateBroadcastResultPoints(
        standardWhitePoints: standardResultValueForSide(status, isWhite: true)!,
        standardBlackPoints: standardResultValueForSide(
          status,
          isWhite: false,
        )!,
        whiteCustomPoints: gameRef.game.whitePlayer.customPoints,
        blackCustomPoints: gameRef.game.blackPlayer.customPoints,
      );
      calculatedScore += gameRef.isWhite ? points.white : points.black;
      ratingPools.add(ratingPoolForGame(gameRef.game));
      if (isArmageddonGame(gameRef.game)) continue;
      // A forfeit scores in the event and is no game for the rating list.
      if (isUnplayedGame(gameRef.game)) {
        unplayedGames++;
        continue;
      }

      final playerRating =
          _getPlayerRating(
            gameRef.game,
            playerCard: gameRef.playerCard,
            isWhite: gameRef.isWhite,
          ) ??
          _positive(updatedPlayer.rating)?.toDouble();
      final opponentCard = gameRef.isWhite
          ? gameRef.game.blackPlayer
          : gameRef.game.whitePlayer;
      final opponentRating = _getPlayerRating(
        gameRef.game,
        playerCard: opponentCard,
        isWhite: !gameRef.isWhite,
      );

      if (playerRating != null && opponentRating != null) {
        final tc = ratingPoolForGame(gameRef.game);
        final playerFide = updatedPlayer.fideId != null
            ? fideEloByFideId[updatedPlayer.fideId!]
            : null;
        // The event's published ratings belong to this result. The current
        // monthly FIDE list supplies K, not a replacement historical rating.
        final fideK = playerFide?.getK(tc);

        totalRatingDiff += _calculateFideRatingChange(
          playerRating,
          opponentRating,
          status,
          gameRef.isWhite,
          title: gameRef.playerCard.title,
          timeControl: tc,
          fideK: fideK,
        );
        ratedGames++;
      }
    }

    // Source-of-truth policy:
    //   Lichess (and chess-results) ship a per-player `score` + `ratingDiff`
    //   that already accounts for custom scoring (e.g. Norway Chess 3-1-0 +
    //   armageddon 1.5), official FIDE per-time-control K-factors, and rated
    //   vs. unrated rounds. We CANNOT reproduce any of that from `1/0/½`
    //   game outcomes alone, so whenever the source value is present we
    //   surface it verbatim. Client-side calculation stays as the fallback
    //   for legacy/empty payloads only.
    final double finalScore = updatedPlayer.score ?? calculatedScore;
    final int finalPlayed = resolveStandingsPlayedCount(
      sourcePlayed: updatedPlayer.played,
      countedFinishedGames: gamesPlayed,
      officialRow:
          useExternalOrder &&
          singleTourScope &&
          updatedPlayer.rank != null &&
          updatedPlayer.score != null,
    );
    final int? finalRatingDiff =
        updatedPlayer.ratingDiff ??
        (ratedGames > 0 &&
                ratedGames + unplayedGames == gamesPlayed &&
                ratedGames + unplayedGames >= updatedPlayer.played &&
                ratingPools.length == 1
            ? totalRatingDiff.round()
            : null);

    enrichedPlayers.add(
      updatedPlayer.copyWith(
        score: finalScore,
        played: finalPlayed,
        ratingDiff: finalRatingDiff,
      ),
    );
  }

  // Buchholz Cut-1 tiebreaker: sum of opponents' final scores minus the
  // single lowest opponent score. Requires every player's score to be known,
  // so it runs as a second pass after the enrichment loop above.
  final scoreByKey = <String, double>{};
  for (final player in enrichedPlayers) {
    scoreByKey[identities.key(player.name, player.fideId, player.team)] =
        player.score ?? 0.0;
  }

  final buchholzByKey = <String, double>{};
  for (final player in enrichedPlayers) {
    final key = identities.key(player.name, player.fideId, player.team);
    final playerGames = gamesByPlayerKey[key] ?? const <_PlayerGameRef>[];

    final opponentScores = <double>[];
    for (final gameRef in playerGames) {
      final status = gameRef.game.gameStatus;
      if (status == GameStatus.ongoing || status == GameStatus.unknown) {
        continue;
      }
      final opponentCard = gameRef.isWhite
          ? gameRef.game.blackPlayer
          : gameRef.game.whitePlayer;
      final opponentKey = identities.key(
        opponentCard.name,
        opponentCard.fideId,
        opponentCard.team,
      );
      if (opponentKey.isEmpty) continue;
      opponentScores.add(scoreByKey[opponentKey] ?? 0.0);
    }

    double buchholz;
    if (opponentScores.isEmpty) {
      buchholz = 0.0;
    } else {
      final sum = opponentScores.fold<double>(0.0, (a, b) => a + b);
      final lowest = opponentScores.reduce((a, b) => a < b ? a : b);
      buchholz = sum - lowest;
    }
    buchholzByKey[key] = buchholz;
  }

  // Trust the server-supplied ranking whenever it exists AND scope is a
  // single tour. Lichess applies the tournament's official tiebreak system
  // (Direct Encounter, Sonneborn-Berger, Koya, etc.) which we cannot
  // reproduce client-side. chess-results tours come pre-sorted too
  // (flagged via `useExternalOrder`). Multi-tour pagination scopes concat
  // players from independent standings — ranks collide there, so client
  // sort is the only meaningful order.
  final hasUniversalRank =
      singleTourScope &&
      enrichedPlayers.isNotEmpty &&
      enrichedPlayers.every((p) => p.rank != null);
  if (hasUniversalRank && !useExternalOrder) {
    enrichedPlayers.sort((a, b) {
      final aRank = a.rank ?? 1 << 30;
      final bRank = b.rank ?? 1 << 30;
      if (aRank != bRank) return aRank.compareTo(bRank);
      // Stable tie-break fallback: heavier score wins, then rating.
      final aScore = a.score ?? 0.0;
      final bScore = b.score ?? 0.0;
      if (bScore != aScore) return bScore.compareTo(aScore);
      return (b.rating ?? 0).compareTo(a.rating ?? 0);
    });
  } else if (!useExternalOrder) {
    enrichedPlayers.sort((a, b) {
      final aScore = a.score ?? 0.0;
      final bScore = b.score ?? 0.0;
      if (bScore != aScore) return bScore.compareTo(aScore);

      final aPlayoff =
          playoffPoints[identities.key(a.name, a.fideId, a.team)] ?? 0.0;
      final bPlayoff =
          playoffPoints[identities.key(b.name, b.fideId, b.team)] ?? 0.0;
      if (bPlayoff != aPlayoff) return bPlayoff.compareTo(aPlayoff);

      final aBuch =
          buchholzByKey[identities.key(a.name, a.fideId, a.team)] ?? 0.0;
      final bBuch =
          buchholzByKey[identities.key(b.name, b.fideId, b.team)] ?? 0.0;
      if (bBuch != aBuch) return bBuch.compareTo(aBuch);

      return (b.rating ?? 0).compareTo(a.rating ?? 0);
    });
  }

  return enrichedPlayers
      .map(
        (player) => PlayerStandingModel.fromPlayer(player).copyWith(
          overallRank: useExternalOrder && singleTourScope ? player.rank : null,
        ),
      )
      .toList();
}

/// The broadcast's own totals count a playoff like any other round. Its games
/// are taken out of a total that is exactly the games we have; any other
/// total is left as published.
List<TournamentPlayer> _withoutPlayoffPoints(
  List<TournamentPlayer> players,
  List<GamesTourModel> games,
) {
  final identities = _StandingsIdentities(players, games);
  final all = <String, (double, int)>{};
  final playoff = <String, (double, int)>{};
  for (final game in games) {
    final white = standardResultValueForSide(game.gameStatus, isWhite: true);
    final black = standardResultValueForSide(game.gameStatus, isWhite: false);
    if (white == null || black == null) continue;
    final points = aggregateBroadcastResultPoints(
      standardWhitePoints: white,
      standardBlackPoints: black,
      whiteCustomPoints: game.whitePlayer.customPoints,
      blackCustomPoints: game.blackPlayer.customPoints,
    );
    for (final ref in _expandGameRefs(game, identities)) {
      final scored = ref.isWhite ? points.white : points.black;
      for (final sums in [all, if (isPlayoffRound(game.roundSlug)) playoff]) {
        final (sum, count) = sums[ref.key] ?? (0.0, 0);
        sums[ref.key] = (sum + scored, count + 1);
      }
    }
  }
  return [
    for (final player in players)
      if (identities.key(player.name, player.fideId, player.team) case final key
          when playoff.containsKey(key) &&
              all[key] == (player.score, player.played))
        player.copyWith(
          score: player.score! - playoff[key]!.$1,
          played: player.played - playoff[key]!.$2,
        )
      else
        player,
  ];
}

/// Returns the complete player set visible in [gamesTourModels], while keeping
/// the tournament roster as the authoritative source for standings fields.
///
/// Upstream broadcasts can provide a *partial* `tours.players` array. The old
/// fallback only read players from games when that array was entirely empty,
/// so teams present in games but absent from a non-empty partial roster had no
/// player standings and therefore no team-scorecard chips.
List<TournamentPlayer> mergeTournamentRosterWithGamePlayers({
  required List<TournamentPlayer> tournamentPlayers,
  required List<GamesTourModel> gamesTourModels,
}) {
  final identities = _StandingsIdentities(tournamentPlayers, gamesTourModels);
  final merged = <String, TournamentPlayer>{};

  void add(TournamentPlayer player, {bool fromGame = false}) {
    if (_canonicalName(player.name).isEmpty) return;
    final key = identities.key(player.name, player.fideId, player.team);
    final existing = merged[key];
    if (existing == null) {
      merged[key] = player;
      return;
    }
    // Preserve official standings values, but retain identity fields from
    // duplicate roster records too. Discarding that ID splits later aliases.
    merged[key] = existing.copyWith(
      federation:
          _nonEmpty(existing.federation) ?? _nonEmpty(player.federation),
      title: _nonEmpty(existing.title) ?? _nonEmpty(player.title),
      fideId: _positive(existing.fideId) ?? _positive(player.fideId),
      rating: _positive(existing.rating) ?? _positive(player.rating),
      score: existing.score ?? player.score,
      played: existing.played > 0 ? existing.played : player.played,
      rank: existing.rank ?? player.rank,
      performance: existing.performance ?? player.performance,
      ratingDiff: existing.ratingDiff ?? player.ratingDiff,
      startNumber:
          _positive(existing.startNumber) ?? _positive(player.startNumber),
      club: _nonEmpty(existing.club) ?? _nonEmpty(player.club),
      // Team scores use game labels; official scores still come from the roster.
      team: fromGame
          ? _nonEmpty(player.team)?.trim() ?? _nonEmpty(existing.team)
          : _nonEmpty(existing.team) ?? _nonEmpty(player.team),
    );
  }

  for (final player in tournamentPlayers) {
    add(player);
  }
  for (final game in gamesTourModels) {
    for (final card in [game.whitePlayer, game.blackPlayer]) {
      add(
        TournamentPlayer(
          name: card.name,
          federation: _nonEmpty(card.federation),
          title: _nonEmpty(card.title),
          fideId: _positive(card.fideId),
          rating: _positive(card.rating),
          played: 0,
          team: _nonEmpty(card.team)?.trim(),
        ),
        fromGame: true,
      );
    }
  }
  return merged.values.toList();
}

/// Resolve missing IDs only through unambiguous names, scoped to the team when
/// known. Build the index before merging so feed order cannot pick a homonym.
class _StandingsIdentities {
  _StandingsIdentities(
    List<TournamentPlayer> players,
    List<GamesTourModel> games,
  ) {
    for (final player in players) {
      _add(player.name, player.fideId, player.team);
    }
    for (final game in games) {
      for (final card in [game.whitePlayer, game.blackPlayer]) {
        _add(card.name, card.fideId, card.team);
      }
    }
  }

  final _idsByName = <String, Set<int>>{};
  final _idsByNameAndTeam = <(String, String), Set<int>>{};
  final _teamsByName = <String, Set<String>>{};

  void _add(String name, int? id, String? team) {
    final normalized = _canonicalName(name);
    if (normalized.isEmpty) return;
    final teamKey = _normalizeTeam(team);
    if (teamKey.isNotEmpty) {
      _teamsByName.putIfAbsent(normalized, () => {}).add(teamKey);
    }
    if (_positive(id) == null) return;
    _idsByName.putIfAbsent(normalized, () => {}).add(id!);
    _idsByNameAndTeam.putIfAbsent((normalized, teamKey), () => {}).add(id);
  }

  String key(String name, int? id, String? team) {
    if (_positive(id) != null) return 'fide:$id';
    final normalized = _canonicalName(name);
    if (normalized.isEmpty) return '';
    var teamKey = _normalizeTeam(team);
    final exact = _idsByNameAndTeam[(normalized, teamKey)];
    final all = _idsByName[normalized];
    final teams = _teamsByName[normalized];
    final hasUniqueTeam = (teams?.length ?? 0) <= 1;
    if (exact?.length == 1 &&
        (teamKey.isNotEmpty || (all?.length == 1 && hasUniqueTeam))) {
      return 'fide:${exact!.single}';
    }
    if ((exact == null || exact.isEmpty) && all?.length == 1 && hasUniqueTeam) {
      // Missing team metadata can join an identified player. A known different
      // team cannot: two people can have the same name in different teams.
      final withoutTeam = _idsByNameAndTeam[(normalized, '')];
      if (teamKey.isEmpty || withoutTeam?.contains(all!.single) == true) {
        return 'fide:${all!.single}';
      }
    }
    if (teamKey.isEmpty && teams?.length == 1) teamKey = teams!.single;
    return 'name:${normalized.length}:$normalized:$teamKey';
  }
}

const int _maxCachedFideEloEntries = 2000;

/// Per-client session cache for FIDE K-factor lookups so live rounds do not
/// re-query `chess_players` for every player on every finished game, while
/// keeping separate clients (including tests) isolated.
final _fideEloCacheByClient = Expando<Map<int, _FideEloRow?>>(
  '_standingsFideEloCache',
);

Map<int, _FideEloRow?> _fideEloCacheFor(SupabaseClient supabase) {
  final existing = _fideEloCacheByClient[supabase];
  if (existing != null) return existing;
  final created = <int, _FideEloRow?>{};
  _fideEloCacheByClient[supabase] = created;
  return created;
}

Future<Map<int, _FideEloRow>> _fetchFideEloBatch(
  SupabaseClient supabase,
  List<int> fideIds,
) async {
  if (fideIds.isEmpty) return const {};

  final cache = _fideEloCacheFor(supabase);
  final result = <int, _FideEloRow>{};
  final missing = <int>[];
  final seen = <int>{};
  for (final id in fideIds) {
    if (!seen.add(id)) continue;
    if (cache.containsKey(id)) {
      final hit = cache[id];
      if (hit != null) result[id] = hit;
    } else {
      missing.add(id);
    }
  }
  if (missing.isEmpty) return result;

  // One giant `in.(…)` request is a known failure mode on release/AOT builds:
  // long URLs can stall the HTTP client with no error, which left the Standings
  // tab on its skeleton forever (debug often "worked" because of different
  // timing and smaller warm caches). Chunk + timeout so standings always settle.
  try {
    final fetched = await _fetchFideEloBatchChunked(
      supabase,
      missing,
      cache,
    ).timeout(kStandingsFideEloFetchTimeout);
    result.addAll(fetched);
    return result;
  } catch (e) {
    debugPrint('Error fetching FIDE Elo batch: $e');
    return result;
  }
}

Future<Map<int, _FideEloRow>> _fetchFideEloBatchChunked(
  SupabaseClient supabase,
  List<int> fideIds,
  Map<int, _FideEloRow?> cache,
) async {
  final map = <int, _FideEloRow>{};

  for (var i = 0; i < fideIds.length; i += kStandingsFideEloInFilterChunkSize) {
    final end = math.min(
      i + kStandingsFideEloInFilterChunkSize,
      fideIds.length,
    );
    final chunk = fideIds.sublist(i, end);
    final rows = await supabase
        .from('chess_players')
        .select('fideid, k, rapid_k, blitz_k')
        .inFilter('fideid', chunk);

    final found = <int>{};
    for (final row in rows as List) {
      final raw = Map<String, dynamic>.from(row as Map);
      final id = _readJsonInt(raw['fideid']);
      if (id == null || id <= 0) continue;
      final elo = _FideEloRow(
        standardK: _readJsonInt(raw['k']),
        rapidK: _readJsonInt(raw['rapid_k']),
        blitzK: _readJsonInt(raw['blitz_k']),
      );
      found.add(id);
      map[id] = elo;
      cache.remove(id);
      cache[id] = elo;
    }
    for (final id in chunk) {
      if (!found.contains(id)) {
        cache.remove(id);
        cache[id] = null;
      }
    }
    while (cache.length > _maxCachedFideEloEntries) {
      cache.remove(cache.keys.first);
    }
  }

  return map;
}

int? _readJsonInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

/// Normalizes a player's name into a canonical form so that "Magnus Carlsen"
/// and "Carlsen Magnus" collapse to the same key.
String _canonicalName(String name) {
  final normalized = _normalizeName(name);
  if (normalized.isEmpty) return normalized;

  final parts = normalized.split(' ');
  if (parts.length == 2) {
    final reversed = '${parts[1]} ${parts[0]}';
    return normalized.compareTo(reversed) <= 0 ? normalized : reversed;
  }
  return normalized;
}

String _normalizeName(String name) {
  return name
      .toLowerCase()
      .replaceAll(',', '')
      .trim()
      .split(_standingsWhitespace)
      .where((part) => part.isNotEmpty)
      .join(' ');
}

String _normalizeTeam(String? team) =>
    team?.trim().toLowerCase().replaceAll(_standingsWhitespace, ' ') ?? '';

String? _nonEmpty(String? value) =>
    (value != null && value.trim().isNotEmpty) ? value : null;

int? _positive(int? value) => (value != null && value > 0) ? value : null;

double? _extractRatingFromPGN(String? pgn, bool isWhite) {
  if (pgn == null || pgn.isEmpty) return null;

  final patterns = isWhite
      ? _standingsWhiteEloPatterns
      : _standingsBlackEloPatterns;

  for (final pattern in patterns) {
    final match = pattern.firstMatch(pgn);
    if (match != null && match.group(1) != null) {
      final rating = double.tryParse(match.group(1)!);
      if (rating != null && rating > 0) {
        return rating;
      }
    }
  }
  return null;
}

double? _getPlayerRating(
  GamesTourModel game, {
  required PlayerCard playerCard,
  required bool isWhite,
}) {
  if (playerCard.rating > 0) {
    return playerCard.rating.toDouble();
  }

  final pgnRating = _extractRatingFromPGN(game.pgn, isWhite);
  if (pgnRating != null && pgnRating > 0) {
    return pgnRating;
  }

  return null;
}

double _calculateFideRatingChange(
  double playerRating,
  double opponentRating,
  GameStatus gameStatus,
  bool isWhite, {
  String? title,
  String? timeControl,
  int? fideK,
}) {
  double actualScore;

  switch (gameStatus) {
    case GameStatus.whiteWins:
      actualScore = isWhite ? 1.0 : 0.0;
      break;
    case GameStatus.blackWins:
      actualScore = isWhite ? 0.0 : 1.0;
      break;
    case GameStatus.draw:
      actualScore = 0.5;
      break;
    default:
      return 0.0;
  }

  return calculateFideRatingChange(
    playerRating: playerRating,
    opponentRating: opponentRating,
    actualScore: actualScore,
    kFactor:
        fideK ??
        scoreCardFallbackKFactorForSelectedRating(
          playerRating,
          title: title,
          timeControl: timeControl,
        ),
  );
}

/// One player's FIDE per-time-control K-factors, as stored in
/// `chess_players`. Source of truth for Elo change calculations.
class _FideEloRow {
  const _FideEloRow({this.standardK, this.rapidK, this.blitzK});

  final int? standardK;
  final int? rapidK;
  final int? blitzK;

  int? getK(String timeControl) {
    final tc = timeControl.toLowerCase();
    final raw = switch (tc) {
      'standard' || 'classical' => standardK,
      'rapid' => rapidK,
      'blitz' => blitzK,
      _ => standardK,
    };
    if (raw == null || raw <= 0) return null;
    return raw;
  }
}

class _PlayerGameRef {
  _PlayerGameRef({
    required this.key,
    required this.game,
    required this.playerCard,
    required this.isWhite,
  });

  final String key;
  final GamesTourModel game;
  final PlayerCard playerCard;
  final bool isWhite;
}

Iterable<_PlayerGameRef> _expandGameRefs(
  GamesTourModel game,
  _StandingsIdentities identities,
) {
  final whiteRef = _PlayerGameRef(
    key: identities.key(
      game.whitePlayer.name,
      game.whitePlayer.fideId,
      game.whitePlayer.team,
    ),
    game: game,
    playerCard: game.whitePlayer,
    isWhite: true,
  );

  final blackRef = _PlayerGameRef(
    key: identities.key(
      game.blackPlayer.name,
      game.blackPlayer.fideId,
      game.blackPlayer.team,
    ),
    game: game,
    playerCard: game.blackPlayer,
    isWhite: false,
  );

  return <_PlayerGameRef>[whiteRef, blackRef];
}
