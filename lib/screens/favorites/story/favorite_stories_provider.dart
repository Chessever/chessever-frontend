import 'dart:async';

import 'package:chessever2/providers/live_game_ids_provider.dart';
import 'package:chessever2/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';
import 'package:chessever2/repository/supabase/tour/tour_repository.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/favorites/favorite_players_provider.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The Favorites page: every followed player with their line, biggest news
/// first, and who to follow next.
@immutable
class FavoriteStories {
  const FavoriteStories({
    required this.stories,
    required this.suggestions,
    required this.liveBatch,
    this.generatedAt,
  });

  final List<FavoriteStory> stories;

  /// More than a page shows; the page takes what it has room for.
  final List<StorySuggestion> suggestions;

  /// The games in play, followed on one connection.
  final LiveGamesBatchKey liveBatch;

  /// Minute-quantized timestamp when this snapshot was built.
  final DateTime? generatedAt;
}

StoryPlayer storyPlayerOf(PlayerStandingModel player, {int? peakRating}) =>
    StoryPlayer(
      name: player.name,
      fideId: (player.fideId ?? 0) > 0 ? player.fideId : null,
      title: player.title,
      federation: player.countryCode,
      rating: player.score,
      peakRating: peakRating,
    );

/// What has been read this session, so the page comes back at once and a
/// heart added elsewhere asks only for the new player.
class FavoriteStoryCache {
  static const _gamesLast = Duration(minutes: 2);
  static const _eventsLast = Duration(minutes: 1);
  static const _maxRatings = 256;

  final Map<int, ({DateTime at, List<GamesTourModel> games})> games = {};
  final Map<String, ({DateTime at, StoryEvent? event})> events = {};
  final Map<int, int> peaks = {};
  final Map<int, int> ratings = {};

  /// Players being asked for now, so a page that builds twice asks once.
  final Map<int, Future<void>> asking = {};
  final Set<int> peaksAsked = {};

  /// The games in play when they were last read; a change means a game began
  /// or ended.
  Set<String> live = const {};

  /// User ID this cache belongs to; cleared automatically on sign-out or switch.
  String? userId;

  /// Last built snapshot so re-entering Favorites paints on frame 1 without a
  /// skeleton flash while the async notifier refreshes.
  FavoriteStories? lastStories;
  Set<String> _lastPlayerKeys = const {};

  static Set<String> _playerKeys(List<PlayerStandingModel> players) => {
    for (final p in players)
      if ((p.fideId ?? 0) > 0) 'f:${p.fideId}' else 'n:${p.name}',
  };

  void rememberStories(
    List<PlayerStandingModel> players,
    FavoriteStories stories,
  ) {
    lastStories = stories;
    _lastPlayerKeys = _playerKeys(players);
  }

  FavoriteStories? storiesFor(List<PlayerStandingModel> players) {
    final cached = lastStories;
    if (cached == null || players.isEmpty) return null;
    if (!setEquals(_playerKeys(players), _lastPlayerKeys)) return null;
    return cached;
  }

  void rememberRating(int fideId, int rating) {
    if (ratings.length >= _maxRatings && !ratings.containsKey(fideId)) {
      ratings.remove(ratings.keys.first);
    }
    ratings[fideId] = rating;
  }

  void clear() {
    games.clear();
    events.clear();
    peaks.clear();
    peaksAsked.clear();
    ratings.clear();
    live = const {};
    lastStories = null;
    _lastPlayerKeys = const {};
  }

  bool gamesFresh(int fideId, DateTime now) => switch (games[fideId]) {
    final entry? => now.difference(entry.at) < _gamesLast,
    null => false,
  };

  bool eventFresh(String tourId, DateTime now) => switch (events[tourId]) {
    final entry? => now.difference(entry.at) < _eventsLast,
    null => false,
  };
}

String? _currentStoryAuthUserId() {
  try {
    return Supabase.instance.client.auth.currentUser?.id;
  } catch (_) {
    return null;
  }
}

