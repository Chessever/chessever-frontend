import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/rankings/rankings_repository.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/gamebase/collections/collection_search_query.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/feed/logic/feed_pgn.dart';
import 'package:chessever2/screens/feed/news/feed_news.dart';
import 'package:chessever2/screens/for_you/discovery/data/discovery_repository.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What Discovery's tiles show today: each names a section by one real thing
/// in it, picked by rule from reads the section's own page already makes.

/// How long one pick stands before Discovery picks again.
const Duration kDiscoveryHubMaxAge = Duration(minutes: 15);

void Function() _hold(Ref<Object?> ref) {
  final link = ref.keepAlive();
  final expiry = Timer(kDiscoveryHubMaxAge, link.close);
  ref.onDispose(expiry.cancel);
  return () {
    expiry.cancel();
    link.close();
  };
}

// -------------------------------------------------------------------- news

/// The story the News tile leads with: the newest one about an event that is
/// on ChessEver, when it is no more than a day and a half behind the newest
/// story of all. Federation business and calendar notes lead only when no
/// such story is around.
FeedNews? leadStory(List<FeedNews> stories) {
  if (stories.isEmpty) return null;
  final sorted = [...stories]
    ..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
  final floor = sorted.first.publishedAt.subtract(const Duration(hours: 36));
  for (final story in sorted) {
    if (story.publishedAt.isBefore(floor)) break;
    if (story.groupBroadcastId?.isNotEmpty ?? false) return story;
  }
  return sorted.first;
}

/// The part of a headline after its event ("World Blitz 2026 Day 1: Niemann
/// Leads"), where the news itself is. A headline without one stays whole.
String storyHeadline(String title) {
  final cut = title.indexOf(': ');
  if (cut < 0) return title;
  final rest = title.substring(cut + 2).trim();
  return rest.length < 16 ? title : rest;
}

// -------------------------------------------------------------- most liked

/// The week's most liked game. A week that has only just begun has none, so
/// the week before stands in until the first like lands.
final discoveryLikedLeadProvider = FutureProvider.autoDispose<MostLikedEntry?>((
  ref,
) async {
  final now = DateTime.now();
  const week = MostLikedPeriod.week;
  final current = await ref.watch(
    mostLikedProvider(MostLikedQuery(week, now)).future,
  );
  if (current.entries.isNotEmpty) return current.entries.first;
  final last = await ref.watch(
    mostLikedProvider(
      MostLikedQuery(week, mostLikedShift(week, now, -1)),
    ).future,
  );
  return last.entries.firstOrNull;
});

// ------------------------------------------------------------- collections

/// The covers on the shelf, in the order the Collections page lists them.
final discoveryShelfProvider = FutureProvider.autoDispose<List<Collection>>((
  ref,
) async {
  final drop = _hold(ref);
  try {
    final page = await ref
        .watch(collectionsRepositoryProvider)
        .searchBooks(const CollectionSearchQuery(), 0);
    return page.items;
  } catch (_) {
    drop();
    rethrow;
  }
});

// ---------------------------------------------------------------- analysis

/// A mistake a saved report found, with the move it says was better.
typedef MissedMove = ({
  /// Index of the game in the list searched.
  int game,

  /// One-based half-move of the mistake, as report plies are counted.
  int ply,

  /// The position after the mistake.
  String fen,
  String playedUci,
  String bestUci,
  String bestSan,
  bool byWhite,
});

class DiscoveryMiss {
  const DiscoveryMiss(this.game, this.move);
  final GamesTourModel game;
  final MissedMove move;

  PlayerCard get player => move.byWhite ? game.whitePlayer : game.blackPlayer;
}

/// How many ranks a mistake and the better move may span for the tile's
/// close-up of the board to hold both.
const int _missRankSpan = 4;

/// The best mistake of each of [pgns] to show, and whether it reads at a
/// glance: such a one before one that does not, and among those the biggest
/// win thrown away. Only a mistake with a better move saved beside it counts:
/// the tile names that move.
List<(MissedMove, bool)> _missedMoves(List<String> pgns) {
  final out = <(MissedMove, bool)>[];
  for (final (index, pgn) in pgns.indexed) {
    (MissedMove, bool)? best;
    var worth = -1;
    try {
      for (final (miss, lost) in _missesOf(index, pgn)) {
        final reads = _readsAtAGlance(miss);
        final its = (reads ? 10000 : 0) + (lost ?? 0);
        if (its <= worth) continue;
        best = (miss, reads);
        worth = its;
      }
    } catch (_) {
      // An unreadable report is no reason to leave the tile empty.
    }
    if (best != null) out.add(best);
  }
  return out;
}

