import 'dart:async';

import 'package:chessever2/main.dart' show launchMobileShell;
import 'package:chessever2/utils/chessground_image_cache.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Model the optional appRunner accepted by Sentry. A delayed SDK may call
  // it if provided. The shell must never hand off responsibility for mounting.
  for (final slowAssets in [false, true]) {
    testWidgets(
      'optional services do not hold the shell (slowAssets=$slowAssets)',
      (tester) async {
        final pending = Completer<void>();
        var mounts = 0;
        var assets = 0;
        var monitoring = 0;
        launchMobileShell(
          preload: () async {
            assets++;
            if (slowAssets) await pending.future;
          },
          initializeMonitoring: ([void Function()? run]) async {
            monitoring++;
            if (!slowAssets) await pending.future;
            run?.call();
          },
          mount: () => mounts++,
        );
        await tester.pump();
        final firstFrame = [mounts, assets, monitoring];
        pending.complete();
        await tester.pump();
        expect(firstFrame, [1, 1, 1]);
        expect(mounts, 1);
      },
    );
  }

  testWidgets('a late SDK callback after timeout cannot mount another tree', (
    tester,
  ) async {
    var mounts = 0;
    final delayed = Completer<void>();
    launchMobileShell(
      preload: () async {},
      initializeMonitoring: ([void Function()? run]) async {
        await delayed.future;
        run?.call();
      },
      mount: () => mounts++,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    expect(mounts, 1);
    delayed.complete();
    await tester.pump();
    expect(mounts, 1);
  });

  testWidgets('a failure after the SDK callback cannot remount the shell', (
    tester,
  ) async {
    var mounts = 0;
    launchMobileShell(
      preload: () async {},
      initializeMonitoring: ([void Function()? run]) async {
        run?.call();
        throw StateError('native monitoring failed');
      },
      mount: () => mounts++,
    );
    await tester.pump();
    expect(mounts, 1);
  });

  testWidgets(
    'stable when monitoring is unavailable and returns without a runner',
    (tester) async {
      var mounts = 0;
      launchMobileShell(
        preload: () async {},
        initializeMonitoring: ([void Function()? run]) async {},
        mount: () => mounts++,
      );
      await tester.pump();
      expect(mounts, 1);
    },
  );

  testWidgets('one failed piece preload is handled by its caller only', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    await expectLater(
      ChessgroundPieceImageCache.ensurePieceSetLoaded(PieceSet.cburnett),
      throwsA(anything),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
