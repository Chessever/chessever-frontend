import 'dart:convert';

import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/guest_session_provider.dart';
import 'package:chessever2/repository/authentication/auth_repository.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/authentication/model/auth_state.dart';
import 'package:chessever2/repository/authentication/model/exceptions.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/migration/settings_migration_service.dart';
import 'package:chessever2/screens/home/widget/email_consent_sheet.dart';
import 'package:chessever2/screens/onboarding/onboarding_flow_screen.dart';
import 'package:chessever2/screens/onboarding/player_selection_screen.dart';
import 'package:chessever2/screens/players/providers/player_providers.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/onboarding_telemetry.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fixtures/screen_sizes.dart';

class _Country extends StateNotifier<AsyncValue<Country>>
    implements SelectedCountryNotifier {
  _Country() : super(AsyncData(CountryService().findByCode('US')!));

  @override
  String getCountryName(String code) => CountryService().findByCode(code)!.name;

  @override
  void selectCountry(String countryCode) {
    state = AsyncData(CountryService().findByCode(countryCode)!);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Players extends StateNotifier<AsyncValue<List<Map<String, dynamic>>>>
    implements PlayerPaginationNotifier {
  _Players({
    this.failFirstPage = false,
    List<Map<String, dynamic>> rows = const [],
  }) : super(AsyncData(rows));
  final bool failFirstPage;
  int loads = 0;
  final queries = <String>[];

  @override
  Future<void> initFirstPage() async {}

  @override
  Future<void> loadOnboardingPlayers(String countryCode) async {
    loads++;
    if (failFirstPage) {
      state = AsyncError(StateError('private failure'), StackTrace.current);
    }
  }

  @override
  Future<void> setCountry(String? countryCode) async {}

  @override
  Future<void> setSearchQuery(String query) async {
    queries.add(query);
    state = const AsyncData([]);
  }

  @override
  Future<void> fetchNextPage() async {}

  @override
  bool get isFetching => false;

  @override
  bool get hasMore => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Favorites extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => const [];
}

class _FailedGuest extends AuthController {
  @override
  Future<AppAuthState> build() async => const AppAuthState.unauthenticated();

  @override
  Future<AppUser> signInAnonymously() async =>
      throw StateError('private error');
}

class _Auth extends AuthController {
  _Auth(this.error);
  final Object error;

  @override
  Future<AppAuthState> build() async => const AppAuthState.unauthenticated();

  @override
  Future<AppUser> signInWithGoogle({bool allowAnonymousUpgrade = true}) async =>
      throw error;
}

class _GuestClock extends GuestSessionNotifier {
  @override
  Future<GuestSessionState> build() async => const GuestSessionState.unknown();

  @override
  Future<void> startGuestSession({DateTime? now}) async {}
}

class _NoMigration extends Fake implements SettingsMigrationService {
  @override
  Future<void> migrateSettingsToSupabase() async {}
}

void main() {
  final events = <TelemetryEvent>[];
  setUp(() {
    events.clear();
    Telemetry.debugReset();
    Telemetry.debugSink = events.add;
  });
  tearDown(Telemetry.debugReset);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-publishable-key',
      httpClient: MockClient(
        (_) async => throw StateError('unexpected network'),
      ),
    );
  });

  test('several taps on Not now create one guest', () async {
    final entry = SingleRun();
    var guests = 0;
    Future<void> enter() async {
      await Future<void>.delayed(Duration.zero);
      guests++;
    }

    await Future.wait([for (var i = 0; i < 4; i++) entry.run(enter)]);
    expect(guests, 1);

    await expectLater(
      entry.run(() async => throw StateError('offline')),
      throwsStateError,
    );
    await entry.run(enter);
    expect(guests, 2, reason: 'A failed try can be repeated.');
  });

  // CHESSEVER-2N2: Android can close the app inside Google's cleanup.
  test('a sign-out ends our own session before Google is asked', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final auth = Supabase.instance.client.auth;
    final ends = DateTime.now().add(const Duration(days: 1));
    await auth.recoverSession(
      jsonEncode({
        'access_token': 'token',
        'refresh_token': 'refresh',
        'token_type': 'bearer',
        'expires_in': 86400,
        'expires_at': ends.millisecondsSinceEpoch ~/ 1000,
        'user': {
          'id': 'reader',
          'aud': 'authenticated',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
          'created_at': '2026-01-01T00:00:00Z',
        },
      }),
    );
    expect(auth.currentSession, isNotNull);

    // Google has no client id here, so its cleanup fails and is logged.
    final signedInAtCleanup = <bool>[];
    final log = talker.stream.listen((line) {
      if (line.generateTextMessage().contains('Google sign out failed')) {
        signedInAtCleanup.add(auth.currentSession != null);
      }
    });
    addTearDown(log.cancel);
    final container = ProviderContainer(
      overrides: [
        settingsMigrationServiceProvider.overrideWithValue(_NoMigration()),
      ],
    );
    addTearDown(container.dispose);
    container.listen(authStateProvider, (_, _) {});
    await container.read(authStateProvider.future);
    await container.read(authStateProvider.notifier).signOut();

    await pumpEventQueue();
    expect(signedInAtCleanup, [false]);
  });

  test('oddly spelled names in the player picker have initials', () {
    expect(getPlayerInitials('Carlsen, Magnus'), 'MC');
    for (final name in [
      'Doig, , Alexander',
      'LI  ZHI',
      ', John',
      ',',
      'X',
      '',
    ]) {
      expect(getPlayerInitials(name), isNotEmpty, reason: name);
    }
  });

  testWidgets('failed guest sign-in routes to auth without a false success', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final legacy = <String>[];
    final subscription = AnalyticsService.instance.inAppEvents.listen(
      (e) => legacy.add(e.name),
    );
    addTearDown(subscription.cancel);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          countryDropdownProvider.overrideWith((ref) => _Country()),
          onboardingPlayerProvider.overrideWith((ref) => _Players()),
          favoritePlayersProviderNew.overrideWith(_Favorites.new),
          authStateProvider.overrideWith(_FailedGuest.new),
          guestSessionProvider.overrideWith(_GuestClock.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          builder: (_, child) => AdaptiveWindowScope(child: child!),
          home: const OnboardingFlowScreen(),
          routes: {
            '/auth_screen': (_) => const Scaffold(body: Text('Auth fallback')),
          },
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    tester
        .widget<PageView>(find.byType(PageView))
        .controller!
        .jumpToPage(OnboardingStep.account.index);
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Not now'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Not now'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Auth fallback'), findsOneWidget);
    expect(legacy, contains('Onboarding Started'));
    expect(legacy, isNot(contains('Onboarding Continued As Guest')));
    expect(legacy, isNot(contains('Onboarding Completed')));
    expect(
      events
          .singleWhere((e) => e.name == 'Onboarding Step Failed')
          .properties['reason'],
      'guestSignIn',
    );
    expect(events.toString(), isNot(contains('private error')));
  });

  for (final (cancelled, error) in [
    (true, const CancelledSignInException()),
    // What a guest's upgrade throws when Google's sheet is dismissed.
    (
      true,
      const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
    ),
    (false, StateError('private error')),
  ]) {
    testWidgets(
      '${cancelled ? 'cancelled' : 'failed'} Google sign-in keeps the reader on the account step',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              countryDropdownProvider.overrideWith((ref) => _Country()),
              onboardingPlayerProvider.overrideWith((ref) => _Players()),
              favoritePlayersProviderNew.overrideWith(_Favorites.new),
              authStateProvider.overrideWith(() => _Auth(error)),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              builder: (_, child) => AdaptiveWindowScope(child: child!),
              home: const OnboardingFlowScreen(),
              routes: {
                '/auth_screen': (_) => const Scaffold(body: Text('Auth')),
                '/home_screen': (_) => const Scaffold(body: Text('Home')),
              },
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        tester
            .widget<PageView>(find.byType(PageView))
            .controller!
            .jumpToPage(OnboardingStep.account.index);
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text('Continue with Google'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.text('Home'), findsNothing);
        expect(find.text('Auth'), findsNothing);
        expect(
          find.text('Could not sign in. Please try again.'),
          cancelled ? findsNothing : findsOneWidget,
        );
        expect(find.textContaining('private error'), findsNothing);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
      },
    );
  }

  for (final size in [const Size(375, 667), const Size(844, 390)]) {
    testWidgets('three picks and the keyboard leave the list room at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            countryDropdownProvider.overrideWith((ref) => _Country()),
            onboardingPlayerProvider.overrideWith((ref) => _Players()),
            favoritePlayersProviderNew.overrideWith(_Favorites.new),
            onboardingSelectedFideIdsProvider.overrideWith(
              (_) => {'1', '2', '3'},
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (_, child) => AdaptiveWindowScope(child: child!),
            home: const PlayerSelectionScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Premium removes the limit'), findsOneWidget);
      await tester.showKeyboard(find.byType(TextField));
      tester.view.viewInsets = FakeViewPadding(
        bottom: size.height > 400 ? 260 : 200,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Premium removes the limit'), findsNothing);
      expect(
        tester.getSize(find.byType(AnimatedSwitcher).first).height,
        greaterThan(size.height > 400 ? 120 : 30),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets(
    "the list keeps its loaded order: the reader's country first, then later pages",
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            countryDropdownProvider.overrideWith((ref) => _Country()),
            onboardingPlayerProvider.overrideWith(
              (ref) => _Players(
                rows: [
                  {
                    'fideId': '2016192',
                    'name': 'Nakamura, Hikaru',
                    'fed': 'USA',
                    'rating': 2792,
                  },
                  {
                    'fideId': '1503014',
                    'name': 'Carlsen, Magnus',
                    'fed': 'NOR',
                    'rating': 2804,
                  },
                  {
                    'fideId': '2020009',
                    'name': 'Caruana, Fabiano',
                    'fed': 'USA',
                    'rating': 2795,
                  },
                ],
              ),
            ),
            favoritePlayersProviderNew.overrideWith(_Favorites.new),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (_, child) => AdaptiveWindowScope(child: child!),
            home: const PlayerSelectionScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      double top(String name) =>
          tester.getTopLeft(find.textContaining(name)).dy;
      expect(top('Nakamura'), lessThan(top('Carlsen')));
      // From a later page: it must not push in above rows already on screen.
      expect(top('Carlsen'), lessThan(top('Caruana')));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('one initial load, safe retry and clear keep player progress', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final players = _Players(failFirstPage: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          countryDropdownProvider.overrideWith((ref) => _Country()),
          onboardingPlayerProvider.overrideWith((ref) => players),
          favoritePlayersProviderNew.overrideWith(_Favorites.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          builder: (_, child) => AdaptiveWindowScope(child: child!),
          home: const PlayerSelectionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlayerSelectionScreen)),
    );
    final selected = container.read(onboardingSelectedFideIdsProvider.notifier);
    selected.state = {'one', 'two'};
    await tester.pumpAndSettle();
    expect(players.loads, 1);
    expect(find.text('Could not load players.'), findsOneWidget);
    expect(find.text('2 of 3 selected'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(players.queries, ['']);
    expect(find.text('No players available yet.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'private search');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('No players found'), findsOneWidget);
    await tester.tap(find.text('Clear search'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(players.queries, ['', 'private search', '']);
    expect(selected.state, {'one', 'two'});
    selected.state = {'one', 'two', 'three'};
    await tester.pumpAndSettle();
    expect(find.text('3 of 3 selected'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    expect(
      events
          .singleWhere((e) => e.name == 'Onboarding Step Failed')
          .properties['reason'],
      'playerLoad',
    );
    final retry = events.singleWhere(
      (e) => e.name == 'Onboarding Players Retried',
    );
    expect(retry.properties['selected_count'], 2);
    expect(retry.properties['reason'], 'load_error');
    expect(events.toString(), isNot(contains('private')));
  });

  testWidgets('a double tap on Continue goes one step on', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          countryDropdownProvider.overrideWith((ref) => _Country()),
          onboardingPlayerProvider.overrideWith((ref) => _Players()),
          favoritePlayersProviderNew.overrideWith(_Favorites.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          builder: (_, child) => AdaptiveWindowScope(child: child!),
          home: const OnboardingFlowScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
    for (final (step, button, frame) in [
      // The quicker the pair, the likelier no frame falls between.
      (0, 'Get started', false),
      (1, 'Continue', true),
    ]) {
      final at = tester.getCenter(find.text(button).hitTestable());
      await tester.tapAt(at);
      if (frame) await tester.pump(const Duration(milliseconds: 80));
      // Stopped the page on its way, and it fell back.
      await tester.tapAt(at);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(pages.page, closeTo(step + 1, .001), reason: button);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  for (final light in [false]) {
    testWidgets(
      '${light ? 'light' : 'dark'} actual onboarding retains the current step in every Duo state and transition',
      (tester) async {
        addTearDown(tester.view.reset);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        for (final start in duoWindowCases) {
          events.clear();
          applyDuoWindow(tester, start);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                countryDropdownProvider.overrideWith((ref) => _Country()),
                onboardingPlayerProvider.overrideWith((ref) => _Players()),
                favoritePlayersProviderNew.overrideWith(_Favorites.new),
              ],
              child: MaterialApp(
                theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
                builder: (_, child) => AdaptiveWindowScope(child: child!),
                home: const OnboardingFlowScreen(),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 1200));
          final pageView = tester.widget<PageView>(find.byType(PageView));
          final controller = pageView.controller!;
          final route = ModalRoute.of(
            tester.element(find.byType(OnboardingFlowScreen)),
          );
          final container = ProviderScope.containerOf(
            tester.element(find.byType(OnboardingFlowScreen)),
          );
          container.read(countryDropdownProvider.notifier).selectCountry('JP');
          container.read(onboardingSelectedFideIdsProvider.notifier).state = {
            '1503014',
          };
          for (var page = 0; page < OnboardingStep.values.length; page++) {
            tester.view.viewInsets = const FakeViewPadding();
            controller.jumpToPage(page);
            await tester.pump(const Duration(milliseconds: 1200));
            if (page == 2) {
              await tester.enterText(find.byType(TextField), 'Carlsen');
              tester.view.viewInsets = const FakeViewPadding(bottom: 300);
              await tester.pump(const Duration(milliseconds: 500));
            }
            for (final end in duoWindowCases) {
              applyDuoWindow(tester, start);
              await tester.pump();
              applyDuoWindow(tester, end, mirrorInsets: true);
              await tester.pump(const Duration(milliseconds: 1200));
              expect(
                tester.takeException(),
                isNull,
                reason: 'step $page: ${start.name} to ${end.name}',
              );
              expect(controller.page, closeTo(page, .001));
              expect(
                ModalRoute.of(
                  tester.element(find.byType(OnboardingFlowScreen)),
                ),
                same(route),
              );
              expect(
                container
                    .read(countryDropdownProvider)
                    .requireValue
                    .countryCode,
                'JP',
              );
              expect(container.read(onboardingSelectedFideIdsProvider), {
                '1503014',
              });
              if (page == 2) {
                expect(find.text('Carlsen'), findsOneWidget);
                expect(container.read(playerSearchQueryProvider), 'Carlsen');
              }
              final action = find.text(switch (page) {
                0 => 'Get started',
                4 => 'Yes, send them',
                5 => 'Continue with Google',
                _ => 'Continue',
              });
              // Each page uses its own vertical scroll surface. EnsureVisible
              // proves its existing action can be reached in short landscapes.
              final actionElement = tester.element(action.last);
              final vertical = Scrollable.maybeOf(
                actionElement,
                axis: Axis.vertical,
              );
              if (vertical != null) {
                await vertical.position.ensureVisible(
                  actionElement.findRenderObject()!,
                  alignment: .5,
                );
              }
              await tester.pump(const Duration(milliseconds: 500));
              expect(
                action.hitTestable(),
                findsOneWidget,
                reason: 'step $page: ${end.name} action',
              );
              expect(controller.page, closeTo(page, .001));
              expect(tester.takeException(), isNull);
            }
          }
          expect(
            events
                .where((e) => e.name == 'Onboarding Step Viewed')
                .map((e) => e.properties['step']),
            [for (final step in OnboardingStep.values) step.name],
          );
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        }
      },
    );
  }

  testWidgets(
    'EmailConsentScreen keeps the sample email and actions on every device and orientation',
    (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;

      final cases = <(String, Size, EdgeInsets)>[
        ('duo_folded', const Size(466, 678), const EdgeInsets.only(right: 80)),
        ('se_portrait', const Size(375, 667), const EdgeInsets.only(top: 20)),
        (
          'budget_android',
          const Size(360, 640),
          const EdgeInsets.only(top: 24),
        ),
        (
          'phone_portrait',
          const Size(393, 852),
          const EdgeInsets.only(top: 59, bottom: 34),
        ),
        (
          'phone_landscape',
          const Size(852, 393),
          const EdgeInsets.only(left: 59, right: 59, bottom: 21),
        ),
        ('se_landscape', const Size(667, 375), EdgeInsets.zero),
        (
          'duo_unfolded_landscape',
          const Size(951, 669),
          const EdgeInsets.only(right: 80),
        ),
        (
          'ipad_landscape',
          const Size(1180, 820),
          const EdgeInsets.only(top: 24, bottom: 20),
        ),
      ];

      for (final (name, size, inset) in cases) {
        tester.view
          ..physicalSize = size
          ..viewPadding = FakeViewPadding(
            left: inset.left,
            top: inset.top,
            right: inset.right,
            bottom: inset.bottom,
          )
          ..padding = FakeViewPadding(
            left: inset.left,
            top: inset.top,
            right: inset.right,
            bottom: inset.bottom,
          );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              builder: (_, child) => AdaptiveWindowScope(child: child!),
              home: const EmailConsentScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(tester.takeException(), isNull, reason: name);

        final sample = find.text(
          'Sindarov knocks out Firouzja, Carlsen edges Abdusattorov',
        );
        expect(sample, findsOneWidget, reason: '$name sample email missing');
        final sampleSize = tester.getSize(sample);
        expect(sampleSize.width, greaterThan(0), reason: '$name sample width');
        expect(
          sampleSize.height,
          greaterThan(0),
          reason: '$name sample height',
        );

        for (final label in ['Yes, send them', 'No thanks']) {
          final button = find.text(label);
          expect(button, findsOneWidget, reason: '$name button $label');
          final element = tester.element(button);
          final vertical = Scrollable.maybeOf(element, axis: Axis.vertical);
          if (vertical != null) {
            await vertical.position.ensureVisible(
              element.findRenderObject()!,
              alignment: 0.5,
            );
            await tester.pump(const Duration(milliseconds: 200));
          }
          expect(
            button.hitTestable(),
            findsOneWidget,
            reason: '$name button $label hit-testable',
          );
        }
        expect(tester.takeException(), isNull, reason: '$name post-scroll');
      }
    },
  );
}
