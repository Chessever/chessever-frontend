import 'dart:convert';
import 'dart:typed_data';

import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/collections/collections_data.dart'
    show CollectionsRepository;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Paid collections on the wire (CONTRACT §2.3 and §4): the additive
/// `offer`, the per-viewer `owned` and `viewerPrice`, the
/// `purchase_required` refusal, and the `offers=<channel>` every
/// collections read carries. A server that sends no offer reads exactly as
/// before.

class _Recorder implements HttpClientAdapter {
  _Recorder(this.answer);

  final (int, Object) Function(RequestOptions options) answer;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = answer(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _ok(Object? data) => {'status': 'success', 'data': data};

GamebaseRepository _api(_Recorder http) => GamebaseRepository(
  Dio()..httpClientAdapter = http,
  baseUrl: 'https://gamebase.test',
  apiKey: 'test',
);

void main() {
  tearDown(() {
    debugCollectionSalesChannelOverride = null;
    debugNoCollectionSalesChannel = false;
  });

  group('the models', () {
    test('a row from a server without offers reads exactly as before', () {
      final premium = Collection.fromJson({
        'id': 'c1',
        'slug': 'legacy',
        'kind': 'book',
        'title': 'Legacy',
        'access': 'premium',
        'contentLocked': true,
        'lockReason': 'premium_required',
      });
      expect(premium.offer, isNull);
      expect(premium.owned, isNull);
      expect(premium.viewerPrice, isNull);
      expect(premium.mode, CollectionMode.premium);
      expect(premium.isPaid, isFalse);
      expect(premium.isPremium, isTrue);
      expect(premium.lockedForPurchase, isFalse);

      final free = Collection.fromJson({
        'id': 'c2',
        'slug': 'free',
        'title': 'Free',
        'access': 'free',
      });
      expect(free.mode, CollectionMode.free);
      expect(free.offer, isNull);

      // No access at all: Premium, as gamebase 1.16 defaults it.
      expect(
        Collection.fromJson({'id': 'c3', 'title': 'x'}).mode,
        CollectionMode.premium,
      );
    });

    test('an offer carries the mode and both ladder prices', () {
      final c = Collection.fromJson({
        'id': 'c1',
        'slug': 'najdorf',
        'kind': 'book',
        'title': 'The Najdorf',
        // The legacy access keeps its meaning: a paid mode reads Premium.
        'access': 'premium',
        'offer': {
          'mode': 'paid_discount',
          'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
          'premiumPrice': {
            'tier': 2,
            'productId': 'col_1999',
            'usdCents': 1999,
          },
        },
        'owned': false,
        'viewerPrice': 'full',
        'contentLocked': true,
        'lockReason': 'purchase_required',
      });
      expect(c.access, CollectionAccess.premium);
      expect(c.mode, CollectionMode.paidDiscount);
      expect(c.mode.apiValue, 'paid_discount');
      expect(c.isPaid, isTrue);
      expect(
        c.offer!.price,
        const CollectionPrice(tier: 3, productId: 'col_2999', usdCents: 2999),
      );
      expect(c.offer!.premiumPrice!.productId, 'col_1999');
      expect(c.owned, isFalse);
      expect(c.viewerPrice, CollectionViewerPrice.full);
      expect(c.lockedForPurchase, isTrue);
    });

    test('paid has no Premium price; free and premium carry no price', () {
      final paid = CollectionOffer.fromJson({
        'mode': 'paid',
        'price': {'tier': 1, 'productId': 'col_0999', 'usdCents': 999},
        'premiumPrice': {'tier': 1, 'productId': 'col_0999', 'usdCents': 999},
      })!;
      expect(paid.mode, CollectionMode.paid);
      expect(paid.price!.usdCents, 999);
      expect(paid.premiumPrice, isNull);

      final premium = CollectionOffer.fromJson({
        'mode': 'premium',
        'price': {'tier': 1, 'productId': 'col_0999', 'usdCents': 999},
      })!;
      expect(premium.price, isNull);

      expect(
        CollectionOffer.fromJson({'mode': 'free'})!.mode,
        CollectionMode.free,
      );
    });

    test('premium_or_paid: a paid mode with one price that Premium opens '
        '(contract 11.1)', () {
      final c = Collection.fromJson({
        'id': 'c1',
        'slug': 'pop',
        'kind': 'book',
        'title': 'Premium or paid',
        // Legacy access reads Premium: an older app shows the Premium popup.
        'access': 'premium',
        'offer': {
          'mode': 'premium_or_paid',
          'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
          'premiumPrice': {
            'tier': 2,
            'productId': 'col_1999',
            'usdCents': 1999,
          },
        },
      });
      expect(c.mode, CollectionMode.premiumOrPaid);
      expect(c.mode.apiValue, 'premium_or_paid');
      expect(c.isPaid, isTrue);
      expect(c.mode.includedWithPremium, isTrue);
      expect(c.isPremium, isTrue);
      expect(c.offer!.price!.usdCents, 2999);
      // Only paid_discount has a Premium price.
      expect(c.offer!.premiumPrice, isNull);
      expect(CollectionMode.tryParse('PREMIUM_OR_PAID'), c.mode);
      for (final mode in CollectionMode.values) {
        expect(CollectionMode.tryParse(mode.apiValue), mode);
        expect(
          mode.includedWithPremium,
          mode == CollectionMode.premiumOrPaid,
          reason: mode.name,
        );
      }
      expect(CollectionMode.paid.includedWithPremium, isFalse);
      expect(CollectionMode.premium.isPaid, isFalse);
    });

    test('an unknown mode falls back to the legacy access', () {
      final c = Collection.fromJson({
        'id': 'c1',
        'title': 'x',
        'access': 'premium',
        'offer': {'mode': 'rental'},
      });
      expect(c.offer, isNull);
      expect(c.mode, CollectionMode.premium);
    });

    test('a price missing a field is no price', () {
      expect(CollectionPrice.fromJson({'tier': 3, 'usdCents': 2999}), isNull);
      expect(
        CollectionPrice.fromJson({'tier': 3, 'productId': 'col_2999'}),
        isNull,
      );
      expect(CollectionPrice.fromJson('col_2999'), isNull);
    });

    test('the list price reads in US dollars', () {
      String usd(int cents) =>
          CollectionPrice(tier: 1, productId: 'x', usdCents: cents).usdText;
      expect(usd(999), r'$9.99');
      expect(usd(2999), r'$29.99');
      expect(usd(39999), r'$399.99');
    });

    test('purchase_required is a purchase gate, never a Premium one', () {
      final error = unwrapThrows({
        'status': 'error',
        'error': {
          'message': 'This collection is sold separately.',
          'code': 'purchase_required',
        },
      });
      expect(error.isPurchaseGate, isTrue);
      expect(error.isPremiumGate, isFalse);
      expect(error.isSignInGate, isFalse);
    });

    test('withVerdict keeps the row and replaces only the verdict', () {
      final row = Collection.fromJson({
        'id': 'c1',
        'slug': 'feed-row',
        'title': 'Feed row',
        'access': 'premium',
      });
      final locked = row.withVerdict(
        contentLocked: true,
        lockReason: kCollectionLockPurchaseRequired,
      );
      expect(locked.slug, 'feed-row');
      expect(locked.title, 'Feed row');
      expect(locked.contentLocked, isTrue);
      expect(locked.lockedForPurchase, isTrue);
    });
  });

  group('the offers channel', () {
    test('Android names play_store, iOS app_store, elsewhere nothing', () {
      debugCollectionSalesChannelOverride = CollectionSalesChannel.playStore;
      expect(currentCollectionSalesChannel()!.apiValue, 'play_store');
      debugCollectionSalesChannelOverride = CollectionSalesChannel.appStore;
      expect(currentCollectionSalesChannel()!.apiValue, 'app_store');
      debugNoCollectionSalesChannel = true;
      expect(currentCollectionSalesChannel(), isNull);
    });

    test('every collections read carries it', () async {
      debugCollectionSalesChannelOverride = CollectionSalesChannel.appStore;
      final http = _Recorder((o) {
        if (o.path.endsWith('/games')) {
          return (200, _ok({'items': [], 'total': 0}));
        }
        if (o.path.endsWith('/players')) return (200, _ok({'items': []}));
        if (o.path == '/api/collections') {
          return (200, _ok({'items': [], 'total': 0}));
        }
        if (o.path.endsWith('/for-event')) return (200, _ok({'books': []}));
        return (200, _ok({'id': 'b1', 'slug': 'b1', 'kind': 'book'}));
      });
      final repo = CollectionsRepository(_api(http), accessToken: () => 'jwt');
      await repo.fetchCollections();
      await repo.fetchCollection('b1');
      await repo.fetchGames('b1');
      await repo.fetchPlayableGames('b1');
      await repo.fetchPlayers('b1');
      await repo.fetchBooksForEvent(CollectionEventAnchors(groups: ['gb_1']));
      expect(http.requests, hasLength(6));
      for (final r in http.requests) {
        expect(r.uri.queryParameters['offers'], 'app_store', reason: r.path);
      }
    });

    test('off the phone stores nothing is sent', () async {
      debugNoCollectionSalesChannel = true;
      final http = _Recorder(
        (o) => (200, _ok({'id': 'b1', 'slug': 'b1', 'kind': 'book'})),
      );
      await CollectionsRepository(
        _api(http),
        accessToken: () => null,
      ).fetchCollection('b1');
      expect(
        http.requests.single.uri.queryParameters.containsKey('offers'),
        isFalse,
      );
    });

    test('a server that refuses the parameter is asked again without it, '
        'and not sent it again', () async {
      debugCollectionSalesChannelOverride = CollectionSalesChannel.playStore;
      final http = _Recorder((o) {
        if (o.uri.queryParameters.containsKey('offers')) {
          return (
            400,
            {
              'status': 'error',
              'error': {'message': 'Unrecognized key: offers'},
            },
          );
        }
        return (200, _ok({'id': 'b1', 'slug': 'b1', 'kind': 'book'}));
      });
      final repo = CollectionsRepository(_api(http), accessToken: () => null);
      final first = await repo.fetchCollection('b1');
      expect(first.slug, 'b1');
      await repo.fetchCollection('b1');
      expect(
        [for (final r in http.requests) r.uri.queryParameters['offers']],
        ['play_store', null, null],
      );
    });

    test('a 400 the parameter did not cause still surfaces', () async {
      debugCollectionSalesChannelOverride = CollectionSalesChannel.playStore;
      final http = _Recorder(
        (o) => (
          400,
          {
            'status': 'error',
            'error': {'message': 'Bad eco', 'code': 'validation_error'},
          },
        ),
      );
      final repo = CollectionsRepository(_api(http), accessToken: () => null);
      await expectLater(
        repo.fetchCollection('b1'),
        throwsA(isA<CollectionsRequestException>()),
      );
      // Asked once without it; the parameter is kept for later reads.
      await expectLater(
        repo.fetchCollection('b1'),
        throwsA(isA<CollectionsRequestException>()),
      );
      expect(
        [for (final r in http.requests) r.uri.queryParameters['offers']],
        ['play_store', null, 'play_store', null],
      );
    });

    test('a purchase refusal surfaces as the purchase gate', () async {
      debugCollectionSalesChannelOverride = CollectionSalesChannel.playStore;
      final http = _Recorder(
        (o) => (
          403,
          {
            'status': 'error',
            'error': {
              'message': 'This collection is sold separately.',
              'code': 'purchase_required',
            },
          },
        ),
      );
      final repo = CollectionsRepository(_api(http), accessToken: () => 'jwt');
      await expectLater(
        repo.fetchPlayableGames('b1'),
        throwsA(
          isA<CollectionsRequestException>()
              .having((e) => e.isPurchaseGate, 'isPurchaseGate', isTrue)
              .having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });
  });
}

CollectionsRequestException unwrapThrows(Object body) {
  try {
    unwrapCollectionsEnvelope(body, statusCode: 403);
  } on CollectionsRequestException catch (e) {
    return e;
  }
  throw StateError('expected a refusal');
}
