import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:chessever2/repository/supabase/player_trophies/player_trophies.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:lottie/lottie.dart';

/// Loads and parses each bundled or remote trophy Lottie file once and shares
/// the parsed composition between the shelf, the all-trophies sheet and the
/// opened trophy.
class TrophyLottieCache {
  TrophyLottieCache._();

  static const int _maxRemoteEntries = 24;
  static const Duration _remoteFailureTtl = Duration(minutes: 5);

  static final Map<String, Future<LottieComposition?>> _bundledFutures = {};
  static final Map<String, LottieComposition?> _bundledResolved = {};
  static final Map<String, Future<LottieComposition?>> _remoteFutures = {};
  static final LinkedHashMap<String, LottieComposition> _remoteResolved =
      LinkedHashMap<String, LottieComposition>();
  static final Map<String, DateTime> _remoteFailedAt = {};

  static bool _isRemoteFailed(String url) {
    final failedAt = _remoteFailedAt[url];
    if (failedAt == null) return false;
    if (DateTime.now().difference(failedAt) >= _remoteFailureTtl) {
      _remoteFailedAt.remove(url);
      return false;
    }
    return true;
  }

  static void _markRemoteFailed(String url) {
    _remoteFailedAt[url] = DateTime.now();
  }

  static LottieComposition? _getRemoteLru(String url) {
    final resolved = _remoteResolved.remove(url);
    if (resolved != null) {
      _remoteResolved[url] = resolved;
    }
    return resolved;
  }

  static void _putRemoteLru(String url, LottieComposition composition) {
    _remoteResolved.remove(url);
    _remoteResolved[url] = composition;
    while (_remoteResolved.length > _maxRemoteEntries) {
      _remoteResolved.remove(_remoteResolved.keys.first);
    }
  }

  static Future<LottieComposition?> loadBundled(String assetPath) {
    final resolved = _bundledResolved[assetPath];
    if (resolved != null) return Future.value(resolved);
    return _bundledFutures.putIfAbsent(assetPath, () async {
      try {
        final data = await rootBundle.load(assetPath);
        final composition = await LottieComposition.fromByteData(data);
        _bundledResolved[assetPath] = composition;
        return composition;
      } catch (_) {
        return null;
      }
    });
  }

  static Future<LottieComposition?> loadRemote(String url) {
    if (!url.startsWith('https://')) return Future.value(null);
    final resolved = _getRemoteLru(url);
    if (resolved != null) return Future.value(resolved);
    if (_isRemoteFailed(url)) return Future.value(null);
    return _remoteFutures[url] ??= _fetchRemote(url);
  }

  static Future<LottieComposition?> _fetchRemote(String url) async {
    try {
      if (Uri.tryParse(url)?.host.isEmpty ?? true) {
        _markRemoteFailed(url);
        return null;
      }
      // Kept on the phone, so the shelf looks the same on the next visit.
      final file = await DefaultCacheManager()
          .getSingleFile(url)
          .timeout(const Duration(seconds: 8));
      final bytes = await file.readAsBytes();
      try {
        final composition = await LottieComposition.fromBytes(bytes);
        _remoteFailedAt.remove(url);
        _putRemoteLru(url, composition);
        return composition;
      } catch (_) {
        _markRemoteFailed(url);
        unawaited(DefaultCacheManager().removeFile(url));
        return null;
      }
    } on HttpExceptionWithStatus {
      _markRemoteFailed(url);
      return null;
    } catch (_) {
      // Offline or too slow: the next visit asks again.
      return null;
    } finally {
      unawaited(_remoteFutures.remove(url));
    }
  }

  /// Reads the event artwork of a shelf ahead of its tab.
  static void warm(PlayerTrophyShelf? shelf) {
    if (shelf == null) return;
    final urls = shelf.trophies.map((t) => t.artUrl).nonNulls.toSet();
    for (final url in urls.take(12)) {
      unawaited(loadRemote(url));
    }
  }

  /// The artwork to draw, best first. An event's own artwork gets a moment to
  /// arrive, so the standard cup does not flash up in its place; when it is
  /// slower than that the standard one stands in until it comes. Null when
  /// there is nothing to draw.
  static Stream<LottieComposition?> artFor(PlayerTrophy trophy) async* {
    final url = trophy.artUrl;
    final own = url == null ? null : loadRemote(url);
    if (own != null) {
      final quick = await own.timeout(
        const Duration(milliseconds: 1500),
        onTimeout: () => null,
      );
      if (quick != null) {
        yield quick;
        return;
      }
    }
    final standard = await loadBundled(trophy.assetPath);
    if (standard != null) yield standard;
    final late = await own;
    if (late != null) {
      yield late;
    } else if (standard == null) {
      yield null;
    }
  }

  /// Already parsed art, if any, so a destination can draw on its first frame.
  static LottieComposition? peek(PlayerTrophy trophy) {
    final url = trophy.artUrl;
    if (url == null || _isRemoteFailed(url)) {
      return _bundledResolved[trophy.assetPath];
    }
    return _getRemoteLru(url);
  }
}

