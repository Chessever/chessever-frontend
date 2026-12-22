// Manage subscription for a Lifetime owner: buying Lifetime does not cancel an
// App Store or Google Play subscription, so the sheet must say so and always
// lead to the store.
import 'package:chessever2/revenue_cat_service/current_plan.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/manage_subscription_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _apple = 'https://apps.apple.com/account/subscriptions';
const _play = 'https://play.google.com/store/account/subscriptions';

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late List<String> opened;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    opened = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            if (call.method == 'launch') {
              opened.add((call.arguments as Map)['url'] as String);
            }
            return true;
          },
        );
  });

  Future<void> openSheet(
    WidgetTester tester, {
    required SubscriptionState state,
    PlanStore deviceStore = PlanStore.appStore,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionProvider.overrideWith((ref) => _Subscription(state)),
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
              onPressed: () => showManageSubscriptionSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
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
          find.textContaining('cancel it in the store where you bought it'),
          findsOneWidget,
        );
        // App Review: no other store's name on an iPhone, and the reverse.
        expect(find.textContaining('Google Play'), findsNothing);
        expect(find.textContaining('App Store'), findsNothing);
        // A double tap must not also close the page under the sheet.
        await tester.tap(find.text('Check store subscriptions'));
        await tester.tap(find.text('Check store subscriptions'));
        await tester.pumpAndSettle();
        expect(opened.toSet(), {url});
        expect(find.text('Check store subscriptions'), findsNothing);
        expect(find.text('open'), findsOneWidget);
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
}
