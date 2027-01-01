import 'dart:async';

import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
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
/// Shown only. Everything that leaves the event (a profile, a favorite, a
/// saved game) keeps the FIDE rating of the game.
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

/// chess.com sends its ratings since this day: an older event has none.
final DateTime _firstOnlineRatings = DateTime.utc(2026, 12, 31);

/// Every game of a chess.com event with its players and result, read once for
/// what shows a few of its games.
final _eventResultsReadProvider = FutureProvider.autoDispose
    .family<List<WatchGame>, String>((ref, tourId) async {
      final kept = ref.keepAlive();
      final over = Timer(const Duration(minutes: 5), kept.close);
      ref.onDispose(over.cancel);
      try {
        final (games, rounds) = await (
          ref.read(gameRepositoryProvider).getEventResults(tourId),
          ref.read(roundRepositoryProvider).getRoundsByTourId(tourId),
        ).wait;
        final starts = {for (final round in rounds) round.id: round.startsAt};
        return [
          for (final game in games)
            ?watchGameOf(game, roundStart: starts[game.roundId]),
        ];
      } catch (_) {
        kept.close();
        rethrow;
      }
    });

/// The chess.com ratings of a chess.com event for the games of one round shown
/// away from the event's page: on Home, among the Countrymen, on a board opened
/// from there. A game has the rating a player came into it with, so the event
/// is read again only for a round that began after the last read.
final eventRoundRatingsProvider = FutureProvider.autoDispose
    .family<EventOnlineRatings?, ({String tourId, String roundId})>((
      ref,
      key,
    ) async {
      final read = _eventResultsReadProvider(key.tourId);
      try {
        final games = await ref.read(read.future);
        return onlineRatingsOf(
          games.any((game) => game.roundId == key.roundId)
              ? games
              : await ref.refresh(read.future),
        );
      } catch (_) {
        // A phone loses its connection for a moment: ask again while shown.
        final retry = Timer(const Duration(seconds: 30), ref.invalidateSelf);
        ref.onDispose(retry.cancel);
        rethrow;
      }
    });

/// The rating beside [player] on a card or board of [game] shown in [view]:
/// FIDE's, or for a game of a chess.com event the chess.com rating they came
/// into it with (0 when nobody knows it). A card and the board it opens have
/// the same [view], so they agree.
///
/// A person's own pages and a reader's own collections keep FIDE.
int watchShownRating(
  BuildContext context,
  WidgetRef ref,
  GamesTourModel game,
  PlayerCard player, {
  required ChessboardView? view,
}) {
  if (!isChessComGame(game.gameId) ||
      game.source != GameSource.supabase ||
      game.tourId.isEmpty) {
    return player.rating;
  }
  final key = onlineRatingKey(player);
  // A game paired after the event was read has the player's last rating.
  int? ratingOf(EventOnlineRatings? online) => online == null
      ? null
      : online.ratingIn(game.gameId, key) ?? online.runOf(key)?.now ?? 0;

  final page = eventOnlineRatingsProvider(game.tourId);
  if (EventPlayerMarks.isAbove(context)) {
    return ref.watch(page.select(ratingOf)) ?? player.rating;
  }
  final shows = switch (view) {
    ChessboardView.tour ||
    ChessboardView.forYou ||
    ChessboardView.countryman ||
    ChessboardView.smartEvent => true,
    ChessboardView.favScorecard ||
    ChessboardView.playerProfile ||
    ChessboardView.favorites ||
    ChessboardView.myRepertoire ||
    null => false,
  };
  if (!shows || (game.lastMoveTime?.isBefore(_firstOnlineRatings) ?? false)) {
    return player.rating;
  }
  // A board opened from the event has its page below it. Home must not watch
  // that page: it would keep the whole event loading after it is closed.
  final below = view == ChessboardView.tour && ref.exists(page)
      ? ref.watch(page.select(ratingOf))
      : null;
  final round = (tourId: game.tourId, roundId: game.roundId);
  return below ??
      ref.watch(
        eventRoundRatingsProvider(
          round,
        ).select((online) => ratingOf(online.valueOrNull)),
      ) ??
      player.rating;
}
