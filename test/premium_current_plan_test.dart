// A subscriber's own plan is marked and never buyable again; other plans are
// switches only where the store that bills the subscription can change it.
import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/free_trial.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/widgets/paywall/manage_subscription_sheet.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart'
    show initialPaywallPlan;
import 'package:chessever2/widgets/paywall/premium_paywall_view.dart';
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

/// RevenueCat, recording the product changes it is asked for.
class _PlayBilling extends OfflineRevenueCat {
  _PlayBilling() : super(() async => null);

  final changes = <(String, String?)>[];

  @override
  Future<PurchaseAttemptResult> changeSubscriptionPlan(
    Package package, {
    String? replacingProductId,
  }) async {
    changes.add((package.storeProduct.identifier, replacingProductId));
    return PurchaseAttemptResult.cancelled();
  }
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

  test(
    'only Google Play is asked to switch a plan, and told which it replaces',
    () async {
      final billing = _PlayBilling();
      final notifier = SubscriptionNotifier(
        revenueCat: billing,
        offlineCache: MemoryPremiumCache({}),
        currentUserId: () => 'reader',
      );
      addTearDown(notifier.dispose);
      final annual = package(PackageType.annual, 'premium:annual', 1, '');
      CurrentPlan plan(PlanStore store) => CurrentPlan(
        store: store,
        deviceStore: store,
        period: PlanPeriod.monthly,
        productId: 'premium:monthly',
      );

      final refused = await notifier.changePlan(
        annual,
        plan(PlanStore.appStore),
      );
      expect(refused.success, isFalse);
      expect(billing.changes, isEmpty);

      await notifier.changePlan(annual, plan(PlanStore.playStore));
      expect(billing.changes, [('premium:annual', 'premium')]);
    },
  );
}
