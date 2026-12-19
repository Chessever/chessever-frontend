import 'dart:io';

import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/board_session_telemetry.dart';
import 'package:chessever2/services/analytics/clarity_bridge.dart';
import 'package:chessever2/services/analytics/screen_tracker.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_context.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FooScreen extends StatelessWidget {
  const _FooScreen();
  @override
  Widget build(BuildContext context) => const SizedBox();
}

class BarSheet extends StatelessWidget {
  const BarSheet({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(height: 10);
}

void main() {
  late List<TelemetryEvent> sent;
  late List<String> clarity;

  setUp(() {
    Telemetry.debugReset();
    ClarityBridge.instance.debugReset();
    ScreenTracker.instance.debugReset();
    sent = <TelemetryEvent>[];
    clarity = <String>[];
    Telemetry.debugSink = sent.add;
    // These tests drive the app's own drain timer with fakeAsync.
    Telemetry.debugUseTimers = true;
    ClarityBridge.debugCalls = (call, args) =>
        clarity.add('$call(${args.join(', ')})');
  });

  tearDown(() {
    Telemetry.debugReset();
    ClarityBridge.instance.debugReset();
  });

  group('Telemetry.log', () {
    test('returns at once and sends nothing synchronously', () {
      fakeAsync((async) {
        Telemetry.log(TelemetryEvents.boardOpened, {'game_id': 'g1'});
        expect(sent, isEmpty);
        expect(Telemetry.debugQueueLength, 1);
        async.elapse(const Duration(seconds: 1));
        expect(sent, hasLength(1));
        final event = sent.single;
        expect(event.name, 'Board Opened');
        expect(event.properties['game_id'], 'g1');
        expect(event.properties['feature_area'], 'board');
        expect(event.properties['surface'], 'mobile');
      });
    });

    test('waits while an animation runs, but never forever', () {
      fakeAsync((async) {
        var busy = true;
        Telemetry.debugIsBusy = () => busy;
        Telemetry.log(TelemetryEvents.storyOpened);
        async.elapse(const Duration(seconds: 3));
        expect(sent, isEmpty, reason: 'deferred while frames are animating');
        async.elapse(const Duration(seconds: 4));
        expect(sent, hasLength(1), reason: 'sent after the max deferral');

        Telemetry.log(TelemetryEvents.storyOpened);
        async.elapse(const Duration(seconds: 2));
        expect(sent, hasLength(1));
        busy = false;
        async.elapse(const Duration(seconds: 1));
        expect(sent, hasLength(2), reason: 'sent once the animation ends');
      });
    });

    test('never throws, even when the sink throws or input is odd', () {
      Telemetry.debugSink = (_) => throw StateError('boom');
      expect(() => Telemetry.log(''), returnsNormally);
      expect(
        () => Telemetry.log('Not Registered', {'x': Object()}),
        returnsNormally,
      );
      expect(
        () => Telemetry.log(TelemetryEvents.boardOpened, {'a': null}),
        returnsNormally,
      );
      expect(Telemetry.debugFlush, returnsNormally);
    });

    test('sends through an unbuilt AnalyticsService without throwing', () {
      Telemetry.debugSink = null;
      expect(() {
        Telemetry.log(TelemetryEvents.settingChanged, {'setting_key': 'x'});
        Telemetry.debugFlush();
      }, returnsNormally);
      expect(
        () => AnalyticsService.instance.trackEventDetached(
          TelemetryEvents.settingChanged,
          forwardToAppsFlyer: false,
        ),
        returnsNormally,
      );
    });

    test('logging is cheap and the queue is bounded', () {
      final watch = Stopwatch()..start();
      for (var i = 0; i < 20000; i++) {
        Telemetry.log(TelemetryEvents.engineLineTapped, {'line_rank': i});
      }
      watch.stop();
      // 20k calls: a few ms on a laptop. The bound is loose on purpose; it
      // catches anything that awaits or does I/O per call.
      expect(watch.elapsedMilliseconds, lessThan(1000));
      expect(Telemetry.debugQueueLength, lessThanOrEqualTo(500));
    });

    test('logOnce and logThrottled', () {
      fakeAsync((async) {
        Telemetry.logOnce('k', TelemetryEvents.tobyPredictionViewed);
        Telemetry.logOnce('k', TelemetryEvents.tobyPredictionViewed);
        Telemetry.logThrottled(
          't',
          const Duration(seconds: 2),
          TelemetryEvents.engineLineTapped,
        );
        Telemetry.logThrottled(
          't',
          const Duration(seconds: 2),
          TelemetryEvents.engineLineTapped,
        );
        async.elapse(const Duration(seconds: 1));
        expect(sent.map((e) => e.name), [
          'Toby Prediction Viewed',
          'Engine Line Tapped',
        ]);
      });
    });
  });

  group('BoardSessionTelemetry', () {
    test('counts gestures and sends one summary', () {
      final session = BoardSessionTelemetry(properties: {'game_id': 'g'});
      session.count('nav_tap');
      session.count('nav_tap');
      session.count('nav_swipe');
      session.panelOpened('explorer', method: 'tap');
      session.panelOpened('explorer', method: 'tap');
      session.end();
      session.end();
      Telemetry.debugFlush();
      expect(sent.map((e) => e.name), [
        'Board Interaction Started',
        'Board Panel Opened',
        'Board Session Ended',
      ]);
      final summary = sent.last.properties;
      expect(summary['nav_tap_count'], 2);
      expect(summary['nav_swipe_count'], 1);
      expect(summary['panels_opened'], ['explorer']);
      expect(summary['game_id'], 'g');
      expect(summary['duration_ms'], isA<int>());
    });
  });

  group('screen ids', () {
    test('screenIdFromName', () {
      expect(screenIdFromName('/home_screen'), 'home_screen');
      expect(screenIdFromName('ChessBoardScreenNew'), 'chess_board_screen_new');
      expect(screenIdFromName('_PremiumPaywallSheet'), 'premium_paywall_sheet');
      expect(screenIdFromName('PGNImportSheet'), 'pgn_import_sheet');
      expect(screenIdFromName('Foo<Bar>'), 'foo');
      expect(screenIdFromName('  '), 'unknown');
    });

    testWidgets('routes are named after their screen widget', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final observer = AnalyticsRouteObserver();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [observer],
          home: const SizedBox(),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const _FooScreen()),
      );
      await tester.pumpAndSettle();
      expect(ScreenTracker.instance.current, 'foo_screen');

      ClarityBridge.instance.markStarted();
      expect(clarity, isEmpty);

      showModalBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const BarSheet(),
      );
      await tester.pumpAndSettle();
      expect(ScreenTracker.instance.current, 'bar_sheet');
      expect(clarity, isEmpty);

      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(ScreenTracker.instance.current, 'foo_screen');
      expect(clarity, isEmpty);
    });

