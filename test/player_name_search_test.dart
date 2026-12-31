import 'dart:convert';

import 'package:chessever2/repository/supabase/calendar_event/calendar_event.dart';
import 'package:chessever2/repository/supabase/calendar_event/calendar_event_repository.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/repository/supabase/players/player_name_lookup.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/utils/player_name_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, Object?> _player(int id, String name, int rating) => {
  'fideid': id,
  'name': name,
  'title': null,
  'rating': rating,
  'country': 'NOR',
};

/// The lookup against a server whose name function answers [function] and
/// whose player table answers [strongest]. Null fails as a query over the
/// server's time limit does.
Future<List<String>> _lookup(
  String query, {
  List<Map<String, Object?>>? function = const [],
  List<Map<String, Object?>>? strongest = const [],
}) async {
  final client = SupabaseClient(
    'https://example.test',
    'key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    httpClient: MockClient((request) async {
      final rows = request.url.path.endsWith('/rpc/search_chess_players')
          ? function
          : strongest;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode(
            rows ??
                {
                  'code': '57014',
                  'message': 'canceling statement due to statement timeout',
                },
          ),
        ),
        rows == null ? 500 : 200,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: request,
      );
    }),
  );
  addTearDown(client.dispose);
  final rows = await lookupPlayersByName(client, query);
  return [for (final row in rows) row['name'] as String];
}

