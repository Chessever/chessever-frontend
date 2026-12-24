import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:chessever2/widgets/retrying_network_image.dart';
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
    final corner = radius ?? size / 2;
    if (!closer || url == null) {
      return PlayerInitialsAvatarCompact(
        photoUrl: url,
        initials: player.initials,
        size: size,
        borderRadius: corner,
      );
    }
    final side = size * 1.5;
    final pixels = (side * MediaQuery.devicePixelRatioOf(context)).round();
    Widget cut(String url) => RetryingNetworkImage(
      imageUrl: url,
      width: side,
      height: side,
      memCacheWidth: pixels,
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (_) => const SizedBox.shrink(),
      errorWidget: (_) => const SizedBox.shrink(),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(corner),
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          children: [
            // Whole and centred until the photo lies over them.
            PlayerInitialsAvatarCompact(
              initials: player.initials,
              size: size,
              borderRadius: 0,
            ),
            Positioned.fill(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxWidth: side,
                maxHeight: side,
                child: Stack(
                  children: [
                    cut(url),
                    // The app's photos come cut to 300 pixels. Drawn larger
                    // than that, a finer cut lies over it as soon as it is
                    // here.
                    if (pixels > 300)
                      cut(
                        url.replaceFirst(
                          'width=300&height=300',
                          'width=600&height=600',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
