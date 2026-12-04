import 'dart:async';

import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_client.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_flow.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_recovery.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// The phone's purchase, end to end against fakes (CONTRACT §4 steps 1-6),
/// the reconcile at start, and how RevenueCat's errors read.

class FakeStore implements CollectionStore {
  final Map<String, String> prices = {
    'col_2999': '€29,99',
    'col_1999': '€19,99',
  };
  final List<CollectionStorePurchase> outcomes = [];
  final bought = <String>[];
  int syncs = 0;
  Set<String> transactions = {};

  @override
  Future<CollectionStoreProduct?> loadProduct(String productId) async {
    final price = prices[productId];
    return price == null
        ? null
        : CollectionStoreProduct(productId: productId, priceString: price);
  }

  @override
  Future<CollectionStorePurchase> purchase(
    CollectionStoreProduct product,
  ) async {
    bought.add(product.productId);
    return outcomes.isEmpty
        ? CollectionStorePurchased(
            transactionId: 'txn-${bought.length}',
            productId: product.productId,
          )
        : outcomes.removeAt(0);
  }

  @override
  Future<void> syncPurchases() async => syncs++;

  @override
  Future<Set<String>> collectionTransactionIds() async => transactions;
}

/// The edge function, by action.
class FakeServer {
  final calls = <Map<String, dynamic>>[];
  Map<String, Object?> status = {
    'mode': 'paid',
    'owned': false,
    'sales_open': true,
    'premium_eligible': false,
    'viewer_price': 'full',
    'product_id': 'col_2999',
    'usd_cents': 2999,
    'full': {'product_id': 'col_2999', 'usd_cents': 2999},
    'premium': null,
    'credit': null,
    'collection': {'id': 'c1', 'slug': 'najdorf', 'title': 'The Najdorf'},
  };
  CollectionPurchaseReply intent = const CollectionPurchaseReply(200, {
    'intent_id': 'i1',
    'product_id': 'col_2999',
  });
  List<CollectionPurchaseReply> claims = [];
  CollectionPurchaseReply reconcile = const CollectionPurchaseReply(200, {
    'granted': [],
    'credits': 0,
  });

  /// When set, the status answer waits for it (a slow function).
  Completer<void>? statusGate;

  Future<CollectionPurchaseReply> call(Map<String, dynamic> body) async {
    calls.add(body);
    if (body['action'] == 'status') await statusGate?.future;
    return switch (body['action']) {
      'status' => CollectionPurchaseReply(200, status),
      'intent' => intent,
      'claim' =>
        claims.isEmpty
            ? const CollectionPurchaseReply(200, {'granted': true})
            : claims.removeAt(0),
      'reconcile' => reconcile,
      _ => const CollectionPurchaseReply(400, {'code': 'bad_action'}),
    };
  }

  List<String> get actions => [for (final c in calls) c['action'] as String];
}

final _book = Collection.fromJson({
  'id': 'c1',
  'slug': 'najdorf',
  'kind': 'book',
  'title': 'The Najdorf',
  'access': 'premium',
  'offer': {
    'mode': 'paid',
    'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
  },
  'contentLocked': true,
  'lockReason': 'purchase_required',
});

