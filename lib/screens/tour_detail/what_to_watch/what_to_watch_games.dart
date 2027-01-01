import 'dart:math' show max;

import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/online_ratings.dart';

// The rules behind the filters, as chessever.com has them
// (`lib/desktop/events/what_to_watch_games.dart` in chessever_frontend_desktop):
// a rule changed in one changes in both, or the two name different boards.

/// One player of a [WatchGame].
class WatchSide {
  WatchSide({
    required this.name,
    this.fideId = 0,
    this.rating = 0,
    this.federation = '',
    this.onlineRating,
  });

  final String name;
  final int fideId;
  final int rating;

  /// The chess.com rating the game came with.
  final int? onlineRating;
  final String federation;

  /// Names the player across the rounds of one event. Kept, because every
  /// filter asks for it over all the games of the event.
  late final String key = watchPlayerKey(fideId: fideId, name: name);
}

String watchPlayerKey({required int? fideId, required String name}) =>
    fideId != null && fideId > 0
    ? 'fide:$fideId'
    : 'name:${name.trim().toLowerCase()}';

/// What the filters read from one game of an event, in any round.
class WatchGame {
  const WatchGame({
    required this.id,
    required this.roundId,
    required this.white,
    required this.black,
    this.roundStart,
    this.whitePoints,
    this.played = true,
    this.lastMoveAt,
  });

  final String id;
  final String roundId;
  final DateTime? roundStart;
  final WatchSide white;
  final WatchSide black;

  /// Null until the game is over.
  final double? whitePoints;

  /// False for a result without a move, such as a forfeit.
  final bool played;
  final DateTime? lastMoveAt;

  /// This game once it is over, for a list read while it was being played.
  WatchGame endedWith(double whitePoints, {bool played = true}) => WatchGame(
    id: id,
    roundId: roundId,
    roundStart: roundStart,
    white: white,
    black: black,
    whitePoints: whitePoints,
    played: played,
    lastMoveAt: lastMoveAt,
  );

  double? pointsOf(WatchSide side) => switch (whitePoints) {
    null => null,
    final points => identical(side, white) ? points : 1 - points,
  };

  WatchSide opponentOf(WatchSide side) =>
      identical(side, white) ? black : white;
}

/// [games] with the results of games whose moves this page has not read.
///
/// While a round is played the page reads its results again, not its moves. A
/// game loaded as a pairing therefore ends without a move, like a forfeit. It
/// was played when it is one of [waited], the games seen here before their
/// result, or when the page has no move of the whole round: then it read the
/// round before the start. Among games with moves it is a forfeit.
List<WatchGame> withResultsBeforeMoves(
  List<WatchGame> games, {
  Set<String> waited = const {},
  required DateTime now,
}) {
  final readWithMoves = {
    for (final game in games)
      if (game.played) game.roundId,
  };
  return [
    for (final game in games)
      if (game.whitePoints case final points?
          when !game.played &&
              !(game.roundStart?.isAfter(now) ?? false) &&
              (waited.contains(game.id) ||
                  !readWithMoves.contains(game.roundId)))
        game.endedWith(points)
      else
        game,
  ];
}

/// What a reader brings to the filters.
class WatchReader {
  const WatchReader({this.favorites = const {}, this.country = ''});

  /// [watchPlayerKey] of every player followed.
  final Set<String> favorites;

  /// The reader's country as an ISO2 code, empty when unknown.
  final String country;
}

/// The rounds of [games] in the order they are played.
///
/// An event added after it was played may have start times for some rounds
/// only: such a round is placed by its first last move. One that nobody has
/// played yet comes last. Nothing when a played round has neither.
List<List<WatchGame>> _roundsInOrder(Iterable<WatchGame> games) {
  final rounds = <String, List<WatchGame>>{};
  final starts = <String, DateTime>{};
  final moves = <String, DateTime>{};
  for (final game in games) {
    (rounds[game.roundId] ??= []).add(game);
    if (game.roundStart case final start?) starts[game.roundId] = start;
    if (game.lastMoveAt case final move?
        when moves[game.roundId]?.isAfter(move) ?? true) {
      moves[game.roundId] = move;
    }
  }
  final notPlayed = <List<WatchGame>>[];
  for (final id in [
    for (final id in rounds.keys)
      if (!starts.containsKey(id)) id,
  ]) {
    if (moves[id] case final move?) {
      starts[id] = move;
    } else if (rounds[id]!.every((game) => game.whitePoints == null)) {
      notPlayed.add(rounds.remove(id)!);
    } else {
      return const [];
    }
  }
  final ids = rounds.keys.toList()
    ..sort((a, b) => starts[a]!.compareTo(starts[b]!));
  return [for (final id in ids) rounds[id]!, ...notPlayed];
}

const _onFireGames = 4;

