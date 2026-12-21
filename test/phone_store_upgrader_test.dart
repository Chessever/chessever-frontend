import 'dart:async';

import 'package:chessever2/services/phone_store_upgrader.dart';
import 'package:chessever2/widgets/custom_upgrade_alert.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upgrader/upgrader.dart';

class _Store extends UpgraderStore {
  int calls = 0;
  bool fail = false;
  Completer<UpgraderVersionInfo>? pending;

  @override
  Future<UpgraderVersionInfo> getVersionInfo({
    required UpgraderState state,
    required dynamic installedVersion,
    required String? country,
    required String? language,
  }) async {
    calls++;
    if (fail) throw StateError('test store unavailable');
    return pending?.future ??
        Future.value(
          UpgraderVersionInfo(
            appStoreVersion: Upgrader.parseVersion('35.25.4', 'test', false),
          ),
        );
  }
}

class _Controller extends UpgraderStoreController {
  _Controller(this.store);
  UpgraderStore? store;

  @override
  UpgraderStore? getUpgraderStore(UpgraderOS os) => store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PhoneStoreUpgrader upgrader;
  late _Store store;
  late _Controller controller;

  setUp(() {
    store = _Store();
    controller = _Controller(store);
    upgrader = PhoneStoreUpgrader(messages: CustomUpgraderMessages());
    upgrader.storeController = controller;
    upgrader.updateState(
      upgrader.state.copyWith(
        packageInfo: PackageInfo(
          appName: 'ChessEver',
          packageName: 'test.phone',
          version: '35.25.3',
          buildNumber: '3504',
        ),
      ),
    );
  });
  tearDown(() => upgrader.dispose());

  test('concurrent checks coalesce into one store request', () async {
    store.pending = Completer<UpgraderVersionInfo>();
    final first = upgrader.updateVersionInfo();
    final second = upgrader.updateVersionInfo();
    expect(identical(first, second), isTrue);
    expect(store.calls, 1);
    store.pending!.complete(
      UpgraderVersionInfo(
        appStoreVersion: Upgrader.parseVersion('35.25.4', 'test', false),
      ),
    );
    expect(await first, isNotNull);
    expect(await second, isNotNull);
    store.pending = null;
    await upgrader.updateVersionInfo();
    expect(store.calls, 2);
  });

  test('throwing store clears old offer; later check can recover', () async {
    await upgrader.updateVersionInfo();
    expect(upgrader.currentAppStoreVersion, '35.25.4');
    store.fail = true;
    expect(await upgrader.updateVersionInfo(), isNull);
    expect(upgrader.versionInfo, isNull);
    store.fail = false;
    await upgrader.updateVersionInfo();
    expect(upgrader.currentAppStoreVersion, '35.25.4');
  });

  test('a store request that never answers times out; the next check '
      'sends a new one', () async {
    final hanging = PhoneStoreUpgrader(
      messages: CustomUpgraderMessages(),
      storeCheckTimeout: const Duration(milliseconds: 50),
    )..storeController = controller;
    addTearDown(hanging.dispose);
    hanging.updateState(
      hanging.state.copyWith(packageInfo: upgrader.state.packageInfo),
    );
    await hanging.updateVersionInfo();
    expect(hanging.currentAppStoreVersion, '35.25.4');

    store.pending = Completer<UpgraderVersionInfo>(); // never completed
    expect(await hanging.updateVersionInfo(), isNull);
    expect(hanging.versionInfo, isNull, reason: 'no stale offer after a hang');
    expect(store.calls, 2);

    store.pending = null;
    await hanging.updateVersionInfo();
    expect(store.calls, 3, reason: 'the hung request no longer blocks');
    expect(hanging.currentAppStoreVersion, '35.25.4');
  });

  test(
    'null check result cannot retain stale info via Upgrader.copyWith',
    () async {
      await upgrader.updateVersionInfo();
      controller.store = null;
      expect(await upgrader.updateVersionInfo(), isNull);
      expect(upgrader.currentAppStoreVersion, isNull);
    },
  );

  test(
    'adapter leaves resume ownership to shell, preventing a second check',
    () async {
      await upgrader.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(store.calls, 0);
    },
  );

  test(
    'unreadable legacy alert state cannot disable the first store check',
    () async {
      SharedPreferences.setMockInitialValues({'lastTimeAlerted': 'not a date'});
      expect(await upgrader.initialize(), isTrue);
      expect(store.calls, 1);
      expect(upgrader.currentAppStoreVersion, '35.25.4');
    },
  );

  testWidgets('late timed-out store reply cannot overwrite a newer check', (
    tester,
  ) async {
    final old = Completer<UpgraderVersionInfo>();
    store.pending = old;
    final first = upgrader.updateVersionInfo();
    await tester.pump(PhoneStoreUpgrader.defaultStoreCheckTimeout);
    expect(await first, isNull);
    store.pending = null;
    await upgrader.updateVersionInfo();
    expect(upgrader.currentAppStoreVersion, '35.25.4');
    old.complete(
      UpgraderVersionInfo(
        appStoreVersion: Upgrader.parseVersion('99.0.0', 'test', false),
        isCriticalUpdate: true,
      ),
    );
    await tester.pump();
    expect(upgrader.currentAppStoreVersion, '35.25.4');
    expect(upgrader.blocked(), isFalse);
  });

