import 'dart:convert';
import 'dart:typed_data';

import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/collections/collection_gate.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/collections/open_collection_game.dart';
import 'package:chessever2/screens/stories/story_models.dart'
    show storyMovesReadable;
import 'package:chessever2/screens/stories/story_viewer.dart'
    show ensureStoryCollectionAccess;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The one gate (CONTRACT §4): every way into a collection's games asks
/// collectionGateFor, which picks the Premium chooser or the buy popup by
/// the collection's mode, and routes a server's purchase_required to the
/// buy popup even when the row said nothing about a price.

Collection _row({
  String access = 'premium',
  String? mode,
  bool? locked,
  String? reason,
  bool? owned,
  String id = 'c1',
}) => Collection.fromJson({
  'id': id,
  'slug': 'slug-$id',
  'kind': 'book',
  'title': 'Book $id',
  'access': access,
  if (mode != null)
    'offer': {
      'mode': mode,
      if (mode == 'paid' ||
          mode == 'paid_discount' ||
          mode == 'premium_or_paid')
        'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
      if (mode == 'paid_discount')
        'premiumPrice': {'tier': 2, 'productId': 'col_1999', 'usdCents': 1999},
    },
  'contentLocked': ?locked,
  'lockReason': ?reason,
  'owned': ?owned,
});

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

const _purchaseRequired = {
  'status': 'error',
  'error': {
    'message': 'This collection is sold separately.',
    'code': 'purchase_required',
  },
};

