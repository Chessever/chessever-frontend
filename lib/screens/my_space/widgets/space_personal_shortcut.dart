import 'package:chessever2/widgets/hub_context_art.dart';
import 'package:chessever2/widgets/hub_tile.dart';
import 'package:flutter/material.dart';

enum SpacePersonalKind { games, repertoire }

/// My Games and Repertoire as hub tiles: the size, label and drawn artwork
/// of the tiles beside them, never the reader's own photo.
class SpacePersonalShortcut extends StatelessWidget {
  const SpacePersonalShortcut({
    super.key,
    required this.kind,
    required this.onTap,
    this.caption,
  });

  final SpacePersonalKind kind;
  final VoidCallback onTap;

  /// In place of the tile's own caption: a running download's line.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final games = kind == SpacePersonalKind.games;
    // Title, one short caption and its arrow, like every hub tile beside it.
    final title = games ? 'My Games' : 'Repertoire';
    final caption =
        this.caption ?? (games ? 'Games you played' : 'Your openings');
    return HubTile(
      title: title,
      caption: caption,
      artwork: HubSeatedSceneBackdrop(
        scene: games ? HubScene.myGames : HubScene.repertoire,
      ),
      onTap: onTap,
    );
  }
}
