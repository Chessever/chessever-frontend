import 'dart:async';

import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/shorebird_patch_gate.dart';
import 'package:chessever2/widgets/shorebird_update_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/patch_fakes.dart';

final _navigatorKey = GlobalKey<NavigatorState>();

Future<void> _pumpGate(
  WidgetTester tester, {
  required FakePatchUpdater updater,
  required FakePatchPolicy policy,
  Future<bool> Function()? restart,
  Future<void> Function()? startAfter,
  Future<String?> Function()? releaseVersion,
  bool enabled = true,
  Size size = const Size(393, 852),
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = size * 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      navigatorKey: _navigatorKey,
      builder: (context, child) => ShorebirdPatchGate(
        navigatorKey: _navigatorKey,
        enabled: enabled,
        updater: updater,
        policySource: policy,
        platform: 'ios',
        releaseVersion: releaseVersion ?? () async => '40.6.11+4176',
        restart: restart ?? () async => true,
        preferences: SharedPreferences.getInstance,
        startAfter: startAfter,
        child: child!,
      ),
      home: Builder(
        builder: (context) {
          ResponsiveHelper.init(context);
          return const Scaffold(body: Text('a game in progress'));
        },
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Finder get _dialog => find.byType(ShorebirdUpdateDialog);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(const {}));

  testWidgets('silent by default: no row, no dialog, no manual download', (
    tester,
  ) async {
    final updater = FakePatchUpdater(current: 1, published: 2);
    await _pumpGate(tester, updater: updater, policy: FakePatchPolicy());
    expect(_dialog, findsNothing);
    // The automatic updater (auto_update) owns silent downloads.
    expect(updater.updateCalls, 0);
  });

  testWidgets('the first check waits for startAfter (Today first page)', (
    tester,
  ) async {
    final todayPublished = Completer<void>();
    final updater = FakePatchUpdater(current: 1, next: 1, published: 2);
    final policy = FakePatchPolicy()..required = 2;
    await _pumpGate(
      tester,
      updater: updater,
      policy: policy,
      startAfter: () => todayPublished.future,
    );
    expect(policy.reads, 0, reason: 'no policy read before the first page');
    expect(_dialog, findsNothing);

    todayPublished.complete();
    await tester.pump();
    await tester.pump();
    expect(policy.reads, greaterThan(0));
    await tester.pumpAndSettle();
    expect(_dialog, findsOneWidget);
  });

  testWidgets('an unreadable policy fails open (silent)', (tester) async {
    final updater = FakePatchUpdater(current: 1, published: 2);
    final policy = FakePatchPolicy()
      ..required = 2
      ..fail = true;
    await _pumpGate(tester, updater: updater, policy: policy);
    expect(_dialog, findsNothing);
    expect(updater.updateCalls, 0);
  });

  testWidgets('already on the required patch: nothing happens', (tester) async {
    final updater = FakePatchUpdater(current: 3, next: 3, published: 3);
    await _pumpGate(
      tester,
      updater: updater,
      policy: FakePatchPolicy()..required = 2,
    );
    expect(_dialog, findsNothing);
    expect(updater.updateCalls, 0);
  });

  testWidgets('forced: downloads, then a blocking Restart dialog', (
    tester,
  ) async {
    final updater = FakePatchUpdater(current: 1, published: 2);
    var restarts = 0;
    await _pumpGate(
      tester,
      updater: updater,
      policy: FakePatchPolicy()..required = 2,
      restart: () async {
        restarts++;
        return true;
      },
    );
    await tester.pumpAndSettle();
    expect(updater.updateCalls, 1);
    expect(_dialog, findsOneWidget);
    expect(find.text(ShorebirdUpdateDialog.forcedTitle), findsOneWidget);
    expect(find.text(ShorebirdUpdateDialog.reopenBody), findsOneWidget);
    expect(find.text('Later'), findsNothing);

    // Neither back nor the barrier closes it.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(_dialog, findsOneWidget);

    await tester.tap(find.text(ShorebirdUpdateDialog.closeLabel));
    await tester.pumpAndSettle();
    expect(restarts, 1);
  });

  testWidgets('a failed restart tells the reader to reopen the app', (
    tester,
  ) async {
    final updater = FakePatchUpdater(current: 1, next: 2, published: 2);
    await _pumpGate(
      tester,
      updater: updater,
      policy: FakePatchPolicy()..required = 2,
      restart: () async => false,
    );
    await tester.pumpAndSettle();
    // Already on disk: no second download.
    expect(updater.updateCalls, 0);
    await tester.tap(find.text(ShorebirdUpdateDialog.closeLabel));
    await tester.pumpAndSettle();
    expect(
      find.text(ShorebirdUpdateDialog.restartFailedMessage),
      findsOneWidget,
    );
    expect(_dialog, findsOneWidget);
  });

  testWidgets('a patch not published yet is retried with backoff', (
    tester,
  ) async {
    final updater = FakePatchUpdater(current: 1, next: 1);
    await _pumpGate(
      tester,
      updater: updater,
      policy: FakePatchPolicy()..required = 2,
    );
    expect(updater.updateCalls, 1);
    expect(_dialog, findsNothing);
    // Not a hot loop: nothing more inside the first backoff step.
    await tester.pump(const Duration(seconds: 10));
    expect(updater.updateCalls, 1);
    updater.published = 2;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(updater.updateCalls, 2);
    expect(_dialog, findsOneWidget);
  });

  testWidgets('Realtime: a force arrives while open; un-forcing closes it', (
    tester,
  ) async {
    final updater = FakePatchUpdater(current: 1, published: 2);
    final policy = FakePatchPolicy();
    await _pumpGate(tester, updater: updater, policy: policy);
    expect(_dialog, findsNothing);

    policy.change(2);
    await tester.pumpAndSettle();
    expect(_dialog, findsOneWidget);

    policy.change(null);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(_dialog, findsNothing);
    expect(find.text('a game in progress'), findsOneWidget);
  });

  testWidgets('navigation that clears the dialog brings it back', (
    tester,
  ) async {
    final updater = FakePatchUpdater(current: 1, next: 2, published: 2);
    await _pumpGate(
      tester,
      updater: updater,
      policy: FakePatchPolicy()..required = 2,
    );
    await tester.pumpAndSettle();
    expect(_dialog, findsOneWidget);
    // A startup deep link resetting the stack.
    _navigatorKey.currentState!.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      (_) => false,
    );
    await tester.pumpAndSettle();
    expect(_dialog, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(_dialog, findsOneWidget);
  });

  group('patch recovery', () {
    void background(WidgetTester tester) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    }

    void resume(WidgetTester tester) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    testWidgets('a build without an updater does no patch work', (
      tester,
    ) async {
      final updater = FakePatchUpdater(published: 2);
      final policy = FakePatchPolicy()..required = 2;
      await _pumpGate(tester, updater: updater, policy: policy, enabled: false);
      background(tester);
      resume(tester);
      await tester.pumpAndSettle();
      expect(
        [
          updater.reads,
          updater.updateCalls,
          policy.checks,
          policy.subscriptions,
        ],
        [0, 0, 0, 0],
      );
      expect(_dialog, findsNothing);
    });

    testWidgets('retry metadata after a failed launch lookup', (tester) async {
      final policy = FakePatchPolicy()..required = 2;
      var attempts = 0;
      await _pumpGate(
        tester,
        updater: FakePatchUpdater(next: 2),
        policy: policy,
        releaseVersion: () async {
          if (++attempts == 1) throw StateError('no package info');
          return '40.6.11+4176';
        },
      );
      expect(_dialog, findsNothing);
      background(tester);
      resume(tester);
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(policy.requests, [('ios', '40.6.11+4176')]);
      expect(_dialog, findsOneWidget);
      expect(policy.subscriptions, 1);
    });

    testWidgets('failed Realtime subscription still checks and recovers', (
      tester,
    ) async {
      final policy = FakePatchPolicy()
        ..required = 2
        ..failSubscription = true;
      await _pumpGate(
        tester,
        updater: FakePatchUpdater(next: 2),
        policy: policy,
      );
      await tester.pumpAndSettle();
      expect(_dialog, findsOneWidget);
      policy.failSubscription = false;
      background(tester);
      resume(tester);
      await tester.pumpAndSettle();
      expect(policy.listening, isTrue);
      policy.change(null);
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
    });

    testWidgets('a policy delivered after disposal cannot start a download', (
      tester,
    ) async {
      final policy = FakePatchPolicy()..pending = Completer<int?>();
      final updater = FakePatchUpdater(published: 2);
      await _pumpGate(tester, updater: updater, policy: policy);
      final before = updater.reads;
      await tester.pumpWidget(const SizedBox.shrink());
      expect(policy.listening, isFalse);
      policy.pending!.complete(2);
      await tester.pump();
      expect(updater.updateCalls, 0);
      expect(updater.reads, before);
    });

    testWidgets('no work from Realtime or retry timers in the background', (
      tester,
    ) async {
      final updater = FakePatchUpdater();
      final policy = FakePatchPolicy()..required = 2;
      await _pumpGate(tester, updater: updater, policy: policy);
      expect(updater.updateCalls, 1);
      background(tester);
      await tester.pump(const Duration(minutes: 1));
      policy.change(3);
      await tester.pump();
      expect([policy.checks, updater.updateCalls], [1, 1]);
      updater.published = 3;
      resume(tester);
      await tester.pumpAndSettle();
      expect([policy.checks, updater.updateCalls], [2, 2]);
      expect(_dialog, findsOneWidget);
    });

    testWidgets('withdrawal releases Restart even if patch reads now fail', (
      tester,
    ) async {
      final updater = FakePatchUpdater(next: 2);
      final policy = FakePatchPolicy()..required = 2;
      await _pumpGate(tester, updater: updater, policy: policy);
      expect(_dialog, findsOneWidget);
      updater.failRead = true;
      policy.change(null);
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
      expect(updater.updateCalls, 0);
    });

    testWidgets('a higher requirement cannot leave a stale Restart button', (
      tester,
    ) async {
      final updater = FakePatchUpdater(next: 2);
      final policy = FakePatchPolicy()..required = 2;
      await _pumpGate(tester, updater: updater, policy: policy);
      expect(_dialog, findsOneWidget);
      policy.change(3);
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
      expect(updater.updateCalls, 1);
      updater.published = 3;
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(_dialog, findsOneWidget);
      expect(updater.next, 3);
    });

    testWidgets(
      'a stuck download cannot block policy checks or start a second download',
      (tester) async {
        final pending = Completer<void>();
        final updater = FakePatchUpdater(published: 2)..download = pending;
        final policy = FakePatchPolicy()..required = 2;
        await _pumpGate(tester, updater: updater, policy: policy);
        expect(updater.updateCalls, 1);
        await tester.pump(const Duration(minutes: 2));
        background(tester);
        resume(tester);
        await tester.pump();
        policy.change(null);
        await tester.pumpAndSettle();
        expect(policy.checks, greaterThan(1));
        expect(updater.updateCalls, 1);
        pending.complete();
        await tester.pumpAndSettle();
        expect(_dialog, findsNothing);
      },
    );

    testWidgets(
      'interrupted download backs off and rereads the disk before retrying',
      (tester) async {
        final pending = Completer<void>();
        final updater = FakePatchUpdater()..download = pending;
        final policy = FakePatchPolicy()..required = 2;
        await _pumpGate(tester, updater: updater, policy: policy);
        pending.completeError(StateError('network lost'));
        await tester.pump();
        updater.download = null;
        await tester.pump(const Duration(seconds: 14));
        expect(updater.updateCalls, 1);
        expect(_dialog, findsNothing);
        updater.next = 2;
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(updater.updateCalls, 1);
        expect(_dialog, findsOneWidget);
      },
    );

    testWidgets('hung native patch read can recover on resume', (tester) async {
      final pending = Completer<void>();
      final updater = FakePatchUpdater(next: 2)..nextRead = pending;
      final policy = FakePatchPolicy()..required = 2;
      await _pumpGate(tester, updater: updater, policy: policy);
      await tester.pump(const Duration(seconds: 12));
      expect(_dialog, findsNothing);
      updater.nextRead = null;
      background(tester);
      resume(tester);
      await tester.pumpAndSettle();
      expect(_dialog, findsOneWidget);
      pending.complete();
      await tester.pumpAndSettle();
      expect(_dialog, findsOneWidget);
      expect(updater.updateCalls, 0);
    });

    testWidgets(
      'a burst of resumes discards stale checks, including old downloads',
      (tester) async {
        final pending = Completer<int?>();
        final policy = FakePatchPolicy()..pending = pending;
        final updater = FakePatchUpdater(published: 2);
        await _pumpGate(tester, updater: updater, policy: policy);
        for (int i = 0; i < 20; i++) {
          background(tester);
          resume(tester);
        }
        policy.pending = null;
        pending.complete(2);
        await tester.pumpAndSettle();
        expect(policy.checks, 2);
        expect(policy.subscriptions, 1);
        expect(updater.updateCalls, 0);
        expect(_dialog, findsNothing);
      },
    );

    testWidgets(
      'consecutive cold starts use the running patch without auto restart',
      (tester) async {
        final policy = FakePatchPolicy()..required = 3;
        final updater = FakePatchUpdater(published: 3);
        var restarts = 0;
        for (int launch = 0; launch < 4; launch++) {
          await _pumpGate(
            tester,
            updater: updater,
            policy: policy,
            restart: () async {
              restarts++;
              return true;
            },
          );
          await tester.pumpAndSettle();
          expect(_dialog, launch == 0 ? findsOneWidget : findsNothing);
          if (launch == 0) {
            await tester.tap(find.text(ShorebirdUpdateDialog.closeLabel));
            await tester.pump();
          }
          await tester.pumpWidget(const SizedBox.shrink());
          updater.current = updater.next;
        }
        expect(restarts, 1);
        expect(updater.updateCalls, 1);
        expect(policy.checks, 4);
        expect(policy.listening, isFalse);
      },
    );
  });

  testWidgets(
    'a known requirement retries a transient engine failure with backoff',
    (tester) async {
      final policy = FakePatchPolicy()..required = 2;
      final updater = FakePatchUpdater(next: 2)..failRead = true;
      await _pumpGate(tester, updater: updater, policy: policy);
      expect(_dialog, findsNothing);
      updater.failRead = false;
      await tester.pump(const Duration(seconds: 14));
      expect(policy.checks, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(policy.checks, 2);
      expect(updater.updateCalls, 0);
      expect(_dialog, findsOneWidget);
    },
  );

  testWidgets('background navigation cannot bury a required prompt on resume', (
    tester,
  ) async {
    final policy = FakePatchPolicy()..required = 2;
    await _pumpGate(tester, updater: FakePatchUpdater(next: 2), policy: policy);
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    _navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('pending tournament')),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(
      find.text(ShorebirdUpdateDialog.closeLabel).hitTestable(),
      findsOneWidget,
    );
    policy.change(null);
    await tester.pumpAndSettle();
    expect(find.text('pending tournament'), findsOneWidget);
  });

  group('restart recovery', () {
    for (final hangs in [true, false]) {
      testWidgets(
        'if the process stays alive after a tap (hangs=$hangs), show manual recovery',
        (tester) async {
          var restarts = 0;
          final pending = Completer<bool>();
          await _pumpGate(
            tester,
            updater: FakePatchUpdater(next: 2),
            policy: FakePatchPolicy()..required = 2,
            restart: () async {
              restarts++;
              if (hangs) return pending.future;
              return true;
            },
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(ShorebirdUpdateDialog.closeLabel));
          await tester.pump();
          await tester.tap(find.text(ShorebirdUpdateDialog.closeLabel));
          await tester.pump();
          expect(restarts, 1);
          await tester.pump(const Duration(seconds: 10));
          await tester.pumpAndSettle();
          expect(
            find.text(ShorebirdUpdateDialog.restartFailedMessage),
            findsOneWidget,
          );
          expect(find.text('Later'), findsNothing);
          expect(_dialog, findsOneWidget);
          pending.complete(true);
          await tester.pump();
          expect(
            find.text(ShorebirdUpdateDialog.restartFailedMessage),
            findsOneWidget,
          );
          expect(restarts, 1);
        },
      );
    }

    testWidgets('withdrawn while waiting to restart never reopens the dialog', (
      tester,
    ) async {
      final policy = FakePatchPolicy()..required = 2;
      final pending = Completer<bool>();
      await _pumpGate(
        tester,
        updater: FakePatchUpdater(next: 2),
        policy: policy,
        restart: () => pending.future,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(ShorebirdUpdateDialog.closeLabel));
      policy.change(null);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 15));
      pending.complete(false);
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Restart and manual recovery are reachable in landscape at 200% type',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pumpGate(
          tester,
          updater: FakePatchUpdater(next: 2),
          policy: FakePatchPolicy()..required = 2,
          size: const Size(640, 320),
          restart: () async => false,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.text(ShorebirdUpdateDialog.closeLabel));
        await tester.pumpAndSettle();
        expect(
          find.text(ShorebirdUpdateDialog.closeLabel).hitTestable(),
          findsOneWidget,
        );
        await tester.tap(find.text(ShorebirdUpdateDialog.closeLabel));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final message = find.text(ShorebirdUpdateDialog.restartFailedMessage);
        await tester.ensureVisible(message);
        await tester.pumpAndSettle();
        expect(message.hitTestable(), findsOneWidget);
      },
    );
  });

  group('App Patch Applied', () {
    testWidgets('records the running patch once per release', (tester) async {
      final updater = FakePatchUpdater(current: 3, next: 3);
      await _pumpGate(tester, updater: updater, policy: FakePatchPolicy());
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(ShorebirdPatchGate.lastPatchKey),
        '40.6.11+4176#3',
      );
    });

    testWidgets('a store install with no patch stores the base', (
      tester,
    ) async {
      await _pumpGate(
        tester,
        updater: FakePatchUpdater(),
        policy: FakePatchPolicy(),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(ShorebirdPatchGate.lastPatchKey),
        '40.6.11+4176#0',
      );
    });
  });
}