void main() {
  setUp(
    () =>
        debugCollectionSalesChannelOverride = CollectionSalesChannel.playStore,
  );
  tearDown(() => debugCollectionSalesChannelOverride = null);

  group('collectionGateFor', () {
    test('free opens; Premium asks for Premium, as before', () {
      expect(collectionGateFor(_row(access: 'free')), CollectionGate.open);
      expect(
        collectionGateFor(_row(locked: true, reason: 'premium_required')),
        CollectionGate.premium,
      );
      // A list row has no verdict: Premium is asked for, as before.
      expect(collectionGateFor(_row()), CollectionGate.premium);
      expect(collectionGateFor(_row(locked: false)), CollectionGate.open);
    });

    test('paid and paid_discount ask for the purchase', () {
      for (final mode in ['paid', 'paid_discount']) {
        expect(
          collectionGateFor(
            _row(mode: mode, locked: true, reason: 'purchase_required'),
          ),
          CollectionGate.purchase,
          reason: mode,
        );
        // A list row of a paid collection: never the Premium chooser.
        expect(
          collectionGateFor(_row(mode: mode)),
          CollectionGate.purchase,
          reason: mode,
        );
        // Bought: the server opens it.
        expect(
          collectionGateFor(_row(mode: mode, locked: false, owned: true)),
          CollectionGate.open,
          reason: mode,
        );
      }
    });

    test('premium_or_paid: Premium opens it; everyone else buys; never an '
        'ad (contract 11.1)', () {
      // A free reader sees the buy popup, never the Premium chooser (whose
      // Watch ad would open it).
      expect(
        collectionGateFor(_row(mode: 'premium_or_paid')),
        CollectionGate.purchase,
      );
      expect(
        collectionGateFor(
          _row(
            mode: 'premium_or_paid',
            locked: true,
            reason: 'purchase_required',
          ),
        ),
        CollectionGate.purchase,
      );
      // A Premium subscriber opens a list row the server has not judged.
      expect(
        collectionGateFor(_row(mode: 'premium_or_paid'), subscribed: true),
        CollectionGate.open,
      );
      // The server's verdict still wins: it reads the subscription too.
      expect(
        collectionGateFor(
          _row(
            mode: 'premium_or_paid',
            locked: true,
            reason: 'purchase_required',
          ),
          subscribed: true,
        ),
        CollectionGate.purchase,
      );
      expect(
        collectionGateFor(_row(mode: 'premium_or_paid', locked: false)),
        CollectionGate.open,
      );
      // A buyer's ledger opens it, subscribed or not.
      expect(
        collectionGateFor(_row(mode: 'premium_or_paid'), ownedIds: {'c1'}),
        CollectionGate.open,
      );
      // Premium never opens paid or paid_discount.
      for (final mode in ['paid', 'paid_discount']) {
        expect(
          collectionGateFor(_row(mode: mode), subscribed: true),
          CollectionGate.purchase,
          reason: mode,
        );
      }
    });

    test('the reader\'s subscription is read only for premium_or_paid', () {
      var reads = 0;
      bool subscribed() {
        reads++;
        return true;
      }

      for (final row in [
        _row(access: 'free'),
        _row(),
        _row(mode: 'paid'),
        _row(mode: 'paid_discount'),
        _row(mode: 'premium_or_paid', locked: false),
        _row(mode: 'premium_or_paid', owned: true),
      ]) {
        collectionGateForReader(row, subscribed: subscribed);
      }
      expect(reads, 0);
      expect(
        collectionGateForReader(
          _row(mode: 'premium_or_paid'),
          subscribed: subscribed,
        ),
        CollectionGate.open,
      );
      expect(reads, 1);
      expect(
        collectionGateForReader(
          _row(mode: 'premium_or_paid'),
          subscribed: () => false,
        ),
        CollectionGate.purchase,
      );
    });

    test('the reader\'s ledger opens a list row it holds', () {
      expect(
        collectionGateFor(_row(mode: 'paid'), ownedIds: {'c1'}),
        CollectionGate.open,
      );
      expect(
        collectionGateFor(_row(mode: 'paid'), ownedIds: {'other'}),
        CollectionGate.purchase,
      );
      // The server's own verdict wins over the ledger.
      expect(
        collectionGateFor(
          _row(mode: 'paid', locked: true, reason: 'purchase_required'),
          ownedIds: {'c1'},
        ),
        CollectionGate.purchase,
      );
    });

    test('purchase_required routes to the buy popup with no offer at all', () {
      // A Feed row: legacy access, no offer, the server's verdict.
      expect(
        collectionGateFor(_row(locked: true, reason: 'purchase_required')),
        CollectionGate.purchase,
      );
    });

    test('story moves are read only where the gate is open', () {
      expect(storyMovesReadable(_row(access: 'free')), isTrue);
      expect(storyMovesReadable(_row(locked: false)), isTrue);
      expect(storyMovesReadable(_row(locked: true)), isFalse);
      expect(storyMovesReadable(_row(mode: 'paid', locked: true)), isFalse);
      expect(storyMovesReadable(_row(mode: 'paid', locked: false)), isTrue);
    });

    test('catalog meta: the price, or Owned; nothing for other modes', () {
      expect(collectionOfferLabel(_row(mode: 'paid'), const {}), r'$29.99');
      expect(collectionOfferLabel(_row(mode: 'paid'), {'c1'}), 'Owned');
      expect(
        collectionOfferLabel(_row(mode: 'paid', owned: true), const {}),
        'Owned',
      );
      expect(collectionOfferLabel(_row(), const {}), isNull);
      expect(collectionOfferLabel(_row(access: 'free'), const {}), isNull);
      expect(
        collectionOfferHeadline(_row(mode: 'paid'), const {}),
        r'Sold separately, $29.99',
      );
      expect(
        collectionOfferHeadline(_row(mode: 'paid_discount'), const {}),
        r'Sold separately, $29.99 ($19.99 with Premium)',
      );
      expect(collectionOfferHeadline(_row(mode: 'paid'), {'c1'}), 'Owned');
      expect(
        collectionOfferLabel(_row(mode: 'premium_or_paid'), const {}),
        r'$29.99, free with Premium',
      );
      expect(
        collectionOfferHeadline(_row(mode: 'premium_or_paid'), const {}),
        r'$29.99, free with Premium',
      );
      expect(
        collectionOfferLabel(_row(mode: 'premium_or_paid'), {'c1'}),
        'Owned',
      );
    });
  });

  group('requestCollectionAccess routes by mode', () {
    Future<List<String>> route(WidgetTester tester, Collection c) async {
      final asked = <String>[];
      bool? answer;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            collectionPremiumRequestProvider.overrideWithValue((
              context,
              collection,
            ) async {
              asked.add('premium');
              return true;
            }),
            collectionPurchaseRequestProvider.overrideWithValue((
              context,
              collection,
            ) async {
              asked.add('purchase');
              return true;
            }),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    answer = await requestCollectionAccess(context, c),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      expect(answer, isTrue);
      return asked;
    }

    testWidgets('free and opened collections ask nothing', (tester) async {
      expect(await route(tester, _row(access: 'free')), isEmpty);
      expect(await route(tester, _row(locked: false)), isEmpty);
    });

    testWidgets('Premium asks the Premium chooser', (tester) async {
      expect(await route(tester, _row(locked: true)), ['premium']);
    });

    testWidgets('paid asks the buy popup', (tester) async {
      expect(await route(tester, _row(mode: 'paid', locked: true)), [
        'purchase',
      ]);
      expect(await route(tester, _row(mode: 'paid_discount', locked: true)), [
        'purchase',
      ]);
      expect(
        await route(
          tester,
          _row(
            mode: 'premium_or_paid',
            locked: true,
            reason: 'purchase_required',
          ),
        ),
        ['purchase'],
      );
    });

    testWidgets('purchase_required without an offer asks the buy popup', (
      tester,
    ) async {
      expect(
        await route(tester, _row(locked: true, reason: 'purchase_required')),
        ['purchase'],
      );
    });

    testWidgets('a story opens a paid collection on its storefront', (
      tester,
    ) async {
      bool? answer;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () async =>
                    answer = await ensureStoryCollectionAccess(
                      context,
                      ref,
                      _row(mode: 'paid'),
                    ),
                child: const Text('view'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('view'));
      await tester.pump();
      expect(answer, isTrue);
    });
  });

  group('the game open', () {
    test('a purchase_required read asks for the purchase once, then reads '
        'again', () async {
      var bought = false;
      final http = _Recorder((o) {
        if (o.path.endsWith('/games')) {
          if (!bought) return (403, _purchaseRequired);
          return (200, _ok({'items': [], 'total': 0}));
        }
        // A stale verdict: the row says nothing of a price.
        return (
          200,
          _ok({
            'id': 'c1',
            'slug': 'c1',
            'kind': 'book',
            'access': 'premium',
            'contentLocked': false,
          }),
        );
      });
      final repo = CollectionsRepository(
        GamebaseRepository(
          Dio()..httpClientAdapter = http,
          baseUrl: 'https://gamebase.test',
          apiKey: 'test',
        ),
        accessToken: () => 'jwt',
      );
      final asked = <Collection>[];
      final games = await resolvePlayableCollectionGames(
        repository: repo,
        slug: 'c1',
        visibleIds: null,
        requestAccess: (c) async {
          asked.add(c);
          bought = true;
          return true;
        },
        stillCurrent: () => true,
      );
      expect(games, isEmpty);
      expect(asked, hasLength(1));
      expect(asked.single.lockedForPurchase, isTrue);
      expect(collectionGateFor(asked.single), CollectionGate.purchase);
    });

    test('turned down, nothing opens', () async {
      final http = _Recorder((o) {
        if (o.path.endsWith('/games')) return (403, _purchaseRequired);
        return (
          200,
          _ok({
            'id': 'c1',
            'slug': 'c1',
            'kind': 'book',
            'access': 'premium',
            'offer': {
              'mode': 'paid',
              'price': {'tier': 1, 'productId': 'col_0999', 'usdCents': 999},
            },
            'contentLocked': true,
            'lockReason': 'purchase_required',
          }),
        );
      });
      final repo = CollectionsRepository(
        GamebaseRepository(
          Dio()..httpClientAdapter = http,
          baseUrl: 'https://gamebase.test',
          apiKey: 'test',
        ),
        accessToken: () => 'jwt',
      );
      var asked = 0;
      final games = await resolvePlayableCollectionGames(
        repository: repo,
        slug: 'c1',
        visibleIds: null,
        requestAccess: (c) async {
          asked++;
          return false;
        },
        stillCurrent: () => true,
      );
      expect(games, isNull);
      expect(asked, 1);
      // The PGNs were never asked for.
      expect(http.requests.where((r) => r.path.endsWith('/games')), isEmpty);
    });
  });
}
