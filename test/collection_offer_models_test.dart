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
  });

  group('the offers channel', () {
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
