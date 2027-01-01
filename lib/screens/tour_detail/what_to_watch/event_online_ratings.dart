import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart'
    show isUnplayedGame;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_player_marks.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_games.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_provider.dart'
    show watchGameOf;
import 'package:chessever2/utils/online_ratings.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The chess.com ratings of a chess.com event, by tour id; null for every
/// other event and for one from before they were kept.
///
/// Only the event's own pages show them. Everything that leaves the event (a
/// profile, a favorite, a saved game) keeps the FIDE rating of the game.
final eventOnlineRatingsProvider = Provider.autoDispose
    .family<EventOnlineRatings?, String>((ref, tourId) {
      // A move changes no rating: only a result or a new game does.
      final change = ref.watch(
        gamesTourProvider(
          tourId,
        ).select((games) => _onlineRatingsMark(games.valueOrNull)),
      );
      if (change == null) return null;
      final starts = ref.watch(eventRoundStartsProvider(tourId));
      final games =
          ref.read(gamesTourProvider(tourId)).valueOrNull ?? const <Games>[];
      return onlineRatingsOf([
        for (final game in games)
          if (watchGameOf(game, roundStart: starts[game.roundId])
              case final read?)
            // A result read before its moves looks like a forfeit.
            switch (read.whitePoints) {
              final points? when !read.played => read.endedWith(
                points,
                played: !_isForfeit(game),
              ),
              _ => read,
            },
      ]);
    });

/// Changes with what the ratings are worked out from; null without any.
int? _onlineRatingsMark(List<Games>? games) {
  if (games == null || games.isEmpty || !isChessComGame(games.first.id)) {
    return null;
  }
  var mark = games.length;
  var rated = false;
  for (final game in games) {
    final players = game.players ?? const <Player>[];
    for (final player in players) {
      rated |= player.onlineRating != null;
      mark = Object.hash(mark, player.onlineRating);
    }
    mark = Object.hash(mark, game.id, game.status);
  }
  return rated ? mark : null;
}

bool _isForfeit(Games game) {
  try {
    return isUnplayedGame(GamesTourModel.fromGameIndex(game));
  } catch (_) {
    return false;
  }
}

/// Names [player] in [EventOnlineRatings].
String onlineRatingKey(PlayerCard player) =>
    watchPlayerKey(fideId: player.fideId, name: player.name);

/// The rating a card in an event's own lists shows beside [player]: FIDE's,
/// or in a chess.com event the chess.com rating they came into the game with
/// (0 when nobody knows it). Outside an event it is always FIDE's.
int watchCardRating(
  BuildContext context,
  WidgetRef ref,
  GamesTourModel game,
  PlayerCard player,
) => isChessComGame(game.gameId) && EventPlayerMarks.isAbove(context)
    ? _watchRating(ref, game, player)
    : player.rating;

/// The same on the opened board: only from the event's own page below it.
int watchOpenBoardRating(
  WidgetRef ref,
  GamesTourModel game,
  PlayerCard player,
) =>
    isChessComGame(game.gameId) &&
        ref.exists(eventOnlineRatingsProvider(game.tourId))
    ? _watchRating(ref, game, player)
    : player.rating;

int _watchRating(WidgetRef ref, GamesTourModel game, PlayerCard player) =>
    ref.watch(
      eventOnlineRatingsProvider(game.tourId).select(
        (online) => online == null
            ? player.rating
            : online.ratingIn(game.gameId, onlineRatingKey(player)) ?? 0,
      ),
    );
