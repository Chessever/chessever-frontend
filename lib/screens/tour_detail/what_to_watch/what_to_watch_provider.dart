import 'dart:async';

import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_list_presentation_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_player_marks.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_games.dart';
import 'package:chessever2/utils/fide_time_control_pool.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The runs without a loss are only about now: an event that ended says
/// nothing about them.
const _unbeatenIsAbout = Duration(days: 3);

/// Everybody unbeaten at one kind of game (`standard`, `rapid` or `blitz`):
/// FIDE id to games without a loss, over all events. The server lists only
/// runs it checked against FIDE's own games, some hundred at most, so one read
/// serves every event and no new player asks again.
final unbeatenShieldsProvider = FutureProvider.autoDispose
    .family<Map<int, int>, String>((ref, pool) async {
      final again = Timer(const Duration(minutes: 20), ref.invalidateSelf);
      ref.onDispose(again.cancel);
      try {
        final rows = await Supabase.instance.client
            .from('player_unbeaten_shield')
            .select('fide_id,games')
            .eq('time_class', pool)
            .order('games', ascending: false)
            .timeout(const Duration(seconds: 10));
        return {
          for (final row in rows)
            if ((row['fide_id'], row['games']) case (
              final num id,
              final num games,
            ))
              id.toInt(): games.toInt(),
        };
      } catch (error) {
        // One filter fewer; the rest do not need it.
        debugPrint('What to watch: shields not read: $error');
        return const {};
      }
    });

/// The reader's own side of the filters: who they follow, and their country.
final watchReaderProvider = Provider.autoDispose<WatchReader>((ref) {
  final favorites = ref.watch(favoritePlayersProviderNew).valueOrNull;
  return WatchReader(
    favorites: {
      for (final player in favorites ?? const <FavoritePlayer>[])
        watchPlayerKey(
          fideId: int.tryParse(player.fideId ?? ''),
          name: player.playerName,
        ),
    },
    country: ref.watch(countryDropdownProvider).valueOrNull?.countryCode ?? '',
  );
});

@immutable
class WhatToWatchState {
  const WhatToWatchState({
    this.pool = 'standard',
    this.selected,
    this.matches = const {},
    this.onFire = const {},
    this.unbeaten = const {},
  });

  /// `standard`, `rapid` or `blitz`: the event's time control.
  final String pool;
  final WatchFilter? selected;

  /// Game ids of every filter, across the event's rounds.
  final Map<WatchFilter, Set<String>> matches;

  /// As [playersOnFire] gives it.
  final Map<String, Map<String, int>> onFire;

  /// As [unbeatenPlayers] gives it.
  final Map<int, int> unbeaten;

  Set<String> gamesOf(WatchFilter filter) => matches[filter] ?? const {};

  @override
  bool operator ==(Object other) =>
      other is WhatToWatchState &&
      other.pool == pool &&
      other.selected == selected &&
      identical(other.onFire, onFire) &&
      identical(other.unbeaten, unbeaten) &&
      WatchFilter.values.every(
        (filter) => setEquals(other.gamesOf(filter), gamesOf(filter)),
      );

  @override
  int get hashCode => Object.hash(
    pool,
    selected,
    identityHashCode(onFire),
    identityHashCode(unbeaten),
    Object.hashAll([
      for (final filter in WatchFilter.values)
        Object.hashAllUnordered(gamesOf(filter)),
    ]),
  );
}

/// The filters of one event's section, by tour id. It reads the games its
/// Games tab already holds and follows them as that tab refreshes them;
/// nothing here asks for a game.
final whatToWatchProvider = StateNotifierProvider.autoDispose
    .family<WhatToWatchNotifier, WhatToWatchState, String>((ref, tourId) {
      final notifier = WhatToWatchNotifier();
      ProviderSubscription<AsyncValue<Map<int, int>>>? shields;
      String? shieldsOf;
      ref
        ..listen(
          watchReaderProvider,
          (_, reader) => notifier.setReader(reader),
          fireImmediately: true,
        )
        ..listen(gamesTourProvider(tourId), (_, next) {
          final games = next.valueOrNull ?? const <Games>[];
          final tour = ref.read(gamesTourProvider(tourId).notifier);
          notifier.setGames(
            games,
            roundStarts: tour.roundStarts,
            // The first look at an event may hold one round of it.
            complete: tour.isCatalogComplete,
          );
          final pool = notifier.pool;
          if (games.isEmpty || !notifier.isCurrent || pool == shieldsOf) return;
          shieldsOf = pool;
          shields?.close();
          shields = ref.listen(unbeatenShieldsProvider(pool), (_, next) {
            if (next.valueOrNull case final found?) notifier.setShields(found);
          }, fireImmediately: true);
        }, fireImmediately: true);
      return notifier;
    });

