import 'dart:async';
import 'dart:io';

import 'package:chessever2/main.dart' show StartupGate;
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sqflite/sqflite.dart';

// Ported from PR #465 (301ddfa) by gmdurarbayli.
void main() {
  const db = MethodChannel('com.tekartik.sqflite');
  setUpAll(() => databaseFactory = databaseFactorySqflitePlugin);

  // Ported from PR #465 (c9342c0).
  group('gate lifetime', () {
    for (final fails in [false, true]) {
      testWidgets(
        'a disposed gate cannot release the splash or start services (fails=$fails)',
        (tester) async {
          final pending = Completer<void>();
          var removed = 0;
          var started = 0;
          await tester.pumpWidget(
            ProviderScope(
              child: StartupGate(
                initializeCore: () => pending.future,
                postStartup: (_) => started++,
                removeSplash: () => removed++,
                child: const SizedBox(),
              ),
            ),
          );
          await tester.pumpWidget(const SizedBox());
          if (fails) {
            pending.completeError(StateError('offline'));
          } else {
            pending.complete();
          }
          await tester.pump();
          expect(removed, 0);
          expect(started, 0);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'auth unavailable, then a double-tapped Retry starts services once',
      (tester) async {
        var calls = 0;
        var started = 0;
        final retry = Completer<void>();
        const ready = Key('first usable screen');
        await tester.pumpWidget(
          ProviderScope(
            child: StartupGate(
              initializeCore: () async {
                if (++calls == 1) {
                  throw TimeoutException('auth setup unavailable');
                }
                await retry.future;
              },
              postStartup: (_) => started++,
              removeSplash: () {},
              child: const SizedBox(key: ready),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Reset Local Data & Retry'), findsNothing);
        expect(started, 0);
        await tester.tap(find.text('Retry'));
        await tester.tap(find.text('Retry'), warnIfMissed: false);
        await tester.pump();
        expect(calls, 2);
        retry.complete();
        await tester.pumpAndSettle();
        expect(find.byKey(ready), findsOneWidget);
        expect(started, 1);
      },
    );

    testWidgets('a failing optional service does not show the failure page', (
      tester,
    ) async {
      const ready = Key('ready');
      await tester.pumpWidget(
        ProviderScope(
          child: StartupGate(
            initializeCore: () async {},
            postStartup: (_) => throw StateError('optional plugin unavailable'),
            removeSplash: () {},
            child: const SizedBox(key: ready),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ready), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });
  });

  testWidgets('Retry is reachable in landscape with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(db, (call) async {
      if (call.method == 'getDatabasesPath') return '/LOCAL-FIXTURE-ONLY';
      throw PlatformException(code: 'OPEN_FAILED');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(db, null));
    await tester.pumpWidget(const ProviderScope(child: StartupGate()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Retry'));
    expect(find.text('Retry').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'manual recovery requires confirmation and cancel preserves local data',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(db, (call) async {
        calls.add(call.method);
        if (call.method == 'getDatabasesPath') return '/LOCAL-FIXTURE-ONLY';
        throw PlatformException(code: 'OPEN_FAILED');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(db, null));
      await tester.pumpWidget(const ProviderScope(child: StartupGate()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset Local Data & Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(calls, isNot(contains('deleteDatabase')));
    },
  );

  testWidgets('a reset without room for the copy says so and stays offered', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(db, (call) async {
      calls.add(call.method);
      if (call.method == 'getDatabasesPath') return '/LOCAL-FIXTURE-ONLY';
      throw PlatformException(code: 'OPEN_FAILED');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(db, null));
    await tester.pumpWidget(
      ProviderScope(
        child: StartupGate(
          resetLocalData: () async => throw const DatabaseBackupException(
            FileSystemException(
              'Cannot copy file',
              '/LOCAL-FIXTURE-ONLY',
              OSError('No space left on device', 28),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Reset Local Data & Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset local data'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Not enough free space'), findsOneWidget);
    expect(find.text('Reset Local Data & Retry'), findsOneWidget);
    expect(calls, isNot(contains('deleteDatabase')));
  });

  testWidgets('a temporary database open failure never deletes the database', (
    tester,
  ) async {
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(db, (call) async {
      calls.add(call.method);
      if (call.method == 'getDatabasesPath') return '/LOCAL-FIXTURE-ONLY';
      if (call.method == 'deleteDatabase') return null;
      throw PlatformException(code: 'TEMPORARILY_UNAVAILABLE');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(db, null));
    await tester.pumpWidget(const ProviderScope(child: StartupGate()));
    await tester.pumpAndSettle();
    // The open is retried once inside the same startup attempt.
    expect(calls.where((c) => c == 'openDatabase'), hasLength(2));
    expect(calls, isNot(contains('deleteDatabase')));
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls.where((c) => c == 'openDatabase'), hasLength(4));
    expect(calls, isNot(contains('deleteDatabase')));
  });

  testWidgets('a stuck open exposes Retry after the two SQLite attempts', (
    tester,
  ) async {
    final stuck = Completer<void>();
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(db, (call) async {
      calls.add(call.method);
      if (call.method == 'getDatabasesPath') return '/LOCAL-FIXTURE-ONLY';
      if (call.method == 'openDatabase') await stuck.future;
      throw PlatformException(code: 'TEMPORARILY_UNAVAILABLE');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(db, null));
    await tester.pumpWidget(const ProviderScope(child: StartupGate()));
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Retry'), findsNothing);
    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    final retryVisible = find.text('Retry').evaluate().isNotEmpty;
    final destructive = find
        .text('Reset Local Data & Retry')
        .evaluate()
        .isNotEmpty;
    stuck.complete();
    await tester.pumpAndSettle();
    expect(retryVisible, isTrue);
    expect(destructive, isFalse);
    expect(calls, isNot(contains('deleteDatabase')));
  });
}
