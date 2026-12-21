import 'dart:async';

import 'package:chessever2/main.dart' show StartupGate;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sqflite/sqflite.dart';

// Ported from PR #465 (301ddfa) by gmdurarbayli.
void main() {
  const db = MethodChannel('com.tekartik.sqflite');
  setUpAll(() => databaseFactory = databaseFactorySqflitePlugin);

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
