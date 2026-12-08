import 'dart:math' as math;

import 'package:chessever2/widgets/hub_illustration.dart';
import 'package:chessever2/widgets/hub_tile.dart';
import 'package:flutter/material.dart';

export 'hub_paired_hearts.dart' show HubLikesBackdrop;

/// Full-card contextual artwork, independent of game or network data.
enum HubScene {
  feed,
  news,
  miniatures,
  reports,
  library,
  smartEvents,
  mostLiked,
  myPrep,
  myGames,
  repertoire,
  collections,
  events,
  versus,
}

/// A [HubScene]'s picture as a hub tile's full artwork. Each scene has a
/// drawing for the dark media tile and its own drawing for the light paper
/// tile ([lightAsset]); the paper tile lays no wash over it.
class HubSceneBackdrop extends StatelessWidget implements HubPaperArtwork {
  const HubSceneBackdrop({
    super.key,
    required this.scene,
    this.alignment = Alignment.topCenter,
  });
  final HubScene scene;

  /// Where the picture holds on when its box is not its own 3:2.
  final Alignment alignment;

  /// [scene]'s drawing for the dark tile.
  static String darkAsset(HubScene scene) => switch (scene) {
    HubScene.miniatures => 'assets/pngs/hub_miniatures_icon.webp',
    HubScene.smartEvents => 'assets/pngs/hub_smart_events_icon.webp',
    HubScene.mostLiked => 'assets/pngs/hub_most_liked_icon.webp',
    HubScene.myPrep => 'assets/pngs/hub_my_prep_simple.webp',
    HubScene.myGames => 'assets/pngs/hub_my_games_simple.webp',
    _ => 'assets/pngs/hub_${scene.name}_simple.webp',
  };

  /// [scene]'s drawing for the light tile, beside its dark one with a
  /// `_light` suffix: same subject and seat, made for paper.
  static String lightAsset(HubScene scene) =>
      darkAsset(scene).replaceFirst(RegExp(r'\.webp$'), '_light.webp');

  @override
  Widget build(BuildContext context) => HubIllustration(
    asset: darkAsset(scene),
    lightAsset: lightAsset(scene),
    alignment: alignment,
  );
}

/// A [HubScene] on a tile whose width the reader chooses: My Space's cards
/// are half a row or a whole one. The picture keeps a paired tile's
/// proportions on the tile's right, so its subject has one scale, crop and
/// seat at either width, and the rest of a whole-row tile is the tile's own
/// ground for the label. The pictures are made on that ground, so nothing
/// shows where they begin.
///
/// The light picture is the dark one recoloured, pose for pose, onto
/// Discovery's light tones (graphite to sage, silver to ink), so it is
/// [HubPaperArtwork] like Discovery's own: the light tile shows it as drawn.
class HubSeatedSceneBackdrop extends StatelessWidget
    implements HubPaperArtwork {
  const HubSeatedSceneBackdrop({super.key, required this.scene});
  final HubScene scene;

  /// A paired tile's width over its height, where the scenes are composed.
  static const double pairedAspect = 174 / 108;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = constraints.maxHeight;
      final width = math.min(constraints.maxWidth, height * pairedAspect);
      final picture = HubSceneBackdrop(
        scene: scene,
        alignment: Alignment.topRight,
      );
      return Align(
        alignment: Alignment.centerRight,
        child: SizedBox(width: width, height: height, child: picture),
      );
    },
  );
}
