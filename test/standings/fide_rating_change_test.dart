import 'package:chessever2/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever2/screens/standings/utils/player_event_share_utils.dart';
import 'package:chessever2/screens/standings/widgets/player_event_share_image_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';

PlayerCard _card(String name, int rating) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: rating,
  countryCode: '',
  team: null,
);

/// One game of IM Atilla Kuru (2523; K 10 classical, K 40 rapid) in the
/// Croatian Team Championship 2026, as the tournament list holds it: no PGN,
/// the event labelled rapid, the section classical.
GamesTourModel _kuruGame(
  int round,
  int opponent,
  GameStatus status, {
  required bool white,
  String? fen,
  String? lastMove = 'e2e4',
  String? clockText = '90/40 + 30 min + 30 sec/move',
  String? declared = 'standard',
}) {
  final kuru = _card('Kuru, Atilla', 2523);
  final other = _card('Opponent $round', opponent);
  return GamesTourModel(
    gameId: 'r$round',
    roundId: 'r$round',
    roundSlug: 'round-$round',
    tourId: 'EkpniHMl',
    whitePlayer: white ? kuru : other,
    blackPlayer: white ? other : kuru,
    whiteTimeDisplay: '',
    blackTimeDisplay: '',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: status,
    fen: fen ?? '8/8/8/4k3/8/4K3/8/8 w - - 0 60',
    lastMove: lastMove,
    isPgnDeferred: true,
    timeControl: 'rapid',
    timeControlText: clockText,
    fideTimeControl: declared,
  );
}

final _kuruEvent = [
  _kuruGame(1, 2615, GameStatus.whiteWins, white: false),
  // Black never moved: a forfeit recorded after 1. d4.
  _kuruGame(
    2,
    2550,
    GameStatus.whiteWins,
    white: true,
    fen: 'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq - 0 1',
    lastMove: 'd2d4',
  ),
  _kuruGame(3, 2630, GameStatus.whiteWins, white: false),
  _kuruGame(4, 2526, GameStatus.draw, white: false),
  _kuruGame(5, 2585, GameStatus.draw, white: true),
  _kuruGame(6, 2523, GameStatus.draw, white: false),
  _kuruGame(7, 2648, GameStatus.draw, white: true),
  _kuruGame(8, 2608, GameStatus.whiteWins, white: false),
  _kuruGame(9, 2566, GameStatus.whiteWins, white: true),
];

