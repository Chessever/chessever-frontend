import 'package:chessever2/screens/my_space/actions/space_component_share.dart';
import 'package:chessever2/services/app_destination.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.fluttercommunity.plus/share');
  late List<String> shares;
  late List<String> haptics;

  setUp(() {
    shares = [];
    haptics = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      shares.add((call.arguments as Map)['text'] as String);
      return 'success';
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add('${call.arguments}');
      }
      return null;
    });
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('My Space components accept links, schemes and notification routes', () {
    final kinds = [
      AppDestinationKind.myPrep,
      AppDestinationKind.library,
      AppDestinationKind.myLikes,
    ];
    for (final component in SpaceComponent.values) {
      final uri = spaceComponentShareUri(component);
      for (final raw in [
        uri.toString(),
        uri.path,
        'com.chessever.app://app/my-space/${component.name}',
      ]) {
        final target = parseAppDestination(raw)!;
        expect(target.kind, kinds[component.index]);
        if (component == SpaceComponent.library) {
          expect(target.section, 'databases');
        }
      }
    }
    expect(parseAppDestination('/app/my-space')!.section, 'my-space');
    for (final raw in [
      '/app/my-space/unknown',
      '/app/my-space/prep/extra',
      '/app/my-space/library?user=someone',
    ]) {
      expect(parseAppDestination(raw), isNull);
    }
  });
}
