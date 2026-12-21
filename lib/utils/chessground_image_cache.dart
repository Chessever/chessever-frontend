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

  /// The default set's preload started at the top of `main()`, which no
  /// longer waits for it (M1). The splash waits for it, briefly, before it
  /// opens Home, so Home's first boards paint with pieces. Never fails.
  static Future<void> startupPreload = Future<void>.value();

  /// Waits for [startupPreload], at most [limit].
  static Future<void> awaitStartupPreload({
    Duration limit = const Duration(milliseconds: 500),
  }) => startupPreload.timeout(limit, onTimeout: () {});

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

    // Return the tracked future itself: handing back nextLoad left the
    // whenComplete copy unobserved, so one failed load threw twice, and the
    // identity check never matched, so _pendingLoad was never cleared.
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
