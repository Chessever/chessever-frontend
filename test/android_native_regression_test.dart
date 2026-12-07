import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Android native regression guards', () {
    test('background FCM alerts use the existing high-importance channel', () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      final service = File(
        'lib/services/direct_push_service.dart',
      ).readAsStringSync();
      expect(
        manifest,
        matches(
          RegExp(
            r'android:name="com.google.firebase.messaging.default_notification_channel_id"\s+'
            r'android:value="chessever_direct"',
          ),
        ),
      );
      expect(
        service,
        matches(
          RegExp(
            r"AndroidNotificationChannel\(\s*'chessever_direct',[\s\S]*?importance: Importance.high",
          ),
        ),
      );
    });

    test('pubspec keeps .env commented out', () {
      final lines = File('pubspec.yaml').readAsLinesSync();
      final envAssetLines = lines.where(
        (line) => line.trimLeft().contains('- .env'),
      );

      expect(envAssetLines, hasLength(1));
      expect(envAssetLines.single.trimLeft().startsWith('#'), isTrue);
    });

    test('push dependencies no longer include the OneSignal SDK', () {
      expect(
        File('pubspec.yaml').readAsStringSync(),
        isNot(contains('onesignal_flutter:')),
      );
      expect(
        File('pubspec.lock').readAsStringSync(),
        isNot(contains('onesignal_flutter:')),
      );
      expect(
        File('android/app/build.gradle.kts').readAsStringSync(),
        isNot(contains('com.onesignal:OneSignal')),
      );
      for (final path in [
        'ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved',
        'ios/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved',
      ]) {
        final resolved =
            jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
        expect(
          (resolved['pins'] as List).where(
            (pin) => pin['identity'] == 'onesignal-xcframework',
          ),
          isEmpty,
        );
      }
    });
  });
}
