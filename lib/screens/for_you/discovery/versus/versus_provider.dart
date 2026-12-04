import 'package:chessever2/screens/player_profile/utils/gamebase_player_game_preview.dart';
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart'
    show hydrateGamebaseCardPosition;
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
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

enum MissingCountrySource { archive, broadcasts }

/// The score covers the full matchup, including country archive pages still to load.
class VersusResult {
  VersusResult.broadcast(
    VersusPair pair,
    List<GamesTourModel> broadcasts, {
    this.relayAliases = const {},
    this.missingCountrySource,
  }) : games = List.unmodifiable(broadcasts),
       score = VersusScore.of(pair, broadcasts),
       _archive = null,
       filteredScore = null,
       hasMore = false;

  VersusResult.archive(List<VersusArchiveGame> archive)
    : missingCountrySource = null,
      relayAliases = const {},
      games = List.unmodifiable(archive.map((game) => game.card)),
      score = versusScoreOfArchive(archive),
      _archive = archive,
      filteredScore = null,
      hasMore = false;

  VersusResult.country({
    required this.score,
    required this.filteredScore,
    required this.games,
    required this.hasMore,
    this.missingCountrySource,
  }) : _archive = null,
       relayAliases = const {};

  final MissingCountrySource? missingCountrySource;
  final VersusScore? filteredScore;
  final Map<String, String> relayAliases;
  final bool hasMore;
  final List<GamesTourModel> games;
  final VersusScore score;
  final List<VersusArchiveGame>? _archive;

