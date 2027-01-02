// A subscriber's own plan is marked and never buyable again; other plans are
// switches only where the store that bills the subscription can change it.
import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/free_trial.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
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