/// The chess.com ratings of a chess.com event; null without them, and for any
/// other event.
EventOnlineRatings? onlineRatingsOf(Iterable<WatchGame> games) =>
    isChessComEvent(games)
    ? eventOnlineRatings([
        for (final game in games)
          OnlineRatingGame(
            id: game.id,
            roundId: game.roundId,
            order: game.roundStart ?? game.lastMoveAt,
            white: game.white.key,
            black: game.black.key,
            whiteOnline: game.white.onlineRating,
            blackOnline: game.black.onlineRating,
            whitePoints: game.whitePoints,
            played: game.played,
          ),
      ])
    : null;

/// Whether a game was read from chess.com itself.
bool isChessComGame(String gameId) => gameId.startsWith('chess.com:');

/// Whether an event is chess.com's own: every board of it is here, and its
/// flames are measured by [playersOnFire]'s best ratings.
bool isChessComEvent(Iterable<WatchGame> games) =>
    games.isNotEmpty && games.every((game) => isChessComGame(game.id));

/// The linear performance chessever.com counts with. The scorecard's own
/// number (FIDE's table) differs by some points, and with it the flames of the
/// two apps would differ.
int _performance({
  required double score,
  required int games,
  required int opponentRatingSum,
}) {
  final share = score / games;
  final above = share >= 1
      ? 800
      : share <= 0
      ? -800
      : 400 * (2 * share - 1);
  final average = opponentRatingSum / games;
  // Halves go up, as on the website.
  return (average + above + .5).floor();
}

/// One player's event up to the round being read. Only results against a rated
/// opponent count.
class _Run {
  int appearances = 0;
  int rated = 0;
  double score = 0;
  int opponentRatingSum = 0;
}

/// The players far above their rating in the event, as it stood in each round:
/// the round's own result counts as soon as there is one. Game id to the keys
/// of its players on fire, with the points each is above their rating.
///
/// A performance needs every game. A broadcast of the top boards loses the
/// games a player had lower down, so a player counts only with a game in every
/// round so far. Where nearly everybody has that, all boards were broadcast,
/// and one game missing is a bye. A chess.com event always has all boards, and
/// people join late, sit out rounds and leave: there no missing game counts.
///
/// Those players often have an old blitz rating, far below what they are: the
/// same boy is 1842 in blitz and 2400 in classical. So a chess.com event is
/// measured by its chess.com ratings, each player's as they came into it.
/// Events from before those were kept take the highest of everybody's FIDE
/// ratings, [bestRatings] by FIDE id. Null while they are not read: then
/// nobody there is on fire.
Map<String, Map<String, int>> playersOnFire(
  Iterable<WatchGame> games, {
  Map<int, int>? bestRatings,
}) {
  final isChessCom = isChessComEvent(games);
  final online = onlineRatingsOf(games);
  if (isChessCom && online == null && bestRatings == null) return const {};
  int ratingOf(WatchSide side) => online != null
      ? online.runOf(side.key)?.start ?? 0
      : isChessCom
      ? max(side.rating, bestRatings![side.fideId] ?? 0)
      : side.rating;
  int ratingAt(WatchGame game, WatchSide side) =>
      online == null ? ratingOf(side) : online.ratingIn(game.id, side.key) ?? 0;
  final rounds = _roundsInOrder(games);
  if (rounds.length < _onFireGames) return const {};

  final appearances = <String, int>{};
  for (final round in rounds) {
    for (final game in round) {
      for (final side in [game.white, game.black]) {
        appearances[side.key] = (appearances[side.key] ?? 0) + 1;
      }
    }
  }
  final everyRound = appearances.values
      .where((count) => count >= rounds.length)
      .length;
  final missingAllowed = isChessCom
      ? rounds.length
      : everyRound >= appearances.length * 0.9
      ? 1
      : 0;

  final runs = <String, _Run>{};
  final onFire = <String, Map<String, int>>{};
  for (final (index, round) in rounds.indexed) {
    for (final game in round) {
      for (final side in [game.white, game.black]) {
        final run = runs[side.key] ??= _Run();
        run.appearances++;
        final points = game.pointsOf(side);
        final rating = ratingOf(side);
        final opponentRating = ratingAt(game, game.opponentOf(side));
        if (points != null && game.played && opponentRating > 0) {
          run
            ..rated += 1
            ..score += points
            ..opponentRatingSum += opponentRating;
        }
        if (rating <= 0 ||
            run.rated < _onFireGames ||
            run.appearances < index + 1 - missingAllowed ||
            run.score * 2 < run.rated) {
          continue;
        }
        final above =
            _performance(
              score: run.score,
              games: run.rated,
              opponentRatingSum: run.opponentRatingSum,
            ) -
            rating;
        if (above >= onFireMargin) (onFire[game.id] ??= {})[side.key] = above;
      }
    }
  }
  return onFire;
}

