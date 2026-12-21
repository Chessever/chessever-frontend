import 'package:chessever2/main.dart'
    show sanitizeSupabasePersistedSession, startupKeysToRemove;
import 'package:chessever2/services/phone_update_reminder.dart';
import 'package:chessever2/widgets/shorebird_patch_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const session = 'sb-fixture-auth-token';
  test(
    'missing SQLite marker does not make current preferences disposable',
    () {
      const keys = {
        session,
        'flutter.$session',
        PhoneUpdateReminder.preferencesKey,
        ShorebirdPatchGate.lastPatchKey,
        'guest_session_started_at_ms',
        'guest_session_last_prompt_at_ms',
        'direct_push_owner',
        'collection_purchase_unclaimed_v1',
        'favorite_players',
        'saved_analysis_fixture',
        'current',
        'upcoming',
        'past',
      };
      expect(
        startupKeysToRemove(keys),
        unorderedEquals(['current', 'upcoming', 'past']),
      );
    },
  );

  test(
    'malformed session types cannot strand startup or erase unrelated data',
    () async {
      SharedPreferences.setMockInitialValues({
        session: 123,
        'other-key': 'preserve',
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('flutter.$session', '{incomplete');
      expect(prefs.get(session), 123);
      await sanitizeSupabasePersistedSession(session);
      expect(prefs.getKeys(), {'other-key'});
      const wellFormed = '{"fixture":true}';
      await prefs.setString(session, wellFormed);
      await sanitizeSupabasePersistedSession(session);
      expect(prefs.getString(session), wellFormed);
    },
  );
}
