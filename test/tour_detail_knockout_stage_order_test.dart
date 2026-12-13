// The Games tab's round order for a knockout, replayed on the event that
// broke it: 2026 Türkiye Satranç Şampiyonası (Turkish Championship), tour
// `iSldnVU7`, on 13 December 2026 at 13:22 UTC with Finals Game 2 in play.
//
// Before 40.5.8 the five "<Stage> | Eşitlik Bozma Maçları" tiebreak rounds
// were not read as tiebreaks. They fell into one "Other pairings" row, timed
// by the Finals' empty 16:00 tiebreak slot, so the Games tab opened on the
// tiebreaks of Round 1 to the Semifinals and the Final sat below them.
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_display_rounds.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:flutter_test/flutter_test.dart';

const _tourName = '2026 Türkiye Satranç Şampiyonası (Turkish Championship)';
const _liveFinalGame = 'oBTBMK8V';

DateTime _at(int day, int hour, int minute) =>
    DateTime.utc(2026, 12, day, hour, minute);

/// 13:22 UTC, 16:22 in Türkiye: GM Vasif's report.
final _reportTime = _at(13, 13, 22);

Round _round(
  String id,
  String name,
  String slug,
  DateTime? startsAt, {
  DateTime? createdAt,
}) => Round(
  id: id,
  slug: slug,
  tourId: 'iSldnVU7',
  tourSlug: '2026-turkiye-satranc-sampiyonas-turkish-championship',
  name: name,
  createdAt: createdAt ?? startsAt!,
  startsAt: startsAt,
  url: 'https://lichess.org/broadcast/t/$slug/$id',
);

/// `rounds` of tour `iSldnVU7` on production (starts_at = created_at).
final _publishedRounds = <Round>[
  _round('4QOOC8mL', 'Round 1 | Game 1', 'round-1-game-1', _at(4, 11, 15)),
  _round('6OjeXxtw', 'Round 1 | Game 2', 'round-1-game-2', _at(5, 11, 15)),
  _round(
    'XMFH3MHF',
    'Round 1 | Eşitlik Bozma Maçları',
    'round-1-esitlik-bozma-maclar',
    _at(5, 16, 0),
  ),
  _round(
    'RWUTa6AA',
    'Round of 16 | Game 1',
    'round-of-16-game-1',
    _at(6, 11, 15),
  ),
  _round(
    '1j5vkGZF',
    'Round of 16 | Game 2',
    'round-of-16-game-2',
    _at(7, 11, 30),
  ),
  _round(
    'Btoj7Up4',
    'Round of 16 | Eşitlik Bozma Maçları',
    'round-of-16-esitlik-bozma-maclar',
    _at(7, 16, 0),
  ),
  _round(
    'QYoa0FSo',
    'Quarterfinals | Game 1',
    'quarterfinals-game-1',
    _at(8, 11, 15),
  ),
  _round(
    'saTlFvYp',
    'Quarterfinals | Game 2',
    'quarterfinals-game-2',
    _at(9, 11, 15),
  ),
  _round(
    'TRHGyF8u',
    'Quarterfinals | Eşitlik Bozma Maçları',
    'quarterfinals-esitlik-bozma-maclar',
    _at(9, 16, 0),
  ),
  _round(
    'ghdYsx4p',
    'Semifinals | Game 1',
    'semifinals-game-1',
    _at(10, 11, 15),
  ),
  _round(
    'Bu283Lwp',
    'Semifinals | Game 2',
    'semifinals-game-2',
    _at(11, 11, 15),
  ),
  _round(
    'Y160LFZj',
    'Semifinals | Eşitlik Bozma Maçları',
    'semifinals-esitlik-bozma-maclar',
    _at(11, 16, 0),
  ),
  _round('ijtkAvJF', 'Finals | Game 1', 'finals-game-1', _at(12, 11, 15)),
  _round(_liveFinalGame, 'Finals | Game 2', 'finals-game-2', _at(13, 11, 15)),
  _round(
    'i6JHt6rW',
    'Finals | Eşitlik Bozma Maçları',
    'finals-esitlik-bozma-maclar',
    _at(13, 16, 0),
  ),
];

