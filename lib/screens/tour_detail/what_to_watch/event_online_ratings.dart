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

/// What the cards of a chess.com event away from its page have read of it.
///
/// A rating is carried from game to game, so it takes the whole event so far.
/// That is read once, after that only the rounds that were not over, and
/// nothing of an event without chess.com ratings.
class _EventResults {
  _EventResults(this._games, this._rounds, this._tourId);

  final GameRepository _games;
  final RoundRepository _rounds;
  final String _tourId;

  final _read = <String, WatchGame>{};

  /// The rounds whose games change no more.
  final _over = <String>{};

  /// When the event was last found to have no ratings. A list may show many of
  /// its rounds at once; a new round is minutes away.
  DateTime? _hadNone;
  Future<void> _tail = Future<void>.value();

  /// The ratings of the event, read far enough for [roundId].
  Future<EventOnlineRatings?> ratingsFor(String roundId) {
    // One after the other: the next may need nothing more.
    final ratings = _tail.then((_) async {
      if (!_read.values.any((game) => game.roundId == roundId)) await _more();
      return onlineRatingsOf(_read.values);
    });
    _tail = ratings.then((_) {}, onError: (_) {});
    return ratings;
  }

  Future<void> _more() async {
    if (_read.isEmpty) {
      if (_hadNone case final at?
          when DateTime.now().difference(at) < const Duration(minutes: 2)) {
        return;
      }
      if (!await _games.hasOnlineRatings(_tourId)) {
        _hadNone = DateTime.now();
        return;
      }
    }
    final rounds = await _rounds.getRoundsByTourId(_tourId);
    final games = await _games.getEventResults(
      _tourId,
      rounds: _over.isEmpty
          ? null
          : {
              for (final round in rounds) round.id,
              for (final game in _read.values) game.roundId,
            }.difference(_over),
    );
    final starts = {for (final round in rounds) round.id: round.startsAt};
    _read.removeWhere((_, game) => !_over.contains(game.roundId));
    for (final game in games) {
      if (watchGameOf(game, roundStart: starts[game.roundId])
          case final read?) {
        _read[read.id] = read;
      }
    }
    // A round is over when every game is and a later one has come.
    final open = {
      for (final game in _read.values)
        if (game.whitePoints == null) game.roundId,
    };
    final begun = {for (final game in _read.values) game.roundId};
    for (final id in begun.difference(open)) {
      final start = starts[id];
      if (start != null &&
          begun.any((later) => starts[later]?.isAfter(start) ?? false)) {
        _over.add(id);
      }
    }
  }
}

/// Kept for a while after the last card, so that scrolling or a look at
/// another tab does not read the event again.
final _eventResultsProvider = Provider.autoDispose
    .family<_EventResults, String>((ref, tourId) {
      final kept = ref.keepAlive();
      Timer? unused;
      ref
        ..onCancel(
          () => unused = Timer(const Duration(minutes: 30), kept.close),
        )
        ..onResume(() => unused?.cancel())
        ..onDispose(() => unused?.cancel());
      return _EventResults(
        ref.read(gameRepositoryProvider),
        ref.read(roundRepositoryProvider),
        tourId,
      );
    });

/// The chess.com ratings of a chess.com event for the games of one round shown
/// away from the event's page: on Home, among the Countrymen, on a board opened
/// from there. A game has the rating a player came into it with, so more is
/// read only for a round that began after the last read ([_EventResults]).
final eventRoundRatingsProvider = FutureProvider.autoDispose
    .family<EventOnlineRatings?, ({String tourId, String roundId})>((
      ref,
      key,
    ) async {
      try {
        return await ref
            .watch(_eventResultsProvider(key.tourId))
            .ratingsFor(key.roundId);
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
