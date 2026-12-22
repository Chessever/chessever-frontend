// Manage subscription must not hide or start a second charge. Buying Lifetime
// does not cancel an App Store or Google Play subscription, so the sheet says
// so and always leads to the store. An App Store plan changes on Apple's own
// page, never by a purchase here; Google Play still replaces the old plan.
import 'dart:async';

import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/billing_issue_sheet.dart';
import 'package:chessever2/widgets/paywall/manage_subscription_sheet.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import 'support/offline_premium_fakes.dart';

const _apple = 'https://apps.apple.com/account/subscriptions';
const _play = 'https://play.google.com/store/account/subscriptions';

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(super.state);

  void show(SubscriptionState next) => state = next;

  /// The plan changes asked of the store: (package, from product).
  final changes = <(String, String?)>[];

  @override
  Future<PurchaseAttemptResult> changePlan(
    Package package,
    CurrentPlan current,
  ) async {
    changes.add((package.storeProduct.identifier, current.productId));
    return PurchaseAttemptResult.cancelled();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Package _package(PackageType type, String id, String label) => Package(
  type.name,
  type,
  StoreProduct(id, '', '', 1, label, 'USD'),
  const PresentedOfferingContext('default', null, null),
);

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
  late List<String> opened;
  Completer<void>? launching;
  var launches = true;
  late _Subscription subscription;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    opened = [];
    launching = null;
    launches = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            if (call.method == 'launch') {
              opened.add((call.arguments as Map)['url'] as String);
              await launching?.future;
              return launches;
            }
            return true;
          },
        );
  });

  Future<void> openSheet(
    WidgetTester tester, {
    required SubscriptionState state,
    PlanStore deviceStore = PlanStore.appStore,
    Future<void> Function(BuildContext) open = showManageSubscriptionSheet,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith(
            (ref) => subscription = _Subscription(state),
          ),
          deviceStoreProvider.overrideWithValue(deviceStore),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          builder: (context, child) {
            ResponsiveHelper.init(context);
            return child!;
          },
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// Two taps while the store page is still opening open it once, and the
  /// sheet closes once, leaving the page under it alone.
  Future<void> doubleTap(WidgetTester tester, String label) async {
    launching = Completer<void>();
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text(label), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 80));
    expect(opened, hasLength(1));
    launching!.complete();
    await tester.pumpAndSettle();
    expect(find.text(label), findsNothing);
    expect(find.text('open'), findsOneWidget);
  }

  SubscriptionState lifetime({
    PlanStore store = PlanStore.web,
    String? managementUrl,
  }) => SubscriptionState(
    isSubscribed: true,
    provider: store == PlanStore.web ? 'stripe' : 'revenuecat',
    managementUrl: managementUrl,
    plan: SubscribedPlanInfo(store: store, nonExpiring: true),
  );

  group('Lifetime', () {
    for (final (device, url) in [
      (PlanStore.appStore, _apple),
      (PlanStore.playStore, _play),
    ]) {
      testWidgets('an older subscription is never ruled out ($device)', (
        tester,
      ) async {
        await openSheet(tester, state: lifetime(), deviceStore: device);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('nothing to manage'), findsNothing);
        expect(find.textContaining('Nothing renews'), findsNothing);
        expect(
          find.textContaining('cancel it where you bought it'),
          findsOneWidget,
        );
        // App Review: no other store's name on an iPhone, and the reverse.
        expect(find.textContaining('Google Play'), findsNothing);
        expect(find.textContaining('App Store'), findsNothing);
        await doubleTap(tester, 'Check store subscriptions');
        expect(opened.toSet(), {url});
      });
    }

    testWidgets('a granted Lifetime opens the store RevenueCat names', (
      tester,
    ) async {
      // An App Store subscription still running, seen from an Android phone.
      await openSheet(
        tester,
        state: lifetime(store: PlanStore.promotional, managementUrl: _apple),
        deviceStore: PlanStore.playStore,
      );
      await tester.tap(find.text('Check store subscriptions'));
      await tester.pumpAndSettle();
      expect(opened, [_apple]);
    });
  });

  group('Premium nothing bills', () {
    final ends = DateTime(2027, 1, 12, 12);

    for (final (name, productId) in [
      ('a gift year', null),
      ('a grant', 'rc_promo_premium_yearly'),
    ]) {
      testWidgets('$name is not a store subscription and does not renew', (
        tester,
      ) async {
        await openSheet(
          tester,
          state: SubscriptionState(
            isSubscribed: true,
            provider: productId == null ? 'stripe' : 'revenuecat',
            expirationDate: ends,
            willRenew: false,
            plan: planFromBackend(
              BackendEntitlementSnapshot.fromJson({
                'is_premium': true,
                'provider': productId == null ? 'stripe' : 'revenuecat',
                'interval': 'year',
                'product_id': productId,
                'expires_at': ends.toUtc().toIso8601String(),
              }),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Premium · Annual'), findsOneWidget);
        expect(find.text('Gift · Ends Jan 12, 2027'), findsOneWidget);
        expect(find.textContaining('It is not billed'), findsOneWidget);
        for (final wrong in ['Renews', 'App Store', 'billed on the web']) {
          expect(find.textContaining(wrong), findsNothing);
        }
        // An older subscription may still bill: the way there stays.
        await tester.tap(find.text('Check store subscriptions'));
        await tester.pumpAndSettle();
        expect(opened, [_apple]);
      });
    }

    testWidgets('Premium from the offline copy names no store', (tester) async {
      await openSheet(
        tester,
        state: SubscriptionState(isSubscribed: true, expirationDate: ends),
      );
      expect(find.textContaining('where you bought it'), findsOneWidget);
      expect(find.textContaining('manages this plan'), findsNothing);
      expect(find.textContaining('No more charges'), findsNothing);
    });

    testWidgets('a store plan under a gift shows its own renewal date', (
      tester,
    ) async {
      await openSheet(
        tester,
        state: SubscriptionState(
          isSubscribed: true,
          expirationDate: DateTime(2028, 1, 12, 12),
          willRenew: false,
          plan: SubscribedPlanInfo(
            store: PlanStore.appStore,
            productId: 'rc_chessever_monthly',
            expiresAt: ends,
            willRenew: true,
          ),
        ),
      );
      expect(find.text('Premium · Monthly'), findsOneWidget);
      expect(find.text('Renews Jan 12, 2027'), findsOneWidget);
    });
  });

  testWidgets('a code redeemed over the paywall closes both, then welcomes', (
    tester,
  ) async {
    // The code sheet used to take the paywall's pop: the paywall stayed open.
    final free = SubscriptionState(
      products: [
        _package(PackageType.monthly, 'rc_chessever_monthly', r'$11.99'),
        _package(PackageType.annual, 'rc_chessever_annual', r'$119.99'),
      ],
    );
    await openSheet(
      tester,
      state: free,
      deviceStore: PlanStore.playStore,
      open: showPremiumPlansSheet,
    );
    await tester.tap(find.text('Have a code?'));
    await tester.pumpAndSettle();
    expect(find.text('Redeem a code'), findsOneWidget);
    subscription.show(free.copyWith(isSubscribed: true));
    await tester.pumpAndSettle();
    expect(find.text('Redeem a code'), findsNothing);
    expect(find.byType(PremiumPaywallView), findsNothing);
    expect(find.text('Start exploring'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a declined web card is fixed on the web, not in the store', (
    tester,
  ) async {
    await openSheet(
      tester,
      state: SubscriptionState(
        isSubscribed: true,
        provider: 'stripe',
        inBillingGracePeriod: true,
        plan: const SubscribedPlanInfo(
          store: PlanStore.appStore,
          productId: 'rc_chessever_monthly',
          willRenew: true,
        ),
      ),
      open: (context) => showBillingIssueSheet(context: context),
    );
    expect(find.text('Manage on chessever.com'), findsOneWidget);
    expect(find.textContaining('App Store'), findsNothing);
  });

  group('a store plan', () {
    final ends = DateTime(2027, 1, 12, 12);
    SubscriptionState billed({required bool willRenew}) => SubscriptionState(
      isSubscribed: true,
      provider: 'apple',
      managementUrl: _apple,
      expirationDate: ends,
      // The account's flag, which a failed payment turns off as well.
      willRenew: false,
      plan: SubscribedPlanInfo(
        store: PlanStore.appStore,
        productId: 'rc_chessever_monthly',
        expiresAt: ends,
        willRenew: willRenew,
      ),
    );

    testWidgets('with a failed payment is not called cancelled', (
      tester,
    ) async {
      await openSheet(tester, state: billed(willRenew: true));
      expect(find.text('Renews Jan 12, 2027'), findsOneWidget);
      expect(find.textContaining('No more charges'), findsNothing);
      expect(find.textContaining('turn renewal back on'), findsNothing);
      await doubleTap(tester, 'Open App Store subscriptions');
      expect(opened, [_apple]);
    });

    testWidgets('that was cancelled says how to keep it', (tester) async {
      await openSheet(tester, state: billed(willRenew: false));
      expect(find.text('Premium until Jan 12, 2027'), findsOneWidget);
      expect(find.text('Renewal is off. No more charges.'), findsOneWidget);
      expect(find.textContaining('turn renewal back on'), findsOneWidget);
    });

    test('that ends before a gift does names both dates', () {
      expect(
        planStatus(
          CurrentPlan(
            store: PlanStore.appStore,
            period: PlanPeriod.monthly,
            deviceStore: PlanStore.appStore,
            expiresAt: ends,
            willRenew: false,
            accessUntil: DateTime(2028, 1, 12, 12),
          ),
        ),
        (
          'Premium · Monthly',
          'Ends Jan 12, 2027, Premium continues until Jan 12, 2028. '
              'Renewal is off.',
        ),
      );
    });
  });

  group('switching a recurring plan', () {
    SubscriptionState monthly(PlanStore store) => SubscriptionState(
      isSubscribed: true,
      provider: store == PlanStore.playStore ? 'google' : 'apple',
      products: [
        _package(PackageType.monthly, 'rc_chessever_monthly', r'$11.99'),
        _package(PackageType.annual, 'rc_chessever_annual', r'$119.99'),
      ],
      plan: SubscribedPlanInfo(store: store, productId: 'rc_chessever_monthly'),
    );

    testWidgets('on an iPhone opens Apple\'s page and buys nothing', (
      tester,
    ) async {
      await openSheet(tester, state: monthly(PlanStore.appStore));
      expect(find.textContaining('with the Apple Account that pays'), findsOne);
      await doubleTap(tester, 'Switch to annual');
      expect(opened.toSet(), {_apple});
      expect(find.byType(PremiumPaywallView), findsNothing);
      expect(subscription.changes, isEmpty);
    });

    testWidgets('the plans page on an iPhone buys nothing either', (
      tester,
    ) async {
      await openSheet(
        tester,
        state: monthly(PlanStore.appStore),
        open: (context) =>
            showPremiumPlansSheet(context, select: PlanType.annual),
      );
      // Two quick taps, the store still opening: the button is busy.
      final button = tester.getCenter(find.text('Switch to annual'));
      launching = Completer<void>();
      await tester.tapAt(button);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(button);
      await tester.pump(const Duration(milliseconds: 80));
      launching!.complete();
      await tester.pumpAndSettle();
      expect(subscription.changes, isEmpty);
      expect(opened, [_apple]);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('a store page that did not open can be asked again', (
      tester,
    ) async {
      launches = false;
      await openSheet(tester, state: monthly(PlanStore.appStore));
      await tester.tap(find.text('Switch to annual'));
      await tester.pumpAndSettle();
      final failed = opened.length;
      launches = true;
      await tester.tap(find.text('Switch to annual'));
      await tester.pumpAndSettle();
      expect(opened, hasLength(failed + 1));
      expect(find.text('Switch to annual'), findsNothing);
    });

    testWidgets('on Android still changes the plan in the app', (tester) async {
      await openSheet(
        tester,
        state: monthly(PlanStore.playStore),
        deviceStore: PlanStore.playStore,
      );
      expect(find.textContaining('Apple Account'), findsNothing);
      await tester.tap(find.text('Switch to annual'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(PremiumPaywallView),
          matching: find.text('Switch to annual'),
        ),
      );
      await tester.pumpAndSettle();
      expect(subscription.changes, [
        ('rc_chessever_annual', 'rc_chessever_monthly'),
      ]);
      expect(opened, isEmpty);
    });

    test(
      'only Google Play is asked, and told which plan it replaces',
      () async {
        final billing = _PlayBilling();
        final notifier = SubscriptionNotifier(
          revenueCat: billing,
          offlineCache: MemoryPremiumCache({}),
          currentUserId: () => 'reader',
        );
        addTearDown(notifier.dispose);
        final annual = _package(PackageType.annual, 'premium:annual', '');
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
  });
}
