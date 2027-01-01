import 'dart:async';

import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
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
/// serves every event and no new player asks again: it is kept for twenty
/// minutes, also between events, and read again only while a page shows it.
final unbeatenShieldsProvider = FutureProvider.autoDispose
    .family<Map<int, int>, String>((ref, pool) async {
      final again = Timer(const Duration(minutes: 20), ref.invalidateSelf);
      ref.onDispose(again.cancel);
      final kept = ref.keepAlive();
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
        // One filter fewer; the rest do not need it. The next event asks again.
        kept.close();
        debugPrint('What to watch: shields not read: $error');
        return const {};
      }
    });

/// Asks for the shields of the selected event as its page opens, beside its
/// games instead of after them. The event's own time control says which. An
/// event that shows no shields (over for days, a team or knockout event), or
/// one that does not name its time control, asks for none here.
final eventShieldsPrefetchProvider = Provider.autoDispose<void>((ref) {
  if (ref.watch(combinedCategorySelectedProvider) ||
      ref.watch(gamesTourScreenModeProvider).valueOrNull !=
          GamesTourScreenMode.normal) {
    return;
  }
  final pool = ref.watch(
    tourDetailScreenProvider.select((state) {
      final event = state.valueOrNull;
      final tour = event?.tours
          .firstWhereOrNull((tour) => tour.tour.id == event.aboutTourModel.id)
          ?.tour;
      return tour == null ? null : _shieldsPoolOf(tour, now: DateTime.now());
    }),
  );
  if (pool != null) ref.read(unbeatenShieldsProvider(pool));
});

/// `standard`, `rapid` or `blitz` for a [tour] whose Games list wears shields
/// and that says itself which it is; else null.
String? _shieldsPoolOf(Tour tour, {required DateTime now}) {
  if (tour.dates.isEmpty ||
      tour.dates.first.isAfter(now) ||
      now.difference(tour.dates.last) >= _unbeatenIsAbout) {
    return null;
  }
  if ((tour.info.format ?? '').toLowerCase().contains('knockout')) return null;
  String poolWith({String? eventLabel}) => resolveTourFidePool(
    declared: tour.info.fideTc,
    clockText: tour.info.tc,
    eventLabel: eventLabel,
    sectionName: tour.name,
  );
  // The label of the whole event is not known here. Where it would decide,
  // the games say it a moment later.
  final pool = poolWith();
  return pool == poolWith(eventLabel: 'blitz') ? pool : null;
}

/// The highest FIDE rating of each of [fideIds], over classical, rapid and
/// blitz. Throws when it cannot be read.
Future<Map<int, int>> readBestFideRatings(Iterable<int> fideIds) async => {
  // The ids go into the address, so not all of a big event at once.
  for (final some in fideIds.slices(200))
    for (final row in await Supabase.instance.client
        .from('chess_players')
        .select('fideid,rating,rapid_rating,blitz_rating')
        .inFilter('fideid', some)
        .timeout(const Duration(seconds: 10)))
      if (row['fideid'] case final num id)
        id.toInt(): [
          for (final list in const ['rating', 'rapid_rating', 'blitz_rating'])
            if (row[list] case final num rating) rating.toInt() else 0,
        ].max,
};

