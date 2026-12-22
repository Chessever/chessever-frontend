import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/library/utils/load_saved_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

SavedAnalysis _like(String pgn) => SavedAnalysis(
  id: 'saved-like',
  userId: 'viewer',
  title: 'A liked game',
  chessGame: ChessGame.fromPgn('saved-like', pgn),
  analysisState: const {},
  variationComments: const {},
  lastViewedPosition: -1,
  tags: const [],
  isFavorite: false,
  createdAt: DateTime(2026, 9, 26),
  updatedAt: DateTime(2026, 9, 26),
);

void main() {
  test('saved cards retain real snapshot clocks, including zero', () {
    final game = savedAnalysisToCardGame(
      _like('''[White "White"]
[Black "Black"]
[Result "1-0"]
[WhiteClockSeconds "0"]
[BlackClockSeconds "65"]

1. e4 e5 1-0'''),
    );
    expect(game.whiteClockSeconds, 0);
    expect(game.whiteTimeDisplay, '00:00');
    expect(game.blackClockSeconds, 65);
    expect(game.blackTimeDisplay, '01:05');
  });

  test('latest PGN clock belongs to the player who made that move', () {
    final game = savedAnalysisToCardGame(
      _like('''[White "White"]
[Black "Black"]
[Result "1-0"]

1. e4 {[%clk 0:10:00]} e5 {[%clk 0:09:00]}
2. Nf3 {[%clk 0:08:00]} Nc6 {[%clk 0:07:00]} 1-0'''),
    );
    expect(game.whiteClockSeconds, 480);
    expect(game.blackClockSeconds, 420);
    expect(game.whiteTimeDisplay, '08:00');
    expect(game.blackTimeDisplay, '07:00');
  });

  test('saved cards keep absent clocks unknown instead of inventing time', () {
    final game = savedAnalysisToCardGame(
      _like('''[White "White"]
[Black "Black"]
[Result "1-0"]

1. e4 e5 1-0'''),
    );
    expect(game.whiteClockSeconds, isNull);
    expect(game.blackClockSeconds, isNull);
    expect(game.whiteClockCentiseconds, 0);
    expect(game.blackClockCentiseconds, 0);
  });
}
