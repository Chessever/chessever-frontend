import 'package:flutter_test/flutter_test.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';

void main() {
  group('custom-aware broadcast game points', () {
    test('shows custom win points when they differ from standard result', () {
      expect(
        customAwareResultLabelForSide(
          GameStatus.whiteWins,
          isWhite: true,
          customPoints: 3.0,
        ),
        '3',
      );
    });

    test('keeps standard win when custom points match standard result', () {
      expect(
        customAwareResultLabelForSide(
          GameStatus.whiteWins,
          isWhite: true,
          customPoints: 1.0,
        ),
        '1',
      );
    });
  });

  group('Norway board and player-card scoring', () {
    test('board view shows classical custom win as 3-0', () {
      final game = _game(
        status: GameStatus.whiteWins,
        whiteCustomPoints: 3.0,
        blackCustomPoints: 0.0,
      );

      expect(boardResultLabelForSide(game, isWhite: true), '3');
      expect(boardResultLabelForSide(game, isWhite: false), '0');
    });
  });

  group('custom-aware aggregate match points', () {
    test('uses adapted points when one side differs from standard scoring', () {
      final points = aggregateBroadcastResultPoints(
        standardWhitePoints: 1,
        standardBlackPoints: 0,
        whiteCustomPoints: 6,
        blackCustomPoints: 0,
      );

      expect(points.white, 6);
      expect(points.black, 0);
    });
  });

  group('aggregate Games match headers', () {
    test(
      'Total Chess scores each day independently of the stage standings',
      () {
        const giri = 'Giri, Anish';
        const mvl = 'Vachier-Lagrave, Maxime';
        const tourId = 'qEXour3L';
        final games = [
          for (final (slot, speed, status) in [
            (1, 'blitz', GameStatus.draw),
            (2, 'blitz', GameStatus.draw),
            (3, 'blitz', GameStatus.whiteWins),
            (4, 'blitz', GameStatus.draw),
            (5, 'rapid', GameStatus.draw),
            (6, 'rapid', GameStatus.draw),
            (7, 'fast-classic', GameStatus.whiteWins),
            (8, 'blitz', GameStatus.draw),
            (9, 'blitz', GameStatus.draw),
            (10, 'blitz', GameStatus.ongoing),
            (12, 'rapid', GameStatus.ongoing),
          ])
            _game(
              status: status,
              roundSlug: 'game-$slot-$speed',
              whiteName: slot.isOdd ? giri : mvl,
              blackName: slot.isOdd ? mvl : giri,
              tourId: tourId,
            ),
        ];

        final match = KnockoutMatchDetector.createMatchHeader(
          'semifinal',
          games.reversed.toList(),
          sourceStandingsByTourId: {
            tourId: [
              TournamentPlayer(name: giri, played: 9, score: 15.5),
              TournamentPlayer(name: mvl, played: 9, score: 6.5),
            ],
          },
        );

        expect(match.player1, giri);
        expect(match.setScores?.map((set) => set.scoreDisplay), [
          'Day 1 14.5–5.5',
          'Day 2 1–1',
        ]);
        expect(match.scoreDisplay, 'Day 2 1–1');
      },
    );

    test('falls back to source standings when games omit adapted points', () {
      final games = [
        _game(
          status: GameStatus.whiteWins,
          whiteName: 'Caruana, Fabiano',
          blackName: 'Praggnanandhaa R',
        ),
        _game(
          status: GameStatus.draw,
          whiteName: 'Praggnanandhaa R',
          blackName: 'Caruana, Fabiano',
        ),
      ];

      final match = KnockoutMatchDetector.createMatchHeader(
        'final',
        games,
        sourceStandingsByTourId: {
          'norway-chess': [
            TournamentPlayer(name: 'Caruana, Fabiano', played: 2, score: 9),
            TournamentPlayer(name: 'Praggnanandhaa R', played: 2, score: 3),
          ],
        },
      );

      expect(match.player1Score, 9);
      expect(match.player2Score, 3);
    });

    test('rejects cumulative standings from a wider tournament scope', () {
      final games = [
        _game(
          status: GameStatus.whiteWins,
          whiteName: 'Caruana, Fabiano',
          blackName: 'Praggnanandhaa R',
        ),
        _game(
          status: GameStatus.draw,
          whiteName: 'Praggnanandhaa R',
          blackName: 'Caruana, Fabiano',
        ),
      ];

      final match = KnockoutMatchDetector.createMatchHeader(
        'semifinal',
        games,
        sourceStandingsByTourId: {
          'norway-chess': [
            TournamentPlayer(name: 'Caruana, Fabiano', played: 4, score: 15),
            TournamentPlayer(name: 'Praggnanandhaa R', played: 4, score: 9),
          ],
        },
      );

      expect(match.player1Score, 1.5);
      expect(match.player2Score, 0.5);
    });
  });

  group('broadcast standings score resolution', () {
    test('preserves custom source score and updates played count', () {
      final resolved = resolveBroadcastStandingScore(
        sourceScore: 3.0,
        sourcePlayed: 1,
        calculatedScore: 1.0,
        calculatedPlayed: 1,
      );

      expect(resolved.score, 3.0);
      expect(resolved.played, 1);
    });
  });

  test('parses per-player customPoints from game players JSON', () {
    final player = Player.fromJson(const {
      'name': 'Alireza Firouzja',
      'rating': 2759,
      'customPoints': 3.0,
    });

    final card = PlayerCard.fromPlayer(player);

    expect(player.customPoints, 3.0);
    expect(card.customPoints, 3.0);
  });
}

GamesTourModel _game({
  required GameStatus status,
  String roundSlug = 'round-4',
  String whiteName = 'Carlsen, Magnus',
  String blackName = 'Gukesh D',
  double? whiteCustomPoints,
  double? blackCustomPoints,
  String tourId = 'norway-chess',
}) {
  return GamesTourModel(
    gameId: roundSlug,
    source: GameSource.supabase,
    whitePlayer: PlayerCard(
      name: whiteName,
      federation: 'NOR',
      title: 'GM',
      rating: 2840,
      countryCode: 'NOR',
      team: '',
      customPoints: whiteCustomPoints,
    ),
    blackPlayer: PlayerCard(
      name: blackName,
      federation: 'IND',
      title: 'GM',
      rating: 2732,
      countryCode: 'IND',
      team: '',
      customPoints: blackCustomPoints,
    ),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    roundId: roundSlug,
    roundSlug: roundSlug,
    tourId: tourId,
    tourSlug: 'norway-chess-2026',
  );
}
