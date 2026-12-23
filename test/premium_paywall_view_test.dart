import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/services/store_ratings.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/billing_issue_sheet.dart';
import 'package:chessever2/widgets/paywall/manage_subscription_sheet.dart';
import 'package:chessever2/widgets/paywall/paywall_picture.dart';
import 'package:chessever2/widgets/paywall/premium_celebration_overlay.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_view.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:chessever2/widgets/paywall/subscription_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

Package package(PackageType type, double price, String label) => Package(
  type.name,
  type,
  StoreProduct(type.name, '', '', price, label, 'USD'),
  const PresentedOfferingContext('default', null, null),
);

const _ratings = (
  appStore: (score: 5.0, count: 56),
  googlePlay: (score: 4.8, count: 261),
);

/// The app measures the window above every page.
Widget _measured(BuildContext context, Widget? child) {
  ResponsiveHelper.init(context);
  return child!;
}

Widget _host(Widget child, {StoreRatings ratings = _ratings}) => ProviderScope(
  overrides: [storeRatingsProvider.overrideWith((_) async => ratings)],
  child: MaterialApp(builder: _measured, home: child),
);

void _window(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// What the reader pressed.
class _Log {
  final plan = ValueNotifier(PlanType.annual);
  int purchases = 0, retries = 0, restores = 0;
}

Widget _paywall(
  _Log log, {
  PaywallTrigger trigger = PaywallTrigger.settings,
  bool annual = true,
  bool monthly = true,
  bool loading = false,
  StoreRatings ratings = _ratings,
}) => _host(
  ratings: ratings,
  ValueListenableBuilder<PlanType>(
    valueListenable: log.plan,
    builder: (_, selected, _) => PremiumPaywallView(
      trigger: trigger,
      plan: selected,
      annual: annual ? package(PackageType.annual, 119.99, r'$119.99') : null,
      monthly: monthly ? package(PackageType.monthly, 11.99, r'$11.99') : null,
      busy: false,
      loadingProducts: loading,
      onSelect: (value) => log.plan.value = value,
      onPurchase: () => log.purchases++,
      onRestore: () => log.restores++,
      onRedeem: () {},
      onClose: () {},
      onRetry: () => log.retries++,
      onOpenUrl: (_) {},
    ),
  ),
);

void main() {
  testWidgets('Countrymen shows the flag, and says so when it is not the '
      "reader's own", (tester) async {
    _window(tester, const Size(390, 844));
    for (final own in [true, false]) {
      await tester.pumpWidget(
        _host(
          PremiumPaywallView(
            trigger: PaywallTrigger.countrymen,
            country: 'NO',
            ownCountry: own,
            plan: PlanType.annual,
            annual: package(PackageType.annual, 119.99, r'$119.99'),
            monthly: package(PackageType.monthly, 11.99, r'$11.99'),
            busy: false,
            loadingProducts: false,
            onSelect: (_) {},
            onPurchase: () {},
            onRestore: () {},
            onRedeem: () {},
            onClose: () {},
            onRetry: () {},
            onOpenUrl: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PaywallFlag), findsOneWidget);
      expect(
        find.text('Every game from\n${own ? 'your' : 'this'} country.'),
        findsOneWidget,
      );
    }
  });

  for (final size in [
    const Size(390, 844),
    const Size(375, 667),
    const Size(360, 640),
  ]) {
    for (final trigger in PaywallTrigger.values) {
      testWidgets('$trigger at $size fits with checkout in view', (
        tester,
      ) async {
        _window(tester, size);
        final log = _Log();
        await tester.pumpWidget(_paywall(log, trigger: trigger));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final headline = switch (trigger) {
          PaywallTrigger.settings => 'Beyond the\nlive board.',
          PaywallTrigger.favorites => 'Follow your\nwhole lineup.',
          PaywallTrigger.favoriteGames => 'Every game your\nfavorites play.',
          PaywallTrigger.countrymen => 'Every game from\nyour country.',
          PaywallTrigger.database => 'Keep every game\nyou play.',
          PaywallTrigger.pastEvent => 'Replay past\ntournaments.',
        };
        expect(find.text(headline).hitTestable(), findsOneWidget);
        // 16.6%, never rounded up to a saving the prices do not give.
        expect(find.text('Save 16%'), findsOneWidget);
        expect(find.text(r'$10.00 a month'), findsOneWidget);
        expect(
          find.text(r'Renews at $119.99/year. Cancel anytime.'),
          findsOneWidget,
        );
        for (final link in [
          'Get Premium',
          'Restore',
          'Have a code?',
          'Privacy',
          'Terms',
        ]) {
          expect(find.text(link).hitTestable(), findsOneWidget, reason: link);
        }
        await tester.tap(find.text('Monthly'));
        await tester.pumpAndSettle();
        expect(
          find.text(r'Renews at $11.99/month. Cancel anytime.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Get Premium'));
        expect(log.purchases, 1);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('one tap opens every benefit at $size', (tester) async {
      _window(tester, size);
      await tester.pumpWidget(_paywall(_Log()));
      await tester.pumpAndSettle();
      final all = find.text('All benefits');
      await tester.tap(
        all.evaluate().isEmpty ? find.text('See everything in Premium') : all,
      );
      await tester.pumpAndSettle();
      for (final (_, items) in kPremiumBenefits) {
        for (final item in items) {
          await tester.ensureVisible(find.text(item));
          expect(find.text(item).hitTestable(), findsOneWidget, reason: item);
        }
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Back to plans'));
      await tester.pumpAndSettle();
      expect(find.text('Everything in Premium'), findsNothing);
    });
  }

  testWidgets('a plan that did not load is named and cannot be bought', (
    tester,
  ) async {
    _window(tester, const Size(390, 844));
    final log = _Log();
    await tester.pumpWidget(_paywall(log, annual: false));
    await tester.pumpAndSettle();
    expect(find.text('Unavailable now'), findsOneWidget);
    expect(find.text('Choose Monthly, or try Annual again.'), findsOneWidget);
    expect(find.text('Get Premium'), findsNothing);
    await tester.tap(find.text('Select a plan'));
    expect(log.purchases, 0);
    await tester.tap(find.text('Try again'));
    expect(log.retries, 1);
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get Premium'));
    expect(log.purchases, 1);
  });

  testWidgets('no price is shown before the store answers', (tester) async {
    _window(tester, const Size(390, 844));
    final log = _Log();
    await tester.pumpWidget(
      _paywall(log, annual: false, monthly: false, loading: true),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$'), findsNothing);
    expect(find.text('Loading prices…'), findsOneWidget);
    await tester.tap(find.text('Get Premium'));
    expect(log.purchases, 0);
  });

  group('store ratings', () {
    testWidgets('Android shows both stores', (tester) async {
      await tester.pumpWidget(
        _host(const StoreRatingsPill(appStoreOnly: false)),
      );
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('5.0 out of 5 on App Store, 56 ratings'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('4.8 out of 5 on Google Play, 261 reviews'),
        findsOneWidget,
      );
    });

    testWidgets('an iPhone never names Google Play', (tester) async {
      await tester.pumpWidget(
        _host(const StoreRatingsPill(appStoreOnly: true)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('56 ratings'), findsOneWidget);
      expect(find.textContaining('261'), findsNothing);
    });

    testWidgets('nothing is shown when they did not load', (tester) async {
      await tester.pumpWidget(
        _host(const StoreRatingsPill(), ratings: kNoStoreRatings),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('ratings'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('out of 5')), findsNothing);
    });

    test('only a complete, possible average is read', () {
      expect(
        parseStoreRatings(
          '{"ios":5,"android":4.8,"iosCount":56,"androidCount":261}',
        ),
        _ratings,
      );
      for (final body in [
        '',
        '[]',
        '{"ios":5,"android":4.8}',
        '{"ios":null,"iosCount":null,"android":0,"androidCount":3}',
        '{"ios":7,"iosCount":2,"android":"4.8","androidCount":3}',
        '{"ios":4,"iosCount":0}',
      ]) {
        expect(parseStoreRatings(body), kNoStoreRatings, reason: body);
      }
    });
  });

  testWidgets('Back closes the benefits list, not the paywall', (tester) async {
    _window(tester, const Size(390, 844));
    await tester.pumpWidget(_paywall(_Log()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See everything in Premium'));
    await tester.pumpAndSettle();
    expect(find.text('Back to plans'), findsOneWidget);
    expect(find.semantics.byLabel('Get Premium'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Back to plans'), findsNothing);
    expect(find.text('Get Premium').hitTestable(), findsOneWidget);
    expect(find.semantics.byLabel('Get Premium'), findsOne);
  });

  testWidgets('on its side the controls clear the camera, the art does not', (
    tester,
  ) async {
    _window(tester, const Size(844, 390));
    tester.view.padding = const FakeViewPadding(left: 59, right: 59);
    await tester.pumpWidget(_paywall(_Log()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final control in [
      find.text('Restore'),
      find.byIcon(Icons.close),
      find.byType(PremiumButton),
    ]) {
      final box = tester.getRect(control);
      expect(box.left, greaterThanOrEqualTo(59));
      expect(box.right, lessThanOrEqualTo(844 - 59));
    }
    expect(tester.getSize(find.byType(PremiumArtBackdrop)).width, 844);
  });

  testWidgets('the welcome waits for the reader, then hands back', (
    tester,
  ) async {
    _window(tester, const Size(390, 844));
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        builder: _measured,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const PremiumWelcome()),
              );
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('You’ve been\npromoted.'), findsOneWidget);
    expect(closed, isFalse);
    await tester.tap(find.text('Start exploring'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });

  group('account sheets', () {
    test('the store that bills the plan is the one they open', () {
      CurrentPlan plan(PlanStore store) => CurrentPlan(
        store: store,
        period: PlanPeriod.annual,
        deviceStore: PlanStore.playStore,
      );
      BillingPlace? place(CurrentPlan? plan, String? provider) =>
          BillingPlace.known(
            plan,
            SubscriptionState(isSubscribed: true, provider: provider),
          );
      expect(place(plan(PlanStore.appStore), null), BillingPlace.appStore);
      expect(place(plan(PlanStore.web), null), BillingPlace.web);
      expect(place(null, 'stripe'), BillingPlace.web);
      expect(place(null, 'apple'), BillingPlace.appStore);
      // Nothing says who bills it: no store is named.
      expect(place(null, 'revenuecat'), isNull);
      expect(place(plan(PlanStore.unknown), null), isNull);
    });

    test('a reader who cancelled is not told how to cancel', () {
      final body = manageSubscriptionBody(BillingPlace.appStore, ending: true);
      expect(body, contains('turn renewal back on in your App Store'));
      expect(body, isNot(contains('cancel')));
      expect(
        manageSubscriptionBody(
          BillingPlace.googlePlay,
          ending: true,
          dated: false,
        ),
        isNot(contains('that date')),
      );
      expect(
        manageSubscriptionBody(BillingPlace.appStore, ending: false),
        contains('cancel'),
      );
    });

    test('a payment problem names the date only while it is ahead', () {
      final now = DateTime(2027, 3, 1);
      expect(
        billingIssueBody(
          BillingPlace.googlePlay,
          DateTime(2027, 3, 12),
          now: now,
        ),
        'To keep access after Mar 12, 2027, update your payment method in '
        'Google Play under Subscriptions, then ChessEver.',
      );
      expect(
        billingIssueBody(BillingPlace.web, DateTime(2027, 2, 1), now: now),
        'To keep access, update your payment method at '
        'chessever.com/account.',
      );
    });
  });
}