/// The FIDE ids of everybody in a chess.com event; nobody of another event,
/// whose flames need no other ratings.
Set<int> chessComPlayers(Iterable<WatchGame> games) => {
  if (isChessComEvent(games))
    for (final game in games)
      for (final side in [game.white, game.black])
        if (side.fideId > 0) side.fideId,
};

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
    this.online = false,
    this.complete = true,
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

  /// Whether [onFire] is measured by the event's chess.com ratings.
  final bool online;

  /// False while only some rounds of the event were read: a filter without a
  /// game may still get one.
  final bool complete;

  Set<String> gamesOf(WatchFilter filter) => matches[filter] ?? const {};

  @override
  bool operator ==(Object other) =>
      other is WhatToWatchState &&
      other.pool == pool &&
      other.selected == selected &&
      other.online == online &&
      other.complete == complete &&
      identical(other.onFire, onFire) &&
      identical(other.unbeaten, unbeaten) &&
      (identical(other.matches, matches) ||
          WatchFilter.values.every(
            (filter) => setEquals(other.gamesOf(filter), gamesOf(filter)),
          ));

  @override
  int get hashCode => Object.hash(
    pool,
    selected,
    online,
    complete,
    identityHashCode(onFire),
    identityHashCode(unbeaten),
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
      // Everybody's best rating is read once; who joins later is asked for then.
      final asked = <int>{};
      Future<void> readBestRatings() async {
        final players = notifier.chessComEventPlayers.difference(asked);
        if (players.isEmpty) return;
        asked.addAll(players);
        try {
          notifier.addBestRatings(await readBestFideRatings(players));
        } catch (error) {
          // No flames until the games are read again.
          asked.removeAll(players);
          debugPrint('What to watch: ratings not read: $error');
        }
      }

      void readGames() {
        final games =
            ref.read(gamesTourProvider(tourId)).valueOrNull ?? const <Games>[];
        notifier.setGames(
          games,
          roundStarts: ref.read(eventRoundStartsProvider(tourId)),
          // The first look at an event may hold one round of it.
          complete: ref
              .read(gamesTourProvider(tourId).notifier)
              .isCatalogComplete,
        );
        unawaited(readBestRatings());
        final pool = notifier.pool;
        if (games.isEmpty || !notifier.isCurrent || pool == shieldsOf) return;
        shieldsOf = pool;
        shields?.close();
        shields = ref.listen(unbeatenShieldsProvider(pool), (_, next) {
          if (next.valueOrNull case final found?) notifier.setShields(found);
        }, fireImmediately: true);
      }

      ref
        ..listen(
          watchReaderProvider,
          (_, reader) => notifier.setReader(reader),
          fireImmediately: true,
        )
        ..listen(eventRoundStartsProvider(tourId), (_, _) => readGames())
        ..listen(
          gamesTourProvider(tourId),
          (_, _) => readGames(),
          fireImmediately: true,
        );
      return notifier;
    });

