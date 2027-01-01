import 'dart:convert';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/repository/local_storage/favorite/favourate_standings_player_services.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/favorites_migration.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show SqflitePlugin;
import 'package:supabase_flutter/supabase_flutter.dart';

/// The favorites tables on a slow line. A read answers with what the server
/// held when the question arrived, and a list takes longest to come back.
class _FavoritesServer {
  final tables = <String, List<Map<String, dynamic>>>{
    'user_favorite_players': [],
    'user_favorite_events': [],
  };

  /// Names whose write hangs until the connection is given up.
  final lost = <String>{};

  static const _trip = Duration(milliseconds: 100);

  void add(String table, String name) => tables[table]!.add({
    'id': 'id-$name',
    'user_id': 'reader',
    if (table == 'user_favorite_players') ...{
      'fide_id': name,
      'player_name': name,
    } else ...{
      'event_id': name,
      'event_name': name,
    },
    'metadata': <String, dynamic>{},
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  });

  Future<http.Response> answer(http.Request request) async {
    http.Response reply(Object body, [Map<String, String> headers = const {}]) {
      return http.Response(
        jsonEncode(body),
        200,
        headers: {'content-type': 'application/json', ...headers},
        request: request,
      );
    }

    final table = request.url.pathSegments.last;
    final rows = tables[table];
    if (rows == null) return reply(<Object>[]);
    await Future<void>.delayed(_trip);
    if (request.method == 'HEAD') {
      final count = rows.length;
      await Future<void>.delayed(_trip);
      return http.Response(
        '',
        200,
        headers: {'content-range': '*/$count'},
        request: request,
      );
    }
    if (request.method == 'GET') {
      final player = request.url.queryParameters['fide_id'];
      final found = [
        for (final row in rows)
          if (player == null || player == 'eq.${row['fide_id']}') row,
      ];
      await Future<void>.delayed(player == null ? _trip * 3 : _trip);
      return reply(found);
    }
    if (request.method == 'POST') {
      final body = jsonDecode(request.body);
      final row = (body is List ? body.single : body) as Map<String, dynamic>;
      final name = (row['player_name'] ?? row['event_id']) as String;
      if (lost.contains(name)) {
        await Future<void>.delayed(const Duration(seconds: 5));
        throw http.ClientException('Connection reset');
      }
      add(table, name);
      await Future<void>.delayed(_trip);
    }
    return reply(<Object>[]);
  }
}

/// The phone's own copy of the lists, always empty.
Future<Object?> _emptyDatabase(MethodCall call) async => switch (call.method) {
  'getDatabasesPath' => '/fixture-favorites',
  'openDatabase' => <String, Object>{'id': 1},
  'query' when '${(call.arguments as Map)['sql']}'.contains('user_version') =>
    <Map<String, Object>>[
      {'user_version': 1},
    ],
  'query' => <Map<String, Object>>[],
  'insert' => 1,
  _ => null,
};

