import 'dart:async';

import 'package:chessever2/utils/foreground_task_scheduler.dart';
import 'package:chessever2/utils/lifecycle_event_handler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends AutomatedTestWidgetsFlutterBinding {
  final listeners = <AppLifecycleListener>{};

  @override
  void addObserver(WidgetsBindingObserver observer) {
    if (observer is AppLifecycleListener) listeners.add(observer);
    super.addObserver(observer);
  }

  @override
  bool removeObserver(WidgetsBindingObserver observer) {
    listeners.remove(observer);
    return super.removeObserver(observer);
  }
}

/// The startup intake of a shared .pgn and AppsFlyer's OneLink callbacks ride
/// one scheduled task. A launch that was not in the foreground when it came
/// due used to drop it for the whole process; it now waits for the resume.
void main() {
  final binding = _Binding();

  testWidgets(
    'cancelling a deferred launch removes the resume listener immediately',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      final before = binding.listeners.length;
      ForegroundTaskScheduler.schedule(
        key: 'cancelled',
        runWhenResumed: true,
        delay: Duration.zero,
        task: () => fail('cancelled work ran'),
      );
      await tester.pump(Duration.zero);
      await tester.pump();
      expect(binding.listeners.length, before + 1);
      ForegroundTaskScheduler.cancel('cancelled');
      final after = binding.listeners.length;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(after, before);
    },
  );

  testWidgets('replacing a waiting launch twice cannot revive an old ref', (
    tester,
  ) async {
    final runs = <int>[];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    void schedule(int id, Duration delay) => ForegroundTaskScheduler.schedule(
      key: 'pending-route',
      runWhenResumed: true,
      delay: delay,
      task: () => runs.add(id),
    );
    schedule(1, Duration.zero);
    await tester.pump(Duration.zero);
    await tester.pump();
    schedule(2, const Duration(seconds: 10));
    schedule(3, const Duration(seconds: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(runs, [3]);
  });

  testWidgets(
    'brief resume followed by immediate pause keeps the intake deferred',
    (tester) async {
      var runs = 0;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      ForegroundTaskScheduler.schedule(
        key: 'interrupted',
        delay: Duration.zero,
        runWhenResumed: true,
        task: () => runs++,
      );
      await tester.pump(Duration.zero);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(runs, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(runs, 1);
    },
  );

  testWidgets('an old completion cannot remove its replacement', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final pending = Completer<void>();
    final runs = <int>[];
    ForegroundTaskScheduler.schedule(
      key: 'replacement',
      delay: Duration.zero,
      task: () async {
        runs.add(1);
        await pending.future;
      },
    );
    await tester.pump(Duration.zero);
    await tester.pump();
    for (final id in [2, 3]) {
      ForegroundTaskScheduler.schedule(
        key: 'replacement',
        task: () => runs.add(id),
      );
    }
    pending.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(runs, [1, 3]);
  });

  testWidgets('lifecycle errors do not escape or prevent the next resume', (
    tester,
  ) async {
    var resumed = 0;
    final handler = LifecycleEventHandler(
      onAppExit: () async => throw StateError('synthetic shutdown failure'),
      onAppResume: () {
        resumed++;
        throw StateError('synthetic foreground failure');
      },
    );
    handler.didChangeAppLifecycleState(AppLifecycleState.inactive);
    handler.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    handler.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(resumed, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refresh due while the app is not resumed is dropped', (
    tester,
  ) async {
    var runs = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    ForegroundTaskScheduler.schedule(
      key: 'refresh',
      delay: const Duration(milliseconds: 250),
      task: () => runs++,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(runs, 0);
  });

  testWidgets('a runWhenResumed task waits for the resume and runs once', (
    tester,
  ) async {
    var runs = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    ForegroundTaskScheduler.schedule(
      key: 'startup_deep_link_services',
      delay: const Duration(milliseconds: 250),
      runWhenResumed: true,
      task: () => runs++,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(runs, 0, reason: 'not while the app is inactive');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(runs, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(runs, 1, reason: 'once per schedule');
  });

  testWidgets('a runWhenResumed task in the foreground runs at once', (
    tester,
  ) async {
    var runs = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    ForegroundTaskScheduler.schedule(
      key: 'startup',
      delay: const Duration(milliseconds: 250),
      runWhenResumed: true,
      task: () => runs++,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(runs, 1);
  });
}
