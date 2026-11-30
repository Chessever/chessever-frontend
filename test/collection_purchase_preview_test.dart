// Renders the collection buy popup in each of its states, and "It's
// yours.", over the busy page the Premium chooser's previews use, at a phone
// (393x852), 3x, for review:
//
//   flutter test --no-pub test/collection_purchase_preview_test.dart \
//     --dart-define=COLLECTION_PURCHASE_DIR=/tmp/collection_purchase
//
// Without COLLECTION_PURCHASE_DIR the scenes still run as a smoke test and
// write nothing. It also checks, from the pixels, every label against what
// it sits on (4.5:1 at least, both themes) and that the Buy plate's mark and
// label sit centred together on it, as the Premium chooser's do.
import 'dart:async';

import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_client.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_flow.dart';
import 'package:chessever2/services/collection_purchase/collection_purchase_store.dart';
import 'package:chessever2/widgets/paywall/collection_purchase/collection_celebration.dart';
import 'package:chessever2/widgets/paywall/collection_purchase/collection_purchase_choice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'collection_purchase_flow_test.dart' show FakeServer, FakeStore;
import 'dialogs_harness.dart';
import 'support/premium_popup_harness.dart';

const _outDir = String.fromEnvironment('COLLECTION_PURCHASE_DIR');

final _book = Collection.fromJson({
  'id': 'c1',
  'slug': 'najdorf',
  'kind': 'book',
  'title': 'The Najdorf, Move by Move',
  'access': 'premium',
  'offer': {
    'mode': 'paid',
    'price': {'tier': 3, 'productId': 'col_2999', 'usdCents': 2999},
  },
  'contentLocked': true,
  'lockReason': 'purchase_required',
});

