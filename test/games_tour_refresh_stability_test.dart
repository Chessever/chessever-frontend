import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/live_rounds_id_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _initialFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
const _afterE4 = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKB1R b KQkq - 0 1';

void main() {
  test('retains visible games across a transient empty refresh', () {
    final current = <Games>[_game('game-1')];

    final resolved = retainGamesAcrossTransientEmptyRefresh(
      current,
      const <Games>[],
    );

    expect(resolved, same(current));
  });

  test('accepts an authoritative non-empty refresh', () {
    final current = <Games>[_game('game-1')];
    final incoming = <Games>[_game('game-1'), _game('game-2')];

    final resolved = retainGamesAcrossTransientEmptyRefresh(current, incoming);

    expect(resolved, same(incoming));
  });

  test('keeps an initial empty result when no games were visible', () {
    const current = <Games>[];
    const incoming = <Games>[];

    final resolved = retainGamesAcrossTransientEmptyRefresh(current, incoming);

    expect(resolved, same(incoming));
  });

  group('hasBegun tracking', () {
    test('tracks move-zero begun games and prunes reset, moved, or deleted rows', () {
      final moveZero = _game('g1', roundId: 'r1');
      final otherRound = _game('g2', roundId: 'r2');
      final moved = _game('g3', roundId: 'r1', lastMove: 'e2e4', fen: _afterE4);

      expect(
        computeBegunTourGameIds(
          known: const {},
          held: [moveZero, otherRound, moved],
          safetyById: const {
            'g1': TourGameSafetyNetSnapshot(id: 'g1', hasBegun: false),
            'g3': TourGameSafetyNetSnapshot(id: 'g3', hasBegun: true),
          },
          whole: false,
        ),
        isEmpty,
      );

      final begun = computeBegunTourGameIds(
        known: const {},
        held: [moveZero, otherRound, moved],
        safetyById: const {
          'g1': TourGameSafetyNetSnapshot(id: 'g1', hasBegun: true),
          'g2': TourGameSafetyNetSnapshot(id: 'g2', hasBegun: true),
          'g3': TourGameSafetyNetSnapshot(id: 'g3', hasBegun: true),
        },
        whole: false,
      );
      expect(begun, {'g1', 'g2'});

      // Partial poll retains g2 from another round and drops g1 when reset.
      expect(
        computeBegunTourGameIds(
          known: begun,
          held: [moveZero, otherRound],
          safetyById: const {
            'g1': TourGameSafetyNetSnapshot(id: 'g1', hasBegun: false),
          },
          whole: false,
        ),
        {'g2'},
      );

      // Whole poll drops IDs absent from the snapshot (deleted games).
      expect(
        computeBegunTourGameIds(
          known: begun,
          held: [moveZero, otherRound],
          safetyById: const {
            'g1': TourGameSafetyNetSnapshot(id: 'g1', hasBegun: true),
          },
          whole: true,
        ),
        {'g1'},
      );

      // Once a move arrives, the ID leaves the out-of-band set.
      expect(
        computeBegunTourGameIds(
          known: begun,
          held: [
            _game('g1', roundId: 'r1', lastMove: 'd2d4', fen: _afterE4),
            otherRound,
          ],
          safetyById: const {
            'g1': TourGameSafetyNetSnapshot(id: 'g1', hasBegun: true),
            'g2': TourGameSafetyNetSnapshot(id: 'g2', hasBegun: true),
          },
          whole: true,
        ),
        {'g2'},
      );

      // Membership refresh prunes removed rows and rows with lastMove.
      expect(
        pruneBegunTourGameIds(
          known: {'g1', 'g2', 'deleted'},
          games: [
            _game('g1', roundId: 'r1', lastMove: 'e2e4', fen: _afterE4),
            otherRound,
            _game('g4', roundId: 'r2'),
          ],
          safetyById: const {
            'g4': TourGameSafetyNetSnapshot(id: 'g4', hasBegun: true),
          },
        ),
        {'g2', 'g4'},
      );
    });

    test('isEventBoardGameShown gates move-zero pairings and placeholders', () {
      final pairing = GamesTourModel.fromGame(_game('g1'));
      final placeholder = GamesTourModel.fromGame(
        _game('g2', whiteName: '?', blackName: 'TBD'),
      );
      final forfeit = GamesTourModel.fromGame(_game('g3', status: '1-0'));

      expect(isEventBoardGameShown(pairing), isFalse);
      expect(isEventBoardGameShown(pairing, begunGameIds: {'g1'}), isTrue);
      expect(isEventBoardGameShown(placeholder, begunGameIds: {'g2'}), isFalse);
      expect(isEventBoardGameShown(forfeit), isTrue);
    });

    test('multi-stage knockout shows sibling pairing only while begun', () async {
      final selectedRow = _game(
        'sel-1',
        tourId: 'selected-tour',
        roundId: 'r-sel',
        lastMove: 'e2e4',
        fen: _afterE4,
      );
      final siblingRow = _game(
        'sib-1',
        tourId: 'sibling-tour',
        roundId: 'r-sib',
      );
      final selectedTour = Tour(
        id: 'selected-tour',
        name: 'Cup | Semifinals',
        slug: 'cup-semifinals',
        info: TourInfo(format: 'Knockout'),
        createdAt: DateTime.utc(2026, 12, 1),
        url: '',
        tier: 0,
        dates: [DateTime.utc(2026, 12, 1), DateTime.utc(2026, 12, 2)],
        players: const [],
        groupBroadcastId: 'cup',
      );
      final siblingTour = Tour(
        id: 'sibling-tour',
        name: 'Cup | Finals',
        slug: 'cup-finals',
        info: TourInfo(format: 'Knockout'),
        createdAt: DateTime.utc(2026, 12, 3),
        url: '',
        tier: 0,
        dates: [DateTime.utc(2026, 12, 3), DateTime.utc(2026, 12, 4)],
        players: const [],
        groupBroadcastId: 'cup',
      );
      final detail = TourDetailViewModel(
        aboutTourModel: AboutTourModel.fromTour(selectedTour),
        liveTourIds: const ['selected-tour', 'sibling-tour'],
        tours: [
          TourModel(tour: selectedTour, roundStatus: RoundStatus.completed),
          TourModel(tour: siblingTour, roundStatus: RoundStatus.live),
        ],
      );
      final selectedModel = GamesTourModel.fromGame(selectedRow);
      final container = ProviderContainer(
        overrides: [
          tourDetailScreenProviderOverride(detail),
          gamesAppBarTourIdProvider.overrideWith((ref) => 'selected-tour'),
          roundRepositoryProvider.overrideWithValue(_FakeRounds()),
          roundMetadataChangesProvider.overrideWith(
            (ref, tourId) => const Stream<String>.empty(),
          ),
          liveRoundsIdProvider.overrideWith(
            (ref) => const Stream<List<String>>.empty(),
          ),
          gamesTourProvider.overrideWith(
            (ref, tourId) => _LoadedRows(
              tourId == 'sibling-tour' ? [siblingRow] : [selectedRow],
            ),
          ),
          knockoutTournamentStateProvider.overrideWith(
            (ref, tourId) => KnockoutTournamentState(
              isKnockout: true,
              isTeamEvent: false,
              stageName: null,
              allGames: [selectedModel],
            ),
          ),
          gamesPinProviderOverride(
            const GamesPinState(hasResolvedAutoPins: true),
          ),
          gamesTourScreenProvider.overrideWith(
            (ref) => _Screen(ref: ref, games: [selectedModel]),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(gamesTourGroupedProvider, (_, _) {});
      addTearDown(subscription.close);
      for (
        var i = 0;
        i < 50 &&
            !container.read(gamesAppBarProvider).hasValue &&
            !container.read(gamesAppBarProvider).hasError;
        i++
      ) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(
        container.read(gamesAppBarProvider).hasError,
        isFalse,
        reason: '${container.read(gamesAppBarProvider)}',
      );

      final initial = container.read(gamesTourGroupedProvider);
      expect(initial.isMultiStageKnockout, isTrue);
      expect(
        initial.gamesByRound['knockout-stage-sibling-tour'],
        isEmpty,
      );

      container.read(begunTourGamesProvider('sibling-tour').notifier).state = {
        'sib-1',
      };
      expect(
        container
            .read(gamesTourGroupedProvider)
            .gamesByRound['knockout-stage-sibling-tour']
            ?.map((g) => g.gameId),
        ['sib-1'],
      );

      container.read(begunTourGamesProvider('sibling-tour').notifier).state =
          const <String>{};
      expect(
        container
            .read(gamesTourGroupedProvider)
            .gamesByRound['knockout-stage-sibling-tour'],
        isEmpty,
      );
    });
  });
}

class _LoadedRows extends StateNotifier<AsyncValue<List<Games>>>
    implements GamesTourNotifier {
  _LoadedRows(List<Games> rows) : super(AsyncValue.data(rows));

  @override
  void noteRounds(Iterable<Round> rounds) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Screen extends GamesTourScreenProvider {
  _Screen({required super.ref, required List<GamesTourModel> games})
    : super.loading() {
    state = AsyncValue.data(
      GamesScreenModel(gamesTourModels: games, pinnedGamedIs: const []),
    );
  }
}

class _FakeRounds implements RoundRepository {
  Round _round(String id, String tourId, DateTime startsAt) => Round(
    id: id,
    slug: id,
    tourId: tourId,
    tourSlug: tourId,
    name: id,
    createdAt: startsAt,
    startsAt: startsAt,
    url: '',
  );

  @override
  Future<List<Round>> getRoundsByTourId(String tourId) async => [
    tourId == 'sibling-tour'
        ? _round('r-sib', 'sibling-tour', DateTime.utc(2026, 12, 3))
        : _round('r-sel', 'selected-tour', DateTime.utc(2026, 12, 1)),
  ];

  @override
  Future<Map<String, List<Round>>> getRoundsByTourIds(
    List<String> tourIds,
  ) async => {for (final id in tourIds) id: await getRoundsByTourId(id)};

  @override
  Future<Round?> getLatestRoundByLastMove(String tourId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Games _game(
  String id, {
  String tourId = 'tour-1',
  String roundId = 'round-5',
  String status = '*',
  String? lastMove,
  String? fen = _initialFen,
  String whiteName = 'White Player',
  String blackName = 'Black Player',
}) => Games(
  id: id,
  roundId: roundId,
  roundSlug: roundId,
  tourId: tourId,
  tourSlug: tourId,
  status: status,
  lastMove: lastMove,
  fen: fen,
  boardNr: 1,
  players: [
    Player(
      name: whiteName,
      title: 'GM',
      rating: 2700,
      fideId: 1,
      fed: 'NOR',
      clock: 600,
      team: '',
    ),
    Player(
      name: blackName,
      title: 'GM',
      rating: 2650,
      fideId: 2,
      fed: 'USA',
      clock: 600,
      team: '',
    ),
  ],
);
