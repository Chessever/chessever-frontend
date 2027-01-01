import 'dart:convert';

import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show shortEventName;
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/standings/performance/performance_event.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/standings_builder.dart';
import 'package:chessever2/screens/standings/steps/standings_steps.dart';
import 'package:chessever2/screens/standings/steps/standings_steps_provider.dart';
import 'package:chessever2/screens/standings/team_standings_builder.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_quick_actions.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

PlayerCard _player(int id, {int rating = 2400, String? team, double? points}) =>
    PlayerCard(
      name: 'Player $id',
      fideId: id,
      federation: '',
      title: 'GM',
      rating: rating,
      countryCode: '',
      team: team,
      customPoints: points,
    );

GamesTourModel _game(
  String id,
  int white,
  int black, {
  GameStatus result = GameStatus.ongoing,
  String? round,
  String tc = 'standard',
  String? pgn,
  int blackRating = 2400,
  String? whiteTeam,
  String? blackTeam,
  double? whitePoints,
  double? blackPoints,
}) => GamesTourModel(
  gameId: id,
  whitePlayer: _player(white, team: whiteTeam, points: whitePoints),
  blackPlayer: _player(
    black,
    rating: blackRating,
    team: blackTeam,
    points: blackPoints,
  ),
  whiteTimeDisplay: '',
  blackTimeDisplay: '',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: result,
  roundId: round ?? id,
  roundSlug: round ?? id,
  tourId: 'tour',
  timeControl: tc,
  pgn: pgn,
);

