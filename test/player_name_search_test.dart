import 'dart:convert';

import 'package:chessever2/repository/supabase/players/player_name_lookup.dart';
import 'package:chessever2/utils/player_name_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
}
