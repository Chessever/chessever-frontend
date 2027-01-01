import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Singleton SQLite database service for the app.
/// Replaces SharedPreferences for all local storage except Supabase auth.
///
/// Benefits over SharedPreferences:
/// - SQLite uses a proper database format, not XML that can corrupt
/// - Better performance for large datasets
/// - Atomic transactions
/// - No Android-specific hanging issues
class AppDatabase {
  AppDatabase._();
  static final AppDatabase _instance = AppDatabase._();
  static AppDatabase get instance => _instance;

  Database? _database;
  Completer<Database>? _initCompleter;

  /// True while this session runs on a database held in memory, because the
  /// phone has no room to create one ([openForStartup]). Nothing written to
  /// it outlives the app.
  bool get isTemporary => _temporary;
  bool _temporary = false;
  // 4s tripped on slow-storage Androids during cold start (CHESSEVER-166);
  // give the first open more headroom and retry once before failing.
  static const Duration _initTimeout = Duration(seconds: 8);
  static const String _dbFileName = 'chessever_app.db';
  String? _cachedDbPath;

  /// Table for simple key-value storage (replaces SharedPreferences)
  static const String _kvTable = 'key_value_store';

  /// Table for cached data with timestamps and user scoping
  static const String _cacheTable = 'cache_store';

  /// Table for list data (like starred items)
  static const String _listTable = 'list_store';

  /// Get the database instance, initializing if needed.
  Future<Database> get database async {
    if (_database != null) return _database!;

    // Prevent multiple simultaneous initializations
    if (_initCompleter != null) {
      return _initCompleter!.future;
    }

    _initCompleter = Completer<Database>();
    // The initiating caller awaits _initWithRetry, not this shared future.
    // Observe its failure even when no second caller joined; joined callers
    // still receive the same error. Otherwise a handled cache failure also
    // escapes as an unhandled asynchronous error.
    _initCompleter!.future.ignore();

    try {
      final db = await _initWithRetry();
      _database = db;
      _initCompleter!.complete(db);
      return db;
    } catch (e) {
      _initCompleter!.completeError(e);
      _initCompleter = null;
      rethrow;
    }
  }

