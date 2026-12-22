import 'package:chessever2/screens/standings/utils/fide_rating_change.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'each format uses ordinary game points and sums Elo before rounding',
    () {
      expect(
        summarizeScorecardFormat([
          (opponentRating: 2500, score: 1, ratingChange: 2.4),
          (opponentRating: 2600, score: 0, ratingChange: -0.8),
        ]),
        (performance: 2550, ratingDiff: 2, score: 1.0, totalGames: 2),
      );
      expect(
        summarizeScorecardFormat([
          (opponentRating: 2500, score: 0.5, ratingChange: null),
        ]),
        (performance: 2500, ratingDiff: null, score: 0.5, totalGames: 1),
      );
      expect(summarizeScorecardFormat([]), (
        performance: null,
        ratingDiff: null,
        score: 0.0,
        totalGames: 0,
      ));
    },
  );
}
