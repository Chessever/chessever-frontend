import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Goes up with every pin set or taken off, on whichever screen: an open event
/// and the lists its games stand in read their pins again.
final pinsChangedProvider = StateProvider<int>((ref) => 0);

final pinGameLocalStorage = Provider.autoDispose<_PinGameLocalStorage>(
  (ref) => _PinGameLocalStorage(ref),
);

class _PinGameLocalStorage {
  _PinGameLocalStorage(this.ref);

  final Ref ref;

  /// Runs [write], then tells everybody who shows pins. The notifier is taken
  /// first: this storage may be gone by the time the disk answers.
  Future<void> _change(Future<void> Function(AppDatabase db) write) async {
    try {
      final changed = ref.read(pinsChangedProvider.notifier);
      await write(ref.read(appDatabaseProvider));
      if (changed.mounted) changed.state++;
    } catch (e) {
      // Local storage failure is not critical
    }
  }

  String _getListKey(String tournamentId) => 'pinned_games_$tournamentId';
  String _getUnpinnedListKey(String tournamentId) =>
      'unpinned_games_$tournamentId';

  // Get pinned game IDs for a specific tournament
  Future<List<String>> getPinnedGameIds(String tournamentId) async {
    try {
      final db = ref.read(appDatabaseProvider);
      return await db.getList(key: _getListKey(tournamentId));
    } catch (e) {
      return [];
    }
  }

  // Add a pinned game ID for a specific tournament
  Future<void> addPinnedGameId(String tournamentId, String gameId) => _change(
    (db) => db.addToList(key: _getListKey(tournamentId), item: gameId),
  );

  // Remove a pinned game ID for a specific tournament
  Future<void> removePinnedGameId(String tournamentId, String gameId) =>
      _change(
        (db) => db.removeFromList(key: _getListKey(tournamentId), item: gameId),
      );

  // Get explicitly unpinned game IDs for a specific tournament
  Future<List<String>> getUnpinnedGameIds(String tournamentId) async {
    try {
      final db = ref.read(appDatabaseProvider);
      return await db.getList(key: _getUnpinnedListKey(tournamentId));
    } catch (e) {
      return [];
    }
  }

  // Persist an explicit unpin override for a specific tournament
  Future<void> addUnpinnedGameId(String tournamentId, String gameId) => _change(
    (db) => db.addToList(key: _getUnpinnedListKey(tournamentId), item: gameId),
  );

  // Remove an explicit unpin override for a specific tournament
  Future<void> removeUnpinnedGameId(String tournamentId, String gameId) =>
      _change(
        (db) => db.removeFromList(
          key: _getUnpinnedListKey(tournamentId),
          item: gameId,
        ),
      );

  // Clear all explicit unpin overrides for a specific tournament
  Future<void> clearUnpinnedGames(String tournamentId) =>
      _change((db) => db.clearList(key: _getUnpinnedListKey(tournamentId)));

  // Clear all pinned games for a specific tournament
  Future<void> clearPinnedGames(String tournamentId) =>
      _change((db) => db.clearList(key: _getListKey(tournamentId)));

  // Clear all pinned games for all tournaments
  Future<void> clearAllPinnedGames() async {
    // Note: This is less efficient with SQLite than SharedPreferences
    // but pinned games are a cache - if they get cleared, no big deal
    // We could add a method to clear by key prefix if needed
  }
}
