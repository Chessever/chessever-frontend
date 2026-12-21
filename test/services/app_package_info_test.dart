import 'package:chessever2/services/app_package_info.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('callers asking at once share one platform read', () async {
    var reads = 0;
    const channel = MethodChannel('dev.fluttercommunity.plus/package_info');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          reads++;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          return <String, dynamic>{
            'appName': 'ChessEver',
            'packageName': 'com.chessEver.app',
            'version': '40.8.16',
            'buildNumber': '4202',
          };
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final infos = await Future.wait([
      appPackageInfo(),
      appPackageInfo(),
      appPackageInfo(),
    ]);
    expect(reads, 1);
    expect(infos.map((info) => info.version).toSet(), {'40.8.16'});
    expect(identical(infos[0], infos[2]), isTrue);

    // Later callers get the plugin's own cached answer, no new read.
    expect((await appPackageInfo()).buildNumber, '4202');
    expect(reads, 1);
  });
}
