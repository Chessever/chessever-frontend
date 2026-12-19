import 'package:chessground/chessground.dart';
import 'package:flutter/widgets.dart';

/// App-level coordinator for chessground's decoded piece image cache.
///
/// Chessground already lazy-loads missing images, but a board renders without
/// pieces until that async load completes. Use this before publishing a piece
/// set to visible boards so the first painted frame has decoded piece images.
class ChessgroundPieceImageCache {
  ChessgroundPieceImageCache._();

  static PieceSet? _loadedPieceSet;
  static Future<void>? _pendingLoad;

  static Future<void> ensurePieceSetLoaded(
    PieceSet pieceSet, {
    bool evictPreviousOnSwitch = false,
  }) {
    final previousLoad =
        _pendingLoad?.catchError((Object _, StackTrace _) {}) ??
        Future<void>.value();

    final nextLoad = previousLoad.then((_) async {
      final cache = ChessgroundImages.instance;
      final assets = pieceSet.assets;
      final previousPieceSet = _loadedPieceSet;
      final switchingPieceSet =
          previousPieceSet != null && previousPieceSet != pieceSet;

      if (!cache.isAllLoaded(assets)) {
        await cache.loadAll(assets, devicePixelRatio: _devicePixelRatio);
      }

      _loadedPieceSet = pieceSet;

      if (evictPreviousOnSwitch && switchingPieceSet) {
        _evictAfterNextFrame(previousPieceSet.assets, keep: assets);
      }
    });

    late final Future<void> tracked;
    tracked = nextLoad.whenComplete(() {
      if (identical(_pendingLoad, tracked)) {
        _pendingLoad = null;
      }
    });

    _pendingLoad = tracked;
    return tracked;
  }

  static double? get _devicePixelRatio =>
      WidgetsBinding.instance.platformDispatcher.implicitView?.devicePixelRatio;

  static void _evictAfterNextFrame(
    PieceAssets previousAssets, {
    required PieceAssets keep,
  }) {
    final keepAssets = keep.values.toSet();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final cache = ChessgroundImages.instance;
      for (final asset in previousAssets.values) {
        if (!keepAssets.contains(asset)) {
          cache.evict(asset);
        }
      }
    });
  }
}
