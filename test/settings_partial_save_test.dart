// A phone that lost its local data and could not read the account's settings
// shows defaults. Changing one setting then must not save the others.
import 'dart:convert';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/repository/migration/settings_migration_service.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  late SupabaseClient client;
  late ProviderContainer container;

  final server = MockClient((request) async {
    if (!request.url.path.endsWith('/user_engine_settings')) {
      return http.Response('{}', 200, request: request);
    }
    http.Response offline() =>
        http.Response('{"message":"offline"}', 400, request: request);
    if (request.method == 'GET') {
      if (failRead) return offline();
      return http.Response(
        jsonEncode([if (row.isNotEmpty) row]),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    }
    if (failWrite) return offline();
    final onlyIfMissing =
        request.headers['Prefer']?.contains('ignore-duplicates') ?? false;
    if (!onlyIfMissing || row.isEmpty) {
      if (row.isEmpty) row.addAll(_tableDefaults);
      row.addAll(jsonDecode(request.body) as Map<String, dynamic>);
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

  setUpAll(() async {
    databaseFactory = databaseFactorySqflitePlugin;
    SharedPreferences.setMockInitialValues({'sound_enabled': true});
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

  setUp(() {
    row = _saved();
    failRead = true;
    failWrite = false;
    final cache = _MemoryCache();
    container = ProviderContainer(
      overrides: [
        boardSettingsClientProvider.overrideWithValue(client),
        boardSettingsCacheProvider.overrideWithValue(cache),
        engineSettingsClientProvider.overrideWithValue(client),
        engineSettingsCacheProvider.overrideWithValue(cache),
      ],
    );
    addTearDown(container.dispose);
  });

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

  test('with no row on the account, a change not sent yet still shows and '
      'goes', () async {
    row = {};
    await container.read(boardSettingsProviderNew.future);
    await container.read(engineSettingsProviderNew.future);
    final board = container.read(boardSettingsProviderNew.notifier);
    final engine = container.read(engineSettingsProviderNew.notifier);
    failWrite = true;
    await board.toggleSound(false);
    await engine.togglePvArrows(false);
    await pumpEventQueue();
    failWrite = failRead = false;
    await board.refresh();
    await engine.refresh();
    await pumpEventQueue();
    expect(
      container.read(boardSettingsProviderNew).requireValue.soundEnabled,
      isFalse,
    );
    expect(
      container.read(engineSettingsProviderNew).requireValue.showPvArrows,
      isFalse,
    );
    expect(row['sound_enabled'], isFalse);
    expect(row['show_pv_arrows'], isFalse);
    expect(row['pip_mode'], 1);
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
}
