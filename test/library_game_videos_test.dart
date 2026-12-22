// A collection save names only the videos its author changed. The server keeps
// a game that is left out and removes one sent as null.

import 'package:chessever2/screens/library/library_game_videos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  /// Opens [title]'s fields, sets its address, and closes them again.

  test('a changed language is sent alone, and a cleared one as null', () {
    final list = LibraryGameEdits({'a': 'en', 'b': 'tr'})
      ..set('a', 'de')
      ..set('b', '');
    expect(list.changes, {'a': 'de', 'b': null});
    expect(list.current, {'a': 'de'});
    list
      ..set('a', 'en')
      ..set('b', 'tr');
    expect(list.changes, isEmpty);
  });
}
