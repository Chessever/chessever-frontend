import 'dart:async';
import 'dart:collection';

import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/repository/supabase/tour/tour_repository.dart';
import 'package:chessever2/utils/event_location.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Result containing image URL and fallback country code for events without images
class EventImageData {
  final String? imageUrl;
  final String? fallbackCountryCode;

  const EventImageData({this.imageUrl, this.fallbackCountryCode});

  bool get hasImage => imageUrl != null && imageUrl!.isNotEmpty;

  /// True if we have either an image or a valid fallback country flag
  bool get hasVisual =>
      hasImage ||
      (fallbackCountryCode != null && fallbackCountryCode!.isNotEmpty);
}

/// A lookup that takes longer than this counts as lost.
const Duration _lookupTimeout = Duration(seconds: 20);

/// How long after a lost lookup the next one goes out, while a card still
/// shows the event. Without it a card kept its first empty answer for as long
/// as it stayed on screen.
const Duration kEventImageRetryDelay = Duration(seconds: 20);

void _lookUpAgainLater(Ref<Object?> ref) {
  final retry = Timer(kEventImageRetryDelay, ref.invalidateSelf);
  ref.onDispose(retry.cancel);
}

const int _maxEventImageCacheEntries = 250;
const Duration _eventImageCacheKeepAlive = Duration(minutes: 10);

class _BoundedLruCache<V> {
  final LinkedHashMap<String, V> _entries = LinkedHashMap<String, V>();

  V? get(String key) {
    final value = _entries.remove(key);
    if (value != null) _entries[key] = value;
    return value;
  }

  void put(String key, V value) {
    _entries.remove(key);
    _entries[key] = value;
    while (_entries.length > _maxEventImageCacheEntries) {
      _entries.remove(_entries.keys.first);
    }
  }
}

final _eventImageLruProvider = Provider<_BoundedLruCache<EventImageData>>(
  (_) => _BoundedLruCache<EventImageData>(),
);
final _onlineCoverLruProvider = Provider<_BoundedLruCache<String>>(
  (_) => _BoundedLruCache<String>(),
);

void _keepAliveWithExpiry(Ref<Object?> ref) {
  final link = ref.keepAlive();
  Timer? expiry;
  ref.onCancel(() {
    expiry?.cancel();
    expiry = Timer(_eventImageCacheKeepAlive, link.close);
  });
  ref.onResume(() {
    expiry?.cancel();
    expiry = null;
  });
  ref.onDispose(() {
    expiry?.cancel();
  });
}

/// Fetches the image URL and fallback country for a group broadcast event
/// Returns the first tour's image from the tours table, or a country code
/// derived from location or dominant player federation if no image exists
final eventImageProvider = FutureProvider.autoDispose
    .family<EventImageData, String>((ref, groupBroadcastId) async {
      final cache = ref.read(_eventImageLruProvider);
      final cached = cache.get(groupBroadcastId);
      if (cached != null) {
        _keepAliveWithExpiry(ref);
        return cached;
      }
      try {
        final tourRepo = ref.read(tourRepositoryProvider);
        final tours = await tourRepo
            .getTourByGroupId(groupBroadcastId)
            .timeout(_lookupTimeout);

        if (tours.isEmpty) {
          return const EventImageData();
        }

        final imageUrl = _firstImageUrl(tours);

        // If any sibling tour has an image, use it for the whole event.
        if (imageUrl != null) {
          final data = EventImageData(imageUrl: imageUrl);
          cache.put(groupBroadcastId, data);
          _keepAliveWithExpiry(ref);
          return data;
        }

        final fallback = EventImageData(
          fallbackCountryCode: eventFallbackCountryCode(
            locations: [for (final tour in tours) tour.info.location],
            players: [for (final tour in tours) ...tour.players],
          ),
        );
        if (fallback.hasVisual) {
          cache.put(groupBroadcastId, fallback);
          _keepAliveWithExpiry(ref);
        }
        return fallback;
      } catch (e) {
        debugPrint(
          '[EventImageProvider] Error fetching image for $groupBroadcastId: $e',
        );
        _lookUpAgainLater(ref);
        return const EventImageData();
      }
    });

/// The cover of an online database event whose game `Site` is a chess.com
/// event URL, read from the ChessEver tour that event was relayed as
/// ([chessComEventTourSlug]). Null when no such tour or no image exists: the
/// card then draws its neutral artwork, never a flag.
final onlineEventCoverProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, tourSlug) async {
      final cache = ref.read(_onlineCoverLruProvider);
      final cached = cache.get(tourSlug);
      if (cached != null) {
        _keepAliveWithExpiry(ref);
        return cached;
      }
      try {
        final tours = await ref
            .read(tourRepositoryProvider)
            .getToursBySlugs([tourSlug])
            .timeout(_lookupTimeout);
        final image = _firstImageUrl(tours);
        if (image != null) {
          cache.put(tourSlug, image);
          _keepAliveWithExpiry(ref);
        }
        return image;
      } catch (e) {
        debugPrint('[EventImageProvider] No cover for $tourSlug: $e');
        _lookUpAgainLater(ref);
        return null;
      }
    });

String? _firstImageUrl(List<Tour> tours) {
  for (final tour in tours) {
    final image = tour.image?.trim();
    if (image != null && image.isNotEmpty) {
      return image;
    }
  }
  return null;
}

/// The country whose flag stands in for an event's missing picture: where it
/// is played, else where more than half of its players are from. An online
/// event has none, whoever plays in it.
String? eventFallbackCountryCode({
  required Iterable<String?> locations,
  List players = const [],
}) {
  if (locations.any(isOnlineEventLocation)) return null;
  for (final location in locations) {
    final code = eventLocationCountryCode(location);
    if (code != null) return code;
  }
  return _getDominantFederation(players);
}

/// Finds the dominant federation among players (if >50% from same country)
String? _getDominantFederation(List players) {
  if (players.isEmpty) return null;

  final federationCounts = <String, int>{};
  int totalWithFed = 0;

  for (final player in players) {
    final fed = player.federation;
    if (fed != null && fed.isNotEmpty) {
      totalWithFed++;
      federationCounts[fed] = (federationCounts[fed] ?? 0) + 1;
    }
  }

  if (totalWithFed == 0) return null;

  // Find the most common federation
  String? dominant;
  int maxCount = 0;
  for (final entry in federationCounts.entries) {
    if (entry.value > maxCount) {
      maxCount = entry.value;
      dominant = entry.key;
    }
  }

  // Only use if >50% of players are from this federation
  if (dominant != null && maxCount / totalWithFed > 0.5) {
    // Unknown to the table: no flag, never a guess from the first two letters
    // (FIDE's own "FID" read as Finland).
    final code = CountryUtils.toIso2Code(dominant.trim());
    return code.length == 2 && code != 'XX' ? code : null;
  }

  return null;
}
