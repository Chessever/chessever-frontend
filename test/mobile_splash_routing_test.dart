import 'dart:async';

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/local_storage/sesions_manager/session_manager.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/splash/splash_screen.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Session implements SessionManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  bool signedIn = true;
  @override
  Future<bool> isLoggedIn() async => signedIn;
}

class _Favorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [];
}

class _Onboarding extends OnboardingRepository {
  bool seen = true;
  Completer<bool>? pending;
  @override
  Future<bool> hasSeenOnboarding({String? userId}) async =>
      pending?.future ?? seen;
}

class _Events implements GroupBroadcastLocalStorage {
  bool cached = true;
  bool offline = false;
  Object? failure;
  int refreshes = 0;
  Completer<void>? read;
  Completer<void>? fetch;
  final events = [
    GroupBroadcast(
      id: 'fixture',
      createdAt: DateTime.utc(2020),
      name: 'Test',
      search: const [],
    ),
  ];

  @override
  Future<List<GroupBroadcast>> getGroupBroadcasts() async {
    if (read != null) await read!.future;
    return cached ? events : [];
  }

  @override
  Future<List<GroupBroadcast>> refresh() async {
    refreshes++;
    if (fetch != null) await fetch!.future;
    if (offline) throw NetworkException('No internet connection');
    if (failure != null) throw failure!;
    return events;
  }

  @override
  Future<void> fetchAndSaveGroupBroadcasts() async {
    // Same best-effort background contract as the real event cache.
    try {
      await refresh();
    } catch (_) {}
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Events current;
  late _Session session;
  late _Onboarding onboarding;
  late int ready;
  late GlobalKey<NavigatorState> navigator;
  setUp(() {
    current = _Events();
    onboarding = _Onboarding();
    navigator = GlobalKey<NavigatorState>();
    ready = 0;
  });

  Future<void> launch(
    WidgetTester tester, {
    bool signedIn = true,
    bool queuedGame = false,
  }) async {
    session = _Session()..signedIn = signedIn;
    DeepLinkService.instance.dispose();
    DeepLinkService.awaitAppReady().then((_) {
      ready++;
      if (queuedGame) navigator.currentState?.pushNamed('/board');
    });
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionManagerProvider.overrideWithValue(session),
          appDatabaseProvider.overrideWith((_) => throw StateError('no disk')),
          onboardingRepositoryProvider.overrideWithValue(onboarding),
          favoritePlayersProviderNew.overrideWith(_Favorites.new),
          groupBroadcastLocalStorage.overrideWith(
            (_, category) =>
                category == GroupEventCategory.current ? current : _Events(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          navigatorKey: navigator,
          builder: (context, child) {
            ResponsiveHelper.init(context);
            return child!;
          },
          home: const SplashScreen(),
          routes: {
            for (final route in [
              '/auth_screen',
              '/home_screen',
              '/onboarding',
              '/board',
            ])
              route: (_) => Scaffold(body: Text(route)),
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  for (final signedIn in [true, false]) {
    testWidgets(
      'current session wins if auth changes during onboarding read (initial=$signedIn)',
      (tester) async {
        onboarding.pending = Completer<bool>();
        await launch(tester, signedIn: signedIn);
        session.signedIn = !signedIn;
        onboarding.pending!.complete(true);
        await finish(tester);
        expect(
          find.text(signedIn ? '/auth_screen' : '/home_screen'),
          findsOneWidget,
        );
        expect(ready, 1);
      },
    );
  }

  testWidgets('cached install stays usable offline with a delayed cache read', (
    tester,
  ) async {
    current.offline = true;
    current.read = Completer<void>();
    await launch(tester);
    current.read!.complete();
    await finish(tester);
    expect(find.text('/home_screen'), findsOneWidget);
    expect(ready, 1);
  });

  testWidgets('a stalled cache read cannot freeze startup', (tester) async {
    current.read = Completer<void>();
    await launch(tester);
    await tester.pump(const Duration(seconds: 5));
    await finish(tester);
    expect(find.text('/home_screen'), findsOneWidget);
    current.read!.complete();
    await finish(tester);
    expect(ready, 1);
  });

  testWidgets('a disposed splash must not release a waiting destination', (
    tester,
  ) async {
    onboarding.pending = Completer<bool>();
    await launch(tester);
    await tester.pumpWidget(const SizedBox());
    onboarding.pending!.complete(true);
    await tester.pump();
    expect(ready, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a fresh install does not depend on a third-party DNS probe', (
    tester,
  ) async {
    current.cached = false;
    onboarding.seen = false;
    await launch(tester, signedIn: false);
    expect(find.text('/onboarding'), findsOneWidget);
    expect(current.refreshes, 1);
    expect(ready, 1);
  });

  testWidgets('offline first load keeps the game queued through Retry', (
    tester,
  ) async {
    current.cached = false;
    current.offline = true;
    await launch(tester, queuedGame: true);
    expect(find.text('Retry'), findsOneWidget);
    expect(ready, 0);
    expect(find.text('/board'), findsNothing);
    current.offline = false;
    await tester.tap(find.text('Retry'));
    await tester.pump(const Duration(milliseconds: 301));
    await finish(tester);
    expect(ready, 1);
    expect(find.text('/board'), findsOneWidget);
    expect(current.refreshes, 2);
    navigator.currentState!.pop();
    await finish(tester);
    expect(find.text('/home_screen'), findsOneWidget);
  });

  testWidgets('wrapped connection loss on a first request waits for Retry', (
    tester,
  ) async {
    current.cached = false;
    current.failure = GenericApiException(
      'ClientException with SocketException: Failed host lookup',
    );
    await launch(tester);
    expect(find.text('Retry'), findsOneWidget);
    expect(ready, 0);
  });

  testWidgets(
    'incomplete events response is left to the tab without blocking login',
    (tester) async {
      current.cached = false;
      current.failure = const FormatException('invalid fixture');
      await launch(tester, signedIn: false);
      expect(find.text('/auth_screen'), findsOneWidget);
      expect(ready, 1);
    },
  );

  testWidgets('a stalled first fetch reaches Retry without draining a tap', (
    tester,
  ) async {
    current.cached = false;
    current.fetch = Completer<void>();
    await launch(tester, signedIn: false);
    await tester.pump(const Duration(seconds: 15));
    await tester.pump();
    expect(find.text('Retry'), findsOneWidget);
    expect(ready, 0);
    current.fetch!.complete();
    await finish(tester);
    expect(ready, 0);
  });
}
