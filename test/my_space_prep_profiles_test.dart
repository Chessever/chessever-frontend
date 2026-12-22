import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_space_shortcut.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:flutter_test/flutter_test.dart';

PrepProfile _profile(PrepKind kind, PrepSource source) => PrepProfile(
  id: 'prep-${kind.name}-${source.name}',
  kind: kind,
  name: 'Club preparation',
  createdAtMs: 1,
  accounts: [PrepAccount(source: source, username: 'clubplayer')],
);

void main() {
  test('all saved prep kinds and sources retain their profile identity', () {
    for (final kind in PrepKind.values) {
      for (final source in PrepSource.values) {
        final profile = _profile(kind, source);
        final pin = prepProfileSpaceDraft(profile);
        expect(pin.canAddToMySpace, isTrue);
        expect(pin.targetId, profile.id);
        expect(pin.section, SpaceSection.library);
        expect(SpaceShortcut.fromJson(pin.toJson())!.key, pin.key);
        expect(
          prepProfileSpaceDraft(profile.copyWith(name: 'Renamed')).key,
          pin.key,
        );
      }
    }
  });

  /// One saved Prep row, as My Space draws it.

  // The report: an over-the-board player ended in an arrow. Every Prep
  // card is starrable now.
}
