import 'package:chessever2/screens/onboarding/widgets/onboarding_ui.dart';
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/screens/onboarding/widgets/welcome_game.dart';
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
  Widget build(BuildContext context) => OnboardingSceneStep(
    art: PremiumArt.dawn,
    topPadding: topPadding,
    bottomPadding: bottomPadding + 12,
    picture: (context, room) => WelcomeGame(room: room),
    children: [
      const PremiumHeadline('Follow chess', 'better.', size: 58),
      const SizedBox(height: 12),
      const SceneSentence(
        'Live games, your favorite players and every event in one place.',
      ),
      const SizedBox(height: 20),
      // Its place is kept with or without an answer, so the words never jump.
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: const StoreRatingsPill(),
      ),
      const SizedBox(height: 24),
      OnboardingPrimaryButton(label: 'Get started', onTap: onNext),
      const SizedBox(height: 4),
      PremiumTextLink('I already have an account', size: 15, onTap: onSignIn),
    ],
  );
}
