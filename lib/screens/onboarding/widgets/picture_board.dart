import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';

/// The phone's own board, in the colors and pieces every reader starts with,
/// to look at only.
class PictureBoard extends StatelessWidget {
  const PictureBoard({
    super.key,
    required this.size,
    required this.fen,
    required this.move,
  });

  static const _look = BoardSettingsNew();

  final double size;
  final String fen;

  /// The last move, marked on the board.
  final Move move;

  @override
  Widget build(BuildContext context) => StaticChessboard(
    size: size,
    orientation: Side.white,
    fen: fen,
    lastMove: move,
    settings: StaticChessboardSettings(
      enableCoordinates: false,
      colorScheme: _look.colorScheme,
      pieceAssets: _look.pieceAssets,
      animationDuration: const Duration(milliseconds: 280),
    ),
  );
}
