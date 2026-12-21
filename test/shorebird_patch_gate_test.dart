import 'dart:async';

import 'package:chessever2/services/shorebird_patch_policy.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/shorebird_patch_gate.dart';
import 'package:chessever2/widgets/shorebird_update_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Shorebird's updater with patches on "disk" and on the "server".
class _FakeUpdater implements ShorebirdUpdater {
  _FakeUpdater({this.current = 0, this.next = 0, this.published = 0});

  int current;
  int next;

  /// The newest patch the server would hand out.
  int published;
  int updateCalls = 0;

  @override
  bool get isAvailable => true;

  @override
  Future<Patch?> readCurrentPatch() async =>
      current > 0 ? Patch(number: current) : null;

  @override
  Future<Patch?> readNextPatch() async => next > 0 ? Patch(number: next) : null;

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async =>
      published > next ? UpdateStatus.outdated : UpdateStatus.upToDate;

  @override
  Future<void> update({UpdateTrack? track}) async {
    updateCalls++;
    if (published <= next) {
      throw const UpdateException(
        message: 'no update',
        reason: UpdateFailureReason.noUpdate,
      );
    }
    next = published;
  }
}

/// A policy row the test changes, with a Realtime-like change stream.
class _Policy implements AppPatchPolicySource {
  int? required;
  bool fail = false;
  int reads = 0;
  final _changes = StreamController<void>.broadcast();

  void change(int? value) {
    required = value;
    _changes.add(null);
  }

  @override
  Future<int?> requiredPatch({
    required String platform,
    required String releaseVersion,
  }) async {
    expect(platform, 'ios');
    expect(releaseVersion, '40.6.11+4176');
    reads++;
    if (fail) return null; // the real source fails open the same way
    return required;
  }

  @override
  Stream<void> changes({
    required String platform,
    required String releaseVersion,
  }) => _changes.stream;
}

final _navigatorKey = GlobalKey<NavigatorState>();

Future<void> _pumpGate(
  WidgetTester tester, {
  required _FakeUpdater updater,
  required _Policy policy,
  Future<bool> Function()? restart,
  Future<void> Function()? startAfter,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(393, 852) * 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      navigatorKey: _navigatorKey,
      builder: (context, child) => ShorebirdPatchGate(
        navigatorKey: _navigatorKey,
        enabled: true,
        updater: updater,
        policySource: policy,
        platform: 'ios',
        releaseVersion: () async => '40.6.11+4176',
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
    final updater = _FakeUpdater(current: 1, published: 2);
    await _pumpGate(tester, updater: updater, policy: _Policy());
    expect(_dialog, findsNothing);
    // The automatic updater (auto_update) owns silent downloads.
    expect(updater.updateCalls, 0);
  });

  testWidgets('the first check waits for startAfter (Today first page)', (
    tester,
  ) async {
    final todayPublished = Completer<void>();
    final updater = _FakeUpdater(current: 1, next: 1, published: 2);
    final policy = _Policy()..required = 2;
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
    final updater = _FakeUpdater(current: 1, published: 2);
    final policy = _Policy()
      ..required = 2
      ..fail = true;
    await _pumpGate(tester, updater: updater, policy: policy);
    expect(_dialog, findsNothing);
    expect(updater.updateCalls, 0);
  });

  testWidgets('already on the required patch: nothing happens', (tester) async {
    final updater = _FakeUpdater(current: 3, next: 3, published: 3);
    await _pumpGate(tester, updater: updater, policy: _Policy()..required = 2);
    expect(_dialog, findsNothing);
    expect(updater.updateCalls, 0);
  });

  testWidgets('forced: downloads, then a blocking Restart dialog', (
    tester,
  ) async {
    final updater = _FakeUpdater(current: 1, published: 2);
    var restarts = 0;
    await _pumpGate(
      tester,
      updater: updater,
      policy: _Policy()..required = 2,
      restart: () async {
        restarts++;
        return true;
      },
    );
    await tester.pumpAndSettle();
    expect(updater.updateCalls, 1);
    expect(_dialog, findsOneWidget);
    expect(find.text(ShorebirdUpdateDialog.forcedTitle), findsOneWidget);
    expect(find.text(ShorebirdUpdateDialog.forcedBody), findsOneWidget);
    expect(find.text('Later'), findsNothing);

    // Neither back nor the barrier closes it.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(_dialog, findsOneWidget);

    await tester.tap(find.text('Restart'));
    await tester.pumpAndSettle();
    expect(restarts, 1);
  });

  testWidgets('a failed restart tells the reader to reopen the app', (
    tester,
  ) async {
    final updater = _FakeUpdater(current: 1, next: 2, published: 2);
    await _pumpGate(
      tester,
      updater: updater,
      policy: _Policy()..required = 2,
      restart: () async => false,
    );
    await tester.pumpAndSettle();
    // Already on disk: no second download.
    expect(updater.updateCalls, 0);
    await tester.tap(find.text('Restart'));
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
    final updater = _FakeUpdater(current: 1);
    await _pumpGate(tester, updater: updater, policy: _Policy()..required = 2);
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
    final updater = _FakeUpdater(current: 1, published: 2);
    final policy = _Policy();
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
    final updater = _FakeUpdater(current: 1, next: 2, published: 2);
    await _pumpGate(tester, updater: updater, policy: _Policy()..required = 2);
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

  group('App Patch Applied', () {
    testWidgets('records the running patch once per release', (tester) async {
      final updater = _FakeUpdater(current: 3, next: 3);
      await _pumpGate(tester, updater: updater, policy: _Policy());
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(ShorebirdPatchGate.lastPatchKey),
        '40.6.11+4176#3',
      );
    });

    testWidgets('a store install with no patch stores the base', (
      tester,
    ) async {
      await _pumpGate(tester, updater: _FakeUpdater(), policy: _Policy());
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(ShorebirdPatchGate.lastPatchKey),
        '40.6.11+4176#0',
      );
    });
  });
}
