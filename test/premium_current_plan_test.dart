// A subscriber's own plan is marked and never buyable again; other plans are
// switches only where the store that bills the subscription can change it.
import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/free_trial.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/services/store_ratings.dart';
import 'package:chessever2/widgets/paywall/manage_subscription_sheet.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart'
    show initialPaywallPlan, subscribedInApp;
import 'package:chessever2/widgets/paywall/premium_paywall_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import 'support/offline_premium_fakes.dart';

Package package(PackageType type, String id, double price, String label) =>
    Package(
      type.name,
      type,
      StoreProduct(id, '', '', price, label, 'USD'),
      const PresentedOfferingContext('default', null, null),
    );

final monthly = package(
  PackageType.monthly,
  'rc_chessever_monthly',
  11.99,
  r'$11.99',
);
final annual = package(
  PackageType.annual,
  'rc_chessever_annual',
  119.99,
  r'$119.99',
);

EntitlementInfo entitlement({
  required String productId,
  Store store = Store.appStore,
  String? expiresAt,
  String? basePlan,
  bool willRenew = true,
  String? billingIssueAt,
}) {
  final now = DateTime.now().toUtc().toIso8601String();
  return EntitlementInfo(
    RevenueCatService.premiumEntitlement,
    true,
    willRenew,
    now,
    now,
    productId,
    false,
    store: store,
    expirationDate: expiresAt,
    productPlanIdentifier: basePlan,
    billingIssueDetectedAt: billingIssueAt,
  );
}

CustomerInfo customerInfoWith(EntitlementInfo entitlement) {
  final now = DateTime.now().toUtc().toIso8601String();
  final entitlements = {RevenueCatService.premiumEntitlement: entitlement};
  return CustomerInfo(
    EntitlementInfos(entitlements, entitlements),
    const {},
    [entitlement.productIdentifier],
    [entitlement.productIdentifier],
    const [],
    now,
    'reader',
    const {},
    now,
  );
}

