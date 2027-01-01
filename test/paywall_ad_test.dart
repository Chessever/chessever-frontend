// One paywall sells Premium and, where ten minutes help, offers an ad for them.
import 'dart:async';
import 'dart:convert';

import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/second_tap_guard.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:purchases_flutter/purchases_flutter.dart' hide LogLevel;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _watch = 'Watch an ad for 10 free minutes';

/// What the store knows of the reader.
Map<String, Object?> _customer({required bool premium}) {
  const now = '2026-12-01T00:00:00Z';
  final entitlements = <String, Object?>{
    if (premium)
      RevenueCatService.premiumEntitlement: {
        'identifier': RevenueCatService.premiumEntitlement,
        'isActive': true,
        'willRenew': true,
        'latestPurchaseDate': now,
        'originalPurchaseDate': now,
        'productIdentifier': 'chessever_monthly',
        'isSandbox': false,
      },
  };
  return {
    'entitlements': {'all': entitlements, 'active': entitlements},
    'allPurchaseDates': <String, Object?>{},
    'activeSubscriptions': <String>[],
    'allPurchasedProductIdentifiers': <String>[],
    'nonSubscriptionTransactions': <Object?>[],
    'firstSeen': now,
    'originalAppUserId': 'ad-reader',
    'allExpirationDates': <String, Object?>{},
    'requestDate': now,
  };
}

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription()
    : super(
        SubscriptionState(
          isSubscribed: false,
          isLoading: false,
          products: [
            for (final (type, price) in [
              (PackageType.annual, 119.99),
              (PackageType.monthly, 11.99),
            ])
              Package(
                type.name,
                type,
                StoreProduct(type.name, '', '', price, '\$$price', 'USD'),
                const PresentedOfferingContext('default', null, null),
              ),
          ],
        ),
      );

  int purchases = 0;

  void reading(bool now) => state = state.copyWith(isLoading: now);

  @override
  Future<PurchaseAttemptResult> purchaseSubscription(Package package) async {
    purchases++;
    return PurchaseAttemptResult.cancelled();
  }

  @override
  Future<void> loadProducts({bool force = false}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An ad whose end the test decides.
class _Reward extends RewardedAccessNotifier {
  Completer<bool>? ad;
  int attempts = 0;

  @override
  Future<bool> unlock(BuildContext context) {
    attempts++;
    return (ad = Completer<bool>()).future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Whether the store says the reader has Premium.
  var premium = false;
  late _Subscription subscription;
  late _Reward reward;
  bool? answer;
  var allowRewarded = true;
  PremiumResume? onEntitled;

  /// Holds the server's answer about Premium back.
  Completer<void>? held;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'LOCAL-FIXTURE-ANON-KEY',
      httpClient: MockClient((request) async {
        await held?.future;
        return http.Response(
          jsonEncode({'is_premium': false, 'status': 'none'}),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
    await Supabase.instance.client.auth.recoverSession(
      jsonEncode(
        Session(
          accessToken: 'LOCAL-FIXTURE-TOKEN',
          refreshToken: 'LOCAL-FIXTURE-REFRESH',
          tokenType: 'bearer',
          expiresIn: 3600,
          user: const User(
            id: 'ad-reader',
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-12-01T00:00:00Z',
            isAnonymous: false,
          ),
        ).toJson(),
      ),
    );
    RevenueCatService().markSdkReady();
  });

  setUp(() {
    premium = false;
    answer = null;
    allowRewarded = true;
    onEntitled = null;
    held = null;
    debugResetPaywall();
  });

  /// Lets the store and the backend answer, one after the other.
  Future<void> answers(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
  }

  /// Off the test's clock from the tap on: RevenueCatService queues its reads,
  /// and a read begun on one test's clock would hold up the next test.
  Future<void> buy(WidgetTester tester) async {
    await tester.runAsync(() => tester.tap(find.text('Get Premium')));
    await answers(tester);
  }

  /// A tap in [WidgetTester.runAsync] starts [SecondTapGuard]'s wait for a
  /// second one on the real clock: over before the next test taps there too.
  Future<void> forgetTap(WidgetTester tester) => tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 450)),
  );

  /// Taps that reached the page behind the paywall's cross.
  var behind = 0;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('purchases_flutter'),
      (call) async => switch (call.method) {
        'getAppUserID' => 'ad-reader',
        'getCustomerInfo' => _customer(premium: premium),
        _ => null,
      },
    );
    subscription = _Subscription();
    reward = _Reward();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rewardedAdsAvailableProvider.overrideWithValue(true),
          subscriptionProvider.overrideWith((ref) => subscription),
          rewardedAccessProvider.overrideWith((ref) => reward),
        ],
        child: MaterialApp(
          navigatorObservers: [SecondTapGuard.observer],
          builder: (context, child) {
            ResponsiveHelper.init(context);
            return SecondTapGuard(child: child!);
          },
          home: Builder(
            builder: (context) => Scaffold(
              floatingActionButtonLocation:
                  FloatingActionButtonLocation.miniEndTop,
              floatingActionButton: SizedBox(
                width: 200,
                height: 200,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => behind++,
                ),
              ),
              body: TextButton(
                onPressed: () async => answer = await showPremiumPaywallSheet(
                  context: context,
                  allowRewarded: allowRewarded,
                  onEntitled: onEntitled,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  testWidgets('a locked feature opens one page with both ways in', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(PremiumPaywallView), findsOneWidget);
    expect(find.text('Get Premium').hitTestable(), findsOneWidget);
    expect(find.text(_watch).hitTestable(), findsOneWidget);
    // Leaving unlocks nothing.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(answer, isFalse);
    expect(reward.attempts, 0);
  });

  testWidgets('a double tap neither closes the paywall it opened nor reaches '
      'the page behind the one it closed', (tester) async {
    Future<void> twice(Offset at) async {
      await tester.tapAt(at);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
    }

    await open(tester);
    final close = tester.getCenter(find.byIcon(Icons.close));
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump(const Duration(seconds: 1));

    await twice(tester.getCenter(find.text('Open')));
    expect(find.byType(PremiumPaywallView), findsOneWidget);

    behind = 0;
    await twice(close);
    expect(find.byType(PremiumPaywallView), findsNothing);
    expect(behind, 0);
    // The page is not asleep.
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(close);
    expect(behind, 1);
  });

  testWidgets('a finished ad closes the paywall and lets the reader in', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text(_watch));
    await tester.pump();
    expect(find.text('Loading ad…'), findsOneWidget);
    // Nothing else answers while the ad runs.
    await tester.tap(find.text('Get Premium'));
    await tester.tap(find.byIcon(Icons.close));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PremiumPaywallView), findsOneWidget);
    expect(subscription.purchases, 0);
    reward.ad!.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(PremiumPaywallView), findsNothing);
    expect(answer, isTrue);
  });

  testWidgets('an ad closed early or not loaded says so on the paywall', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text(_watch));
    await tester.pump();
    reward.ad!.complete(false);
    await tester.pumpAndSettle();
    expect(
      find.text('Complete the ad to unlock 10 minutes of Premium.'),
      findsOneWidget,
    );
    await tester.tap(find.text(_watch));
    await tester.pump();
    reward.ad!.completeError(StateError('no ad'));
    await tester.pumpAndSettle();
    expect(
      find.text('The ad is unavailable. Please try again later.').hitTestable(),
      findsOneWidget,
    );
    expect(answer, isNull);
    expect(reward.attempts, 2);
  });

  testWidgets('Get Premium never sells the plan a subscriber already has', (
    tester,
  ) async {
    premium = true;
    await open(tester);
    await buy(tester);
    expect(subscription.purchases, 0);
    expect(answer, isTrue);
  });

  testWidgets('Get Premium asks the store once for a free reader', (
    tester,
  ) async {
    await open(tester);
    await buy(tester);
    expect(subscription.purchases, 1);
    // Canceled in the store: the paywall stays, and so does the ad.
    expect(find.text(_watch).hitTestable(), findsOneWidget);
    expect(answer, isNull);

    // What is kept for good is not offered for an ad.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(answer, isFalse);
    allowRewarded = false;
    await tester.runAsync(() => tester.tap(find.text('Open')));
    await answers(tester);
    expect(find.byType(PremiumPaywallView), findsOneWidget);
    expect(find.text(_watch), findsNothing);
    await forgetTap(tester);
  });

  for (final known in [true, false]) {
    testWidgets('without an ad one paywall opens for a double tap'
        '${known ? ', at once' : ''}', (tester) async {
      await open(tester);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      allowRewarded = false;
      held = Completer<void>();
      subscription.reading(!known);
      await tester.runAsync(() async {
        await tester.tap(find.text('Open'));
        await tester.tap(find.text('Open'), warnIfMissed: false);
      });
      await tester.pumpAndSettle();
      expect(
        find.byType(PremiumPaywallView),
        known ? findsOneWidget : findsNothing,
      );

      held!.complete();
      subscription.reading(false);
      await answers(tester);
      for (var i = 0; i < 20 && !tester.any(find.byType(PremiumPaywallView)); i++) {
        await answers(tester);
      }
      expect(find.byType(PremiumPaywallView), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(PremiumPaywallView), findsNothing);
      expect(answer, isFalse);
      await forgetTap(tester);
    });
  }

  testWidgets('a subscriber the app does not know yet is let in', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    allowRewarded = false;
    premium = true;
    await tester.runAsync(() => tester.tap(find.text('Open')));
    await answers(tester);
    expect(find.byType(PremiumPaywallView), findsNothing);
    expect(answer, isTrue);
    expect(subscription.purchases, 0);
    await forgetTap(tester);
  });

  testWidgets('a link that closes the paywall can open its own', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(PremiumPaywallView), findsOneWidget);
    // What a link to a locked place does: it clears the pages over Home and
    // asks for Premium, all at once.
    final page = tester.element(find.text('Open', skipOffstage: false));
    Navigator.of(page).popUntil((route) => route.isFirst);
    unawaited(showPremiumPaywallSheet(context: page));
    await tester.pumpAndSettle();
    expect(find.byType(PremiumPaywallView), findsOneWidget);

    // The closed one leaves the new one's mark alone: still one at a time.
    unawaited(showPremiumPaywallSheet(context: page));
    await tester.pumpAndSettle();
    expect(find.byType(PremiumPaywallView), findsOneWidget);
  });

  testWidgets('a link over a guest\'s sign-in sheet opens its own', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    allowRewarded = false;
    final auth = Supabase.instance.client.auth;
    final session = auth.currentSession!;
    Session of({required bool guest}) => Session(
      accessToken: session.accessToken,
      refreshToken: session.refreshToken,
      tokenType: session.tokenType,
      expiresIn: 3600,
      user: User(
        id: 'ad-reader',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-12-01T00:00:00Z',
        isAnonymous: guest,
      ),
    );
    await tester.runAsync(
      () => auth.recoverSession(jsonEncode(of(guest: true).toJson())),
    );
    addTearDown(
      () => auth.recoverSession(jsonEncode(of(guest: false).toJson())),
    );
    final signIn = find.text('Sign in to get Premium');
    final page = tester.element(find.text('Open'));
    unawaited(showPremiumPaywallSheet(context: page, allowRewarded: false));
    await tester.pumpAndSettle();
    expect(signIn, findsOneWidget);

    Navigator.of(page).popUntil((route) => route.isFirst);
    unawaited(showPremiumPaywallSheet(context: page, allowRewarded: false));
    await tester.pumpAndSettle();
    expect(signIn, findsOneWidget);
  });

  testWidgets('a page opened after an ad can ask for Premium again', (
    tester,
  ) async {
    onEntitled = () => Completer<void>().future;
    await open(tester);
    await tester.tap(find.text(_watch));
    await tester.pump();
    reward.ad!.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(PremiumPaywallView), findsNothing);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(PremiumPaywallView), findsOneWidget);
  });
}