void main() {
  late SupabaseClient client;
  setUp(() {
    client = SupabaseClient(
      'https://example.test',
      'placeholder',
      httpClient: MockClient(
        (request) async => http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
  });
  tearDown(() => client.dispose());

  Future<PlayerStandingModel> standing(
    List<GamesTourModel> games, {
    List<TournamentPlayer> source = const [],
  }) async => (await buildStandingsFromData(
    supabase: client,
    tournamentPlayers: source,
    gamesTourModels: games,
  )).singleWhere((p) => p.fideId == 1);

  test('Swiss results and corrections change both score and Elo', () async {
    final first = _game('r1', 1, 2, result: GameStatus.draw);
    final next = _game('r2', 1, 3);
    expect((await standing([first, next])).matchScore, '0.5 / 1');
    final won = await standing([
      first,
      next.copyWith(gameStatus: GameStatus.whiteWins),
    ]);
    expect(won.matchScore, '1.5 / 2');
    expect(won.scoreChange, 5);
    final corrected = await standing([
      first,
      next.copyWith(gameStatus: GameStatus.blackWins),
    ]);
    expect(corrected.matchScore, '0.5 / 2');
    expect(corrected.scoreChange, -5);
    expect((await standing([first, next])).scoreChange, 0);
  });

  test(
    'double round robin counts repeated opponents with reversed colours once per game',
    () async {
      final rounds = [
        _game('r1', 1, 2, result: GameStatus.whiteWins),
        _game('r2', 3, 1, result: GameStatus.draw),
        _game('r3', 2, 1, result: GameStatus.blackWins),
        _game('r4', 1, 3),
      ];
      expect((await standing(rounds)).matchScore, '2.5 / 3');
      final row = await standing([
        ...rounds.take(3),
        rounds.last.copyWith(gameStatus: GameStatus.whiteWins),
      ]);
      expect(row.matchScore, '3.5 / 4');
      expect(row.scoreChange, 15);
    },
  );

  test('knockout tiebreaks never combine standard and rapid Elo', () async {
    final row = await standing([
      _game(
        'final-1',
        1,
        2,
        result: GameStatus.draw,
        pgn: '[TimeControl "5400+30"]',
      ),
      _game(
        'final-2',
        2,
        1,
        result: GameStatus.draw,
        pgn: '[TimeControl "5400+30"]',
      ),
      // The group still says standard, but this game is a rapid tiebreak.
      _game(
        'final-tb',
        1,
        2,
        result: GameStatus.whiteWins,
        pgn: '[TimeControl "900+10"]',
      ),
    ]);
    expect(row.matchScore, '2 / 3');
    expect(row.hasRatingDiff, isFalse);
  });

  test(
    'team round robin waits for the last board and retracts match points on correction',
    () {
      final first = _game(
        'board1',
        1,
        2,
        round: 'r1',
        result: GameStatus.whiteWins,
        whiteTeam: 'A',
        blackTeam: 'B',
      );
      final last = _game(
        'board2',
        3,
        4,
        round: 'r1',
        whiteTeam: 'B',
        blackTeam: 'A',
      );
      final played = _game(
        'r2-board1',
        1,
        5,
        round: 'r2',
        result: GameStatus.draw,
        whiteTeam: 'A',
        blackTeam: 'C',
      );
      final boards = [first, played];
      final initial = buildTeamStandings(
        games: [...boards, last],
        playerStandings: [],
      );
      expect(initial.singleWhere((t) => t.teamName == 'A').matchPoints, 1);
      final completed = buildTeamStandings(
        games: [
          ...boards,
          last.copyWith(gameStatus: GameStatus.draw),
        ],
        playerStandings: [],
      );
      final a = completed.singleWhere((t) => t.teamName == 'A');
      expect(a.matchPoints, 3);
      expect(a.gamePoints, 2);
      final retracted = buildTeamStandings(
        games: [...boards, last],
        playerStandings: [],
      );
      expect(retracted.singleWhere((t) => t.teamName == 'A').matchPoints, 1);
    },
  );

  test(
    'custom scoring and Armageddon count points without inventing rated games',
    () async {
      final row = await standing([
        _game(
          'classical',
          1,
          2,
          result: GameStatus.whiteWins,
          whitePoints: 3,
          blackPoints: 0,
        ),
        _game(
          'bonus',
          1,
          2,
          round: 'r1-armageddon',
          result: GameStatus.whiteWins,
          whitePoints: 0.5,
          blackPoints: 0,
        ),
      ]);
      expect(row.matchScore, '3.5 / 2');
      expect(row.hasRatingDiff, isFalse);
    },
  );

  test(
    'source score, awarded points and zero Elo stay authoritative',
    () async {
      final row = await standing(
        [_game('r1', 1, 2, result: GameStatus.whiteWins)],
        source: [
          TournamentPlayer(
            name: 'Player 1',
            fideId: 1,
            played: 2,
            score: 4.5,
            ratingDiff: 0,
            rank: 1,
          ),
        ],
      );
      expect(row.matchScore, '4.5 / 2');
      expect(row.scoreChange, 0);
      expect(row.hasRatingDiff, isTrue);
      expect(PlayerStandingModel.fromJson(row.toJson()).hasRatingDiff, isTrue);
    },
  );

  test(
    'missing opponent rating makes the event Elo unavailable, not a partial sum',
    () async {
      final row = await standing([
        _game('r1', 1, 2, result: GameStatus.whiteWins),
        _game('r2', 1, 3, result: GameStatus.whiteWins, blackRating: 0),
      ]);
      expect(row.matchScore, '2 / 2');
      expect(row.hasRatingDiff, isFalse);
      expect(PlayerStandingModel.fromJson(row.toJson()).hasRatingDiff, isFalse);
    },
  );

  test(
    'rapid and blitz fallbacks use the same selected-rating K as the report',
    () async {
      for (final tc in ['rapid', 'blitz']) {
        final row = await standing([
          _game('r1', 1, 2, tc: tc, result: GameStatus.whiteWins),
        ]);
        expect(
          row.scoreChange,
          calculateFideRatingChange(
            playerRating: 2400,
            opponentRating: 2400,
            actualScore: 1,
            kFactor: scoreCardFallbackKFactorForSelectedRating(
              2400,
              timeControl: tc,
            ),
          ).round(),
        );
      }
    },
  );

  test(
    'a partial catalog cannot supply the missing source Elo total',
    () async {
      final row = await standing(
        [_game('r1', 1, 2, result: GameStatus.whiteWins)],
        source: [
          TournamentPlayer(name: 'Player 1', fideId: 1, played: 9, score: 6.5),
        ],
      );
      expect(row.matchScore, '6.5 / 9');
      expect(row.hasRatingDiff, isFalse);
    },
  );

  test('published event ratings survive a newer monthly FIDE list', () async {
    final differentList = SupabaseClient(
      'https://example.test',
      'placeholder',
      httpClient: MockClient(
        (request) async => http.Response(
          jsonEncode([
            {'fideid': 1, 'rating': 2250, 'k': 40},
            {'fideid': 2, 'rating': 2150, 'k': 20},
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    final rows = await buildStandingsFromData(
      supabase: differentList,
      tournamentPlayers: [],
      gamesTourModels: [_game('r1', 1, 2, result: GameStatus.whiteWins)],
    );
    expect(rows.singleWhere((p) => p.fideId == 1).scoreChange, 20);
    await differentList.dispose();
  });

  test(
    'standings snapshots ignore clocks but include rating, team, and custom-point corrections',
    () {
      Map<String, dynamic> row({
        int clock = 100,
        int rating = 2400,
        String team = 'A',
        double points = 1,
      }) => {
        'id': 'g',
        'round_id': 'r',
        'round_slug': 'r',
        'tour_id': 'tour',
        'tour_slug': 'tour',
        'status': '1-0',
        'players': [
          {
            'name': 'Player 1',
            'rating': rating,
            'team': team,
            'clock': clock,
            'customPoints': points,
          },
          {'name': 'Player 2', 'rating': 2400, 'team': 'B', 'clock': 100},
        ],
      };
      final original = Games.fromJson(row());
      final clockOnly = TourGameSafetyNetSnapshot.fromJson(row(clock: 99));
      expect(clockOnly.differsFrom(original), isFalse);
      final before = standingsGamesSignature(AsyncValue.data([original]));
      for (final corrected in [
        row(rating: 2300),
        row(team: 'C'),
        row(points: 3),
      ]) {
        final snapshot = TourGameSafetyNetSnapshot.fromJson(corrected);
        expect(snapshot.differsFrom(original), isTrue);
        expect(
          standingsGamesSignature(
            AsyncValue.data([snapshot.mergeInto(original)]),
          ),
          isNot(before),
        );
      }
    },
  );

  test(
    'a classical section under an event labelled rapid: K 10 and no rated forfeit',
    () async {
      // Croatian Team Championship 2026, IM Atilla Kuru: 2523 classical with
      // K 10, 2201 rapid with K 40. The event row said rapid, so nine games
      // at K 40 gave +11. FIDE, Lichess and chess-results have -3.
      final kOfEachList = SupabaseClient(
        'https://example.test',
        'placeholder',
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode([
              {'fideid': 1, 'k': 10, 'rapid_k': 40, 'blitz_k': 20},
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      GamesTourModel round(
        int n,
        int opponentRating,
        GameStatus result, {
        required bool white,
        String fen = '8/8/8/4k3/8/4K3/8/8 w - - 0 60',
        String lastMove = 'e2e4',
      }) {
        final player = _player(1, rating: 2523);
        final opponent = _player(n + 1, rating: opponentRating);
        return _game(
          'r$n',
          white ? 1 : n + 1,
          white ? n + 1 : 1,
          result: result,
          round: 'round-$n',
          tc: 'rapid',
        ).copyWith(
          whitePlayer: white ? player : opponent,
          blackPlayer: white ? opponent : player,
          timeControlText: '90/40 + 30 min + 30 sec/move',
          fideTimeControl: 'standard',
          fen: fen,
          lastMove: lastMove,
        );
      }

      final games = [
        round(1, 2615, GameStatus.whiteWins, white: false),
        // 1. d4 and Black never came: a point, not a rated game.
        round(
          2,
          2550,
          GameStatus.whiteWins,
          white: true,
          fen: 'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq - 0 1',
          lastMove: 'd2d4',
        ),
        round(3, 2630, GameStatus.whiteWins, white: false),
        round(4, 2526, GameStatus.draw, white: false),
        round(5, 2585, GameStatus.draw, white: true),
        round(6, 2523, GameStatus.draw, white: false),
        round(7, 2648, GameStatus.draw, white: true),
        round(8, 2608, GameStatus.whiteWins, white: false),
        round(9, 2566, GameStatus.whiteWins, white: true),
      ];
      final rows = await buildStandingsFromData(
        supabase: kOfEachList,
        tournamentPlayers: [],
        gamesTourModels: games,
      );
      final kuru = rows.singleWhere((p) => p.fideId == 1);
      expect(kuru.matchScore, '4 / 9');
      expect(kuru.scoreChange, -3);
      await kOfEachList.dispose();
    },
  );

  // Two players level after the last round, then a playoff game.
  final playoff = [
    _game('a', 1, 2, round: 'round-1', result: GameStatus.draw),
    _game('b', 1, 3, round: 'round-2', result: GameStatus.whiteWins),
    _game('c', 2, 3, round: 'round-3', result: GameStatus.whiteWins),
    _game('d', 2, 1, round: 'playoff-rapid', result: GameStatus.whiteWins),
  ];

  test('a playoff decides the order and adds no points', () async {
    // The broadcast's totals count the playoff; without them the games do.
    for (final source in [
      [
        TournamentPlayer(name: 'Player 2', fideId: 2, score: 2.5, played: 3),
        TournamentPlayer(name: 'Player 1', fideId: 1, score: 1.5, played: 3),
      ],
      <TournamentPlayer>[],
    ]) {
      final rows = await buildStandingsFromData(
        supabase: client,
        tournamentPlayers: source,
        gamesTourModels: playoff,
      );
      expect(
        [for (final row in rows.take(2)) (row.fideId, row.matchScore)],
        [(2, '1.5 / 2'), (1, '1.5 / 2')],
      );
    }
  });

  test('the race tells rounds only when they add up to the table', () {
    EventRace race(String firstTotal) {
      final event = HeadToHeadEvent(playoff);
      final steps = EventSteps.of(rounds: const [], games: playoff);
      return EventRace.of(
        event: event,
        steps: steps,
        progress: EventProgress.of(steps, playoff, now: DateTime(2026)),
        standings: [
          for (final (id, total) in [(2, firstTotal), (1, '1.5'), (3, '0')])
            PlayerStandingModel(
              countryCode: '',
              name: 'Player $id',
              fideId: id,
              score: 2400,
              scoreChange: 0,
              matchScore: '$total / 2',
            ),
        ],
      );
    }

    // Round 2 without a game is a bye: half a point when the table has it.
    expect(race('2').racers.first.points, [0, .5, 1, 2]);
    expect(race('1.5').racers.first.points, [0, .5, .5, 1.5]);
    expect(race('1.5').playoff?.winner, '2');
    expect(race('1.5').byRound, isTrue);
    expect(race('4').byRound, isFalse);
  });

  test('live round keeps byRound when standings lag behind or lead games', () {
    final liveGames = [
      _game('r1-1', 1, 2, round: 'round-1', result: GameStatus.whiteWins),
      _game('r1-2', 3, 4, round: 'round-1', result: GameStatus.draw),
      // Round 2 in progress: game 1 finished, game 2 still playing.
      _game('r2-1', 1, 3, round: 'round-2', result: GameStatus.whiteWins),
      _game('r2-2', 2, 4, round: 'round-2', result: GameStatus.ongoing),
    ];
    final event = HeadToHeadEvent(liveGames);
    final steps = EventSteps.of(rounds: const [], games: liveGames);
    final progress = EventProgress.of(steps, liveGames, now: DateTime(2026));
    expect(progress.playing, isTrue);

    EventRace buildRace(List<(int, String)> totals) => EventRace.of(
      event: event,
      steps: steps,
      progress: progress,
      standings: [
        for (final (id, total) in totals)
          PlayerStandingModel(
            countryCode: '',
            name: 'Player $id',
            fideId: id,
            score: 2400,
            scoreChange: 0,
            matchScore: '$total / 2',
          ),
      ],
    );

    // Scenario B: player 1's table row still lags at round 1 (1 instead of 2)
    // while player 3 already shows 0.5 and 2/4 are still playing.
    expect(
      buildRace([(1, '1'), (3, '0.5'), (4, '0.5'), (2, '0')]).byRound,
      isTrue,
    );
    // Scenario C: player 2's table row is half a point ahead of unfinished r2-2.
    expect(
      buildRace([(1, '2'), (2, '0.5'), (3, '0.5'), (4, '0.5')]).byRound,
      isTrue,
    );
    // Genuinely bogus table total still disables byRound.
    expect(
      buildRace([(1, '5'), (3, '0.5'), (4, '0.5'), (2, '0')]).byRound,
      isFalse,
    );
  });

  test('FIDE K-factor lookups are cached per SupabaseClient', () async {
    var requestsA = 0;
    var requestsB = 0;
    SupabaseClient makeClient(void Function() onHit) => SupabaseClient(
      'https://example.test',
      'placeholder',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/chess_players')) onHit();
        return http.Response(
          jsonEncode([
            {'fideid': 1, 'k': 10, 'rapid_k': 20, 'blitz_k': 20},
            {'fideid': 2, 'k': 10, 'rapid_k': 20, 'blitz_k': 20},
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final clientA = makeClient(() => requestsA++);
    final clientB = makeClient(() => requestsB++);
    addTearDown(() async {
      await clientA.dispose();
      await clientB.dispose();
    });
    final games = [
      _game('r1', 1, 2, round: 'round-1', result: GameStatus.whiteWins),
    ];
    await buildStandingsFromData(
      supabase: clientA,
      tournamentPlayers: const [],
      gamesTourModels: games,
    );
    await buildStandingsFromData(
      supabase: clientA,
      tournamentPlayers: const [],
      gamesTourModels: games,
    );
    await buildStandingsFromData(
      supabase: clientB,
      tournamentPlayers: const [],
      gamesTourModels: games,
    );
    expect(requestsA, 1);
    expect(requestsB, 1);
  });

  test('the standings signature follows the section clock and label', () {
    Map<String, dynamic> row({String? tc, String? fideTc, String? name}) => {
      'id': 'g',
      'round_id': 'r',
      'round_slug': 'r',
      'tour_id': 'tour',
      'tour_slug': 'tour',
      'status': '1-0',
      'tours': {
        'tc': tc,
        'fide_tc': fideTc,
        'section_name': name,
        'group_broadcasts': {'time_control': 'rapid'},
      },
      'players': [
        {'name': 'Player 1', 'rating': 2400},
        {'name': 'Player 2', 'rating': 2400},
      ],
    };
    String signature(Map<String, dynamic> json) =>
        standingsGamesSignature(AsyncValue.data([Games.fromJson(json)]));
    // The disk cache has neither; the network row that replaces it does, and
    // the rating list read from them can differ.
    expect(
      signature(row(tc: '90/40 + 30 min + 30 sec/move')),
      isNot(signature(row())),
    );
    expect(signature(row(fideTc: 'blitz')), isNot(signature(row())));
    expect(
      signature(row(name: 'Festival | Standard')),
      isNot(signature(row())),
    );
  });

  // Favorites told a nine-year-old's parents that she played the World Rapid.
  test('the children’s championships are not called the World Rapid', () {
    const youth = 'FIDE World Rapid and Blitz U7-U17 Chess Championships 2026';
    expect(shortEventName('$youth | Rapid | G09'), 'World U9 Girls Rapid');
    expect(shortEventName('$youth | Blitz | O17'), 'World U17 Blitz');
    const open = 'FIDE World Rapid & Blitz Championships 2026';
    expect(shortEventName('$open | Rapid | Open'), 'World Rapid');
    expect(shortEventName('$open | Blitz | Women'), 'Women’s World Blitz');
  });

  group('The performance card', () {
    PlayerStandingModel standing(int id, String score) => PlayerStandingModel(
      countryCode: '',
      name: 'Player $id',
      score: 2400,
      scoreChange: 0,
      matchScore: score,
      fideId: id,
    );
    // Player 1 draws everything; three points for a win, one for a draw.
    final games = [
      _game('a', 1, 2, result: GameStatus.draw, round: 'round-1'),
      _game('b', 3, 4, result: GameStatus.draw, round: 'round-1'),
      _game('c', 1, 3, result: GameStatus.draw, round: 'round-2'),
      _game('d', 2, 4, result: GameStatus.whiteWins, round: 'round-2'),
      _game('e', 1, 4, result: GameStatus.draw, round: 'round-3'),
      _game('f', 2, 3, result: GameStatus.whiteWins, round: 'round-3'),
    ];
    PerformanceEvent event({String? decidedIn, bool threePoints = true}) =>
        PerformanceEvent.withPlaces(
          name: 'Test',
          format: '4-player round-robin',
          standings: [
            for (final (id, own, usual) in [
              (2, '7 / 3', '2.5 / 3'),
              (1, '3 / 3', '1.5 / 3'),
              (3, '2 / 3', '1 / 3'),
              (4, '2 / 3', '1 / 3'),
            ])
              standing(id, threePoints ? own : usual),
          ],
          games: games,
          totalRounds: 3,
          completed: true,
          decidedIn: decidedIn,
        );
    PerformanceStory story(
      PerformanceEvent event, {
      int player = 1,
      required double score,
      int here = 3,
    }) {
      final mine = [
        for (final game in games)
          if (game.whitePlayer.fideId == player ||
              game.blackPlayer.fideId == player)
            game,
      ];
      return PerformanceStory(
        player: 'Player $player',
        playerTitle: null,
        federation: '',
        fideId: player,
        games: [
          for (final (index, game) in mine.take(here).indexed)
            PerformanceGame(
              index: index,
              game: game,
              isWhite: game.whitePlayer.fideId == player,
              label: '',
              score: game.gameStatus == GameStatus.draw ? .5 : 1,
              unplayed: false,
              myRating: 2400,
              opponentRating: 2400,
            ),
        ],
        event: event,
        score: score,
        scoreGames: 3,
        performance: null,
        ratingDiff: null,
        rating: 2400,
      );
    }

    test('does not call three points for a win a share of the games', () {
      expect(event().hasOwnPoints, isTrue);
      expect(story(event(), score: 3).isInPoints, isTrue);
      expect(event(threePoints: false).hasOwnPoints, isFalse);
      expect(
        story(event(threePoints: false), score: 1.5).isInPoints,
        isFalse,
      );
      // Two games the broadcast does not have may well have been won.
      expect(story(event(), score: 2.5, here: 1).isInPoints, isFalse);
    });

    test('says nothing twice on the boards of one card', () {
      // Two draws of one length, then first place taken over and over again.
      final told = PerformanceStory(
        player: 'Player 1',
        playerTitle: null,
        federation: '',
        fideId: 1,
        event: null,
        score: null,
        scoreGames: 6,
        performance: null,
        ratingDiff: null,
        rating: 2400,
        games: [
          for (final (index, (score, moves, before, after)) in const [
            (.5, 30, 1, 2),
            (.5, 30, 2, 2),
            (1.0, 31, 2, 1),
            (1.0, 32, 2, 1),
            (1.0, 33, 2, 1),
            (1.0, 60, 1, 1),
          ].indexed)
            PerformanceGame(
              index: index,
              game: _game(
                'g$index',
                1,
                index + 2,
                result: score == 1 ? GameStatus.whiteWins : GameStatus.draw,
                round: 'round-${index + 1}',
              ).copyWith(
                fen: '4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 ${moves + 1}',
                lastMove: 'e1e2',
              ),
              isWhite: true,
              label: '',
              score: score,
              unplayed: false,
              myRating: 2400,
              opponentRating: index == 5 ? 2410 : 2400,
              round: index + 1,
            )
              ..title = 'Round ${index + 1}'
              ..placeBefore = before
              ..placeAfter = after,
        ],
      );
      final said = {
        for (final game in told.shelf) game.round: PerformanceStory.says(game),
      };
      expect(said.values.toSet(), hasLength(6), reason: '$said');
      // The later game keeps the sentence, and nobody is said to have taken
      // a lead they already had.
      expect(said[5], 'This win put Player in first place');
      expect(said[4], 'Took the lead');
      expect(said[3], isNot(contains('lead')));
      expect(said[6], isNot(contains('lead')));
      expect(said[2], 'Drew in 30 moves');
      expect(said[1], 'Drew in round 1');
    });

    test('leads nobody before the first result', () {
      final before = PerformanceEvent.withPlaces(
        name: 'Test 2026',
        format: 'Round robin',
        standings: [for (final id in [1, 2, 3, 4]) standing(id, '0')],
        games: const [],
        totalRounds: 3,
        completed: false,
      );
      final told = story(before, player: 3, score: 0, here: 0);
      expect(told.notBegun, isTrue);
      expect(told.headline!.first.first, startsWith('Starts as the'));
      expect(told.headline!.second.first, 'of 4 players');
      expect(story(event(), score: 3).notBegun, isFalse);
    });

    test('gives the title only where it is decided', () {
      const open = 'World Blitz 2026 | Open';
      const women = 'World Blitz 2026 | Women';
      const sections = [open, women, '$open Knockout'];
      expect(performanceDecidedIn(open, sections), isNotNull);
      expect(performanceDecidedIn(women, sections), isNull);
      expect(performanceDecidedIn('$open Knockout', sections), isNull);
      // The women's playoffs settle nothing for the open group.
      expect(
        performanceDecidedIn('Cup | Group A', const [
          'Cup | Group A',
          'Cup | Women | Playoffs',
        ]),
        isNull,
      );
      expect(
        story(event(), player: 2, score: 7).tone,
        PerformanceTone.gold,
      );
      expect(
        story(event(decidedIn: 'the knockout'), player: 2, score: 7).tone,
        PerformanceTone.win,
      );
    });

    test('ranks nobody across two groups that never meet', () {
      List<PerformanceEntry> table({required bool meet}) =>
          PerformanceEvent.withPlaces(
            name: 'Test',
            format: '2-player match',
            standings: [
              for (final id in [1, 3, 2, 4])
                standing(id, id.isOdd ? '1' : '0.5'),
            ],
            games: [
              _game('a', 1, 2, result: GameStatus.draw, round: 'round-1'),
              _game('b', 3, 4, result: GameStatus.draw, round: 'round-1'),
              if (meet)
                _game('c', 1, 3, result: GameStatus.draw, round: 'round-2'),
            ],
            totalRounds: 2,
            completed: true,
          ).table;
      expect(table(meet: false), isEmpty);
      expect(table(meet: true), hasLength(4));
    });
  });

  testWidgets('a held player lifts as the row or block that was held', (
    tester,
  ) async {
    final table = StandingsSteps.of([
      for (final (i, name) in const [
        'Niemann, Hans Moke',
        'Caruana, Fabiano',
        'So, Wesley',
        'Vachier-Lagrave, Maxime',
        'Duda, Jan-Krzysztof',
      ].indexed)
        PlayerStandingModel(
          countryCode: 'USA',
          title: 'GM',
          name: name,
          score: 2700,
          scoreChange: 0,
          matchScore: '${9 - i}/18',
          overallRank: i + 1,
        ),
    ], over: true)!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          standingsStepsProvider.overrideWith(
            (ref) => (tourId: '', table: table, section: 'Open', over: true),
          ),
          eventResultsCoveredProvider.overrideWith((ref, _) => false),
          eventSpoilerTourIdsProvider.overrideWith((ref) => const []),
          tourDetailScreenProviderOverride(
            TourDetailViewModel(
              aboutTourModel: const AboutTourModel(
                id: '',
                slug: '',
                name: '',
                description: '',
                imageUrl: '',
                players: [],
                timeControl: '',
                date: '',
                location: '',
                websiteUrl: '',
                standingsUrl: '',
                tourUrl: '',
              ),
              liveTourIds: const [],
              tours: const [],
            ),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const Scaffold(body: PlayerTourScreen());
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    for (final name in const ['Niemann', 'Vachier-Lagrave']) {
      final held = find.textContaining(name);
      await tester.longPress(held.first);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull, reason: name);
      expect(find.text('Open scorecard'), findsOneWidget);
      expect(held, findsNWidgets(2));
      Navigator.of(
        tester.element(find.text('Open scorecard')),
        rootNavigator: true,
      ).pop();
      await tester.pump(const Duration(seconds: 1));
    }
    // The reader's country is still being asked for.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