void main() {
  group('a classical section under an event labelled rapid', () {
    // What `chess_players` holds for him: K per rating list.
    const kByPool = {'standard': 10, 'rapid': 40, 'blitz': 20};

    List<PlayerEventShareGameRow> rows() => [
      for (final game in _kuruEvent)
        () {
          final white = game.whitePlayer.name == 'Kuru, Atilla';
          final opponent = white ? game.blackPlayer : game.whitePlayer;
          final score = game.gameStatus == GameStatus.draw
              ? 0.5
              : (game.gameStatus == GameStatus.whiteWins) == white
              ? 1.0
              : 0.0;
          final pool = scorecardFormatForGame(game)!;
          final unplayed = isUnplayedGame(game);
          return PlayerEventShareGameRow(
            roundLabel: null,
            countryCode: '',
            title: 'GM',
            name: opponent.name,
            rating: opponent.rating,
            ratingPool: pool,
            isUnplayed: unplayed,
            ratingChange: unplayed
                ? null
                : calculateFideRatingChange(
                    playerRating: 2523,
                    opponentRating: opponent.rating,
                    actualScore: score,
                    kFactor: kByPool[pool],
                  ),
            result: '$score',
            outcome: score == 1
                ? PlayerEventGameOutcome.win
                : score == 0
                ? PlayerEventGameOutcome.loss
                : PlayerEventGameOutcome.draw,
            isWhite: white,
          );
        }(),
    ];

    test('every game is on the classical list', () {
      expect(_kuruEvent.map(ratingPoolForGame).toSet(), {'standard'});
      expect(_kuruEvent.map(scorecardFormatForGame).toSet(), {'standard'});
    });

    test('a row cached before the section label was read', () {
      // The disk cache holds the clock text and the event label, not the
      // section's own label: the clock is enough.
      expect(
        ratingPoolForGame(
          _kuruGame(
            1,
            2615,
            GameStatus.whiteWins,
            white: false,
            declared: null,
          ),
        ),
        'standard',
      );
    });

    test('with nothing from the section, the event label stands', () {
      expect(
        ratingPoolForGame(
          _kuruGame(
            1,
            2615,
            GameStatus.whiteWins,
            white: false,
            declared: null,
            clockText: null,
          ),
        ),
        'rapid',
      );
    });

    test('K 10, not the K 40 of his rapid rating', () {
      final changes = [for (final row in rows()) row.ratingChange];
      expect(changes[1], isNull, reason: 'the round 2 forfeit is not rated');
      const expected = [-3.71, null, -3.51, 0.04, 0.88, 0.0, 1.73, -3.80, 5.62];
      for (var i = 0; i < expected.length; i++) {
        if (expected[i] == null) continue;
        expect(
          changes[i],
          closeTo(expected[i]!, 0.005),
          reason: 'round ${i + 1}',
        );
      }
    });

    test('the event total is -3, as Lichess and chess-results have it', () {
      // The reported card read +11: nine games at K 40, the forfeit among
      // them.
      expect(resolvePlayerEventRatingDiff(rows: rows()), -3);
      expect(
        resolvePlayerEventRatingDiff(
          rows: rows(),
          sourcePlayed: 9,
          fallbackRatingDiff: 11,
        ),
        -3,
      );
    });

    test('only forfeits leaves the published total', () {
      final forfeit = rows()[1];
      expect(
        resolvePlayerEventRatingDiff(rows: [forfeit], fallbackRatingDiff: 4),
        4,
      );
      expect(resolvePlayerEventRatingDiff(rows: [forfeit]), isNull);
    });
  });

  group('isUnplayedGame', () {
    final played = _kuruEvent.first;
    final forfeit = _kuruEvent[1];

    test('a result after one move, Black still to reply', () {
      expect(isUnplayedGame(forfeit), isTrue);
      expect(isScorecardRatedGame(forfeit), isFalse);
      expect(isUnplayedGame(played), isFalse);
      expect(isScorecardRatedGame(played), isTrue);
    });

    test('a game still being played after one move is not a forfeit', () {
      expect(
        isUnplayedGame(forfeit.copyWith(gameStatus: GameStatus.ongoing)),
        isFalse,
      );
    });

    test('both sides moved', () {
      expect(
        isUnplayedGame(
          forfeit.copyWith(
            fen: 'rnbqkbnr/pppp1ppp/8/4p3/3P4/8/PPP1PPPP/RNBQKBNR w KQkq - 0 2',
            lastMove: 'e7e5',
          ),
        ),
        isFalse,
      );
    });

    test('a result with no move at all is not decided here', () {
      // A board that was not relayed looks the same as a no-show.
      final noMoves = GamesTourModel(
        gameId: 'g',
        roundId: 'r',
        tourId: 't',
        whitePlayer: _card('A', 2400),
        blackPlayer: _card('B', 2400),
        whiteTimeDisplay: '',
        blackTimeDisplay: '',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.blackWins,
        fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
      expect(isUnplayedGame(noMoves), isFalse);
    });

    // A no-show with no move at all: 0-1, the start position, no last move.
    // The tournament list loads the PGN of such a row (tourIndexNeedsPgn).
    GamesTourModel noShow({String? pgn}) => GamesTourModel(
      gameId: 'wxD4860L',
      roundId: 'r',
      tourId: 'EkpniHMl',
      whitePlayer: _card('Motylev, Alexander', 2550),
      blackPlayer: _card('Opponent', 2600),
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: GameStatus.blackWins,
      fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      pgn: pgn,
    );

    test('the PGN says so, and a double forfeit', () {
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "Unplayed"]\n\n0-1')),
        isTrue,
      );
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "White wins by forfeit"]')),
        isTrue,
      );
      expect(isUnplayedGame(noShow(pgn: '[Termination "Walkover"]')), isTrue);
      expect(isUnplayedGame(played.copyWith(isDoubleForfeit: true)), isTrue);
      // The same row from a board that was not relayed.
      expect(isUnplayedGame(noShow(pgn: '[Result "0-1"]\n\n0-1')), isFalse);
      expect(isUnplayedGame(noShow()), isFalse);
    });

    test('a no-show on chess.com has no move and says how it ended', () {
      // Freestyle Friday: White never moved and lost on time. The same
      // round has "1. f4" and then a timeout, unplayed by position.
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "timeout"]\n\n0-1')),
        isTrue,
      );
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "aborted"]\n\n0-1')),
        isTrue,
      );
      // A game with moves that ended on time is a game.
      expect(
        isUnplayedGame(
          noShow(pgn: '[Termination "timeout"]\n\n1. e4 e5 2. Nf3 0-1'),
        ),
        isFalse,
      );
    });

    test('a played game whose stored position never left move 1', () {
      // Marshall August Premier Open 2026, R5KKecYu: nine plies in the PGN,
      // the row's position still after 1. e4. Lichess rated it.
      final stuck = forfeit.copyWith(
        pgn:
            '[White "Jain"]\n[Black "Shevelenko"]\n[Result "1-0"]\n\n'
            '1. e4 { [%clk 1:30:00] } 1... c5 { [%clk 1:30:00] } 2. Nf3 d6 '
            '3. d4 cxd4 4. Nxd4 Nf6 5. Nb5 1-0',
        isPgnDeferred: false,
      );
      expect(isUnplayedGame(stuck), isFalse);
      expect(isScorecardRatedGame(stuck), isTrue);
      // A header that looks like a move is not one.
      expect(
        isUnplayedGame(
          forfeit.copyWith(
            pgn: '[White "Nf3 Club"]\n[Black "e5 e4"]\n\n1. d4 1-0',
          ),
        ),
        isTrue,
      );
    });

    test('a loss on the clock is a played game', () {
      // PGN's word for it is "Time forfeit" (11 games in 30 days, each of
      // them longer than three moves).
      expect(
        isUnplayedGame(played.copyWith(pgn: '[Termination "Time forfeit"]')),
        isFalse,
      );
      expect(
        isUnplayedGame(noShow(pgn: '[Termination "time forfeit"]')),
        isFalse,
      );
    });

    test('both sides moved: rated, whatever the termination says', () {
      // A forfeit for a ringing phone on move 20 is a rated game.
      expect(
        isUnplayedGame(played.copyWith(pgn: '[Termination "Forfeit"]')),
        isFalse,
      );
      expect(
        isScorecardRatedGame(played.copyWith(pgn: '[Termination "Forfeit"]')),
        isTrue,
      );
    });

    test('a row loaded after 1. e4 and finished in the same session', () {
      // The list patches in the result of a live game and keeps the
      // position and PGN it loaded. That position is not the final one.
      for (final pgn in [
        '[Result "*"]\n\n1. e4 *',
        '[White "A"]\n\n1. e4 { [%clk 1:30:00] } *\n',
      ]) {
        final patched = forfeit.copyWith(pgn: pgn, isPgnDeferred: false);
        expect(isUnplayedGame(patched), isFalse, reason: pgn);
        expect(isScorecardRatedGame(patched), isTrue, reason: pgn);
      }
      // The forfeit itself, with its own PGN.
      expect(
        isUnplayedGame(forfeit.copyWith(pgn: '[Result "1-0"]\n\n1. d4 1-0')),
        isTrue,
      );
    });
  });

  group('ratingPoolForGame precedence', () {
    final classical = _kuruEvent.first.copyWith(timeControl: 'standard');

    test('a list row and the same game with its PGN agree', () {
      // "90+30" is minutes. Read as seconds it made the rows that carry PGN
      // rapid and the rest classical: two lists in one classical section.
      final withPgn = classical.copyWith(
        pgn: '[TimeControl "90+30"]\n\n1. e4 e5',
        isPgnDeferred: false,
      );
      expect(ratingPoolForGame(withPgn), ratingPoolForGame(classical));
      expect(ratingPoolForGame(withPgn), 'standard');
    });

    test('a tag that reads two ways is left to the section', () {
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "60+30"]')),
        'standard',
      );
      expect(
        ratingPoolForGame(
          classical.copyWith(
            pgn: '[TimeControl "120"]',
            timeControlText: '3 min + 2 sec / move',
            fideTimeControl: 'blitz',
            timeControl: 'blitz',
          ),
        ),
        'blitz',
      );
    });

    test('a tiebreak inside a classical section keeps its own list', () {
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "900+10"]')),
        'rapid',
      );
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "15+10"]')),
        'rapid',
      );
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "180+2"]')),
        'blitz',
      );
      expect(
        ratingPoolForGame(classical.copyWith(roundSlug: 'tiebreak-1-rapid-1')),
        'rapid',
      );
      expect(
        ratingPoolForGame(classical, roundName: 'Game 1 | Blitz'),
        'blitz',
      );
      expect(scorecardFormatForGame(classical, stageName: 'Blitz'), 'blitz');
    });

    test('the default "standard" of a section does not hide a fast clock', () {
      final rapidSection = classical.copyWith(
        timeControl: 'rapid',
        timeControlText: '15 min + 10 sec',
      );
      expect(ratingPoolForGame(rapidSection), 'rapid');
      // A clock that cannot be read: the event's label, as before.
      expect(
        ratingPoolForGame(
          rapidSection.copyWith(
            timeControl: 'blitz',
            timeControlText: 'R1-4: 15+5, R5-8: 90+30',
          ),
        ),
        'blitz',
      );
    });

    test('ten minutes flat follows its section', () {
      const tag = '[TimeControl "600"]';
      // Russian Rapid Championship 2026 carries it on a 15+10 section.
      expect(
        ratingPoolForGame(
          classical.copyWith(
            pgn: tag,
            timeControl: 'rapid',
            timeControlText: '15 min + 10 sec / move',
            fideTimeControl: 'rapid',
          ),
        ),
        'rapid',
      );
      // Esports World Cup: the text reader declines, the label says rapid.
      expect(
        ratingPoolForGame(
          classical.copyWith(
            pgn: tag,
            timeControl: 'rapid',
            timeControlText: '10 min, no increment',
          ),
        ),
        'rapid',
      );
      // A ten-minute tiebreak inside a classical section is never classical.
      expect(ratingPoolForGame(classical.copyWith(pgn: tag)), 'blitz');
    });

    test('a lone "30" is an increment, not a thirty-minute game', () {
      expect(
        ratingPoolForGame(classical.copyWith(pgn: '[TimeControl "30"]')),
        'standard',
      );
    });

    test('a section cloned with the wrong clock goes by its name', () {
      // Biel 2026 Triathlon, classical section: the rapid section's text.
      final biel = classical.copyWith(
        timeControlText: '10 minutes + 5 seconds increment per move',
        sectionName: 'Biel 2026 | Biel Hospital Center(TRI)|Standard',
      );
      expect(ratingPoolForGame(biel), 'standard');
      // London Chess Classic 2026: Super Rapidplay under the Masters clock.
      final rapidplay = classical.copyWith(
        timeControl: 'rapid',
        timeControlText:
            '40 moves in 90 min f.b. 30 minutes with 30 seconds added per move',
        sectionName: 'London Chess Classic 2026: Super Rapidplay',
      );
      expect(ratingPoolForGame(rapidplay), 'rapid');
      expect(
        ratingPoolForGame(
          rapidplay.copyWith(sectionName: 'London Chess Classic 2026: Masters'),
        ),
        'standard',
      );
    });

    test('an imported PGN is not read as a section', () {
      // The file intake keeps the PGN header as the clock text. A Lichess
      // export writes seconds: "60+0" is one minute, not sixty.
      final imported = GamesTourModel(
        gameId: 'import',
        source: GameSource.boardEditor,
        roundId: 'import_preview',
        tourId: 'import_preview',
        whitePlayer: _card('A', 2400),
        blackPlayer: _card('B', 2400),
        whiteTimeDisplay: '',
        blackTimeDisplay: '',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.draw,
        pgn: '[TimeControl "60+0"]\n\n1. e4 e5',
        timeControl: 'blitz',
        timeControlText: '60+0',
      );
      expect(ratingPoolForGame(imported), 'blitz');
    });

    test('a blitz side event of a classical festival', () {
      expect(
        ratingPoolForGame(
          classical.copyWith(timeControlText: '3 min + 2 sec / move'),
        ),
        'blitz',
      );
    });
  });

  test('performance uses the same FIDE dp table as Direct', () {
    expect(
      calculateFidePerformanceRating(
        opponentRatings: [2344, 2665, 2453, 2469, 2743, 2644, 2642, 2391, 2676],
        score: 6.5,
      ),
      2725,
    );
    expect(
      calculateFidePerformanceRating(opponentRatings: [2728], score: 1),
      3528,
    );
    expect(
      calculateFidePerformanceRating(opponentRatings: [2792], score: 0),
      1992,
    );
    expect(
      calculateFidePerformanceRating(opponentRatings: [0], score: 1),
      isNull,
    );
  });

  test(
    'a PGN tiebreak time control overrides the enclosing classical event',
    () {
      final game = GamesTourModel(
        gameId: 'g',
        roundId: 'r',
        tourId: 't',
        whitePlayer: PlayerCard(
          name: 'A',
          federation: '',
          title: '',
          rating: 2400,
          countryCode: '',
          team: null,
        ),
        blackPlayer: PlayerCard(
          name: 'B',
          federation: '',
          title: '',
          rating: 2400,
          countryCode: '',
          team: null,
        ),
        whiteTimeDisplay: '',
        blackTimeDisplay: '',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.draw,
        timeControl: 'standard',
      );
      expect(
        ratingPoolForGame(game.copyWith(pgn: '[TimeControl "900+10"]')),
        'rapid',
      );
      expect(
        ratingPoolForGame(game.copyWith(pgn: '[TimeControl "300+3"]')),
        'blitz',
      );
      expect(
        ratingPoolForGame(game.copyWith(pgn: '[TimeControl "5400+30"]')),
        'standard',
      );
      expect(
        ratingPoolForGame(game.copyWith(pgn: '[TimeControl "600"]')),
        'blitz',
      );
      expect(
        ratingPoolForGame(game.copyWith(pgn: '[TimeControl "600+1"]')),
        'rapid',
      );
      expect(
        ratingPoolForGame(game.copyWith(timeControl: 'classical')),
        'standard',
      );
      expect(
        ratingPoolForGame(game.copyWith(roundSlug: 'game-1-blitz')),
        'blitz',
      );
      expect(
        ratingPoolForGame(game.copyWith(roundSlug: 'game-5-rapid')),
        'rapid',
      );
      expect(
        ratingPoolForGame(
          game.copyWith(
            roundSlug: 'game-7-fast-classic',
            pgn: '[TimeControl "2700+10"]',
          ),
        ),
        'standard',
      );
      expect(
        ratingPoolForGame(
          game.copyWith(roundSlug: 'semifinals-game-1-blitz-2'),
        ),
        'blitz',
      );
      expect(
        scorecardFormatForGame(game, roundName: 'Game 1 | Blitz'),
        'blitz',
      );
      expect(
        scorecardFormatForGame(game, stageName: 'Blitz Tiebreak'),
        'blitz',
      );
      expect(
        scorecardFormatForGame(
          game,
          roundName: 'Armageddon',
          stageName: 'Blitz Tiebreak',
        ),
        isNull,
      );
      expect(
        scorecardFormatForGame(
          game,
          roundName: 'Game 7 | Fast Classic',
          stageName: 'Blitz Tiebreak',
        ),
        'standard',
      );
      final mixedGames = [
        game.copyWith(roundSlug: 'game-5-rapid'),
        game.copyWith(roundSlug: 'game-1-blitz'),
        game.copyWith(roundSlug: 'armageddon', timeControl: 'blitz'),
        game.copyWith(roundSlug: 'game-7-fast-classic'),
      ];
      expect(mixedGames.map(scorecardFormatForGame), [
        'rapid',
        'blitz',
        null,
        'standard',
      ]);
      expect(isScorecardRatedGame(game), isFalse);
      expect(
        isScorecardRatedGame(game.copyWith(pgn: '1. e4 e5 1/2-1/2')),
        isTrue,
      );
      expect(
        isScorecardRatedGame(
          game.copyWith(lastMove: 'e2e4', roundSlug: 'armageddon'),
        ),
        isFalse,
      );
      expect(
        isScorecardRatedGame(
          game.copyWith(lastMove: 'e2e4', isDoubleForfeit: true),
        ),
        isFalse,
      );
      expect(
        isScorecardRatedGame(game.copyWith(pgn: '[Termination "Unplayed"]')),
        isFalse,
      );
    },
  );

  group('fideKFactorForSelectedRating', () {
    test('uses K=10 when the selected rating is 2400 or higher', () {
      expect(fideKFactorForSelectedRating(2400), 10);
      expect(fideKFactorForSelectedRating(2491), 10);
      expect(fideKFactorForSelectedRating(2610), 10);
    });

    test('keeps the simple K=20 fallback below 2400', () {
      expect(fideKFactorForSelectedRating(2399), 20);
      expect(fideKFactorForSelectedRating(1500), 20);
    });
  });

  group('scoreCardFallbackKFactorForSelectedRating', () {
    test('uses K=10 for selected rapid or blitz ratings at 2400+', () {
      expect(
        scoreCardFallbackKFactorForSelectedRating(2491, timeControl: 'rapid'),
        10,
      );
      expect(
        scoreCardFallbackKFactorForSelectedRating(2610, timeControl: 'blitz'),
        10,
      );
    });

    test('preserves titled-player fallback below 2400 for standard games', () {
      expect(
        scoreCardFallbackKFactorForSelectedRating(
          2399,
          title: 'GM',
          timeControl: 'standard',
        ),
        10,
      );
    });
  });

  group('calculateFideRatingChange', () {
    test(
      'draw vs higher-rated opponent uses K=10 for selected 2400+ rating',
      () {
        final change = calculateFideRatingChange(
          playerRating: 2491,
          opponentRating: 2605,
          actualScore: 0.5,
        );

        expect(change, closeTo(1.58, 0.01));
      },
    );

    test('same draw is doubled with K=20 below 2400', () {
      final change = calculateFideRatingChange(
        playerRating: 2399,
        opponentRating: 2513,
        actualScore: 0.5,
      );

      expect(change, closeTo(3.16, 0.01));
    });
  });
}
