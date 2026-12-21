import 'package:chessever2/services/direct_push_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'failed launch read retries independently of device registration',
    () async {
      final startup = DirectPushStartup();
      Future<void> failLaunch() => startup.start(
        listeners: const [],
        readOwner: () async {},
        remoteLaunch: () async => throw StateError('no initial message'),
        localLaunch: () async {},
      );
      await expectLater(failLaunch(), throwsStateError);
      final calls = <String>[];
      startup.retry(
        sync: () async => calls.add('sync'),
        initialize: () async => calls.add('retry'),
      );
      expect(calls, ['sync', 'retry']);
    },
  );

  for (final failing in ['listener', 'owner', 'remote', 'local']) {
    test(
      'one failure during $failing does not duplicate listeners or lose a launch tap',
      () async {
        final startup = DirectPushStartup();
        final calls = <String>[];
        var failed = false;
        void step(String name) {
          if (name == failing && !failed) {
            failed = true;
            throw StateError('synthetic failure');
          }
          calls.add(name);
        }

        Future<void> start() => startup.start(
          listeners: [
            () => step('message'),
            () => step('listener'),
            () => step('auth'),
          ],
          readOwner: () async => step('owner'),
          remoteLaunch: () async => step('remote'),
          localLaunch: () async => step('local'),
        );
        await expectLater(start(), throwsStateError);
        if (!startup.complete) await start();
        expect(startup.ready, isTrue);
        expect(startup.complete, isTrue);
        expect(
          calls,
          unorderedEquals([
            'message',
            'listener',
            'auth',
            'owner',
            'remote',
            'local',
          ]),
        );
      },
    );
  }

  test(
    'unreadable local taps are ignored without breaking later navigation',
    () {
      for (final raw in [null, '', '{', '[]', '42', 'null', '"text"']) {
        expect(decodeLocalLaunch(raw), isNull);
      }
      expect(decodeLocalLaunch('{"type":"game_started","game_id":"fixture"}'), {
        'type': 'game_started',
        'game_id': 'fixture',
      });
    },
  );
}
