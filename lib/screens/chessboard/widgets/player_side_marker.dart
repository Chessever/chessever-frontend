import 'package:flutter/widgets.dart';

/// The small square before a player's name that says which pieces they had.
///
/// Literal piece colours in both themes: White is a white square, Black a
/// black one. Before 40.5.3 the info sheet took the theme's ink and paper,
/// so on the light sheet White drew dark and Black light (the sides read
/// swapped). Each square carries a faint edge of its own tone, so the white
/// one stays visible on the light sheet and the black one on the dark sheet.
class PlayerSideMarker extends StatelessWidget {
  const PlayerSideMarker({
    super.key,
    required this.isWhite,
    required this.size,
    this.radius = 2,
  });

  final bool isWhite;
  final double size;
  final double radius;

  static const Color whiteFill = Color(0xFFFFFFFF);
  static const Color blackFill = Color(0xFF141414);
  static const Color _whiteEdge = Color(0x59000000);
  static const Color _blackEdge = Color(0x4DFFFFFF);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isWhite ? whiteFill : blackFill,
        border: Border.all(color: isWhite ? _whiteEdge : _blackEdge),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
