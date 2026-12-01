import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:motor/motor.dart';

/// The board's fallen king at the end of a decisive game: the loser's king
/// square, repainted [squareColor], with the king toppling -45 degrees on a
/// bouncy spring ([rotate]; upright over a draw tint). A [Positioned] at
/// [left], [top]: place it in the board's Stack.
class BoardFallenKingOverlay extends StatefulWidget {
  final double left;
  final double top;
  final double squareSize;
  final ImageProvider pieceImage;
  final Color squareColor;

  /// When true (win), the king topples with a bouncy -45° spring. When false
  /// (draw mint tint) it sits upright — the overlay is only used to re-draw the
  /// king above a tinted square.
  final bool rotate;

  const BoardFallenKingOverlay({
    super.key,
    required this.left,
    required this.top,
    required this.squareSize,
    required this.pieceImage,
    required this.squareColor,
    this.rotate = true,
  });

  @override
  State<BoardFallenKingOverlay> createState() => _BoardFallenKingOverlayState();
}

class _BoardFallenKingOverlayState extends State<BoardFallenKingOverlay> {
  bool _animate = false;

  @override
  void initState() {
    super.initState();
    // Trigger animation after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() => _animate = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.left,
      top: widget.top,
      child: IgnorePointer(
        child: SizedBox(
          width: widget.squareSize,
          height: widget.squareSize,
          child: Stack(
            children: [
              // Opaque background to hide the king piece underneath
              ColoredBox(
                color: widget.squareColor,
                child: const SizedBox.expand(),
              ),
              Center(
                child: widget.rotate
                    // Animate rotation with motor's bouncy spring
                    ? SingleMotionBuilder(
                        motion: const CupertinoMotion.bouncy(),
                        value: _animate
                            ? -math.pi / 4
                            : 0.0, // -45 degrees when animated
                        builder: (context, rotation, child) {
                          return Transform.rotate(
                            angle: rotation,
                            // Rotate around exact center - no offset needed
                            alignment: Alignment.center,
                            child: child,
                          );
                        },
                        child: Image(
                          image: widget.pieceImage,
                          fit: BoxFit.contain,
                        ),
                      )
                    // Upright (draw): just re-draw the king above the tint.
                    : Image(image: widget.pieceImage, fit: BoxFit.contain),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