void main() {
  late FakeServer server;
  late FakeStore store;
  late CollectionPurchaseStore ledger;
  late List<(String, Map<String, Object?>)> events;
  late CollectionPurchaseFlow flow;
  String? user;

  setUp(() {
    server = FakeServer();
    store = FakeStore();
    ledger = CollectionPurchaseStore(
      storage: MemoryCollectionPurchaseStorage(),
    );
    events = [];
    user = 'u1';
    flow = CollectionPurchaseFlow(
      client: CollectionPurchaseClient(
        transport: server.call,
        sleep: (_) async {},
      ),
      store: store,
      ledger: ledger,
      channel: CollectionSalesChannel.playStore,
      userId: () => user,
      analytics: (event, props) => events.add((event, props)),
    );
  });

  List<String> eventNames() => [for (final e in events) e.$1];

  group('quote', () {
    test('the store\'s localized price for what this reader buys', () async {
      final quote = await flow.quote(_book);
      expect(quote.buy!.priceString, '€29,99');
      expect(quote.storeUnavailable, isFalse);
      expect(server.calls.single, {
        'action': 'status',
        'collection': 'najdorf',
        'channel': 'play_store',
      });
    });

    test('owned, not for sale or paused: no store call', () async {
      server.status = {...server.status, 'owned': true};
      expect((await flow.quote(_book)).owned, isTrue);
      server.status = {...server.status, 'owned': false, 'mode': 'premium'};
      expect((await flow.quote(_book)).forSale, isFalse);
      server.status = {...server.status, 'mode': 'paid', 'sales_open': false};
      final paused = await flow.quote(_book);
      expect(paused.salesOpen, isFalse);
      expect(paused.buy, isNull);
    });

    test('premium_or_paid: one price; a Premium member\'s status asks the '
        'store for nothing', () async {
      server.status = {...server.status, 'mode': 'premium_or_paid'};
      final quote = await flow.quote(_book);
      expect(quote.forSale, isTrue);
      expect(quote.includedWithPremium, isTrue);
      expect(quote.discount, isFalse);
      expect(quote.premiumIncluded, isFalse);
      expect(quote.buy!.priceString, '€29,99');
      server.status = {...server.status, 'premium_included': true};
      final member = await flow.quote(_book);
      expect(member.premiumIncluded, isTrue);
      expect(member.buy, isNull);
    });

    test('a product the store does not list is a retry', () async {
      store.prices.clear();
      expect((await flow.quote(_book)).storeUnavailable, isTrue);
    });
  });

  group('buy', () {
    test('intent, store, claim: granted, nothing left persisted', () async {
      final quote = await flow.quote(_book);
      final result = await flow.buy(_book, quote);
      expect(result, CollectionBuyResult.granted);
      expect(server.actions, ['status', 'intent', 'claim']);
      expect(server.calls.last, {
        'action': 'claim',
        'intent_id': 'i1',
        'transaction_id': 'txn-1',
      });
      expect(store.bought, ['col_2999']);
      expect(await ledger.unclaimed('u1'), isEmpty);
      expect(await ledger.confirmedTransactions('u1'), {'txn-1'});
      expect(eventNames(), [kCollectionPurchaseStarted, kCollectionPurchased]);
      expect(events.last.$2['via'], 'store');
    });

    test('a credit grants with no store charge', () async {
      server.intent = const CollectionPurchaseReply(200, {
        'granted': true,
        'via': 'credit',
      });
      final result = await flow.buy(_book, await flow.quote(_book));
      expect(result, CollectionBuyResult.granted);
      expect(store.bought, isEmpty);
      expect(events.last.$2['via'], 'credit');
    });

    test('already owned is a grant', () async {
      server.intent = const CollectionPurchaseReply(409, {
        'code': 'already_owned',
      });
      expect(
        await flow.buy(_book, await flow.quote(_book)),
        CollectionBuyResult.granted,
      );
      expect(store.bought, isEmpty);
    });

    test('sales closed and not for sale are said as such', () async {
      final quote = await flow.quote(_book);
      server.intent = const CollectionPurchaseReply(409, {
        'code': 'sales_closed',
      });
      expect(await flow.buy(_book, quote), CollectionBuyResult.salesClosed);
      server.intent = const CollectionPurchaseReply(409, {
        'code': 'not_for_sale',
      });
      expect(await flow.buy(_book, quote), CollectionBuyResult.notForSale);
      expect(
        eventNames().where((e) => e == kCollectionPurchaseFailed),
        hasLength(2),
      );
    });

    test('premium_or_paid: a Premium member\'s 409 premium_included opens '
        'it, nothing bought', () async {
      final quote = await flow.quote(_book);
      server.intent = const CollectionPurchaseReply(409, {
        'code': 'premium_included',
      });
      expect(await flow.buy(_book, quote), CollectionBuyResult.premiumIncluded);
      expect(store.bought, isEmpty);
      expect(await ledger.unclaimed('u1'), isEmpty);
      expect(events.last.$1, kCollectionPurchaseFailed);
      expect(events.last.$2['reason'], 'premium_included');
    });

    test('the funnel carries price_tier, price_kind, provider and surface '
        '(contract 11.5)', () async {
      await flow.buy(_book, await flow.quote(_book));
      final started = events.first.$2;
      expect(started['collection_id'], 'c1');
      expect(started['price_tier'], 3);
      expect(started['price_kind'], 'full');
      expect(started['provider'], 'play_store');
      expect(started['surface'], 'collection_purchase');
      expect(events.last.$2['price_tier'], 3);
    });

    test('a new price buys what the server asks for', () async {
      final quote = await flow.quote(_book);
      server.intent = const CollectionPurchaseReply(200, {
        'intent_id': 'i2',
        'product_id': 'col_1999',
      });
      expect(await flow.buy(_book, quote), CollectionBuyResult.granted);
      expect(store.bought, ['col_1999']);
    });

    test(
      'the store still confirming: the pair stays for the next start',
      () async {
        server.claims = List.filled(
          6,
          const CollectionPurchaseReply(202, {'pending': true}),
          growable: true,
        );
        final result = await flow.buy(_book, await flow.quote(_book));
        expect(result, CollectionBuyResult.awaitingStore);
        final kept = await ledger.unclaimed('u1');
        expect(kept.single.intentId, 'i1');
        expect(kept.single.transactionId, 'txn-1');
        expect(server.actions.where((a) => a == 'claim'), hasLength(6));
      },
    );

    test('a pending payment keeps the intent without a transaction', () async {
      store.outcomes.add(const CollectionStorePending());
      final result = await flow.buy(_book, await flow.quote(_book));
      expect(result, CollectionBuyResult.paymentPending);
      final kept = await ledger.unclaimed('u1');
      expect(kept.single.transactionId, isNull);
      expect(server.actions, isNot(contains('claim')));
    });

    test('cancelled: forgotten, nothing claimed', () async {
      store.outcomes.add(const CollectionStoreCancelled());
      expect(
        await flow.buy(_book, await flow.quote(_book)),
        CollectionBuyResult.cancelled,
      );
      expect(await ledger.unclaimed('u1'), isEmpty);
      expect(eventNames(), [kCollectionPurchaseStarted]);
    });

    test('already purchased: sync, reconcile, then one more try', () async {
      store.outcomes.add(const CollectionStoreAlreadyPurchased());
      final result = await flow.buy(_book, await flow.quote(_book));
      expect(result, CollectionBuyResult.granted);
      expect(store.syncs, 1);
      expect(server.actions, [
        'status',
        'intent',
        'reconcile',
        'intent',
        'claim',
      ]);
      expect(store.bought, hasLength(2));
    });

    test('already purchased, and the reconcile granted it', () async {
      store.outcomes.add(const CollectionStoreAlreadyPurchased());
      server.reconcile = const CollectionPurchaseReply(200, {
        'granted': [
          {'id': 'c1', 'slug': 'najdorf', 'title': 'x'},
        ],
        'credits': 0,
      });
      expect(
        await flow.buy(_book, await flow.quote(_book)),
        CollectionBuyResult.granted,
      );
      expect(store.bought, hasLength(1));
    });

    test('already purchased twice: a failure, not a loop', () async {
      store.outcomes
        ..add(const CollectionStoreAlreadyPurchased())
        ..add(const CollectionStoreAlreadyPurchased());
      expect(
        await flow.buy(_book, await flow.quote(_book)),
        CollectionBuyResult.failed,
      );
      expect(store.syncs, 1);
    });

    test('a guest is asked to sign in', () async {
      user = null;
      expect(
        await flow.buy(_book, await flow.quote(_book)),
        CollectionBuyResult.signInRequired,
      );
    });
  });

  group('restore', () {
    test('granted, a credit, or nothing', () async {
      expect(await flow.restore(_book), CollectionBuyResult.nothingToRestore);
      server.reconcile = const CollectionPurchaseReply(200, {
        'granted': [],
        'credits': 1,
      });
      expect(await flow.restore(_book), CollectionBuyResult.creditAvailable);
      server.reconcile = const CollectionPurchaseReply(200, {
        'granted': [
          {'id': 'c1', 'slug': 'najdorf', 'title': 'x'},
        ],
        'credits': 0,
      });
      expect(await flow.restore(_book), CollectionBuyResult.granted);
      expect(events.last.$2['via'], 'restore');
    });
  });

  group('reconcile at start', () {
    CollectionPurchaseRecovery recovery() => CollectionPurchaseRecovery(
      client: CollectionPurchaseClient(transport: server.call),
      store: store,
      ledger: ledger,
      channel: CollectionSalesChannel.appStore,
    );

    test('nothing persisted and nothing new in the store: no call', () async {
      store.transactions = {'t-old'};
      await ledger.confirm('u1', ['t-old']);
      expect(await recovery().run('u1'), isFalse);
      expect(server.calls, isEmpty);
    });

    test('a persisted pair is claimed and forgotten', () async {
      await ledger.remember(
        UnclaimedCollectionPurchase(
          userId: 'u1',
          intentId: 'i9',
          productId: 'col_2999',
          collection: 'najdorf',
          createdAt: DateTime.now(),
          transactionId: 't9',
        ),
      );
      store.transactions = {'t9'};
      expect(await recovery().run('u1'), isTrue);
      expect(server.actions, ['claim']);
      expect(await ledger.unclaimed('u1'), isEmpty);
    });

    test('another account\'s pair is left alone', () async {
      await ledger.remember(
        UnclaimedCollectionPurchase(
          userId: 'u2',
          intentId: 'i9',
          productId: 'col_2999',
          collection: 'najdorf',
          createdAt: DateTime.now(),
          transactionId: 't9',
        ),
      );
      await recovery().run('u1');
      expect(server.calls, isEmpty);
      expect(await ledger.unclaimed('u2'), hasLength(1));
    });

    test('a store transaction never seen confirmed asks for a reconcile, '
        'once', () async {
      store.transactions = {'t-new'};
      await recovery().run('u1');
      expect(server.actions, ['reconcile']);
      await recovery().run('u1');
      expect(server.actions, ['reconcile']);
    });

    test('a pending payment asks for a reconcile', () async {
      await ledger.remember(
        UnclaimedCollectionPurchase(
          userId: 'u1',
          intentId: 'i5',
          productId: 'col_2999',
          collection: 'najdorf',
          createdAt: DateTime.now(),
        ),
      );
      server.reconcile = const CollectionPurchaseReply(200, {
        'granted': [
          {'id': 'c1', 'slug': 'najdorf', 'title': 'x'},
        ],
        'credits': 0,
      });
      expect(await recovery().run('u1'), isTrue);
      expect(server.actions, ['reconcile']);
      expect(await ledger.unclaimed('u1'), isEmpty);
    });

    test('a pair older than thirty days is given up', () async {
      await ledger.remember(
        UnclaimedCollectionPurchase(
          userId: 'u1',
          intentId: 'old',
          productId: 'col_2999',
          collection: 'najdorf',
          createdAt: DateTime.now().subtract(const Duration(days: 31)),
          transactionId: 't0',
        ),
      );
      expect(await ledger.unclaimed('u1'), isEmpty);
    });
  });

  group('RevenueCat errors for a collection product', () {
    CollectionStorePurchase read(PurchasesErrorCode code) =>
        RevenueCatService.collectionPurchaseOutcomeForError(
          PlatformException(code: '${code.index}', message: code.name),
        );

    test('cancel, pending and already purchased have their own outcome', () {
      expect(
        read(PurchasesErrorCode.purchaseCancelledError),
        isA<CollectionStoreCancelled>(),
      );
      expect(
        read(PurchasesErrorCode.paymentPendingError),
        isA<CollectionStorePending>(),
      );
      expect(
        read(PurchasesErrorCode.productAlreadyPurchasedError),
        isA<CollectionStoreAlreadyPurchased>(),
      );
    });

    test('anything else fails with its code', () {
      expect(
        read(PurchasesErrorCode.networkError),
        isA<CollectionStoreFailed>().having(
          (f) => f.code,
          'code',
          'networkError',
        ),
      );
      expect(
        read(PurchasesErrorCode.storeProblemError),
        isA<CollectionStoreFailed>().having(
          (f) => f.code,
          'code',
          'storeProblemError',
        ),
      );
      expect(
        RevenueCatService.collectionPurchaseOutcomeForError(
          StateError('Sign in before making a purchase.'),
        ),
        isA<CollectionStoreFailed>().having((f) => f.code, 'code', 'account'),
      );
      expect(
        RevenueCatService.collectionPurchaseOutcomeForError(
          PurchasesErrorCode.paymentPendingError,
        ),
        isA<CollectionStorePending>(),
      );
    });

    test('the analytics tier of a product id', () {
      expect(collectionTierOfProduct('col_0999'), 1);
      expect(collectionTierOfProduct('col_2999'), 3);
      expect(collectionTierOfProduct('mac_col_39999'), 40);
      expect(collectionTierOfProduct('col_40999'), isNull);
      expect(collectionTierOfProduct('col_1000'), isNull);
      expect(collectionTierOfProduct('premium_monthly'), isNull);
      expect(collectionTierOfProduct(null), isNull);
    });

    test('only ladder products are collection products', () {
      expect(isCollectionProductId('col_0999'), isTrue);
      expect(isCollectionProductId('col_39999'), isTrue);
      expect(isCollectionProductId('chessever_annual'), isFalse);
      expect(isCollectionProductId('mac_col_2999'), isFalse);
    });
  });
}