/// Whether the close-up reads at a glance: both moves near each other, and by
/// different pieces to different squares. The board shows the position after
/// the mistake, where the arrow of a better move would else leave an empty
/// square or end on the piece just moved.
bool _readsAtAGlance(MissedMove miss) {
  final played = miss.playedUci;
  final best = miss.bestUci;
  if (played.substring(0, 2) == best.substring(0, 2) ||
      played.substring(2, 4) == best.substring(2, 4)) {
    return false;
  }
  final ranks = [
    for (final rank in [played[3], best[1], best[3]]) int.parse(rank),
  ]..sort();
  return ranks.last - ranks.first <= _missRankSpan;
}

/// Blunder and missed win, as ChessEver reports write them, and the plain `??`.
const _missNags = {246, 243, 4};

/// Every mistake of the game with a better move saved, and for a win thrown
/// away how much it cost, in centipawns.
Iterable<(MissedMove, int?)> _missesOf(int index, String pgn) sync* {
  final game = PgnGame.parsePgn(pgn);
  Position position = PgnGame.startingPosition(game.headers);
  PgnNode<PgnNodeData> node = game.moves;
  int? before;
  var ply = 0;
  while (node.children.isNotEmpty) {
    final main = node.children.first;
    final played = position.parseSan(main.data.san);
    if (played == null) break;
    ply++;
    final after = position.playUnchecked(played);
    final eval = parseFlowEval(main.data.comments);
    final now = eval.mate == null
        ? eval.cp?.clamp(-1000, 1000)
        : (eval.mate! > 0 ? 1000 : -1000);
    final isMiss = main.data.nags?.any(_missNags.contains) ?? false;
    if (isMiss && node.children.length > 1) {
      final san = node.children[1].data.san;
      final best = position.parseSan(san);
      if (best is NormalMove && played is NormalMove && best != played) {
        final white = position.turn == Side.white;
        final had = white ? before : (before == null ? null : -before);
        final has = white ? now : (now == null ? null : -now);
        yield (
          (
            game: index,
            ply: ply,
            fen: after.fen,
            playedUci: played.uci,
            bestUci: best.uci,
            bestSan: san,
            byWhite: white,
          ),
          had != null && has != null && had >= 200 && has <= 100
              ? had - has
              : null,
        );
      }
    }
    before = now;
    position = after;
    node = main;
  }
}

/// The newest analyzed games of the world's best, strongest first. Asked for
/// by rating, since the newest reports of all are, late in the day, those of
/// whichever small open plays last. Analysis and Head to Head both pick from
/// this one read.
final discoveryTopGamesProvider =
    FutureProvider.autoDispose<List<GamesTourModel>>((ref) async {
      final drop = _hold(ref);
      try {
        final page = await ref
            .watch(discoveryRepositoryProvider)
            .fetchReportGamesPage(query: const ReportsQuery(ratingMin: 2600));
        return page.items
            .where((game) => game.pgn?.isNotEmpty ?? false)
            .toList()
          ..sort(
            (a, b) => (discoveryAverageRating(b) ?? 0).compareTo(
              discoveryAverageRating(a) ?? 0,
            ),
          );
      } catch (_) {
        drop();
        rethrow;
      }
    });

/// [games] with those of the two players Head to Head shows moved to the
/// end, so one pair does not fill the page.
List<GamesTourModel> _besidesMatchup(List<GamesTourModel> games) {
  final top = _recentMatchups(games).firstOrNull;
  if (top == null) return games;
  bool shown(GamesTourModel game) => [
    game.whitePlayer,
    game.blackPlayer,
  ].any((player) => top.a.holds(player) || top.b.holds(player));
  return [...games.where((g) => !shown(g)), ...games.where(shown)];
}

