import 'dart:math';

import 'package:chessever2/providers/live_game_ids_provider.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_round_sections.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/game_display_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_list_presentation_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/search_list_resume.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_quick_actions.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_online_ratings.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_games.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_place.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_provider.dart';
import 'package:chessever2/utils/online_ratings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../support/fake_live_game_ids.dart';

/// What an event's Live first lifts, through the real list providers (the
/// single category's `gamesTourGroupedProvider`, Combined's
/// `combinedGamesPresentationProvider`): the server's games in play
/// (`get_live_game_ids`), the set its capsule counts, never the rows' own
/// status. A row can read in play and not be (a leftover `*` from an
/// earlier day, a finish the list has not seen); only while the server has
/// not answered do the rows decide.

/// A board after 1. e4.
const _afterE4 = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKB1R b KQkq - 0 1';

/// Nakamura's game of a chess.com round: 2800 is his FIDE rating.
Games _onlineGame(int round, {int? mine, int? theirs, String? result}) =>
    Games.fromJson({
      'id': 'chess.com:$round',
      'round_id': 'round-$round',
      'round_slug': 'round-$round',
      'tour_id': 'tour-1',
      'tour_slug': 'tour-1',
      'status': result ?? '*',
      'last_move': 'e2e4',
      'players': [
        {
          'name': 'Nakamura, Hikaru',
          'fideId': 2016192,
          'rating': 2800,
          'onlineRating': ?mine,
        },
        {
          'name': 'P$round',
          'fideId': round,
          'rating': 2300,
          'onlineRating': ?theirs,
        },
      ],
    });

/// What the server answers for the games and rounds of one event.
class _EventResults extends Fake implements GameRepository, RoundRepository {
  _EventResults(this.games);

  final List<Games> games;
  int asked = 0;

  /// The games each read brought.
  final read = <List<String>>[];

  @override
  Future<bool> hasOnlineRatings(String tourId) async {
    asked++;
    return games.any(
      (game) => game.players!.any((player) => player.onlineRating != null),
    );
  }

  @override
  Future<List<Games>> getEventResults(
    String tourId, {
    Set<String> except = const {},
  }) async {
    final rows = [
      for (final game in games)
        if (!except.contains(game.roundId)) game,
    ];
    read.add([for (final game in rows) game.id]);
    return rows;
  }

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async => [
    for (var n = 1; n <= games.length; n++)
      Round(
        id: 'round-$n',
        slug: 'round-$n',
        tourId: tourId,
        tourSlug: tourId,
        name: 'Round $n',
        createdAt: DateTime.utc(2026, 12, 31),
        startsAt: DateTime.utc(2026, 12, 31, 20, n * 7),
        url: '',
      ),
  ];
}

/// One player per name, with an id of their own.
Player _player(String name) => Player(
  name: name,
  title: 'GM',
  rating: 2700,
  fideId: 1000000 + (name.hashCode & 0xFFFFF),
  fed: 'NOR',
  clock: 600,
  team: '',
);

/// Board [board] of `round-1` in [tourId]: in play by its row (`*`, a move
/// made) or [finished].
Games _row(
  String id, {
  required int board,
  bool finished = false,
  String tourId = 'tour-1',
  int round = 1,
}) => Games(
  id: id,
  roundId: 'round-$round-$tourId',
  roundSlug: 'round-$round',
  tourId: tourId,
  tourSlug: tourId,
  name: '$id White - $id Black',
  players: [_player('$id White'), _player('$id Black')],
  status: finished ? '1-0' : '*',
  fen: _afterE4,
  lastMove: 'e2e4',
  boardNr: board,
  lastMoveTime: DateTime.now().toUtc(),
  dateStart: DateTime.now().toUtc(),
);

List<String> _ids(Iterable<GamesTourModel> games) => [
  for (final game in games) game.gameId,
];

/// The rows a leftover `*` (`a`, board 1), a board in play (`b`, board 2)
/// and a finished one (`c`, board 3): the server has only `b` in play.
List<Games> _rows({String tourId = 'tour-1'}) => [
  _row('$tourId-a', board: 1, tourId: tourId),
  _row('$tourId-b', board: 2, tourId: tourId),
  _row('$tourId-c', board: 3, finished: true, tourId: tourId),
];

// ---------------------------------------------------------------------------
// One category

TourDetailViewModel _event() => TourDetailViewModel(
  aboutTourModel: const AboutTourModel(
    id: 'tour-1',
    slug: 'test-open',
    name: 'Test Open',
    description: '',
    imageUrl: '',
    players: [],
    timeControl: '90+30',
    date: '1 Jan 2026',
    location: '',
    websiteUrl: '',
    standingsUrl: '',
    tourUrl: '',
  ),
  liveTourIds: const [],
  tours: [
    TourModel(
      tour: Tour.virtual(
        id: 'tour-1',
        name: 'Test Open',
        slug: 'test-open',
        dates: [DateTime.utc(2026, 1, 1), DateTime.utc(2026, 1, 9)],
        players: const [],
      ),
      roundStatus: RoundStatus.ongoing,
    ),
  ],
);

