import 'dart:async';

import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/standings/utils/scorecard_name_actions.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The player profile's Games tab under its full-page search: the list,
/// its toolbar and its folds are the tab's own, before, during and after.

const _key = PlayerProfileKey(
  playerName: 'Carlsen, Magnus',
  source: PlayerProfileDataSource.twic,
);

void main() {
  // The name's share coachmark opens the app database on first paint, and
  // that open only times out under the test binding. Park one claim in a
  // clock that never runs: the coachmark then stays claimed for this file.
  setUpAll(() {
    FakeAsync().run((_) => playerNameShareCoachmarkTracker.claim());
  });

  group('TWIC games under a search', () {
    test('a new query keeps the list on screen until its first page '
        'lands', () async {
      final pages = _Pages();
      final harness = _container(pages);
      final games = harness.notifier;
      await pages.settle();
      expect(_ids(harness.state), ['a1', 'a2', 'b1']);

      games.setSearchQuery('carl');
      // Asked, not answered: the whole list stays, marked as loading.
      expect(harness.state.isLoading, isTrue);
      expect(_ids(harness.state), ['a1', 'a2', 'b1']);
      expect(harness.state.totalCount, 3);

      await pages.settle();
      expect(harness.state.isLoading, isFalse);
      expect(_ids(harness.state), ['a2']);
      expect(harness.state.totalCount, 1);
    });

    test('clearing the query brings the list back as it was left, with no '
        'reload', () async {
      final pages = _Pages();
      final harness = _container(pages);
      await pages.settle();
      harness.notifier.setSearchQuery('carl');
      await pages.settle();
      final asked = pages.requests.length;

      harness.notifier.setSearchQuery('');

      expect(pages.requests, hasLength(asked));
      expect(harness.state.isLoading, isFalse);
      expect(harness.state.searchQuery, '');
      expect(_ids(harness.state), ['a1', 'a2', 'b1']);
      expect(harness.state.totalCount, 3);
    });

    test(
      'a search cleared after the filters changed reloads instead',
      () async {
        final pages = _Pages();
        final harness = _container(pages);
        await pages.settle();
        harness.notifier.setSearchQuery('carl');
        await pages.settle();
        harness.notifier.applyFilter(
          GameFilter(timeControl: GameTimeControlFilter.rapid),
        );
        await pages.settle();
        final asked = pages.requests.length;

        harness.notifier.setSearchQuery('');

        expect(pages.requests, hasLength(asked + 1));
        expect(harness.state.isLoading, isTrue);
      },
    );

    test('a failed new query is not shown over the old list; a failed '
        'refresh keeps it', () async {
      final pages = _Pages();
      final harness = _container(pages);
      await pages.settle();

      pages.failNext = true;
      await harness.notifier.refresh();
      expect(harness.state.error, isNotNull);
      expect(_ids(harness.state), ['a1', 'a2', 'b1']);

      pages.failNext = true;
      harness.notifier.setSearchQuery('carl');
      await pages.settle();
      expect(harness.state.error, isNotNull);
      expect(harness.state.allGames, isEmpty);
    });

    test("the list's own Clear keeps the search's words", () async {
      final pages = _Pages();
      final harness = _container(pages);
      await pages.settle();
      harness.notifier
        ..setSearchQuery('carl')
        ..setPlayerResultFilter(PlayerResultFilter.win);
      await pages.settle();
      expect(harness.state.filterSheetCount, 1);

      harness.notifier.clearFilter(keepSearchQuery: true);

      expect(harness.state.searchQuery, 'carl');
      expect(harness.state.filterSheetCount, 0);
    });
  });
}

List<String> _ids(PlayerProfileGamesState state) =>
    state.allGames.map((game) => game.gameId).toList();

/// TWIC pages: the whole list, or what a query matches. [hold] keeps the
/// next answer back until [release].
class _Pages {
  final List<PlayerProfileGamesState> requests = [];
  bool failNext = false;
  bool hold = false;
  Completer<void>? _held;

  /// The first page says more can come; the next one is empty and last.
  bool more = false;

  /// The page numbers asked for, in order.
  final List<int> pageNumbers = [];

  static final List<GamesTourModel> all = [
    _game('a1', event: 'Event A', white: 'Nakamura', day: 3),
    _game('a2', event: 'Event A', white: 'Carlsen', day: 2),
    _game('b1', event: 'Event B', white: 'Caruana', day: 1),
  ];

  Future<PlayerGamesTwicPage> load(
    PlayerProfileGamesState state,
    int pageNumber,
  ) async {
    requests.add(state);
    pageNumbers.add(pageNumber);
    if (hold) {
      hold = false;
      await (_held = Completer<void>()).future;
    }
    await Future<void>.delayed(Duration.zero);
    if (failNext) {
      failNext = false;
      throw StateError('offline');
    }
    final query = state.searchQuery.toLowerCase();
    final games = all
        .where(
          (game) =>
              query.isEmpty ||
              game.whitePlayer.name.toLowerCase().contains(query) ||
              game.blackPlayer.name.toLowerCase().contains(query),
        )
        .where(
          (game) =>
              state.playerResultFilter == PlayerResultFilter.all ||
              game.gameStatus == GameStatus.whiteWins,
        )
        // No blitz games on record.
        .where((_) => state.filter.timeControl != GameTimeControlFilter.blitz)
        .where((_) => !more || pageNumber == 0)
        .toList();
    return (
      games: games,
      hasMore: more && pageNumber == 0,
      nextPageNumber: pageNumber + 1,
      totalCount: more ? all.length : games.length,
    );
  }

  void release() => _held?.complete();

  /// Lets every page asked for so far land.
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }
}

class _Harness {
  _Harness(this.container);

  final ProviderContainer container;

  PlayerProfileGamesNotifier get notifier =>
      container.read(playerProfileGamesKeyProvider(_key).notifier);
  PlayerProfileGamesState get state =>
      container.read(playerProfileGamesKeyProvider(_key));
  PlayerProfileGamesState read() => state;
}

_Harness _container(_Pages pages) {
  final container = ProviderContainer(
    overrides: [
      playerProfileGamesKeyProvider.overrideWith(
        (ref, key) => PlayerProfileGamesNotifier(
          ref,
          key,
          debugTwicPageLoader: pages.load,
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.listen(playerProfileGamesKeyProvider(_key), (_, _) {});
  return _Harness(container);
}

GamesTourModel _game(
  String id, {
  required String event,
  required String white,
  required int day,
}) {
  return GamesTourModel(
    gameId: id,
    source: GameSource.twic,
    whitePlayer: _player(white),
    blackPlayer: _player('Black'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: '1',
    roundSlug: '1',
    tourId: event,
    // The canonical event name the profile groups by.
    pgn: '[Event "$event"]\n[Site "?"]\n\n1. e4 e5 1-0',
    lastMoveTime: DateTime.utc(2026, 11, day),
  );
}

PlayerCard _player(String name) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: 2700,
  countryCode: '',
  team: null,
);
