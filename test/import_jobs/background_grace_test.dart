import 'package:chessever2/services/background_grace.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.chessever/background_grace');
  final calls = <String>[];

  void build(String number) => PackageInfo.setMockInitialValues(
    appName: 'ChessEver',
    packageName: 'com.chessever',
    version: '40.5.16',
    buildNumber: number,
    buildSignature: '',
  );

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return call.method == 'begin' ? true : null;
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('a binary from before the channel never calls it (a Shorebird patch '
      'on the current store build)', () async {
    build('4163');
    final grace = BackgroundGrace.test();
    expect(await grace.begin(), isFalse);
    await grace.end();
    expect(calls, isEmpty);
  });

  test('a binary with the channel begins once and ends', () async {
    build('$kBackgroundGraceFirstBuild');
    final grace = BackgroundGrace.test();
    expect(await grace.begin(), isTrue);
    expect(await grace.begin(), isTrue);
    await grace.end();
    expect(calls, ['begin', 'end']);
  });

  test('a missing plugin turns it off for good', () async {
    build('9999');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          throw MissingPluginException();
        });
    final grace = BackgroundGrace.test();
    expect(await grace.begin(), isFalse);
    expect(await grace.begin(), isFalse);
    expect(calls, ['begin']);
  });

  test('other platforms never ask', () async {
    build('9999');
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await BackgroundGrace.test().begin(), isFalse);
    expect(calls, isEmpty);
  });
}
