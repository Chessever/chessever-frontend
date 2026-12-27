import 'dart:convert';

import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/library/saved_game_order.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/utils/pgn_multi_parser.dart';
import 'package:chessever2/widgets/game_filter/game_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// An imported game's id is its identity for its board, its saved copies and
/// its likes: two imports must not hand different games the same one.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const first = '[Event "A"]\n[Result "1-0"]\n\n1. e4 e5 2. Qh5 Nc6 1-0';
  const second = '[Event "B"]\n[Result "0-1"]\n\n1. f3 e5 2. g4 Qh4# 0-1';

  test(
    'different games in the same place of two imports get different ids',
    () {
      final a = parsePgnsToChessGames(first).single.chessGame.gameId;
      final b = parsePgnsToChessGames(second).single.chessGame.gameId;
      expect(a, isNot(b));
      expect(a, startsWith('imported_'));
    },
  );

  test('the same game in the same place keeps its id, run after run', () {
    expect(importedGameId(first, 0), importedGameId(first, 0));
    expect(importedGameId(first, 0), importedGameId('  $first\n', 0));
    // Two copies of one game in one file are still two places.
    expect(importedGameId(first, 0), isNot(importedGameId(first, 1)));
  });

  test('every game of a multi-game file has its own id', () {
    final games = parsePgnsToChessGames('$first\n\n$second');
    expect(games, hasLength(2));
    expect(games[0].chessGame.gameId, isNot(games[1].chessGame.gameId));
  });

  group('games of one file', () {
    late _SavedGamesServer server;
    late LibraryRepository repository;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'http://127.0.0.1:54321',
        publishableKey: 'LOCAL-FIXTURE-KEY',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async => server.answer(request)),
      );
      await Supabase.instance.client.auth.recoverSession(_session());
    });
    tearDownAll(() => Supabase.instance.dispose());
    setUp(() {
      server = _SavedGamesServer();
      repository = LibraryRepository();
    });

    Future<void> import(String file, int games) async {
      final order = await repository.startFileOrder();
      final rows = [
        for (var i = 1; i <= games; i++) _saved('$file $i', order.next()),
      ];
      for (var i = 0; i < rows.length; i += 250) {
        await repository.createSavedAnalysesBulk(
          rows.sublist(i, i + 250 > games ? games : i + 250),
        );
      }
    }

    Future<List<String>> pages() async {
      final titles = <String>[];
      while (true) {
        final page = await repository.getSavedAnalysesPaginated(
          folderId: 'database',
          filter: GameFilter.defaultFilter(),
          offset: titles.length,
        );
        titles.addAll(page.map((row) => row.title));
        if (page.length < 30) return titles;
      }
    }

    List<String> file(String name, int games) => [
      for (var i = 1; i <= games; i++) '$name $i',
    ];

    test('list in the order of the file across requests and pages', () async {
      await import('file', 300);

      expect(await pages(), file('file', 300));
      expect(
        (await repository.getSavedAnalyses(
          folderId: 'database',
        )).map((row) => row.title),
        file('file', 300),
      );
      // Installed desktop versions list by the time of the last change.
      expect(server.titlesBy('updated_at'), file('file', 300));
    });

    test('list above older saves and below a game saved afterwards', () async {
      // Rows of an older version: one time for the whole request.
      server.insertTied([for (var i = 1; i <= 70; i++) 'old $i']);
      await import('first', 40);
      await import('second', 40);
      server.now = DateTime.now().toUtc().add(const Duration(minutes: 1));
      await repository.createSavedAnalysis(_saved('single', DateTime(2020)));

      final titles = await pages();
      expect(titles.take(81), [
        'single',
        ...file('second', 40),
        ...file('first', 40),
      ]);
      expect(titles.skip(81).toSet(), file('old', 70).toSet());
      expect(titles, hasLength(151));
    });

    test('an undone removal goes back to its place', () async {
      await import('file', 5);
      final removed = SavedAnalysis.fromSupabase(server.remove('file 3'));

      await repository.createSavedAnalysis(removed, savedAt: removed.createdAt);

      expect(await pages(), file('file', 5));
    });

    test('a wrong device clock neither buries a file nor dates it ahead', () {
      final issued = DateTime.utc(2026, 12, 27, 19);
      final expires = DateTime.utc(2026, 12, 27, 20);
      DateTime start(DateTime device, {DateTime? newest}) => savedGameFileStart(
        deviceNow: device,
        sessionIssuedAt: issued,
        sessionExpiresAt: expires,
        newestSaved: newest,
      );

      final now = DateTime.utc(2026, 12, 27, 19, 30);
      expect(start(now, newest: issued), now);
      expect(start(DateTime.utc(2020)), issued);
      expect(start(DateTime.utc(2030)), expires);
      expect(start(DateTime.utc(2020), newest: now).isAfter(now), isTrue);
    });
  });
}

