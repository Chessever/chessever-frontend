import 'dart:async';
import 'dart:io';

import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

/// Startup must never lose local data to a failure that may pass. Only a file
/// SQLite reports as corrupt is replaced, and a copy of it is kept first.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.tekartik.sqflite');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;
  late String dbPath;
  late List<String> calls;

  setUpAll(() {
    databaseFactory = databaseFactorySqflitePlugin;
    // AppDatabase caches its resolved path for the process, so one directory
    // serves every test in this file.
    dir = Directory.systemTemp.createTempSync('app_db_recovery');
    dbPath = '${dir.path}/chessever_app.db';
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  setUp(() {
    calls = [];
    for (final f in dir.listSync()) {
      f.deleteSync();
    }
    File(dbPath).writeAsStringSync('existing user data');
    File('$dbPath-wal').writeAsStringSync('unflushed pages');
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// [open] answers the normal open; [probe] the read-only one Android does
  /// first (a healthy file unless told otherwise).
  void answer(
    Future<Object?> Function(MethodCall call) open, {
    Future<Object?> Function()? probe,
  }) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'getDatabasesPath':
          return dir.path;
        case 'deleteDatabase':
          final path = (call.arguments as Map)['path'] as String;
          for (final s in ['', '-wal', '-journal', '-shm']) {
            final f = File('$path$s');
            if (f.existsSync()) f.deleteSync();
          }
          return null;
        case 'openDatabase':
          if ((call.arguments as Map)['readOnly'] == true) {
            return probe == null ? 99 : probe();
          }
          return open(call);
        case 'query':
          // PRAGMA user_version: already at the current schema.
          return {
            'columns': ['user_version'],
            'rows': [
              [1],
            ],
          };
      }
      // Pragmas and schema setup after a successful open.
      return null;
    });
  }

  PlatformException sqliteError(String message) =>
      PlatformException(code: 'sqlite_error', message: message);

  test('a transient open error is retried and nothing is deleted', () async {
    var opens = 0;
    answer((call) async {
      if (++opens == 1) throw sqliteError('unable to open database file');
      throw sqliteError('disk I/O error (code 10)');
    });

    await expectLater(
      AppDatabase.instance.openForStartup(retryDelay: Duration.zero),
      throwsA(isA<DatabaseException>()),
    );
    expect(opens, 2);
    expect(calls, isNot(contains('deleteDatabase')));
    expect(File(dbPath).readAsStringSync(), 'existing user data');
  });

  test('an unknown plugin error never deletes the database', () async {
    answer((call) async => throw PlatformException(code: 'OPEN_FAILED'));

    await expectLater(
      AppDatabase.instance.openForStartup(retryDelay: Duration.zero),
      throwsA(anything),
    );
    expect(calls, isNot(contains('deleteDatabase')));
    expect(File(dbPath).existsSync(), isTrue);
  });

  test(
    'a corrupt file is copied aside before a fresh database opens',
    () async {
      var opens = 0;
      answer((call) async {
        if (++opens <= 2) {
          throw sqliteError('database disk image is malformed (code 11)');
        }
        return 1; // database id
      });

      await AppDatabase.instance.openForStartup(retryDelay: Duration.zero);
      await AppDatabase.instance.close();

      expect(calls, contains('deleteDatabase'));
      expect(File(dbPath).existsSync(), isFalse);
      final backups = dir
          .listSync()
          .map((f) => f.path.split('/').last)
          .where((n) => n.startsWith('chessever_app.db.corrupt-'))
          .toList();
      expect(backups, hasLength(2), reason: 'main file and its -wal');
      final main = backups.firstWhere((n) => !n.endsWith('-wal'));
      expect(
        File('${dir.path}/$main').readAsStringSync(),
        'existing user data',
      );
      expect(
        File('${dir.path}/$main-wal').readAsStringSync(),
        'unflushed pages',
      );
    },
  );

  group('Android, whose normal open deletes a corrupt file by itself', () {
    /// What SQLiteDatabase.openDatabase does with its default error handler.
    Future<Object?> androidOpen(MethodCall _) async {
      for (final s in ['', '-wal']) {
        final f = File('$dbPath$s');
        if (f.existsSync()) f.deleteSync();
      }
      return 1;
    }

    List<String> backups() => dir
        .listSync()
        .map((f) => f.path.split('/').last)
        .where((n) => n.startsWith('chessever_app.db.corrupt-'))
        .toList();

    test('a corrupt file is copied before that open', () async {
      answer(
        androidOpen,
        probe: () async =>
            throw sqliteError('file is not a database (code 26 SQLITE_NOTADB)'),
      );
      await AppDatabase.instance.openForStartup(retryDelay: Duration.zero);
      await AppDatabase.instance.close();

      expect(backups(), hasLength(2), reason: 'main file and its -wal');
      final main = backups().firstWhere((n) => !n.endsWith('-wal'));
      expect(
        File('${dir.path}/$main').readAsStringSync(),
        'existing user data',
      );
    });

    test('a corrupt report that does not repeat resets nothing', () async {
      var probes = 0;
      answer(
        (_) async => 1,
        probe: () async => ++probes == 1
            ? throw sqliteError('database disk image is malformed (code 11)')
            : 99,
      );
      await AppDatabase.instance.openForStartup(retryDelay: Duration.zero);
      await AppDatabase.instance.close();
      expect(probes, 2);
      expect(backups(), isEmpty);
      expect(File(dbPath).readAsStringSync(), 'existing user data');
    });

    test('any other read-only failure goes on to the normal open', () async {
      var opens = 0;
      answer(
        (_) async => ++opens,
        probe: () async =>
            throw sqliteError('unable to open database file (code 14)'),
      );
      await AppDatabase.instance.openForStartup(retryDelay: Duration.zero);
      await AppDatabase.instance.close();
      expect(opens, 1);
      expect(backups(), isEmpty);
      expect(File(dbPath).readAsStringSync(), 'existing user data');
    });

    test('a missing file is not probed', () async {
      File(dbPath).deleteSync();
      var probes = 0;
      answer((_) async => 1, probe: () async => ++probes);
      await AppDatabase.instance.openForStartup(retryDelay: Duration.zero);
      await AppDatabase.instance.close();
      expect(probes, 0);
    });
  });

  test('a corrupt report that clears on retry deletes nothing', () async {
    var opens = 0;
    answer((call) async {
      if (++opens == 1) {
        throw sqliteError('file is not a database (code 26)');
      }
      return 1;
    });

    await AppDatabase.instance.openForStartup(retryDelay: Duration.zero);
    await AppDatabase.instance.close();
    expect(calls, isNot(contains('deleteDatabase')));
    expect(File(dbPath).readAsStringSync(), 'existing user data');
  });

  test('no delete when the backup copy cannot be written', () async {
    // A directory where the backup file would go makes the copy fail.
    final now = DateTime.fromMillisecondsSinceEpoch(1000);
    Directory('$dbPath.reset-1000').createSync();
    answer((call) async => 1);

    await expectLater(
      AppDatabase.backupDatabaseFiles(dbPath, reason: 'reset', now: now),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(dbPath).readAsStringSync(), 'existing user data');
    Directory('$dbPath.reset-1000').deleteSync();
  });

  test('a copy that fails half way leaves nothing behind', () async {
    // The main file copies; its -wal cannot.
    final now = DateTime.fromMillisecondsSinceEpoch(1000);
    Directory('$dbPath.reset-1000-wal').createSync();
    addTearDown(() => Directory('$dbPath.reset-1000-wal').deleteSync());

    await expectLater(
      AppDatabase.backupDatabaseFiles(dbPath, reason: 'reset', now: now),
      throwsA(isA<FileSystemException>()),
    );
    expect(File('$dbPath.reset-1000').existsSync(), isFalse);
    expect(File(dbPath).readAsStringSync(), 'existing user data');
    expect(File('$dbPath-wal').readAsStringSync(), 'unflushed pages');
  });

  test('only the two newest backup sets are kept', () async {
    for (final t in [1000, 2000, 3000]) {
      await AppDatabase.backupDatabaseFiles(
        dbPath,
        reason: 'corrupt',
        now: DateTime.fromMillisecondsSinceEpoch(t),
      );
    }
    final names = dir.listSync().map((f) => f.path.split('/').last).toSet();
    expect(names, contains('chessever_app.db'));
    expect(names, contains('chessever_app.db.corrupt-3000'));
    expect(names, contains('chessever_app.db.corrupt-3000-wal'));
    expect(names, contains('chessever_app.db.corrupt-2000'));
    expect(names, isNot(contains('chessever_app.db.corrupt-1000')));
    expect(names, isNot(contains('chessever_app.db.corrupt-1000-wal')));
  });

  group('isCorruptionError', () {
    /// The exception sqflite itself builds from a native error.
    Future<Object> wrapped(String message) async {
      answer((call) async => throw sqliteError(message));
      try {
        await databaseFactory.openDatabase('${dir.path}/probe.db');
      } catch (e) {
        return e;
      }
      fail('open should have failed');
    }

    test('SQLITE_CORRUPT and SQLITE_NOTADB, plain and extended', () async {
      expect(
        AppDatabase.isCorruptionError(
          await wrapped('database disk image is malformed (code 11)'),
        ),
        isTrue,
      );
      expect(
        AppDatabase.isCorruptionError(await wrapped('something (code 267)')),
        isTrue,
        reason: 'SQLITE_CORRUPT_VTAB, extended',
      );
      expect(
        AppDatabase.isCorruptionError(await wrapped('file is not a database')),
        isTrue,
      );
    });

    test(
      'busy, locked, I/O, open failure and timeouts are not corruption',
      () async {
        for (final m in [
          'database is locked (code 5)',
          'disk I/O error (code 10)',
          'unable to open database file (code 14)',
          'open_failed',
        ]) {
          expect(
            AppDatabase.isCorruptionError(await wrapped(m)),
            isFalse,
            reason: m,
          );
        }
        expect(
          AppDatabase.isCorruptionError(TimeoutException('slow')),
          isFalse,
        );
        expect(
          AppDatabase.isCorruptionError(PlatformException(code: 'x')),
          isFalse,
        );
      },
    );
  });
}
