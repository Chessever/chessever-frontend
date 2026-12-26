// A signed-in user whose local database was lost looks new to the app:
// onboarding is unseen and no local flag is set. Neither the sign-in sync nor
// finishing onboarding may delete that user's starred events on the server.
import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/authentication/auth_repository.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/authentication/model/auth_state.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/onboarding/player_selection_screen.dart'
    show markOnboardingComplete;
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/auth_state_listener.dart';
import 'package:chessever2/widgets/phone_update_route_observer.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite/sqflite.dart' show SqflitePlugin;
import 'package:supabase_flutter/supabase_flutter.dart'
    hide AuthState, AuthException;

const _userId = '11111111-1111-4111-8111-111111111111';

final _user = AppUser(
  id: _userId,
  createdAt: DateTime.utc(2025, 9, 30),
  isAnonymous: false,
);

/// The stored session of a signed-in member, held in memory only.
String _session() {
  final expiry = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 24 * 3600;
  String encode(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return jsonEncode({
    'access_token':
        '${encode({'alg': 'none', 'typ': 'JWT'})}.'
        '${encode({'sub': _userId, 'exp': expiry})}.LOCAL-FIXTURE',
    'refresh_token': 'LOCAL-FIXTURE-REFRESH',
    'token_type': 'bearer',
    'expires_in': 24 * 3600,
    'expires_at': expiry,
    'user': const User(
      id: _userId,
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2025-09-30T00:00:00Z',
    ).toJson(),
  });
}

class _Auth extends AuthController {
  @override
  Future<AppAuthState> build() async => const AppAuthState.loading();

  void signIn() => state = AsyncData(AppAuthState.authenticated(_user));
}

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription() : super(SubscriptionState(isSubscribed: false));

  @override
  Future<void> syncAndRefresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A database just created after the old one was lost: every read is empty.
Future<Object?> _emptyDatabase(MethodCall call) async => switch (call.method) {
  'getDatabasesPath' => '/test-lost-database',
  'openDatabase' => <String, Object>{'id': 1},
  'query'
      when ((call.arguments as Map)['sql'] as String).contains(
        'user_version',
      ) =>
    <Map<String, Object>>[
      {'user_version': 1},
    ],
  'query' => <Map<String, Object>>[],
  'insert' => 1,
  _ => null,
};

void main() {
  final requests = <String>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.tekartik.sqflite'),
          _emptyDatabase,
        );
    SqflitePlugin.registerWith();
    await AppDatabase.instance.database;
    SharedPreferences.setMockInitialValues({});
    await SharedPreferencesService.instance.initialize();
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'LOCAL-FIXTURE-ANON-KEY',
      // No app_links listener: the plugin is absent here, and its late error
      // would fail whichever test is running.
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
      httpClient: MockClient((request) async {
        requests.add('${request.method} ${request.url.pathSegments.last}');
        final starred = request.url.path.endsWith('/user_favorite_events');
        return http.Response(
          starred && request.method == 'GET'
              ? jsonEncode([
                  {
                    'id': 'row-1',
                    'user_id': _userId,
                    'event_id': 'event-1',
                    'event_name': 'Tata Steel',
                    'metadata': <String, Object>{},
                    'created_at': '2026-01-01T00:00:00Z',
                    'updated_at': '2026-01-01T00:00:00Z',
                  },
                ])
              : '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await Supabase.instance.client.auth.setInitialSession(_session());
  });

  setUp(() async {
    requests.clear();
    // No local flag survives, in either test.
    await (await SharedPreferences.getInstance()).clear();
  });

  Iterable<String> deletes() => requests.where((r) => r.startsWith('DELETE'));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('finishing onboarding again keeps the starred events', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          routes: {'/home_screen': (_) => const Text('home')},
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(markOnboardingComplete(context)),
              child: const Text('finish'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('finish'));
    await settle(tester);
    expect(find.text('home'), findsOneWidget);
    expect(deletes(), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('the sign-in sync keeps the starred events', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final routes = PhoneUpdateRouteObserver();
    late WidgetRef appRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_Auth.new),
          subscriptionProvider.overrideWith((ref) => _Subscription()),
        ],
        child: Consumer(
          builder: (_, ref, child) {
            appRef = ref;
            return child!;
          },
          child: AuthStateListener(
            navigatorKey: navigatorKey,
            routes: routes,
            child: MaterialApp(
              navigatorKey: navigatorKey,
              navigatorObservers: [routes],
              home: const Text('home'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    (appRef.read(authStateProvider.notifier) as _Auth).signIn();
    await settle(tester);
    // The sync ran past where the delete was: its next step left its mark.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('favorites_migration_complete_v4_$_userId'), isTrue);
    expect(deletes(), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  // Sentry CHESSEVER-2E6: the popup closed through the card that asked, so
  // its buttons did nothing once the list had dropped that card.
  testWidgets('the alerts question answers after its card has left the list, '
      'and never closes the page behind it', (tester) async {
    final listed = ValueNotifier(true);
    addTearDown(listed.dispose);
    bool? answer;
    late BuildContext card;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('first page')),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (context) {
          ResponsiveHelper.init(context);
          return ValueListenableBuilder(
            valueListenable: listed,
            builder: (_, shown, _) => Column(
              children: [
                const Text('events'),
                if (shown)
                  Builder(
                    builder: (context) {
                      card = context;
                      return const Text('card');
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    askStarNotifications(
      card,
      subject: StarNotificationSubject.event,
    ).then((wanted) => answer = wanted);
    await tester.pumpAndSettle();
    listed.value = false;
    await tester.pumpAndSettle();
    expect(find.text('card'), findsNothing);

    // Twice before the next frame, as an impatient reader does.
    await tester.tap(find.text('Notify me'));
    await tester.tap(find.text('Notify me'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(answer, isTrue);
    expect(find.text('Notify me'), findsNothing);
    expect(find.text('events'), findsOneWidget);
  });
}
