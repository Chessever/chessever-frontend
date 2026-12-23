import 'dart:typed_data';

import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:chessever2/utils/share_poster.dart';
import 'package:flutter/material.dart';

/// The picture of a knockout bracket: the part the reader framed by panning
/// and zooming (see `captureBoundaryPng` + `bracketShareBoundaryKeyProvider`),
/// under the event's name.
///
/// The [snapshot] is transparent where empty. Dark lets the poster's ground
/// through; paper sets it on the live canvas's own mint, because the
/// bracket's paper match cards would lose their lift on the poster's white.
class BracketShareImageCard extends StatelessWidget {
  const BracketShareImageCard({
    super.key,
    required this.width,
    required this.eventName,
    required this.snapshot,
    required this.snapshotAspectRatio,
  });

  final double width;
  final String? eventName;
  final Uint8List snapshot;

  /// Snapshot width / height, so the framed image keeps its captured proportions
  /// (no stretch). Falls back to a portrait ratio when non-finite.
  final double snapshotAspectRatio;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final ratio = snapshotAspectRatio.isFinite && snapshotAspectRatio > 0
        ? snapshotAspectRatio
        : 3 / 4;
    final title = eventName?.trim() ?? '';
    return SharePoster(
      width: width,
      margin: 16,
      kicker: 'Bracket',
      children: [
        if (title.isNotEmpty) ...[
          SharePosterHeadline(title, size: 34, minSize: 27, maxLines: 3),
          const SizedBox(height: 16),
        ],
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: p.isLight
                ? AppColors.light.background
                : Colors.black.withValues(alpha: 0.28),
            child: AspectRatio(
              aspectRatio: ratio,
              child: Image.memory(
                snapshot,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
