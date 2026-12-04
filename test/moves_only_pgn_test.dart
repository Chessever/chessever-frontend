import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/utils/moves_only_export.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/pgn_export_utils.dart';
import 'package:flutter_test/flutter_test.dart';

/// Copy level `moves` (contract section 10): what leaves the board is the
/// headers and the main line only, through one helper, [movesOnlyPgn].

const _annotated = r'''[Event "Reykjavik 1972"]
[Site "Reykjavik ISL"]
[Date "1972.07.23"]
[Round "6"]
[White "Fischer, Robert James"]
[Black "Spassky, Boris V"]
[Result "1-0"]
[Annotator "Kasparov"]
[ChessEverReport "v1:abc"]

{ A famous game. } 1. c4 { [%clk 1:59:00] [%eval 0.2] English! } e6 $6
2. Nf3 d5 (2... Nf6 3. g3 (3. Nc3 { also good } Bb4) 3... d5) 3. d4!? Nf6
4. Nc3 $1 Be7 { [%cal Ge7e5] Solid } 5. Bg5 O-O 1-0''';

String _movetext(String pgn) {
  final split = pgn.indexOf('\n\n');
  return split < 0 ? pgn.trim() : pgn.substring(split + 2).trim();
}

void main() {
  group('movesOnlyPgn', () {
    final out = movesOnlyPgn(_annotated);

    test('keeps the main line and the result, nothing else', () {
      expect(
        _movetext(out),
        '1. c4 e6 2. Nf3 d5 3. d4 Nf6 4. Nc3 Be7 5. Bg5 O-O 1-0',
      );
    });

    test('drops comments, command comments included', () {
      expect(out, isNot(contains('{')));
      expect(out, isNot(contains('%clk')));
      expect(out, isNot(contains('%eval')));
      expect(out, isNot(contains('%cal')));
      expect(out, isNot(contains('famous')));
    });

    test('drops nested variations', () {
      expect(out, isNot(contains('(')));
      expect(out, isNot(contains('Bb4')));
      expect(out, isNot(contains('g3')));
    });

    test(r'drops NAGs written as $n and as !? suffixes', () {
      expect(out, isNot(contains(r'$')));
      expect(_movetext(out), isNot(contains('!')));
      expect(_movetext(out), isNot(contains('?')));
    });

    test('keeps the headers and the Result, without the report headers', () {
      expect(out, contains('[Event "Reykjavik 1972"]'));
      expect(out, contains('[White "Fischer, Robert James"]'));
      expect(out, contains('[Annotator "Kasparov"]'));
      expect(out, contains('[Result "1-0"]'));
      expect(out, isNot(contains('ChessEverReport')));
    });

    test('a result only in the movetext is kept', () {
      final bare = movesOnlyPgn('1. e4 { hi } e5 (1... c5) 2. Nf3 0-1');
      expect(_movetext(bare), '1. e4 e5 2. Nf3 0-1');
      expect(bare, contains('[Result "0-1"]'));
    });

    test('an unfinished game keeps *', () {
      final open = movesOnlyPgn('[Result "*"]\n\n1. d4 \$1 d5 *');
      expect(_movetext(open), '1. d4 d5 *');
    });

    test('½-½ is written as 1/2-1/2, in the header and the movetext', () {
      final drawn = movesOnlyPgn('[Result "½-½"]\n\n1. e4 e5');
      expect(drawn, contains('[Result "1/2-1/2"]'));
      expect(_movetext(drawn), '1. e4 e5 1/2-1/2');
    });

    test('a set-up position keeps its FEN and numbers from it', () {
      const fen = '4k3/8/8/8/8/8/4P3/4K3 b - - 0 40';
      final setUp = movesOnlyPgn(
        '[SetUp "1"]\n[FEN "$fen"]\n[Result "*"]\n\n'
        '40... Kd7 { [%clk 0:01:00] } (40... Ke7 41. e4) 41. e4 \$2 Ke6 *',
      );
      expect(setUp, contains('[FEN "$fen"]'));
      expect(setUp, contains('[SetUp "1"]'));
      expect(_movetext(setUp), '40... Kd7 41. e4 Ke6 *');
    });

    test('reads back as the same main line with no analysis', () {
      final game = ChessGame.fromPgn('g', out);
      expect(game.mainline.map((m) => m.san), [
        'c4', 'e6', 'Nf3', 'd5', 'd4', 'Nf6', 'Nc3', 'Be7', 'Bg5', 'O-O', //
      ]);
      for (final move in game.mainline) {
        expect(move.comments ?? const [], isEmpty);
        expect(move.nags ?? const [], isEmpty);
        expect(move.variations ?? const [], isEmpty);
        expect(move.clockTime, isNull);
        expect(move.eval, isNull);
      }
      expect(game.rootComments, isEmpty);
    });

    test('is idempotent, and leaves an empty PGN alone', () {
      expect(movesOnlyPgn(out), out);
      expect(movesOnlyPgn(''), '');
    });
  });

  group('moves-only copies on the board', () {
    test('Save to Library stores the main line, metadata kept', () {
      final full = ChessGame.fromPgn('g1', _annotated);
      expect(
        full.mainline.any((m) => (m.variations ?? const []).isNotEmpty),
        isTrue,
      );
      final saved = movesOnlyChessGame(full);
      expect(saved.gameId, 'g1');
      expect(saved.mainline.map((m) => m.san).length, 10);
      for (final move in saved.mainline) {
        expect(move.comments ?? const [], isEmpty);
        expect(move.nags ?? const [], isEmpty);
        expect(move.variations ?? const [], isEmpty);
        expect(move.clockTime, isNull);
        expect(move.eval, isNull);
      }
      expect(saved.rootComments, isEmpty);
      expect(saved.analysisBackup, isNull);
      expect(saved.metadata['Annotator'], 'Kasparov');
      expect(saved.metadata['Result'], '1-0');
      expect(saved.metadata.containsKey('ChessEverReport'), isFalse);
    });

    test('a like saves the moves-only PGN, same game', () {
      final game = GamesTourModel(
        gameId: 'g1',
        source: GameSource.boardEditor,
        whitePlayer: PlayerCard(
          name: 'Fischer',
          title: '',
          rating: 0,
          federation: '',
          countryCode: '',
          team: null,
        ),
        blackPlayer: PlayerCard(
          name: 'Spassky',
          title: '',
          rating: 0,
          federation: '',
          countryCode: '',
          team: null,
        ),
        whiteTimeDisplay: '--:--',
        blackTimeDisplay: '--:--',
        whiteClockCentiseconds: 0,
        blackClockCentiseconds: 0,
        gameStatus: GameStatus.whiteWins,
        roundId: '',
        tourId: '',
        pgn: _annotated,
      );
      final liked = movesOnlyGameModel(game);
      expect(liked.gameId, game.gameId);
      expect(liked.likeId, game.likeId);
      expect(liked.pgn, movesOnlyPgn(_annotated));
      expect(movesOnlyGameModel(game.copyWith(pgn: '')).pgn, '');
    });
  });
}
