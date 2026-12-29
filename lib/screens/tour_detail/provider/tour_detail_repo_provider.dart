import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

abstract interface class TourSelectionStore {
  Future<void> setString(String key, String value);

  Future<String?> getString(String key);

  Future<void> remove(String key);
}

/// A store that can name its rows, so outdated picks can be cleared out.
abstract interface class ListableTourSelectionStore
    implements TourSelectionStore {
  Future<List<String>> getAllKeys();
}

class AppDatabaseTourSelectionStore implements ListableTourSelectionStore {
  const AppDatabaseTourSelectionStore();

  @override
  Future<void> setString(String key, String value) =>
      AppDatabase.instance.setString(key, value);

  @override
  Future<String?> getString(String key) => AppDatabase.instance.getString(key);

  @override
  Future<void> remove(String key) => AppDatabase.instance.remove(key);

  @override
  Future<List<String>> getAllKeys() => AppDatabase.instance.getAllKeys();
}

final tourSelectionStoreProvider = Provider<TourSelectionStore>((ref) {
  return const AppDatabaseTourSelectionStore();
});

/// App-scoped so the synchronous selection cache survives teardown and
/// recreation of [tourDetailScreenProvider].
final tourDetailRepoProvider = Provider<TourDetailRepo>((ref) {
  return TourDetailRepo(storage: ref.watch(tourSelectionStoreProvider));
});

/// Parses the SQLite payload written by [TourDetailRepo.saveSelectedTourId].
///
/// Returns null for empty, legacy plain-string (its age is unknown), or
/// otherwise unreadable values.
SectionPick? parseSectionPick(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final tourId = decoded['tourId'];
    final savedAtRaw = decoded['savedAt'];
    final savedAt = savedAtRaw is String ? DateTime.tryParse(savedAtRaw) : null;
    if (tourId is! String || tourId.isEmpty || savedAt == null) return null;
    return (id: tourId, at: savedAt);
  } catch (_) {
    return null;
  }
}

/// The section the reader picked in each event, and when. How long a pick
/// counts is up to [selectDefaultTour]: one in a league can count for months.
class TourDetailRepo {
  TourDetailRepo({
    TourSelectionStore storage = const AppDatabaseTourSelectionStore(),
    DateTime Function()? now,
  }) : _storage = storage,
       _now = now ?? DateTime.now;

  static const prefix = 'selected_tour_';
  static const _keptFor = Duration(days: 400);

  final TourSelectionStore _storage;
  final DateTime Function() _now;
  final Map<String, SectionPick> _sessionPicks = <String, SectionPick>{};
  bool _cleared = false;

  String keyFor(String groupEventId) => '$prefix$groupEventId';

  bool _outdated(SectionPick pick) => _now().difference(pick.at) > _keptFor;

  Future<void> saveSelectedTourId({
    required String groupEventId,
    required String tourId,
  }) async {
    // Set this before the first await. The dropdown callback is intentionally
    // fire-and-forget, so a fast back/re-entry must not depend on Android disk
    // I/O having completed yet.
    final at = _now().toUtc();
    _sessionPicks[groupEventId] = (id: tourId, at: at);
    await _storage.setString(
      keyFor(groupEventId),
      jsonEncode({'tourId': tourId, 'savedAt': at.toIso8601String()}),
    );
    unawaited(_clearOutdated());
  }

  /// The reader's pick in this event, however old, or null.
  Future<SectionPick?> getPick(String groupEventId) async {
    final sessionPick = _sessionPicks[groupEventId];
    if (sessionPick != null) return sessionPick;
    try {
      final raw = await _storage.getString(keyFor(groupEventId));
      final pick = parseSectionPick(raw);
      if (pick == null || _outdated(pick)) {
        if (raw != null && raw.isNotEmpty) {
          await _storage.remove(keyFor(groupEventId));
        }
        return null;
      }
      // A pick made during the read is the newer one.
      return _sessionPicks.putIfAbsent(groupEventId, () => pick);
    } catch (_) {
      // Session picks return before disk access. Without one, the event opens
      // as if nothing was picked.
      return null;
    }
  }

  /// Picks of events nobody opens again would stay for ever. Looked through
  /// once per app session, after a pick.
  Future<void> _clearOutdated() async {
    final storage = _storage;
    if (_cleared || storage is! ListableTourSelectionStore) return;
    _cleared = true;
    try {
      for (final key in await storage.getAllKeys()) {
        if (!key.startsWith(prefix)) continue;
        final pick = parseSectionPick(await storage.getString(key));
        if (pick == null || _outdated(pick)) await storage.remove(key);
      }
    } catch (_) {
      // The next session tries again.
    }
  }

  /// Optional: clear tourId for a given groupEventId
  Future<void> clearSelectedTourId(String groupEventId) async {
    _sessionPicks.remove(groupEventId);
    await _storage.remove(keyFor(groupEventId));
  }
}
