import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// The `collection-purchase` edge function as the phone speaks to it
/// (CONTRACT §3.2): POST `{action, ...}`, a 202 while the store has not
/// reported the transaction, `{code}` on a refusal.

class _Transport {
  _Transport(this.answer);

  final CollectionPurchaseReply Function(Map<String, dynamic> body, int call)
  answer;
  final bodies = <Map<String, dynamic>>[];

  Future<CollectionPurchaseReply> call(Map<String, dynamic> body) async {
    bodies.add(body);
    return answer(body, bodies.length);
  }
}

CollectionPurchaseClient _client(
  _Transport transport, [
  List<Duration>? slept,
]) => CollectionPurchaseClient(
  transport: transport.call,
  sleep: (d) async => slept?.add(d),
);

const _granted = CollectionPurchaseReply(200, {
  'granted': true,
  'collection': {
    'id': 'c1',
    'slug': 'najdorf',
    'title': 'The Najdorf',
    'cover_url': 'https://x/c.png',
  },
});

const _pending = CollectionPurchaseReply(202, {'pending': true});

void main() {
  test(
    'status sends the collection and channel and reads every field',
    () async {
      final t = _Transport(
        (_, _) => const CollectionPurchaseReply(200, {
          'mode': 'paid_discount',
          'owned': false,
          'sales_open': true,
          'premium_eligible': false,
          'viewer_price': 'full',
          'product_id': 'col_2999',
          'usd_cents': 2999,
          'full': {'product_id': 'col_2999', 'usd_cents': 2999},
          'premium': {'product_id': 'col_1999', 'usd_cents': 1999},
          'credit': null,
          'collection': {'id': 'c1', 'slug': 'najdorf', 'title': 'The Najdorf'},
        }),
      );
      final status = await _client(
        t,
      ).status('najdorf', CollectionSalesChannel.appStore);
      expect(t.bodies.single, {
        'action': 'status',
        'collection': 'najdorf',
        'channel': 'app_store',
      });
      expect(status.mode, CollectionMode.paidDiscount);
      expect(status.isForSale, isTrue);
      expect(status.salesOpen, isTrue);
      expect(status.viewerPrice, CollectionViewerPrice.full);
      expect(status.productId, 'col_2999');
      expect(status.premium!.productId, 'col_1999');
      expect(status.credit, isNull);
      expect(status.collection!.slug, 'najdorf');
    },
  );

  test(
    'status: premium_or_paid and premium_included (contract 11.1)',
    () async {
      Future<CollectionPurchaseStatus> read(bool included) => _client(
        _Transport(
          (_, _) => CollectionPurchaseReply(200, {
            'mode': 'premium_or_paid',
            'owned': false,
            'sales_open': true,
            'premium_eligible': false,
            'premium_included': included,
            'viewer_price': 'full',
            'product_id': 'col_2999',
            'usd_cents': 2999,
            'full': {'product_id': 'col_2999', 'usd_cents': 2999},
            'premium': null,
            'credit': null,
          }),
        ),
      ).status('x', CollectionSalesChannel.appStore);
      final free = await read(false);
      expect(free.mode, CollectionMode.premiumOrPaid);
      expect(free.isForSale, isTrue);
      expect(free.premiumIncluded, isFalse);
      expect(free.premium, isNull);
      expect((await read(true)).premiumIncluded, isTrue);
      // A function from before 11.1 does not say: not included.
      final old = await _client(
        _Transport(
          (_, _) => const CollectionPurchaseReply(200, {'mode': 'paid'}),
        ),
      ).status('x', CollectionSalesChannel.appStore);
      expect(old.premiumIncluded, isFalse);
    },
  );

  test('a premium_included refusal says so', () async {
    final t = _Transport(
      (_, _) =>
          const CollectionPurchaseReply(409, {'code': 'premium_included'}),
    );
    await expectLater(
      _client(t).intent('x', CollectionSalesChannel.appStore),
      throwsA(
        isA<CollectionPurchaseException>().having(
          (e) => e.premiumIncluded,
          'premiumIncluded',
          isTrue,
        ),
      ),
    );
  });

  test('intent: a store purchase to make, or a grant from a credit', () async {
    var credit = false;
    final t = _Transport(
      (_, _) => credit
          ? const CollectionPurchaseReply(200, {
              'granted': true,
              'via': 'credit',
              'collection': {'id': 'c1', 'slug': 'najdorf', 'title': 'x'},
            })
          : const CollectionPurchaseReply(200, {
              'intent_id': 'i1',
              'product_id': 'col_2999',
            }),
    );
    final client = _client(t);
    final created = await client.intent(
      'najdorf',
      CollectionSalesChannel.playStore,
    );
    expect(
      created,
      isA<CollectionIntentCreated>()
          .having((i) => i.intentId, 'intentId', 'i1')
          .having((i) => i.productId, 'productId', 'col_2999'),
    );
    expect(t.bodies.single['channel'], 'play_store');
    credit = true;
    expect(
      await client.intent('najdorf', CollectionSalesChannel.playStore),
      isA<CollectionIntentGranted>().having((g) => g.via, 'via', 'credit'),
    );
  });

  test('a 409 is thrown with its code', () async {
    for (final code in [
      'already_owned',
      'not_for_sale',
      'sales_closed',
      'premium_included',
    ]) {
      final t = _Transport(
        (_, _) => CollectionPurchaseReply(409, {'code': code}),
      );
      await expectLater(
        _client(t).intent('x', CollectionSalesChannel.appStore),
        throwsA(
          isA<CollectionPurchaseException>()
              .having((e) => e.code, 'code', code)
              .having((e) => e.isTransient, 'isTransient', isFalse),
        ),
      );
    }
    final t = _Transport(
      (_, _) =>
          const CollectionPurchaseReply(401, {'code': 'sign_in_required'}),
    );
    await expectLater(
      _client(t).status('x', CollectionSalesChannel.appStore),
      throwsA(
        isA<CollectionPurchaseException>().having(
          (e) => e.signInRequired,
          'signInRequired',
          isTrue,
        ),
      ),
    );
  });

  test('claim sends the intent and the transaction', () async {
    final t = _Transport((_, _) => _granted);
    final result = await _client(t).claim('i1', 'GPA.1234');
    expect(t.bodies.single, {
      'action': 'claim',
      'intent_id': 'i1',
      'transaction_id': 'GPA.1234',
    });
    expect(
      result,
      isA<CollectionClaimGranted>().having(
        (g) => g.collection!.coverUrl,
        'cover',
        'https://x/c.png',
      ),
    );
  });

  group('claim with retry', () {
    test('202 twice, then granted: waits 1 s and 2 s', () async {
      final slept = <Duration>[];
      final t = _Transport((_, call) => call < 3 ? _pending : _granted);
      final result = await _client(t, slept).claimWithRetry('i1', 't1');
      expect(result, isA<CollectionClaimGranted>());
      expect(t.bodies, hasLength(3));
      expect(slept, [const Duration(seconds: 1), const Duration(seconds: 2)]);
    });

    test('pending all the way: six tries over 1, 2, 4, 8 and 16 s', () async {
      final slept = <Duration>[];
      final t = _Transport((_, _) => _pending);
      final result = await _client(t, slept).claimWithRetry('i1', 't1');
      expect(result, isA<CollectionClaimPending>());
      expect(t.bodies, hasLength(6));
      expect(slept, kCollectionClaimBackoff);
      expect(slept.map((d) => d.inSeconds), [1, 2, 4, 8, 16]);
    });

    test('no answer, then granted: a server error is retried', () async {
      final t = _Transport(
        (_, call) => call == 1
            ? const CollectionPurchaseReply(503, {'code': 'unavailable'})
            : _granted,
      );
      expect(
        await _client(t, []).claimWithRetry('i1', 't1'),
        isA<CollectionClaimGranted>(),
      );
      expect(t.bodies, hasLength(2));
    });

    test('a refusal is thrown at once', () async {
      final t = _Transport(
        (_, _) => const CollectionPurchaseReply(409, {
          'code': 'transaction_not_found',
        }),
      );
      await expectLater(
        _client(t, []).claimWithRetry('i1', 't1'),
        throwsA(isA<CollectionPurchaseException>()),
      );
      expect(t.bodies, hasLength(1));
    });
  });

  test('reconcile reads what it granted and the credits it left', () async {
    final t = _Transport(
      (_, _) => const CollectionPurchaseReply(200, {
        'granted': [
          {'id': 'c1', 'slug': 'najdorf', 'title': 'The Najdorf'},
        ],
        'credits': 2,
      }),
    );
    final result = await _client(t).reconcile(CollectionSalesChannel.appStore);
    expect(t.bodies.single, {'action': 'reconcile', 'channel': 'app_store'});
    expect(result.grants('najdorf'), isTrue);
    expect(result.grants('c1'), isTrue);
    expect(result.grants('other'), isFalse);
    expect(result.credits, 2);
  });
}
