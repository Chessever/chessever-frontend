import 'package:chessever2/screens/my_space/providers/space_home_layout_provider.dart';
import 'package:chessever2/screens/my_space/widgets/space_edit_grid.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The row is Today's story row, so its circles scale with the phone's
  // width. Tests hold one scale for every window, so a wider window here
  // only moves the edge; 430 would land it in the gap after a whole circle.

  group('home arrangement', () {
    test('fixed cards slot in after their count of pins', () {
      expect(spaceHomeOrder(['a', 'b'], kSpaceHomeDefaultPlaces), [
        kSpaceHomeMyGames,
        kSpaceHomeRepertoire,
        kSpaceHomeMyPrep,
        kSpaceHomeLibrary,
        kSpaceHomeLikes,
        'a',
        'b',
      ]);
      final order = [
        kSpaceHomeMyPrep,
        'a',
        kSpaceHomeLikes,
        kSpaceHomeMyGames,
        kSpaceHomeRepertoire,
        'b',
        kSpaceHomeLibrary,
      ];
      final places = spaceHomePlaces(order);
      expect(places, [
        (key: kSpaceHomeMyPrep, pinsBefore: 0),
        (key: kSpaceHomeLikes, pinsBefore: 1),
        (key: kSpaceHomeMyGames, pinsBefore: 1),
        (key: kSpaceHomeRepertoire, pinsBefore: 1),
        (key: kSpaceHomeLibrary, pinsBefore: 2),
      ]);
      expect(spaceHomeOrder(['a', 'b'], places), order);
      // A removed pin never loses a fixed card: it falls to the end.
      expect(spaceHomeOrder(['a'], places), [
        kSpaceHomeMyPrep,
        'a',
        kSpaceHomeLikes,
        kSpaceHomeMyGames,
        kSpaceHomeRepertoire,
        kSpaceHomeLibrary,
      ]);
    });

    test('a drop on a free half lands right after the card beside it', () {
      final order = ['prep', 'likes', 'library', 'a'];
      expect(spaceEditSlotTarget(order, 'library', 'prep'), 1);
      expect(spaceEditSlotTarget(order, 'prep', 'library'), 2);
    });

    test('a stored arrangement missing or repeating a card is repaired', () {
      expect(
        normalizeSpaceHomePlaces([
          (key: kSpaceHomeLikes, pinsBefore: 3),
          (key: kSpaceHomeLikes, pinsBefore: 0),
          (key: 'home:unknown', pinsBefore: 1),
        ]),
        [
          (key: kSpaceHomeMyPrep, pinsBefore: 0),
          (key: kSpaceHomeLibrary, pinsBefore: 0),
          (key: kSpaceHomeLikes, pinsBefore: 3),
          (key: kSpaceHomeMyGames, pinsBefore: 3),
          (key: kSpaceHomeRepertoire, pinsBefore: 3),
        ],
      );
    });
  });
}
