import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/local_storage/sesions_manager/session_manager.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/splash/splash_screen.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Session implements SessionManager {
  @override
  Future<bool> isLoggedIn() async => true;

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

class _Events implements GroupBroadcastRepository {
  Object? error;
  int calls = 0;

  @override
  Future<List<GroupBroadcast>> getCurrentGroupBroadcasts({
    int? limit,
    int? offset,
    String orderBy = 'max_avg_elo',
    bool ascending = false,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
  }) async {
    calls++;
    if (error case final error?) throw error;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Not in this test: ${invocation.memberName}');
}

/// A reader who starts on Events with no saved list: the one launch that
/// waits for the network.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      defaultBottomTabPrefsKey: BottomNavBarItem.tournaments.name,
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

  Future<void> launch(WidgetTester tester, _Events events) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionManagerProvider.overrideWithValue(_Session()),
          onboardingRepositoryProvider.overrideWithValue(_Onboarding()),
          appDatabaseProvider.overrideWithValue(_NoDatabase()),
          groupBroadcastRepositoryProvider.overrideWithValue(events),
        ],
        child: MaterialApp(
          builder: (context, child) {
            ResponsiveHelper.init(context);
            return child!;
          },
          routes: {
            '/': (_) => const SplashScreen(),
            '/home_screen': (_) => const Text('home'),
            '/auth_screen': (_) => const Text('auth'),
          },
        ),
      ),
    );
    await _settle(tester);
  }

  testWidgets('offline shows No internet with Retry, which then opens Home', (
    tester,
  ) async {
    // What BaseRepository throws for a SocketException.
    final events = _Events()..error = NetworkException('No internet connection');
    await launch(tester, events);
    expect(find.textContaining('No internet connection'), findsOneWidget);
    expect(find.text('home'), findsNothing);

    events.error = null;
    await tester.tap(find.text('Retry'));
    await _settle(tester);
    expect(find.text('home'), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('a failing server still opens the app', (tester) async {
    await launch(tester, _Events()..error = GenericApiException('503'));
    expect(find.text('home'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    await _leave(tester);
  });
}

/// The splash logo keeps animating, so pumpAndSettle would not end.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Runs out the splash's delayed warm-ups.
Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 30));
}
