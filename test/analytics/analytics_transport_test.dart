import 'package:amplitude_flutter/amplitude.dart';
import 'package:amplitude_flutter/configuration.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('amplitude_flutter');
  final service = AnalyticsService.instance;
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Iterable<Map> tracked(String name) => calls
      .where((call) => call.method == 'track')
      .map((call) => (call.arguments as Map)['event'] as Map)
      .where((event) => event['event_type'] == name);

  Map props(String name) => tracked(name).single['event_properties'] as Map;

  AppUser account(String id) => AppUser(id: id, createdAt: DateTime.utc(2026));

  setUp(() async {
    Telemetry.debugReset();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    await service.initialize(apiKey: 'mock-key');
    await service.clearUser();
    calls.clear();
  });

  tearDown(() {
    Telemetry.debugReset();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'opted-out mock client receives no events, identifies or link requests',
    () async {
      final mock = Amplitude(
        Configuration(apiKey: 'mock-offline', optOut: true),
        channel,
      );
      await mock.isBuilt;
      calls.clear();
      final service = AnalyticsService.withClient(mock);
      await service.syncUser(account('alpha'));
      await service.setUserProperties({'platform': 'test'});
      await service.trackEvent('Board Opened', forwardToAppsFlyer: false);
      expect(await service.currentIds(), (deviceId: null, sessionId: null));
      expect(calls, isEmpty);
    },
  );

  test(
    'background handoff preserves occurrence time and does not mint sessions',
    () async {
      Telemetry.debugUseTimers = true;
      final before = DateTime.now().millisecondsSinceEpoch;
      Telemetry.log(TelemetryEvents.boardOpened, {'game_kind': 'twic'});
      final after = DateTime.now().millisecondsSinceEpoch;
      expect(calls, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 12));
      Telemetry.backgrounded();
      Telemetry.backgrounded();
      Telemetry.resumed();
      await Future<void>.delayed(Duration.zero);
      expect(calls.where((call) => call.method == 'track'), hasLength(1));
      expect(
        tracked('Board Opened').single['timestamp'],
        inInclusiveRange(before, after),
      );
      expect(props('Board Opened')['game_kind'], 'twic');
      expect(props('Board Opened')['build_mode'], 'debug');
    },
  );

  test('raw searches remain local, aggregate search counts survive', () async {
    for (final name in [
      'Player Search',
      'Calendar Search',
      'Tournament Search',
      'Search Performed',
    ]) {
      final local = service.inAppEvents.firstWhere((e) => e.name == name);
      await service.trackEvent(
        name,
        properties: {'query': 'private', 'queryLength': 7, 'result_count': 0},
        forwardToAppsFlyer: false,
      );
      expect((await local).properties['query'], 'private');
      final outbound = props(name);
      expect(outbound.containsKey('query'), isFalse);
      expect(outbound['query_length'], 7);
      expect(outbound['result_count'], 0);
    }
  });

  test(
    'route labels keep their family without item IDs, auth fragments or queries',
    () async {
      await service.trackEvent(
        'Screen Viewed',
        properties: {
          'screen_name': '/news/private?token=secret',
          'previous_screen': '/home_screen#auth',
        },
        forwardToAppsFlyer: false,
      );
      expect(props('Screen Viewed')['screen_name'], '/news');
      expect(props('Screen Viewed')['previous_screen'], '/home_screen');
      calls.clear();
      await service.trackEvent(
        'Screen Viewed',
        properties: {
          'screen_name': '/home_screen',
          'previous_screen': 'https://example.invalid/private',
        },
        forwardToAppsFlyer: false,
      );
      expect(props('Screen Viewed')['screen_name'], '/home_screen');
      expect(props('Screen Viewed')['previous_screen'], 'external_link');
    },
  );

  test(
    'a pending action is never emitted against a different signed-in user',
    () async {
      await service.syncUser(account('alpha'));
      Telemetry.debugUseTimers = true;
      Telemetry.log(TelemetryEvents.playerProfileViewed);
      final pending = service.trackEvent('Queued', forwardToAppsFlyer: false);
      await service.syncUser(account('beta'));
      await pending;
      Telemetry.debugFlush();
      await Future<void>.delayed(Duration.zero);
      expect(tracked('Player Profile Viewed'), isEmpty);
      expect(tracked('Queued'), isEmpty);
      Telemetry.log(TelemetryEvents.storyOpened);
      await service.clearUser();
      Telemetry.debugFlush();
      await Future<void>.delayed(Duration.zero);
      expect(tracked('Story Opened'), isEmpty);
    },
  );

  test(
    'first sign-in and token refresh retain queued onboarding actions',
    () async {
      Telemetry.debugUseTimers = true;
      Telemetry.log(TelemetryEvents.onboardingStepViewed);
      await service.syncUser(account('first'));
      await service.syncUser(account('first'));
      Telemetry.debugFlush();
      await Future<void>.delayed(Duration.zero);
      expect(props('Onboarding Step Viewed')['user_id'], 'first');
    },
  );

  test(
    'paywall context stays out of legacy filters and cannot cross accounts',
    () async {
      Future<void> send(String event) => service.trackEvent(
        event,
        properties: {
          'trigger': 'limit',
          if (event != 'paywall_shown') 'plan': 'annual',
        },
        forwardToAppsFlyer: false,
      );
      await service.syncUser(account('first'));
      final local = service.inAppEvents.firstWhere(
        (event) => event.name == 'paywall_shown',
      );
      await send('paywall_shown');
      expect(
        (await local).properties.containsKey('paywall_view_number'),
        isFalse,
      );
      await send('paywall_purchase_started');
      expect(
        props('paywall_purchase_started')['paywall_view_number'],
        props('paywall_shown')['paywall_view_number'],
      );
      expect(
        props('paywall_purchase_started')['selected_before_attempt'],
        isFalse,
      );
      await service.syncUser(account('second'));
      await send('paywall_purchase_succeeded');
      expect(
        props('paywall_purchase_succeeded').containsKey('paywall_view_number'),
        isFalse,
      );
      expect(tracked('Subscription Purchased'), isEmpty);
    },
  );
}
