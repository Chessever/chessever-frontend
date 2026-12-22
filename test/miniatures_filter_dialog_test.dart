import 'package:chessever2/repository/gamebase/miniatures/miniatures_models.dart';
import 'package:chessever2/screens/library/widgets/miniatures_filter_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sort does not count as an active Miniatures dialog filter', () {
    const filter = MiniatureGamesFilter(sort: MiniatureGamesSort.rating);

    expect(filter.dialogActiveCount, 0);
  });

  test('single opening input maps ECO codes and opening names', () {
    final eco = MiniatureOpeningFilterInput.parse(' b90 ');
    expect(eco.eco, 'B90');
    expect(eco.opening, isNull);
    expect(eco.ecoCategories, isEmpty);

    final opening = MiniatureOpeningFilterInput.parse(' Sicilian Defense ');
    expect(opening.eco, isNull);
    expect(opening.opening, 'Sicilian Defense');
    expect(opening.ecoCategories, isEmpty);
  });
}