/// The mistake the Analysis tile shows, from the strongest games just
/// analyzed.
final discoveryMissProvider = FutureProvider.autoDispose<DiscoveryMiss?>((
  ref,
) async {
  final drop = _hold(ref);
  try {
    final games = _besidesMatchup(
      await ref.watch(discoveryTopGamesProvider.future),
    );
    final found = await compute(_missedMoves, [
      for (final game in games) game.pgn!,
    ]);
    // Of the ones that read at a glance, the strongest player's: a name the
    // reader knows.
    DiscoveryMiss? best;
    var bestReads = false;
    for (final (move, reads) in found) {
      final miss = DiscoveryMiss(games[move.game], move);
      if (best == null ||
          (reads && !bestReads) ||
          (reads == bestReads && miss.player.rating > best.player.rating)) {
        best = miss;
        bestReads = reads;
      }
    }
    return best;
  } catch (_) {
    drop();
    rethrow;
  }
});

// ------------------------------------------------------------ head to head

/// The matchup Discovery shows with its score, free for everyone.
@immutable
class DiscoveryMatchup {
  const DiscoveryMatchup({
    required this.pair,
    required this.aPoints,
    required this.bPoints,
    required this.games,
  });

  final VersusPair pair;
  final double aPoints;
  final double bPoints;
  final int games;

  Map<String, Object?> toJson() => {
    'a': _sideJson(pair.a),
    'b': _sideJson(pair.b),
    'aPoints': aPoints,
    'bPoints': bPoints,
    'games': games,
  };

  static DiscoveryMatchup? fromJson(Object? json) {
    if (json is! Map) return null;
    final a = _sideFrom(json['a']);
    final b = _sideFrom(json['b']);
    final aPoints = json['aPoints'];
    final bPoints = json['bPoints'];
    final games = json['games'];
    if (a == null ||
        b == null ||
        aPoints is! num ||
        bPoints is! num ||
        games is! int) {
      return null;
    }
    return DiscoveryMatchup(
      pair: VersusPair(a, b),
      aPoints: aPoints.toDouble(),
      bPoints: bPoints.toDouble(),
      games: games,
    );
  }

  static Map<String, Object?> _sideJson(VersusSide side) => {
    'fideId': side.fideId,
    'name': side.name,
    'title': side.title,
    'rating': side.rating,
    'federation': side.federation,
  };

  static VersusSide? _sideFrom(Object? json) => switch (json) {
    {'fideId': final int id, 'name': final String name} => VersusSide.player(
      fideId: id,
      name: name,
      title: json['title'] as String?,
      rating: json['rating'] as int?,
      federation: json['federation'] as String?,
    ),
    _ => null,
  };
}

/// Both players at least this strong: names a reader knows.
const int kDiscoveryMatchupMinRating = 2650;

/// Fewer meetings than this is not a rivalry yet.
const int kDiscoveryMatchupMinGames = 8;

/// Pairs that just played each other, strongest first. [not] is the game
/// another tile already shows.
List<VersusPair> _recentMatchups(
  Iterable<GamesTourModel> games, {
  GamesTourModel? not,
}) {
  final skipped = {not?.whitePlayer.fideId, not?.blackPlayer.fideId};
  final seen = <String>{};
  final out = <({VersusPair pair, int rating})>[];
  for (final game in games) {
    final w = game.whitePlayer;
    final b = game.blackPlayer;
    final wId = w.fideId;
    final bId = b.fideId;
    if (wId == null || bId == null || wId == bId) continue;
    if (w.pair != null || b.pair != null) continue;
    if (w.rating < kDiscoveryMatchupMinRating ||
        b.rating < kDiscoveryMatchupMinRating) {
      continue;
    }
    if (skipped.contains(wId) && skipped.contains(bId)) continue;
    // The higher rated stands on the left, whichever colour they had.
    final (first, second) = w.rating >= b.rating ? (w, b) : (b, w);
    if (!seen.add('${first.fideId}:${second.fideId}') ||
        seen.contains('${second.fideId}:${first.fideId}')) {
      continue;
    }
    out.add((
      pair: VersusPair(_sideOf(first), _sideOf(second)),
      rating: w.rating + b.rating,
    ));
  }
  out.sort((a, b) => b.rating.compareTo(a.rating));
  return [for (final item in out) item.pair];
}

VersusSide _sideOf(PlayerCard player) => VersusSide.player(
  fideId: player.fideId!,
  name: player.name,
  title: player.title.isEmpty ? null : player.title,
  rating: player.rating,
  federation: player.federation.isEmpty
      ? player.countryCode
      : player.federation,
);

