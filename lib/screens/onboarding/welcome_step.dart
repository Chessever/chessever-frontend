import 'package:chessever2/screens/onboarding/widgets/onboarding_ui.dart';
import 'package:chessever2/screens/onboarding/widgets/picture_step.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:flutter/material.dart';

/// Onboarding's first step: what the app is, and what its readers think of it.
class OnboardingWelcomeStep extends StatelessWidget {
  const OnboardingWelcomeStep({
    super.key,
    required this.onNext,
    required this.onSignIn,
    required this.topPadding,
    required this.bottomPadding,
  });

  final VoidCallback onNext;
  final VoidCallback onSignIn;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) => OnboardingPictureStep(
    topPadding: topPadding,
    bottomPadding: bottomPadding,
    picture: const PremiumArtBackdrop(
      PremiumArt.promoted,
      fadeFrom: .4,
      fadeTo: .62,
    ),
    children: [
      const PremiumHeadline('Follow chess', 'better.', size: 58),
      const SizedBox(height: 12),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 310),
        child: Text(
          'Live games, your favorite players and every event in one place.',
          textAlign: TextAlign.center,
          style: PremiumInk.text(
            16.5,
            height: 1.44,
            color: const Color(0xFFE3EEF4),
          ),
        ),
      ),
      const SizedBox(height: 20),
      const StoreRatingsPill(),
      const SizedBox(height: 24),
      OnboardingPrimaryButton(label: 'Get started', onTap: onNext),
      const SizedBox(height: 4),
      PremiumTextLink('I already have an account', size: 15, onTap: onSignIn),
    ],
  );
}
