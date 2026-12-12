import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_downloaded_photo.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart'
    show PrepPhotoSourceMark;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/fullscreen_image_viewer.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:flutter/material.dart';
import 'package:heroine/heroine.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The score card's portrait: the player's FIDE photo, else the Chess.com
/// photo the device already holds for a downloaded player in these
/// [games] (marked "via Chess.com"), else the initials.
///
/// On screen only. The score card's share image is built from the FIDE
/// photo alone and never reads the downloaded one.
class ScorecardPlayerAvatar extends ConsumerWidget {
  const ScorecardPlayerAvatar({
    super.key,
    required this.playerName,
    required this.games,
    required this.photoFuture,
    required this.initials,
    required this.title,
    this.fideId,
  });

  final String playerName;

  /// The score card's games of this player: the downloaded photo shows only
  /// when they are that player's downloaded Chess.com games.
  final List<GamesTourModel> games;
  final Future<String?>? photoFuture;
  final String initials;
  final String? title;
  final String? fideId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloadedUrl = prepDownloadedPhotoUrl(
      playerName: playerName,
      games: games,
      profiles: ref.watch(prepDownloadedPhotoProfilesProvider),
    );
    final downloaded = downloadedUrl == null
        ? null
        : ref.watch(prepCachedPhotoFileProvider(downloadedUrl)).valueOrNull;
    // Bigger avatar for tablets
    final avatarSize = ResponsiveHelper.isTablet ? 120.sp : 90.w;
    final heroTag = 'player_avatar_scorecard_${fideId ?? initials}';

    return FutureBuilder<String?>(
      future: photoFuture,
      builder: (context, snapshot) {
        final fidePhoto = snapshot.data?.trim();
        final photoUrl = fidePhoto == null || fidePhoto.isEmpty
            ? null
            : fidePhoto;
        final photoFile = photoUrl == null ? downloaded : null;

        return GestureDetector(
          onTap: () {
            showPlayerAvatarFullscreen(
              context: context,
              photoUrl: photoUrl,
              photoFile: photoFile,
              initials: initials,
              heroTag: heroTag,
              title: title,
            );
          },
          child: Heroine(
            tag: heroTag,
            motion: const CupertinoMotion.smooth(),
            flightShuttleBuilder: const FadeShuttleBuilder(),
            child: PrepPhotoSourceMark(
              source: photoFile == null ? null : PrepSource.chesscom,
              child: PlayerInitialsAvatar(
                photoUrl: photoUrl,
                photoFile: photoFile,
                initials: initials,
                size: avatarSize,
                borderRadius: 12.br,
                title: title,
              ),
            ),
          ),
        );
      },
    );
  }
}
