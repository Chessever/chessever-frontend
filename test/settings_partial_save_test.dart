// A phone that lost its local data and could not read the account's settings
// shows defaults. Changing one setting then must not save the others.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/pip_mode_provider.dart';
import 'package:chessever2/repository/authentication/auth_repository.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/migration/settings_migration_service.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/utils/unsaved_columns.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/phone_prefs.dart';

class _MemoryCache implements AppDatabase {
  final values = <String, String>{};
  @override
  Future<String?> getString(String key) async => values[key];
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  Future<void> remove(String key) async => values.remove(key);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FlakyCache extends _MemoryCache {
  bool failing = false;
  @override
  Future<String?> getString(String key) async =>
      failing ? throw Exception('locked') : super.getString(key);
}

/// The reader's own choices, none of them a default.
Map<String, dynamic> _saved() => {
  'id': 'row',
  'user_id': 'reader',
  'created_at': '2026-09-08T00:00:00Z',
  'updated_at': '2026-09-08T00:00:00Z',
  'board_color_index': 3,
  'board_theme_index': 4,
  'show_evaluation_bar': false,
  'sound_enabled': false,
  'chat_enabled': false,
  'piece_style_index': 5,
  'games_list_view_mode_index': 2,
  'use_figurine': false,
  'show_coordinates': false,
  'raw_pgn_mode': true,
  'pip_mode': 0,
  'show_engine_gauge': false,
  'show_depth_overlay': false,
  'show_pv_arrows': false,
  'show_engine_analysis': false,
  'search_time_index': 0,
  'engine_lines_view_index': 0,
  'principal_variation_index': 4,
  'max_arrows_on_board': 0,
  'engine_source': 'toby',
  'toby_enabled': false,
};

/// What the table itself puts in a new row.
const _tableDefaults = {
  'id': 'row',
  'created_at': '2026-09-08T00:00:00Z',
  'updated_at': '2026-09-08T00:00:00Z',
  'board_color_index': 0,
  'board_theme_index': 9,
  'show_evaluation_bar': true,
  'sound_enabled': true,
  'chat_enabled': true,
  'piece_style_index': 0,
  'games_list_view_mode_index': 1,
  'use_figurine': true,
  'show_coordinates': true,
  'raw_pgn_mode': false,
  'pip_mode': 0,
  'show_engine_gauge': true,
  'show_depth_overlay': true,
  'show_pv_arrows': true,
  'show_engine_analysis': true,
  'search_time_index': 0,
  'engine_lines_view_index': 1,
  'principal_variation_index': 2,
  'max_arrows_on_board': 2,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, dynamic> row;
  late bool failRead;
  late bool failWrite;
  late bool noNetwork;
  late Completer<void>? heldRead;
  late Map<String, Object?>? rejects;
  var deletion = (200, '{"deleted":true}');
  late SupabaseClient client;
  late _MemoryCache cache;
  late ProviderContainer container;

  final server = MockClient((request) async {
    if (request.url.path.endsWith('/rpc/delete_user_account')) {
      if (noNetwork) throw const SocketException('no network');
      return http.Response(
        deletion.$2,
        deletion.$1,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    }
    if (!request.url.path.endsWith('/user_engine_settings')) {
      return http.Response('{}', 200, request: request);
    }
    if (noNetwork) throw const SocketException('no network');
    http.Response offline() =>
        http.Response('{"message":"offline"}', 400, request: request);
    if (request.method == 'GET') {
      await heldRead?.future;
      if (failRead) return offline();
      return http.Response(
        jsonEncode([if (row.isNotEmpty) row]),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    }
    if (failWrite) return offline();
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    if (rejects?.entries.any((e) => body[e.key] == e.value) ?? false) {
      return http.Response(
        '{"code":"23514","message":"violates check constraint"}',
        400,
        request: request,
      );
    }
    final onlyIfMissing =
        request.headers['Prefer']?.contains('ignore-duplicates') ?? false;
    if (!onlyIfMissing || row.isEmpty) {
      if (row.isEmpty) row.addAll(_tableDefaults);
      row.addAll(body);
    }
    return http.Response('', 201, request: request);
  });

  final session = jsonEncode(
    Session(
      accessToken: 'LOCAL-FIXTURE-TOKEN',
      refreshToken: 'LOCAL-FIXTURE-REFRESH',
      tokenType: 'bearer',
      expiresIn: 3600,
      user: const User(
        id: 'reader',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-09-08T00:00:00Z',
      ),
    ).toJson(),
  );

  tearDownAll(() => Supabase.instance.dispose());
  setUpAll(() async {
    databaseFactory = databaseFactorySqflitePlugin;
    await phonePrefs({'sound_enabled': true});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'LOCAL-FIXTURE-KEY',
      httpClient: server,
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
    client = Supabase.instance.client;
    await client.auth.recoverSession(session);
  });

  /// The app started again, with what this phone keeps on disk.
  void start() {
    container = ProviderContainer(
      overrides: [
        boardSettingsClientProvider.overrideWithValue(client),
        boardSettingsCacheProvider.overrideWithValue(cache),
        engineSettingsClientProvider.overrideWithValue(client),
        engineSettingsCacheProvider.overrideWithValue(cache),
      ],
    );
    addTearDown(container.dispose);
  }

  setUp(() {
    row = _saved();
    failRead = true;
    failWrite = noNetwork = false;
    heldRead = null;
    rejects = null;
    cache = _MemoryCache();
    start();
  });

  /// Another device changed [columns] on the account.
  void elsewhere(Map<String, Object?> columns, {required Duration ago}) {
    row.addAll({
      ...columns,
      'updated_at': DateTime.now().toUtc().subtract(ago).toIso8601String(),
    });
  }

  /// What [change] did to the account's row.
  Future<Map<String, dynamic>> changed(Future<void> Function() change) async {
    final before = Map.of(row);
    await change();
    await pumpEventQueue();
    return {
      for (final e in row.entries)
        if (e.key != 'updated_at' && e.value != before[e.key]) e.key: e.value,
    };
  }

  test('opened again, it shows what this phone kept before the account '
      'answers', () async {
    failRead = false;
    await container.read(boardSettingsProviderNew.future);
    await container.read(engineSettingsProviderNew.future);
    await pumpEventQueue();
    start();
    heldRead = Completer();
    container
      ..listen(boardSettingsProviderNew, (_, _) {})
      ..listen(engineSettingsProviderNew, (_, _) {});
    // The splash waits for these two.
    final board = await container
        .read(boardSettingsProviderNew.future)
        .timeout(const Duration(seconds: 1));
    expect(board.gamesListViewModeIndex, 2);
    expect(board.boardThemeIndex, 4);
    final engine = await container
        .read(engineSettingsProviderNew.future)
        .timeout(const Duration(seconds: 1));
    expect(engine.showEngineGauge, isFalse);
    // And then what another device chose since.
    row.addAll({'board_theme_index': 6, 'show_engine_gauge': true});
    heldRead!.complete();
    await pumpEventQueue();
    expect(
      container.read(boardSettingsProviderNew).requireValue.boardThemeIndex,
      6,
    );
    expect(
      container.read(engineSettingsProviderNew).requireValue.showEngineGauge,
      isTrue,
    );
  });

  test('a board setting saves alone', () async {
    await container.read(boardSettingsProviderNew.future);
    final board = container.read(boardSettingsProviderNew.notifier);
    expect(await changed(() => board.toggleSound(true)), {
      'sound_enabled': true,
    });
  });

  test('an engine setting saves alone', () async {
    await container.read(engineSettingsProviderNew.future);
    final engine = container.read(engineSettingsProviderNew.notifier);
    expect(await changed(() => engine.togglePvArrows(true)), {
      'show_pv_arrows': true,
    });
    expect(await changed(() => engine.toggleEngineAnalysis(true)), {
      'show_engine_analysis': true,
    });
    // Choosing Toby turns it on; nothing else moves.
    row['engine_source'] = 'stockfish';
    expect(await changed(() => engine.setEngineSource(EngineSource.toby)), {
      'engine_source': 'toby',
      'toby_enabled': true,
    });
  });

  test('an account with no row gets one with the app\'s defaults', () async {
    row = {};
    await container.read(boardSettingsProviderNew.future);
    await container.read(boardSettingsProviderNew.notifier).toggleSound(false);
    expect(row['sound_enabled'], isFalse);
    expect(row['pip_mode'], 1, reason: 'the table\'s own default is off');
  });

  test('a change that could not be saved stays, and goes after the next '
      'load, or back in the app', () async {
    failRead = false;
    await container.read(boardSettingsProviderNew.future);
    final board = container.read(boardSettingsProviderNew.notifier);
    failWrite = true;
    await board.toggleSound(true);
    await container.read(engineSettingsProviderNew.future);
    final engine = container.read(engineSettingsProviderNew.notifier);
    await engine.togglePvArrows(true);
    await pumpEventQueue();
    // Still offline: a change to another setting takes both along.
    await board.toggleChat(true);
    expect(row['sound_enabled'], isFalse);
    failWrite = false;
    expect(await changed(board.refresh), {
      'sound_enabled': true,
      'chat_enabled': true,
    });
    expect(
      container.read(boardSettingsProviderNew).requireValue.soundEnabled,
      isTrue,
    );
    // The app loads these once; coming back to it sends what is left.
    expect(
      await changed(
        () async => container.read(appResumedSignalProvider.notifier).state++,
      ),
      {'show_pv_arrows': true},
    );
    // Sent once: nothing is left for the next load.
    expect(await changed(board.refresh), isEmpty);
  });

  group('an engine change before the settings load', () {
    /// This phone's own choices: the account keeps none of them.
    const own = {
      'independentGaugeControls': true,
      'showEngineGaugeOnBoard': false,
      'showEngineGaugeInGrid': false,
      'searchTimeIndex': 4,
      'showBothEngines': true,
      'showTobyGaugeInBoth': true,
      'showTobyLines': false,
      'tobyLineCountOverride': 5,
      'bothEngineArrows': 'toby',
      'boardEngineSetupCustomized': true,
    };
    final cached = {
      'showEngineGauge': false,
      'showDepthOverlay': false,
      'showPvArrows': false,
      'showEngineAnalysis': false,
      'engineLinesView': 0,
      'engineSource': 'toby',
      'pinnedDefaultStockfishCount': false,
      'tobyEnabled': true,
      'principalVariationIndex': 4,
      'maxArrowsOnBoard': 0,
      ...own,
    };

    final changes =
        <
          String,
          (Future<void> Function(EngineSettingsNotifierNew), Set<String>)
        >{
          'engine button': ((n) => n.toggleEngineAnalysis(true), {}),
          'thinking time': (
            (n) => n.setSearchTimeIndex(2),
            {'searchTimeIndex'},
          ),
          'engine': (
            (n) => n.setEngineSource(EngineSource.stockfish),
            {'showBothEngines'},
          ),
        };

    changes.forEach((name, change) {
      test('($name) keeps this phone\'s other choices', () async {
        cache.values['cached_engine_settings'] = jsonEncode(cached);
        row['toby_enabled'] = true;
        failRead = false;
        heldRead = Completer();
        container.listen(engineSettingsProviderNew, (_, _) {});
        final engine = container.read(engineSettingsProviderNew.notifier);
        await change.$1(engine);
        await pumpEventQueue();
        final shown = container.read(engineSettingsProviderNew).requireValue;
        heldRead!.complete();
        await pumpEventQueue();
        final after =
            jsonDecode(cache.values['cached_engine_settings']!) as Map;
        expect({
          for (final key in own.keys)
            if (after[key] != own[key]) key,
        }, change.$2);
        final loaded = container.read(engineSettingsProviderNew).requireValue;
        expect(loaded.showEngineAnalysis, shown.showEngineAnalysis);
        expect(loaded.searchTimeIndex, shown.searchTimeIndex);
      });
    });
  });

  group('changed offline, then the app was closed', () {
    BoardSettingsNew board() =>
        container.read(boardSettingsProviderNew).requireValue;

    /// Sees the account, goes offline, picks theme 7 and arrows, is closed.
    Future<void> changeAndClose() async {
      failRead = false;
      await container.read(boardSettingsProviderNew.future);
      await container.read(engineSettingsProviderNew.future);
      failRead = failWrite = true;
      await container
          .read(boardSettingsProviderNew.notifier)
          .setBoardThemeIndex(7);
      await container
          .read(engineSettingsProviderNew.notifier)
          .togglePvArrows(true);
      await pumpEventQueue();
      container.dispose();
      start();
    }

    Future<void> load() async {
      await container.read(boardSettingsProviderNew.future);
      await container.read(engineSettingsProviderNew.future);
      await pumpEventQueue();
    }

    test('it is sent by the next load, once', () async {
      await changeAndClose();
      failRead = failWrite = false;
      expect(await changed(load), {
        'board_theme_index': 7,
        'show_pv_arrows': true,
      });
      expect(board().boardThemeIndex, 7);
      container.dispose();
      start();
      row['board_theme_index'] = 2;
      expect(await changed(load), isEmpty);
      expect(board().boardThemeIndex, 2);
    });

    test('a later choice on another device wins', () async {
      await changeAndClose();
      failRead = failWrite = false;
      elsewhere({'board_theme_index': 2}, ago: -const Duration(minutes: 1));
      expect(await changed(load), {'show_pv_arrows': true});
      expect(board().boardThemeIndex, 2);
    });

    test('an earlier choice on another device does not', () async {
      await changeAndClose();
      failRead = failWrite = false;
      elsewhere({'board_theme_index': 2}, ago: const Duration(minutes: 1));
      expect((await changed(load))['board_theme_index'], 7);
    });
  });

  test('a record that could not be read is not overwritten', () async {
    final flaky = _FlakyCache()..values.addAll(cache.values);
    const change = {'x': 1};
    Future<void> save(UnsavedColumns unsaved, Map<String, Object?> changes) =>
        unsaved.save(
          'a',
          changes,
          isCurrent: () => true,
          read: () async => null,
          write: (_) async => throw Exception('offline'),
          onReplaced: () {},
        );
    await expectLater(
      save(UnsavedColumns('board', () => flaky), change),
      throwsException,
    );
    flaky.failing = true;
    await UnsavedColumns('board', () => flaky).over('a', {'x': 0});
    await pumpEventQueue();
    flaky.failing = false;
    expect(
      await UnsavedColumns('board', () => flaky).over('a', {'x': 0}),
      change,
    );
  });

  test('a value the database refuses does not hold up later changes', () async {
    failRead = false;
    await container.read(boardSettingsProviderNew.future);
    final board = container.read(boardSettingsProviderNew.notifier);
    rejects = {'pip_mode': 1};
    await board.setPipMode(PipMode.live);
    expect(await changed(() => board.toggleSound(true)), {
      'sound_enabled': true,
    });
  });

  test('one account\'s unsent change never reaches another, and waits for its '
      'owner', () async {
    final sent = <String, Map<String, Object?>>{};
    var offline = true;
    Future<void> save(
      UnsavedColumns unsaved,
      String owner,
      Map<String, Object?> changes,
    ) => unsaved.save(
      owner,
      changes,
      isCurrent: () => true,
      read: () async => {},
      write: (columns) async {
        if (offline) throw Exception('offline');
        (sent[owner] ??= {}).addAll(columns);
      },
      onReplaced: () {},
    );
    final first = UnsavedColumns('board', () => cache);
    await expectLater(save(first, 'a', {'x': 1}), throwsException);
    offline = false;
    expect(await first.over('b', {'x': 0}), {'x': 0});
    await save(first, 'b', {'y': 2});
    // Closed, and opened by the other account again.
    final second = UnsavedColumns('board', () => cache);
    expect(await second.over('b', {'x': 0}), {'x': 0});
    await save(second, 'b', const {});
    expect(sent, {
      'b': {'y': 2},
    });
    expect(await second.over('a', {'x': 0}), {'x': 1});
    await save(second, 'a', const {});
    expect(sent['a'], {'x': 1});
    // Another kind of settings has its own.
    expect(await UnsavedColumns('engine', () => cache).over('a', {}), isEmpty);
  });

  test('a phone too full for a database does not send a signed-in reader '
      'through onboarding again', () async {
    const db = MethodChannel('com.tekartik.sqflite');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(db, (call) async {
      final arguments = call.arguments;
      switch (call.method) {
        case 'getDatabasesPath':
          return '/LOCAL-FIXTURE-ONLY';
        case 'openDatabase':
          if ((arguments as Map)['path'] == inMemoryDatabasePath) return 1;
          throw PlatformException(
            code: 'sqlite_error',
            message: 'database or disk is full (code 13 SQLITE_FULL)',
          );
        case 'query':
          final version = '${(arguments as Map)['sql']}'.contains('version');
          return {
            'columns': ['user_version'],
            'rows': [
              if (version) [1],
            ],
          };
      }
      return null;
    });
    addTearDown(() async {
      await AppDatabase.instance.close();
      messenger.setMockMethodCallHandler(db, null);
    });
    await AppDatabase.instance.openForStartup(retryDelay: Duration.zero);
    expect(AppDatabase.instance.isTemporary, isTrue);
    expect(await OnboardingRepository().hasSeenOnboarding(), isTrue);
  });

  test('the 2025 settings migration, run again by a phone that lost its '
      'database, leaves the account\'s settings alone', () async {
    const db = MethodChannel('com.tekartik.sqflite');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      db,
      (call) async => switch (call.method) {
        'getDatabasesPath' => '/LOCAL-FIXTURE-ONLY',
        'openDatabase' => 1,
        // PRAGMA user_version; no other row matches a key.
        'query' => {
          'columns': ['user_version'],
          'rows': [
            [1],
          ],
        },
        _ => null,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(db, null));
    final migration = container.read(settingsMigrationServiceProvider);
    expect(await changed(migration.migrateSettingsToSupabase), isEmpty);
    // An account with none still gets the old values.
    row = {};
    await migration.migrateSettingsToSupabase();
    expect(row['sound_enabled'], isTrue);
  });

  group('deleting the account', () {
    setUp(() async {
      deletion = (200, '{"deleted":true}');
      await client.auth.recoverSession(session);
      container.listen(authStateProvider, (_, _) {});
      await container.read(authStateProvider.future);
    });

    Future<bool> deletes() async {
      try {
        await container.read(authStateProvider.notifier).deleteAccount();
        return true;
      } catch (_) {
        return false;
      }
    }

    bool signedIn() =>
        client.auth.currentUser != null &&
        container.read(authStateProvider).requireValue.isAuthenticated;

    test('without internet says so and leaves everything as it is', () async {
      final prefs = await phonePrefs();
      await prefs.setString('kept', 'yes');
      noNetwork = true;
      expect(await deletes(), isFalse);
      await pumpEventQueue();
      // Signed out, the reader would think the account is gone.
      expect(signedIn(), isTrue);
      expect(prefs.getString('kept'), 'yes');
      // The internet is back.
      noNetwork = false;
      expect(await deletes(), isTrue);
      await pumpEventQueue();
      expect(signedIn(), isFalse);
      expect(prefs.getString('kept'), isNull);
    });

    test('is done when the answer to an earlier try was lost', () async {
      deletion = (403, '{"code":"42501","message":"Account no longer exists"}');
      expect(await deletes(), isTrue);
      await pumpEventQueue();
      expect(signedIn(), isFalse);
    });
  });
}
