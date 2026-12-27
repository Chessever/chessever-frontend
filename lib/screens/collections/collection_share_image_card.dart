import 'dart:ui' as ui;

import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/screens/collections/collections_screen.dart'
    show collectionEventLine;
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:chessever2/utils/share_poster.dart';
import 'package:flutter/material.dart';

/// The picture a shared collection goes out as: its cover, lit by its own
/// colours, over its title, author and size. Only what the catalog shows
/// everyone, never a game, so a Premium or paid book can be shared by anybody.
class CollectionShareImageCard extends StatelessWidget {
  const CollectionShareImageCard({
    super.key,
    required this.width,
    required this.collection,
    required this.cover,
    required this.coverAspectRatio,
  });

  final double width;
  final Collection collection;

  /// The cover, already decoded, so it paints on the capture's first frame.
  final ImageProvider cover;

  /// Width over height of [cover].
  final double coverAspectRatio;

  static const _coverMaxHeight = 262.0;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final subtitle = collection.subtitle?.trim() ?? '';
    final author = collection.author?.trim() ?? '';
    final byline = collection.kind == CollectionKind.event
        ? collectionEventLine(
            collection.location,
            collection.dateStart,
            collection.dateEnd,
          )
        : author;
    final games = collection.gameCount;
    final annotated = collection.annotatedCount;
    final size = [
      if (games > 0) games == 1 ? '1 game' : '$games games',
      if (annotated > 0)
        annotated == games ? 'all annotated' : '$annotated annotated',
    ].join(', ');

    return SharePoster(
      width: width,
      backdrop: _CoverLight(cover: cover),
      footnote: size.isEmpty ? null : size,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _coverMaxHeight),
            child: AspectRatio(
              aspectRatio: coverAspectRatio,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: p.isLight ? 0.22 : 0.45,
                      ),
                      offset: const Offset(0, 14),
                      blurRadius: 30,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image(
                    image: cover,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.high,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        SharePosterHeadline(
          collection.title,
          size: 36,
          minSize: 25,
          maxLines: 4,
          textAlign: TextAlign.center,
        ),
        for (final line in [
          if ((byline ?? '').trim().isNotEmpty) byline!.trim(),
          if (subtitle.isNotEmpty) subtitle,
        ]) ...[
          const SizedBox(height: 7),
          Text(
            line,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: sharePosterText(p.textMid, size: 14, height: 1.3),
          ),
        ],
      ],
    );
  }
}

/// The cover's own colours as a glow behind it, dimmed enough for text.
class _CoverLight extends StatelessWidget {
  const _CoverLight({required this.cover});

  final ImageProvider cover;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: 44,
              sigmaY: 44,
              tileMode: TileMode.mirror,
            ),
            child: Image(image: cover, fit: BoxFit.cover),
          ),
          // Kept quiet enough for text whatever the cover's colours.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  p.bg.withValues(alpha: p.isLight ? 0.62 : 0.5),
                  p.bg.withValues(alpha: p.isLight ? 0.94 : 0.88),
                ],
                stops: const [0, 0.75],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
