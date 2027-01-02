import 'dart:math' as math;

import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/supabase/game/games.dart' show Player;
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/toby/toby_board_request.dart';
import 'package:chessever2/services/toby/toby_prediction.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerCard _player(String name, int rating) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: rating,
  countryCode: '',
  team: null,
);

GamesTourModel _game({int white = 0, int black = 0, String? speed}) =>
    GamesTourModel(
      gameId: 'toby-game',
      whitePlayer: _player('White', white),
      blackPlayer: _player('Black', black),
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: GameStatus.unknown,
      roundId: '',
      tourId: '',
      timeControl: speed,
    );

Position _after(List<String> ucis) {
  Position position = Chess.initial;
  for (final uci in ucis) {
    position = position.play(position.normalizeMove(NormalMove.fromUci(uci)));
  }
  return position;
}

const _pgn = '''
[Event "Tata Steel Masters"]
[Site "Wijk aan Zee"]
[White "A"]
[Black "B"]
[WhiteElo "2650"]
[BlackElo "2610"]
[TimeControl "5400+30"]
[Result "*"]

1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. O-O *
''';

void main() {
  group('the board request', () {
    test('reads the analysis line, PGN ratings and tags', () {
      final chessGame = ChessGame.fromPgn('g', _pgn);
      final ucis = ['e2e4', 'e7e5', 'g1f3', 'b8c6'];
      final state = ChessBoardStateNew(
        game: _game(speed: 'standard'),
        isAnalysisMode: true,
        analysisState: AnalysisBoardState(
          game: chessGame,
          movePointer: const [3],
          position: _after(ucis),
        ),
      );
      final request = buildTobyRequestFromBoardState(state)!;
      expect(request.startFen, isNull);
      expect(request.moves, ucis);
      expect(request.whiteRating, 2650);
      expect(request.blackRating, 2610);
      expect(request.timeControl, '5400+30');
      expect(request.category, 'standard');
      expect(request.site, 'Wijk aan Zee');
      expect(request.event, 'Tata Steel Masters');
      expect(request.isSupported, isTrue);
    });

    test('castling goes out in Toby\'s king-step form', () {
      final chessGame = ChessGame.fromPgn('g', _pgn);
      final state = ChessBoardStateNew(
        game: _game(white: 2700, black: 2500),
        isAnalysisMode: true,
        analysisState: AnalysisBoardState(
          game: chessGame,
          movePointer: const [6],
          position: _after([
            'e2e4',
            'e7e5',
            'g1f3',
            'b8c6',
            'f1c4',
            'f8c5',
            'e1g1',
          ]),
        ),
      );
      final request = buildTobyRequestFromBoardState(state)!;
      expect(request.moves.last, 'e1g1');
      // The game's own ratings win over the PGN tags.
      expect(request.whiteRating, 2700);
      expect(request.blackRating, 2500);
    });

    test('falls back to the played mainline when there is no tree', () {
      final ucis = ['d2d4', 'g8f6'];
      final state = ChessBoardStateNew(
        game: _game(white: 1900),
        allMoves: [for (final uci in ucis) NormalMove.fromUci(uci)],
        currentMoveIndex: 1,
        position: _after(ucis),
      );
      final request = buildTobyRequestFromBoardState(state)!;
      expect(request.moves, ucis);
      expect(request.whiteRating, 1900);
      expect(request.blackRating, isNull);
    });

    test('an engine update does not build the request again', () {
      final ucis = ['d2d4', 'g8f6'];
      final state = ChessBoardStateNew(
        game: _game(white: 1900),
        allMoves: [for (final uci in ucis) NormalMove.fromUci(uci)],
        currentMoveIndex: 1,
        position: _after(ucis),
      );
      final first = buildTobyRequestFromBoardState(state);
      // What a Stockfish report changes: the evaluation, not the line.
      final evaluated = state.copyWith(evaluation: 0.4, isEvaluating: true);
      expect(
        identical(buildTobyRequestFromBoardState(evaluated), first),
        isTrue,
      );
      // A different move is a different request.
      final earlier = state.copyWith(
        currentMoveIndex: 0,
        position: _after(ucis.take(1).toList()),
      );
      final back = buildTobyRequestFromBoardState(earlier)!;
      expect(back.moves, ['d2d4']);
      expect(identical(back, first), isFalse);
    });

    test(
      'recorded clocks follow the requested ply and enter the request key',
      () {
        final ucis = ['e2e4', 'e7e5', 'g1f3', 'b8c6'];
        final state = ChessBoardStateNew(
          game: _game(),
          allMoves: [for (final uci in ucis) NormalMove.fromUci(uci)],
          moveTimes: const ['04:30', '04:20', '03:45', '03:10'],
          currentMoveIndex: 2,
          position: _after(ucis.take(3).toList()),
        );
        final request = buildTobyRequestFromBoardState(state)!;
        expect(request.clocks, (whiteMs: 225000, blackMs: 260000));
        expect(
          request
              .copyWith(ratingOverride: 2400)
              .toBody(session: 'toby-session', have: TobyHave.none)['clocks'],
          {'whiteMs': 225000, 'blackMs': 260000},
        );
        final changed = buildTobyRequestFromBoardState(
          state.copyWith(moveTimes: const ['04:30', '04:20', '00:05', '03:10']),
        )!;
        expect(changed.clocks, (whiteMs: 5000, blackMs: 260000));
        expect(changed.cacheKey, isNot(request.cacheKey));
        final missing = buildTobyRequestFromBoardState(
          state.copyWith(moveTimes: const ['04:30', '--:--', '00:05', '03:10']),
        )!;
        expect(missing.clocks, isNull);
      },
    );

    test('live clocks are used only at the matching published position', () {
      final ucis = ['e2e4', 'e7e5', 'g1f3'];
      final tip = _after(ucis);
      final roundDate = DateTime.utc(2026, 12, 2, 14);
      final state = ChessBoardStateNew(
        game: _game().copyWith(
          fen: tip.fen,
          whiteClockSeconds: 0,
          blackClockSeconds: 28,
          gameDay: roundDate,
          lastMoveTime: roundDate,
          gameStatus: GameStatus.ongoing,
        ),
        allMoves: [for (final uci in ucis) NormalMove.fromUci(uci)],
        currentMoveIndex: 2,
        position: tip,
      );
      final request = buildTobyRequestFromBoardState(state)!;
      expect(request.clocks, (whiteMs: 0, blackMs: 28000));
      expect(request.liveClock, isNull);
      final moveTime = roundDate.add(const Duration(minutes: 1));
      final timestamped = buildTobyRequestFromBoardState(
        state.copyWith(game: state.game.copyWith(lastMoveTime: moveTime)),
      )!;
      expect(timestamped.liveClock, (
        at: moveTime.millisecondsSinceEpoch,
        whiteToMove: false,
      ));
      final earlier = state.copyWith(
        currentMoveIndex: 1,
        position: _after(ucis.take(2).toList()),
      );
      expect(buildTobyRequestFromBoardState(earlier)!.clocks, isNull);
    });

    test('players, day and the running clock wait for the switch', () {
      // A Gamebase that does not know the fields refuses the whole request.
      final game = ChessGame.fromPgn('g', '''
[Event "Tata Steel Masters"]
[Date "2027.01.16"]
[TimeControl "5400+30"]
[Result "*"]

1. e4 { [%clk 1:30:00] } e5 { [%clk 1:29:00] } 2. Nf3 { [%clk 1:28:00] } *
''');
      final ucis = ['e2e4', 'e7e5', 'g1f3'];
      final moveTime = DateTime.utc(2027, 1, 17, 0, 30);
      // As on screen: every board is in analysis mode.
      ChessBoardStateNew board({
        int? white = 1503014,
        int? black = 2016192,
        GameSource source = GameSource.supabase,
        int plies = 3,
      }) => ChessBoardStateNew(
        game: _game().copyWith(
          source: source,
          whitePlayer: _player('White', 2830).copyWith(fideId: white),
          blackPlayer: _player('Black', 2790).copyWith(fideId: black),
          fen: _after(ucis).fen,
          whiteClockSeconds: 5275,
          blackClockSeconds: 5340,
          lastMoveTime: moveTime,
          gameDay: DateTime.utc(2027, 1, 17),
          gameStatus: GameStatus.ongoing,
        ),
        allMoves: [for (final uci in ucis) NormalMove.fromUci(uci)],
        isAnalysisMode: true,
        analysisState: AnalysisBoardState(
          game: game,
          movePointer: [plies - 1],
          position: _after(ucis.take(plies).toList()),
        ),
      );
      Map facts(TobyRequest request) =>
          request.toBody(session: 'toby-session', have: TobyHave.none)['game']!
              as Map;
      const known = {
        'whiteRating',
        'blackRating',
        'timeControl',
        'category',
        'site',
        'event',
      };

      // Unpublished: the request is today's.
      final off = buildTobyRequestFromBoardState(board())!;
      expect(facts(off).keys.toSet(), known);
      expect(off.clocks, (whiteMs: 5280000, blackMs: 5340000));
      expect(off.liveClock, isNull);

      TobyRequest on(ChessBoardStateNew state) =>
          buildTobyRequestFromBoardState(state, gameInputs: true)!;
      final sent = on(board());
      expect(facts(sent)['whiteFideId'], '1503014');
      expect(facts(sent)['blackFideId'], '2016192');
      // The PGN's day, not the UTC day of a move played after midnight.
      expect(facts(sent)['date'], '2027-01-16');
      expect(sent.clocks, (whiteMs: 5275000, blackMs: 5340000));
      expect(sent.liveClock, (
        at: moveTime.millisecondsSinceEpoch,
        whiteToMove: false,
      ));
      // Another player is another reading, and a clock refresh keeps both.
      expect(on(board(black: 1)).cacheKey, isNot(sent.cacheKey));
      final later = tobyClockCheckpoint(
        sent,
        moveTime.add(const Duration(minutes: 11)).millisecondsSinceEpoch,
      ).request;
      expect(later.clocks!.blackMs, 5340000 - 600000);
      expect(facts(later), facts(sent));

      // What goes out after a 400 is a request without the new keys.
      final plain = sent.withoutPlayers()!;
      expect(facts(plain).keys.toSet(), known);
      expect(plain.clocks, sent.clocks);
      expect(plain.withoutPlayers(), isNull);

      // An earlier move has its recorded clocks, not the running one.
      expect(on(board(plies: 2)).clocks, (whiteMs: 5400000, blackMs: 5340000));
      expect(on(board(plies: 2)).liveClock, isNull);
      // An unknown side is left out; with nobody known, so is the day.
      expect(facts(on(board(white: null))).containsKey('whiteFideId'), isFalse);
      expect(facts(on(board(white: null, black: 0))).keys.toSet(), known);
      // A pasted or saved game can name anybody.
      for (final source in [GameSource.boardEditor, GameSource.savedAnalysis]) {
        expect(facts(on(board(source: source))).keys.toSet(), known);
      }
    });

    test('a rating goes out with whose it is only where the source says so', () {
      PlayerCard cloud(String name, int rating, {required int shown}) =>
          PlayerCard.fromPlayer(
            Player(
              name: name,
              title: '',
              rating: rating,
              fideId: 0,
              fed: '',
              clock: 0,
              team: '',
            ),
          ).copyWith(rating: shown);
      Map facts(
        String tags, {
        GameSource source = GameSource.boardEditor,
        bool? on = true,
      }) {
        final pgn = '$tags\n[WhiteElo "2964"]\n[BlackElo "2703"]\n\n1. e4 *\n';
        return buildTobyRequestFromBoardState(
              ChessBoardStateNew(
                // The board shows the PGN's numbers.
                game: _game().copyWith(
                  source: source,
                  whitePlayer: source == GameSource.supabase
                      ? cloud('White', 2525, shown: 2964)
                      : _player('White', 2964),
                  blackPlayer: source == GameSource.supabase
                      ? cloud('Black', 0, shown: 2703)
                      : _player('Black', 2703),
                ),
                isAnalysisMode: true,
                analysisState: AnalysisBoardState(
                  game: ChessGame.fromPgn('g', pgn),
                  movePointer: const [0],
                  position: _after(['e2e4']),
                ),
              ),
              gameInputs: on,
            )!.toBody(session: 'toby-session', have: TobyHave.none)['game']!
            as Map;
      }

      List<Object?> sent(Map game) => [
        for (final side in ['white', 'black']) ...[
          game['${side}Rating'],
          game['${side}RatingKind'],
        ],
      ];
      const unsaid = [2964, null, 2703, null];

      const event = '[Site "https://www.chess.com/events/2026-3-0-thursday/1"]';
      // Our cloud's rating is FIDE's; a side it does not know stays unsaid.
      expect(sent(facts(event, source: GameSource.supabase)), [
        2525,
        'fide',
        2703,
        null,
      ]);
      // Switched off, or over the board: as before.
      expect(sent(facts(event, source: GameSource.supabase, on: null)), unsaid);
      expect(
        sent(facts('[Site "Wijk aan Zee"]', source: GameSource.supabase)),
        unsaid,
      );

      const own =
          '[Site "Chess.com"]\n[Link "https://www.chess.com/game/live/123"]';
      expect(sent(facts(own)), [2964, 'chess.com', 2703, 'chess.com']);
      expect(sent(facts('[Site "https://lichess.org/AbCd1234"]')), [
        2964,
        'lichess',
        2703,
        'lichess',
      ]);
      // The same sites named by a saved broadcast or an archive prove nothing.
      for (final tags in [
        event,
        '[Site "Chess.com"]',
        '$own\n[BroadcastName "Titled Tuesday"]',
        '[Site "https://lichess.org/broadcast/a/b/AbCd1234"]',
      ]) {
        expect(sent(facts(tags)), unsaid, reason: tags);
      }
      expect(sent(facts(own, source: GameSource.gamebase)), unsaid);
    });

    test('threats mode, other variants and lines that miss the board are '
        'not read', () {
      final ucis = ['e2e4'];
      final base = ChessBoardStateNew(
        game: _game(),
        allMoves: [for (final uci in ucis) NormalMove.fromUci(uci)],
        currentMoveIndex: 0,
        position: _after(ucis),
      );
      expect(buildTobyRequestFromBoardState(base), isNotNull);
      expect(
        buildTobyRequestFromBoardState(base.copyWith(isThreatsMode: true)),
        isNull,
      );
      expect(
        buildTobyRequestFromBoardState(base, targetFen: _after(['d2d4']).fen),
        isNull,
      );
      final chess960 = ChessGame.fromPgn(
        'g',
        '[Variant "Chess960"]\n[Result "*"]\n\n1. e4 *\n',
      );
      expect(
        buildTobyRequestFromBoardState(
          base.copyWith(
            analysisState: base.analysisState.copyWith(game: chess960),
          ),
        ),
        isNull,
      );
    });

    test('a freestyle game is read from the move castling is over', () {
      // Fecker - Schoppen, Grenke 2026, with clocks added on the last moves.
      final game = ChessGame.fromPgn('g', '''
[Variant "Chess960"]
[SetUp "1"]
[FEN "rnbkqbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBKQBNR w KQkq - 0 1"]
[Result "*"]

1. d4 f5 2. Nc3 Nf6 3. e4 fxe4 4. Nxe4 Nc6 5. Nf3 e6 6. Bb5 Be7 7. Qe2 a6
8. Bxc6 bxc6 9. O-O Qg6 10. Nc5 O-O { [%clk 1:00:00] }
11. c4 { [%clk 0:59:00] } a5 *
''');
      ChessBoardStateNew at(int plies) => ChessBoardStateNew(
        game: _game(),
        isAnalysisMode: true,
        analysisState: AnalysisBoardState(
          game: game,
          movePointer: [plies - 1],
          position: Chess.fromSetup(
            Setup.parseFen(game.mainline[plies - 1].fen),
          ),
        ),
      );
      expect(buildTobyRequestFromBoardState(at(19)), isNull);
      final ready = buildTobyRequestFromBoardState(at(20))!;
      expect(ready.startFen, game.mainline[19].fen);
      expect(ready.startFen!.split(' ')[2], '-');
      expect(ready.moves, isEmpty);
      final later = buildTobyRequestFromBoardState(at(21))!;
      expect(later.startFen, ready.startFen);
      expect(later.moves, ['c2c4']);
      // The clocks are still found by the game's own move count.
      expect(later.clocks, (whiteMs: 3540000, blackMs: 3600000));
    });

    test('replay normalises castling and rejects illegal lines', () {
      final start = Chess.initial.fen;
      final line = ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5', 'e1h1'];
      final target = _after(line).fen;
      expect(replayTobyLine(start, line, target)!.last, 'e1g1');
      expect(replayTobyLine(start, ['e2e5'], target), isNull);
      expect(replayTobyLine(start, ['e2e4'], target), isNull);
    });
  });

  group('readings as engine lines', () {
    test('the pseudo evaluation fills the bar to White\'s expected score', () {
      double fill(double pawns) => 1 / (1 + math.exp(-pawns / 3));
      for (final wdl in const [
        TobyWdl(white: 0.30, draw: 0.55, black: 0.15),
        TobyWdl(white: 0.05, draw: 0.20, black: 0.75),
        TobyWdl(white: 0.5, draw: 0, black: 0.5),
      ]) {
        expect(
          fill(tobyPseudoEvaluation(wdl)),
          closeTo(wdl.white + wdl.draw / 2, 1e-9),
        );
      }
      expect(
        tobyPseudoEvaluation(const TobyWdl(white: 1, draw: 0, black: 0)),
        9.9,
      );
      expect(
        tobyPseudoEvaluation(const TobyWdl(white: 0, draw: 0, black: 1)),
        -9.9,
      );
    });

    test('the badge shows a whole-number chance', () {
      expect(tobyEngineLineChance(0.344), '34%');
      expect(tobyEngineLineChance(0.345), '35%');
      expect(tobyEngineLineChance(0.004), '<1%');
      expect(tobyEngineLineChance(0), '0%');
      expect(tobyEngineLineChance(1), '100%');
    });

    test('lines take the configured count, move outcome first', () {
      final reading = TobyReading.fromJson({
        'stage': 'final',
        'sideToMove': 'white',
        'moves': [
          {
            'uci': 'e2e4',
            'san': 'e4',
            'probability': 0.45,
            'wdl': {'white': 0.31, 'draw': 0.46, 'black': 0.23},
          },
          {'uci': 'd2d4', 'san': 'd4', 'probability': 0.38, 'wdl': null},
          {'uci': 'g1f3', 'san': 'Nf3', 'probability': 0.0005},
        ],
        'positionWdl': {'white': 0.2, 'draw': 0.5, 'black': 0.3},
        'otherProbability': 0.1695,
        'otherMoveCount': 17,
      })!;
      final lines = tobyEngineLines(reading, 2);
      expect(lines.map((line) => line.uci), ['e2e4', 'd2d4']);
      expect(lines.map((line) => line.label), ['45%', '38%']);
      expect(lines[0].whiteCp, greaterThan(0));
      // No outcome of its own: the position's (White slightly worse).
      expect(lines[1].whiteCp, lessThan(0));
      expect(tobyEngineLines(reading, 5).last.label, '<1%');
    });

    test('a line\'s badge text joins its identity', () {
      final move = NormalMove.fromUci('e2e4');
      final plain = AnalysisLine(moves: [move], sanMoves: const ['e4']);
      final labelled = plain.copyWith(evalLabel: '34%');
      expect(labelled == plain, isFalse);
      expect(labelled.displayEval, '34%');
      expect(labelled.copyWith(evaluation: 1).evalLabel, '34%');
    });
  });

  group('the engine setting', () {
    test('is device-local and defaults to Stockfish', () {
      expect(const EngineSettings().engineSource, EngineSource.stockfish);
      final cloud = const EngineSettings();
      expect(
        applyDeviceLocalEngineSettings(cloud, {
          'engineSource': 'toby',
        }).usesToby,
        isTrue,
      );
      expect(
        applyDeviceLocalEngineSettings(
          cloud.copyWith(engineSource: EngineSource.toby),
          const {},
        ).usesToby,
        isTrue,
      );
      expect(engineSourceFromName('nonsense'), EngineSource.stockfish);
    });
  });
}
