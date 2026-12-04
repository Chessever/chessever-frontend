import 'dart:async';

import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_client.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_store.dart';
import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show StoreProduct;

/// The phone's purchase of one collection, CONTRACT §4 steps 1 to 6:
/// status, the store's localized price, intent, the store purchase, the
/// persisted pair, and the claim. The re-read until the collection opens
/// (step 7) and the celebration (step 8) belong to the caller, which knows
/// the page.

/// One collection product as the store lists it.
@immutable
class CollectionStoreProduct {
  const CollectionStoreProduct({
    required this.productId,
    required this.priceString,
    this.native,
  });

  final String productId;

  /// The store's own localized price ("€27,99"). The app never shows the
  /// ladder's US dollars in the buy popup.
  final String priceString;

  /// The SDK's product, handed back to the store to buy it.
  final Object? native;
}

/// The store side of a collection purchase: RevenueCat in the app, a fake in
/// tests.
abstract interface class CollectionStore {
  Future<CollectionStoreProduct?> loadProduct(String productId);
  Future<CollectionStorePurchase> purchase(CollectionStoreProduct product);

  /// Hands unfinished store transactions to RevenueCat.
  Future<void> syncPurchases();

  /// This account's collection transactions in the SDK's cache.
  Future<Set<String>> collectionTransactionIds();
}

class RevenueCatCollectionStore implements CollectionStore {
  RevenueCatCollectionStore([RevenueCatService? service])
    : _service = service ?? RevenueCatService();

  final RevenueCatService _service;

  @override
  Future<CollectionStoreProduct?> loadProduct(String productId) async {
    final product = await _service.loadCollectionProduct(productId);
    if (product == null) return null;
    return CollectionStoreProduct(
      productId: product.identifier,
      priceString: product.priceString,
      native: product,
    );
  }

  @override
  Future<CollectionStorePurchase> purchase(CollectionStoreProduct product) {
    final native = product.native;
    if (native is! StoreProduct) {
      return Future.value(const CollectionStoreFailed('no_product'));
    }
    return _service.purchaseCollectionProduct(native);
  }

  @override
  Future<void> syncPurchases() =>
      _service.syncStoreTransactionsForCollections();

  @override
  Future<Set<String>> collectionTransactionIds() =>
      _service.collectionTransactionIds();
}

/// Records the funnel in Amplitude only. Revenue is counted on the server,
/// so nothing here reaches AppsFlyer (CONTRACT §4, Analytics).
typedef CollectionPurchaseAnalytics =
    void Function(String event, Map<String, Object?> properties);

void amplitudeCollectionPurchaseAnalytics(
  String event,
  Map<String, Object?> properties,
) {
  final cleaned = {
    for (final e in properties.entries)
      if (e.value != null) e.key: e.value,
  };
  unawaited(
    AnalyticsService.instance.trackEvent(
      event,
      properties: cleaned,
      forwardToAppsFlyer: false,
    ),
  );
  // CONTRACT §11.5 names the funnel's end "Completed", as desktop sends it;
  // "Collection Purchased" (§4) stays for the dashboards built on it.
  if (event == kCollectionPurchased) {
    unawaited(
      AnalyticsService.instance.trackEvent(
        kCollectionPurchaseCompleted,
        properties: cleaned,
        forwardToAppsFlyer: false,
      ),
    );
  }
}

const String kCollectionPurchasePopupShown = 'Collection Purchase Popup Shown';
const String kCollectionPurchaseStarted = 'Collection Purchase Started';
const String kCollectionPurchased = 'Collection Purchased';
const String kCollectionPurchaseCompleted = 'Collection Purchase Completed';
const String kCollectionPurchaseFailed = 'Collection Purchase Failed';

/// What the buy popup shows: the server's status with the store's prices.
@immutable
class CollectionPurchaseQuote {
  const CollectionPurchaseQuote({
    required this.status,
    this.buy,
    this.full,
    this.premium,
    this.storeUnavailable = false,
  });

  final CollectionPurchaseStatus status;

  /// The product this reader buys, at the price the server set for them.
  final CollectionStoreProduct? buy;

  /// The full price's product (a discount's "without Premium" line).
  final CollectionStoreProduct? full;

  /// The Premium price's product (a discount's "Premium members pay").
  final CollectionStoreProduct? premium;

  /// The store did not list the product to buy: a retry, never a price.
  final bool storeUnavailable;

  bool get owned => status.owned;
  bool get forSale => status.isForSale;
  bool get salesOpen => status.salesOpen;
  bool get hasCredit => status.credit != null;
  bool get discount => status.mode == CollectionMode.paidDiscount;

  /// Premium opens it free; the popup offers Get Premium beside Buy.
  bool get includedWithPremium => status.mode == CollectionMode.premiumOrPaid;

  /// This reader's Premium already opens it: nothing to buy.
  bool get premiumIncluded => status.premiumIncluded;

  /// The server charges this reader the Premium price.
  bool get premiumPrice => status.viewerPrice == CollectionViewerPrice.premium;
}

/// How one tap on Buy (or Restore) ended.
enum CollectionBuyResult {
  /// The server granted the collection (a purchase, a credit, a restore, or
  /// one the reader already owned).
  granted,