/// The four rounds with no start and no games that sat in the tour during
/// the report (since deleted by the data hub). Created that morning.
final _strayRounds = <Round>[
  _round(
    '3n3ANiqG',
    'Armageddon',
    'armageddon',
    null,
    createdAt: _at(13, 12, 50),
  ),
  _round(
    'Z46UuhvY',
    'Tiebreak 1 | Game 2',
    'tiebreak-1-game-2',
    null,
    createdAt: _at(13, 12, 50),
  ),
  _round(
    'RZiWkgBu',
    'Tiebreak 2 | Game 1',
    'tiebreak-2-game-1',
    null,
    createdAt: _at(13, 12, 50),
  ),
  _round(
    'dbi96OTz',
    'Tiebreak 2 | Game 2',
    'tiebreak-2-game-2',
    null,
    createdAt: _at(13, 12, 50),
  ),
];

/// Every round that had started by the report has boards; the Finals
/// tiebreak slot (16:00) and the stray rounds have none.
Set<String> _roundsWithGames(List<Round> rounds) => {
  for (final round in rounds)
    if (round.startsAt != null && !round.startsAt!.isAfter(_reportTime))
      round.id,
};

GamesAppBarModel _model(Round round, {required bool finalIsLive}) {
  final startsAt = round.startsAt;
  final RoundStatus status;
  if (round.id == _liveFinalGame) {
    status = finalIsLive ? RoundStatus.live : RoundStatus.ongoing;
  } else if (startsAt == null || startsAt.isAfter(_reportTime)) {
    status = RoundStatus.upcoming;
  } else {
    status = RoundStatus.completed;
  }
  return GamesAppBarModel(
    id: round.id,
    name: round.name,
    startsAt: startsAt,
    roundStatus: status,
    sourceRoundIds: [round.id],
  );
}

final _player = PlayerCard(
  name: 'Player',
  federation: 'TUR',
  title: 'GM',
  rating: 2500,
  countryCode: 'TR',
  team: null,
);

GamesTourModel _game(String roundId) => GamesTourModel(
  gameId: 'game-$roundId',
  whitePlayer: _player,
  blackPlayer: _player,
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: roundId == _liveFinalGame
      ? GameStatus.ongoing
      : GameStatus.whiteWins,
  roundId: roundId,
  roundSlug: roundId,
  tourId: 'iSldnVU7',
  lastMove: 'e2e4',
);

class _Event {
  _Event({required bool withStrayRounds, bool finalIsLive = true})
    : rounds = [..._publishedRounds, if (withStrayRounds) ..._strayRounds] {
    final withGames = _roundsWithGames(rounds);
    groups = groupSingleTourKnockoutSourceRounds(
      sourceRounds: rounds,
      roundModels: [
        for (final round in rounds) _model(round, finalIsLive: finalIsLive),
      ],
      gameRoundIds: withGames,
      tourName: _tourName,
    );
    stageRows = buildSingleTourKnockoutStageRows(groups, tourId: 'iSldnVU7');
    stages = [for (final row in stageRows) row.model];
    gamesByStage = {
      for (final stage in stages)
        stage.id: [
          for (final id in stage.sourceRoundIds)
            if (withGames.contains(id)) _game(id),
        ],
    };
  }

  final List<Round> rounds;
  late final List<SingleTourKnockoutStageGroup> groups;
  late final List<SingleTourKnockoutStageRow> stageRows;
  late final List<GamesAppBarModel> stages;
  late final Map<String, List<GamesTourModel>> gamesByStage;

  bool hasGames(GamesAppBarModel stage) =>
      gamesByStage[stage.id]?.isNotEmpty ?? false;

  /// The Games tab's list (`gamesTourDisplayRoundsProvider`).
  List<String> gamesTab() => [
    for (final stage in selectGamesTourDisplayRounds(
      rounds: stages,
      effectiveRounds: stages,
      gamesByRound: gamesByStage,
      upcomingPairingRoundIds: const {},
      isSearchMode: false,
      isMultiStageKnockout: true,
      now: _reportTime,
    ))
      stage.name,
  ];

  /// The app bar's date for a stage row (`GamesAppBarNotifier`).
  DateTime? eventDate(GamesAppBarModel stage) {
    final row = stageRows.singleWhere((row) => row.model.id == stage.id);
    return roundEventDate(
      stage,
      metaStartsAt: stage.startsAt,
      createdAt: row.createdAt,
      hasGames: hasGames(stage),
    );
  }