/// The three markers of a trophy Lottie file, as normalized progress in the
/// whole composition. Missing markers fall back to the whole timeline rather
/// than crashing.
class TrophyMarkers {
  const TrophyMarkers({
    required this.turnStart,
    required this.turnEnd,
    required this.glintStart,
    required this.glintEnd,
    required this.celebrateStart,
    required this.celebrateEnd,
  });

  final double turnStart;
  final double turnEnd;
  final double glintStart;
  final double glintEnd;
  final double celebrateStart;
  final double celebrateEnd;

  double get restProgress => (turnStart + turnEnd) / 2;

  factory TrophyMarkers.fromComposition(LottieComposition composition) {
    (double, double) segment(String name) {
      final marker = composition.getMarker(name);
      if (marker == null) return (0, 1);
      final start = marker.start.clamp(0.0, 1.0);
      final end = marker.end.clamp(0.0, 1.0);
      if (end <= start) return (0, 1);
      return (start, end);
    }

    final turn = segment('turn');
    final glint = segment('glint');
    final celebrate = segment('celebrate');
    return TrophyMarkers(
      turnStart: turn.$1,
      turnEnd: turn.$2,
      glintStart: glint.$1,
      glintEnd: glint.$2,
      celebrateStart: celebrate.$1,
      celebrateEnd: celebrate.$2,
    );
  }

  static Duration segmentDuration(
    LottieComposition composition,
    double start,
    double end,
  ) {
    final micros = composition.duration.inMicroseconds * (end - start).abs();
    return Duration(microseconds: micros.round());
  }
}

class TrophyLottieFrame extends StatelessWidget {
  const TrophyLottieFrame({
    super.key,
    required this.composition,
    required this.progress,
    required this.width,
    required this.height,
  });

  final LottieComposition composition;
  final Animation<double> progress;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Lottie(
      composition: composition,
      controller: progress,
      width: width,
      height: height,
      fit: BoxFit.contain,
      addRepaintBoundary: true,
    );
  }
}

/// Refined metallic swatches and badge tints for each trophy tier, tuned for
/// legibility on both dark and light card surfaces.
@immutable
class TrophyTierStyle {
  const TrophyTierStyle({
    required this.dotColor,
    required this.inkColor,
    required this.badgeFill,
    required this.badgeBorder,
  });

  final Color dotColor;
  final Color inkColor;
  final Color badgeFill;
  final Color badgeBorder;

  static TrophyTierStyle of(PlayerTrophyTier tier, {required bool isLight}) {
    if (isLight) {
      return switch (tier) {
        PlayerTrophyTier.gold => const TrophyTierStyle(
          dotColor: Color(0xFFC4921E),
          inkColor: Color(0xFF7D5406),
          badgeFill: Color(0x22C4921E),
          badgeBorder: Color(0x55B8861A),
        ),
        PlayerTrophyTier.silver => const TrophyTierStyle(
          dotColor: Color(0xFF788896),
          inkColor: Color(0xFF425260),
          badgeFill: Color(0x22647482),
          badgeBorder: Color(0x55647482),
        ),
        PlayerTrophyTier.bronze => const TrophyTierStyle(
          dotColor: Color(0xFFB0632D),
          inkColor: Color(0xFF7A3E14),
          badgeFill: Color(0x229A5524),
          badgeBorder: Color(0x559A5524),
        ),
      };
    }
    return switch (tier) {
      PlayerTrophyTier.gold => const TrophyTierStyle(
        dotColor: Color(0xFFE3B54D),
        inkColor: Color(0xFFE8C060),
        badgeFill: Color(0x28D9A441),
        badgeBorder: Color(0x66D9A441),
      ),
      PlayerTrophyTier.silver => const TrophyTierStyle(
        dotColor: Color(0xFFC4CDD6),
        inkColor: Color(0xFFD5DDE5),
        badgeFill: Color(0x28AEB6BE),
        badgeBorder: Color(0x66AEB6BE),
      ),
      PlayerTrophyTier.bronze => const TrophyTierStyle(
        dotColor: Color(0xFFD48B56),
        inkColor: Color(0xFFE3A06F),
        badgeFill: Color(0x28B8733F),
        badgeBorder: Color(0x66B8733F),
      ),
    };
  }
}

class TrophyArtFallback extends StatelessWidget {
  const TrophyArtFallback({
    super.key,
    required this.trophy,
    required this.width,
    required this.height,
  });

  final PlayerTrophy trophy;
  final double width;
  final double height;

  static Color colorFor(PlayerTrophyTier tier) => switch (tier) {
    PlayerTrophyTier.gold => const Color(0xFFD9A441),
    PlayerTrophyTier.silver => const Color(0xFFAEB6BE),
    PlayerTrophyTier.bronze => const Color(0xFFB8733F),
  };

  @override
  Widget build(BuildContext context) {
    final size = math.min(width, height) * 0.56;
    return SizedBox(
      width: width,
      height: height,
      child: Center(
        child: Icon(
          trophy.kind == PlayerTrophyKind.cup
              ? Icons.emoji_events_rounded
              : Icons.military_tech_rounded,
          size: size,
          color: colorFor(trophy.tier),
        ),
      ),
    );
  }
}