  /// The store charged the reader and the server has not credited it yet:
  /// "Your payment went through. It unlocks as soon as the store confirms
  /// it." The pair stays persisted for the next start.
  awaitingStore,

  /// The store holds the payment for approval.
  paymentPending,

  cancelled,

  /// The store would not list or sell the product.
  storeUnavailable,

  /// "Sales are paused."
  salesClosed,

  /// The collection is no longer sold separately.
  notForSale,

  /// The reader's Premium already opens it (premium_or_paid): nothing was
  /// bought, and the collection opens.
  premiumIncluded,

  /// The reader needs a permanent account first.
  signInRequired,

  /// Restore found nothing for this collection.
  nothingToRestore,

  /// Restore found a purchase credit: the popup offers it.
  creditAvailable,

  failed,
}

class CollectionPurchaseFlow {
  CollectionPurchaseFlow({
    required this.client,
    required this.store,
    required this.ledger,
    required this.channel,
    required this.userId,
    this.analytics = amplitudeCollectionPurchaseAnalytics,
    this.surface = 'collection_purchase',
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final CollectionPurchaseClient client;
  final CollectionStore store;
  final CollectionPurchaseStore ledger;
  final CollectionSalesChannel channel;

  /// The signed-in account, or null for a guest.
  final String? Function() userId;
  final CollectionPurchaseAnalytics analytics;

  /// Where the purchase began, for the funnel's `surface` (CONTRACT §11.5).
  final String surface;
  final DateTime Function() _now;

  /// The key the function knows the collection by.
  static String keyOf(Collection c) => c.slug.isNotEmpty ? c.slug : c.id;

  Map<String, Object?> _props(Collection c, [CollectionPurchaseQuote? quote]) =>
      {
        'collection_id': c.id.isEmpty ? null : c.id,
        'collection_slug': c.slug,
        'mode': (quote?.status.mode ?? c.mode).apiValue,
        'channel': channel.apiValue,
        // The ledger's provider: a phone buys through its own store.
        'provider': channel.apiValue,
        'surface': surface,
        if (quote != null) ...{
          'product_id': quote.status.productId,
          'price_tier':
              collectionTierOfProduct(quote.status.productId) ??
              c.offer?.price?.tier,
          'price_kind': quote.status.viewerPrice?.name,
          'usd_cents': quote.status.usdCents,
        },
      };

  /// Step 1 and 2: the server's status, then the store's listing of each
  /// product the popup names.
  Future<CollectionPurchaseQuote> quote(Collection c) async {
    final status = await client.status(keyOf(c), channel);
    if (!status.isForSale ||
        status.owned ||
        status.premiumIncluded ||
        !status.salesOpen) {
      return CollectionPurchaseQuote(status: status);
    }
    final buyId = status.productId;
    final fullId = status.full?.productId;
    final premiumId = status.premium?.productId;
    final ids = {?buyId, ?fullId, ?premiumId};
    final listed = <String, CollectionStoreProduct?>{};
    await Future.wait([
      for (final id in ids)
        store.loadProduct(id).then((p) => listed[id] = p, onError: (_) => null),
    ]);
    final buy = buyId == null ? null : listed[buyId];
    return CollectionPurchaseQuote(
      status: status,
      buy: buy,
      full: fullId == null ? null : listed[fullId],
      premium: premiumId == null ? null : listed[premiumId],
      // A credit buys without the store, so it never waits on it.
      storeUnavailable: buy == null && status.credit == null,
    );
  }

  /// Steps 3 to 6. [quote] is what the popup showed.
  Future<CollectionBuyResult> buy(
    Collection c,
    CollectionPurchaseQuote quote, {
    bool retried = false,
  }) async {
    final user = userId();
    if (user == null) return CollectionBuyResult.signInRequired;
    final props = _props(c, quote);
    if (!retried) analytics(kCollectionPurchaseStarted, props);
    CollectionBuyResult fail(String reason, CollectionBuyResult result) {
      analytics(kCollectionPurchaseFailed, {...props, 'reason': reason});
      return result;
    }

    final CollectionPurchaseIntent intent;
    try {
      intent = await client.intent(keyOf(c), channel);
    } on CollectionPurchaseException catch (e) {
      if (e.alreadyOwned) {
        analytics(kCollectionPurchased, {...props, 'via': 'already_owned'});
        return CollectionBuyResult.granted;
      }
      if (e.premiumIncluded) {
        return fail(e.code, CollectionBuyResult.premiumIncluded);
      }
      if (e.salesClosed) return fail(e.code, CollectionBuyResult.salesClosed);
      if (e.notForSale) return fail(e.code, CollectionBuyResult.notForSale);
      if (e.signInRequired) {
        return fail(e.code, CollectionBuyResult.signInRequired);
      }
      return fail(e.code, CollectionBuyResult.failed);
    } catch (e) {
      return fail('intent_error', CollectionBuyResult.failed);
    }

    switch (intent) {
      case CollectionIntentGranted(:final via):
        analytics(kCollectionPurchased, {...props, 'via': via});
        return CollectionBuyResult.granted;
      case CollectionIntentCreated(:final intentId, :final productId):
        var product = quote.buy;
        if (product == null || product.productId != productId) {
          // The price changed since the popup opened: buy what the server
          // asks for, never the product the popup showed.
          product = await store.loadProduct(productId);
        }
        if (product == null) {
          return fail(
            'store_unavailable',
            CollectionBuyResult.storeUnavailable,
          );
        }
        final pending = UnclaimedCollectionPurchase(
          userId: user,
          intentId: intentId,
          productId: productId,
          collection: keyOf(c),
          createdAt: _now(),
        );
        // Written before the store sheet opens: an app killed under it
        // still reconciles at the next start.
        await ledger.remember(pending);
        final outcome = await store.purchase(product);
        switch (outcome) {
          case CollectionStorePurchased(:final transactionId):
            if (transactionId.isEmpty) {
              return _reconcileFor(c, props, intentId);
            }
            await ledger.remember(pending.withTransaction(transactionId));
            return _claim(c, props, user, intentId, transactionId);
          case CollectionStorePending():
            // Kept without a transaction: the server's reconcile (or the
            // store webhook) credits it once the store approves.
            return fail('payment_pending', CollectionBuyResult.paymentPending);
          case CollectionStoreCancelled():
            await ledger.forget(intentId);
            return CollectionBuyResult.cancelled;
          case CollectionStoreAlreadyPurchased():
            await ledger.forget(intentId);
            if (retried) {
              return fail('already_purchased', CollectionBuyResult.failed);
            }
            await store.syncPurchases();
            final reconciled = await _reconcileQuietly();
            if (reconciled != null && reconciled.grants(keyOf(c))) {
              analytics(kCollectionPurchased, {...props, 'via': 'reconcile'});
              return CollectionBuyResult.granted;
            }
            return buy(c, quote, retried: true);
          case CollectionStoreFailed(:final code):
            await ledger.forget(intentId);
            return fail(code, CollectionBuyResult.storeUnavailable);
        }
    }
  }

  Future<CollectionBuyResult> _claim(
    Collection c,
    Map<String, Object?> props,
    String user,
    String intentId,
    String transactionId,
  ) async {
    try {
      final result = await client.claimWithRetry(intentId, transactionId);
      if (result is CollectionClaimGranted) {
        await ledger.forget(intentId);
        await ledger.confirm(user, [transactionId]);
        analytics(kCollectionPurchased, {...props, 'via': 'store'});
        return CollectionBuyResult.granted;
      }
      analytics(kCollectionPurchaseFailed, {
        ...props,
        'reason': 'claim_pending',
      });
      return CollectionBuyResult.awaitingStore;
    } on CollectionPurchaseException catch (e) {
      // A refusal for good: the server's reconcile and the store webhook
      // still see the transaction, so nothing of the reader's is lost.
      await ledger.forget(intentId);
      analytics(kCollectionPurchaseFailed, {...props, 'reason': e.code});
      return CollectionBuyResult.awaitingStore;
    }
  }

  Future<CollectionBuyResult> _reconcileFor(
    Collection c,
    Map<String, Object?> props,
    String intentId,
  ) async {
    final reconciled = await _reconcileQuietly();
    if (reconciled != null && reconciled.grants(keyOf(c))) {
      await ledger.forget(intentId);
      analytics(kCollectionPurchased, {...props, 'via': 'reconcile'});
      return CollectionBuyResult.granted;
    }
    return CollectionBuyResult.awaitingStore;
  }

  Future<CollectionReconcileResult?> _reconcileQuietly() async {
    try {
      final result = await client.reconcile(channel);
      final user = userId();
      if (user != null) {
        // Every collection transaction the server has now seen.
        await ledger.confirm(user, await store.collectionTransactionIds());
      }
      return result;
    } catch (e) {
      debugPrint('[CollectionPurchase] reconcile failed: $e');
      return null;
    }
  }

  /// The popup's "Restore purchase": the server matches this account's
  /// store purchases it has not recorded yet.
  Future<CollectionBuyResult> restore(Collection c) async {
    if (userId() == null) return CollectionBuyResult.signInRequired;
    final result = await _reconcileQuietly();
    if (result == null) return CollectionBuyResult.failed;
    if (result.grants(keyOf(c)) || result.grants(c.id)) {
      analytics(kCollectionPurchased, {..._props(c), 'via': 'restore'});
      return CollectionBuyResult.granted;
    }
    if (result.credits > 0) return CollectionBuyResult.creditAvailable;
    return CollectionBuyResult.nothingToRestore;
  }
}

/// The ladder tier of a store product id (`col_2999` → 3, `mac_col_0999` →
/// 1), or null off the ladder. For analytics only: the server prices.
int? collectionTierOfProduct(String? productId) {
  final match = RegExp(r'^(?:mac_)?col_(\d{4,5})$').firstMatch(productId ?? '');
  if (match == null) return null;
  final cents = int.parse(match.group(1)!);
  if (cents < 999 || (cents - 999) % 1000 != 0) return null;
  final tier = (cents - 999) ~/ 1000 + 1;
  return tier <= 40 ? tier : null;
}
