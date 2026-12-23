import 'package:cached_network_image/cached_network_image.dart';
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
    this.closer = false,
  });

  final NotificationStepPlayer player;
  final double size;

  /// A circle when null.
  final double? radius;

  /// Shows the head and shoulders alone. FIDE's photos hold them in the
  /// upper part, over a good deal of jacket and table.
  final bool closer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref
        .watch(playerPhotoProvider(int.tryParse(player.fideId)))
        .valueOrNull;
    final near = closer && url != null;
    final side = near ? size * 1.5 : size;
    final photo = PlayerInitialsAvatarCompact(
      photoUrl: url,
      initials: player.initials,
      size: side,
      borderRadius: near ? 0 : radius ?? size / 2,
    );
    if (!near) return photo;
    final pixels = (side * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius ?? size / 2),
      child: SizedBox.square(
        dimension: size,
        child: OverflowBox(
          alignment: Alignment.topCenter,
          maxWidth: side,
          maxHeight: side,
          child: Stack(
            children: [
              photo,
              // The app's photos come cut to 300 pixels. Drawn larger than
              // that, a finer cut lies over it as soon as it is here.
              if (pixels > 300)
                CachedNetworkImage(
                  imageUrl: url.replaceFirst(
                    'width=300&height=300',
                    'width=600&height=600',
                  ),
                  width: side,
                  height: side,
                  fit: BoxFit.cover,
                  memCacheWidth: pixels,
                  fadeInDuration: const Duration(milliseconds: 150),
                  placeholder: (_, _) => const SizedBox.shrink(),
                  errorWidget: (_, _, _) => const SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