  /// The round picker's order (`GamesAppBarNotifier._sortRounds`).
  List<String> roundPicker() => [
    for (final stage in sortRoundsForDisplay(
      stages,
      resolveDate: eventDate,
      hasGames: hasGames,
      hasStartedActivity: hasGames,
      isRoundFullyPlayed: (stage) => (gamesByStage[stage.id] ?? const []).every(
        (game) => game.gameStatus.isFinished,
      ),
      now: _reportTime,
    ))
      stage.name,
  ];

  /// The round the tab opens on.
  String? selected() => pickPreferredRoundForSelection(
    stages,
    resolveDate: eventDate,
    hasGames: hasGames,
    hasStartedActivity: hasGames,
    isRoundFullyPlayed: (stage) => (gamesByStage[stage.id] ?? const []).every(
      (game) => game.gameStatus.isFinished,
    ),
    now: _reportTime,
  )?.name;
}

const _newestFirst = [
  'Finals',
  'Semifinals',
  'Quarterfinals',
  'Round of 16',
  'Round 1',
];

void main() {
  group('Turkish Championship 2026 (iSldnVU7) Games tab', () {
    test('reads every "<Stage> | Eşitlik Bozma Maçları" as that stage', () {
      for (final round in _publishedRounds) {
        final stage = resolveLogicalKnockoutStage(
          round.name,
          round.slug,
          tourName: _tourName,
        );
        expect(
          stage?.label,
          round.name.split('|').first.trim(),
          reason: round.name,
        );
      }
    });

    for (final withStrayRounds in [true, false]) {
      final variant = withStrayRounds
          ? 'with the four stray rounds'
          : 'as published';

      test('puts the live Final on top, newest first, $variant', () {
        final event = _Event(withStrayRounds: withStrayRounds);

        // Every tiebreak is in its own stage, and the stray rounds (no
        // stage, no start, no games) open no row at all.
        expect(
          event.groups.map((group) => group.stage.key),
          isNot(contains('other-pairings')),
        );
        expect(
          event.groups.expand((group) => group.sourceRounds).length,
          _publishedRounds.length,
        );
        final finals = event.groups.singleWhere(
          (group) => group.stage.key == 'finals',
        );
        expect(finals.sourceRounds.map((round) => round.id), [
          'ijtkAvJF',
          _liveFinalGame,
          'i6JHt6rW',
        ]);

        expect(event.gamesTab(), _newestFirst);
        expect(event.selected(), 'Finals');
      });

      test('keeps the Final on top without a live id, $variant', () {
        // The live-round ids can lag; the order must not depend on them.
        final event = _Event(
          withStrayRounds: withStrayRounds,
          finalIsLive: false,
        );

        expect(event.gamesTab(), _newestFirst);
        expect(event.selected(), 'Finals');
        expect(event.roundPicker().take(_newestFirst.length), _newestFirst);
      });
    }

    test('gives rounds with no stage, no games and no start no picker row', () {
      final event = _Event(withStrayRounds: true, finalIsLive: false);

      expect(event.roundPicker(), _newestFirst);
    });

    test('times the Final by its played games, not its empty 16:00 slot', () {
      final event = _Event(withStrayRounds: false);
      final finals = event.stages.singleWhere(
        (stage) => stage.name == 'Finals',
      );
      expect(finals.startsAt, _at(13, 11, 15));
    });
  });

  group('compareRoundsByStart (Games tab, round picker, For You)', () {
    // Every round of the event plus the four stray rounds with no start, as
    // the For You and round lists sort them. Sorting newest first used to
    // flip the whole comparison and lift the undated rounds to the top.
    final strayIds = {for (final round in _strayRounds) round.id};
    List<GamesAppBarModel> models({bool finalIsLive = false}) => [
      for (final round in [..._strayRounds, ..._publishedRounds].reversed)
        _model(round, finalIsLive: finalIsLive),
    ];
    List<String> sorted({required bool ascending, bool finalIsLive = false}) =>
        [
          for (final model
              in models(finalIsLive: finalIsLive)..sort(
                (a, b) => compareRoundsByStart(
                  a,
                  b,
                  ascending: ascending,
                  resolveDate: (round) => round.startsAt,
                ),
              ))
            model.id,
        ];
    final byStart = [for (final round in _publishedRounds) round.id];

    test('newest first: the Final leads, undated rounds last', () {
      final order = sorted(ascending: false);
      expect(order.take(byStart.length), byStart.reversed);
      expect(order.skip(byStart.length).toSet(), strayIds);
    });

    test('oldest first: Round 1 leads, undated rounds still last', () {
      final order = sorted(ascending: true);
      expect(order.take(byStart.length), byStart);
      expect(order.skip(byStart.length).toSet(), strayIds);
    });

    test('a live round leads both ways', () {
      for (final ascending in [true, false]) {
        final order = sorted(ascending: ascending, finalIsLive: true);
        expect(order.first, _liveFinalGame, reason: 'ascending: $ascending');
        expect(order.skip(order.length - 4).toSet(), strayIds);
      }
    });
  });

  group('knockoutStageSortTime', () {
    test('is the latest round that has games', () {
      expect(
        knockoutStageSortTime([
          (startsAt: _at(12, 11, 15), hasGames: true),
          (startsAt: _at(13, 11, 15), hasGames: true),
          (startsAt: _at(13, 16, 0), hasGames: false),
        ]),
        _at(13, 11, 15),
      );
    });

    test('is the first scheduled round of a stage with no games yet', () {
      expect(
        knockoutStageSortTime([
          (startsAt: _at(14, 16, 0), hasGames: false),
          (startsAt: _at(14, 11, 15), hasGames: false),
          (startsAt: null, hasGames: false),
        ]),
        _at(14, 11, 15),
      );
    });

    test('is null when the rounds with games carry no start', () {
      expect(
        knockoutStageSortTime([
          (startsAt: null, hasGames: true),
          (startsAt: _at(14, 16, 0), hasGames: false),
        ]),
        isNull,
      );
    });
  });

  group('sortRoundsForDisplay with rounds that have no games and no time', () {
    GamesAppBarModel stage(String id, DateTime? startsAt, RoundStatus status) =>
        GamesAppBarModel(
          id: id,
          name: id,
          startsAt: startsAt,
          roundStatus: status,
        );

    test('never lets one sit above a played round, whatever its status', () {
      final rounds = [
        stage('empty-completed', null, RoundStatus.completed),
        stage('semis', _at(11, 11, 15), RoundStatus.completed),
        stage('final', _at(13, 11, 15), RoundStatus.ongoing),
        stage('empty-upcoming', null, RoundStatus.upcoming),
      ];
      bool hasGames(GamesAppBarModel round) => !round.id.startsWith('empty');

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: hasGames,
        hasStartedActivity: hasGames,
        isRoundFullyPlayed: (round) => round.id == 'semis',
        now: _reportTime,
      );

      expect(sorted.map((round) => round.id).take(2), ['final', 'semis']);
      expect(sorted.map((round) => round.id).skip(2), [
        'empty-completed',
        'empty-upcoming',
      ]);
    });

    test('keeps a live round with no boards loaded yet on top', () {
      final rounds = [
        stage('semis', _at(11, 11, 15), RoundStatus.completed),
        stage('final', null, RoundStatus.live),
      ];

      final sorted = sortRoundsForDisplay(
        rounds,
        resolveDate: (round) => round.startsAt,
        hasGames: (round) => round.id == 'semis',
        now: _reportTime,
      );

      expect(sorted.map((round) => round.id), ['final', 'semis']);
    });
  });

  group('roundEventDate', () {
    final model = GamesAppBarModel(
      id: 'stray',
      name: 'Tiebreak 1 | Game 2',
      startsAt: null,
      roundStatus: RoundStatus.upcoming,
    );

    test('has no time for a round with no start and no games', () {
      expect(
        roundEventDate(
          model,
          metaStartsAt: null,
          createdAt: _at(13, 12, 50),
          hasGames: false,
        ),
        isNull,
      );
    });

    test('falls back to creation only for a round with games', () {
      expect(
        roundEventDate(
          model,
          metaStartsAt: null,
          createdAt: _at(13, 12, 50),
          hasGames: true,
        ),
        _at(13, 12, 50),
      );
    });
  });
}
