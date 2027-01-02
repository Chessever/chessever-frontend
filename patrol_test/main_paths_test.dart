// The app's main paths on a simulator, against the real backend with the test
// account. Run it once before a release: tool/e2e.sh. It writes nothing and
// buys nothing. See README.md.
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/main.dart' as app;
import 'package:chessever2/widgets/paywall/premium_paywall_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

const _config = PatrolTesterConfig(
  existsTimeout: Duration(seconds: 45),
  visibleTimeout: Duration(seconds: 45),
  settlePolicy: SettlePolicy.trySettle,
);

/// Starts the app, which signs in by itself in E2E mode, and waits for Home.
Future<void> _openSignedIn(PatrolIntegrationTester $) async {
  await app.main();
  await $(e2eKey(E2eIds.homeRoot)).waitUntilVisible();
  await $(e2eKey(E2eIds.forYouRoot)).waitUntilVisible();
}

void main() {
  patrolTest('the app opens and signs in', ($) async {
    await _openSignedIn($);
    await $(e2eKey(E2eIds.navProfile)).tap();
    await $(e2eKey(E2eIds.profileRoot)).waitUntilVisible();
  }, config: _config);

  // Home puts the live events first, so while a round is being played this is
  // a live board.
  patrolTest('a game on Home opens on the board', ($) async {
    await _openSignedIn($);
    final games = $(
      find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            (key.value.startsWith('game_') ||
                key.value.startsWith('grid_game_'));
      }),
    );
    await games.first.scrollTo().tap();
    await $(e2eKey(E2eIds.chessBoardRoot)).waitUntilVisible();
  }, config: _config);

  // The row is there for an account without Premium.
  patrolTest('the Premium screen appears', ($) async {
    await _openSignedIn($);
    await $(e2eKey(E2eIds.navProfile)).tap();
    final profile = find
        .descendant(
          of: find.byKey(e2eKey(E2eIds.profileRoot)),
          matching: find.byType(Scrollable),
        )
        .first;
    await $(e2eKey(E2eIds.drawerPremium)).scrollTo(view: profile).tap();
    await $(PremiumPaywallView).waitUntilVisible();
  }, config: _config);
}