  test(
    'a failed redirect reports failure instead of pretending to open a store',
    () async {
      await upgrader.updateVersionInfo();
      expect(upgrader.currentAppStoreListingURL, isNull);
      await expectLater(upgrader.sendUserToAppStore(), throwsStateError);
    },
  );

  test('package metadata can recover on the next check', () async {
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('dev.fluttercommunity.plus/package_info');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var reads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (++reads == 1) throw PlatformException(code: 'not_ready');
      return {
        'appName': 'Test',
        'packageName': 'test.phone',
        'version': '35.25.3',
        'buildNumber': '42',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final starting = PhoneStoreUpgrader(messages: CustomUpgraderMessages())
      ..storeController = controller;
    addTearDown(starting.dispose);
    Future<void> check() async {
      await starting.initialize().catchError((Object _) => false);
    }

    await check();
    expect(store.calls, 0);
    await check();
    expect(store.calls, 1);
    expect(starting.currentAppStoreVersion, '35.25.4');
  });

  for (final android in [true, false]) {
    test(
      'store redirect uses the original listing and mode (android=$android)',
      () async {
        const channel = MethodChannel('plugins.flutter.io/url_launcher');
        const listing = 'https://store.example.invalid/item/42';
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final calls = <MethodCall>[];
        var succeeds = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return call.method == 'canLaunch' || succeeds;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        upgrader.updateState(
          upgrader.state.copyWith(
            upgraderOS: MockUpgraderOS(android: android, ios: !android),
            versionInfo: UpgraderVersionInfo(appStoreListingURL: listing),
          ),
        );
        await expectLater(upgrader.sendUserToAppStore(), throwsStateError);
        succeeds = true;
        await upgrader.sendUserToAppStore();
        expect(calls.map((call) => call.method), [
          'canLaunch',
          'launch',
          'canLaunch',
          'launch',
        ]);
        expect(calls.last.arguments['url'], listing);
        expect(calls.last.arguments['universalLinksOnly'], android);
      },
    );
  }

  group('PhoneAppStore', () {
    Map<String, Object?> lookup({String? minimumOs}) => {
      'resultCount': 1,
      'results': [
        {
          'version': '39.0.0',
          'trackViewUrl': 'https://apps.apple.com/app/id1',
          'minimumOsVersion': ?minimumOs,
        },
      ],
    };

    Future<UpgraderVersionInfo> check({
      required String device,
      String? minimumOs,
    }) =>
        PhoneAppStore(
          lookup: (state, country, language) async =>
              lookup(minimumOs: minimumOs),
          deviceOsVersion: () => device,
        ).getVersionInfo(
          state: upgrader.state,
          installedVersion: Upgrader.parseVersion('38.11.3', 'test', false),
          country: 'US',
          language: 'en',
        );

    test('reports the store build when this iOS can install it', () async {
      final info = await check(
        device: 'Version 17.4 (Build 21E213)',
        minimumOs: '17.0',
      );
      expect(info.appStoreVersion.toString(), '39.0.0');
      expect(info.appStoreListingURL, 'https://apps.apple.com/app/id1');
    });

    test(
      'a version with no listing URL cannot trap a reader in a dead-end update',
      () async {
        final info =
            await PhoneAppStore(
              lookup: (state, country, language) async => {
                'resultCount': 1,
                'results': [
                  {'version': '39.0.0'},
                ],
              },
              deviceOsVersion: () => 'Version 17.0',
            ).getVersionInfo(
              state: upgrader.state,
              installedVersion: Upgrader.parseVersion('38.11.3', 'test', false),
              country: 'US',
              language: 'en',
            );
        expect(info.appStoreVersion, isNull);
      },
    );

    test('hides a build this iOS cannot install', () async {
      final info = await check(
        device: 'Version 16.7.10 (Build 20H350)',
        minimumOs: '17.0',
      );
      expect(info.appStoreVersion, isNull);
      expect(info.appStoreListingURL, isNull);
    });

    test('a missing minimum OS never hides the update', () async {
      final info = await check(device: 'Version 16.1 (Build 20B82)');
      expect(info.appStoreVersion.toString(), '39.0.0');
    });

    test('canInstallOn compares numerically and tolerates gaps', () {
      expect(canInstallOn(deviceOs: 'Version 17.0', minimumOs: '17.0'), isTrue);
      expect(canInstallOn(deviceOs: '16.10', minimumOs: '16.9'), isTrue);
      expect(canInstallOn(deviceOs: '16.4.1', minimumOs: '16.5'), isFalse);
      expect(canInstallOn(deviceOs: '', minimumOs: '17.0'), isTrue);
      expect(canInstallOn(deviceOs: '17.4', minimumOs: null), isTrue);
    });
  });
}