final _game = ChessGame.fromPgn('fixture', '1. e4 e5 *');

SavedAnalysis _saved(String title, DateTime createdAt) => SavedAnalysis(
  id: '',
  userId: 'reader',
  folderId: 'database',
  title: title,
  chessGame: _game,
  analysisState: const {},
  variationComments: const {},
  lastViewedPosition: -1,
  tags: const [],
  isFavorite: false,
  createdAt: createdAt,
  updatedAt: createdAt,
);

String _session() {
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 1800;
  return jsonEncode({
    'access_token': '${part({'alg': 'none'})}.${part({'exp': expires})}.x',
    'expires_in': 3600,
    'expires_at': expires,
    'refresh_token': 'refresh',
    'token_type': 'bearer',
    'user': {
      'id': 'reader',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00Z',
    },
  });
}

/// `user_saved_analyses` as PostgREST serves it: one clock reading per
/// request, times to the microsecond, and tied rows as the index holds them.
class _SavedGamesServer {
  final _rows = <Map<String, dynamic>>[];
  DateTime now = DateTime.now().toUtc();
  int _ids = 0;

  void insertTied(List<String> titles) => _insert([
    for (final title in titles) _saved(title, now).toSupabaseInsert(),
  ]);

  List<Map<String, dynamic>> _insert(List<Map<String, dynamic>> rows) {
    final added = [
      for (final row in rows)
        <String, dynamic>{
          'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
          ...row,
          // Random to a reader, as the server's ids are.
          'id': '${(++_ids * 7919) % 100003}'.padLeft(6, '0'),
        },
    ];
    _rows.addAll(added);
    return added;
  }

  Map<String, dynamic> remove(String title) {
    final row = _rows.singleWhere((row) => row['title'] == title);
    _rows.remove(row);
    return row;
  }

  List<String> titlesBy(String column) => [
    for (final row in _ordered(_rows, '$column.desc')) row['title'] as String,
  ];

  List<Map<String, dynamic>> _ordered(
    List<Map<String, dynamic>> rows,
    String order,
  ) {
    return [...rows]..sort((a, b) {
      for (final term in order.split(',')) {
        final column = term.split('.').first;
        final by =
            column == 'id'
                ? (a[column] as String).compareTo(b[column] as String)
                : DateTime.parse(
                  a[column] as String,
                ).compareTo(DateTime.parse(b[column] as String));
        if (by != 0) return term.contains('.desc') ? -by : by;
      }
      return _rows.indexOf(a).compareTo(_rows.indexOf(b));
    });
  }

  http.Response answer(http.Request request) {
    expect(request.url.path, '/rest/v1/user_saved_analyses');
    final query = request.url.queryParameters;
    final single = (request.headers['Accept'] ?? '').contains('pgrst.object');
    List<Map<String, dynamic>> rows;
    if (request.method == 'POST') {
      final body = jsonDecode(request.body);
      rows = _insert([
        for (final row in body is List ? body : [body])
          row as Map<String, dynamic>,
      ]);
    } else {
      final offset = int.parse(query['offset'] ?? '0');
      final limit = int.parse(query['limit'] ?? '1000');
      rows =
          _ordered(
            _rows,
            query['order'] ?? 'id.asc',
          ).skip(offset).take(limit).toList();
    }
    return http.Response(
      jsonEncode(single ? rows.single : rows),
      200,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }
}
