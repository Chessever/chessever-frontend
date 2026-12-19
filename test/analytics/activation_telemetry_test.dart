import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/onboarding_telemetry.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/services/analytics/tournament_telemetry.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sent = <TelemetryEvent>[];
  setUp(() {
    sent.clear();
    Telemetry.debugReset();
    Telemetry.debugSink = sent.add;
  });
  tearDown(Telemetry.debugReset);

  test('page changes include backtracking and ignore duplicate callbacks', () {
    final flow = OnboardingTelemetry()
      ..start()
      ..start();
    flow.viewed(OnboardingStep.country, selected: 0);
    flow.viewed(OnboardingStep.players, selected: 0);
    flow.viewed(OnboardingStep.players, selected: 2);
    flow.viewed(OnboardingStep.country, selected: 2);
    Telemetry.debugFlush();
    expect(sent.map((e) => e.properties['step']), [
      'welcome',
      'country',
      'players',
      'country',
    ]);
    expect(sent.last.properties['direction'], 'back');
    expect(sent.last.properties['previous_step'], 'players');
    expect(sent.last.properties['selected_count'], 2);
    expect(sent.map((e) => e.properties['flow_number']).toSet(), hasLength(1));
  });

  for (final path in OnboardingPath.values) {
    test('an explicit ${path.name} handoff claims one Home frame', () {
      final flow = OnboardingTelemetry()..start();
      if (path != OnboardingPath.welcomeSignIn) {
        flow.viewed(OnboardingStep.account, selected: 3);
      }
      OnboardingTelemetry.homeReached();
      flow.choose(path, selected: 3);
      flow.choose(path, selected: 3);
      OnboardingTelemetry.homeReached();
      OnboardingTelemetry.homeReached();
      Telemetry.debugFlush();
      expect(
        sent.where((e) => e.name == 'Onboarding Path Chosen'),
        hasLength(1),
      );
      final home = sent.singleWhere((e) => e.name == 'Onboarding Home Reached');
      expect(home.properties['path'], path.name);
      expect(home.properties['selected_count'], 3);
      expect(sent.any((e) => e.name == 'Onboarding Completed'), isFalse);
    });
  }

  test('guest auth failure cancels the route attribution and allows retry', () {
    final flow = OnboardingTelemetry()
      ..start()
      ..choose(OnboardingPath.guest, selected: 3);
    flow.failed(OnboardingFailure.guestSignIn);
    OnboardingTelemetry.homeReached();
    Telemetry.debugFlush();
    expect(sent.last.name, 'Onboarding Step Failed');
    expect(sent.last.properties['reason'], 'guestSignIn');
    flow.choose(OnboardingPath.guest, selected: 3);
    flow.failed(OnboardingFailure.favoritesFlush);
    OnboardingTelemetry.homeReached();
    Telemetry.debugFlush();
    expect(
      sent.where((e) => e.name == 'Onboarding Home Reached'),
      hasLength(1),
    );
    expect(sent.where((e) => e.name == 'Onboarding Path Chosen'), hasLength(2));
  });

  test('a new flow or sign-out discards stale Home attribution', () async {
    OnboardingTelemetry()
      ..start()
      ..choose(OnboardingPath.guest, selected: 3);
    final next = OnboardingTelemetry()..start();
    OnboardingTelemetry.homeReached();
    final analytics = AnalyticsService.instance;
    await analytics.syncUser(
      AppUser(id: 'mock-a', createdAt: DateTime.utc(2026)),
    );
    next.choose(OnboardingPath.signedIn, selected: 0);
    await analytics.clearUser();
    OnboardingTelemetry.homeReached();
    Telemetry.debugFlush();
    expect(sent.any((e) => e.name == 'Onboarding Home Reached'), isFalse);
  });

  test(
    'short pauses retain session keys, a full inactivity window re-arms them once',
    () {
      void action() => Telemetry.logOnce('once', TelemetryEvents.puzzleSolved);
      action();
      Telemetry.backgrounded(nowMillis: 100);
      expect(sent, hasLength(1));
      Telemetry.resumed(nowMillis: 300099);
      action();
      Telemetry.backgrounded(nowMillis: 301000);
      Telemetry.backgrounded(nowMillis: 302000);
      Telemetry.resumed(nowMillis: 601000);
      action();
      Telemetry.resumed(nowMillis: 1200000);
      action();
      Telemetry.debugFlush();
      expect(sent.map((e) => e.name), ['Puzzle Solved', 'Puzzle Solved']);
    },
  );

  test('a long pause does not reset the same board or report', () {
    void observe() {
      Telemetry.logOnce('board-1', TelemetryEvents.tobyPredictionViewed);
      Telemetry.logOnce('graph-1', TelemetryEvents.gameReportInteracted);
    }

    observe();
    Telemetry.backgrounded(nowMillis: 1);
    Telemetry.resumed(nowMillis: 600001);
    observe();
    Telemetry.logOnce('board-2', TelemetryEvents.tobyPredictionViewed);
    Telemetry.debugFlush();
    expect(sent.map((e) => e.name), [
      'Toby Prediction Viewed',
      'Game Report Interacted',
      'Toby Prediction Viewed',
    ]);
  });

  test(
    'tournament changes require observed membership and protect synthetic aliases',
    () {
      void record(
        String id, {
        bool? before = false,
        bool after = true,
        bool adding = true,
        String? stored,
      }) {
        recordTournamentFollow(
          requestedId: id,
          storedId: stored ?? id,
          before: before,
          after: after,
          adding: adding,
        );
      }

      record('group', before: true);
      record('group', before: null);
      record('group', before: true, after: false);
      record('collection:example');
      record('collection_author:example');
      record('smart_event:example');
      record('cal_event_example', stored: 'group');
      record('group', before: true, after: false, adding: false);
      record('cal_event_private');
      Telemetry.debugFlush();
      expect(sent.map((e) => e.properties['is_favorited']), [
        true,
        false,
        true,
      ]);
      expect(sent.first.name, 'Tournament Follow Changed');
      expect(sent.first.properties['tournament_id'], 'group');
      expect(sent.first.properties['from_alias'], isTrue);
      expect(sent.last.properties.containsKey('tournament_id'), isFalse);
      expect(sent.last.properties.toString(), isNot(contains('private')));
    },
  );

  testWidgets('tournament impression waits for data and the visible route', (
    tester,
  ) async {
    final impression = TournamentDetailImpression();
    final id = ValueNotifier<String?>(null);
    addTearDown(id.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xff202020),
        navigatorKey: navigator,
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
        home: ValueListenableBuilder<String?>(
          valueListenable: id,
          builder: (context, tourId, _) {
            impression.observe(
              context,
              tournamentId: 'group',
              tourId: tourId,
              tab: 'games',
            );
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    navigator.currentState!.push(
      PageRouteBuilder<void>(pageBuilder: (_, _, _) => const SizedBox()),
    );
    await tester.pumpAndSettle();
    id.value = 'tour-1';
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    id.value = 'tour-2';
    await tester.pumpAndSettle();
    Telemetry.debugFlush();
    expect(sent.single.name, 'Tournament Detail Viewed');
    expect(sent.single.properties['tour_id'], 'tour-1');
    expect(sent.single.properties['tournament_id'], 'group');
  });
}