void main() {
  group('tapped in quick succession', () {
    late _FavoritesServer server;
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.tekartik.sqflite'),
            _emptyDatabase,
          );
      SqflitePlugin.registerWith();
      await AppDatabase.instance.database;
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://fixture.invalid',
        publishableKey: 'fixture-publishable-key',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) => server.answer(request)),
      );
      await Supabase.instance.client.auth.recoverSession(
        jsonEncode(
          Session(
            accessToken: 'token',
            tokenType: 'bearer',
            expiresIn: 3600,
            user: const User(
              id: 'reader',
              appMetadata: {},
              userMetadata: {},
              aud: 'authenticated',
              createdAt: '2026-01-01T00:00:00Z',
            ),
          ).toJson(),
        ),
      );
    });
    tearDownAll(() => Supabase.instance.dispose());

    /// Runs [taps] on a loaded [list] and waits for them all, from almost
    /// together to half a second apart: which gap shows a bug depends on the
    /// line.
    void tap(
      ProviderListenable<AsyncValue<Object?>> list,
      List<Future<void> Function(ProviderContainer app)> taps,
      void Function(ProviderContainer app, String gap) check, {
      void Function()? before,
    }) {
      for (final gap in const [10, 50, 100, 150, 250, 350, 500]) {
        server = _FavoritesServer();
        SharedPreferences.setMockInitialValues({});
        before?.call();
        fakeAsync((time) {
          final app = ProviderContainer()..listen(list, (_, _) {});
          time.elapse(const Duration(seconds: 30));
          for (final tap in taps) {
            tap(app).ignore();
            time.elapse(Duration(milliseconds: gap));
          }
          time.elapse(const Duration(minutes: 2));
          check(app, '$gap ms apart');
          app.dispose();
          time.elapse(const Duration(minutes: 2));
        });
      }
    }

    Future<void> Function(ProviderContainer app) heart(String name) =>
        (app) => app
            .read(favoritePlayersProviderNew.notifier)
            .addFavorite(fideId: name, playerName: name);
    Future<void> Function(ProviderContainer app) star(String name) =>
        (app) => app
            .read(favoriteEventsProvider.notifier)
            .addFavorite(eventId: name, eventName: name);
    List<String> hearts(ProviderContainer app) => [
      for (final player in app.read(favoritePlayersProviderNew).requireValue)
        player.playerName,
    ];
    List<String> stars(ProviderContainer app) => [
      for (final event in app.read(favoriteEventsProvider).requireValue)
        event.eventId,
    ];

    test('two players both show as followed', () {
      tap(
        favoritePlayersProviderNew,
        [heart('Carlsen'), heart('Caruana')],
        (app, gap) => expect(
          hearts(app),
          unorderedEquals(['Carlsen', 'Caruana']),
          reason: gap,
        ),
      );
    });

    test('hearts stop at the free limit', () {
      tap(
        favoritePlayersProviderNew,
        [heart('Carlsen'), heart('Caruana')],
        (app, gap) {
          final stored = server.tables['user_favorite_players'];
          expect(stored, hasLength(3), reason: gap);
          expect(hearts(app), hasLength(3), reason: gap);
        },
        before: () => server
          ..add('user_favorite_players', 'Anand')
          ..add('user_favorite_players', 'Aronian'),
      );
    });

    test('two events both show as starred', () {
      tap(
        favoriteEventsProvider,
        [star('Tata Steel'), star('Norway Chess')],
        (app, gap) => expect(
          stars(app),
          unorderedEquals(['Tata Steel', 'Norway Chess']),
          reason: gap,
        ),
      );
    });

    test('what another phone followed shows on returning to the app, and a tap '
        'just then counts too', () {
      Future<void> Function(ProviderContainer app) back(String table) =>
          (app) async {
            server.add(table, 'Elsewhere');
            app.read(appResumedSignalProvider.notifier).state++;
          };
      tap(
        favoritePlayersProviderNew,
        [back('user_favorite_players'), heart('Here')],
        (app, gap) => expect(
          hearts(app),
          unorderedEquals(['Elsewhere', 'Here']),
          reason: gap,
        ),
      );
      tap(
        favoriteEventsProvider,
        [back('user_favorite_events'), star('Here')],
        (app, gap) => expect(
          stars(app),
          unorderedEquals(['Elsewhere', 'Here']),
          reason: gap,
        ),
      );
      tap(
        favoritePlayersProviderNew,
        [back('user_favorite_players')],
        (app, gap) => expect(hearts(app), ['Elsewhere'], reason: gap),
      );
    });

    test('a star that is lost takes no other star with it', () {
      tap(
        favoriteEventsProvider,
        [star('Tata Steel'), star('Norway Chess')],
        (app, gap) => expect(stars(app), ['Norway Chess'], reason: gap),
        before: () => server.lost.add('Tata Steel'),
      );
    });
  });

  FavoritePlayer favorite({
    String? fideId,
    required String playerName,
    String? countryCode,
  }) {
    final now = DateTime.utc(2026, 1, 1);
    return FavoritePlayer(
      id: 'row-$playerName',
      userId: 'user',
      fideId: fideId,
      playerName: playerName,
      metadata: <String, dynamic>{
        if (countryCode != null) 'countryCode': countryCode,
      },
      createdAt: now,
      updatedAt: now,
    );
  }

  test('a player with and without the title in the name is one favourite', () {
    PlayerStandingModel player(String name, int? fideId) => PlayerStandingModel(
      name: name,
      countryCode: 'NOR',
      score: 2839,
      scoreChange: 0,
      matchScore: null,
      fideId: fideId,
    );
    final plain = player('Carlsen, Magnus', 1503014);
    expect(sameFavoritePlayer(plain, player('GM Carlsen, Magnus', 1503014)), isTrue);
    expect(sameFavoritePlayer(plain, player('Carlsen, Magnus', 42)), isFalse);
    expect(sameFavoritePlayer(plain, player('Carlsen, Magnus', null)), isTrue);

    final rows = <Map<String, dynamic>>[
      {'fide_id': '1503014', 'player_name': 'GM Carlsen, Magnus'},
      {'fide_id': '4100018', 'player_name': 'GM Kasparov, Garry'},
      {'fide_id': '4100018', 'player_name': 'Kasparov, Garry'},
      {'fide_id': null, 'player_name': 'Club Player'},
    ];
    expect(
      favoritesNotYetStored(rows, ['1503014']).map((row) => row['player_name']),
      ['GM Kasparov, Garry', 'Club Player'],
    );
  });

  test('a favorite’s story tells their own result, and only played games', () {
    final now = DateTime(2026, 12, 29, 21);
    PlayerCard card(String name, int id) => PlayerCard(
      name: name,
      federation: '',
      title: 'GM',
      rating: 2700,
      countryCode: '',
      team: null,
      fideId: id,
    );
    GamesTourModel game(
      String id,
      PlayerCard white,
      PlayerCard black,
      GameStatus status, {
      required int hour,
      bool moves = true,
    }) => GamesTourModel(
      gameId: id,
      whitePlayer: white,
      blackPlayer: black,
      whiteTimeDisplay: '',
      blackTimeDisplay: '',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: status,
      roundId: 'round-1',
      tourId: 'open',
      lastMove: moves ? 'e2e4' : null,
      lastMoveTime: DateTime(2026, 12, 29, hour),
    );
    final carlsen = card('Carlsen, Magnus', 1);
    final caruana = card('Caruana, Fabiano', 2);
    final games = [
      // Black won; then a no-show that must not become the news.
      game('a', caruana, carlsen, GameStatus.blackWins, hour: 18),
      game(
        'b',
        carlsen,
        card('Away, Player', 3),
        GameStatus.whiteWins,
        hour: 20,
        moves: false,
      ),
    ];
    final stories = buildFavoriteStories(
      players: [
        for (final p in [caruana, carlsen])
          StoryPlayer(name: p.name, fideId: p.fideId, rating: p.rating),
      ],
      gamesByPlayer: {
        for (final p in [caruana, carlsen])
          p.fideId!: [for (final g in games) ?StoryGame.of(g, p.fideId!)],
      },
      events: const {},
      isLive: (_) => false,
      now: now,
    );
    expect(
      [for (final s in stories) '${s.player.fullName}: ${s.line.text}'],
      [
        'Magnus Carlsen: Beat Caruana today',
        'Fabiano Caruana: Lost to Carlsen today',
      ],
    );
    expect(stories.first.games.single.game.gameId, 'a');
  });

  group('stored favourite lookup', () {
    test('matches on FIDE id when both sides have one', () {
      final favorites = [
        favorite(fideId: '1503014', playerName: 'Carlsen, Magnus'),
        favorite(fideId: '2020009', playerName: 'Firouzja, Alireza'),
      ];

      expect(
        storedFavoriteFor(
          favorites,
          fideId: '2020009',
          name: 'Alireza Firouzja',
        )?.playerName,
        'Firouzja, Alireza',
      );
    });

    test('a favourite with no FIDE id does not match every unrated player', () {
      // The regression this guards: comparing raw ids makes `null == null` a
      // hit, so one favourite stored without a FIDE id marked every
      // unidentified player in the standings as already followed.
      final favorites = [favorite(playerName: 'Some Local Player')];

      expect(
        storedFavoriteFor(favorites, fideId: null, name: 'Unrated Newcomer'),
        isNull,
      );
      expect(
        storedFavoriteFor(favorites, fideId: '', name: 'Unrated Newcomer'),
        isNull,
      );
    });

    test('falls back to the name when no FIDE id is available', () {
      final favorites = [favorite(playerName: 'Unrated Newcomer')];

      expect(
        storedFavoriteFor(
          favorites,
          fideId: null,
          name: '  unrated newcomer ',
        )?.playerName,
        'Unrated Newcomer',
      );
    });

    test('returns the stored row so removal can name it exactly', () {
      // The profile screen writes the raw profile name, the scorecard writes
      // the backfilled standings name. Removal matches on the stored
      // `player_name`, so the caller has to unfollow the row that exists.
      final favorites = [
        favorite(fideId: '1503014', playerName: 'Magnus Carlsen'),
      ];

      final stored = storedFavoriteFor(
        favorites,
        fideId: '1503014',
        name: 'Carlsen, Magnus',
      );

      expect(stored, isNotNull);
      expect(stored!.playerName, 'Magnus Carlsen');
    });

    test('an empty name with no FIDE id matches nothing', () {
      final favorites = [favorite(playerName: 'Magnus Carlsen')];

      expect(storedFavoriteFor(favorites, fideId: null, name: '  '), isNull);
    });

    test(
      'matches Last, First against First Last when FIDE ids are missing',
      () {
        final favorites = [
          favorite(fideId: '4168119', playerName: 'Nepomniachtchi, Ian'),
        ];

        expect(
          storedFavoriteFor(
            favorites,
            fideId: null,
            name: 'Ian Nepomniachtchi',
          )?.playerName,
          'Nepomniachtchi, Ian',
        );
      },
    );
  });

  group('event favourite roster matching', () {
    test(
      'counts a FID board player against a RUS favourite without a FIDE id on the board',
      () {
        final result = matchingEventFavoritePlayers(
          eventPlayers: [
            (name: 'Andreikin, Dmitry', fideId: null, federation: 'FID'),
            (name: 'Nakamura, Hikaru', fideId: 2016192, federation: 'USA'),
          ],
          favorites: [
            favorite(
              fideId: '4158814',
              playerName: 'Andreikin, Dmitry',
              countryCode: 'RUS',
            ),
          ],
        );

        expect(result.hasFavorites, isTrue);
        expect(result.count, 1);
      },
    );
  });
}
