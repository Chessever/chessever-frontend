import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_games.dart';
import 'package:flutter/widgets.dart';

/// Why a player wears a flame or a shield, with the player's own numbers.
@immutable
class PlayerForm {
  const PlayerForm({
    this.pointsAboveRating,
    this.unbeatenGames,
    required this.pool,
    this.byBestRating = false,
  });

  /// How far the player performs above their rating in the event; null when
  /// not on fire.
  final int? pointsAboveRating;

  /// Games in a row without a loss over all events; null without a long run.
  final int? unbeatenGames;

  /// `standard`, `rapid` or `blitz`: the games [unbeatenGames] counts.
  final String pool;

  /// [pointsAboveRating] is over the highest of their FIDE ratings, not over
  /// the one beside the name.
  final bool byBestRating;

  /// Null for a player without a mark. [onFire] and [unbeaten] are as
  /// `playersOnFire` and `unbeatenPlayers` give them, [online] when the flames
  /// are measured by chess.com ratings, the ones beside the names.
  static PlayerForm? of({
    required Map<String, Map<String, int>> onFire,
    required Map<int, int> unbeaten,
    required String pool,
    required String gameId,
    int? fideId,
    required String name,
    bool online = false,
  }) {
    final points = onFire[gameId]?[watchPlayerKey(fideId: fideId, name: name)];
    final games = unbeaten[fideId];
    if (points == null && games == null) return null;
    return PlayerForm(
      pointsAboveRating: points,
      unbeatenGames: games,
      pool: pool,
      byBestRating: !online && isChessComGame(gameId),
    );
  }

  String get meaning => [
    if (pointsAboveRating case final points?)
      'On fire: performing $points points above their '
          '${byBestRating ? 'best FIDE rating' : 'rating'} in this event',
    if (unbeatenGames case final games?)
      'Unbeaten: no loss in their last $games '
          '${pool == 'standard' ? 'classical' : pool} games, in all events',
  ].join('\n');

  @override
  bool operator ==(Object other) =>
      other is PlayerForm &&
      other.pointsAboveRating == pointsAboveRating &&
      other.unbeatenGames == unbeatenGames &&
      other.pool == pool &&
      other.byBestRating == byBestRating;

  @override
  int get hashCode =>
      Object.hash(pointsAboveRating, unbeatenGames, pool, byBestRating);
}

/// Tells the board cards below it which players are on fire or unbeaten.
///
/// A theme of its own kind, so the long-press menu, which lifts a card onto
/// another route, takes it along and the lifted card keeps its marks.
class EventPlayerMarks extends InheritedTheme {
  const EventPlayerMarks({
    super.key,
    required this.onFire,
    required this.unbeaten,
    required this.pool,
    this.online = false,
    required super.child,
  });

  /// As `playersOnFire` gives it.
  final Map<String, Map<String, int>> onFire;

  /// As `unbeatenPlayers` gives it.
  final Map<int, int> unbeaten;
  final String pool;

  /// See [PlayerForm.of].
  final bool online;

  /// Whether [context] is in an event's own Games list.
  static bool isAbove(BuildContext context) =>
      context.getInheritedWidgetOfExactType<EventPlayerMarks>() != null;

  /// Null for a player without a mark, and outside an event's Games list. A
  /// card knows that its own game is [lost] before the results of the event
  /// are read again.
  static PlayerForm? formOf(
    BuildContext context, {
    required String gameId,
    int? fideId,
    required String name,
    required bool lost,
  }) {
    final marks = context
        .dependOnInheritedWidgetOfExactType<EventPlayerMarks>();
    if (marks == null) return null;
    return PlayerForm.of(
      onFire: marks.onFire,
      unbeaten: lost ? const {} : marks.unbeaten,
      pool: marks.pool,
      gameId: gameId,
      fideId: fideId,
      name: name,
      online: marks.online,
    );
  }

  @override
  Widget wrap(BuildContext context, Widget child) => EventPlayerMarks(
    onFire: onFire,
    unbeaten: unbeaten,
    pool: pool,
    online: online,
    child: child,
  );

  @override
  bool updateShouldNotify(EventPlayerMarks oldWidget) =>
      !identical(onFire, oldWidget.onFire) ||
      !identical(unbeaten, oldWidget.unbeaten) ||
      pool != oldWidget.pool ||
      online != oldWidget.online;
}
