import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Amplitude sees the signed-in user even when auth settles before the SDK is
/// built, identifies only on a real change, and runs with sessions and app
/// lifecycles on (nothing else) and a 30 / 30 s flush.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('amplitude_flutter');
  final calls = <MethodCall>[];

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
  });

  test('user id survives an early sign-in and identify runs once', () async {
    final user = AppUser(id: 'uid-1', createdAt: DateTime.utc(2026));
    final service = AnalyticsService.instance;

    // Auth settles first: Amplitude has not even started initialising.
    await service.syncUser(user);
    expect(calls, isEmpty);

    await service.initialize(apiKey: 'test-key');

    final init = calls.firstWhere((c) => c.method == 'init');
    final config = Map<String, dynamic>.from(init.arguments as Map);
    expect(config['flushQueueSize'], 30);
    expect(config['flushIntervalMillis'], 30000);
    final autocapture = Map<String, dynamic>.from(config['autocapture'] as Map);
    expect(autocapture['sessions'], isTrue);
    expect(autocapture['appLifecycles'], isTrue);
    expect(autocapture['screenViews'], isFalse);
    expect(autocapture['deepLinks'], isFalse);
    expect(autocapture['elementInteractions'], isFalse);

    final setUser = calls.where((c) => c.method == 'setUserId').toList();
    expect(setUser, hasLength(1));
    expect(
      (setUser.single.arguments as Map)['properties']['setUserId'],
      'uid-1',
    );
    final setUserAt = calls.indexOf(setUser.single);
    final launchedAt = calls.indexWhere(
      (c) =>
          c.method == 'track' &&
          (c.arguments as Map)['event']['event_type'] == 'App Launched',
    );
    if (launchedAt >= 0) {
      expect(setUserAt, lessThan(launchedAt));
    }

    // Token refreshes re-emit the same user: no new setUserId.
    calls.clear();
    await service.syncUser(user);
    expect(calls.where((c) => c.method == 'setUserId'), isEmpty);

    // A guest upgrade keeps the uid but changes is_anonymous: identify again.
    await service.syncUser(
      AppUser(id: 'uid-1', createdAt: DateTime.utc(2026), isAnonymous: true),
    );
    expect(calls.where((c) => c.method == 'identify'), isNotEmpty);

    // Events carry the user id as a property too.
    calls.clear();
    await service.trackEvent('Probe', forwardToAppsFlyer: false);
    final probe = calls.singleWhere((c) => c.method == 'track');
    final props = Map<String, dynamic>.from(
      (probe.arguments as Map)['event']['event_properties'] as Map,
    );
    expect(props['user_id'], 'uid-1');

    await service.clearUser();
    calls.clear();
    await service.trackEvent('Probe', forwardToAppsFlyer: false);
    final after = calls.singleWhere((c) => c.method == 'track');
    final afterProps =
        (after.arguments as Map)['event']['event_properties'] as Map?;
    expect(afterProps?['user_id'], isNull);
  });
}
