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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final viewport = box.biggest;
      final compact =
          OnboardingSceneStep.isSideBySide(viewport) ||
          OnboardingSceneStep.isCompactHeight(viewport);
      return OnboardingSceneStep(
        art: PremiumArt.dawn,
        topPadding: topPadding,
        bottomPadding: bottomPadding + (compact ? 8 : 12),
        minPictureHeight: 150,
        picture: (context, room) =>
            WelcomeGame(room: room, fillsNarrowRoom: true),
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: PremiumHeadline(
              'Follow chess',
              'better.',
              size: compact ? 42 : 58,
            ),
          ),
          SizedBox(height: compact ? 8 : 12),
          const SceneSentence(
            'Live games, your favorite players and every event in one place.',
          ),
          SizedBox(height: compact ? 14 : 20),
          // Its place is kept with or without an answer, so the words never jump.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: const StoreRatingsPill(),
          ),
          SizedBox(height: compact ? 16 : 24),
          OnboardingPrimaryButton(label: 'Get started', onTap: onNext),
          const SizedBox(height: 4),
          PremiumTextLink(
            'I already have an account',
            size: 15,
            onTap: onSignIn,
          ),
        ],
      );
    },
  );
}