const _carlsen = VersusSide.player(
  fideId: 1503014,
  name: 'Carlsen, Magnus',
  title: 'GM',
  federation: 'NOR',
);
const _nakamura = VersusSide.player(
  fideId: 2016192,
  name: 'Nakamura, Hikaru',
  title: 'GM',
  federation: 'USA',
);
const _caruana = VersusSide.player(
  fideId: 2020009,
  name: 'Caruana, Fabiano',
  title: 'GM',
  federation: 'USA',
);
const _nepomniachtchi = VersusSide.player(
  fideId: 4168119,
  name: 'Nepomniachtchi, Ian',
  title: 'GM',
  federation: 'RUS',
);
const _praggnanandhaa = VersusSide.player(
  fideId: 25059530,
  name: 'Praggnanandhaa, R',
  title: 'GM',
  federation: 'IND',
);
const _erigaisi = VersusSide.player(
  fideId: 35009192,
  name: 'Erigaisi, Arjun',
  title: 'GM',
  federation: 'IND',
);

/// For days when no two such players met: one lasting rivalry a day.
const _rivalries = [
  VersusPair(_carlsen, _nakamura),
  VersusPair(_carlsen, _caruana),
  VersusPair(_nakamura, _caruana),
  VersusPair(_carlsen, _nepomniachtchi),
  VersusPair(_praggnanandhaa, _erigaisi),
];

const _matchupKey = 'discovery_matchup_v1';
const _matchupMaxAge = Duration(hours: 12);

/// Where the day's matchup is kept between visits: a rivalry can hold
/// hundreds of games, so its score is counted once, not on every visit. The
/// seam tests override.
final discoveryMatchupCacheProvider =
    Provider<
      ({
        Future<String?> Function() read,
        Future<void> Function(String value) write,
      })
    >(
      (ref) => (
        read: () async => (await AppDatabase.instance.getCache(
          key: _matchupKey,
          maxAge: _matchupMaxAge,
        ))?.value,
        write: (value) =>
            AppDatabase.instance.setCache(key: _matchupKey, value: value),
      ),
    );

final discoveryMatchupProvider = FutureProvider.autoDispose<DiscoveryMatchup?>((
  ref,
) async {
  final drop = _hold(ref);
  final cache = ref.read(discoveryMatchupCacheProvider);
  try {
    final saved = await cache.read();
    final kept = saved == null
        ? null
        : DiscoveryMatchup.fromJson(jsonDecode(saved));
    if (kept != null) return kept;
  } catch (error) {
    talker.debug('[Discovery] matchup cache read failed: $error');
  }

  Future<T?> quiet<T>(Future<T> read) async {
    try {
      return await read;
    } catch (_) {
      return null;
    }
  }

  final liked = await quiet(
    ref.read(
      mostLikedProvider(
        MostLikedQuery(MostLikedPeriod.week, DateTime.now()),
      ).future,
    ),
  );
  final top = await quiet(ref.read(discoveryTopGamesProvider.future));
  final recent = _recentMatchups([
    ...?top,
    for (final entry in liked?.entries ?? const <MostLikedEntry>[]) entry.game,
  ], not: liked?.entries.firstOrNull?.game);
  final today = DateTime.now().toUtc();
  final day = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(2026)).inDays;
  Object? failure;
  for (final pair in [...recent.take(3), _rivalries[day % _rivalries.length]]) {
    try {
      final score = (await ref.watch(versusResultProvider(pair).future)).score;
      // The score its page opens with: Chess960 is left out there.
      final total = score.total.without(score.chess960);
      if (total.games < kDiscoveryMatchupMinGames) continue;
      final matchup = DiscoveryMatchup(
        pair: pair,
        aPoints: total.aPoints,
        bPoints: total.bPoints,
        games: total.games,
      );
      unawaited(
        cache.write(jsonEncode(matchup.toJson())).catchError((Object _) {}),
      );
      return matchup;
    } catch (error) {
      failure = error;
    }
  }
  drop();
  if (failure != null) throw failure;
  return null;
});

/// Starts every tile over, for pull-to-refresh and a return to the app after
/// a while. What is on screen stays until the new pick is in. The day's
/// matchup stands: its score is the same all day.
void refreshDiscoveryHub(WidgetRef ref) {
  ref.invalidate(discoveryShelfProvider);
  ref.invalidate(discoveryTopGamesProvider);
  ref.invalidate(discoveryMissProvider);
  ref.invalidate(feedNewsProvider);
  ref.invalidate(rankingsPodiumProvider);
}