/// The players who wear a shield, by FIDE id, with how many games they have not
/// lost. [shields] are the runs checked against FIDE, over all events. They
/// take in a loss a little later, so one in this event counts here at once.
Map<int, int> unbeatenPlayers(
  Iterable<WatchGame> games,
  Map<int, int> shields,
) {
  if (shields.isEmpty) return const {};
  final sinceLoss = <int, int>{};
  // A round without a start time has no place in the order.
  final placed = games.where((game) => game.roundStart != null);
  for (final round in _roundsInOrder(placed)) {
    for (final game in round) {
      if (!game.played) continue;
      for (final side in [game.white, game.black]) {
        final id = side.fideId;
        final points = game.pointsOf(side);
        if (points == null || !shields.containsKey(id)) continue;
        if (points == 0) {
          sinceLoss[id] = 0;
        } else if (sinceLoss[id] case final count?) {
          sinceLoss[id] = count + 1;
        }
      }
    }
  }
  return {
    for (final MapEntry(key: id, value: count) in shields.entries)
      if ((sinceLoss[id] ?? count) >= unbeatenRun) id: sinceLoss[id] ?? count,
  };
}

/// The games of every filter that is about who plays or how a game ended,
/// whether or not the round is still on.
///
/// A filter whose games are [known] keeps them: following a player changes
/// nothing about the upsets.
Map<WatchFilter, Set<String>> watchMatchesOfGames(
  Iterable<WatchGame> games, {
  required WatchReader reader,
  required Map<String, Map<String, int>> onFire,
  required Map<int, int> unbeaten,
  Map<WatchFilter, Set<String>> known = const {},
}) {
  final country = reader.country.toUpperCase();
  final home = <String, bool>{};
  bool isCountryman(WatchSide side) => home[side.federation] ??=
      CountryUtils.toIso2Code(side.federation).toUpperCase() == country;
  // Only a player followed without a FIDE id is known by name.
  final followsNames = reader.favorites.any((key) => key.startsWith('name:'));
  bool isFavorite(WatchSide side) =>
      reader.favorites.contains(side.key) ||
      (followsNames &&
          side.fideId > 0 &&
          reader.favorites.contains(
            watchPlayerKey(fideId: 0, name: side.name),
          ));
  final readsUpsets = !known.containsKey(WatchFilter.upsets);
  final online = readsUpsets ? onlineRatingsOf(games) : null;
  int ratingOf(WatchGame game, WatchSide side) =>
      online == null ? side.rating : online.ratingIn(game.id, side.key) ?? 0;
  bool isUpset(WatchGame game, WatchSide side) {
    if (game.pointsOf(side) != 1) return false;
    final rating = ratingOf(game, side);
    return rating > 0 &&
        ratingOf(game, game.opponentOf(side)) - rating >= upsetRatingGap;
  }

  // As the cards wear the shield: not in a game the player lost.
  bool isUnbeaten(WatchGame game, WatchSide side) =>
      unbeaten.containsKey(side.fideId) &&
      !(game.played && game.pointsOf(side) == 0);

  final favorites = known[WatchFilter.favorites] ?? <String>{};
  final countrymen = known[WatchFilter.countrymen] ?? <String>{};
  final upsets = known[WatchFilter.upsets] ?? <String>{};
  final unbeatenGames = known[WatchFilter.unbeaten] ?? <String>{};
  final readsFavorites =
      !known.containsKey(WatchFilter.favorites) && reader.favorites.isNotEmpty;
  final readsCountrymen =
      !known.containsKey(WatchFilter.countrymen) && country.isNotEmpty;
  final readsUnbeaten =
      !known.containsKey(WatchFilter.unbeaten) && unbeaten.isNotEmpty;
  if (readsFavorites || readsCountrymen || readsUpsets || readsUnbeaten) {
    for (final game in games) {
      final WatchGame(:id, :white, :black) = game;
      if (readsFavorites && (isFavorite(white) || isFavorite(black))) {
        favorites.add(id);
      }
      if (readsCountrymen && (isCountryman(white) || isCountryman(black))) {
        countrymen.add(id);
      }
      if (readsUpsets &&
          game.played &&
          (isUpset(game, white) || isUpset(game, black))) {
        upsets.add(id);
      }
      if (readsUnbeaten &&
          (isUnbeaten(game, white) || isUnbeaten(game, black))) {
        unbeatenGames.add(id);
      }
    }
  }
  return {
    WatchFilter.favorites: favorites,
    WatchFilter.countrymen: countrymen,
    WatchFilter.onFire: known[WatchFilter.onFire] ?? onFire.keys.toSet(),
    WatchFilter.upsets: upsets,
    WatchFilter.unbeaten: unbeatenGames,
  };
}
