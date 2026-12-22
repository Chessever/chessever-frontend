import 'dart:async';

import 'package:chessever2/services/restart_place.dart';
import 'package:chessever2/services/restart_safety.dart';
import 'package:chessever2/services/shorebird_patch_policy.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/phone_update_route_observer.dart';
import 'package:chessever2/widgets/shorebird_patch_gate.dart';
import 'package:chessever2/widgets/shorebird_update_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/patch_fakes.dart';

const _release = '40.10.0+4260';

PatchRule _pick(List<Map<String, dynamic>> rows, {String platform = 'ios'}) =>
    selectPatchRule(rows, platform: platform, release: _release);

Map<String, dynamic> _row(
  String target, {
  String platform = 'all',
  Object? mode = 'forced',
  Map<String, dynamic> more = const {},
}) => {'platform': platform, 'release_version': target, 'mode': mode, ...more};

void main() {
  group('which row counts', () {
    test('exact, range and all; this platform before all platforms', () {
      expect(_pick([]), PatchRule.silent);
      for (final target in [_release, '4200-4300', '4260-', '-4260', '*']) {
        expect(_pick([_row(target)]).mode, PatchMode.forced, reason: target);
      }
      for (final target in ['40.9.1+4232', '4261-', '-4259', '1-2']) {
        expect(_pick([_row(target)]), PatchRule.silent, reason: target);
      }
      final rows = [
        _row('*'),
        _row('4200-', mode: 'gentle'),
        _row(_release, mode: 'silent'),
      ];
      expect(_pick(rows), PatchRule.silent);
      expect(_pick(rows.sublist(0, 2)).mode, PatchMode.gentle);
      final both = [_row('*'), _row('*', platform: 'ios', mode: 'gentle')];
      expect(_pick(both).mode, PatchMode.gentle);
      expect(_pick(both, platform: 'android').mode, PatchMode.forced);
    });

    test('off beats every other row', () {
      expect(
        _pick([
          _row(_release, more: {'required_patch': 2}),
          _row('*', mode: 'off'),
        ]).mode,
        PatchMode.off,
      );
    });

    test('rows of the first version still force, and a null one is absent', () {
      final forced = _pick([
        _row(
          _release,
          platform: 'ios',
          mode: null,
          more: {'required_patch': 2},
        ),
      ]);
      expect((forced.mode, forced.minPatch), (PatchMode.forced, 2));
      expect(
        _pick([_row(_release, platform: 'ios', mode: null), _row('*')]).mode,
        PatchMode.forced,
      );
    });

    test('a broken row is silent, never an accidental force', () {
      for (final row in [
        _row(_release, mode: 'now'),
        _row(_release, mode: 7),
        _row(_release, more: {'min_patch': '2'}),
        _row(_release, more: {'min_patch': 0}),
        _row('*', more: {'min_patch': 2}),
        _row(_release, more: {'deadline': 'soon'}),
        _row(_release, more: {'message': 3}),
        _row('4300-4200'),
        _row('-'),
        _row('99999999999999999999999-'),
        {'platform': 'ios', 'release_version': 5, 'mode': 'forced'},
        <String, dynamic>{},
      ]) {
        expect(_pick([row]), PatchRule.silent, reason: '$row');
      }
    });
  });

  test('one automatic restart per patch, two a day, whatever is stored', () {
    final now = DateTime.utc(2026, 12, 26, 12);
    var log = const PatchRestartLog();
    expect(log.allowsAutomatic('r#1', now), isTrue);
    log = PatchRestartLog.parse('${log.record('r#1', now, automatic: true)}');
    expect(log.allowsAutomatic('r#1', now), isFalse);
    expect(
      log.allowsAutomatic('r#1', now.add(const Duration(days: 30))),
      isFalse,
    );
    log = log.record('r#2', now, automatic: true);
    expect(log.allowsAutomatic('r#3', now), isFalse);
    expect(
      log.allowsAutomatic('r#3', now.add(const Duration(days: 1))),
      isTrue,
    );
    expect(
      PatchRestartLog.parse('r|x|x|x|x').allowsAutomatic('r', now),
      isFalse,
    );
  });

  group('the gate', () {
    late FakePatchUpdater updater;
    late FakePatchPolicy policy;
    late RestartSafety safety;
    late PhoneUpdateRouteObserver observer;
    late GlobalKey<NavigatorState> navigator;
    late DateTime now;
    late int ended;
    late int restarts;
    late bool restartWorks;
    late bool locked;
    late bool brokenPreferences;
    String? track;

    setUp(() {
      SharedPreferences.setMockInitialValues(const {});
      updater = FakePatchUpdater(published: 1);
      policy = FakePatchPolicy();
      safety = RestartSafety.test();
      observer = PhoneUpdateRouteObserver();
      navigator = GlobalKey<NavigatorState>();
      now = DateTime.utc(2026, 12, 26, 12);
      ended = 0;
      restarts = 0;
      restartWorks = true;
      locked = false;
      brokenPreferences = false;
      track = null;
    });
    tearDown(() {
      observer.dispose();
      PhoneUpdateRouteObserver.homeSectionSafe.value = true;
    });

    Future<void> pass(WidgetTester tester, int seconds) async {
      for (var i = 0; i < seconds; i++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
    }

    Future<void> launch(
      WidgetTester tester, {
      String platform = 'android',
      String route = '/home_screen',
    }) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          navigatorKey: navigator,
          navigatorObservers: [observer],
          initialRoute: route,
          onGenerateInitialRoutes: (name) => [
            MaterialPageRoute<void>(
              settings: RouteSettings(name: name),
              builder: (_) => const Scaffold(body: Text('page')),
            ),
          ],
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => Scaffold(body: Text('${settings.name}')),
          ),
          builder: (context, child) {
            ResponsiveHelper.init(context);
            return ShorebirdPatchGate(
              navigatorKey: navigator,
              enabled: true,
              updater: updater,
              policySource: policy,
              platform: platform,
              releaseVersion: () async => _release,
              routeObserver: observer,
              safety: safety,
              track: () => track,
              capturePlace: () => const RestartPlace(section: 'tournaments'),
              restart: () async {
                restarts++;
                return restartWorks;
              },
              endApp: () => ended++,
              now: () => now,
              locked: () => locked,
              preferences: () async => brokenPreferences
                  ? null
                  : await SharedPreferences.getInstance(),
              child: child!,
            );
          },
        ),
      );
      await tester.pumpAndSettle();
    }

    void leave(WidgetTester tester) =>
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    Future<void> comeBack(WidgetTester tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    final dialog = find.byType(ShorebirdUpdateDialog);
    const forced = PatchRule(mode: PatchMode.forced);
    const gentle = PatchRule(mode: PatchMode.gentle);
    final urgent = PatchRule(
      mode: PatchMode.forced,
      deadline: DateTime.utc(2026, 12, 26),
    );

    testWidgets('an app kept open asks again on a resume an hour later', (
      tester,
    ) async {
      await launch(tester);
      leave(tester);
      await comeBack(tester);
      expect(updater.updateCalls, 0);
      leave(tester);
      now = now.add(const Duration(hours: 2));
      await comeBack(tester);
      expect((updater.updateCalls, updater.next), (1, 1));
      // Silent: nothing shown, nothing ended.
      leave(tester);
      await pass(tester, 25);
      expect((ended, restarts), (0, 0));
      expect(dialog, findsNothing);
    });

    testWidgets('a rule for all never blocks a release without a patch', (
      tester,
    ) async {
      updater.published = 0;
      policy.next = urgent;
      await launch(tester);
      await pass(tester, 300);
      expect(dialog, findsNothing);
      expect(updater.updateCalls, lessThanOrEqualTo(4));
      leave(tester);
      await pass(tester, 25);
      expect((ended, restarts), (0, 0));
    });

    for (final platform in ['android', 'ios']) {
      testWidgets('$platform: ends itself off screen, and only then', (
        tester,
      ) async {
        policy.next = gentle;
        await launch(tester, platform: platform);
        await pass(tester, 60);
        expect(dialog, findsNothing);
        // Locked, or back within seconds: nothing happens.
        locked = true;
        leave(tester);
        await pass(tester, 25);
        expect(ended, 0);
        await comeBack(tester);
        locked = false;
        leave(tester);
        await pass(tester, 5);
        await comeBack(tester);
        await pass(tester, 20);
        expect(ended, 0);
        leave(tester);
        await pass(tester, 21);
        expect(ended, 1);
        final prefs = await SharedPreferences.getInstance();
        expect(RestartPlace.read(prefs, now)?.section, 'tournaments');
        // The patch did not take: the next launches leave the app alone.
        for (var i = 0; i < 3; i++) {
          await tester.pumpWidget(const SizedBox.shrink());
          await launch(tester, platform: platform);
          leave(tester);
          await pass(tester, 25);
        }
        expect(ended, 1);
      });
    }

    testWidgets(
      'a process frozen off screen never ends as the reader returns',
      (tester) async {
        policy.next = gentle;
        await launch(tester);
        leave(tester);
        now = now.add(const Duration(hours: 3));
        await tester.pump(const Duration(seconds: 21));
        expect(ended, 0);
      },
    );

    testWidgets('a purchase, a busy check, a board or a sheet holds it back', (
      tester,
    ) async {
      policy.next = forced;
      final purchase = Completer<void>();
      final held = safety.during(() => purchase.future);
      await launch(tester);
      await pass(tester, 60);
      leave(tester);
      await pass(tester, 25);
      expect((ended, restarts), (0, 0));
      await comeBack(tester);

      var busy = true;
      final remove = safety.addCheck(() => busy);
      purchase.complete();
      await held;
      await pass(tester, 40);
      expect(dialog, findsNothing);

      navigator.currentState!.pushNamed('/board');
      await tester.pumpAndSettle();
      busy = false;
      remove();
      await pass(tester, 40);
      leave(tester);
      await pass(tester, 25);
      await comeBack(tester);
      expect((ended, restarts), (0, 0));
      expect(dialog, findsNothing);

      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      await pass(tester, 6);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      // A purchase started during the countdown stops it.
      final late = Completer<void>();
      final again = safety.during(() => late.future);
      await pass(tester, 10);
      expect(dialog, findsNothing);
      expect(restarts, 0);
      late.complete();
      await again;
      await pass(tester, 25);
      expect(restarts, 1);
      await pass(tester, 10);
    });

    testWidgets('android: a restart that fails frees the app and is not tried '
        'again', (tester) async {
      policy.next = forced;
      restartWorks = false;
      await launch(tester);
      await pass(tester, 14);
      await tester.pumpAndSettle();
      expect(restarts, 1);
      expect(dialog, findsNothing);
      await pass(tester, 120);
      leave(tester);
      await comeBack(tester);
      await pass(tester, 30);
      expect((restarts, ended), (1, 0));
      expect(dialog, findsNothing);
    });

    testWidgets('android: urgent and failing, the reader can carry on', (
      tester,
    ) async {
      policy.next = urgent;
      restartWorks = false;
      await launch(tester);
      await pass(tester, 14);
      await tester.pumpAndSettle();
      expect(restarts, 1);
      await pass(tester, 120);
      leave(tester);
      await comeBack(tester);
      await pass(tester, 30);
      expect(restarts, 1);
      expect(dialog, findsNothing);
    });

    testWidgets('ios: a tapped restart that fails can be dismissed for good', (
      tester,
    ) async {
      policy.next = urgent;
      restartWorks = false;
      await launch(tester, platform: 'ios');
      await pass(tester, 6);
      await tester.pumpAndSettle();
      await tester.tap(find.text(ShorebirdUpdateDialog.closeLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(ShorebirdUpdateDialog.continueLabel));
      await tester.pumpAndSettle();
      await pass(tester, 120);
      expect(restarts, 1);
      expect(dialog, findsNothing);
    });

    testWidgets('android: a notification shade restarts the countdown', (
      tester,
    ) async {
      policy.next = forced;
      await launch(tester);
      await pass(tester, 7);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await pass(tester, 20);
      expect(restarts, 0);
      await comeBack(tester);
      await pass(tester, 14);
      expect(restarts, 1);
      await pass(tester, 10);
    });

    testWidgets('a log that cannot be written means no restart, once', (
      tester,
    ) async {
      policy.next = forced;
      brokenPreferences = true;
      await launch(tester);
      await pass(tester, 120);
      expect((restarts, dialog.evaluate().length), (0, 0));
      leave(tester);
      await pass(tester, 25);
      expect(ended, 0);
    });

    testWidgets('ios: forced alone never prompts; urgent asks once safe', (
      tester,
    ) async {
      policy.next = forced;
      await launch(tester, platform: 'ios');
      await pass(tester, 60);
      expect(dialog, findsNothing);

      navigator.currentState!.pushNamed('/sign_in');
      await tester.pumpAndSettle();
      policy.changeRule(urgent);
      await tester.pumpAndSettle();
      await pass(tester, 40);
      expect(dialog, findsNothing);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      await pass(tester, 6);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(find.text(ShorebirdUpdateDialog.reopenBody), findsOneWidget);
      await pass(tester, 60);
      expect(restarts, 0);
      policy.changeRule(const PatchRule(mode: PatchMode.off));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      leave(tester);
      await pass(tester, 25);
      expect(ended, 0);
    });

    testWidgets('urgent leaves a board with unsaved work alone', (
      tester,
    ) async {
      var unsaved = true;
      policy.next = urgent;
      await launch(tester, platform: 'ios');
      policy.changeRule(gentle);
      await tester.pumpAndSettle();
      navigator.currentState!.pushNamed('/board');
      await tester.pumpAndSettle();
      safety.setBoard(
        observer.currentPage,
        BoardRestartInfo(hasUnsavedWork: () => unsaved, link: () => null),
      );
      policy.changeRule(urgent);
      await tester.pumpAndSettle();
      await pass(tester, 40);
      expect(dialog, findsNothing);
      // Nor does a clean board on top of it change that.
      navigator.currentState!.pushNamed('/board');
      await tester.pumpAndSettle();
      safety.setBoard(
        observer.currentPage,
        BoardRestartInfo(hasUnsavedWork: () => false, link: () => null),
      );
      await pass(tester, 40);
      leave(tester);
      await pass(tester, 25);
      await comeBack(tester);
      expect(dialog, findsNothing);
      expect(ended, 0);
      unsaved = false;
      await pass(tester, 25);
      await tester.pumpAndSettle();
      await pass(tester, 6);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
    });

    testWidgets('a forced patch rolled back is left the same quiet way', (
      tester,
    ) async {
      updater
        ..current = 2
        ..next = 2
        ..published = 2;
      policy.next = const PatchRule(mode: PatchMode.forced, minPatch: 2);
      await launch(tester, platform: 'ios');
      expect(updater.updateCalls, 0);
      updater.rolledBackTo = 1;
      policy.changeRule(policy.next); // the rollback button touches the row
      await tester.pumpAndSettle();
      expect(updater.next, 1);
      leave(tester);
      await pass(tester, 21);
      expect(ended, 1);
    });

    testWidgets('an unreadable rule takes the prompt away, then comes back', (
      tester,
    ) async {
      policy.next = urgent;
      await launch(tester, platform: 'ios');
      await pass(tester, 6);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      policy
        ..next = null
        ..fail = true;
      leave(tester);
      await comeBack(tester);
      expect(dialog, findsNothing);
      policy
        ..next = urgent
        ..fail = false;
      await pass(tester, 16);
      await tester.pumpAndSettle();
      await pass(tester, 6);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
    });

    testWidgets('only a tester asks for another track', (tester) async {
      policy.next = forced;
      await launch(tester);
      expect(updater.tracks, [null]);
      await tester.pumpWidget(const SizedBox.shrink());
      updater.tracks.clear();
      track = 'staging';
      await launch(tester);
      expect(updater.tracks, everyElement('staging'));
    });
  });
}
