import 'dart:io' show Platform;

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/screens/onboarding/notification_permission_step.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/screens/onboarding/widgets/onboarding_lineup.dart';
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Onboarding's last step for a reader without an account: the players and
/// the country they just chose, and the buttons that keep them.
class OnboardingAccountStep extends StatefulWidget {
  const OnboardingAccountStep({
    super.key,
    required this.players,
    required this.selectedCount,
    required this.countryCode,
    required this.topPadding,
    required this.bottomPadding,
    required this.onGoogle,
    required this.onApple,
    required this.onNotNow,
    this.showApple,
  });

  /// The chosen players whose names are known; [selectedCount] counts all.
  final List<NotificationStepPlayer> players;
  final int selectedCount;
  final String? countryCode;
  final double topPadding;
  final double bottomPadding;

  /// Sign in here. They complete when the attempt is over, however it went.
  final Future<void> Function() onGoogle;
  final Future<void> Function() onApple;

  /// Enters the app as a guest. Guests get the same free account as everyone
  /// else; we ask again on day 7 and require an account on day 28.
  final VoidCallback onNotNow;

  /// Sign in with Apple exists on iOS only; tests may decide.
  final bool? showApple;

  @override
  State<OnboardingAccountStep> createState() => _OnboardingAccountStepState();
}

class _OnboardingAccountStepState extends State<OnboardingAccountStep> {
  bool _signingIn = false;

  Future<void> _signIn(Future<void> Function() attempt) async {
    if (_signingIn) return;
    HapticFeedback.mediumImpact();
    setState(() => _signingIn = true);
    try {
      await attempt();
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final picked = widget.selectedCount > 0;
    return LayoutBuilder(
      builder: (context, box) {
        final viewport = box.biggest;
        final compact =
            OnboardingSceneStep.isSideBySide(viewport) ||
            OnboardingSceneStep.isCompactHeight(viewport);
        return OnboardingSceneStep(
          art: PremiumArt.dusk,
          topPadding: widget.topPadding,
          bottomPadding: widget.bottomPadding + 4,
          sides: 20,
          minPictureHeight: widget.players.isEmpty ? 0 : 120,
          picture: (context, room) => OnboardingLineup(
            players: widget.players,
            room: room,
            minHeight: 90,
          ),
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: PremiumHeadline(
                picked ? 'Your lineup' : 'Your chess',
                picked ? 'is ready.' : 'on every device.',
                size: compact ? (picked ? 40 : 38) : (picked ? 56 : 50),
              ),
            ),
            SizedBox(height: compact ? 8 : 10),
            SceneSentence(
              picked
                  ? 'Sign up free to keep your players and get notified when '
                        'they play.'
                  : 'Sign up free to follow players and get notified when they '
                        'play.',
            ),
            SizedBox(height: compact ? 12 : 20),
            _kept(picked),
            SizedBox(height: compact ? 12 : 20),
            AbsorbPointer(
              absorbing: _signingIn,
              child: AnimatedOpacity(
                opacity: _signingIn ? .55 : 1,
                duration: const Duration(milliseconds: 150),
                child: _actions(),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _actions() {
    Widget provider(String icon, String label, Future<void> Function() onTap) =>
        PremiumButton(
          label: label,
          color: PremiumInk.primary,
          ink: PremiumInk.onLight,
          leading: SvgPicture.asset(icon, width: 22, height: 22),
          onTap: () => _signIn(onTap),
        );
    return Column(
      children: [
        provider(SvgAsset.googleIcon, 'Continue with Google', widget.onGoogle),
        if (widget.showApple ?? Platform.isIOS) ...[
          const SizedBox(height: 10),
          provider(SvgAsset.appleIcon, 'Continue with Apple', widget.onApple),
        ],
        const SizedBox(height: 8),
        PremiumTextLink(
          key: e2eKey(E2eIds.onboardingNotNowButton),
          'Not now',
          size: 15,
          weight: FontWeight.w500,
          color: PremiumInk.secondary,
          onTap: widget.onNotNow,
        ),
      ],
    );
  }

  /// What the account keeps: the players, the country, every device.
  Widget _kept(bool picked) {
    Widget item(Widget mark, String label) => Expanded(
      child: MergeSemantics(
        child: Column(
          children: [
            SizedBox(height: 34, child: Center(child: mark)),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: PremiumInk.text(
                13,
                height: 1.3,
                color: PremiumInk.secondary,
              ),
            ),
          ],
        ),
      ),
    );
    final country = widget.countryCode;
    // Three narrow columns: past this size the words would break mid-word.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: MediaQuery.sizeOf(context).width < 350 ? 1 : 1.3,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (picked)
            item(
              FittedBox(
                child: Text(
                  '${widget.selectedCount}',
                  style: const TextStyle(
                    fontFamily: 'InstrumentSerif',
                    fontSize: 34,
                    height: 1,
                    color: PremiumInk.primary,
                  ),
                ),
              ),
              widget.selectedCount == 1
                  ? 'favorite player'
                  : 'favorite players',
            ),
          if (country != null && country.isNotEmpty)
            item(
              FederationFlag(
                federation: country,
                width: 40,
                height: 27,
                borderRadius: BorderRadius.circular(5),
              ),
              'your countrymen',
            ),
          item(
            const Icon(Icons.sync_rounded, size: 31, color: PremiumInk.primary),
            'sync everywhere',
          ),
        ],
      ),
    );
  }
}
