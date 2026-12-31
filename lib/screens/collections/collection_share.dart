import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/screens/collections/collection_share_image_card.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/utils/share_card.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

/// The path segment a shared collection lives under on chessever.com. The
/// web page there only previews it (title, cover, the OG card) and hands the
/// visitor to the apps; the collection itself is read in-app.
const String kCollectionSharePath = 'collections';

const _webHosts = {'chessever.com', 'www.chessever.com'};
const _appScheme = 'com.chessever.app';

/// Collection details use About, Games and Players in display order.
/// Older links without a tab continue to open Games.
int collectionInitialTab(String? tab) => switch (tab) {
  'about' => 0,
  'players' => 2,
  _ => 1,
};

/// `https://chessever.com/collections/<slug>`, the link Share sends. Null for
/// a collection without a slug, which nobody else could open.
String? buildCollectionShareUrl(String? slug) {
  final s = slug?.trim();
  if (s == null || s.isEmpty) return null;
  return 'https://chessever.com/$kCollectionSharePath/'
      '${Uri.encodeComponent(s)}';
}

/// The collection slug in a shared link: `https://chessever.com/collections/<slug>`
/// (or `www.`), and the web page's app hand-off
/// `com.chessever.app://collections/<slug>`. Null for any other link.
String? collectionSlugFromUri(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  final List<String> rest;
  if ((scheme == 'https' || scheme == 'http') && _webHosts.contains(host)) {
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.isEmpty || segs.first != kCollectionSharePath) return null;
    rest = segs.sublist(1);
  } else if (scheme == _appScheme && host == kCollectionSharePath) {
    rest = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  } else {
    return null;
  }
  // pathSegments are already percent-decoded by Uri.
  final slug = rest.isEmpty ? '' : rest.first.trim();
  return slug.isEmpty ? null : slug;
}

/// Shares [collection]: a picture of its cover with "Share Image" and "Share
/// Link", or the bare link when there is no cover to picture. [context]
/// anchors the iPad share popover.
Future<void> shareCollection(
  BuildContext context,
  Collection collection,
) async {
  final url = buildCollectionShareUrl(collection.slug);
  if (url == null) return;
  final box = context.mounted ? context.findRenderObject() : null;
  final origin = box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : const Rect.fromLTWH(0, 0, 1, 1);
  AnalyticsService.instance.trackEventDetached(
    'Collection Shared',
    properties: {
      'collection_slug': collection.slug,
      'collection_kind': collection.kind.name,
    },
  );
  Future<void> sendLink() async {
    try {
      await Share.share(url, sharePositionOrigin: origin);
    } catch (e) {
      debugPrint('[Collections] share failed: $e');
    }
  }

  final coverUrl = collection.coverUrl;
  if (coverUrl == null || !context.mounted) return sendLink();
  final width = math.min(MediaQuery.sizeOf(context).width, 430.0);
  await sharePicture(
    context,
    width: width,
    card: (_) async {
      final cover = CachedNetworkImageProvider(coverUrl);
      final aspectRatio = await _aspectRatioOf(cover);
      return aspectRatio == null
          ? null
          : CollectionShareImageCard(
              width: width,
              collection: collection,
              cover: cover,
              coverAspectRatio: aspectRatio,
            );
    },
    fileName: 'chessever-collection-${collection.id}.png',
    subject: collection.title,
    url: url,
    telemetryObject: 'collection',
    failure: 'Could not share the collection',
    // The cover would not load: the link says it too.
    without: sendLink,
  );
}

/// Width over height of [image], decoding it into the cache on the way. Null
/// when it cannot be had within a few seconds.
Future<double?> _aspectRatioOf(ImageProvider image) async {
  final result = Completer<double?>();
  final stream = image.resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener(
    (info, _) {
      if (!result.isCompleted) {
        result.complete(info.image.width / info.image.height);
      }
      info.dispose();
    },
    onError: (_, __) {
      if (!result.isCompleted) result.complete(null);
    },
  );
  stream.addListener(listener);
  try {
    return await result.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () => null,
    );
  } finally {
    stream.removeListener(listener);
  }
}
