import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:chessever2/repository/supabase/player_trophies/player_trophies.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:lottie/lottie.dart';

/// Loads and parses each bundled or remote trophy Lottie file once and shares
/// the parsed composition between the shelf, the all-trophies sheet and the
/// opened trophy.
class TrophyLottieCache {
  TrophyLottieCache._();

  static final Map<String, Future<LottieComposition?>> _bundledFutures = {};
  static final Map<String, LottieComposition?> _bundledResolved = {};
  static final Map<String, Future<LottieComposition?>> _remoteFutures = {};
  static final Map<String, LottieComposition?> _remoteResolved = {};
  static final Set<String> _remoteFailed = {};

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
    final resolved = _remoteResolved[url];
    if (resolved != null) return Future.value(resolved);
    if (_remoteFailed.contains(url)) return Future.value(null);
    return _remoteFutures[url] ??= _fetchRemote(url);
  }

  static Future<LottieComposition?> _fetchRemote(String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        _remoteFailed.add(url);
        return null;
      }
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _remoteFailed.add(url);
        return null;
      }
      final composition = await LottieComposition.fromBytes(response.bodyBytes);
      _remoteResolved[url] = composition;
      return composition;
    } catch (error) {
      final transient =
          error is TimeoutException ||
          error is SocketException ||
          error is http.ClientException;
      if (!transient) {
        _remoteFailed.add(url);
      }
      return null;
    } finally {
      _remoteFutures.remove(url);
    }
  }

  /// Already parsed bundled art, if any.
  static LottieComposition? peekBundled(String assetPath) =>
      _bundledResolved[assetPath];

  /// Already parsed art, if any, so a destination can draw on its first frame.
  static LottieComposition? peek(PlayerTrophy trophy) {
    final url = trophy.artUrl;
    if (url != null) {
      final remote = _remoteResolved[url];
      if (remote != null) return remote;
    }
    return _bundledResolved[trophy.assetPath];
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