void main() {
  // Onboarding, Players and Favorites found nobody for these, or failed.
  group('lookupPlayersByName', () {
    final carlsen = _player(1503014, 'Carlsen, Magnus', 2804);
    final nakamura = _player(2016192, 'Nakamura, Hikaru', 2792);

    test('finds a full name typed first name first', () async {
      expect(await _lookup('Hikaru Nakamura', function: [nakamura]), [
        'Nakamura, Hikaru',
      ]);
    });

    test('puts the strongest player of that name first', () async {
      expect(
        await _lookup(
          'magn',
          function: [_player(1, 'Magnusson, Jorgen', 2196)],
          strongest: [carlsen],
        ),
        ['Carlsen, Magnus', 'Magnusson, Jorgen'],
      );
    });

    test('reads accents as FIDE spells them', () async {
      expect(
        await _lookup(
          'Erdoğmuş',
          function: [_player(44599790, 'Erdogmus, Yagiz Kaan', 2719)],
        ),
        ['Erdogmus, Yagiz Kaan'],
      );
    });

    test('offers similar names only when none matches', () async {
      expect(await _lookup('Magnus Carlson', function: [carlsen]), [
        'Carlsen, Magnus',
      ]);
      expect(await _lookup('Carlsen', function: [nakamura, carlsen]), [
        'Carlsen, Magnus',
      ]);
    });

    test('one failed request does not lose the other answer', () async {
      expect(await _lookup('naka', function: null, strongest: [nakamura]), [
        'Nakamura, Hikaru',
      ]);
    });

    test('a failed search is an error, never "no players"', () async {
      await expectLater(
        _lookup('dubov', function: null, strongest: null),
        throwsA(isA<PostgrestException>()),
      );
      expect(await _lookup('xqzzy'), isEmpty);
    });
  });

  group('playerNameSearchMatchScore', () {
    test('treats first-name searches as strong matches for comma names', () {
      final carlsenScore = playerNameSearchMatchScore(
        'Carlsen, Magnus',
        'Magnus',
      );
      final magnussonScore = playerNameSearchMatchScore(
        'Magnusson,Gu',
        'Magnus',
      );

      expect(carlsenScore, greaterThan(magnussonScore));
    });

    test('matches natural-order full names against FIDE name order', () {
      expect(
        playerNameSearchMatchScore('Carlsen, Magnus', 'Magnus Carlsen'),
        100,
      );
      expect(
        playerNameSearchMatchScore('Carlsen, Magnus', 'Carlsen Magnus'),
        100,
      );
    });

    test('keeps surname prefix searches strong', () {
      expect(playerNameSearchMatchScore('Giri, Anish', 'Giri'), 95);
      expect(playerNameSearchMatchScore('Giri, Anish', 'Anish'), 95);
    });

    test('keeps short Magnus Carlsen prefixes strong', () {
      for (final query in ['mag', 'carl', 'carlsen']) {
        expect(
          playerNameSearchMatchScore('Carlsen, Magnus', query),
          greaterThanOrEqualTo(90),
          reason: query,
        );
      }
    });

    test('matches reordered short name fragments (Md Imran)', () {
      expect(playerNameSearchMatchScore('Imran, Md', 'Md Imran'), 100);
      expect(
        playerNameSearchMatchScore('Imran, Md', 'Imran Md'),
        greaterThanOrEqualTo(85),
      );
      expect(
        playerNameSearchMatchScore('Md Imran', 'Imran Md'),
        greaterThanOrEqualTo(85),
      );
    });
  });

  group('event location search', () {
    final broadcastCalls = <Uri>[];
    final calendarCalls = <Uri>[];
    late List<Map<String, dynamic>>? Function(Uri uri) broadcasts;
    late List<Map<String, dynamic>>? Function(Uri uri) calendarEvents;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://fixture.supabase.co',
        anonKey: 'fixture-key',
        httpClient: MockClient((request) async {
          List<Map<String, dynamic>>? rows = const [];
          if (request.url.path.endsWith('/group_broadcasts')) {
            broadcastCalls.add(request.url);
            rows = broadcasts(request.url);
          } else if (request.url.path.endsWith('/calendar_events')) {
            calendarCalls.add(request.url);
            rows = calendarEvents(request.url);
          }
          return http.Response(
            jsonEncode(
              rows ??
                  {
                    'code': '57014',
                    'message': 'canceling statement due to statement timeout',
                  },
            ),
            rows == null ? 500 : 200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
    });

    tearDownAll(() => Supabase.instance.dispose());

    setUp(() {
      broadcastCalls.clear();
      calendarCalls.clear();
      broadcasts = (_) => const [];
      calendarEvents = (_) => const [];
    });

    test('a search of common words only asks for each of them', () async {
      Future<String?> asked(String query) async {
        broadcastCalls.clear();
        await GroupBroadcastRepository().searchGroupBroadcastsFromSupabase(
          query,
        );
        return [
          for (final call in broadcastCalls)
            ?call.queryParameters['search_fts'],
        ].firstOrNull;
      }

      expect(await asked('chess festival'), 'fts.chess:* & festival:*');
      expect(await asked('Мемориал Таля'), 'fts.мемориал:* & таля:*');
      expect(await asked('hastings festival'), 'fts.hastings:*');
      expect(await asked('!!!'), isNull);
    });

    test('matches countries, diacritics and cities without false hits', () {
      expect(eventLocationSearchPatterns('india'), hasLength(1));
      expect(matchesEventLocation('Bhilwara, India', 'india'), isTrue);
      expect(matchesEventLocation('Kolkata, IND', 'india'), isTrue);
      expect(
        matchesEventLocation('Indianapolis, Indiana, USA', 'india'),
        isFalse,
      );
      expect(
        matchesEventLocation('Cartagena de Indias, Colombia', 'india'),
        isFalse,
      );

      expect(matchesEventLocation('Istanbul, Türkiye', 'turkey'), isTrue);
      expect(matchesEventLocation('Ankara, TUR', 'turkey'), isTrue);
      expect(matchesEventLocation('Turkistan, Kazakhstan', 'turkey'), isFalse);

      expect(matchesEventLocation('Wrocław, Poland', 'wroclaw'), isTrue);
      expect(matchesEventLocation('Bogotá, Colombia', 'bogota'), isTrue);
      expect(matchesEventLocation('Málaga, Spain', 'malaga'), isTrue);
      expect(matchesEventLocation('Łódź, Poland', 'lodz'), isTrue);
      expect(eventLocationSearchPatterns('wroclaw').single, contains('[lłĺļľ]'));
      expect(eventLocationSearchPatterns('new delhi'), hasLength(2));
      expect(
        matchesEventLocation(
          'Indira Gandhi Sports Complex, New Delhi, India',
          'new delhi',
        ),
        isTrue,
      );
      expect(
        matchesEventLocation('New York, United States', 'new delhi'),
        isFalse,
      );

      expect(eventLocationSearchPatterns('li'), isEmpty);
      expect(eventLocationSearchPatterns('in'), isEmpty);
      expect(eventLocationSearchPatterns('no'), isEmpty);
      expect(matchesEventLocation('New York, United States', 'us'), isTrue);
      expect(matchesEventLocation('New York City, USA', 'usa'), isTrue);
    });

    test('merges FTS and location results and survives location errors', () async {
      Map<String, dynamic> eventRow({
        required String id,
        required String name,
        required String dateStart,
        String? location,
      }) => {
        'id': id,
        'created_at': '2026-12-01T00:00:00Z',
        'name': name,
        'search': <String>[],
        'max_avg_elo': 2500,
        'date_start': dateStart,
        'date_end': dateStart,
        'time_control': 'Standard',
        'tours': [
          {'id': 'tour_$id', if (location != null) 'location': location},
        ],
      };

      broadcasts = (uri) {
        if (uri.queryParameters.containsKey('search_fts')) {
          return [
            eventRow(
              id: 'all_india_2025',
              name: 'All India Open 2025',
              dateStart: '2025-10-01T00:00:00Z',
              location: null,
            ),
          ];
        }
        if (uri.queryParameters.containsKey('tours.info->>location')) {
          return [
            eventRow(
              id: 'all_india_2025',
              name: 'All India Open 2025',
              dateStart: '2025-10-01T00:00:00Z',
              location: 'Mumbai, India',
            ),
            eventRow(
              id: 'bhilwara_2026',
              name: '3rd Bhilwara International Open 2026',
              dateStart: '2026-12-25T00:00:00Z',
              location: 'Bhilwara, India',
            ),
          ];
        }
        return const [];
      };

      final merged = await GroupBroadcastRepository()
          .searchGroupBroadcastsFromSupabase('india');

      expect(merged.map((e) => e.id).toList(), [
        'bhilwara_2026',
        'all_india_2025',
      ]);
      expect(merged[0].location, 'Bhilwara, India');
      expect(merged[1].location, 'Mumbai, India');
      expect(merged[0].writerKnown, isFalse);
      expect(
        broadcastCalls.any(
          (uri) =>
              uri.queryParameters['tours.info->>location']?.startsWith(
                'imatch.',
              ) ??
              false,
        ),
        isTrue,
      );

      broadcasts = (uri) {
        if (uri.queryParameters.containsKey('tours.info->>location')) {
          return null;
        }
        if (uri.queryParameters.containsKey('search_fts')) {
          return [
            eventRow(
              id: 'all_india_2025',
              name: 'All India Open 2025',
              dateStart: '2025-10-01T00:00:00Z',
              location: 'Mumbai, India',
            ),
          ];
        }
        return const [];
      };

      final fallback = await GroupBroadcastRepository()
          .searchGroupBroadcastsFromSupabase('india');
      expect(fallback.map((e) => e.id).toList(), ['all_india_2025']);
    });

    test('event cards keep location and calendar search checks country and city', () async {
      final broadcastCard = GroupEventCardModel.fromGroupBroadcast(
        GroupBroadcast(
          id: 'madurai_2026',
          createdAt: DateTime.utc(2026, 12, 1),
          name: 'Athens of the East 6th International Grandmaster Open 2026',
          search: const [],
          location: 'Madurai, India',
        ),
        const [],
      );
      expect(broadcastCard.location, 'Madurai, India');

      final calendarCard = GroupEventCardModel.fromCalendarEvent(
        CalendarEvent(
          name: 'Quantbox Chennai Grand Masters 2026',
          createdAt: DateTime.utc(2026, 7, 1),
          location: '',
          country: 'India',
          city: 'Chennai',
          countryCode: 'IND',
        ),
      );
      expect(calendarCard.location, 'India');
      expect(calendarCard.searchTerms, ['India', 'Chennai', 'IND']);

      calendarEvents = (_) => const [];
      await CalendarEventRepository().searchCalendarEvents('turkey');
      final orClause = calendarCalls.single.queryParameters['or'] ?? '';
      expect(orClause, contains('country.ilike."%turkey%"'));
      expect(orClause, contains('city.ilike."%turkey%"'));
      expect(orClause, contains('country.ilike."%türkiye%"'));
      expect(orClause, contains('location.ilike."%türkiye%"'));
    });
  });
  // Countrymen > Events listed Spain, Germany and Berlin under India, because
  // "Spain" ends with India's code IN (31 Dec 2026).
  test('a country lists its own events, not places that end like its code', () {
    bool listed(String place, String name, String code) {
      final (:names, code: fide) = countryLocationPatterns(
        countryName: name,
        countryCode: code,
      );
      RegExp dart(String pattern, {required bool caseSensitive}) => RegExp(
        pattern
            .replaceAll('[^[:alnum:]]', r'[^\p{L}\p{N}]')
            .replaceAll('[[:space:]]', r'\s'),
        caseSensitive: caseSensitive,
        unicode: true,
      );
      return dart(names, caseSensitive: false).hasMatch(place) ||
          fide != null && dart(fide, caseSensitive: true).hasMatch(place);
    }

    for (final (place, name, code) in const [
      ('Madurai, India', 'India', 'IN'),
      ('Auckland, New Zealand.', 'New Zealand', 'NZ'),
      ('Riga (LAT)', 'Latvia', 'LV'),
      ('Ciudad de México, México', 'Mexico', 'MX'),
      ('Hungary, Budapest', 'Hungary', 'HU'),
      ('New York City, USA.', 'United States', 'US'),
    ]) {
      expect(listed(place, name, code), isTrue, reason: '$place in $name');
    }
    for (final (place, name, code) in const [
      ('Madrid, Spain', 'India', 'IN'),
      ('Berlin', 'India', 'IN'),
      ('Various', 'United States', 'US'),
      ('Querétaro, México', 'Colombia', 'CO'),
      ('San Jose, Costa Rica', 'Canada', 'CA'),
      ('Ninh Binh City, Viet Nam', 'Namibia', 'NA'),
      ('Lisle, IL', 'Israel', 'IL'),
      ('Turkistan, Kazakhstan', 'Turkey', 'TR'),
      ('Goyang, South Korea', 'North Korea', 'KP'),
    ]) {
      expect(listed(place, name, code), isFalse, reason: '$place in $name');
    }
  });

}
