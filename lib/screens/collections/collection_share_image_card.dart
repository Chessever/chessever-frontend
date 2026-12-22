import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/screens/collections/collections_screen.dart'
    show collectionEventLine;
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/share_card.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:flutter/material.dart';

/// The picture a shared collection goes out as: its cover, title, author and
/// size. Only what the catalog shows everyone, never a game, so a Premium or
/// paid book can be shared by anybody.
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

  static const _padH = 22.0;
  static const _coverMaxHeight = 280.0;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    return MediaQuery(
      data: const MediaQueryData(devicePixelRatio: 3.0),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Material(
          color: p.bg,
          child: SizedBox(
            width: width,
            child: ShareCardColumn(
              children: [_buildHeader(p), _buildBody(p), _buildFooter(p)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(ShareCardPalette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(_padH, 22, _padH, 14),
      child: Row(
        children: [
          _logo(26),
          const SizedBox(width: 9),
          Text(
            'ChessEver',
            style: AppTypography.textSmBold.copyWith(
              color: p.textHi,
              fontSize: 15,
              letterSpacing: 0.2,
            ),
          ),
          const Spacer(),
          Text(
            switch (collection.kind) {
              CollectionKind.book => 'BOOK',
              CollectionKind.event => 'EVENT COLLECTION',
              CollectionKind.analysis => 'ANALYSIS',
            },
            style: AppTypography.textXxsBold.copyWith(
              color: p.textLo,
              fontSize: 10,
              letterSpacing: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(ShareCardPalette p) {
    final subtitle = collection.subtitle?.trim();
    final line = subtitle != null && subtitle.isNotEmpty
        ? subtitle
        : collection.kind == CollectionKind.event
        ? collectionEventLine(
            collection.location,
            collection.dateStart,
            collection.dateEnd,
          )
        : null;
    final author = collection.author?.trim();
    final games = collection.gameCount;
    final annotated = collection.annotatedCount;
    final meta = [
      if (games > 0) games == 1 ? '1 game' : '$games games',
      if (annotated > 0) '$annotated annotated',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(_padH, 4, _padH, 20),
      child: Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _coverMaxHeight),
            child: AspectRatio(
              aspectRatio: coverAspectRatio,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.hairline),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image(image: cover, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            collection.title,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.textLgBold.copyWith(
              color: p.textHi,
              fontSize: collection.title.length > 56 ? 18 : 21,
              height: 1.2,
            ),
          ),
          if (collection.kind != CollectionKind.event &&
              author != null &&
              author.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'by $author',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.textSmMedium.copyWith(
                color: p.accentInk,
                fontSize: 14,
              ),
            ),
          ],
          if (line != null) ...[
            const SizedBox(height: 6),
            Text(
              line,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.textSmMedium.copyWith(
                color: p.textMid,
                fontSize: 13,
              ),
            ),
          ],
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              meta,
              style: AppTypography.textXxsMedium.copyWith(
                color: p.textLo,
                fontSize: 12,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter(ShareCardPalette p) {
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.hairline, width: 1)),
      ),
      padding: const EdgeInsets.fromLTRB(_padH, 15, _padH, 16),
      child: Row(
        children: [
          _logo(30),
          const SizedBox(width: 11),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'ChessEver',
                style: AppTypography.textSmBold.copyWith(
                  color: p.textHi,
                  fontSize: 14.5,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                kShareFooterSlogan,
                style: AppTypography.textXxsMedium.copyWith(
                  color: p.textLo,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            'chessever.com',
            style: AppTypography.textXsBold.copyWith(
              color: p.accentInk,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _logo(double size) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: Image.asset(
        PngAsset.newAppLogo,
        width: size,
        height: size,
        fit: BoxFit.cover,
      ),
    );
  }
}
