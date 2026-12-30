import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Service for fetching FIDE player photos from Supabase storage.
///
/// Photos are stored/cached by an edge function. We call the function first so
/// missing photos get fetched/uploaded automatically. Returns null if no valid
/// photo exists for the player.
///
/// Caching strategy:
/// - Positive URLs are cached for the session.
/// - "Confirmed absent" (the edge function reported no photo) is cached for
///   the session, because that answer already carries the function's own TTL.
/// - Transient failures (network exception, non-200) are backed off, longer
///   each time, then retried ([retryIn]), so a single blip does not leave a
///   player without a photo.
/// - Concurrent lookups for the same player share one request.
///
/// **Placeholder rejection is the edge function's job, not this client's.**
/// The function validates the *source* bytes from FIDE against a 5KB floor
/// before it ever uploads, and re-checks the stored file's size on a storage
/// hit. What it hands back is a Supabase render-CDN URL for a 300x300 WebP —
/// a re-encoded, downscaled derivative whose byte size has no fixed relation
/// to that floor. Re-applying a source-sized threshold to it here rejected
/// perfectly good headshots, and because a rejection was recorded as
/// "confirmed absent" the player then showed initials for the rest of the
/// session with no retry. `PlayerInitialsAvatar` still does pixel-level
/// black/placeholder detection on the decoded image, and falls back to
/// initials on any load error, so a bad or missing file degrades correctly
/// without this layer guessing from a byte count.
class FidePhotoService {
  FidePhotoService._();

  /// How long to wait before retrying, after the first transient failure in a
  /// row, the second, and so on; the last one repeats.
  static const List<Duration> transientRetryBackoffs = [
    Duration(seconds: 3),
    Duration(seconds: 10),
    Duration(seconds: 30),
    Duration(minutes: 2),
  ];

  /// Positive cache: fideId -> resolved URL.
  static final Map<String, String> _urlCache = {};

  /// Confirmed-absent: the edge function reported no photo for this player.
  /// Persists for the session.
  static final Set<String> _confirmedAbsent = {};

  /// Client-side rate limit matching the edge function's PER_IP_LIMIT (20 / 10s).
  static const int _maxConcurrent = 4;
  static const int _windowLimit = 16;
  static const Duration _windowDuration = Duration(milliseconds: 10500);
  static int _activeCount = 0;
  static final Queue<DateTime> _windowHits = Queue<DateTime>();
  static final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  /// Whether the edge function has already confirmed no photo exists.
  static bool isConfirmedAbsent(String fideId) =>
      _confirmedAbsent.contains(fideId);

  /// The cached photo URL for [fideId], if already resolved this session.
  static String? cachedPhotoUrl(String fideId) => _urlCache[fideId];

  static Future<void> _acquireSlot() async {
    while (true) {
      while (_activeCount >= _maxConcurrent) {
        final waiter = Completer<void>();
        _waiters.addLast(waiter);
        await waiter.future;
      }
      final now = DateTime.now();
      while (_windowHits.isNotEmpty &&
          now.difference(_windowHits.first) >= _windowDuration) {
        _windowHits.removeFirst();
      }
      if (_windowHits.length >= _windowLimit) {
        final remaining = _windowDuration - now.difference(_windowHits.first);
        if (remaining > Duration.zero) {
          await Future<void>.delayed(remaining);
        }
        continue;
      }
      _activeCount++;
      _windowHits.addLast(now);
      return;
    }
  }

  static void _releaseSlot() {
    if (_activeCount > 0) _activeCount--;
    while (_waiters.isNotEmpty && _activeCount < _maxConcurrent) {
      final waiter = _waiters.removeFirst();
      if (!waiter.isCompleted) {
        waiter.complete();
        break;
      }
    }
  }

  /// Transient failures in a row, and when the last one was.
  static final Map<String, ({int count, DateTime at})> _transientFailures = {};

  static void _markTransientFailure(String fideId) {
    _transientFailures[fideId] = (
      count: (_transientFailures[fideId]?.count ?? 0) + 1,
      at: DateTime.now(),
    );
  }

  /// How long until a lookup that failed for now may be asked again; null for
  /// a player with an answer, a photo or a confirmed none.
  static Duration? retryIn(String fideId) {
    final failure = _transientFailures[fideId];
    if (failure == null) return null;
    final last = transientRetryBackoffs.length - 1;
    final wait = transientRetryBackoffs[math.min(failure.count - 1, last)];
    final left = wait - DateTime.now().difference(failure.at);
    return left.isNegative ? Duration.zero : left;
  }

