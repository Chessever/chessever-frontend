import 'dart:async';

import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/revenue_cat_service/revenue_cat_service.dart'
    show CollectionStorePending;
import 'package:chessever2/services/collection_purchase/collection_purchase_client.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_flow.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_store.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/collection_purchase/collection_celebration.dart';
import 'package:chessever2/widgets/paywall/collection_purchase/collection_purchase_choice.dart';
import 'package:chessever2/widgets/paywall/rewarded_premium/choice_plate.dart';
import 'package:chessever2/widgets/paywall/rewarded_premium/premium_marks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'collection_purchase_flow_test.dart' show FakeServer, FakeStore;

/// The buy popup per mode, Premium state and credit (design §7.1), and the
/// celebration (design §7.3): on screen from its first frame, one action
/// that resumes the open.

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

const _cover = ColoredBox(color: Color(0xFF7A3B2E));

/// Runs the async work and lets a snack slide in, without waiting out its
/// life (pumpAndSettle would run it off screen again).
Future<void> _settleSnack(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Every string the popup put on screen.
Iterable<String> _texts(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.byType(Text)))
    if (t.data != null) t.data!,
];

void main() {
  late FakeServer server;
  late FakeStore store;
  late List<String> events;

  setUp(() {
    debugResetCollectionPurchaseChoice();
    server = FakeServer();
    store = FakeStore();
    events = [];
  });

  Future<
    ({
      CollectionPurchaseChoiceOutcome? Function() outcome,
      List<String> confirms,
      List<String> premiums,
    })
  >
  open(
    WidgetTester tester, {
    Map<String, Object?>? status,
    bool subscribed = false,
    String? user = 'u1',
    bool confirmOpens = true,
    ThemeData? theme,
    bool settle = true,
  }) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    if (status != null) server.status = {...server.status, ...status};
    final flow = CollectionPurchaseFlow(
      client: CollectionPurchaseClient(
        transport: server.call,
        sleep: (_) async {},
      ),
      store: store,
      ledger: CollectionPurchaseStore(
        storage: MemoryCollectionPurchaseStorage(),
      ),
      channel: CollectionSalesChannel.appStore,
      userId: () => user,
      analytics: (event, _) => events.add(event),
    );
    CollectionPurchaseChoiceOutcome? result;
    final confirms = <String>[];
    final premiums = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          builder: (context, child) {
            ResponsiveHelper.init(context);
            return child!;
          },
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showCollectionPurchaseChoice(
                    context,
                    collection: _book,
                    cover: _cover,
                    flow: flow,
                    confirmAccess: () async {
                      confirms.add('confirm');
                      return confirmOpens;
                    },
                    signIn: (_) async {
                      user = 'u1';
                      return true;
                    },
                    getPremium: (_) async {
                      premiums.add('premium');
                      return false;
                    },
                    subscribed: subscribed,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await _settleSnack(tester);
    }
    return (outcome: () => result, confirms: confirms, premiums: premiums);
  }

  ChoiceGlyph glyphOf(WidgetTester tester, String label) =>
      tester.widget<ChoicePlate>(find.widgetWithText(ChoicePlate, label)).glyph;

  testWidgets('paid: the cover, the title, Buy at the store\'s price', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('The Najdorf'), findsOneWidget);
    expect(find.text('Yours to keep, on every device.'), findsOneWidget);
    expect(find.text('Buy for €29,99'), findsOneWidget);
    expect(glyphOf(tester, 'Buy for €29,99'), ChoiceGlyph.mount);
    expect(find.text('Restore purchase'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    expect(find.byType(CollectionPurchaseCoverMark), findsOneWidget);
    // Never the ladder's US dollars in the popup.
    expect(_texts(tester).any((t) => t.contains(r'$')), isFalse);
    expect(events, [kCollectionPurchasePopupShown]);
  });

  testWidgets('no em dash anywhere, in any state', (tester) async {
    for (final status in <Map<String, Object?>>[
      {},
      {'sales_open': false},
      {
        'mode': 'paid_discount',
        'premium': {'product_id': 'col_1999', 'usd_cents': 1999},
      },
      {
        'credit': {'purchase_id': 'p1', 'product_id': 'col_2999'},
      },
    ]) {
      server = FakeServer();
      debugResetCollectionPurchaseChoice();
      await open(tester, status: status);
      for (final text in _texts(tester)) {
        expect(text.contains('—'), isFalse, reason: text);
      }
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Not now closes it, dismissed', (tester) async {
    final h = await open(tester);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(h.outcome(), CollectionPurchaseChoiceOutcome.dismissed);
    expect(find.text('The Najdorf'), findsNothing);
  });

  testWidgets('a slow price never holds the reader: Not now still closes it', (
    tester,
  ) async {
    server.statusGate = Completer<void>();
    final h = await open(tester, settle: false);
    expect(find.text('The Najdorf'), findsOneWidget);
    // The price is still loading; the way out is not.
    final notNow = tester.widget<ChoiceDismissButton>(
      find.widgetWithText(ChoiceDismissButton, 'Not now'),
    );
    expect(notNow.onPressed, isNotNull);
    await tester.tap(find.text('Not now'));
    await _settleSnack(tester);
    expect(h.outcome(), CollectionPurchaseChoiceOutcome.dismissed);
    // The late answer lands on a closed popup without a fault.
    server.statusGate!.complete();
    await _settleSnack(tester);
    expect(find.text('The Najdorf'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Buy: intent, store, claim, confirm, then entitled', (
    tester,
  ) async {
    final h = await open(tester);
    await tester.tap(find.text('Buy for €29,99'));
    await tester.pumpAndSettle();
    expect(store.bought, ['col_2999']);
    expect(server.actions, ['status', 'intent', 'claim']);
    expect(h.confirms, ['confirm']);
    expect(h.outcome(), CollectionPurchaseChoiceOutcome.entitled);
    expect(events, [
      kCollectionPurchasePopupShown,
      kCollectionPurchaseStarted,
      kCollectionPurchased,
    ]);
  });

  testWidgets('a confirm that runs out offers Retry confirmation', (
    tester,
  ) async {
    final h = await open(tester, confirmOpens: false);
    await tester.tap(find.text('Buy for €29,99'));
    await tester.pumpAndSettle();
    expect(h.outcome(), isNull);
    expect(find.text('Retry confirmation'), findsOneWidget);
    expect(glyphOf(tester, 'Retry confirmation'), ChoiceGlyph.retry);
    expect(
      find.descendant(
        of: find.byType(CollectionPurchaseChoice),
        matching: find.text(
          'Your payment went through. It unlocks as soon as the store '
          'confirms it.',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a pending payment says so and closes', (tester) async {
    store.outcomes.add(const CollectionStorePending());
    final h = await open(tester);
    await tester.tap(find.text('Buy for €29,99'));
    await _settleSnack(tester);
    expect(
      find.text(
        'Your payment is pending. It unlocks when the store approves it.',
      ),
      findsOneWidget,
    );
    expect(h.outcome(), CollectionPurchaseChoiceOutcome.dismissed);
  });

  group('paid_discount', () {
    const discount = {
      'mode': 'paid_discount',
      'full': {'product_id': 'col_2999', 'usd_cents': 2999},
      'premium': {'product_id': 'col_1999', 'usd_cents': 1999},
    };

    testWidgets('not Premium: the full price, and Premium\'s as a second '
        'way in', (tester) async {
      final h = await open(tester, status: discount);
      expect(find.text('Premium members pay €19,99.'), findsOneWidget);
      expect(find.text('Buy for €29,99'), findsOneWidget);
      expect(find.text('Get Premium, pay €19,99'), findsOneWidget);
      expect(glyphOf(tester, 'Get Premium, pay €19,99'), ChoiceGlyph.premium);
      await tester.tap(find.text('Get Premium, pay €19,99'));
      await tester.pumpAndSettle();
      expect(h.premiums, ['premium']);
      // Back in the popup, the price is asked again.
      expect(server.actions.where((a) => a == 'status'), hasLength(2));
    });

    testWidgets('a reader the app knows as Premium is not offered Premium', (
      tester,
    ) async {
      await open(tester, status: discount, subscribed: true);
      expect(find.textContaining('Get Premium'), findsNothing);
    });

    testWidgets('Premium: the Premium price, and the full one aside', (
      tester,
    ) async {
      await open(
        tester,
        status: {
          ...discount,
          'premium_eligible': true,
          'viewer_price': 'premium',
          'product_id': 'col_1999',
          'usd_cents': 1999,
        },
      );
      expect(find.text('Your Premium price.'), findsOneWidget);
      expect(find.text('€29,99 without Premium'), findsOneWidget);
      expect(find.text('Buy for €19,99'), findsOneWidget);
      expect(find.textContaining('Get Premium'), findsNothing);
    });
  });

  group('premium_or_paid (contract 11.1)', () {
    const included = <String, Object?>{'mode': 'premium_or_paid'};

    testWidgets('not Premium: Buy, or Get Premium and read free', (
      tester,
    ) async {
      final h = await open(tester, status: included);
      expect(find.text('Free with Premium, or yours to keep.'), findsOneWidget);
      expect(find.text('Buy for €29,99'), findsOneWidget);
      expect(find.text('Get Premium, read free'), findsOneWidget);
      expect(glyphOf(tester, 'Get Premium, read free'), ChoiceGlyph.premium);
      // Subscribing in the paywall: the status asked again says Premium
      // includes it, and the popup opens the book with no purchase.
      server.status = {...server.status, 'premium_included': true};
      await tester.tap(find.text('Get Premium, read free'));
      await tester.pumpAndSettle();
      expect(h.premiums, ['premium']);
      expect(h.confirms, ['confirm']);
      expect(h.outcome(), CollectionPurchaseChoiceOutcome.includedWithPremium);
      expect(store.bought, isEmpty);
      expect(find.text("It's yours."), findsNothing);
    });

    testWidgets('a Premium member never sees a price: it opens', (
      tester,
    ) async {
      final h = await open(
        tester,
        status: {...included, 'premium_included': true},
        subscribed: true,
      );
      expect(h.confirms, ['confirm']);
      expect(h.outcome(), CollectionPurchaseChoiceOutcome.includedWithPremium);
      expect(server.actions, ['status']);
    });

    testWidgets('a 409 premium_included on Buy opens it after a refresh', (
      tester,
    ) async {
      server.intent = const CollectionPurchaseReply(409, {
        'code': 'premium_included',
      });
      final h = await open(tester, status: included);
      await tester.tap(find.text('Buy for €29,99'));
      await tester.pumpAndSettle();
      expect(store.bought, isEmpty);
      expect(h.confirms, ['confirm']);
      expect(h.outcome(), CollectionPurchaseChoiceOutcome.includedWithPremium);
    });

    testWidgets('a server that has not caught up keeps the popup', (
      tester,
    ) async {
      final h = await open(
        tester,
        status: {...included, 'premium_included': true},
        confirmOpens: false,
        settle: false,
      );
      expect(h.outcome(), isNull);
      expect(
        find.text('Premium includes this collection. It opens in a moment.'),
        findsOneWidget,
      );
    });

    testWidgets('sales paused: Premium is still a way in', (tester) async {
      await open(tester, status: {...included, 'sales_open': false});
      expect(find.text('Free with Premium. Sales are paused.'), findsOneWidget);
      expect(find.textContaining('Buy'), findsNothing);
      expect(find.text('Get Premium, read free'), findsOneWidget);
    });

    testWidgets('a reader the app knows as Premium is not offered Premium', (
      tester,
    ) async {
      await open(tester, status: included, subscribed: true);
      expect(find.textContaining('Get Premium'), findsNothing);
      expect(find.text('Buy for €29,99'), findsOneWidget);
    });
  });

  testWidgets('a credit is offered first and spent without the store', (
    tester,
  ) async {
    server.intent = const CollectionPurchaseReply(200, {
      'granted': true,
      'via': 'credit',
    });
    final h = await open(
      tester,
      status: {
        'credit': {'purchase_id': 'p1', 'product_id': 'col_2999'},
      },
    );
    expect(find.text('You have a €29,99 purchase credit.'), findsOneWidget);
    await tester.tap(find.text('Use your credit'));
    await tester.pumpAndSettle();
    expect(store.bought, isEmpty);
    expect(h.outcome(), CollectionPurchaseChoiceOutcome.entitled);
  });

  testWidgets('sales paused: said, with no dead button', (tester) async {
    await open(tester, status: {'sales_open': false});
    expect(
      find.text('Sales are paused. Please try again later.'),
      findsOneWidget,
    );
    expect(find.byType(ChoicePlate), findsNothing);
    expect(find.text('Not now'), findsOneWidget);
  });

  testWidgets('owned already: closes at once, with no celebration', (
    tester,
  ) async {
    final h = await open(tester, status: {'owned': true});
    expect(h.outcome(), CollectionPurchaseChoiceOutcome.owned);
    expect(store.bought, isEmpty);
  });

  testWidgets('no longer sold: closes for the caller to re-gate', (
    tester,
  ) async {
    final h = await open(tester, status: {'mode': 'premium'});
    expect(h.outcome(), CollectionPurchaseChoiceOutcome.notForSale);
  });

  testWidgets('a guest signs in to buy, then sees the price', (tester) async {
    await open(tester, user: null);
    expect(server.calls, isEmpty);
    expect(find.text('Sign in to buy'), findsOneWidget);
    expect(find.text('Restore purchase'), findsNothing);
    await tester.tap(find.text('Sign in to buy'));
    await tester.pumpAndSettle();
    expect(find.text('Buy for €29,99'), findsOneWidget);
  });

  testWidgets('Restore with nothing to restore says so', (tester) async {
    await open(tester);
    await tester.tap(find.text('Restore purchase'));
    await _settleSnack(tester);
    expect(
      find.text('No purchase to restore for this collection.'),
      findsOneWidget,
    );
    expect(server.actions.last, 'reconcile');
  });

  testWidgets('reads on paper too', (tester) async {
    await open(tester, theme: AppTheme.lightTheme);
    expect(find.text('Buy for €29,99'), findsOneWidget);
  });

  group('the celebration', () {
    Future<Completer<void>> celebrate(
      WidgetTester tester, {
      bool reduceMotion = false,
      List<MethodCall>? calls,
    }) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls?.add(call);
          return null;
        },
      );
      final done = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  await showCollectionCelebration(
                    context,
                    collection: _book,
                    cover: _cover,
                    reviewPrompt: false,
                  );
                  done.complete();
                },
                child: const Text('Celebrate'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Celebrate'));
      // One frame: the route is up, no animation has run.
      await tester.pump();
      return done;
    }

    void expectFullyVisible(WidgetTester tester, Finder finder) {
      expect(finder, findsOneWidget);
      for (final opacity in tester.widgetList<Opacity>(
        find.ancestor(of: finder, matching: find.byType(Opacity)),
      )) {
        expect(opacity.opacity, 1.0);
      }
      for (final fade in tester.widgetList<FadeTransition>(
        find.ancestor(of: finder, matching: find.byType(FadeTransition)),
      )) {
        expect(fade.opacity.value, 1.0);
      }
    }

    testWidgets('everything is on screen from the first frame', (tester) async {
      await celebrate(tester);
      expectFullyVisible(tester, find.text("It's yours."));
      expectFullyVisible(tester, find.text('The Najdorf'));
      expectFullyVisible(
        tester,
        find.text('On your phone, desktop and the web.'),
      );
      expectFullyVisible(tester, find.text('Open the collection'));
      expectFullyVisible(tester, find.byWidget(_cover));
      await tester.pumpAndSettle();
    });

    testWidgets('it waits for the reader; its one action resumes the open', (
      tester,
    ) async {
      final done = await celebrate(tester);
      await tester.pump(const Duration(seconds: 10));
      expect(find.text("It's yours."), findsOneWidget);
      expect(done.isCompleted, isFalse);
      await tester.tap(find.text('Open the collection'));
      await tester.pumpAndSettle();
      expect(done.isCompleted, isTrue);
      expect(find.text("It's yours."), findsNothing);
    });

    bool coverAtRest(WidgetTester tester) => tester
        .widgetList<Transform>(
          find.ancestor(
            of: find.byWidget(_cover),
            matching: find.byType(Transform),
          ),
        )
        .every((t) => t.transform.isIdentity());

    testWidgets('the cover settles in from a little below, turned', (
      tester,
    ) async {
      await celebrate(tester);
      expect(coverAtRest(tester), isFalse);
      await tester.pumpAndSettle();
      expect(coverAtRest(tester), isTrue);
    });

    testWidgets('under reduced motion it starts at rest', (tester) async {
      await celebrate(tester, reduceMotion: true);
      expect(coverAtRest(tester), isTrue);
      expectFullyVisible(tester, find.text("It's yours."));
      await tester.tap(find.text('Open the collection'));
      await tester.pumpAndSettle();
    });

    testWidgets('a success haptic marks it', (tester) async {
      final calls = <MethodCall>[];
      await celebrate(tester, calls: calls);
      expect(
        calls.where(
          (c) =>
              c.method == 'HapticFeedback.vibrate' &&
              c.arguments == 'HapticFeedbackType.mediumImpact',
        ),
        hasLength(1),
      );
      await tester.tap(find.text('Open the collection'));
      await tester.pumpAndSettle();
    });
  });
}
