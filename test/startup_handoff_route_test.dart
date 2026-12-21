import 'package:chessever2/screens/splash/splash_screen_provider.dart';
import 'package:chessever2/theme/app_page_transitions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Names extends NavigatorObserver {
  final pushed = <String?>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route.settings.name);
  }
}

Widget _app(_Names names, {TargetPlatform platform = TargetPlatform.iOS}) {
  return MaterialApp(
    theme: ThemeData(
      platform: platform,
      pageTransitionsTheme: kAppPageTransitionsTheme,
    ),
    navigatorObservers: [names],
    routes: {
      '/': (context) => Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => openStartupRoute(context, '/home_screen'),
              child: const Text('splash'),
            ),
          ),
        ),
      ),
      '/home_screen': (context) =>
          const Scaffold(body: Center(child: Text('home'))),
    },
  );
}

void main() {
  testWidgets('the splash hands over to Home in one short fade', (
    tester,
  ) async {
    final names = _Names();
    await tester.pumpWidget(_app(names));
    final splashAt = tester.getCenter(find.text('splash'));

    await tester.tap(find.text('splash'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    // The splash holds still under the fade; Home is not sliding in.
    expect(tester.getCenter(find.text('splash')), splashAt);
    expect(tester.getCenter(find.text('home')), splashAt);

    await tester.pump(kStartupHandoffDuration);
    expect(find.text('splash'), findsNothing);
    expect(find.text('home'), findsOneWidget);
    expect(kStartupHandoffDuration.inMilliseconds, inInclusiveRange(0, 150));

    // Same name as the named route, for the observers that read it, and
    // nothing under it.
    expect(names.pushed.last, '/home_screen');
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(navigator.canPop(), isFalse);
  });

  testWidgets('a page pushed over Home still moves it with the theme', (
    tester,
  ) async {
    final names = _Names();
    await tester.pumpWidget(_app(names));
    await tester.tap(find.text('splash'));
    await tester.pumpAndSettle();
    final homeAt = tester.getCenter(find.text('home'));

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('board'))),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    // Cupertino parallax: the page under the new one slides to the left.
    expect(tester.getCenter(find.text('home')).dx, lessThan(homeAt.dx));
    await tester.pumpAndSettle();

    navigator.pop();
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('home')), homeAt);
  });

  testWidgets('Android keeps the gesture-synced predictive back builder', (
    tester,
  ) async {
    final names = _Names();
    await tester.pumpWidget(_app(names, platform: TargetPlatform.android));
    await tester.tap(find.text('splash'));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(
      kAppPageTransitionsTheme.builders[TargetPlatform.android],
      isA<GestureSyncedPredictiveBackBuilder>(),
    );
  });
}
