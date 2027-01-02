import 'dart:async';
import 'dart:convert';

import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Whether the store SDK is ready is one state for the process, so these
  // tests share a file, in this order, and the file leaves it not ready.
  tearDownAll(
    () => RevenueCatService().markSdkConfigurationFailed(StateError('over')),
  );

  group('the store\'s offers', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://placeholder.supabase.co',
        publishableKey: 'placeholder-publishable-key',
      );
    });
    tearDownAll(() => Supabase.instance.dispose());

    test(
      'offerings are fetched when SDK readiness follows provider creation',
      () async {
        var getOfferingsCalls = 0;
        const channel = MethodChannel('purchases_flutter');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getOfferings') {
            getOfferingsCalls++;
            return <String, Object?>{
              'all': <String, Object?>{},
              'current': null,
            };
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final container = ProviderContainer();
        addTearDown(container.dispose);

        container.read(subscriptionProvider);
        expect(
          getOfferingsCalls,
          0,
          reason: 'the provider was created before SDK readiness',
        );

        // Complete configuration in the same turn, while the initial
        // not-configured fetch is still unwinding.
        RevenueCatService().markSdkReady();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(
          getOfferingsCalls,
          1,
          reason:
              'finishing Purchases.configure must re-run the offerings request',
        );
      },
    );

    test('a hanging offerings request becomes a retryable failure', () async {
      // Answered at the end: the service waits for the one it has asked.
      final request = Completer<Object?>();
      addTearDown(request.complete);
      var getOfferingsCalls = 0;
      const channel = MethodChannel('purchases_flutter');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) {
        if (call.method == 'getOfferings') {
          getOfferingsCalls++;
          return request.future;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      RevenueCatService().markSdkReady();
      final result = await RevenueCatService().fetchProducts(
        attempts: 3,
        requestTimeout: const Duration(milliseconds: 20),
      );

      expect(result.status, OfferingsFetchStatus.failure);
      expect(result.isRetryable, isTrue);
      expect(
        getOfferingsCalls,
        1,
        reason: 'a timed-out native request must not be duplicated in parallel',
      );
    });

    test(
      'an SDK configuration failure is terminal instead of loading forever',
      () async {
        final service = RevenueCatService();
        service.markSdkConfigurationFailed(StateError('configuration failed'));
        addTearDown(service.markSdkReady);

        final result = await service.fetchProducts();

        expect(result.status, OfferingsFetchStatus.failure);
        expect(result.isRetryable, isTrue);
      },
    );
  });

  test(
    'offerings reach state while backend entitlement request is hanging',
    () async {
      SharedPreferences.setMockInitialValues({});
      final entitlementRequestStarted = Completer<void>();
      final hangingResponse = Completer<http.Response>();
      await Supabase.initialize(
        url: 'https://placeholder.supabase.co',
        publishableKey: 'placeholder-publishable-key',
        httpClient: MockClient((request) {
          if (!entitlementRequestStarted.isCompleted) {
            entitlementRequestStarted.complete();
          }
          return hangingResponse.future;
        }),
      );
      addTearDown(() => Supabase.instance.dispose());
      final session = Session(
        accessToken: 'test-access-token',
        refreshToken: 'test-refresh-token',
        tokenType: 'bearer',
        expiresIn: 3600,
        user: const User(
          id: 'test-user',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-08-22T00:00:00Z',
        ),
      );
      await Supabase.instance.client.auth.recoverSession(
        jsonEncode(session.toJson()),
      );

      var getOfferingsCalls = 0;
      const channel = MethodChannel('purchases_flutter');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getOfferings':
            getOfferingsCalls++;
            final offering = _offeringJson();
            return <String, Object?>{
              'all': <String, Object?>{'current': offering},
              'current': offering,
            };
          case 'getCustomerInfo':
            throw PlatformException(code: 'not_needed_for_this_test');
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      RevenueCatService().markSdkReady();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(subscriptionProvider);

      await entitlementRequestStarted.future.timeout(
        const Duration(seconds: 2),
      );
      for (
        var i = 0;
        i < 10 && container.read(subscriptionProvider).products.isEmpty;
        i++
      ) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(getOfferingsCalls, 1);
      expect(
        container.read(subscriptionProvider).products,
        hasLength(1),
        reason:
            'RevenueCat prices must not wait for the unrelated entitlement call',
      );
      expect(
        container.read(subscriptionProvider).productsError,
        isNotNull,
        reason:
            'a partial catalog must terminate in an actionable state, not shimmer forever',
      );
      expect(
        container.read(subscriptionProvider).isLoading,
        isTrue,
        reason: 'the test proves the entitlement request is still unresolved',
      );
    },
  );
}

Map<String, Object?> _offeringJson() {
  final package = <String, Object?>{
    'identifier': r'$rc_annual',
    'packageType': 'ANNUAL',
    'product': <String, Object?>{
      'identifier': 'rc_chessever_annual',
      'description': 'ChessEver annual subscription',
      'title': 'ChessEver Annual',
      'price': 119.99,
      'priceString': r'$119.99',
      'currencyCode': 'USD',
      'introPrice': null,
      'discounts': null,
      'productCategory': null,
      'defaultOption': null,
      'subscriptionOptions': null,
      'presentedOfferingContext': null,
      'subscriptionPeriod': 'P1Y',
    },
    'presentedOfferingContext': <String, Object?>{
      'offeringIdentifier': 'rc_chessever_premium',
      'placementIdentifier': null,
      'targetingContext': null,
    },
  };
  return <String, Object?>{
    'identifier': 'rc_chessever_premium',
    'serverDescription': 'ChessEver Premium',
    'metadata': <String, Object?>{},
    'availablePackages': <Object?>[package],
    'lifetime': null,
    'annual': package,
    'sixMonth': null,
    'threeMonth': null,
    'twoMonth': null,
    'monthly': null,
    'weekly': null,
    'webCheckoutUrl': null,
  };
}
