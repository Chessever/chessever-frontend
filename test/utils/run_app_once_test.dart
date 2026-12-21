import 'dart:async';

import 'package:chessever2/utils/run_app_once.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('starts once from the app runner', () async {
    var runs = 0;
    await launchAppOnce(
      init: (appRunner) async => appRunner(),
      runApp: () => runs++,
    );
    expect(runs, 1);
  });

  test('a late app runner after the timeout does not start a second app', () {
    fakeAsync((async) {
      var runs = 0;
      var timedOut = false;
      FutureOr<void> Function()? lateRunner;
      unawaited(
        launchAppOnce(
          init: (appRunner) async {
            lateRunner = appRunner;
            await Future<void>.delayed(const Duration(seconds: 9));
            await appRunner();
          },
          runApp: () => runs++,
          timeout: const Duration(seconds: 5),
          onTimeout: () => timedOut = true,
        ),
      );
      async.elapse(const Duration(seconds: 5));
      expect(timedOut, isTrue);
      expect(runs, 1);

      async.elapse(const Duration(seconds: 5));
      expect(runs, 1);
      lateRunner!();
      expect(runs, 1);
    });
  });

  test('a failure starts the app once, even after the runner ran', () async {
    var runs = 0;
    Object? reported;
    await launchAppOnce(
      init: (appRunner) async {
        await appRunner();
        throw StateError('native init failed');
      },
      runApp: () => runs++,
      onError: (error) => reported = error,
    );
    expect(runs, 1);
    expect(reported, isA<StateError>());
  });

  test('a failure before the runner starts the app', () async {
    var runs = 0;
    await launchAppOnce(
      init: (_) async => throw StateError('no dsn'),
      runApp: () => runs++,
    );
    expect(runs, 1);
  });
}