void main() {
  final renews = DateTime(2027, 1, 12, 12);

  group('resolveCurrentPlan', () {
    test('App Store monthly on an iPhone is a switchable monthly plan', () {
      final plan = resolveCurrentPlan(
        isSubscribed: true,
        plan: planFromEntitlement(
          entitlement(
            productId: 'rc_chessever_monthly',
            expiresAt: renews.toIso8601String(),
          ),
        ),
        products: [monthly, annual],
        deviceStore: PlanStore.appStore,
        expiresAt: renews,
      )!;
      expect(plan.period, PlanPeriod.monthly);
      expect(plan.store, PlanStore.appStore);
      expect(plan.isSameStore, isTrue);
      expect(plan.canSwitch, isTrue);
      expect(plan.isPackage(monthly), isTrue);
      expect(plan.isPackage(annual), isFalse);
      expect(plan.renewalLine, 'Renews Jan 12, 2027');
    });

    test('a Google Play base plan is read from the subscription:base id', () {
      final playAnnual = package(
        PackageType.annual,
        'premium:annual-base',
        119.99,
        r'$119.99',
      );
      final playMonthly = package(
        PackageType.monthly,
        'premium:monthly-base',
        11.99,
        r'$11.99',
      );
      final plan = resolveCurrentPlan(
        isSubscribed: true,
        plan: planFromEntitlement(
          entitlement(
            productId: 'premium',
            basePlan: 'annual-base',
            store: Store.playStore,
            expiresAt: renews.toIso8601String(),
          ),
        ),
        products: [playMonthly, playAnnual],
        deviceStore: PlanStore.playStore,
      )!;
      expect(plan.period, PlanPeriod.annual);
      expect(plan.canSwitch, isTrue);
      // Play replaces the subscription, not one of its base plans.
      expect(playSubscriptionId('premium:annual-base'), 'premium');
    });

    test('a web (Stripe) subscriber on an iPhone cannot buy here', () {
      final backend = BackendEntitlementSnapshot.fromJson({
        'is_premium': true,
        'provider': 'stripe',
        'interval': 'year',
        'product_id': 'prod_web_tier1',
        'cancel_at': renews.toUtc().toIso8601String(),
        'expires_at': renews.toUtc().toIso8601String(),
      });
      final plan = resolveCurrentPlan(
        isSubscribed: true,
        plan: planFromBackend(backend),
        products: [monthly, annual],
        deviceStore: PlanStore.appStore,
        expiresAt: backend.expiresAt,
      )!;
      expect(plan.store, PlanStore.web);
      expect(plan.period, PlanPeriod.annual);
      expect(plan.isSameStore, isFalse);
      expect(plan.canSwitch, isFalse);
      expect(plan.viaLabel, 'Subscribed via web');
      expect(plan.renewalLine, 'Ends Jan 12, 2027');
    });

    test('an App Store subscriber on Android is cross-store', () {
      final plan = resolveCurrentPlan(
        isSubscribed: true,
        plan: planFromEntitlement(
          entitlement(productId: 'rc_chessever_annual', expiresAt: '2027-01'),
        ),
        products: const [],
        deviceStore: PlanStore.playStore,
      )!;
      expect(plan.period, PlanPeriod.annual);
      expect(plan.canSwitch, isFalse);
      expect(plan.viaLabel, 'Subscribed via App Store');
    });

    test('a non-expiring entitlement is Lifetime, from either source', () {
      final local = resolveCurrentPlan(
        isSubscribed: true,
        plan: planFromEntitlement(
          entitlement(
            productId: 'rc_promo_premium_lifetime',
            store: Store.promotional,
          ),
        ),
        products: [monthly, annual],
        deviceStore: PlanStore.appStore,
      )!;
      expect(local.isLifetime, isTrue);
      expect(local.canSwitch, isFalse);
      expect(local.renewalLine, isNull);

      final backend = resolveCurrentPlan(
        isSubscribed: true,
        plan: planFromBackend(
          BackendEntitlementSnapshot.fromJson({
            'is_premium': true,
            'provider': 'apple',
            'interval': 'lifetime',
            'product_id': 'chessever_lifetime',
            'expires_at': '2099-01-01T00:00:00Z',
          }),
        ),
        products: const [],
        deviceStore: PlanStore.appStore,
      )!;
      expect(backend.isLifetime, isTrue);
    });

    test('no Premium, including a rewarded-ad grant, has no current plan', () {
      // A rewarded grant lives on rewardedAccessProvider, never on
      // SubscriptionState.isSubscribed, so its reader keeps buyable plans.
      expect(
        resolveCurrentPlan(
          isSubscribed: false,
          plan: null,
          products: [monthly, annual],
          deviceStore: PlanStore.appStore,
        ),
        isNull,
      );
    });

    test('Premium from the offline cache alone is never buyable', () {
      final plan = resolveCurrentPlan(
        isSubscribed: true,
        plan: null,
        products: [monthly, annual],
        deviceStore: PlanStore.appStore,
      )!;
      expect(plan.store, PlanStore.unknown);
      expect(plan.canSwitch, isFalse);
      expect(plan.isPackage(monthly), isFalse);
    });
  });

  group('subscription state', () {
    ProviderContainer launch({
      CustomerInfo? customerInfo,
      BackendEntitlementSnapshot? backend,
      PlanStore deviceStore = PlanStore.appStore,
    }) {
      final revenueCat = OfflineRevenueCat(() async => backend)
        ..customerInfo = customerInfo;
      final container = ProviderContainer(
        overrides: [
          subscriptionProvider.overrideWith(
            (ref) => SubscriptionNotifier(
              revenueCat: revenueCat,
              offlineCache: MemoryPremiumCache({}),
              currentUserId: () => 'reader',
            ),
          ),
          deviceStoreProvider.overrideWithValue(deviceStore),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('RevenueCat names the product, period and store', () async {
      final container = launch(
        customerInfo: customerInfoWith(
          entitlement(
            productId: 'chessever_monthly',
            expiresAt: DateTime.now()
                .add(const Duration(days: 20))
                .toUtc()
                .toIso8601String(),
          ),
        ),
      );
      container.read(subscriptionProvider);
      await pumpEventQueue();
      final plan = container.read(currentPlanProvider)!;
      expect(plan.store, PlanStore.appStore);
      expect(plan.productId, 'chessever_monthly');
      expect(plan.period, PlanPeriod.monthly);
      expect(plan.canSwitch, isTrue);
    });

    test('the entitlement function names a web plan', () async {
      final container = launch(
        backend: BackendEntitlementSnapshot.fromJson({
          'is_premium': true,
          'provider': 'stripe',
          'interval': 'month',
          'product_id': 'prod_web',
          'expires_at': DateTime.now()
              .add(const Duration(days: 9))
              .toUtc()
              .toIso8601String(),
        }),
      );
      container.read(subscriptionProvider);
      await pumpEventQueue();
      final plan = container.read(currentPlanProvider)!;
      expect(plan.store, PlanStore.web);
      expect(plan.period, PlanPeriod.monthly);
      expect(plan.canSwitch, isFalse);
    });

    test('a web plan RevenueCat carries keeps the backend interval', () async {
      final expiresAt = DateTime.now()
          .add(const Duration(days: 200))
          .toUtc()
          .toIso8601String();
      final web = customerInfoWith(
        entitlement(
          productId: 'prod_web_tier1',
          store: Store.stripe,
          expiresAt: expiresAt,
        ),
      );
      final revenueCat = OfflineRevenueCat(
        () async => BackendEntitlementSnapshot.fromJson({
          'is_premium': true,
          'provider': 'stripe',
          'interval': 'year',
          'product_id': 'prod_web_tier1',
          'expires_at': expiresAt,
        }),
      )..customerInfo = web;
      final container = ProviderContainer(
        overrides: [
          subscriptionProvider.overrideWith(
            (ref) => SubscriptionNotifier(
              revenueCat: revenueCat,
              offlineCache: MemoryPremiumCache({}),
              currentUserId: () => 'reader',
            ),
          ),
          deviceStoreProvider.overrideWithValue(PlanStore.appStore),
        ],
      );
      addTearDown(container.dispose);
      container.read(subscriptionProvider);
      await pumpEventQueue();

      void expectAnnual() {
        final plan = container.read(currentPlanProvider)!;
        expect(plan.store, PlanStore.web);
        expect(plan.periodLabel, 'Annual');
        expect(plan.isPackage(annual), isTrue);
        expect(plan.isPackage(monthly), isFalse);
        expect(plan.canSwitch, isFalse);
      }

      expectAnnual();
      // The SDK's own update later must not lose it again.
      revenueCat.customerInfoListener!(web);
      await pumpEventQueue();
      expectAnnual();
    });

    test('a store plan never takes the interval of a web one', () {
      final plan = mergePlanSources(
        planFromEntitlement(
          entitlement(productId: 'rc_chessever_monthly', expiresAt: '2027-01'),
        ),
        BackendEntitlementSnapshot.fromJson({
          'is_premium': true,
          'provider': 'stripe',
          'interval': 'year',
          'product_id': 'prod_web_tier1',
          'expires_at': '2027-01-01T00:00:00Z',
        }),
      )!;
      expect(plan.store, PlanStore.appStore);
      expect(plan.interval, isNull);
    });

    group('two plans, each with its own dates', () {
      final now = DateTime.now();
      DateTime inDays(int days) => now.add(Duration(days: days)).toUtc();

      /// A gift year as the `entitlement` function reports it.
      BackendEntitlementSnapshot gift(DateTime ends) =>
          BackendEntitlementSnapshot.fromJson({
            'is_premium': true,
            'provider': 'stripe',
            'status': 'active',
            'interval': 'year',
            'product_id': null,
            'cancel_at': null,
            'expires_at': ends.toIso8601String(),
          });

      Future<ProviderContainer> read({
        EntitlementInfo? local,
        required BackendEntitlementSnapshot backend,
      }) async {
        final container = launch(
          customerInfo: local == null ? null : customerInfoWith(local),
          backend: backend,
        );
        container.read(subscriptionProvider);
        await pumpEventQueue();
        return container;
      }

      test('a store plan keeps its renewal date under a longer gift', () async {
        final container = await read(
          local: entitlement(
            productId: 'rc_chessever_monthly',
            expiresAt: inDays(20).toIso8601String(),
          ),
          backend: gift(inDays(385)),
        );
        final plan = container.read(currentPlanProvider)!;
        expect(plan.store, PlanStore.appStore);
        expect(plan.renewalLine, 'Renews ${formatPlanDate(inDays(20))}');
        // Access still lasts as long as the gift.
        expect(
          container.read(subscriptionProvider).expirationDate,
          inDays(385),
        );
      });

      test('a web plan takes neither the date nor the interval of a '
          'gift', () async {
        final container = await read(
          local: entitlement(
            productId: 'prod_web_tier1',
            store: Store.stripe,
            expiresAt: inDays(9).toIso8601String(),
          ),
          backend: gift(inDays(374)),
        );
        final plan = container.read(currentPlanProvider)!;
        expect(plan.store, PlanStore.web);
        expect(plan.periodLabel, isNull);
        expect(plan.renewalLine, 'Renews ${formatPlanDate(inDays(9))}');
      });

      test('the backend\'s lifecycle wins for the same product', () async {
        final container = await read(
          local: entitlement(
            productId: 'rc_chessever_monthly',
            expiresAt: inDays(1).toIso8601String(),
          ),
          backend: BackendEntitlementSnapshot.fromJson({
            'is_premium': true,
            'provider': 'apple',
            'product_id': 'rc_chessever_monthly',
            'cancel_at': inDays(-1).toIso8601String(),
            'expires_at': inDays(31).toIso8601String(),
          }),
        );
        expect(
          container.read(currentPlanProvider)!.renewalLine,
          'Ends ${formatPlanDate(inDays(31))}',
        );
      });

      test('a grant gives way to the web plan the reader pays for', () async {
        final container = await read(
          local: entitlement(
            productId: 'rc_promo_premium_yearly',
            store: Store.promotional,
            expiresAt: inDays(300).toIso8601String(),
          ),
          backend: BackendEntitlementSnapshot.fromJson({
            'is_premium': true,
            'provider': 'stripe',
            'interval': 'month',
            'product_id': 'prod_web_tier1',
            'expires_at': inDays(12).toIso8601String(),
          }),
        );
        final plan = container.read(currentPlanProvider)!;
        expect(plan.store, PlanStore.web);
        expect(plan.renewalLine, 'Renews ${formatPlanDate(inDays(12))}');
      });

      test('a cancelled store plan says the gift after it goes on', () async {
        final container = await read(
          local: entitlement(
            productId: 'rc_chessever_monthly',
            expiresAt: inDays(20).toIso8601String(),
            willRenew: false,
          ),
          backend: gift(inDays(385)),
        );
        expect(
          container.read(currentPlanProvider)!.renewalLine,
          'Ends ${formatPlanDate(inDays(20))}, Premium continues until '
          '${formatPlanDate(inDays(385))}',
        );
      });

      test('a cancelled store plan gives way to the web plan bought '
          'after it', () async {
        final container = await read(
          local: entitlement(
            productId: 'rc_chessever_monthly',
            expiresAt: inDays(20).toIso8601String(),
            willRenew: false,
          ),
          backend: BackendEntitlementSnapshot.fromJson({
            'is_premium': true,
            'provider': 'stripe',
            'interval': 'month',
            'product_id': 'prod_web_tier1',
            'expires_at': inDays(30).toIso8601String(),
          }),
        );
        final plan = container.read(currentPlanProvider)!;
        expect(plan.store, PlanStore.web);
        expect(plan.renewalLine, 'Renews ${formatPlanDate(inDays(30))}');
      });

      test('a store plan whose payment failed is not cancelled', () async {
        final container = await read(
          local: entitlement(
            productId: 'rc_chessever_monthly',
            expiresAt: inDays(5).toIso8601String(),
            willRenew: false,
            billingIssueAt: inDays(-1).toIso8601String(),
          ),
          backend: BackendEntitlementSnapshot.fromJson({
            'is_premium': true,
            'provider': 'stripe',
            'interval': 'month',
            'product_id': 'prod_web_tier1',
            'expires_at': inDays(30).toIso8601String(),
          }),
        );
        expect(container.read(currentPlanProvider)!.store, PlanStore.appStore);
      });

      test('a web Lifetime outranks a dated plan', () async {
        final container = await read(
          local: entitlement(
            productId: 'rc_chessever_monthly',
            expiresAt: inDays(20).toIso8601String(),
          ),
          backend: BackendEntitlementSnapshot.fromJson({
            'is_premium': true,
            'provider': 'stripe',
            'interval': 'lifetime',
            'product_id': 'prod_lifetime',
          }),
        );
        final plan = container.read(currentPlanProvider)!;
        expect(plan.isLifetime, isTrue);
        expect(plan.canSwitch, isFalse);
      });

      test('a gift ends, it does not renew, online or remembered', () async {
        final container = await read(backend: gift(inDays(100)));
        final plan = container.read(currentPlanProvider)!;
        expect(plan.isComplimentary, isTrue);
        expect(plan.renewalLine, 'Ends ${formatPlanDate(inDays(100))}');
        expect(container.read(subscriptionProvider).willRenew, isFalse);
      });
    });

    test('a lapsed subscription clears the plan', () async {
      final container = launch(
        backend: const BackendEntitlementSnapshot(isActive: false),
      );
      container.read(subscriptionProvider);
      await pumpEventQueue();
      expect(container.read(subscriptionProvider).plan, isNull);
      expect(container.read(currentPlanProvider), isNull);
    });
  });

  testWidgets('the paywall gate sees Premium the app already holds', (
    tester,
  ) async {
    // Live checks can fail (offline) while the app holds a subscriber's
    // Premium; the gate then skips the paywall instead of selling the plan.
    Future<bool> gateFor(BackendEntitlementSnapshot backend) async {
      late BuildContext captured;
      final notifier = SubscriptionNotifier(
        revenueCat: OfflineRevenueCat(() async => backend),
        offlineCache: MemoryPremiumCache({}),
        currentUserId: () => 'reader',
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [subscriptionProvider.overrideWith((ref) => notifier)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                ref.watch(subscriptionProvider);
                captured = context;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return subscribedInApp(captured);
    }

    expect(
      await gateFor(
        BackendEntitlementSnapshot.fromJson({
          'is_premium': true,
          'provider': 'stripe',
          'expires_at': '2099-01-01T00:00:00Z',
        }),
      ),
      isTrue,
    );
    expect(
      await gateFor(const BackendEntitlementSnapshot(isActive: false)),
      isFalse,
    );
  });

  group('plan to open and to switch to', () {
    const sameStoreMonthly = CurrentPlan(
      store: PlanStore.appStore,
      period: PlanPeriod.monthly,
      deviceStore: PlanStore.appStore,
      productId: 'rc_chessever_monthly',
    );

    test('the paywall opens on the subscriber\'s own plan', () {
      expect(initialPaywallPlan(sameStoreMonthly), PlanType.monthly);
      expect(initialPaywallPlan(null), PlanType.annual);
      expect(
        initialPaywallPlan(sameStoreMonthly, requested: PlanType.annual),
        PlanType.annual,
      );
    });

    test('Manage subscription offers the other plan only when switchable', () {
      final state = SubscriptionState(
        isSubscribed: true,
        products: [monthly, annual],
      );
      expect(switchTargetFor(sameStoreMonthly, state), PlanType.annual);
      expect(
        switchTargetFor(
          const CurrentPlan(
            store: PlanStore.web,
            period: PlanPeriod.monthly,
            deviceStore: PlanStore.appStore,
            productId: 'prod_web',
          ),
          state,
        ),
        isNull,
      );
      expect(
        switchTargetFor(
          const CurrentPlan(
            store: PlanStore.appStore,
            period: PlanPeriod.lifetime,
            deviceStore: PlanStore.appStore,
            productId: 'chessever_lifetime',
          ),
          state,
        ),
        isNull,
      );
      expect(switchTargetFor(null, state), isNull);
    });
  });

  group('PremiumPaywallView', () {
    Future<({int purchases, int manages, ValueNotifier<PlanType> plan})> pump(
      WidgetTester tester, {
      required CurrentPlan? current,
      PlanType initial = PlanType.annual,
      bool busy = false,
      List<int>? purchaseLog,
      List<int>? manageLog,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final plan = ValueNotifier(initial);
      addTearDown(plan.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storeRatingsProvider.overrideWith((_) async => kNoStoreRatings),
          ],
          child: MaterialApp(
            home: ValueListenableBuilder<PlanType>(
              valueListenable: plan,
              builder: (_, selected, _) => PremiumPaywallView(
                plan: selected,
                annual: annual,
                monthly: monthly,
                busy: busy,
                loadingProducts: false,
                onSelect: (value) => plan.value = value,
                onPurchase: () => purchaseLog?.add(1),
                onRestore: () {},
                onRedeem: () {},
                onClose: () {},
                onRetry: () {},
                onOpenUrl: (_) {},
                current: current,
                onManage: () => manageLog?.add(1),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return (purchases: 0, manages: 0, plan: plan);
    }

    Future<void> tapAll(WidgetTester tester, Finder finder) async {
      for (final element in finder.hitTestable().evaluate().toList()) {
        await tester.tap(find.byWidget(element.widget), warnIfMissed: false);
        await tester.pump();
      }
    }

    testWidgets('a free reader is offered the plans', (tester) async {
      final purchases = <int>[];
      await pump(tester, current: null, purchaseLog: purchases);
      expect(find.text('Get Premium'), findsOneWidget);
      expect(find.text('Current plan'), findsNothing);
      expect(find.text('Restore'), findsOneWidget);
      expect(find.text('Manage subscription'), findsNothing);
      await tester.tap(find.text('Get Premium'));
      expect(purchases, hasLength(1));
    });

    testWidgets('the current plan is grey and starts no purchase', (
      tester,
    ) async {
      final purchases = <int>[];
      final manages = <int>[];
      final view = await pump(
        tester,
        current: CurrentPlan(
          store: PlanStore.appStore,
          period: PlanPeriod.monthly,
          deviceStore: PlanStore.appStore,
          productId: 'rc_chessever_monthly',
          expiresAt: renews,
        ),
        initial: PlanType.monthly,
        purchaseLog: purchases,
        manageLog: manages,
      );
      expect(tester.takeException(), isNull);
      // Badge on the monthly row, and the button itself.
      expect(find.text('Current plan'), findsNWidgets(2));
      expect(find.text('Get Premium'), findsNothing);
      expect(find.text('Restore'), findsNothing);
      expect(find.textContaining('Save '), findsNothing);
      expect(find.text('Renews Jan 12, 2027.'), findsOneWidget);
      await tapAll(tester, find.text('Current plan'));
      expect(purchases, isEmpty);

      // The other plan is a switch.
      await tester.tap(find.text('Annual'));
      await tester.pump();
      expect(view.plan.value, PlanType.annual);
      expect(find.text('Switch to annual'), findsOneWidget);
      expect(
        find.textContaining('Change it in your App Store subscriptions'),
        findsOne,
      );
      await tester.tap(find.text('Switch to annual'));
      expect(purchases, hasLength(1));

      await tester.tap(find.text('Manage subscription'));
      expect(manages, hasLength(1));
    });

    testWidgets('annual subscribers are offered a switch to monthly', (
      tester,
    ) async {
      await pump(
        tester,
        current: const CurrentPlan(
          store: PlanStore.playStore,
          period: PlanPeriod.annual,
          deviceStore: PlanStore.playStore,
          productId: 'premium',
        ),
        initial: PlanType.monthly,
      );
      expect(find.text('Switch to monthly'), findsOneWidget);
      expect(find.text('Current plan'), findsOneWidget);
      expect(find.textContaining('Google Play applies the change'), findsOne);
    });

    testWidgets('another store shows where to manage it, no buy button', (
      tester,
    ) async {
      final purchases = <int>[];
      final view = await pump(
        tester,
        current: CurrentPlan(
          store: PlanStore.web,
          period: PlanPeriod.annual,
          deviceStore: PlanStore.appStore,
          productId: 'prod_web',
          expiresAt: renews,
        ),
        initial: PlanType.annual,
        purchaseLog: purchases,
      );
      expect(find.text('Subscribed via web'), findsOneWidget);
      expect(
        find.textContaining("You're subscribed via web. Manage it there."),
        findsOneWidget,
      );
      expect(find.text('Get Premium'), findsNothing);
      expect(find.textContaining('Switch to'), findsNothing);
      expect(find.text('Manage subscription'), findsOneWidget);
      await tester.tap(find.text('Monthly'), warnIfMissed: false);
      await tester.pump();
      expect(view.plan.value, PlanType.annual);
      await tapAll(tester, find.text('Subscribed via web'));
      expect(purchases, isEmpty);
    });

    testWidgets('Lifetime includes every recurring plan', (tester) async {
      final purchases = <int>[];
      await pump(
        tester,
        current: const CurrentPlan(
          store: PlanStore.appStore,
          period: PlanPeriod.lifetime,
          deviceStore: PlanStore.appStore,
          productId: 'chessever_lifetime',
        ),
        purchaseLog: purchases,
      );
      // Both rows and the button.
      expect(find.text('Included in Lifetime'), findsNWidgets(3));
      expect(find.textContaining('Nothing renews'), findsNothing);
      expect(
        find.textContaining('has to be canceled where it was bought'),
        findsOneWidget,
      );
      expect(find.text('Get Premium'), findsNothing);
      expect(find.textContaining('Switch to'), findsNothing);
      await tapAll(tester, find.text('Included in Lifetime'));
      expect(purchases, isEmpty);
    });

    testWidgets('while entitlement loads the button only spins', (
      tester,
    ) async {
      final purchases = <int>[];
      await pump(tester, current: null, busy: true, purchaseLog: purchases);
      expect(find.text('Get Premium'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(CircularProgressIndicator));
      expect(purchases, isEmpty);
    });
  });

  group('freeTrialOf promises only what the store will give', () {
    StoreProduct apple({double introPrice = 0}) => StoreProduct(
      'rc_chessever_annual',
      '',
      '',
      119.99,
      r'$119.99',
      'USD',
      introductoryPrice: IntroductoryPrice(
        introPrice,
        '',
        'P1W',
        1,
        PeriodUnit.week,
        1,
      ),
    );
    StoreProduct google({required bool free, int? cycles = 1}) {
      const price = Price('', 0, 'USD');
      final phase = PricingPhase(
        const Period(PeriodUnit.day, 7, 'P7D'),
        null,
        cycles,
        price,
        null,
      );
      return StoreProduct(
        'rc_chessever_annual:annual-plan',
        '',
        '',
        119.99,
        r'$119.99',
        'USD',
        defaultOption: SubscriptionOption(
          'annual-plan',
          '',
          '',
          const [],
          const [],
          !free,
          null,
          false,
          null,
          free ? phase : null,
          null,
          null,
          null,
        ),
      );
    }

    test('App Store: a week reads as 7 days, only for an eligible account', () {
      final trial = freeTrialOf(apple(), appStoreEligible: true);
      expect(trial?.adjective, '7-day');
      expect(trial?.duration, '7 days');
      expect(freeTrialOf(apple(), appStoreEligible: false), isNull);
      // A discounted first period is not free.
      expect(
        freeTrialOf(apple(introPrice: 1.99), appStoreEligible: true),
        isNull,
      );
      expect(freeTrialOf(annual.storeProduct, appStoreEligible: true), isNull);
    });

    test('Google Play: the free phase of the option a purchase takes', () {
      for (final cycles in [1, 0, null]) {
        expect(
          freeTrialOf(
            google(free: true, cycles: cycles),
            appStoreEligible: false,
          )?.duration,
          '7 days',
        );
      }
      expect(freeTrialOf(google(free: false), appStoreEligible: true), isNull);
    });
  });
}