  ({VersusScore score, List<GamesTourModel> games}) narrowed(
    VersusPair pair,
    VersusNarrowing narrowing,
  ) {
    if (filteredScore case final filtered?) {
      return (score: filtered, games: games);
    }
    if (narrowing.isNone) return (score: score, games: games);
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
  final players = pair.a.kind == VersusKind.players;
  final games = <GamesTourModel>[];
  final seen = <String>{};
  final aliases = <String, String>{};
  // Historic replays can carry modern flags. The dated archive is the source
  // for these games even when a caller is using the broadcast fallback.
  final historicThrough = DateTime.now().toUtc().year - 30;
  var offset = 0;
  do {
    final page = await repo.getHeadToHeadGamesPage(
      fideIds: players ? [pair.a.fideId!, pair.b.fideId!] : null,
      federations: players ? null : [pair.a.id, pair.b.id],
      limit: _pageSize,
      offset: offset,
    );
    for (final row in page.games) {
      if (!seen.add(row.id)) continue;
      try {
        final game = GamesTourModel.fromGameIndex(row);
        if (!players) {
          // game_day can be the relay's last update, decades after a replay.
          final played = game.dateStart;
          if (played == null || played.year <= historicThrough) continue;
        }
        if (pair.a.holds(game.whitePlayer) && pair.b.holds(game.blackPlayer) ||
            pair.b.holds(game.whitePlayer) && pair.a.holds(game.blackPlayer)) {
          games.add(game);
          final alias = row.lichessId;
          if (!players &&
              alias != null &&
              alias.isNotEmpty &&
              alias != row.id) {
            aliases[row.id] = alias;
          }
        }
      } catch (_) {
        // A row with no readable players is no head-to-head game.
      }
    }
    offset += page.rawFetched;
    if (page.rawFetched < _pageSize) break;
  } while (true);
  return VersusResult.broadcast(pair, games, relayAliases: aliases);
}

final versusCountryBroadcastProvider = FutureProvider.autoDispose
    .family<VersusResult, VersusPair>(_broadcastGames);

final versusResultProvider = AsyncNotifierProvider.autoDispose
    .family<VersusResultNotifier, VersusResult, VersusPair>(
      VersusResultNotifier.new,
    );

class VersusResultNotifier
    extends AutoDisposeFamilyAsyncNotifier<VersusResult, VersusPair> {
  Map<String, dynamic>? _cursor;
  final _archiveCards = <String, GamesTourModel>{};
  final _partialDateOrder = <String, DateTime>{};
  List<GamesTourModel> _broadcastCards = [];
  Map<String, dynamic> _request = {};
  int _generation = 0;
  bool _paging = false;
  MissingCountrySource? _missingCountrySource;

  @override
  Future<VersusResult> build(VersusPair pair) async {
    final generation = ++_generation;
    ref.onDispose(() {
      _generation++;
    });
    _paging = false;
    if (pair.a.kind == VersusKind.countries) {
      final query = ref.watch(versusQueryProvider);
      final filter = ref.watch(versusFilterProvider);
      final repo = ref.read(gamebaseRepositoryProvider);
      final relayFuture = ref.watch(
        versusCountryBroadcastProvider(pair).future,
      );
      final relay = await AsyncValue.guard(() => relayFuture);
      final broadcasts =
          relay.valueOrNull ?? VersusResult.broadcast(pair, const []);
      if (generation != _generation) return broadcasts;
      final request = <String, dynamic>{
        'includeReviewedScores': true,
        'sideA': pair.a.id,
        'sideB': pair.b.id,
        'broadcastIds': {
          for (final game in broadcasts.games) game.gameId,
          ...broadcasts.relayAliases.values,
        }.toList(),
        if (query.isNotEmpty) 'query': query,
        if (filter.color != GameColorFilter.all) 'color': filter.color.name,
        if (filter.timeControl != GameTimeControlFilter.all)
          'pool': filter.timeControl == GameTimeControlFilter.classical
              ? 'standard'
              : filter.timeControl.name,
        if (filter.result != GameResultFilter.all)
          'result': switch (filter.result) {
            GameResultFilter.whiteWins => 'W',
            GameResultFilter.blackWins => 'B',
            _ => 'D',
          },
        if (filter.online != GameOnlineFilter.all)
          'online': filter.online == GameOnlineFilter.online,
        if (filter.minYear != GameFilter.defaultMinYear)
          'minYear': filter.minYear,
        if (filter.maxYear != DateTime.now().year) 'maxYear': filter.maxYear,
        if (!filter.eco.isAll) 'eco': filter.eco.exactEcoCodes,
      };
      final response = await AsyncValue.guard(
        () => repo.getFederationGames(request),
      );
      if (response.hasError && !relay.hasError) {
        // Includes older servers that only understand the original search resources.
        return VersusResult.broadcast(
          pair,
          broadcasts.games,
          missingCountrySource: MissingCountrySource.archive,
        );
      }
      final page = response.requireValue;
      if (generation != _generation) return broadcasts;
      final covered = (page['coveredBroadcastIds'] as List)
          .cast<String>()
          .toSet();
      // Apply the archive's federation membership boundary to relay-only games too.
      final since = DateTime.tryParse(page['eligibleSince'] as String? ?? '');
      final live = VersusResult.broadcast(pair, [
        for (final game in broadcasts.games)
          if ((since == null || !(_gameDate(game)?.isBefore(since) ?? false)) &&
              !covered.contains(game.gameId) &&
              !covered.contains(broadcasts.relayAliases[game.gameId]))
            game,
      ]);
      final shown = live.narrowed(
        pair,
        VersusNarrowing(filter: filter, query: query),
      );
      final overall = addCountryArchiveScore(
        live.score,
        pair.a.id,
        page['overall'] as List,
      );
      final filtered = addCountryArchiveScore(
        shown.score,
        pair.a.id,
        page['tally'] as List,
      );
      _missingCountrySource = relay.hasError
          ? MissingCountrySource.broadcasts
          : null;
      _cursor = null;
      _request = Map.of(request)..remove('broadcastIds');
      _archiveCards.clear();
      _partialDateOrder.clear();
      _broadcastCards = shown.games;
      return _append(page, overall, filtered);
    }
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
  }

  Future<void> loadMore() async {
    final cursor = _cursor;
    final previous = state.valueOrNull;
    if (_paging || cursor == null || previous == null || !previous.hasMore) {
      return;
    }
    final generation = _generation;
    _paging = true;
    try {
      final page = await ref
          .read(gamebaseRepositoryProvider)
          .getFederationGames({..._request, 'after': cursor});
      if (generation == _generation) {
        state = AsyncData(
          _append(page, previous.score, previous.filteredScore!),
        );
      }
    } finally {
      if (generation == _generation) _paging = false;
    }
  }

  VersusResult _append(
    Map<String, dynamic> page,
    VersusScore overall,
    VersusScore filtered,
  ) {
    final rows = (page['data'] as List).cast<Map<String, dynamic>>();
    final next = page['next'] as Map<String, dynamic>?;
    if (next != null &&
        (rows.isEmpty ||
            next['id'] != rows.last['id'] ||
            next['day'] != (rows.last['sortDay'] ?? rows.last['date']) ||
            next['id'] == _cursor?['id'])) {
      throw const FormatException('Invalid federation archive cursor');
    }
    for (final row in rows) {
      final card = gamebasePlayerGamePreview(row, source: GameSource.gamebase);
      final reviewed = row['reviewedPgn'] as String?;
      _archiveCards[card.gameId] = reviewed == null
          ? card
          : hydrateGamebaseCardPosition(card, reviewed);
      if (row['date'] == null && row['sortDay'] is String) {
        _partialDateOrder[card.gameId] = DateTime.parse(
          row['sortDay'] as String,
        );
      }
    }
    _cursor = next;
    // Both feeds have delivered every card above this (date, ID) boundary.
    final cutoff = next == null ? null : DateTime.parse(next['day'] as String);
    final cards = [
      ..._archiveCards.values,
      for (final game in _broadcastCards)
        if (cutoff == null ||
            _beforeCursor(game, cutoff, next!['id'] as String))
          game,
    ];
    cards.sort((a, b) {
      final date = (_gameDate(b)?.millisecondsSinceEpoch ?? 0).compareTo(
        _gameDate(a)?.millisecondsSinceEpoch ?? 0,
      );
      return date != 0 ? date : b.gameId.compareTo(a.gameId);
    });
    return VersusResult.country(
      score: overall,
      filteredScore: filtered,
      games: List.unmodifiable(cards),
      hasMore: next != null,
      missingCountrySource: _missingCountrySource,
    );
  }

  bool _beforeCursor(GamesTourModel game, DateTime day, String id) {
    final date = _gameDate(game);
    if (date == null) return false;
    return date.isAfter(day) ||
        (date.isAtSameMomentAs(day) && game.gameId.compareTo(id) >= 0);
  }

  DateTime? _gameDate(GamesTourModel g) =>
      g.dateStart ?? g.gameDay ?? g.lastMoveTime ?? _partialDateOrder[g.gameId];
}

/// The Head to Head search's words, while the search is open.
final versusQueryProvider = StateProvider.autoDispose<String>((ref) => '');

/// The Head to Head filter sheet's choices, for both tabs, reset once the
/// page is left.
final versusFilterProvider = StateProvider.autoDispose<GameFilter>(
  (ref) => GameFilter(),
);
