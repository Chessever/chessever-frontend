import 'dart:math' as math;

import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'package:chessever2/screens/onboarding/widgets/onboarding_player_photo.dart';
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:flutter/material.dart';

/// Account's picture: up to three of the players just picked, the first one in
/// the middle and a step ahead.
class OnboardingLineup extends StatelessWidget {
  const OnboardingLineup({
    super.key,
    required this.players,
    required this.room,
    this.minHeight = 120,
  });

  final List<NotificationStepPlayer> players;
  final Size room;

  /// Under this the cards are left out. The paywall keeps the default.
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final cards = switch (players.take(3).toList()) {
      [final first, final second, final third] => [
        _card(second, 108),
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: _card(first, 126),
        ),
        _card(third, 108),
      ],
      final fewer => [for (final player in fewer) _card(player, 126)],
    };
    // The scene alone says more than cards too small to read.
    if (cards.isEmpty || room.height < minHeight) {
      return const SizedBox.shrink();
    }
    return Center(
      child: SizedBox(
        width: math.min(room.width - 36, 460),
        height: math.min(room.height - 12, 260),
        child: FittedBox(
          fit: room.width < 600 ? BoxFit.scaleDown : BoxFit.contain,
          child: MediaQuery.withNoTextScaling(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 9,
              children: cards,
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(NotificationStepPlayer player, double width) {
    const colors = AppColors.dark;
    final small = width < 120;
    final federation = player.federation ?? '';
    return MergeSemantics(
      child: SceneCard(
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              ExcludeSemantics(
                child: OnboardingPlayerPhoto(
                  player,
                  size: width,
                  radius: 0,
                  closer: true,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(7, 9, 7, 10),
                child: Column(
                  spacing: 5,
                  children: [
                    // One height for all, also when a long name is drawn smaller.
                    SizedBox(
                      height: 18,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              if (player.title case final title?
                                  when title.isNotEmpty)
                                TextSpan(
                                  text: '$title ',
                                  style: TextStyle(color: colors.titleAccent),
                                ),
                              TextSpan(text: player.shortName),
                            ],
                          ),
                          maxLines: 1,
                          style: PremiumInk.text(
                            small ? 13.5 : 15,
                            height: 1.2,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 15,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 6,
                        children: [
                          if (federation.isNotEmpty)
                            FederationFlag(
                              federation: federation,
                              width: 19,
                              height: 13,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          if (player.rating case final rating? when rating > 0)
                            Text(
                              '$rating',
                              style: PremiumInk.text(
                                13,
                                height: 1.1,
                                color: colors.textPrimaryMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
