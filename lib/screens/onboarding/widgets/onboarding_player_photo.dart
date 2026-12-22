import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A picked player's FIDE photo; the initials until it arrives, or for good
/// when there is none.
class OnboardingPlayerPhoto extends ConsumerWidget {
  const OnboardingPlayerPhoto(
    this.player, {
    super.key,
    required this.size,
    this.radius,
  });

  final NotificationStepPlayer player;
  final double size;

  /// A circle when null.
  final double? radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      PlayerInitialsAvatarCompact(
        photoUrl: ref
            .watch(playerPhotoProvider(int.tryParse(player.fideId)))
            .valueOrNull,
        initials: player.initials,
        size: size,
        borderRadius: radius ?? size / 2,
      );
}
