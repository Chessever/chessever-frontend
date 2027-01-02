import 'dart:convert';
import 'dart:io';

import 'package:chessever2/providers/guest_session_provider.dart';
import 'package:chessever2/repository/authentication/guest_carrier.dart';
import 'package:chessever2/repository/authentication/guest_join.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _guest = 'guest-1';
const _anna = GuestReader(id: 'anna', identities: {'google:sub-anna'});
const _ben = GuestReader(id: 'ben', identities: {'google:sub-ben'});
const _annaSignIn = GuestSignIn(provider: 'google', subject: 'sub-anna');

GuestRow _folder(String id, String name, {bool liked = false, String? share}) =>
    {
      'id': id,
      'name': name,
      'is_liked_games': liked,
      'node_type': 'database',
      'parent_id': null,
      'share_token': share,
    };

GuestRow _game(String id, String folder, {String? source, String? notes}) => {
  'id': id,
  'folder_id': folder,
  'title': id,
  'source_game_id': source,
  'notes': notes,
  'chess_game': {'id': id, 'm': <Object>[]},
  'primary_tag': 'tactics',
};

GuestRow _star(String id, String name, [Map<String, dynamic>? metadata]) => {
  'event_id': id,
  'event_name': name,
  'metadata': metadata,
};

/// A guest with a like, a saved game with a note, a star and a player.
final _guestRows = GuestRows({
  for (final table in kGuestTables.keys) table: const [],
  'user_favorite_players': const [
    {'player_name': 'Anand, Viswanathan', 'fide_id': '5000017'},
  ],
  'user_favorite_events': [_star('ev-1', 'World Blitz')],
  'user_folders': [
    _folder('likes', 'My Likes', liked: true),
    _folder('own', 'Prep'),
  ],
  'user_saved_analyses': [
    _game('like', 'likes', source: 'game-1'),
    _game('saved', 'own', source: 'game-2', notes: 'my idea'),
  ],
});

/// An account that was read and holds nothing.
final _nothing = GuestRows({
  for (final table in kGuestTables.keys) table: const [],
});

GuestSnapshot _snapshot(GuestRows rows) => GuestSnapshot(
  guestId: _guest,
  signIn: _annaSignIn,
  savedAt: DateTime.utc(2026, 12, 27),
  rows: rows,
);

/// A server with production's keys and rules, as far as a join meets them. The
/// real client code talks to it.
class _Server {
  _Server() {
    for (final MapEntry(key: table, value: rows) in _guestRows.tables.entries) {
      tables[table] = [
        for (final row in rows) {...row, 'user_id': _guest},
      ];
    }
  }

  final tables = <String, List<GuestRow>>{};

  /// Writes after which the line drops.
  int? writesUntilDrop;

  /// Rows refused, by their title or folder, and the server's reason.
  final refused = <String, String>{};

  /// Tables that cannot be read, and the server's reason.
  final broken = <String, String>{};

  late final client = SupabaseClient(
    'http://local.test',
    'anon',
    // No real waits between tries.
    postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
    httpClient: MockClient(_answer),
  );

  List<GuestRow> of(String user, String table) => [
    for (final row in tables[table] ?? const <GuestRow>[])
      if (row['user_id'] == user || row['subscriber_id'] == user) row,
  ];

  Future<http.Response> _answer(http.Request request) async {
    http.Response answer(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );
    http.Response refuse(String code, String message) =>
        answer({'code': code, 'message': message}, 400);
    final query = request.url.queryParameters;
    final table = request.url.pathSegments.last;
    if (request.method == 'GET') {
      if (broken[table] case final code?) return refuse(code, 'broken');
      final user = (query['user_id'] ?? query['subscriber_id'])!.substring(3);
      return answer(of(user, table), 200);
    }
    if (writesUntilDrop case final left?) {
      if (left == 0) return answer({'message': 'gone'}, 503);
      writesUntilDrop = left - 1;
    }
    final body = jsonDecode(request.body);
    final rows = [
      for (final row in body is List ? body : [body])
        Map<String, dynamic>.from(row as Map),
    ];
    for (final row in rows) {
      if (row.containsKey('primary_tag')) {
        return refuse('428C9', 'cannot insert into column "primary_tag"');
      }
      if (refused[row['title'] ?? row['folder_id']] case final code?) {
        return refuse(code, 'refused');
      }
    }
    final held = tables[table] ??= [];
    Object key(GuestRow row) => [
      for (final column in kGuestTables[table]!.split(',')) row[column],
    ].join('|');
    for (final row in rows) {
      if (!held.any((own) => key(own) == key(row))) held.add(row);
    }
    return answer(const <Object>[], 201);
  }
}

