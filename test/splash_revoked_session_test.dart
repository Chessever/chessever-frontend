import 'dart:async';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/local_storage/sesions_manager/session_manager.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/splash/splash_screen_provider.dart';
import 'package:chessever2/utils/chessground_image_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Session implements SessionManager {
  bool loggedIn = true;
  int reads = 0;

  @override
  Future<bool> isLoggedIn() async {
    reads++;
    return loggedIn;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Onboarding implements OnboardingRepository {
  @override
  Future<bool> hasSeenOnboarding({String? userId}) async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoDatabase implements AppDatabase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('No database in this test');
}

/// The splash reads the session, then waits for the piece images. A refresh
/// token rejected during that wait signs the user out under the splash.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      // Not Today, whose feed the splash would prefetch, nor Events, whose
      // list it would wait for.
      defaultBottomTabPrefsKey: BottomNavBarItem.profile.name,
    });
    await SharedPreferencesService.instance.ensureInitialized();
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(
        (_) async => throw StateError('No network in tests'),
      ),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
  tearDown(() => ChessgroundPieceImageCache.startupPreload = Future.value());

  Future<void> start(
    WidgetTester tester,
    _Session session, {
    required void Function() duringPreload,
  }) async {
    final preload = Completer<void>();
    ChessgroundPieceImageCache.startupPreload = preload.future;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionManagerProvider.overrideWithValue(session),
          onboardingRepositoryProvider.overrideWithValue(_Onboarding()),
          appDatabaseProvider.overrideWithValue(_NoDatabase()),
        ],
        child: MaterialApp(
          routes: {
            '/': (_) => Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => ref
                    .read(splashScreenProvider)
                    .runAuthenticationPreProcessor(context),
                child: const Text('splash'),
              ),
            ),
            '/home_screen': (_) => const Text('home'),
            '/auth_screen': (_) => const Text('auth'),
          },
        ),
      ),
    );
    await tester.tap(find.text('splash'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.reads, 1);
    expect(find.text('splash'), findsOneWidget, reason: 'waiting for pieces');
    duringPreload();
    preload.complete();
    await tester.pumpAndSettle();
  }

  testWidgets('a session revoked during the splash opens Sign In, not Home', (
    tester,
  ) async {
    final session = _Session();
    await start(
      tester,
      session,
      duringPreload: () => session.loggedIn = false,
    );
    expect(find.text('home'), findsNothing);
    expect(find.text('auth'), findsOneWidget);
  });

  testWidgets('a session that holds opens Home', (tester) async {
    await start(tester, _Session(), duringPreload: () {});
    expect(find.text('home'), findsOneWidget);
    expect(find.text('auth'), findsNothing);
  });
}
