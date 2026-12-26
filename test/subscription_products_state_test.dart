import 'dart:async';

import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

void main() {
  test('unrelated subscription updates preserve the offerings error', () {
    final failed = SubscriptionState(
      productsError: "Couldn't load plans.",
      isLoadingProducts: false,
    );

    final entitlementUpdate = failed.copyWith(isLoading: false);

    expect(entitlementUpdate.productsError, "Couldn't load plans.");
  });

  test('an offerings retry can explicitly clear the previous error', () {
    final failed = SubscriptionState(
      productsError: "Couldn't load plans.",
      isLoadingProducts: false,
    );

    final retrying = failed.copyWith(
      clearProductsError: true,
      isLoadingProducts: true,
    );

    expect(retrying.productsError, isNull);
  });

  test('purchase errors classify real failures without swallowing user errors as cancels', () {
    final cancelled = classifyPurchaseError(
      PlatformException(code: '1', message: 'Purchase was cancelled.'),
    );
    expect(cancelled.isCancelled, isTrue);
    expect(cancelled.errorCode, 'purchaseCancelledError');

    final notAllowed = classifyPurchaseError(
      PlatformException(
        code: '3',
        message: 'The device or user is not allowed to make the purchase.',
      ),
    );
    expect(notAllowed.isCancelled, isFalse);
    expect(notAllowed.errorCode, 'purchaseNotAllowedError');
    expect(
      notAllowed.userMessage,
      'Purchases are not allowed on this store account or device.',
    );

    final alreadyOwned = classifyPurchaseError(
      PlatformException(
        code: '6',
        message: 'This product is already active for the user.',
      ),
    );
    expect(alreadyOwned.isCancelled, isFalse);
    expect(alreadyOwned.errorCode, 'productAlreadyPurchasedError');
    expect(
      alreadyOwned.userMessage,
      'You already own this plan. Tap Restore to unlock Premium.',
    );

    final network = classifyPurchaseError(
      PlatformException(code: '10', message: 'Error performing request.'),
    );
    expect(network.isCancelled, isFalse);
    expect(network.isPending, isFalse);
    expect(network.errorCode, 'networkError');
    expect(
      network.userMessage,
      'No connection to the store. Check your connection and try again.',
    );

    final timedOut = classifyPurchaseError(TimeoutException('timed out'));
    expect(timedOut.isCancelled, isFalse);
    expect(timedOut.errorCode, 'TimeoutException');
    expect(
      timedOut.userMessage,
      'No connection to the store. Check your connection and try again.',
    );

    final pending = classifyPurchaseError(
      PlatformException(code: '20', message: 'The payment is pending.'),
    );
    expect(pending.isCancelled, isFalse);
    expect(pending.isPending, isTrue);
    expect(pending.errorCode, 'paymentPendingError');
    expect(
      pending.userMessage,
      'Your payment is pending. Premium will unlock once the store approves it.',
    );

    final plainUserError = classifyPurchaseError(
      Exception('The device or user is not allowed to make the purchase.'),
    );
    expect(plainUserError.isCancelled, isFalse);
    expect(plainUserError.userMessage, kPurchaseFallbackMessage);

    final needsAccount = classifyPurchaseError(
      StateError('Sign in before making a purchase.'),
    );
    expect(needsAccount.isCancelled, isFalse);
    expect(needsAccount.errorCode, 'account_required');
    expect(needsAccount.userMessage, 'Sign in before making a purchase.');

    final directCode = classifyPurchaseError(
      PurchasesErrorCode.purchaseCancelledError,
    );
    expect(directCode.isCancelled, isTrue);
  });
}
