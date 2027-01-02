import 'package:chessever2/screens/onboarding/onboarding_flow_screen.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final events = <TelemetryEvent>[];
  setUp(() {
    events.clear();
    Telemetry.debugReset();
    Telemetry.debugSink = events.add;
  });
  tearDown(Telemetry.debugReset);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-publishable-key',
      httpClient: MockClient(
        (_) async => throw StateError('unexpected network'),
      ),
    );
  });

  test('several taps on Not now create one guest', () async {
    final entry = SingleRun();
    var guests = 0;
    Future<void> enter() async {
      await Future<void>.delayed(Duration.zero);
      guests++;
    }

    await Future.wait([for (var i = 0; i < 4; i++) entry.run(enter)]);
    expect(guests, 1);

    await expectLater(
      entry.run(() async => throw StateError('offline')),
      throwsStateError,
    );
    await entry.run(enter);
    expect(guests, 2, reason: 'A failed try can be repeated.');
  });

  test('oddly spelled names in the player picker have initials', () {
    expect(getPlayerInitials('Carlsen, Magnus'), 'MC');
    for (final name in [
      'Doig, , Alexander',
      'LI  ZHI',
      ', John',
      ',',
      'X',
      '',
    ]) {
      expect(getPlayerInitials(name), isNotEmpty, reason: name);
    }
  });
}