String _token(String subject, String email) =>
    'h.${base64Url.encode(utf8.encode(jsonEncode({'sub': subject, 'email': email, 'name': 'Anna A'})))}.s';

/// The guest window policy: silent for a week, weekly nag after that, account
/// required at four weeks. Pure date math, so it is tested directly.
void main() {
  final now = DateTime(2026, 7, 25, 12);

  GuestSessionState guestFor({required int daysAgo, int? promptedDaysAgo}) {
    return GuestSessionState(
      startedAt: now.subtract(Duration(days: daysAgo)),
      lastPromptAt: promptedDaysAgo == null
          ? null
          : now.subtract(Duration(days: promptedDaysAgo)),
    );
  }

  group('GuestSessionState.gateAt', () {
    test('no guest clock is never gated', () {
      expect(const GuestSessionState.unknown().gateAt(now), GuestGate.none);
    });

    test('stays silent for the first week', () {
      for (final day in [0, 1, 3, 6]) {
        expect(
          guestFor(daysAgo: day).gateAt(now),
          GuestGate.none,
          reason: 'day $day should not prompt',
        );
      }
    });

    test('prompts on day 7 when never prompted before', () {
      expect(guestFor(daysAgo: 7).gateAt(now), GuestGate.softPrompt);
    });

    test('does not re-prompt within the weekly interval', () {
      expect(
        guestFor(daysAgo: 10, promptedDaysAgo: 3).gateAt(now),
        GuestGate.none,
      );
    });

    test('re-prompts once a week has passed since the last prompt', () {
      expect(
        guestFor(daysAgo: 14, promptedDaysAgo: 7).gateAt(now),
        GuestGate.softPrompt,
      );
      expect(
        guestFor(daysAgo: 21, promptedDaysAgo: 7).gateAt(now),
        GuestGate.softPrompt,
      );
    });

    test('forces sign up at four weeks regardless of recent prompts', () {
      expect(guestFor(daysAgo: 28).gateAt(now), GuestGate.forcedSignUp);
      expect(
        guestFor(daysAgo: 28, promptedDaysAgo: 0).gateAt(now),
        GuestGate.forcedSignUp,
      );
      expect(guestFor(daysAgo: 90).gateAt(now), GuestGate.forcedSignUp);
    });

    test('a start stamp in the future is treated as brand new', () {
      // Device clock moved backwards — never lock the user out over it.
      final skewed = GuestSessionState(startedAt: now.add(Duration(days: 5)));
      expect(skewed.gateAt(now), GuestGate.none);
    });

    test('a prompt stamp in the future still allows the next prompt', () {
      final skewed = GuestSessionState(
        startedAt: now.subtract(const Duration(days: 9)),
        lastPromptAt: now.add(const Duration(days: 2)),
      );
      expect(skewed.gateAt(now), GuestGate.softPrompt);
    });

    test('thresholds match the ticket: 7 days, then 28 days', () {
      expect(kGuestSoftPromptAfter, const Duration(days: 7));
      expect(kGuestSoftPromptInterval, const Duration(days: 7));
      expect(kGuestForcedSignUpAfter, const Duration(days: 28));
    });
  });

  group('what a guest made comes along', () {
    late Directory phone;
    late _Server server;
    var joined = 0;
    var today = DateTime.utc(2026, 12, 27, 12);
    final problems = <String>[];
    var pauses = 0;
    var isCurrent = true;

    /// The app as it starts on [phone].
    GuestCarrier start() => GuestCarrier(
      store: GuestSnapshotFiles(directory: () async => phone),
      rows: GuestRowsSupabase(
        () => server.client,
        pause: (time) async => pauses++,
      ),
      owners: const GuestOwners(),
      onJoined: () => joined++,
      onProblem: problems.add,
      isCurrent: (_) => isCurrent,
      now: () => today,
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPreferencesService.instance.initialize();
      phone = Directory.systemTemp.createTempSync('guest_test');
      addTearDown(() => phone.deleteSync(recursive: true));
      server = _Server();
      joined = 0;
      today = DateTime.utc(2026, 12, 27, 12);
      problems.clear();
      pauses = 0;
      isCurrent = true;
    });

    int games(String user) => server.of(user, 'user_saved_analyses').length;
    int stars(String user) => server.of(user, 'user_favorite_events').length;
    int folders(String user) => server.of(user, 'user_folders').length;

    test('everything reaches the account, once', () async {
      await start().capture(_guest, _annaSignIn);
      await start().deliver(_anna);
      await start().deliver(_anna);

      expect(server.of(_anna.id, 'user_favorite_players'), hasLength(1));
      expect(stars(_anna.id), 1);
      expect(folders(_anna.id), 2);
      expect(games(_anna.id), 2);
      expect(joined, 1);
    });

    test('a stop half way is finished on the next start, without '
        'doubles', () async {
      for (var writes = 0; writes < 5; writes++) {
        server = _Server();
        await start().capture(_guest, _annaSignIn);
        server.writesUntilDrop = writes;
        await start().deliver(_anna);
        expect(games(_anna.id), 0);

        server.writesUntilDrop = null;
        await start().deliver(_anna);
        expect(stars(_anna.id), 1);
        expect(folders(_anna.id), 2);
        expect(games(_anna.id), 2, reason: 'dropped after $writes writes');
        expect(phone.listSync(recursive: true).whereType<File>(), isEmpty);
      }
    });

    bool waits() =>
        phone.listSync(recursive: true).whereType<File>().isNotEmpty;

    test('a refused row keeps nothing else away, and what the reader removes '
        'stays away', () async {
      server.tables['book_subscriptions'] = [
        {'subscriber_id': _guest, 'folder_id': 'gone-book'},
      ];
      server.refused.addAll({'gone-book': '42501', 'saved': '23514'});
      await start().capture(_guest, _annaSignIn);
      await start().deliver(_anna);
      expect(stars(_anna.id), 1);
      expect(
        server.of(_anna.id, 'user_saved_analyses').single['title'],
        'like',
      );

      // The reader removes all of it, folders too. Then the server takes the
      // game after all: that one arrives, and no more.
      for (final rows in server.tables.values) {
        rows.removeWhere((row) => row['user_id'] == _anna.id);
      }
      await start().deliver(_anna);
      expect(folders(_anna.id) + stars(_anna.id) + games(_anna.id), 0);
      server.refused.clear();
      await start().deliver(_anna);
      expect(folders(_anna.id) + stars(_anna.id), 0);
      expect(games(_anna.id), 1);
      expect(waits(), isFalse);
    });

    test('refused things are kept for two weeks, whatever one sign-in '
        'asks', () async {
      server.refused['saved'] = '23514';
      await start().capture(_guest, _annaSignIn);
      for (var i = 0; i < 5; i++) {
        await start().deliver(_anna);
      }
      expect(waits(), isTrue);
      for (final day in [1, 2, 13]) {
        today = DateTime.utc(2026, 12, 27 + day, 12);
        await start().deliver(_anna);
        expect(waits(), isTrue, reason: 'day $day');
      }
      expect(problems, isEmpty);
      today = DateTime.utc(2026, 12, 27 + 14, 13);
      await start().deliver(_anna);
      expect(waits(), isFalse);
      expect(problems.single, 'given up: user_saved_analyses 1');
    });

    test('a fault on our side is not a refusal', () async {
      server.refused['like'] = '42P01';
      await start().capture(_guest, _annaSignIn);
      for (var day = 0; day < 20; day++) {
        today = DateTime.utc(2026, 12, 27 + day, 12);
        await start().deliver(_anna);
        await start().deliver(_anna);
      }
      expect(stars(_anna.id), 1);
      expect(problems, hasLength(20), reason: 'once a day');
      server.refused.clear();
      await start().deliver(_anna);
      expect(games(_anna.id), 2);
    });

    test(
      'games whose folders cannot be read get a folder of their own',
      () async {
        server.broken['user_folders'] = '42P01';
        await start().capture(_guest, _annaSignIn);
        server.broken.clear();
        await start().deliver(_anna);
        final folder = server.of(_anna.id, 'user_folders').single;
        expect(folder['name'], 'Guest games');
        expect(
          server.of(_anna.id, 'user_saved_analyses').map((g) => g['folder_id']),
          [folder['id'], folder['id']],
        );
      },
    );

    test('a broken table of the account holds up only itself', () async {
      final pin = {
        'user_id': _guest,
        'kind': 'folder',
        'target_id': 'own',
        'title': 'Prep',
        'params': <String, Object?>{},
      };
      server.tables['user_space_shortcuts'] = [pin];
      await start().capture(_guest, _annaSignIn);
      server.broken.addAll({
        'user_space_shortcuts': '42P01',
        'user_favorite_events': '57014',
      });
      for (var i = 0; i < 3; i++) {
        await start().deliver(_anna);
      }
      expect(games(_anna.id), 2);
      expect(stars(_anna.id), 0);
      expect(problems, hasLength(1), reason: 'once a day');

      // The game removed meanwhile stays away; the rest arrives, and the pin
      // finds the folder's copy.
      server.tables['user_saved_analyses']!.removeWhere(
        (row) => row['user_id'] == _anna.id,
      );
      server.broken.clear();
      await start().deliver(_anna);
      expect(games(_anna.id), 0);
      expect(stars(_anna.id), 1);
      final prep = server
          .of(_anna.id, 'user_folders')
          .firstWhere((folder) => folder['name'] == 'Prep');
      expect(
        server.of(_anna.id, 'user_space_shortcuts').single['target_id'],
        prep['id'],
      );
      expect(waits(), isFalse);
    });

    test(
      'one game that never gets through does not hold up the next',
      () async {
        server.refused['like'] = '57014';
        await start().capture(_guest, _annaSignIn);
        await start().deliver(_anna);
        expect(
          server.of(_anna.id, 'user_saved_analyses').single['title'],
          'saved',
        );
      },
    );

    test('two games that never get through hold up none behind them', () async {
      server.tables['user_saved_analyses']!.addAll([
        for (final id in ['c', 'd', 'e'])
          {..._game(id, 'own', source: id), 'user_id': _guest},
      ]);
      server.refused.addAll({'like': '57014', 'saved': '57014'});
      await start().capture(_guest, _annaSignIn);
      await start().deliver(_anna);
      expect(games(_anna.id), 0);
      await start().deliver(_anna);
      expect(games(_anna.id), 3);
    });

    test('nothing is written once the reader is someone else', () async {
      await start().capture(_guest, _annaSignIn);
      isCurrent = false;
      await start().deliver(_anna);
      expect(folders(_anna.id) + stars(_anna.id) + games(_anna.id), 0);
      expect(waits(), isTrue);
    });

    test('what nobody comes back for is forgotten after 90 days', () async {
      await start().capture(_guest, _annaSignIn);
      today = DateTime.utc(2027, 3, 20);
      await start().deliver(_ben);
      expect(waits(), isTrue);
      today = DateTime.utc(2027, 3, 30);
      await start().deliver(_ben);
      expect(waits(), isFalse);
      expect(games(_ben.id), 0);
    });

    test('the likes go into the Likes the app made meanwhile', () {
      final plan = planGuestJoin(
        guest: _snapshot(_guestRows),
        account: _nothing,
        reader: _anna,
      ).plan;
      final own = [
        _folder('a-likes', 'My Likes', liked: true),
        _folder('a-prep', 'Prep'),
      ];
      var resolved = plan;
      for (final folder in plan.of('user_folders')) {
        resolved = resolveGuestFolderClash(resolved, folder, own);
      }
      expect(resolved.of('user_folders').single['name'], 'Prep 2');
      expect(resolved.of('user_saved_analyses').first['folder_id'], 'a-likes');
    });

    test('the second person on the phone gets nothing of the first', () async {
      await start().capture(_guest, _annaSignIn);
      await start().deliver(_ben);
      expect(games(_ben.id), 0);

      // Another guest on the phone does not push the first one's things out.
      server.tables['user_favorite_events']!.add({
        ..._star('ev-2', 'Tata Steel'),
        'user_id': 'guest-2',
      });
      await start().capture(
        'guest-2',
        const GuestSignIn(provider: 'google', subject: 'sub-ben'),
      );
      await start().deliver(_ben);
      await start().deliver(_anna);
      String star(String user) =>
          server.of(user, 'user_favorite_events').single['event_id'] as String;
      expect(star(_ben.id), 'ev-2');
      expect(star(_anna.id), 'ev-1');
      expect(games(_anna.id), 2);
    });

    test('nothing of the account is replaced or doubled', () {
      final plan = planGuestJoin(
        guest: _snapshot(
          GuestRows({
            ..._guestRows.tables,
            'user_favorite_players': const [
              {'player_name': 'Carlsen, Magnus', 'fide_id': '1503014'},
            ],
            'user_favorite_events': [
              _star('gb-7', 'Tata Steel', {
                'cal_event_alias': 'cal_event_tata_steel',
              }),
            ],
            'user_engine_settings': const [
              {'board_theme_index': 3},
            ],
          }),
        ),
        account: GuestRows({
          'user_favorite_players': const [
            {'player_name': 'Magnus Carlsen', 'fide_id': '1503014'},
          ],
          'user_favorite_events': [_star('cal_event_tata_steel', 'Tata Steel')],
          'user_folders': [
            _folder('a-likes', 'Liked Games', liked: true),
            _folder('a-prep', 'Prep'),
          ],
          'user_saved_analyses': [
            _game('a-like', 'a-likes', source: 'game-1'),
            _game('a-saved', 'a-prep', source: 'game-2'),
          ],
          'user_engine_settings': const [
            {
              'board_theme_index': 1,
              'created_at': '2026-01-01T00:00:00Z',
              'updated_at': '2026-05-01T00:00:00Z',
            },
          ],
        }),
        reader: _anna,
      ).plan;
      expect(plan.tables.keys, ['user_saved_analyses']);
      // The same game, with the guest's own note: both are kept.
      final game = plan.of('user_saved_analyses').single;
      expect(game['notes'], 'my idea');
      expect(game['folder_id'], 'a-prep');
    });

    test('a guest\'s games never go into a folder others follow', () {
      final plan = planGuestJoin(
        guest: _snapshot(_guestRows),
        account: GuestRows({
          ..._nothing.tables,
          'user_folders': [_folder('a-prep', 'Prep', share: 'tok')],
        }),
        reader: _anna,
      ).plan;
      final copy = plan
          .of('user_folders')
          .firstWhere((f) => f['name'] == 'Prep 2');
      expect(plan.of('user_saved_analyses').last['folder_id'], copy['id']);
      expect(copy.containsKey('share_token'), isFalse);
    });

    test('settings the app wrote at the sign-in are not the reader\'s', () {
      GuestJoinPlan plan(String created) => planGuestJoin(
        guest: _snapshot(
          const GuestRows({
            'user_engine_settings': [
              {'board_theme_index': 3},
            ],
          }),
        ),
        account: GuestRows({
          'user_engine_settings': [
            {'created_at': created, 'updated_at': created},
          ],
        }),
        reader: GuestReader(
          id: _anna.id,
          signedInAt: DateTime.utc(2026, 12, 27, 12),
        ),
      ).plan;
      expect(plan('2026-12-27T12:00:02Z').isEmpty, isFalse);
      expect(plan('2026-12-20T12:00:00Z').isEmpty, isTrue);
    });

    test('a guest who signs up is another reader with the same id', () {
      AppUser user({required bool guest}) => AppUser(
        id: 'same',
        createdAt: DateTime.utc(2026),
        isAnonymous: guest,
      );
      expect(user(guest: true) == user(guest: false), isFalse);
    });

    /// An auth server. [linkCode] refuses the link, [known] is what it says of
    /// the guest, and [calls] are the sign-ins it was asked for.
    Future<(SupabaseClient, User, List<String>)> authServer({
      String? linkCode,
      bool offline = false,
      Map<String, Object?> known = const {},
      bool sessionOver = false,
      bool tooMany = false,
    }) async {
      final calls = <String>[];
      String part(Object value) =>
          base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
      Map<String, Object?> session(String id, {required bool guest}) => {
        'access_token':
            '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
            '${part({'sub': id, 'guest': guest, 'exp': 4102444800})}.c2ln',
        'refresh_token': 'r',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {
          'id': id,
          'aud': 'authenticated',
          'created_at': '2026-12-01T00:00:00Z',
          'app_metadata': <String, Object?>{},
          'user_metadata': <String, Object?>{},
          'is_anonymous': guest,
        },
      };
      final client = SupabaseClient(
        'http://local.test',
        'anon',
        authOptions: const AuthClientOptions(
          autoRefreshToken: false,
          authFlowType: AuthFlowType.implicit,
        ),
        httpClient: MockClient((request) async {
          http.Response answer(Object body, [int status = 200]) =>
              http.Response(jsonEncode(body), status, request: request);
          final path = request.url.pathSegments.last;
          if (path == 'signup') return answer(session(_guest, guest: true));
          if (offline) throw const SocketException('offline');
          if (path == 'user') {
            if (tooMany) {
              return answer({'error_code': 'over_request_rate_limit'}, 429);
            }
            if (sessionOver) {
              return answer({'error_code': 'session_not_found'}, 403);
            }
            return answer({
              ...session(_guest, guest: true)['user']! as Map,
              ...known,
            });
          }
          final link = (jsonDecode(request.body) as Map)['link_identity'];
          calls.add(link == true ? 'link' : 'sign in');
          if (link == true && linkCode != null) {
            return answer({'error_code': linkCode, 'msg': linkCode}, 422);
          }
          return answer(
            session(link == true ? _guest : _anna.id, guest: false),
          );
        }),
      );
      addTearDown(client.dispose);
      final guest = (await client.auth.signInAnonymously()).user!;
      return (client, guest, calls);
    }

    Future<AuthResponse> signIn(SupabaseClient client, User guest) =>
        start().signIn(
          client,
          guest,
          OAuthProvider.google,
          idToken: _token('sub-anna', 'anna@example.test'),
        );

    test('a new account keeps the guest\'s id, so nothing moves, and live '
        'games go on', () async {
      final (client, guest, calls) = await authServer();
      final response = await signIn(client, guest);
      expect(response.user!.id, _guest);
      expect(calls, ['link']);
      expect(waits(), isFalse);
      expect(client.realtime.accessToken, response.session!.accessToken);
    });

    test('an account that exists is joined after the switch', () async {
      for (final code in ['identity_already_exists', 'email_exists']) {
        final (client, guest, calls) = await authServer(linkCode: code);
        final response = await signIn(client, guest);
        expect(calls, ['link', 'sign in']);
        // Killed right here, before anything was joined.
        server = _Server();
        await start().deliver(guestReaderOf(response.user!));
        expect(games(_anna.id), 2, reason: code);
      }
    });

    test('a broken table keeps nobody out', () async {
      server.broken['user_space_shortcuts'] = '42P01';
      final (client, guest, calls) = await authServer(linkCode: 'email_exists');
      final response = await signIn(client, guest);
      expect(calls, ['link', 'sign in']);
      expect(problems.single, 'not read: user_space_shortcuts (42P01)');
      expect(pauses, 0);
      server.broken.clear();
      await start().deliver(guestReaderOf(response.user!));
      expect(games(_anna.id), 2);
    });

    test('a busy server stops the sign-in once, and loses nothing', () async {
      final (client, guest, calls) = await authServer(linkCode: 'email_exists');
      for (final code in ['57014', '53300', 'PGRST002', '503']) {
        server = _Server();
        pauses = 0;
        calls.clear();
        final all = kGuestTables.keys.toSet()..remove('user_favorite_players');
        server.broken.addAll({for (final table in all) table: code});
        await expectLater(
          signIn(client, guest),
          throwsA(isA<GuestServerBusy>()),
        );
        expect(calls, ['link'], reason: code);
        expect(client.auth.currentUser!.isAnonymous, isTrue);
        expect(pauses, all.length);

        for (final file in phone.listSync(recursive: true).whereType<File>()) {
          file.deleteSync();
        }
      }
      server.broken.clear();
      final response = await signIn(client, guest);
      await start().deliver(guestReaderOf(response.user!));
      expect(games(_anna.id) + stars(_anna.id), 3);
      expect(problems, isEmpty);
    });

    void later(Duration time) => today = today.add(time);

    test('the second try goes on, with all that either could read', () async {
      final (client, guest, calls) = await authServer(linkCode: 'email_exists');
      server.broken['user_favorite_events'] = '57014';
      await expectLater(signIn(client, guest), throwsA(isA<GuestServerBusy>()));
      server.broken
        ..clear()
        ..addAll({
          'user_folders': '57014',
          'user_saved_analyses': '57014',
          'user_muted_events': '57014',
        });
      // Tapping again right away is no second try, however often.
      for (var taps = 0; taps < 2; taps++) {
        later(const Duration(minutes: 1, seconds: -1));
        await expectLater(
          signIn(client, guest),
          throwsA(isA<GuestServerBusy>()),
        );
      }
      later(const Duration(minutes: 1));
      final response = await signIn(client, guest);
      expect(calls.last, 'sign in');
      expect(problems.single, startsWith('from an earlier save: '));
      server.broken.clear();
      await start().deliver(guestReaderOf(response.user!));
      expect(games(_anna.id), 2);
      expect(stars(_anna.id), 1);
    });

    test('a table that stays busy locks nobody out', () async {
      final (client, guest, calls) = await authServer(linkCode: 'email_exists');
      server.broken['user_favorite_events'] = '57014';
      await expectLater(signIn(client, guest), throwsA(isA<GuestServerBusy>()));
      later(const Duration(minutes: 2));
      await signIn(client, guest);
      expect(calls.last, 'sign in');
      expect(problems.single, 'not read: user_favorite_events (57014)');
    });

    test('when nothing can be read, no try goes on', () async {
      final (client, guest, calls) = await authServer(linkCode: 'email_exists');
      for (final code in ['57014', '42P01', 'PGRST301']) {
        server.broken.addAll({
          for (final table in kGuestTables.keys) table: code,
        });
        for (var i = 0; i < 3; i++) {
          await expectLater(
            signIn(client, guest),
            throwsA(isA<GuestServerBusy>()),
          );
          later(const Duration(minutes: 5));
        }
      }
      expect(calls, isNot(contains('sign in')));
      expect(client.auth.currentUser!.isAnonymous, isTrue);
    });

    test('an earlier save does not hide a table that is busy now', () async {
      final (client, guest, calls) = await authServer(linkCode: 'email_exists');
      await start().capture(_guest, _annaSignIn);
      server.tables['user_favorite_events']!.add({
        ..._star('ev-new', 'Tata Steel'),
        'user_id': _guest,
      });
      // The same day, and nothing has stopped for the server yet.
      later(const Duration(hours: 5));
      server.broken['user_favorite_events'] = '57014';
      await expectLater(signIn(client, guest), throwsA(isA<GuestServerBusy>()));
      expect(calls, ['link']);

      // It recovers, and a later fault starts from the beginning.
      server.broken.clear();
      later(const Duration(minutes: 3));
      await start().capture(_guest, _annaSignIn);
      server.broken['user_favorite_events'] = '57014';
      later(const Duration(minutes: 3));
      await expectLater(signIn(client, guest), throwsA(isA<GuestServerBusy>()));
      expect(problems, isEmpty);
    });

    test('too many requests is no answer about the guest', () async {
      final (client, guest, calls) = await authServer(tooMany: true);
      await expectLater(signIn(client, guest), throwsA(isA<AuthException>()));
      expect(calls, isEmpty);
      expect(client.auth.currentUser!.isAnonymous, isTrue);
    });

    test(
      'a guest session that is over leads straight to the account',
      () async {
        final (client, guest, calls) = await authServer(sessionOver: true);
        expect((await signIn(client, guest)).user!.id, _anna.id);
        expect(calls, ['sign in']);
      },
    );

    test('a guest who became someone already gets no second sign-in', () async {
      final (client, guest, calls) = await authServer(
        known: {'is_anonymous': false, 'email': 'ben@example.test'},
      );
      expect((await signIn(client, guest)).user!.id, _anna.id);
      expect(calls, ['sign in']);
      // What this phone holds of the guest is not this reader's.
      expect(const GuestOwners().isFor(_guest, _anna), isFalse);
    });

    test('without a connection the guest stays a guest', () async {
      final (client, guest, calls) = await authServer(offline: true);
      await expectLater(
        signIn(client, guest),
        throwsA(isA<AuthRetryableFetchException>()),
      );
      expect(calls, isEmpty);
      expect(client.auth.currentUser!.isAnonymous, isTrue);
    });
  });
}