class WhatToWatchNotifier extends StateNotifier<WhatToWatchState> {
  WhatToWatchNotifier({DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const WhatToWatchState());

  final DateTime Function() _now;
  List<WatchGame> _games = const [];

  /// The games seen here before they had a result.
  final Set<String> _waited = {};
  bool _complete = false;
  WatchReader _reader = const WatchReader();
  Map<int, int> _shields = const {};
  Map<int, int> _unbeaten = const {};
  Map<String, Map<String, int>> _onFire = const {};

  /// `standard`, `rapid` or `blitz`, as the games say.
  String pool = 'standard';

  /// Whether the event is on, or ended within the last days.
  bool get isCurrent {
    final latest = _games
        .map((game) => game.roundStart)
        .nonNulls
        .fold<DateTime?>(
          null,
          (last, start) => last == null || start.isAfter(last) ? start : last,
        );
    return latest != null && _now().difference(latest) < _unbeatenIsAbout;
  }

  void setGames(
    List<Games> games, {
    required Map<String, DateTime?> roundStarts,
    bool complete = true,
  }) {
    final read = [
      for (final game in games)
        ?watchGameOf(game, roundStart: roundStarts[game.roundId]),
    ];
    _games = withResultsBeforeMoves(read, waited: _waited, now: _now());
    _waited.addAll([
      for (final game in read)
        if (game.whitePoints == null) game.id,
    ]);
    _complete = complete;
    if (games.isNotEmpty) pool = _poolOf(games.first);
    _readGames();
  }

  void setReader(WatchReader reader) {
    _reader = reader;
    _readGames();
  }

  void setShields(Map<int, int> shields) {
    _shields = shields;
    _readGames();
  }

  /// Picks [filter], or shows every board when it is picked already.
  void toggle(WatchFilter filter) =>
      _publish(selected: state.selected == filter ? null : filter);

  /// Shows every board again.
  void clear() => _publish(selected: null);

  void _readGames() {
    if (!mounted) return;
    final onFire = _complete
        ? playersOnFire(_games)
        : const <String, Map<String, int>>{};
    // The cards below follow this map, so it changes only with its content.
    if (!const DeepCollectionEquality().equals(onFire, _onFire)) {
      _onFire = onFire;
    }
    final unbeaten = isCurrent
        ? unbeatenPlayers(_games, _shields)
        : const <int, int>{};
    if (!mapEquals(unbeaten, _unbeaten)) _unbeaten = unbeaten;
    _publish(
      selected: state.selected,
      matches: watchMatchesOfGames(
        _games,
        reader: _reader,
        onFire: _onFire,
        unbeaten: _unbeaten,
      ),
    );
  }

  void _publish({
    required WatchFilter? selected,
    Map<WatchFilter, Set<String>>? matches,
  }) {
    if (!mounted) return;
    final next = WhatToWatchState(
      pool: pool,
      selected: selected,
      matches: matches ?? state.matches,
      onFire: _onFire,
      unbeaten: _unbeaten,
    );
    if (next != state) state = next;
  }
}

String _poolOf(Games game) => resolveTourFidePool(
  declared: game.fideTimeControl,
  clockText: game.timeControlText,
  eventLabel: game.timeControl,
  sectionName: game.sectionName,
);

/// [game] as the filters read it, or null without two players.
WatchGame? watchGameOf(Games game, {DateTime? roundStart}) {
  final players = game.players;
  if (players == null || players.length < 2) return null;
  WatchSide side(Player player) => WatchSide(
    name: player.name,
    fideId: player.fideId,
    rating: player.rating,
    federation: player.fed,
  );
  return WatchGame(
    id: game.id,
    roundId: game.roundId,
    roundStart: roundStart,
    white: side(players[0]),
    black: side(players[1]),
    whitePoints: switch (GameStatus.fromString(game.status)) {
      GameStatus.whiteWins => 1,
      GameStatus.blackWins => 0,
      GameStatus.draw => 0.5,
      _ => null,
    },
    played: (game.lastMove?.trim() ?? '').isNotEmpty,
    lastMoveAt: game.lastMoveTime,
  );
}

/// The section whose Games list has filters and marks, or null: a knockout or
/// team round is read match by match, and Combined holds several events.
final whatToWatchTourIdProvider = Provider.autoDispose<String?>((ref) {
  if (ref.watch(combinedCategorySelectedProvider)) return null;
  if (ref.watch(gamesTourScreenModeProvider).valueOrNull !=
      GamesTourScreenMode.normal) {
    return null;
  }
  final isKnockout = ref.watch(
    gamesTourGroupedProvider.select(
      (grouped) => grouped.isLoading || grouped.isKnockoutTournament,
    ),
  );
  if (isKnockout) return null;
  final tourId = ref.watch(
    tourDetailScreenProvider.select(
      (state) => state.valueOrNull?.aboutTourModel.id,
    ),
  );
  return tourId == null || tourId.isEmpty ? null : tourId;
});

/// The round under the reader's eyes in the Games list: the one scrolled to,
/// or picked in the round menu. Null before the list has said.
final gamesTourRoundOnScreenProvider = StateProvider.autoDispose<String?>(
  (ref) => null,
);

/// The big round the filters are about, with all its boards. Null where none
/// is offered: a small round, a search, or a list without filters.
typedef WatchedRound = ({
  String tourId,
  String roundId,
  List<GamesTourModel> games,
});

final whatToWatchRoundProvider = Provider.autoDispose<WatchedRound?>((ref) {
  final tourId = ref.watch(whatToWatchTourIdProvider);
  if (tourId == null) return null;
  final searching = ref.watch(
    gamesTourScreenProvider.select(
      (screen) => screen.valueOrNull?.isSearchMode ?? false,
    ),
  );
  if (searching) return null;
  final gamesByRound = ref.watch(gamesTourGroupedProvider).gamesByRound;
  final rounds = [
    for (final round in ref.watch(gamesTourDisplayRoundsProvider))
      if (gamesByRound[round.id]?.isNotEmpty ?? false) round.id,
  ];
  if (rounds.isEmpty) return null;
  final onScreen = ref.watch(gamesTourRoundOnScreenProvider);
  final roundId = rounds.contains(onScreen) ? onScreen! : rounds.first;
  final games = gamesByRound[roundId]!;
  return games.length < whatToWatchMinimumBoards
      ? null
      : (tourId: tourId, roundId: roundId, games: games);
});

/// Whether this event hides its results (No Spoilers): counting its upsets
/// would tell them.
final _hidesResultsProvider = Provider.autoDispose.family<bool, String>(
  (ref, tourId) => ref.watch(
    eventNoSpoilersProvider(
      tourId,
    ).select((state) => state.isLoading || state.enabled),
  ),
);

/// The filter in force: the picked one, on the round it is about.
typedef WatchedFilter = ({
  WatchFilter filter,
  String tourId,
  String roundId,
  Set<String> gameIds,
});

final whatToWatchFilterProvider = Provider.autoDispose<WatchedFilter?>((ref) {
  final round = ref.watch(whatToWatchRoundProvider);
  if (round == null) return null;
  final watch = ref.watch(whatToWatchProvider(round.tourId));
  final filter = watch.selected;
  if (filter == null ||
      (filter == WatchFilter.upsets &&
          ref.watch(_hidesResultsProvider(round.tourId)))) {
    return null;
  }
  return (
    filter: filter,
    tourId: round.tourId,
    roundId: round.roundId,
    gameIds: watch.gamesOf(filter),
  );
});

/// One chip of the row: how many boards of the round it leaves.
typedef WatchChip = ({WatchFilter filter, int count});

final whatToWatchChipsProvider = Provider.autoDispose<List<WatchChip>>((ref) {
  final round = ref.watch(whatToWatchRoundProvider);
  if (round == null) return const [];
  return watchChipsOf(ref.watch(whatToWatchProvider(round.tourId)), [
    for (final game in round.games) game.gameId,
  ], hidesResults: ref.watch(_hidesResultsProvider(round.tourId)));
});

/// The chips over a round of [gameIds]: a filter that matches nothing is not
/// there, unless it is the one picked.
List<WatchChip> watchChipsOf(
  WhatToWatchState watch,
  List<String> gameIds, {
  bool hidesResults = false,
}) => [
  for (final filter in WatchFilter.values)
    if (!(hidesResults && filter == WatchFilter.upsets))
      if (gameIds.where(watch.gamesOf(filter).contains).length
          case final matching)
        // Where most of the field shares a country it says nothing.
        if ((
              filter: filter,
              count:
                  filter == WatchFilter.countrymen &&
                      matching * 2 > gameIds.length
                  ? 0
                  : matching,
            )
            case final chip when chip.count > 0 || filter == watch.selected)
          chip,
];

/// The marks of one player on the opened board, as the game's card in the
/// event shows them. Only from the event's own page below the board: a game
/// opened from anywhere else reads nothing for them.
PlayerForm? watchOpenBoardForm(
  WidgetRef ref, {
  required String tourId,
  required String gameId,
  required int? fideId,
  required String name,
  required bool lost,
}) {
  final event = whatToWatchProvider(tourId);
  if (!ref.exists(event)) return null;
  return ref.watch(
    event.select(
      (watch) => PlayerForm.of(
        onFire: watch.onFire,
        unbeaten: lost ? const {} : watch.unbeaten,
        pool: watch.pool,
        gameId: gameId,
        fideId: fideId,
        name: name,
      ),
    ),
  );
}