    testWidgets('superseded pushes do not create a phantom route view', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [AnalyticsRouteObserver()],
          home: const SizedBox(),
        ),
      );
      await tester.pumpAndSettle();
      final names = <Object?>[];
      final subscription = AnalyticsService.instance.inAppEvents.listen((
        event,
      ) {
        if (event.name == 'Screen Viewed') {
          names.add(event.properties['screen_name']);
        }
      });
      addTearDown(subscription.cancel);
      for (final name in ['/covered', '/current']) {
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            settings: RouteSettings(name: name),
            builder: (_) => const _FooScreen(),
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(names, ['/current']);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(names, ['/current', '/covered']);
    });

    testWidgets('item routes never become one screen per item', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [AnalyticsRouteObserver()],
          home: const SizedBox(),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/news/some-article-slug'),
          builder: (_) => const _FooScreen(),
        ),
      );
      await tester.pumpAndSettle();
      expect(ScreenTracker.instance.current, 'foo_screen');
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/news/other?x=1'),
          builder: (_) => const SizedBox(),
        ),
      );
      await tester.pumpAndSettle();
      expect(ScreenTracker.instance.current, 'news');
    });

    testWidgets('a tab inside a route becomes the screen', (tester) async {
      ClarityBridge.instance.markStarted();
      late BuildContext inner;
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [AnalyticsRouteObserver()],
          home: Builder(
            builder: (context) {
              inner = context;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      Telemetry.screenTab(inner, 'home_today', method: 'swipe');
      Telemetry.screenTab(inner, 'home_today', method: 'swipe');
      expect(ScreenTracker.instance.current, 'home_today');
      Telemetry.debugFlush();
      final views = sent.where((e) => e.name == 'Screen Viewed').toList();
      expect(views, hasLength(1));
      expect(views.single.properties['screen'], 'home_today');
      expect(views.single.properties['screen_kind'], 'tab');
      expect(views.single.properties['method'], 'swipe');
      expect(clarity, isEmpty);
    });
  });

  group('ClarityBridge', () {
    test('buffers tags until Clarity starts', () {
      ClarityBridge.instance.setTag('premium_tier', 'free');
      ClarityBridge.instance.setTag('engine_mode', 'toby');
      expect(clarity, isEmpty);
      ClarityBridge.instance.markStarted();
      expect(clarity, [
        'setCustomTag(premium_tier, free)',
        'setCustomTag(engine_mode, toby)',
      ]);
      clarity.clear();
      ClarityBridge.instance.setTag('engine_mode', 'toby');
      expect(clarity, isEmpty, reason: 'unchanged tags are not resent');
      ClarityBridge.instance.setTag('engine_mode', 'both');
      expect(clarity.single, 'setCustomTag(engine_mode, both)');
    });

    test('ignores empty values and clips long ones', () {
      ClarityBridge.instance.markStarted();
      ClarityBridge.instance.setTag('a', null);
      ClarityBridge.instance.setTag('a', '  ');
      expect(clarity, isEmpty);
      ClarityBridge.instance.setTag('b', 'x' * 300);
      expect(clarity.single, 'setCustomTag(b, ${'x' * 255})');
    });
  });

  test('user property helpers', () {
    expect(premiumTierFor(subscribed: true), 'premium');
    expect(premiumTierFor(subscribed: false), 'free');
  });

  group('event registry', () {
    const areas = {
      'navigation',
      'search',
      'settings',
      'notifications',
      'board',
      'engine',
      'review',
      'likes',
      'live',
      'players',
      'home',
      'stories',
      'video',
      'news',
      'feed',
      'learn',
      'prep',
      'repertoire',
      'library',
      'gamebase',
      'collections',
      'paywall',
      'gift',
      'sharing',
      'botvinnik',
    };

    test('names are Title Case and areas are known', () {
      for (final entry in TelemetryEvents.featureArea.entries) {
        expect(
          RegExp(r'^[A-Z][A-Za-z]*( [A-Z][A-Za-z]*)*$').hasMatch(entry.key) ||
              entry.key == 'PGN Exported',
          isTrue,
          reason: entry.key,
        );
        expect(areas, contains(entry.value), reason: entry.key);
      }
    });

    test('docs/analytics-events.md lists every event', () {
      final doc = File('docs/analytics-events.md').readAsStringSync();
      for (final name in TelemetryEvents.featureArea.keys) {
        expect(doc, contains('`$name`'), reason: '$name missing from docs');
      }
    });
  });
}