class WhatToWatchNotifier extends StateNotifier<WhatToWatchState> {
  WhatToWatchNotifier({DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const WhatToWatchState());

  final DateTime Function() _now;

  /// The list and the round starts [_games] was read from.
  List<Games>? _source;
  Map<String, DateTime?> _roundStarts = const {};
  List<WatchGame> _games = const [];
  DateTime? _latestStart;

  /// The games seen here before they had a result.
  final Set<String> _waited = {};
  bool _complete = false;
  WatchReader _reader = const WatchReader();
  Map<int, int> _shields = const {};
  Map<int, int>? _bestRatings;

  /// Whether the games came with chess.com ratings.
  bool _online = false;
  Map<int, int> _unbeaten = const {};
  Map<String, Map<String, int>> _onFire = const {};

  /// `standard`, `rapid` or `blitz`, as the games say.
  String pool = 'standard';

  /// Whether the event is on, or ended within the last days.
  bool get isCurrent => switch (_latestStart) {
    null => false,
    final latest => _now().difference(latest) < _unbeatenIsAbout,
  };

  /// Reads the event again. While it is not [complete] the flames stay as the
  /// last complete one had them: a performance needs every round.
  void setGames(
    List<Games> games, {
    required Map<String, DateTime?> roundStarts,
    bool complete = true,
  }) {
    if (!mounted ||
        (identical(games, _source) &&
            complete == _complete &&
            mapEquals(roundStarts, _roundStarts))) {
      return;
    }
    _source = games;
    _roundStarts = roundStarts;
    final read = [
      for (final game in games)
        ?watchGameOf(game, roundStart: roundStarts[game.roundId]),
    ];
    _games = withResultsBeforeMoves(read, waited: _waited, now: _now());
    _latestStart = null;
    for (final game in read) {
      if (game.whitePoints == null) _waited.add(game.id);
      if (game.roundStart case final start?
          when _latestStart?.isBefore(start) ?? true) {
        _latestStart = start;
      }
    }
    _complete = complete;
    _online =
        isChessComEvent(read) &&
        read.any(
          (game) =>
              game.white.onlineRating != null ||
              game.black.onlineRating != null,
        );
    if (games.isNotEmpty) pool = _poolOf(games.first);
    if (complete) _readOnFire();
    _readUnbeaten();
    _readMatches(WatchFilter.values);
  }

  void setReader(WatchReader reader) {
    if (!mounted) return;
    _reader = reader;
    _readMatches(const [WatchFilter.favorites, WatchFilter.countrymen]);
  }

  /// As [chessComPlayers] gives it, of the whole event. Nobody where the games
  /// bring their own chess.com ratings.
  Set<int> get chessComEventPlayers =>
      _complete && !_online ? chessComPlayers(_games) : const {};

  void addBestRatings(Map<int, int> ratings) {
    if (!mounted) return;
    _bestRatings = {...?_bestRatings, ...ratings};
    if (!_complete) return;
    _readOnFire();
    _readMatches(const [WatchFilter.onFire]);
  }

  void _readOnFire() {
    final onFire = playersOnFire(_games, bestRatings: _bestRatings);
    // The cards below follow this map, so it changes only with its content.
    if (!const DeepCollectionEquality().equals(onFire, _onFire)) {
      _onFire = onFire;
    }
  }

  void setShields(Map<int, int> shields) {
    if (!mounted) return;
    _shields = shields;
    _readUnbeaten();
    _readMatches(const [WatchFilter.unbeaten]);
  }

  /// The round picked by hand while a filter is on, never one scrolled to:
  /// where the reader goes once the filter is off.
  String? get pickedRound => _pickedRound;
  String? _pickedRound;

  /// Picks [filter], or shows every board when it is picked already.
  void toggle(WatchFilter filter) {
    if (state.selected == null) _pickedRound = null;
    _publish(selected: state.selected == filter ? null : filter);
  }

  /// The reader picked [roundId] by hand. A filter it has no match for
  /// ([hasMatches]) goes, or there would be nothing to show of the round.
  void pickRound(String roundId, {required bool hasMatches}) {
    if (state.selected == null) return;
    _pickedRound = roundId;
    if (!hasMatches) clear();
  }

  /// Shows every board again.
  void clear() => _publish(selected: null);

  void _readUnbeaten() {
    final unbeaten = isCurrent
        ? unbeatenPlayers(_games, _shields)
        : const <int, int>{};
    if (!mapEquals(unbeaten, _unbeaten)) _unbeaten = unbeaten;
  }

  /// Reads the games of [changed] again; the other filters keep theirs.
  void _readMatches(List<WatchFilter> changed) {
    final before = state.matches;
    final matches = watchMatchesOfGames(
      _games,
      reader: _reader,
      onFire: _onFire,
      unbeaten: _unbeaten,
      known: {
        for (final MapEntry(key: filter, value: games) in before.entries)
          if (!changed.contains(filter)) filter: games,
      },
    );
    // The same games stay the same set, so what counts or lists them rests.
    var isSame = true;
    for (final filter in WatchFilter.values) {
      final games = before[filter];
      if (games != null && setEquals(games, matches[filter])) {
        matches[filter] = games;
      } else {
        isSame = false;
      }
    }
    _publish(selected: state.selected, matches: isSame ? before : matches);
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
      online: _online,
      complete: _complete,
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
    onlineRating: player.onlineRating,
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

/// What the filters are about: every round the Games list shows, with all its
/// boards. Where the reader scrolled to changes nothing here.
@immutable
class WatchedRounds {
  const WatchedRounds({
    required this.tourId,
    required this.roundIds,
    required this.gamesByRound,
  });

  final String tourId;

  /// The rounds with a board, as the list has them.
  final List<String> roundIds;
  final Map<String, List<GamesTourModel>> gamesByRound;

  Iterable<GamesTourModel> get games =>
      roundIds.expand((id) => gamesByRound[id] ?? const []);

  @override
  bool operator ==(Object other) =>
      other is WatchedRounds &&
      other.tourId == tourId &&
      identical(other.gamesByRound, gamesByRound) &&
      listEquals(other.roundIds, roundIds);

  @override
  int get hashCode => Object.hash(
    tourId,
    identityHashCode(gamesByRound),
    Object.hashAll(roundIds),
  );
}

/// Null where no filter is offered: an event without a big round, a search, or
/// a list without filters.
final whatToWatchRoundsProvider = Provider.autoDispose<WatchedRounds?>((ref) {
  final tourId = ref.watch(whatToWatchTourIdProvider);
  if (tourId == null) return null;
  final searching = ref.watch(
    gamesTourScreenProvider.select(
      (screen) => screen.valueOrNull?.isSearchMode ?? false,
    ),
  );
  if (searching) return null;
  final gamesByRound = ref.watch(
    gamesTourGroupedProvider.select((grouped) => grouped.gamesByRound),
  );
  final roundIds = [
    for (final round in ref.watch(gamesTourDisplayRoundsProvider))
      if (gamesByRound[round.id]?.isNotEmpty ?? false) round.id,
  ];
  return offersWhatToWatch(roundIds.map((id) => gamesByRound[id]!.length))
      ? WatchedRounds(
          tourId: tourId,
          roundIds: roundIds,
          gamesByRound: gamesByRound,
        )
      : null;
});

/// Whether rounds of so many [boards] have filters: one big round is enough,
/// many small ones are not.
bool offersWhatToWatch(Iterable<int> boards) =>
    boards.any((count) => count >= whatToWatchMinimumBoards);

/// The filter in force: the picked one, with its games in all rounds.
@immutable
class WatchedFilter {
  const WatchedFilter({
    required this.filter,
    required this.tourId,
    required this.gameIds,
  });

  final WatchFilter filter;
  final String tourId;
  final Set<String> gameIds;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WatchedFilter &&
          other.filter == filter &&
          other.tourId == tourId &&
          setEquals(other.gameIds, gameIds);

  @override
  int get hashCode =>
      Object.hash(filter, tourId, Object.hashAllUnordered(gameIds));
}

final whatToWatchFilterProvider = Provider.autoDispose<WatchedFilter?>((ref) {
  final tourId = ref.watch(
    whatToWatchRoundsProvider.select((rounds) => rounds?.tourId),
  );
  if (tourId == null) return null;
  final (filter, gameIds) = ref.watch(
    whatToWatchProvider(tourId).select(
      (watch) => switch (watch.selected) {
        null => (null, const <String>{}),
        final filter => (filter, watch.gamesOf(filter)),
      },
    ),
  );
  if (filter == null ||
      (filter.tellsResults &&
          ref.watch(eventHidesResultsProvider(tourId)))) {
    return null;
  }
  return WatchedFilter(filter: filter, tourId: tourId, gameIds: gameIds);
});

/// The boards the filter in force leaves, by round; null without a filter.
final whatToWatchGamesProvider =
    Provider.autoDispose<Map<String, List<GamesTourModel>>?>((ref) {
      final watched = ref.watch(whatToWatchFilterProvider);
      if (watched == null) return null;
      final rounds = ref.watch(whatToWatchRoundsProvider);
      return rounds == null ? null : watchedGamesOf(rounds, watched.gameIds);
    });

/// The boards of [rounds] among [gameIds]. A round left with none is not there.
Map<String, List<GamesTourModel>> watchedGamesOf(
  WatchedRounds rounds,
  Set<String> gameIds,
) => {
  for (final id in rounds.roundIds)
    if ([
          for (final game in rounds.gamesByRound[id]!)
            if (gameIds.contains(game.gameId)) game,
        ]
        case final games when games.isNotEmpty)
      id: games,
};

/// [roundId] was picked by hand (the round menu, a link), so a filter taken off
/// later leaves the reader there. A round it leaves nothing of has no place in
/// the list: then the filter goes at once.
void pickRoundUnderWatch(
  T Function<T>(ProviderListenable<T> provider) read,
  String roundId,
) {
  final watched = read(whatToWatchFilterProvider);
  if (watched == null) return;
  final games = read(gamesTourGroupedProvider).gamesByRound[roundId];
  // Nothing to go to: another round is opened in its place.
  if (games == null || games.isEmpty) return;
  read(whatToWatchProvider(watched.tourId).notifier).pickRound(
    roundId,
    hasMatches: games.any((game) => watched.gameIds.contains(game.gameId)),
  );
  // Told now, the list has every round again before anybody asks it where
  // this one is.
  read(whatToWatchFilterProvider);
}

/// One chip of the row: how many boards of the event it leaves.
typedef WatchChip = ({WatchFilter filter, int count});

/// Counted apart from the picked filter: picking one counts nothing again.
final _whatToWatchCountsProvider = Provider.autoDispose<WatchCounts>((ref) {
  final rounds = ref.watch(whatToWatchRoundsProvider);
  if (rounds == null) return WatchCounts.empty;
  return watchCountsOf(
    ref.watch(
      whatToWatchProvider(rounds.tourId).select((watch) => watch.matches),
    ),
    [for (final game in rounds.games) game.gameId],
  );
});

/// Unmodifiable list wrapper with value equality so Riverpod memoizes
/// [whatToWatchChipsProvider] when the visible chips and counts are unchanged.
@immutable
class _ValueEqualWatchChips extends UnmodifiableListView<WatchChip> {
  _ValueEqualWatchChips(super.source);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is List<WatchChip> && listEquals(this, other));

  @override
  int get hashCode => Object.hashAll(this);
}

final whatToWatchChipsProvider = Provider.autoDispose<List<WatchChip>>((ref) {
  final tourId = ref.watch(
    whatToWatchRoundsProvider.select((rounds) => rounds?.tourId),
  );
  if (tourId == null) return const [];
  return _ValueEqualWatchChips(
    watchChipsOf(
      ref.watch(_whatToWatchCountsProvider),
      selected: ref.watch(
        whatToWatchProvider(tourId).select((watch) => watch.selected),
      ),
      hidesResults: ref.watch(eventHidesResultsProvider(tourId)),
    ),
  );
});

/// How many of the [total] boards shown each filter leaves.
@immutable
class WatchCounts {
  const WatchCounts({required this.byFilter, required this.total});

  static const empty = WatchCounts(byFilter: {}, total: 0);

  final Map<WatchFilter, int> byFilter;
  final int total;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WatchCounts &&
          other.total == total &&
          mapEquals(other.byFilter, byFilter);

  @override
  int get hashCode => Object.hash(
    total,
    Object.hashAllUnordered(
      byFilter.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}

WatchCounts watchCountsOf(
  Map<WatchFilter, Set<String>> matches,
  List<String> gameIds,
) => WatchCounts(
  byFilter: {
    for (final MapEntry(key: filter, value: games) in matches.entries)
      filter: gameIds.where(games.contains).length,
  },
  total: gameIds.length,
);

/// The chips over the list: a filter that matches nothing is not there, unless
/// it is the one picked.
List<WatchChip> watchChipsOf(
  WatchCounts counts, {
  WatchFilter? selected,
  bool hidesResults = false,
}) {
  bool isOffered(WatchFilter filter, int count) =>
      count > 0 &&
      // Where most of the field shares a country it says nothing.
      !(filter == WatchFilter.countrymen && count * 2 > counts.total);
  return [
    for (final filter in WatchFilter.values)
      if (!(hidesResults && filter.tellsResults))
        if ((filter: filter, count: counts.byFilter[filter] ?? 0)
            case final chip
            when filter == selected || isOffered(filter, chip.count))
          chip,
  ];
}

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
  if (!ref.exists(event) || ref.watch(eventHidesResultsProvider(tourId))) {
    return null;
  }
  return ref.watch(
    event.select(
      (watch) => PlayerForm.of(
        onFire: watch.onFire,
        unbeaten: lost ? const {} : watch.unbeaten,
        online: watch.online,
        pool: watch.pool,
        gameId: gameId,
        fideId: fideId,
        name: name,
      ),
    ),
  );
}