final favoriteStoryCacheProvider = Provider<FavoriteStoryCache>((ref) {
  final cache = FavoriteStoryCache()..userId = _currentStoryAuthUserId();
  StreamSubscription<AuthState>? authSub;
  try {
    authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) {
      final nextUserId = data.session?.user.id;
      if (data.event == AuthChangeEvent.signedOut ||
          nextUserId != cache.userId) {
        cache.clear();
        cache.userId = nextUserId;
      }
    });
  } catch (_) {
    // Supabase may not be initialized in unit tests.
  }
  ref.onDispose(() {
    unawaited(authSub?.cancel());
  });
  return cache;
});

/// Who the page asks about: null with nobody to ask about.
final _storyLiveScopeProvider = Provider.autoDispose<FavoritesLiveGamesScope?>((
  ref,
) {
  final players =
      ref.watch(
        favoritePlayersNotifierProvider.select((s) => s.valueOrNull?.players),
      ) ??
      const <PlayerStandingModel>[];
  final ids = [
    for (final player in players)
      if ((player.fideId ?? 0) > 0) '${player.fideId}',
  ];
  return ids.isEmpty ? null : FavoritesLiveGamesScope(fideIds: ids);
});

/// The followed players' games in play, by the server. Null until it answers.
final favoriteStoryLiveIdsProvider = Provider.autoDispose<Set<String>?>((ref) {
  final scope = ref.watch(_storyLiveScopeProvider);
  if (scope == null) return const {};
  return ref.watch(favoritesLiveGameIdsProvider(scope));
});

/// The page's live poll when it is running, to rest it under another page.
LiveGameIdsNotifier? favoriteStoryLivePoll(WidgetRef ref) {
  if (!ref.exists(_storyLiveScopeProvider)) return null;
  final scope = ref.read(_storyLiveScopeProvider);
  if (scope == null) return null;
  final provider = favoritesLiveGameIdsProvider(scope);
  return ref.exists(provider) ? ref.read(provider.notifier) : null;
}

final favoriteStoriesProvider =
    AsyncNotifierProvider.autoDispose<FavoriteStoriesNotifier, FavoriteStories>(
      FavoriteStoriesNotifier.new,
    );