  /// Lookups currently in flight, keyed by fideId.
  ///
  /// Several widgets routinely ask for the same player at once — a scorecard
  /// header beside a list row, or three avatars in the onboarding cluster.
  /// Without this each one invoked the edge function separately, multiplying
  /// cold starts and pushing the function's own per-IP rate limit toward the
  /// point where it starts answering from its degraded path.
  static final Map<String, Future<String?>> _inFlight = {};

  /// Fetches or retrieves a cached FIDE profile photo URL.
  ///
  /// Returns null if no valid photo exists for the player.
  static Future<String?> getPhotoUrl(
    String fideId, {
    bool forceRefresh = false,
  }) async {
    if (fideId.isEmpty) return null;

    if (!forceRefresh) {
      final cached = _urlCache[fideId];
      if (cached != null) return cached;
      if (_confirmedAbsent.contains(fideId)) return null;
      if ((retryIn(fideId) ?? Duration.zero) > Duration.zero) return null;
      final pending = _inFlight[fideId];
      if (pending != null) return pending;
    }

    final request = _resolvePhotoUrl(fideId, forceRefresh: forceRefresh);
    _inFlight[fideId] = request;
    try {
      return await request;
    } finally {
      _inFlight.remove(fideId);
    }
  }

  static Future<String?> _resolvePhotoUrl(
    String fideId, {
    required bool forceRefresh,
  }) async {
    await _acquireSlot();
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'fetch-fide-photo-webp',
        method: HttpMethod.get,
        queryParameters: <String, dynamic>{
          'fide_id': fideId,
          if (forceRefresh) 'force_refresh': 'true',
        },
      );

      if (response.status == 200 && response.data is Map) {
        final data = Map<String, dynamic>.from(response.data as Map);
        final url = data['url'] as String?;

        if (url == null || url.isEmpty) {
          // The function distinguishes "this player has no photo" from "we
          // could not reach FIDE just now". Only the former is an answer.
          if (data['transient'] == true) {
            debugPrint(
              'FIDE photo unavailable for $fideId '
              '(transient: ${data['reason']}); will retry',
            );
            _markTransientFailure(fideId);
          } else {
            _markConfirmedAbsent(fideId);
          }
          return null;
        }

        // Rate-limited responses return an unverified URL without checking
        // storage; return it for this call without pinning it for the session.
        if (data['source'] == 'rate_limited') {
          return url;
        }

        _markResolved(fideId, url);
        return url;
      }

      // Non-200 from edge function: transient. Log, back off briefly, retry later.
      debugPrint('FIDE photo error (${response.status}): ${response.data}');
    } catch (e) {
      debugPrint('Failed to fetch FIDE photo for $fideId: $e');
    } finally {
      _releaseSlot();
    }

    _markTransientFailure(fideId);
    return null;
  }

  /// The photo we already keep of a player, straight from storage, or an
  /// address that answers with an error when we keep none. For a crowd of
  /// small faces, where a lookup for each would be too many.
  static String storedPhotoUrl(int fideId) =>
      Supabase.instance.client.storage
          .from('player-photos')
          .getPublicUrl(
            'fide/$fideId.jpg',
            transform: const TransformOptions(
              width: 300,
              height: 300,
              resize: ResizeMode.cover,
              quality: 80,
            ),
          );

  static void _markResolved(String fideId, String url) {
    _urlCache[fideId] = url;
    _confirmedAbsent.remove(fideId);
    _transientFailures.remove(fideId);
  }

  static void _markConfirmedAbsent(String fideId) {
    _urlCache.remove(fideId);
    _confirmedAbsent.add(fideId);
    _transientFailures.remove(fideId);
  }

  /// Returns the photo URL or null if fideId is null/empty.
  static Future<String?> getPhotoUrlOrNull(
    String? fideId, {
    bool forceRefresh = false,
  }) async {
    if (fideId == null || fideId.isEmpty) return null;
    return getPhotoUrl(fideId, forceRefresh: forceRefresh);
  }

  /// Answers [fideId] with [url] for the session, as a resolved lookup
  /// would: widget tests and offline previews show a player's photo with no
  /// edge function to ask.
  @visibleForTesting
  static void debugSetPhotoUrl(String fideId, String url) =>
      _markResolved(fideId, url);

  /// Clears all cached photo URLs. Useful when debugging or after updates.
  static void clearCache() {
    _urlCache.clear();
    _confirmedAbsent.clear();
    _transientFailures.clear();
    _windowHits.clear();
    debugPrint('FidePhotoService: Cache cleared');
  }

  /// Clears the cache for a specific player.
  static void clearCacheFor(String fideId) {
    _urlCache.remove(fideId);
    _confirmedAbsent.remove(fideId);
    _transientFailures.remove(fideId);
  }
}