  Future<Database> _initWithRetry() async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await _initDatabase().timeout(
          _initTimeout,
          onTimeout: () {
            throw TimeoutException(
              'SQLite init timed out after $_initTimeout (attempt $attempt)',
            );
          },
        );
      } on TimeoutException {
        if (attempt >= 2) rethrow;
        if (kDebugMode) {
          print('⚠️ SQLite init attempt $attempt timed out, retrying');
        }
      }
    }
  }

  Future<Database> _initDatabase() async {
    final path = await _resolveDatabasePath();

    if (kDebugMode) {
      print('SQLite database path: $path');
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      await _throwIfCorrupt(path);
    }
    return openDatabase(
      path,
      version: 1,
      singleInstance: true,
      onConfigure: _configureDatabase,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  /// Android only: throws SQLite's own error when the file is corrupt,
  /// before a normal open can touch it.
  ///
  /// A normal open there never reports corruption. Android's default error
  /// handler deletes the file and the plugin gets an empty new one, so
  /// [openForStartup] would have nothing left to copy. The plugin's read-only
  /// open installs a handler that deletes nothing. Any other failure here
  /// (older SQLite cannot open every WAL file read-only) says nothing about
  /// the file, and the normal open goes ahead.
  Future<void> _throwIfCorrupt(String path) async {
    Database? probe;
    try {
      if (!File(path).existsSync()) return;
      probe = await openReadOnlyDatabase(path, singleInstance: false);
      await probe.rawQuery('PRAGMA user_version');
      await probe.rawQuery('SELECT COUNT(*) FROM sqlite_master');
    } catch (e) {
      if (isCorruptionError(e)) rethrow;
      if (kDebugMode) print('⚠️ SQLite read-only check skipped: $e');
    } finally {
      try {
        await probe?.close();
      } catch (_) {}
    }
  }

  Future<String> _resolveDatabasePath() async {
    if (_cachedDbPath != null) return _cachedDbPath!;
    try {
      final dbDirectory = await getDatabasesPath();
      _cachedDbPath = join(dbDirectory, _dbFileName);
      return _cachedDbPath!;
    } catch (_) {
      // Fallback path if platform DB directory lookup fails.
      final documentsDirectory = await getApplicationDocumentsDirectory();
      _cachedDbPath = join(documentsDirectory.path, _dbFileName);
      return _cachedDbPath!;
    }
  }

  Future<void> _configureDatabase(Database db) async {
    // Keep pragma setup best-effort so a platform-specific pragma issue does
    // not fail DB initialization on either Android or iOS.
    await _executePragmaSafe(db, 'PRAGMA foreign_keys=ON');
    try {
      // sqflite helper uses platform-safe internals for journal mode setup.
      await db.setJournalMode('WAL');
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ SQLite journal mode WAL unavailable: $e');
      }
    }
    await _executePragmaSafe(db, 'PRAGMA synchronous=NORMAL');
    await _executePragmaSafe(db, 'PRAGMA temp_store=MEMORY');
    await _executePragmaSafe(db, 'PRAGMA busy_timeout=1000');
  }

  Future<void> _executePragmaSafe(Database db, String statement) async {
    try {
      await db.execute(statement);
    } catch (e) {
      if (kDebugMode) {
        print('⚠️ SQLite pragma failed ($statement): $e');
      }
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    // Key-value store for simple settings
    await db.execute('''
      CREATE TABLE $_kvTable (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        type TEXT NOT NULL
      )
    ''');

    // Cache store for data with timestamps and optional user scoping
    await db.execute('''
      CREATE TABLE $_cacheTable (
        key TEXT NOT NULL,
        user_id TEXT,
        value TEXT NOT NULL,
        cached_at INTEGER NOT NULL,
        PRIMARY KEY (key, user_id)
      )
    ''');

    // List store for arrays of items (starred, favorites, etc.)
    await db.execute('''
      CREATE TABLE $_listTable (
        key TEXT NOT NULL,
        user_id TEXT,
        items TEXT NOT NULL,
        PRIMARY KEY (key, user_id)
      )
    ''');

    // Create indexes for faster lookups
    await db.execute('CREATE INDEX idx_cache_key ON $_cacheTable (key)');
    await db.execute('CREATE INDEX idx_cache_user ON $_cacheTable (user_id)');
    await db.execute('CREATE INDEX idx_list_key ON $_listTable (key)');

    if (kDebugMode) {
      print(
        'SQLite database created with tables: $_kvTable, $_cacheTable, $_listTable',
      );
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Handle future schema migrations here
    if (kDebugMode) {
      print('SQLite database upgrade from v$oldVersion to v$newVersion');
    }
  }

  // ============================================
  // KEY-VALUE OPERATIONS (replaces SharedPreferences simple values)
  // ============================================

  /// Set a string value
  Future<void> setString(String key, String value) async {
    final db = await database;
    await db.insert(_kvTable, {
      'key': key,
      'value': value,
      'type': 'string',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Get a string value
  Future<String?> getString(String key) async {
    final db = await database;
    final result = await db.query(
      _kvTable,
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return result.first['value'] as String?;
  }

  /// Set an integer value
  Future<void> setInt(String key, int value) async {
    final db = await database;
    await db.insert(_kvTable, {
      'key': key,
      'value': value.toString(),
      'type': 'int',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Get an integer value
  Future<int?> getInt(String key) async {
    final db = await database;
    final result = await db.query(
      _kvTable,
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return int.tryParse(result.first['value'] as String? ?? '');
  }

  /// Set a boolean value
  Future<void> setBool(String key, bool value) async {
    final db = await database;
    await db.insert(_kvTable, {
      'key': key,
      'value': value ? '1' : '0',
      'type': 'bool',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Get a boolean value
  Future<bool?> getBool(String key) async {
    final db = await database;
    final result = await db.query(
      _kvTable,
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return result.first['value'] == '1';
  }

  /// Set a JSON-encodable object
  Future<void> setJson(String key, Object value) async {
    final db = await database;
    await db.insert(_kvTable, {
      'key': key,
      'value': jsonEncode(value),
      'type': 'json',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Get a JSON-decoded object
  Future<T?> getJson<T>(String key) async {
    final db = await database;
    final result = await db.query(
      _kvTable,
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (result.isEmpty) return null;
    final value = result.first['value'] as String?;
    if (value == null) return null;
    return jsonDecode(value) as T?;
  }

  /// Remove a key-value pair
  Future<void> remove(String key) async {
    final db = await database;
    await db.delete(_kvTable, where: 'key = ?', whereArgs: [key]);
  }

  /// Check if a key exists
  Future<bool> containsKey(String key) async {
    final db = await database;
    final result = await db.query(
      _kvTable,
      columns: ['key'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return result.isNotEmpty;
  }

  // ============================================
  // CACHE OPERATIONS (with timestamps and user scoping)
  // ============================================

  /// Set cached data with timestamp
  Future<void> setCache({
    required String key,
    required String value,
    String? userId,
  }) async {
    final db = await database;
    await db.insert(_cacheTable, {
      'key': key,
      'user_id': userId ?? '',
      'value': value,
      'cached_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Get cached data with optional staleness check
  Future<CacheEntry?> getCache({
    required String key,
    String? userId,
    Duration? maxAge,
  }) async {
    final db = await database;
    final result = await db.query(
      _cacheTable,
      columns: ['value', 'cached_at'],
      where: 'key = ? AND user_id = ?',
      whereArgs: [key, userId ?? ''],
      limit: 1,
    );

    if (result.isEmpty) return null;

    final entry = CacheEntry(
      value: result.first['value'] as String,
      cachedAt: DateTime.fromMillisecondsSinceEpoch(
        result.first['cached_at'] as int,
      ),
    );

    // Check if cache is stale
    if (maxAge != null) {
      final age = DateTime.now().difference(entry.cachedAt);
      if (age > maxAge) return null;
    }

    return entry;
  }

  /// Remove cached data
  Future<void> removeCache({required String key, String? userId}) async {
    final db = await database;
    await db.delete(
      _cacheTable,
      where: 'key = ? AND user_id = ?',
      whereArgs: [key, userId ?? ''],
    );
  }

  /// Clear all cache for a user
  Future<void> clearUserCache(String userId) async {
    final db = await database;
    await db.delete(_cacheTable, where: 'user_id = ?', whereArgs: [userId]);
  }

  /// Clear cache entries matching a key pattern
  Future<void> clearCacheByPrefix(String prefix) async {
    final db = await database;
    await db.delete(_cacheTable, where: 'key LIKE ?', whereArgs: ['$prefix%']);
  }

  /// Fetch multiple cache entries in a single SQL query.
  /// Returns a map of key → CacheEntry for keys that exist.
  Future<Map<String, CacheEntry>> getCacheMulti({
    required List<String> keys,
    String? userId,
  }) async {
    if (keys.isEmpty) return {};
    final db = await database;
    final uid = userId ?? '';
    final placeholders = List.filled(keys.length, '?').join(', ');
    final result = await db.query(
      _cacheTable,
      columns: ['key', 'value', 'cached_at'],
      where: 'key IN ($placeholders) AND user_id = ?',
      whereArgs: [...keys, uid],
    );
    final map = <String, CacheEntry>{};
    for (final row in result) {
      map[row['key'] as String] = CacheEntry(
        value: row['value'] as String,
        cachedAt: DateTime.fromMillisecondsSinceEpoch(row['cached_at'] as int),
      );
    }
    return map;
  }

  /// Fetch cache entries whose keys start with any of the provided prefixes.
  /// Prefixes are escaped for SQL LIKE matching.
  Future<Map<String, CacheEntry>> getCacheByPrefixes({
    required List<String> prefixes,
    String? userId,
  }) async {
    if (prefixes.isEmpty) return {};

    final db = await database;
    final uid = userId ?? '';
    final escapedPrefixes = prefixes.map(_escapeLikePattern).toList();
    final likeClauses = List.filled(
      escapedPrefixes.length,
      "key LIKE ? ESCAPE '\\'",
    ).join(' OR ');

    final result = await db.query(
      _cacheTable,
      columns: ['key', 'value', 'cached_at'],
      where: '($likeClauses) AND user_id = ?',
      whereArgs: [...escapedPrefixes.map((prefix) => '$prefix%'), uid],
    );

    final map = <String, CacheEntry>{};
    for (final row in result) {
      map[row['key'] as String] = CacheEntry(
        value: row['value'] as String,
        cachedAt: DateTime.fromMillisecondsSinceEpoch(row['cached_at'] as int),
      );
    }
    return map;
  }

  /// Write multiple cache entries in a single transaction.
  Future<void> setCacheBatch(
    Map<String, String> entries, {
    String? userId,
  }) async {
    if (entries.isEmpty) return;
    final db = await database;
    final uid = userId ?? '';
    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = db.batch();
    for (final entry in entries.entries) {
      batch.insert(_cacheTable, {
        'key': entry.key,
        'user_id': uid,
        'value': entry.value,
        'cached_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  String _escapeLikePattern(String value) {
    return value
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
  }

  // ============================================
  // LIST OPERATIONS (for starred items, favorites, etc.)
  // ============================================

  /// Set a list of strings
  Future<void> setList({
    required String key,
    required List<String> items,
    String? userId,
  }) async {
    final db = await database;
    await db.insert(_listTable, {
      'key': key,
      'user_id': userId ?? '',
      'items': jsonEncode(items),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Get a list of strings
  Future<List<String>> getList({required String key, String? userId}) async {
    final db = await database;
    final result = await db.query(
      _listTable,
      columns: ['items'],
      where: 'key = ? AND user_id = ?',
      whereArgs: [key, userId ?? ''],
      limit: 1,
    );

    if (result.isEmpty) return [];

    final items = result.first['items'] as String?;
    if (items == null) return [];

    final decoded = jsonDecode(items) as List;
    return decoded.cast<String>();
  }

  /// Add item to a list (atomic read-then-write in a single transaction)
  Future<void> addToList({
    required String key,
    required String item,
    String? userId,
  }) async {
    final db = await database;
    final uid = userId ?? '';
    await db.transaction((txn) async {
      final result = await txn.query(
        _listTable,
        where: 'key = ? AND user_id = ?',
        whereArgs: [key, uid],
      );

      List<String> items = [];
      if (result.isNotEmpty) {
        final raw = result.first['items'] as String?;
        if (raw != null) {
          items = (jsonDecode(raw) as List).cast<String>();
        }
      }

      if (!items.contains(item)) {
        items.add(item);
        await txn.insert(_listTable, {
          'key': key,
          'user_id': uid,
          'items': jsonEncode(items),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  /// Remove item from a list (atomic read-then-write in a single transaction)
  Future<void> removeFromList({
    required String key,
    required String item,
    String? userId,
  }) async {
    final db = await database;
    final uid = userId ?? '';
    await db.transaction((txn) async {
      final result = await txn.query(
        _listTable,
        where: 'key = ? AND user_id = ?',
        whereArgs: [key, uid],
      );

      if (result.isEmpty) return;

      final raw = result.first['items'] as String?;
      if (raw == null) return;

      final items = (jsonDecode(raw) as List).cast<String>();
      if (items.remove(item)) {
        await txn.insert(_listTable, {
          'key': key,
          'user_id': uid,
          'items': jsonEncode(items),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  /// Check if list contains item
  Future<bool> listContains({
    required String key,
    required String item,
    String? userId,
  }) async {
    final items = await getList(key: key, userId: userId);
    return items.contains(item);
  }

  /// Clear a list
  Future<void> clearList({required String key, String? userId}) async {
    final db = await database;
    await db.delete(
      _listTable,
      where: 'key = ? AND user_id = ?',
      whereArgs: [key, userId ?? ''],
    );
  }

  // ============================================
  // BATCH / TRANSACTION OPERATIONS
  // ============================================

  /// Set cache and an int key atomically in one transaction.
  /// Avoids two separate writes that compete for the SQLite lock.
  Future<void> setCacheAndInt({
    required String cacheKey,
    required String cacheValue,
    String? userId,
    required String intKey,
    required int intValue,
  }) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      await txn.insert(_cacheTable, {
        'key': cacheKey,
        'user_id': userId ?? '',
        'value': cacheValue,
        'cached_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.insert(_kvTable, {
        'key': intKey,
        'value': intValue.toString(),
        'type': 'int',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  // ============================================
  // UTILITY OPERATIONS
  // ============================================

  /// Clear all data (for logout or reset)
  Future<void> clearAll() async {
    final db = await database;
    await db.delete(_kvTable);
    await db.delete(_cacheTable);
    await db.delete(_listTable);
  }

  /// Clear all data for a specific user
  Future<void> clearAllForUser(String userId) async {
    final db = await database;
    await db.delete(_cacheTable, where: 'user_id = ?', whereArgs: [userId]);
    await db.delete(_listTable, where: 'user_id = ?', whereArgs: [userId]);
  }

  /// The keys starting with [prefix] that hold true, read in one go.
  Future<List<String>> trueKeys(String prefix) async {
    final db = await database;
    final result = await db.query(
      _kvTable,
      columns: ['key'],
      where: "substr(key, 1, ?) = ? AND value = '1'",
      whereArgs: [prefix.length, prefix],
    );
    return [for (final row in result) row['key'] as String];
  }

  /// Get all keys (for debugging)
  Future<List<String>> getAllKeys() async {
    final db = await database;
    final result = await db.query(_kvTable, columns: ['key']);
    return result.map((r) => r['key'] as String).toList();
  }

  /// Close the database
  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
      _initCompleter = null;
      _temporary = false;
    }
  }

  /// Opens the database for startup without ever discarding data on a failure
  /// that may pass: a timeout, a locked or protected file, a plugin error.
  ///
  /// Those are retried once and then rethrown, so the user sees Retry. Only a
  /// file SQLite itself reports as corrupt is replaced, and only after a copy
  /// of it is kept by [backupAndReset]. On Android that report comes from
  /// [_throwIfCorrupt]. It covers damage visible at open; damage a later query
  /// runs into is still handled by Android itself, which deletes the file.
  ///
  /// With no database on the phone and no way to create one (a full phone),
  /// the session runs on one in memory ([isTemporary]), so the app still
  /// opens. That never stands in for a database that is there.
  Future<Database> openForStartup({
    Duration retryDelay = const Duration(milliseconds: 500),
  }) async {
    final path = await _resolveDatabasePath();
    var isNew = !_holdsData(path);
    try {
      return await _openOrReset(retryDelay, onReset: () => isNew = true);
    } on DatabaseException catch (e) {
      if (!isNew || !_cannotCreate(e)) rethrow;
      if (kDebugMode) print('⚠️ No room for a database, using memory: $e');
      // The start of the file this very call failed to create, if any.
      await deleteDatabase(path);
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        singleInstance: false,
        onCreate: _onCreate,
      );
      _temporary = true;
      _initCompleter = null;
      return _database = db;
    }
  }

  /// An empty main file is one SQLite could not write its first page to: no
  /// database yet, and nothing to keep.
  static bool _holdsData(String path) {
    final file = File(path);
    return file.existsSync() && file.lengthSync() > 0;
  }

  Future<Database> _openOrReset(
    Duration retryDelay, {
    required VoidCallback onReset,
  }) async {
    try {
      return await database;
    } on TimeoutException {
      // [_initWithRetry] already tried twice. A slow disk is not corruption,
      // and a delete would queue behind the open that is still running.
      rethrow;
    } catch (first) {
      if (kDebugMode) print('⚠️ SQLite open failed, retrying: $first');
      await Future<void>.delayed(retryDelay);
      try {
        return await database;
      } catch (second) {
        if (second is TimeoutException || !isCorruptionError(second)) rethrow;
        if (kDebugMode) print('⚠️ SQLite file is corrupt: $second');
        await backupAndReset(reason: 'corrupt');
        onReset();
        return database;
      }
    }
  }

  /// What SQLite answers when it cannot create a file: the disk is full, or
  /// (the same full disk, met at another step) an I/O error or a file that
  /// cannot be opened, which the plugin may report as `open_failed` with no
  /// code. Read only for a database that does not exist yet.
  static bool _cannotCreate(DatabaseException error) {
    if (error.isOpenFailedError()) return true;
    final code = error.getResultCode();
    if (code != null) return const {13, 10, 14}.contains(code & 0xff);
    return error.toString().toLowerCase().contains('database or disk is full');
  }

  /// True only when SQLite reports the file itself as damaged
  /// (SQLITE_CORRUPT or SQLITE_NOTADB). Everything else may be transient.
  @visibleForTesting
  static bool isCorruptionError(Object error) {
    if (error is! DatabaseException) return false;
    final code = error.getResultCode();
    if (code != null) {
      // Android reports extended codes; the primary code is the low byte.
      final primary = code & 0xff;
      if (primary == 11 || primary == 26) return true;
    }
    final message = error.toString().toLowerCase();
    return message.contains('database disk image is malformed') ||
        message.contains('file is not a database') ||
        message.contains('file is encrypted or is not a database') ||
        message.contains('sqlite_corrupt') ||
        message.contains('sqlite_notadb');
  }

  /// Most backup sets kept next to the database; older ones are pruned, never
  /// the largest: on a phone that keeps failing, the newest may hold nothing.
  static const int _maxBackups = 2;

  /// Companion files SQLite may hold unflushed data in.
  static const List<String> _companionSuffixes = ['', '-wal', '-journal'];

  /// Copies the database file and its companions aside, then deletes the
  /// original so the next open starts empty.
  ///
  /// Without room for a second copy the files themselves are moved aside: a
  /// rename needs no space, and the old data is kept all the same.
  ///
  /// If neither works (file locked by data protection), nothing is deleted
  /// and [DatabaseBackupException] is thrown: no reset without a kept copy.
  /// Returns the backup path of the main file, or null when there was no file.
  Future<String?> backupAndReset({String reason = 'reset'}) async {
    await close();
    final path = await _resolveDatabasePath();
    final now = DateTime.now();
    String? backupPath;
    try {
      // An empty file is no backup, and must not push a real one out.
      if (_holdsData(path)) {
        backupPath = await _keepAside(path, reason: reason, now: now);
      }
    } on FileSystemException catch (e) {
      throw DatabaseBackupException(e);
    }
    // After a move this only clears what is left (SQLite's `-shm` index).
    await deleteDatabase(path);
    if (kDebugMode) {
      print('🧹 SQLite database reset ($reason), copy kept at $backupPath');
    }
    return backupPath;
  }

  static Future<String?> _keepAside(
    String path, {
    required String reason,
    required DateTime now,
  }) async {
    try {
      return await backupDatabaseFiles(path, reason: reason, now: now);
    } on FileSystemException catch (e) {
      if (!DatabaseBackupException(e).isOutOfSpace) rethrow;
      return moveDatabaseFiles(path, reason: reason, now: now);
    }
  }

  /// Copies `path` and its `-wal` / `-journal` files to
  /// `<path>.<reason>-<millis>[suffix]` and prunes older backup sets beyond
  /// [_maxBackups]. Returns the main backup path, or null if `path` is absent.
  /// A set that cannot be completed is removed again, so a full disk does not
  /// lose more space with every retry.
  @visibleForTesting
  static Future<String?> backupDatabaseFiles(
    String path, {
    required String reason,
    required DateTime now,
  }) async {
    final main = File(path);
    if (!await main.exists()) return null;
    final stamp = '$reason-${now.millisecondsSinceEpoch}';
    final backupPath = '$path.$stamp';
    final copies = <File>[];
    try {
      for (final suffix in _companionSuffixes) {
        final source = File('$path$suffix');
        if (!await source.exists()) continue;
        copies.add(File('$backupPath$suffix'));
        await source.copy('$backupPath$suffix');
      }
    } catch (_) {
      for (final copy in copies) {
        try {
          await copy.delete();
        } catch (_) {
          // Never written, or not a file.
        }
      }
      rethrow;
    }
    await _pruneBackups(path);
    return backupPath;
  }

  /// Moves `path` and its companions to the names [backupDatabaseFiles] would
  /// copy them to. The main file goes last, so an app killed in between finds
  /// it still there; a move that fails is undone.
  @visibleForTesting
  static Future<String?> moveDatabaseFiles(
    String path, {
    required String reason,
    required DateTime now,
  }) async {
    if (!await File(path).exists()) return null;
    final backupPath = '$path.$reason-${now.millisecondsSinceEpoch}';
    final moved = <String>[];
    try {
      for (final suffix in _companionSuffixes.reversed) {
        final source = File('$path$suffix');
        if (!await source.exists()) continue;
        await source.rename('$backupPath$suffix');
        moved.add(suffix);
      }
    } catch (_) {
      for (final suffix in moved) {
        await File('$backupPath$suffix').rename('$path$suffix');
      }
      rethrow;
    }
    await _pruneBackups(path);
    return backupPath;
  }

  static Future<void> _pruneBackups(String path) async {
    try {
      final dir = Directory(dirname(path));
      final prefix = '${basename(path)}.';
      final mains = <File>[];
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = basename(entity.path);
        if (!name.startsWith(prefix)) continue;
        if (_companionSuffixes.any((s) => s.isNotEmpty && name.endsWith(s))) {
          continue;
        }
        // Only our own '<reason>-<millis>' backups, never sqlite's own files.
        if (!RegExp(r'^[a-z]+-\d+$').hasMatch(name.substring(prefix.length))) {
          continue;
        }
        mains.add(entity);
      }
      int stampOf(File f) => int.parse(basename(f.path).split('-').last);
      mains.sort((a, b) => stampOf(b).compareTo(stampOf(a)));
      int sizeOf(File main) => [
        for (final suffix in _companionSuffixes)
          if (File('${main.path}$suffix') case final f when f.existsSync())
            f.lengthSync(),
      ].fold(0, (a, b) => a + b);
      File? largest;
      for (final main in mains) {
        if (largest == null || sizeOf(main) > sizeOf(largest)) largest = main;
      }
      for (final old in mains.skip(_maxBackups)) {
        if (identical(old, largest)) continue;
        for (final suffix in _companionSuffixes) {
          final file = File('${old.path}$suffix');
          if (await file.exists()) await file.delete();
        }
      }
    } catch (e) {
      // Pruning only bounds disk use; a failure must not block startup.
      if (kDebugMode) print('⚠️ SQLite backup pruning failed: $e');
    }
  }
}

/// The copy that must exist before a reset could not be written. Nothing was
/// deleted.
class DatabaseBackupException implements Exception {
  const DatabaseBackupException(this.cause);
  final FileSystemException cause;

  /// ENOSPC, the same number on Android and iOS.
  bool get isOutOfSpace => cause.osError?.errorCode == 28;

  @override
  String toString() => 'DatabaseBackupException($cause)';
}

/// Cache entry with value and timestamp
class CacheEntry {
  final String value;
  final DateTime cachedAt;

  CacheEntry({required this.value, required this.cachedAt});

  bool isStale(Duration maxAge) {
    return DateTime.now().difference(cachedAt) > maxAge;
  }
}

/// Riverpod provider for the database
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  return AppDatabase.instance;
});

/// Async provider that ensures database is initialized
final appDatabaseReadyProvider = FutureProvider<Database>((ref) async {
  return AppDatabase.instance.database;
});
