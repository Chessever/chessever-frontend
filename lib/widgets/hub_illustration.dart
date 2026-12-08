import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Local 768px artwork with no network dependency or animated loading swap.
///
/// Each picture comes in two drawings: [asset], made for the dark media
/// tile, and [lightAsset], made for the light paper tile (its own pale
/// ground, its subject in deep tones). Light mode never shows the dark
/// drawing, so nothing has to be washed out to sit on paper.
class HubIllustration extends StatelessWidget {
  const HubIllustration({
    super.key,
    required this.asset,
    required this.lightAsset,
    this.alignment = Alignment.topCenter,
  });

  /// The drawing for the dark tile.
  final String asset;

  /// The drawing for the light tile.
  final String lightAsset;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      // The dark drawing keeps its full-strength [Opacity], composed exactly
      // as it always was. The light one is shown as drawn: its ground is the
      // paper tile's own tone, so it needs no veil.
      child: context.isLightTheme
          ? _picture(lightAsset)
          : Opacity(opacity: 1, child: _picture(asset)),
    ),
  );

  Widget _picture(String name) => Image.asset(
    name,
    fit: BoxFit.cover,
    alignment: alignment,
    cacheWidth: 768,
    filterQuality: FilterQuality.medium,
  );
}