class FavoriteStoriesNotifier
    extends AutoDisposeAsyncNotifier<FavoriteStories> {
  /// Players asked for at the same time.
  static const _lanes = 8;

  @override
  Future<FavoriteStories> build() async {
    final players =
        ref.watch(
          favoritePlayersNotifierProvider.select((s) => s.valueOrNull?.players),
        ) ??
        const <PlayerStandingModel>[];
    final live = ref.watch(favoriteStoryLiveIdsProvider);
    return _load(players, live);
  }

  /// Pull to refresh: everything again.
  Future<void> refresh() async {
    ref.read(favoriteStoryCacheProvider).clear();
    ref.invalidateSelf();
    await future;
  }

  Future<FavoriteStories> _load(
    List<PlayerStandingModel> players,
    Set<String>? live,
  ) async {
    final cache = ref.read(favoriteStoryCacheProvider);
    final authUserId = _currentStoryAuthUserId();
    if (cache.userId != authUserId) {
      cache.clear();
      cache.userId = authUserId;
    }
    // Read before the first wait: the page may be gone after it.
    final repository = ref.read(gameRepositoryProvider);
    final tours = ref.read(tourRepositoryProvider);
    final rounds = ref.read(roundRepositoryProvider);
    final ranked = ref.read(chessPlayerRepositoryProvider);
    final now = DateTime.now();
    final ids = {
      for (final player in players)
        if ((player.fideId ?? 0) > 0) player.fideId!,
    };

    final stale = ids.where((id) => !cache.gamesFresh(id, now)).toList();
    var failed = 0;
    Object? error;
    Future<void> ask(int id) async {
      final games = await repository.getLatestGamesOfPlayer(
        id,
        limit: kStoryGamesRead,
      );
      cache.games[id] = (at: now, games: _models(games));
    }

    await _inLanes(stale, (id) async {
      try {
        await (cache.asking[id] ??= ask(id).whenComplete(() {
          // Not returned: it is this very future, which would wait on itself.
          cache.asking.remove(id);
        }));
      } catch (e) {
        // One player's games failing leaves the others theirs.
        failed++;
        error = e;
        debugPrint('[FavoriteStories] games of $id: $e');
      }
    });
    if (failed > 0 && failed == ids.length && cache.games.isEmpty) {
      throw error!;
    }

    if (live != null) await _readLive(repository, cache, ids, live);

    bool isLive(GamesTourModel game) => live == null
        ? GameFilterHelper.isInPlay(game)
        : live.contains(game.gameId);

    final byPlayer = <int, List<StoryGame>>{
      for (final id in ids)
        id: [
          for (final game in cache.games[id]?.games ?? const <GamesTourModel>[])
            ?StoryGame.of(game, id),
        ],
    };
    await Future.wait([
      _readEvents(tours, rounds, cache, byPlayer.values, now),
      _readPeaks(ranked, cache, ids),
    ]);

    final events = {
      for (final MapEntry(:key, :value) in cache.events.entries)
        if (value.event != null) key: value.event!,
    };
    final stories = buildFavoriteStories(
      players: [
        for (final player in players)
          storyPlayerOf(player, peakRating: cache.peaks[player.fideId]),
      ],
      gamesByPlayer: byPlayer,
      events: events,
      isLive: isLive,
      now: now,
    );
    final suggested = buildStorySuggestions(
      stories: stories,
      gamesByPlayer: byPlayer,
      events: events,
      count: 6,
      now: now,
    );
    final result = FavoriteStories(
      stories: stories,
      suggestions: await _rated(ranked, cache, suggested),
      liveBatch: LiveGamesBatchKey(
        scopeId: 'favorites_story',
        gameIds: [for (final story in stories) ?story.live?.game.gameId],
      ),
      generatedAt: DateTime(now.year, now.month, now.day, now.hour, now.minute),
    );
    cache.rememberStories(players, result);
    return result;
  }

  static List<GamesTourModel> _models(List<Games> games) => [
    for (final game in games)
      if ((game.players?.length ?? 0) > 1) GamesTourModel.fromGame(game),
  ];

  /// The games that began or ended since the last look, read once and given
  /// to the players in them. A game that is on carries its clocks and moves.
  static Future<void> _readLive(
    GameRepository repository,
    FavoriteStoryCache cache,
    Set<int> ids,
    Set<String> live,
  ) async {
    // Read whole already: a player's list alone has no clocks or moves.
    final whole = {
      for (final id in ids)
        for (final game in cache.games[id]?.games ?? const <GamesTourModel>[])
          if (!game.isPgnDeferred) game.gameId,
    };
    final wanted = {
      ...live.difference(cache.live),
      ...cache.live.difference(live),
      ...live.difference(whole),
    };
    if (wanted.isEmpty) return;
    try {
      final games = _models(await repository.getGamesByIds(wanted.toList()));
      for (final game in games) {
        for (final id in [game.whitePlayer.fideId, game.blackPlayer.fideId]) {
          final entry = ids.contains(id) ? cache.games[id] : null;
          if (entry == null) continue;
          cache.games[id!] = (
            at: entry.at,
            games: [game, ...entry.games.where((g) => g.gameId != game.gameId)],
          );
        }
      }
      // A result moves the standings too: evict only the tours whose live
      // games actually ended instead of wiping every cached event.
      final ended = cache.live.difference(live);
      if (ended.isNotEmpty) {
        final endedTourIds = <String>{};
        for (final game in games) {
          if (ended.contains(game.gameId) && game.tourId.isNotEmpty) {
            endedTourIds.add(game.tourId);
          }
        }
        for (final entry in cache.games.values) {
          for (final game in entry.games) {
            if (ended.contains(game.gameId) && game.tourId.isNotEmpty) {
              endedTourIds.add(game.tourId);
            }
          }
        }
        for (final tourId in endedTourIds) {
          cache.events.remove(tourId);
        }
      }
      cache.live = live;
    } catch (error) {
      debugPrint('[FavoriteStories] live games: $error');
    }
  }

  /// The event each player last played in, when it was in the last two weeks.
  static Future<void> _readEvents(
    TourRepository tourRepository,
    RoundRepository roundRepository,
    FavoriteStoryCache cache,
    Iterable<List<StoryGame>> players,
    DateTime now,
  ) async {
    final tours = <String>{};
    for (final games in players) {
      final last = games.fold<StoryGame?>(null, (newest, game) {
        if (game.day == null) return newest;
        return newest == null || !game.day!.isBefore(newest.day!)
            ? _newer(newest, game)
            : newest;
      });
      final day = last?.day;
      if (last == null || day == null) continue;
      if (now.difference(day).inDays > 14) continue;
      tours.add(last.game.tourId);
    }
    final wanted = [
      for (final id in tours)
        if (id.isNotEmpty && !cache.eventFresh(id, now)) id,
    ];
    if (wanted.isEmpty) return;
    try {
      final (standings, next) = await (
        tourRepository.getTourStandings(wanted),
        roundRepository.getNextRoundStarts(wanted, now: now),
      ).wait;
      for (final tour in standings) {
        final ranked = StoryEvent.isRanked(
          tour.format,
          teams: tour.players.any((p) => (p.team ?? '').isNotEmpty),
        );
        cache.events[tour.id] = (
          at: now,
          event: !ranked
              ? null
              : StoryEvent(
                  id: tour.id,
                  name: shortEventName(tour.name),
                  places: {
                    for (final p in tour.players)
                      if (p.fideId != null && p.rank != null && p.score != null)
                        p.fideId!: (
                          rank: p.rank!,
                          score: p.score!,
                          played: p.played,
                          ratingChange: p.ratingDiff,
                        ),
                  },
                  leaderScore: tour.players.fold(
                    0,
                    (best, p) => (p.score ?? 0) > best ? p.score! : best,
                  ),
                  nextRound: next[tour.id],
                  decidedLater: tour.decidedLater,
                ),
        );
      }
    } catch (error) {
      // Without the standings the lines come from the games alone.
      debugPrint('[FavoriteStories] standings: $error');
    }
  }

  /// A game carries the rating it was played at, often a blitz one; who to
  /// follow is introduced by their classical rating.
  static Future<List<StorySuggestion>> _rated(
    ChessPlayerRepository repository,
    FavoriteStoryCache cache,
    List<StorySuggestion> suggestions,
  ) async {
    if (suggestions.isEmpty) return suggestions;
    final missing = <int>[
      for (final s in suggestions)
        if (s.player.fideId != null &&
            !cache.ratings.containsKey(s.player.fideId))
          s.player.fideId!,
    ];
    if (missing.isNotEmpty) {
      try {
        final players = await repository.getPlayersByFideIds(missing);
        for (final id in missing) {
          cache.rememberRating(id, players[id]?.rating ?? 0);
        }
      } catch (error) {
        debugPrint('[FavoriteStories] ratings: $error');
      }
    }
    return [
      for (final s in suggestions)
        s.withRating(cache.ratings[s.player.fideId] ?? 0),
    ];
  }

  static StoryGame _newer(StoryGame? a, StoryGame b) {
    if (a == null) return b;
    final before = a.game.lastMoveTime;
    final after = b.game.lastMoveTime;
    if (before == null || after == null) return b;
    return after.isBefore(before) && a.day == b.day ? a : b;
  }

  static Future<void> _readPeaks(
    ChessPlayerRepository repository,
    FavoriteStoryCache cache,
    Set<int> ids,
  ) async {
    final wanted = ids.difference(cache.peaksAsked);
    if (wanted.isEmpty) return;
    try {
      cache.peaks.addAll(await repository.getPeakRatings(wanted));
      cache.peaksAsked.addAll(wanted);
    } catch (error) {
      debugPrint('[FavoriteStories] peak ratings: $error');
    }
  }

  static Future<void> _inLanes<T>(
    List<T> items,
    Future<void> Function(T item) run,
  ) async {
    var next = 0;
    Future<void> lane() async {
      while (next < items.length) {
        await run(items[next++]);
      }
    }

    await Future.wait([for (var i = 0; i < _lanes; i++) lane()]);
  }
}