/// A stand-in jacket: a printed cover is an image the test cannot fetch.
class _Jacket extends StatelessWidget {
  const _Jacket();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xFF6E2A22),
    child: Padding(
      padding: EdgeInsets.fromLTRB(8, 10, 8, 8),
      child: Align(
        alignment: Alignment.topLeft,
        child: FittedBox(
          child: Text(
            'THE\nNAJDORF',
            style: TextStyle(
              fontFamily: 'InterDisplay',
              fontWeight: FontWeight.w800,
              color: Color(0xFFF3E6D0),
              height: 1,
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _open(
  WidgetTester tester, {
  required bool light,
  Map<String, Object?> status = const {},
  String? user = 'u1',
  bool confirmOpens = true,
}) async {
  final context = await pumpPremiumPopupHost(
    tester,
    light: light,
    screen: premiumPopupPhone,
  );
  final server = FakeServer()..status = {...FakeServer().status, ...status};
  debugResetCollectionPurchaseChoice();
  unawaited(
    showCollectionPurchaseChoice(
      context,
      collection: _book,
      cover: const _Jacket(),
      flow: CollectionPurchaseFlow(
        client: CollectionPurchaseClient(
          transport: server.call,
          sleep: (_) async {},
        ),
        store: FakeStore(),
        ledger: CollectionPurchaseStore(
          storage: MemoryCollectionPurchaseStorage(),
        ),
        channel: CollectionSalesChannel.appStore,
        userId: () => user,
        analytics: (_, _) {},
      ),
      confirmAccess: () async => confirmOpens,
      signIn: (_) async => false,
      getPremium: (_) async => false,
    ),
  );
  await tester.pump();
  await settleDialogs(tester);
}

Future<void> _shot(WidgetTester tester, String name) =>
    premiumPopupShot(tester, _outDir, name);

const _discount = {
  'mode': 'paid_discount',
  'premium': {'product_id': 'col_1999', 'usd_cents': 1999},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(loadPremiumPopupFonts);

  for (final light in [false, true]) {
    final theme = light ? 'light' : 'dark';
    final scenes = <String, Map<String, Object?>>{
      'paid': const {},
      'discount': _discount,
      'discount_premium': {
        ..._discount,
        'viewer_price': 'premium',
        'premium_eligible': true,
        'product_id': 'col_1999',
      },
      'credit': const {
        'credit': {'purchase_id': 'p1', 'product_id': 'col_2999'},
      },
      'paused': const {'sales_open': false},
    };
    for (final MapEntry(key: name, value: status) in scenes.entries) {
      testWidgets('$name, $theme', (tester) async {
        debugDisableShadows = false;
        try {
          muteDialogsPlatform(tester);
          await _open(tester, light: light, status: status);
          await _shot(tester, '${name}_$theme');
          await tester.pumpWidget(const SizedBox());
        } finally {
          debugDisableShadows = true;
        }
      });
    }

    testWidgets('guest, $theme', (tester) async {
      debugDisableShadows = false;
      try {
        muteDialogsPlatform(tester);
        await _open(tester, light: light, user: null);
        expect(find.text('Sign in to buy'), findsOneWidget);
        await _shot(tester, 'guest_$theme');
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDisableShadows = true;
      }
    });

    testWidgets('retry confirmation, $theme', (tester) async {
      debugDisableShadows = false;
      try {
        muteDialogsPlatform(tester);
        await _open(tester, light: light, confirmOpens: false);
        await tester.tap(find.text('Buy for €29,99'));
        await tester.pump();
        await settleDialogs(tester);
        expect(find.text('Retry confirmation'), findsOneWidget);
        await _shot(tester, 'retry_$theme');
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDisableShadows = true;
      }
    });

    testWidgets('labels clear 4.5:1, and Buy is centred, $theme', (
      tester,
    ) async {
      debugDisableShadows = false;
      try {
        muteDialogsPlatform(tester);
        await _open(tester, light: light, status: _discount);
        final report = <String>[];
        for (final label in [
          'Buy for €29,99',
          'Get Premium, pay €19,99',
          'Restore purchase',
          'Not now',
          'The Najdorf, Move by Move',
          'Premium members pay €19,99.',
        ]) {
          final contrast = await premiumPopupLabelContrast(tester, label);
          report.add('$label ${contrast.toStringAsFixed(2)}');
          expect(contrast, greaterThanOrEqualTo(4.5), reason: label);
        }
        final ink = await premiumPopupInk(tester, 'Buy for €29,99');
        final group = (ink.mark.left + ink.label.right) / 2;
        expect(ink.mark.width, closeTo(16, 0.5), reason: 'mount width');
        expect(ink.mark.height, closeTo(16, 0.5), reason: 'mount height');
        expect(
          group,
          closeTo(ink.plate.center.dx, 0.75),
          reason: 'Buy centring',
        );
        expect(
          ink.mark.center.dy,
          closeTo(ink.plate.center.dy, 0.5),
          reason: 'mount height on the plate',
        );
        // ignore: avoid_print
        print(
          'COLLECTION POPUP $theme: ${report.join(' | ')} | Buy off-centre '
          '${(group - ink.plate.center.dx).toStringAsFixed(2)} gap '
          '${(ink.label.left - ink.mark.right).toStringAsFixed(2)}',
        );
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDisableShadows = true;
      }
    });
  }

  for (final frame in ['first_frame', 'settled']) {
    testWidgets('celebration, $frame', (tester) async {
      debugDisableShadows = false;
      try {
        muteDialogsPlatform(tester);
        final context = await pumpPremiumPopupHost(
          tester,
          light: true,
          screen: premiumPopupPhone,
        );
        unawaited(
          showCollectionCelebration(
            context,
            collection: _book,
            cover: const _Jacket(),
            reviewPrompt: false,
          ),
        );
        await tester.pump();
        if (frame == 'settled') await settleDialogs(tester);
        expect(find.text("It's yours."), findsOneWidget);
        await _shot(tester, 'celebration_$frame');
        // Readable from the first frame, over the light page too: the
        // celebration's own scrim is never still springing in from clear.
        for (final line in [
          "It's yours.",
          'On your phone, desktop and the web.',
        ]) {
          expect(
            await premiumPopupLabelContrast(tester, line),
            greaterThanOrEqualTo(4.5),
            reason: '$line, $frame',
          );
        }
        if (frame == 'settled') {
          final contrast = await premiumPopupLabelContrast(
            tester,
            'Open the collection',
          );
          expect(contrast, greaterThanOrEqualTo(4.5));
        }
        await tester.tap(find.text('Open the collection'));
        await settleDialogs(tester);
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDisableShadows = true;
      }
    });
  }
}
