import 'dart:io';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/stories/story_row_prefs.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Measure the existing board controls in the app font, not square Ahem.
    final fonts = FontLoader('InterDisplay');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(
        File(
          'assets/fonts/Inter-$weight.otf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await fonts.load();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SharedPreferencesService.instance.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.llfbandit.app_links/events'),
          (_) async => null,
        );
    await Supabase.initialize(
      url: 'https://fixture.invalid',
      publishableKey: 'fixture-publishable-key',
    );
  });

  setUp(() async {
    final prefs = SharedPreferencesService.instance.prefsOrNull!;
    await prefs.clear();
  });

  test('a choice saved by 39.1.0 and older reads as On: "When there\'s '
      'something new" and "Always" alike; Off stays Off', () {
    for (final (wire, mode) in [
      ('new', StoryRowMode.on),
      ('always', StoryRowMode.on),
      ('on', StoryRowMode.on),
      ('off', StoryRowMode.off),
    ]) {
      expect(
        StoryRowPrefs.decodeLocal('{"m":"$wire","u":5}').mode,
        mode,
        reason: wire,
      );
      expect(StoryRowPrefs.fromAccountJson({'m': wire}).mode, mode);
    }
    // Written as "on", which builds before the change read as their own
    // default (When new), never as Off.
    expect(
      const StoryRowPrefs(mode: StoryRowMode.on).toAccountJson()['m'],
      'on',
    );
  });
}
