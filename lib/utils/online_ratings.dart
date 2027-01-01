import 'dart:math' as math;

// The website's and the phone's lib/utils/online_ratings.dart are the same
// file; keep the two in step.

/// One game of an event, as far as its players' chess.com ratings need it.
class OnlineRatingGame {
  const OnlineRatingGame({
    required this.id,
    required this.roundId,
    required this.white,
    required this.black,
    this.order,
    this.whiteOnline,
    this.blackOnline,
    this.whitePoints,
    this.played = true,
  });

  final String id;
  final String roundId;

  /// Names of the players that stay the same in every round.
  final String white;
  final String black;

  /// When the round was played.
  final DateTime? order;

  /// The rating the game came with, or null.
  final int? whiteOnline;
  final int? blackOnline;

  /// Null until the game is over.
  final double? whitePoints;

  /// False for a result without a move: it changes no rating.
  final bool played;
}

/// A player's chess.com rating through one event.
class OnlineRatingRun {
  const OnlineRatingRun({required this.start, required this.now});

  final int start;
  final int now;

  int get change => now - start;

  @override
  bool operator ==(Object other) =>
      other is OnlineRatingRun && other.start == start && other.now == now;

  @override
  int get hashCode => Object.hash(start, now);
}

/// The chess.com ratings of an event's players: before every game, and what
/// each game changed.
class EventOnlineRatings {
  const EventOnlineRatings._(this._before, this._changes, this._runs);

  final Map<String, Map<String, int>> _before;
  final Map<String, Map<String, int>> _changes;
  final Map<String, OnlineRatingRun> _runs;

  /// The rating a player came into a game with; null when not known.
  int? ratingIn(String gameId, String player) => _before[gameId]?[player];

  /// What the game changed; null while it is played.
  int? changeIn(String gameId, String player) => _changes[gameId]?[player];

  OnlineRatingRun? runOf(String player) => _runs[player];
}

/// How far a rating may be from the one a player should have by now. One
/// blitz game moves an active account by 16 points at most.
const _plausible = 100;

/// What chess.com moves the rating of an active account by at most. With it a
/// player's rating is within 2 points of chess.com's after eleven rounds.
const _k = 16;

/// The chess.com ratings of an event, or null for an event without them.
///
/// Chess.com's feed quotes its own rating in every player's first game, also of
/// one who joins late, and in some events FIDE's after it (3+0 Thursday, 24
/// December 2026).
/// So a player's rating is carried from game to game by their results, and the
/// number of a game counts only where it can be the same rating.
EventOnlineRatings? eventOnlineRatings(Iterable<OnlineRatingGame> games) {
  final rounds = <String, List<OnlineRatingGame>>{};
  final orders = <String, DateTime>{};
  var known = 0;
  for (final game in games) {
    (rounds[game.roundId] ??= []).add(game);
    if (game.order case final order?
        when orders[game.roundId]?.isAfter(order) ?? true) {
      orders[game.roundId] = order;
    }
    if (game.whiteOnline != null || game.blackOnline != null) known++;
  }
  if (known == 0) return null;
  // A round nobody can place has not begun; it comes last.
  final last = DateTime.utc(9999);
  final ids =
      rounds.keys.toList()
        ..sort((a, b) => (orders[a] ?? last).compareTo(orders[b] ?? last));

  final current = <String, double>{};
  final start = <String, int>{};
  // The player's game before this one, whose change the next number tells.
  final previous = <String, String>{};
  final before = <String, Map<String, int>>{};
  final changes = <String, Map<String, int>>{};

  double? ratingOf(OnlineRatingGame game, String player, int? given) {
    final carried = current[player];
    if (carried == null) return given?.toDouble();
    if (given == null || (given - carried).abs() > _plausible) return carried;
    if (previous[player] case final gameId?) {
      changes[gameId]![player] = given - before[gameId]![player]!;
    }
    return given.toDouble();
  }

  for (final id in ids) {
    for (final game in rounds[id]!) {
      final white = ratingOf(game, game.white, game.whiteOnline);
      final black = ratingOf(game, game.black, game.blackOnline);
      final now =
          before[game.id] = {
            if (white != null) game.white: white.round(),
            if (black != null) game.black: black.round(),
          };
      for (final player in now.keys) {
        start.putIfAbsent(player, () => now[player]!);
      }
      if (white != null) current[game.white] = white;
      if (black != null) current[game.black] = black;
      final points = game.whitePoints;
      if (points == null || !game.played || white == null || black == null) {
        continue;
      }
      final expected = 1 / (1 + math.pow(10, (black - white) / 400));
      final change = _k * (points - expected);
      current[game.white] = white + change;
      current[game.black] = black - change;
      changes[game.id] = {
        game.white: (white + change).round() - white.round(),
        game.black: (black - change).round() - black.round(),
      };
      previous[game.white] = game.id;
      previous[game.black] = game.id;
    }
  }
  return EventOnlineRatings._(before, changes, {
    for (final MapEntry(key: player, value: rating) in start.entries)
      player: OnlineRatingRun(start: rating, now: current[player]!.round()),
  });
}