/// The tour's rows, as loaded: no network behind them.
class _LoadedRows extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _LoadedRows(List<Games> rows) : super(AsyncValue.data(rows));

  @override
  bool isCatalogComplete = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The screen model with Live first on or off.
class _Screen extends GamesTourScreenProvider {
  _Screen({
    required super.ref,
    required List<GamesTourModel> games,
    required bool liveFirst,
  }) : super.loading() {
    state = AsyncValue.data(
      GamesScreenModel(
        gamesTourModels: games,
        pinnedGamedIs: const [],
        gameDisplayMode: liveFirst
            ? GameDisplayMode.hideFinishedGames
            : GameDisplayMode.all,
      ),
    );
  }
}

ProviderContainer _singleCategory({
  required bool liveFirst,
  Set<String>? server,
  List<Games>? games,
  List<Override> overrides = const [],
}) {
  final rows = games ?? _rows();
  final container = ProviderContainer(
    overrides: [
      combinedCategorySelectedProvider.overrideWithValue(false),
      tourDetailScreenProviderOverride(_event()),
      // No round metadata: the rounds come from the rows.
      gamesAppBarTourIdProvider.overrideWith((ref) => null),
      liveRoundsIdProvider.overrideWith(
        (ref) => const Stream<List<String>>.empty(),
      ),
      gamesTourProvider.overrideWith((ref, tourId) => _LoadedRows(rows)),
      knockoutTournamentStateProvider.overrideWith(
        (ref, tourId) => const KnockoutTournamentState.empty(),
      ),
      gamesPinProviderOverride(const GamesPinState(hasResolvedAutoPins: true)),
      gamesTourScreenProvider.overrideWith(
        (ref) => _Screen(
          ref: ref,
          games: [for (final row in rows) GamesTourModel.fromGame(row)],
          liveFirst: liveFirst,
        ),
      ),
      eventLiveGameIdsProvider.overrideWith(
        (ref, scope) => FakeLiveGameIds(server),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  // Kept alive as the Games list keeps it.
  final subscription = container.listen(gamesTourGroupedProvider, (_, _) {});
  addTearDown(subscription.close);
  return container;
}

List<String> _singleOrder(ProviderContainer container) {
  final grouped = container.read(gamesTourGroupedProvider);
  return _ids(grouped.gamesByRound.values.expand((games) => games));
}

// ---------------------------------------------------------------------------
// Combined

const _categories = [
  CombinedCategory(tourId: 'open', label: 'Open', avgElo: 2700, order: 0),
  CombinedCategory(tourId: 'women', label: 'Women', avgElo: 2500, order: 1),
];

ProviderContainer _combined({required bool liveFirst, Set<String>? server}) {
  final sections = buildCombinedRoundSections(
    categories: _categories,
    gamesByTourId: {
      for (final category in _categories)
        category.tourId: [
          for (final row in _rows(tourId: category.tourId))
            GamesTourModel.fromGame(row),
        ],
    },
    roundsByTourId: const {},
    liveRoundIds: const [],
  );
  final container = ProviderContainer(
    overrides: [
      combinedCategorySelectedProvider.overrideWithValue(true),
      combinedCategoriesProvider.overrideWithValue(
        const CombinedCategories(_categories),
      ),
      combinedRoundSectionsProvider.overrideWithValue(
        CombinedRoundSections(
          isLoading: false,
          error: null,
          sections: sections,
          pinnedGameIds: const [],
          searchQuery: '',
          hasUnscheduledRounds: false,
        ),
      ),
      gamesListViewModeProvider.overrideWithValue(
        GamesListViewMode.values.first,
      ),
      eventLiveGameIdsProvider.overrideWith(
        (ref, scope) => FakeLiveGameIds(server),
      ),
    ],
  );
  addTearDown(container.dispose);
  if (liveFirst) {
    for (final category in _categories) {
      container.read(gameDisplayModeProvider(category.tourId).notifier).state =
          GameDisplayMode.hideFinishedGames;
    }
  }
  final subscription = container.listen(
    combinedGamesPresentationProvider,
    (_, _) {},
  );
  addTearDown(subscription.close);
  return container;
}

/// Each category's boards, in the order Combined lists them.
Map<String, List<String>> _combinedOrder(ProviderContainer container) {
  final games = container
      .read(combinedGamesPresentationProvider)
      .gamesByRound
      .values
      .expand((games) => games);
  return {
    for (final category in _categories)
      category.tourId: _ids(
        games.where((game) => game.tourId == category.tourId),
      ),
  };
}

// ---------------------------------------------------------------------------
// What to watch

/// `playersOnFire` as it was written first, every performance added up anew.
Map<String, Map<String, int>> _onFireAddedUp(List<List<WatchGame>> rounds) {
  final appearances = <String, int>{};
  for (final game in rounds.expand((round) => round)) {
    for (final side in [game.white, game.black]) {
      appearances[side.key] = (appearances[side.key] ?? 0) + 1;
    }
  }
  final everyRound = appearances.values
      .where((count) => count >= rounds.length)
      .length;
  final missingAllowed = everyRound >= appearances.length * 0.9 ? 1 : 0;
  final seen = <String, int>{};
  final results = <String, List<(double, int)>>{};
  final onFire = <String, Map<String, int>>{};
  for (final (index, round) in rounds.indexed) {
    for (final game in round) {
      for (final side in [game.white, game.black]) {
        seen[side.key] = (seen[side.key] ?? 0) + 1;
        final list = results[side.key] ??= [];
        final points = game.pointsOf(side);
        if (points != null && game.played) {
          list.add((points, game.opponentOf(side).rating));
        }
        final rated = [...list.where((game) => game.$2 > 0)];
        if (side.rating <= 0 ||
            rated.length < 4 ||
            seen[side.key]! < index + 1 - missingAllowed) {
          continue;
        }
        final score = rated.fold(0.0, (sum, game) => sum + game.$1);
        final share = score / rated.length;
        final above = share >= 1
            ? 800
            : share <= 0
            ? -800
            : 400 * (2 * share - 1);
        final average =
            rated.fold(0, (sum, game) => sum + game.$2) / rated.length;
        final above200 = (average + above + .5).floor() - side.rating;
        if (score * 2 >= rated.length && above200 >= 200) {
          (onFire[game.id] ??= {})[side.key] = above200;
        }
      }
    }
  }
  return onFire;
}

/// The phone's saved settings, and how often they were read.
class _Settings implements AppDatabase {
  _Settings(this.saved);
  final Map<String, bool> saved;
  int reads = 0;

  @override
  Future<List<String>> trueKeys(String prefix) async {
    reads++;
    return [
      for (final MapEntry(:key, :value) in saved.entries)
        if (value && key.startsWith(prefix)) key,
    ];
  }

  @override
  Future<void> setBool(String key, bool value) async => saved[key] = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('One category: Live first lifts the server\'s games in play', () {
    test('the board the server has in play leads, a leftover `*` stays '
        'in its place', () {
      final container = _singleCategory(
        liveFirst: true,
        server: const {'tour-1-b'},
      );
      expect(_singleOrder(container), ['tour-1-b', 'tour-1-a', 'tour-1-c']);
      // What the capsule counts is what was lifted.
      expect(container.read(eventGamesLiveIdsProvider), {'tour-1-b'});
      expect(container.read(eventGamesLiveCountProvider), 1);
    });

    test('a new answer moves the boards with it', () {
      final container = _singleCategory(
        liveFirst: true,
        server: const {'tour-1-b'},
      );
      final poll =
          container.read(
                eventLiveGameIdsProvider(
                  EventLiveGamesScope(const ['tour-1']),
                ).notifier,
              )
              as FakeLiveGameIds;

      poll.answer(const {'tour-1-a'});
      expect(_singleOrder(container), ['tour-1-a', 'tour-1-b', 'tour-1-c']);

      // A finish the list already shows is never lifted.
      poll.answer(const {'tour-1-c'});
      expect(_singleOrder(container), ['tour-1-a', 'tour-1-b', 'tour-1-c']);
      expect(container.read(eventGamesLiveCountProvider), 0);
    });

    test('until the server answers, the rows decide', () {
      final container = _singleCategory(liveFirst: true);
      // Both `*` rows lead, in board order.
      expect(_singleOrder(container), ['tour-1-a', 'tour-1-b', 'tour-1-c']);
      expect(container.read(eventGamesLiveCountProvider), isNull);
    });

    test('off, the server\'s set changes nothing', () {
      final container = _singleCategory(
        liveFirst: false,
        server: const {'tour-1-c'},
      );
      expect(_singleOrder(container), ['tour-1-a', 'tour-1-b', 'tour-1-c']);
    });
  });

  group('Combined: Live first lifts every category\'s games in play', () {
    test('each category\'s board in play leads its section', () {
      final container = _combined(
        liveFirst: true,
        server: const {'open-b', 'women-b'},
      );
      expect(_combinedOrder(container), {
        'open': ['open-b', 'open-a', 'open-c'],
        'women': ['women-b', 'women-a', 'women-c'],
      });
      expect(container.read(eventGamesLiveCountProvider), 2);
    });

    test('until the server answers, the rows decide', () {
      final container = _combined(liveFirst: true);
      expect(_combinedOrder(container), {
        'open': ['open-a', 'open-b', 'open-c'],
        'women': ['women-a', 'women-b', 'women-c'],
      });
    });

    test('off, the server\'s set changes nothing', () {
      final container = _combined(
        liveFirst: false,
        server: const {'open-c', 'women-c'},
      );
      expect(_combinedOrder(container), {
        'open': ['open-a', 'open-b', 'open-c'],
        'women': ['women-a', 'women-b', 'women-c'],
      });
    });
  });

  group('What to watch counts as chessever.com does:', () {
    final start = DateTime.utc(2026, 12, 28, 11);
    WatchSide player(int id, int rating, {String fed = 'NOR'}) =>
        WatchSide(name: 'P$id', fideId: id, rating: rating, federation: fed);
    // Player 1 beats somebody stronger in every round but [lost].
    List<WatchGame> event({
      required int rounds,
      int? lost,
      Set<int> missing = const {},
    }) => [
      for (var round = 1; round <= rounds; round++)
        WatchGame(
          id: missing.contains(round) ? 'other$round' : 'r$round',
          roundId: 'round-$round',
          roundStart: start.add(Duration(hours: round)),
          white: player(missing.contains(round) ? 200 + round : 1, 2300),
          black: player(100 + round, 2500, fed: 'GER'),
          whitePoints: round == lost ? 0 : 1,
        ),
    ];

    test('on fire needs every round so far', () {
      final onFire = playersOnFire(event(rounds: 6));
      expect(onFire.keys, ['r4', 'r5', 'r6']);
      expect(onFire['r4'], {'fide:1': 1000});
      // Only some boards were broadcast: the missing game may be a loss.
      expect(playersOnFire(event(rounds: 6, missing: {3})), isEmpty);
    });

    test('on fire in a chess.com event', () {
      // As they are added afterwards: only the first round has a start time.
      // Every board is there, so round 3 was sat out.
      final games = [
        for (final game in event(rounds: 6, missing: {3}))
          WatchGame(
            id: 'chess.com:${game.id}',
            roundId: game.roundId,
            roundStart: game.roundId == 'round-1' ? game.roundStart : null,
            white: game.white,
            black: game.black,
            whitePoints: game.whitePoints,
            lastMoveAt: game.roundStart!.add(const Duration(minutes: 9)),
          ),
      ];
      Set<String> flames(Map<int, int>? best) =>
          playersOnFire(games.reversed, bestRatings: best).keys.toSet();
      expect(flames(const {}), {'chess.com:r5', 'chess.com:r6'});
      // Better than the old rating beside the name says.
      expect(flames(const {1: 3200}), isEmpty);
      expect(flames(null), isEmpty);
    });

    test('a chess.com event has chess.com ratings, its games keep FIDE', () {
      // 3+0 Thursday, 24 December 2026: round 1 came with chess.com's
      // ratings, the other rounds with none of them. Chess.com's own page had
      // Tahmasebi at 3130 before round 2.
      Games game(int round, {int? mine, int? theirs, String? result}) =>
          Games.fromJson({
            'id': 'chess.com:$round',
            'round_id': 'round-$round',
            'round_slug': 'round-$round',
            'tour_id': 'tour-1',
            'tour_slug': 'tour-1',
            'status': result ?? '*',
            'last_move_time': DateTime.utc(
              2026,
              12,
              24,
              18,
              round * 7,
            ).toIso8601String(),
            'players': [
              for (final (name, id, fide, online) in [
                ('Tahmasebi, Hamidreza', 12537527, 2327, mine),
                ('P$round', round, 2300, theirs),
              ])
                {
                  'name': name,
                  'fideId': id,
                  'rating': fide,
                  'onlineRating': ?online,
                },
            ],
          });
      final container = _singleCategory(
        liveFirst: false,
        games: [
          game(3, theirs: 2800),
          // Ended while the page was open: a result without a move.
          game(1, mine: 3145, theirs: 2657, result: '0-1'),
          game(2, theirs: 2604, result: '0-1'),
        ],
      );
      final shown = eventOnlineRatingsProvider('tour-1');
      addTearDown(container.listen(shown, (_, _) {}).close);
      final online = container.read(shown)!;
      const me = 'fide:12537527';
      expect(
        [for (var n = 1; n <= 3; n++) online.ratingIn('chess.com:$n', me)],
        [3145, 3130, 3115],
      );
      expect(online.changeIn('chess.com:1', me), -15);
      expect(online.runOf(me)!.start, 3145);
      // What leaves the event, also through the saved copy of the list.
      final kept = Games.fromJson(
        container.read(gamesTourProvider('tour-1')).value!.last.toJson(),
      );
      expect(GamesTourModel.fromGame(kept).whitePlayer.rating, 2327);
      expect(kept.players!.last.onlineRating, 2604);
    });

    test('a chess.com game on Home has the ratings of its event', () async {
      const me = 'fide:2016192';
      final results = _EventResults([
        _onlineGame(1, mine: 3422, theirs: 2900, result: '1-0'),
      ]);
      final container = ProviderContainer(
        overrides: [
          gameRepositoryProvider.overrideWithValue(results),
          roundRepositoryProvider.overrideWithValue(results),
        ],
      );
      addTearDown(container.dispose);
      Future<EventOnlineRatings?> round(int round) => container.read(
        eventRoundRatingsProvider((
          tourId: 'tour-1',
          roundId: 'round-$round',
        )).future,
      );

      expect((await round(1))!.ratingIn('chess.com:1', me), 3422);
      // The next round came after the event was read.
      results.games.add(_onlineGame(2, theirs: 3000));
      final second = await round(2);
      expect(
        second!.ratingIn('chess.com:2', me),
        second.runOf(me)!.now,
      );
      expect(second.runOf(me)!.change, greaterThan(0));
      await round(2);
      results.games
        ..[1] = _onlineGame(2, theirs: 3000, result: '0-1')
        ..add(_onlineGame(3, theirs: 3100));
      final third = (await round(3))!;
      results.games
        ..[2] = _onlineGame(3, theirs: 3100, result: '1-0')
        ..add(_onlineGame(4));
      final fourth = (await round(4))!;
      // As if every game was read each time.
      final whole = onlineRatingsOf([
        for (final (i, game) in results.games.indexed)
          watchGameOf(
            game,
            roundStart: DateTime.utc(2026, 12, 31, 20, (i + 1) * 7),
          )!,
      ])!;
      expect(
        third.ratingIn('chess.com:3', me),
        whole.ratingIn('chess.com:3', me),
      );
      expect(
        fourth.ratingIn('chess.com:4', me),
        whole.ratingIn('chess.com:4', me),
      );
      expect(results.read, [
        ['chess.com:1'],
        ['chess.com:1', 'chess.com:2'],
        ['chess.com:2', 'chess.com:3'],
        ['chess.com:3', 'chess.com:4'],
      ], reason: 'the new round and the one before it, once each');
    });

    test('an event without chess.com ratings is not read for a card', () async {
      final results = _EventResults([
        for (var n = 1; n <= 3; n++) _onlineGame(n, result: '1-0'),
      ]);
      final container = ProviderContainer(
        overrides: [
          gameRepositoryProvider.overrideWithValue(results),
          roundRepositoryProvider.overrideWithValue(results),
        ],
      );
      addTearDown(container.dispose);
      for (var n = 1; n <= 3; n++) {
        final round = (tourId: 'tour-1', roundId: 'round-$n');
        final shown = eventRoundRatingsProvider(round);
        expect(await container.read(shown.future), isNull);
      }
      expect((results.asked, results.read.length), (1, 0));
    });

    test('on fire is what adding up every performance gives', () {
      for (var seed = 0; seed < 20; seed++) {
        final random = Random(seed);
        final ratings = [
          for (var i = 0; i < 40; i++)
            i % 13 == 0 ? 0 : 2000 + random.nextInt(700),
        ];
        final rounds = <List<WatchGame>>[];
        for (var round = 0; round < 12; round++) {
          final order = [for (var i = 0; i < 40; i++) i]..shuffle(random);
          rounds.add([
            for (var board = 0; board < 20; board++)
              // A bye now and then: often in some events, rarely in others.
              if (random.nextInt(seed.isEven ? 200 : 15) != 0)
                WatchGame(
                  id: '$round-$board',
                  roundId: '$round',
                  roundStart: start.add(Duration(minutes: round * 20)),
                  white: player(order[board * 2], ratings[order[board * 2]]),
                  black: player(
                    order[board * 2 + 1],
                    ratings[order[board * 2 + 1]],
                  ),
                  whitePoints: random.nextInt(20) == 0
                      ? null
                      : random.nextInt(3) / 2,
                  played: random.nextInt(20) != 0,
                ),
          ]);
        }
        final expected = _onFireAddedUp(rounds);
        expect(expected, isNotEmpty);
        // In any order, as the rows of a page come.
        expect(
          playersOnFire(rounds.reversed.expand((round) => round)),
          expected,
          reason: 'seed $seed',
        );
      }
    });

    test('a won upset stays, and a loss takes the shield at once', () {
      Map<WatchFilter, Set<String>> matches(List<WatchGame> games) =>
          watchMatchesOfGames(
            games,
            reader: const WatchReader(favorites: {'fide:103'}, country: 'DE'),
            onFire: const {},
            unbeaten: unbeatenPlayers(games, const {1: 17}),
          );
      final won = matches(event(rounds: 3));
      expect(won[WatchFilter.upsets], {'r1', 'r2', 'r3'});
      expect(won[WatchFilter.unbeaten], {'r1', 'r2', 'r3'});
      expect(won[WatchFilter.favorites], {'r3'});
      // FIDE writes GER where the reader's country is DE.
      expect(won[WatchFilter.countrymen], {'r1', 'r2', 'r3'});
      final lost = matches(event(rounds: 3, lost: 3));
      expect(lost[WatchFilter.upsets], {'r1', 'r2'});
      expect(lost[WatchFilter.unbeaten], isEmpty);
    });

    test('a result read before the moves counts, a forfeit does not', () {
      Games row(String id, String status, {String? move}) => Games(
        id: id,
        roundId: 'r',
        roundSlug: 'r',
        tourId: 't',
        tourSlug: 't',
        players: [
          for (final (n, rating) in [(1, 2600), (2, 2400)])
            Player(
              name: '$id$n',
              title: '',
              rating: rating,
              fideId: id == 'a' ? n : n + 10,
              fed: 'NOR',
              clock: 0,
              team: '',
            ),
        ],
        status: status,
        lastMove: move,
      );
      WhatToWatchNotifier page() {
        final notifier = WhatToWatchNotifier(
          now: () => start.add(const Duration(minutes: 40)),
        )..setShields(const {1: 17});
        addTearDown(notifier.dispose);
        return notifier;
      }

      void set(WhatToWatchNotifier page, List<Games> games) =>
          page.setGames(games, roundStarts: {'r': start});

      // Seen before it began: its result is of a game that was played.
      final open = page();
      set(open, [row('a', '*'), row('b', '*', move: 'e2e4')]);
      expect(open.state.unbeaten, {1: 17});
      set(open, [row('a', '0-1'), row('b', '*', move: 'e2e4')]);
      expect(open.state.unbeaten, isEmpty);
      expect(open.state.gamesOf(WatchFilter.upsets), {'a'});
      // Loaded among games with moves, a result without one is a forfeit.
      final late = page();
      set(late, [row('a', '0-1'), row('b', '*', move: 'e2e4')]);
      expect(late.state.unbeaten, {1: 17});
      expect(late.state.gamesOf(WatchFilter.upsets), isEmpty);
    });

    test('a lost game is not under Unbeaten once the player has a run', () {
      // Lost the first round, then not one of the next twelve.
      final games = event(rounds: 13, lost: 1);
      final unbeaten = unbeatenPlayers(games, const {1: 17});
      expect(unbeaten, {1: 12});
      expect(
        watchMatchesOfGames(
          games,
          reader: const WatchReader(),
          onFire: const {},
          unbeaten: unbeaten,
        )[WatchFilter.unbeaten],
        {for (var round = 2; round <= 13; round++) 'r$round'},
      );
    });

    test('a chip stands only for boards the list shows', () {
      const watch = WhatToWatchState(
        selected: WatchFilter.onFire,
        matches: {
          WatchFilter.favorites: {'a', 'elsewhere'},
          WatchFilter.countrymen: {'a', 'b', 'c'},
          WatchFilter.upsets: {'b'},
        },
      );
      Map<WatchFilter, int> chips({
        WatchFilter? selected = WatchFilter.onFire,
        bool hidesResults = false,
      }) => {
        for (final chip in watchChipsOf(
          watchCountsOf(watch.matches, const ['a', 'b', 'c', 'd']),
          selected: selected,
          hidesResults: hidesResults,
        ))
          chip.filter: chip.count,
      };
      // Most of the field shares the country; the picked one stays at 0.
      expect(chips(), {
        WatchFilter.favorites: 1,
        WatchFilter.onFire: 0,
        WatchFilter.upsets: 1,
      });
      // Picked before the field became so: it counts the boards it lists.
      expect(chips(selected: WatchFilter.countrymen), {
        WatchFilter.favorites: 1,
        WatchFilter.countrymen: 3,
        WatchFilter.upsets: 1,
      });
      // No Spoilers: upsets, form and a lost shield would tell results, and a
      // filter picked before goes with them.
      expect(chips(hidesResults: true).keys, [WatchFilter.favorites]);
      // One big round is enough, many small ones are not.
      expect(offersWhatToWatch(const [3, 12, 1]), isTrue);
      expect(offersWhatToWatch(const [11, 11, 11]), isFalse);
    });

    test('No Spoilers covers pages of results until they are asked for', () async {
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(
            _Settings({'event_no_spoilers_a': true}),
          ),
        ],
      );
      addTearDown(container.dispose);
      bool? covered(String ids) =>
          container.read(eventResultsCoveredProvider(ids));
      container
        ..listen(eventResultsCoveredProvider('a'), (_, _) {})
        ..listen(eventResultsCoveredProvider('a,b'), (_, _) {})
        ..listen(eventResultsCoveredProvider('b'), (_, _) {});
      // Neither the results nor the cover flash while the choice is read.
      expect(covered('b'), isNull);
      await pumpEventQueue();
      expect(covered('b'), isFalse);
      expect(covered('a'), isTrue);
      expect(covered('a,b'), isTrue);

      container.read(eventResultsShownProvider.notifier).state = {'a'};
      expect(covered('a,b'), isFalse);
      // Turned on again, it hides them again.
      await container.read(eventNoSpoilersProvider('a').notifier).setEnabled(true);
      expect(covered('a'), isTrue);
    });

    test('No Spoilers reaches the stages that are tours of their own', () async {
      final detail = _event();
      final container = ProviderContainer(
        overrides: [
          combinedCategorySelectedProvider.overrideWithValue(false),
          tourDetailScreenProviderOverride(
            TourDetailViewModel(
              aboutTourModel: detail.aboutTourModel,
              liveTourIds: const [],
              tours: [
                ...detail.tours,
                TourModel(
                  tour: Tour.virtual(
                    id: 'semis',
                    name: 'Semifinals',
                    slug: 'semis',
                    dates: const [],
                    players: const [],
                  ),
                  roundStatus: RoundStatus.ongoing,
                ),
              ],
            ),
          ),
          gamesAppBarTourIdProvider.overrideWith((ref) => null),
          appDatabaseProvider.overrideWithValue(AppDatabase.instance),
        ],
      );
      addTearDown(container.dispose);
      container.listen(eventSpoilerTourIdsProvider, (_, _) {});
      container.read(gamesAppBarProvider.notifier).state = const AsyncData(
        GamesAppBarViewModel(
          gamesAppBarModels: [
            GamesAppBarModel(
              id: '$kKnockoutStagePrefix-semis',
              name: 'Semifinals',
              startsAt: null,
              roundStatus: RoundStatus.ongoing,
            ),
          ],
          selectedId: '$kKnockoutStagePrefix-semis',
        ),
      );
      await container.pump();
      expect(container.read(eventSpoilerTourIdsProvider), ['tour-1', 'semis']);
    });

    test('a filter runs over every round and gives the reader back', () {
      // Followed: a player on board 1 of rounds 1 and 2, nobody in round 3.
      final games = [
        for (final (round, boards) in [(1, 12), (2, 3), (3, 2)])
          for (var board = 1; board <= boards; board++)
            _row('r$round-$board', board: board, round: round, finished: true),
      ];
      String followed(String game) => watchPlayerKey(
        fideId: _player('$game White').fideId,
        name: '$game White',
      );
      final container = _singleCategory(
        liveFirst: false,
        games: games,
        overrides: [
          whatToWatchTourIdProvider.overrideWithValue('tour-1'),
          gamesListViewModeProvider.overrideWithValue(
            GamesListViewMode.gamesCard,
          ),
          watchReaderProvider.overrideWithValue(
            WatchReader(favorites: {followed('r1-1'), followed('r2-1')}),
          ),
          appDatabaseProvider.overrideWithValue(_Settings({})),
        ],
      );
      for (final provider in [
        gamesTourListPresentationProvider,
        whatToWatchChipsProvider,
      ]) {
        addTearDown(container.listen(provider, (_, _) {}).close);
      }
      String round(int number) => 'round-$number-tour-1';
      GamesTourListPresentation list() =>
          container.read(gamesTourListPresentationProvider);
      WhatToWatchNotifier watch() =>
          container.read(whatToWatchProvider('tour-1').notifier);
      final folds = container.read(roundExpansionProvider.notifier);

      // Round 3, the first in the list, is folded, and the reader is at the
      // second board of round 2.
      folds.collapseRound(round(3));
      final folded = container.read(roundExpansionProvider);
      final everyGame = list().gamesByRound;
      final index = list().layout.itemIndexForGameId('r2-2')!;
      final before = gamesListPlaceAt(
        list().layout,
        ListResumePoint(index: index, alignment: -.25),
      );
      expect(container.read(whatToWatchChipsProvider), [
        (filter: WatchFilter.favorites, count: 2),
      ]);

      watch().toggle(WatchFilter.favorites);
      folds.expandAll([for (var n = 1; n <= 3; n++) round(n)]);
      expect(_ids(list().layout.orderedGames).toSet(), {'r1-1', 'r2-1'});
      expect(list().layout.roundHeaderIndex(round(3)), isNull);
      // The live channels are grouped by this very map.
      expect(identical(list().gamesByRound, everyGame), isTrue);

      // With every round open again, an index would point elsewhere.
      watch().clear();
      expect(list().layout.itemIndexForGameId('r2-2'), isNot(index));
      folds.restore(folded);
      ListResumePoint? after() => gamesListPointAfterWatch(
        list().layout,
        before: before,
        pickedRound: watch().pickedRound,
      );
      expect(after(), ListResumePoint(index: index, alignment: -.25));

      // A round picked by hand under the filter is where the reader goes.
      watch().toggle(WatchFilter.favorites);
      pickRoundUnderWatch(container.read, round(1));
      expect(watch().state.selected, WatchFilter.favorites);
      watch().clear();
      expect(after()!.index, list().layout.roundHeaderIndex(round(1)));
      // One without a match takes the filter off at once.
      watch().toggle(WatchFilter.favorites);
      expect(watch().pickedRound, isNull);
      pickRoundUnderWatch(container.read, round(3));
      expect(container.read(whatToWatchFilterProvider), isNull);
      expect(after()!.index, list().layout.roundHeaderIndex(round(3)));
    });

    // Player 1 beats somebody stronger in each of six rounds.
    List<Games> rows({int rounds = 6}) => [
      for (var round = 1; round <= rounds; round++)
        Games(
          id: 'g$round',
          roundId: 'r$round',
          roundSlug: 'r$round',
          tourId: 't',
          tourSlug: 't',
          players: [
            for (final (id, rating, fed) in [
              (1, 2300, 'NOR'),
              (100 + round, 2500, 'GER'),
            ])
              Player(
                name: 'P$id',
                title: '',
                rating: rating,
                fideId: id,
                fed: fed,
                clock: 0,
                team: '',
              ),
          ],
          status: '1-0',
          lastMove: 'e2e4',
        ),
    ];
    final starts = {
      for (var round = 1; round <= 6; round++)
        'r$round': start.add(Duration(minutes: round * 20)),
    };

    test('a change reads only the filters it is about', () {
      final page = WhatToWatchNotifier(
        now: () => start.add(const Duration(hours: 3)),
      );
      addTearDown(page.dispose);
      final games = rows();
      page.setGames(games, roundStarts: const {});
      // Without the order of the rounds nobody is on fire yet.
      expect(page.state.onFire, isEmpty);
      page.setGames(games, roundStarts: starts);
      expect(page.state.gamesOf(WatchFilter.onFire), {'g4', 'g5', 'g6'});
      expect(page.state.gamesOf(WatchFilter.upsets), hasLength(6));

      void changes(void Function() change, Set<WatchFilter> changed) {
        final before = page.state;
        change();
        for (final filter in WatchFilter.values) {
          expect(
            identical(page.state.gamesOf(filter), before.gamesOf(filter)),
            !changed.contains(filter),
            reason: filter.name,
          );
        }
        expect(identical(page.state.onFire, before.onFire), isTrue);
      }

      changes(
        () => page.setReader(
          const WatchReader(
            favorites: {'fide:103', 'name:p104'},
            country: 'DE',
          ),
        ),
        {WatchFilter.favorites, WatchFilter.countrymen},
      );
      expect(page.state.gamesOf(WatchFilter.favorites), {'g3', 'g4'});
      expect(page.state.gamesOf(WatchFilter.countrymen), hasLength(6));
      changes(() => page.setShields(const {106: 12}), const {});
      expect(page.state.unbeaten, isEmpty);
      changes(() => page.setShields(const {1: 12}), {WatchFilter.unbeaten});
      expect(page.state.gamesOf(WatchFilter.unbeaten), hasLength(6));

      final matches = page.state.matches;
      page.toggle(WatchFilter.onFire);
      expect(page.state.selected, WatchFilter.onFire);
      expect(identical(page.state.matches, matches), isTrue);
      page.clear();
      expect(page.state.selected, isNull);
      // The next poll brings the same results: nothing to draw again.
      final before = page.state;
      page.setGames([...games], roundStarts: starts);
      expect(identical(page.state, before), isTrue);

      // One round of the event says nothing about a performance: the flames
      // stay as they were, and a first look at one round has none.
      expect(before.complete, isTrue);
      page.setGames([games.last], roundStarts: starts, complete: false);
      expect(identical(page.state.onFire, before.onFire), isTrue);
      expect(page.state.complete, isFalse);
      final cold = WhatToWatchNotifier();
      addTearDown(cold.dispose);
      cold.setGames(games, roundStarts: starts, complete: false);
      expect(cold.state.onFire, isEmpty);
    });

    test('a saved event stays whole only with every round that began', () {
      bool whole(List<Games> saved, {Duration at = const Duration(hours: 3)}) =>
          savedCatalogStaysComplete(
            saved: saved,
            freshRoundIds: const {'r6'},
            roundStarts: starts,
            now: start.add(at),
          );
      expect(whole(rows(rounds: 5)), isTrue);
      expect(whole(rows()), isTrue);
      // The first visit has only the round just read.
      expect(whole(const []), isFalse);
      // Away for a round: its results are missing.
      expect(whole(rows(rounds: 4)), isFalse);
      expect(whole(rows(rounds: 4), at: const Duration(minutes: 90)), isTrue);
      // Left while a round was still played.
      final left = rows(rounds: 5);
      left.last = left.last.copyWith(status: '*');
      expect(whole(left), isFalse);
    });

    test('No Spoilers is known at once after the first event', () async {
      final settings = _Settings({
        'event_no_spoilers_a': true,
        'event_no_spoilers_b': false,
      });
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(settings)],
      );
      addTearDown(container.dispose);
      EventNoSpoilersState of(String id) =>
          container.read(eventNoSpoilersProvider(id));
      // Nothing is shown before the phone was read.
      expect(of('first').isLoading, isTrue);
      await container.read(eventNoSpoilersFlagsProvider).read();
      await null;
      expect(of('first').isLoading, isFalse);
      for (final (id, hidden) in [('a', true), ('b', false), ('new', false)]) {
        expect(of(id).isLoading, isFalse, reason: id);
        expect(of(id).enabled, hidden, reason: id);
      }
      expect(settings.reads, 1);
      // A choice outlasts its page.
      await container.read(eventNoSpoilersProvider('b').notifier).toggle();
      container.invalidate(eventNoSpoilersProvider('b'));
      expect(of('b').enabled, isTrue);
      expect(settings.saved['event_no_spoilers_b'], isTrue);
    });
  });
}
