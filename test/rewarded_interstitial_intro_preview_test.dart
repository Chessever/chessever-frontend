// Renders the rewarded-interstitial intro ("Try another ad?") open over a
// busy page of live boards, light and dark, at a phone (393x852), a tablet
// (834x1194) and a small phone with large text (320x568 at 1.5x), 3x, and
// in the flow it really opens in: over the Unlock Premium chooser, whose
// Watch ad is loading. For review:
//
//   flutter test --no-pub test/rewarded_interstitial_intro_preview_test.dart \
//     --dart-define=TRY_ANOTHER_AD_DIR=/tmp/try_another_ad/after
//
// The "render" tests use only entry points that exist before and after the
// redesign (showRewardedInterstitialIntro, showRewardedAccessChoice, the
// labels), so `--plain-name render` renders the "before" set from HEAD.
// Without TRY_ANOTHER_AD_DIR they still run as a smoke test and write
// nothing.
//
// The "check" tests read the pixels: every label clears 4.5:1 on what it is
// drawn on, in both themes, and Watch ad's mark is the chooser's, by its
// ink: as tall, as wide, as far from its label, the pair centred on the
// plate.
import 'dart:async';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/widgets/paywall/rewarded_premium/rewarded_interstitial_intro.dart';
import 'package:chessground/chessground.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dialogs_harness.dart';
import 'support/premium_popup_harness.dart';

const _title = 'Try another ad?';

Future<void> _openIntro(WidgetTester tester, BuildContext context) async {
  unawaited(showRewardedInterstitialIntro(context));
  await tester.pump();
  await settleDialogs(tester);
  expect(find.text(_title), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await loadPremiumPopupFonts();
    await ChessgroundImages.instance.loadAll(
      const BoardSettingsNew().pieceAssets,
      devicePixelRatio: 3,
    );
  });

  for (final light in [false, true]) {
    final theme = light ? 'light' : 'dark';

    testWidgets('check labels clear 4.5:1 on what they sit on, $theme', (
      tester,
    ) async {
      debugDisableShadows = false;
      try {
        muteDialogsPlatform(tester);
        final context = await pumpPremiumPopupHost(
          tester,
          light: light,
          screen: premiumPopupPhone,
        );
        await _openIntro(tester, context);
        final body = tester
            .widget<Text>(
              find.descendant(
                of: find.byType(Dialog),
                matching: find.textContaining('10 minutes of Premium'),
              ),
            )
            .data!;
        final report = <String>[];
        for (final label in [_title, body, 'Watch ad', 'Skip']) {
          final ratio = await premiumPopupLabelContrast(tester, label);
          report.add(
            '${label == body ? 'body' : label} ${ratio.toStringAsFixed(2)}:1',
          );
          expect(ratio, greaterThanOrEqualTo(4.5), reason: '$theme $label');
        }
        // ignore: avoid_print
        print('INTRO CONTRAST $theme: ${report.join(' | ')}');
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDisableShadows = true;
      }
    });

    // The play mark on the chooser's Watch ad: 16 pt tall, 14 wide, 9 pt
    // of air from its label's ink, and the pair centred on the plate.
    testWidgets('check Watch ad wears the chooser\'s mark, by ink, $theme', (
      tester,
    ) async {
      debugDisableShadows = false;
      try {
        muteDialogsPlatform(tester);
        final context = await pumpPremiumPopupHost(
          tester,
          light: light,
          screen: premiumPopupPhone,
        );
        await _openIntro(tester, context);
        final ink = await premiumPopupInk(tester, 'Watch ad');
        final gap = ink.label.left - ink.mark.right;
        final group = (ink.mark.left + ink.label.right) / 2;
        // ignore: avoid_print
        print(
          'INTRO INK $theme: Watch ad mark '
          '${ink.mark.width.toStringAsFixed(2)}x'
          '${ink.mark.height.toStringAsFixed(2)} gap '
          '${gap.toStringAsFixed(2)} off-centre '
          '${(group - ink.plate.center.dx).toStringAsFixed(2)} mark dy '
          '${(ink.mark.center.dy - ink.plate.center.dy).toStringAsFixed(2)}',
        );
        expect(ink.mark.height, closeTo(16, 0.5));
        expect(ink.mark.width, closeTo(14, 0.5));
        expect(gap, closeTo(9, 0.7));
        expect(group, closeTo(ink.plate.center.dx, 0.5));
        expect(ink.mark.center.dy, closeTo(ink.plate.center.dy, 0.5));
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDisableShadows = true;
      }
    });
  }
}
