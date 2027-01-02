import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:flutter_test/flutter_test.dart';

/// London Chess Classic 2026: Pro Biz Cup (tour `y4zMp0Kj`), verbatim from
/// the cross-repo contract. Every side is a pro plus a business partner.
List<dynamic> _fixture() =>
    jsonDecode(
          File(
            'test/fixtures/consultation_pairs_y4zMp0Kj.json',
          ).readAsStringSync(),
        )
        as List<dynamic>;

Map<String, dynamic> _tourJson(String id, Map<String, dynamic> info) => {
  'id': id,
  'name': 'London Chess Classic 2026: Pro Biz Cup',
  'slug': 'london-chess-classic-2026-pro-biz-cup',
  'info': info,
  'created_at': '2026-11-30T00:00:00Z',
  'url': '',
  'tier': 0,
  'dates': const <String>[],
  'players': const <dynamic>[],
};

void main() {
  tearDown(ConsultationPairRegistry.instance.clear);

  group('ConsultationPairs.parse with the Pro Biz Cup fixture', () {
    final pairs = ConsultationPairs.parse(_fixture());

    test('reads all ten pairs in order', () {
      expect(pairs.pairs, hasLength(10));
      expect(pairs.pairs.first.side, 'GM Nihal Sarin & Etan IIfeld');
      expect(pairs.pairs.last.side, 'GM Andy Woodward & Oleg Verbytski');
    });

    test('looks a side up by its exact feed string, trimmed and any case', () {
      final pair = pairs.lookup('GM Nihal Sarin & Etan IIfeld')!;
      expect(pairs.lookup('  gm nihal sarin & etan iifeld '), same(pair));
      expect(pair.members.map((m) => m.name), ['Nihal Sarin', 'Etan Ilfeld']);
      expect(pair.members.first.title, 'GM');
      expect(pair.members.first.fideId, 25092340);
      expect(pair.members.first.fed, 'IND');
      expect(pair.members.last.title, isNull);
      expect(pair.members.last.fideId, 2803470);
      expect(pair.members.last.fed, 'ISR');
    });

    test('round-trips through toJson', () {
      final again = ConsultationPairs.parse(
        jsonDecode(jsonEncode(pairs.toJson())),
      );
      expect(again.pairs, pairs.pairs);
    });
  });

  group('ConsultationPairs.parse rejects what the contract rejects', () {
    test('anything but a list is no pairs', () {
      for (final raw in <Object?>[
        null,
        'GM Nihal Sarin & Etan IIfeld',
        42,
        {'side': 'x', 'members': []},
      ]) {
        final pairs = ConsultationPairs.parse(raw);
        expect(pairs.isEmpty, isTrue, reason: '$raw');
        expect(pairs.lookup('GM Nihal Sarin & Etan IIfeld'), isNull);
      }
    });

    test('invalid entries are skipped and the valid ones still count', () {
      final pairs = ConsultationPairs.parse([
        'junk',
        {'side': '', 'members': _two},
        {'side': '   ', 'members': _two},
        {'side': 7, 'members': _two},
        {'side': 'A & B', 'members': 'A, B'},
        {
          'side': 'One member',
          'members': [
            {'name': 'Solo'},
          ],
        },
        {
          'side': 'Blank partner',
          'members': [
            {'name': 'Solo'},
            {'name': '   '},
            {'title': 'GM'},
          ],
        },
        {'side': 'Valid Side', 'members': _two},
      ]);
      expect(pairs.pairs.map((p) => p.side), ['Valid Side']);
    });

    // The same cases as the web (`fideIdOf`) and desktop (`_positiveInt`)
    // copies: a numeric string is digits only, and every id is a positive
    // safe integer (at most 2^53 - 1), so all three apps agree on who has a
    // profile.
    test('a FIDE id is read exactly as the web and desktop copies read it', () {
      int? fideIdOf(Object? value) => ConsultationPairMember.tryParse({
        'name': 'A B',
        'fideId': value,
      })!.fideId;

      for (final value in <Object?>[
        '4e5',
        '12.0',
        '+5',
        '-5',
        '0x10',
        '1 2',
        '0',
        1e20,
        9007199254740992,
        '9007199254740992',
        '99999999999999999999',
        double.nan,
        double.infinity,
      ]) {
        expect(fideIdOf(value), isNull, reason: '$value');
      }
      expect(fideIdOf(' 401307 '), 401307);
      expect(fideIdOf('0401307'), 401307);
      expect(fideIdOf(401307), 401307);
      expect(fideIdOf(12.0), 12);
      expect(fideIdOf(9007199254740991), 9007199254740991);
      expect(fideIdOf('9007199254740991'), 9007199254740991);
    });
  });

  group('TourInfo and Tour', () {
    test('a tour with pairs carries them and registers them', () {
      final tour = Tour.fromJson(
        _tourJson('y4zMp0Kj', {'consultationPairs': _fixture()}),
      );
      expect(tour.info.consultationPairs.pairs, hasLength(10));
      final registry = ConsultationPairRegistry.instance;
      expect(
        registry.lookup('y4zMp0Kj', 'GM Nihal Sarin & Etan IIfeld')?.shortLabel,
        'Sarin & Ilfeld',
      );
      expect(registry.lookup('other', 'GM Nihal Sarin & Etan IIfeld'), isNull);
      expect(registry.isPairSide('GM Luke McShane & Yuri Bedny'), isTrue);
      expect(registry.isPairSide('Carlsen, Magnus'), isFalse);

      // The cache round trip keeps them.
      final cached = Tour.fromJson(tour.toJson());
      expect(
        cached.info.consultationPairs.pairs,
        tour.info.consultationPairs.pairs,
      );
    });

    test('a tour without the key, or with a malformed one, is unchanged', () {
      for (final info in <Map<String, dynamic>>[
        {'tc': '15+10'},
        {'tc': '15+10', 'consultationPairs': 'oops'},
        {
          'tc': '15+10',
          'consultationPairs': {'side': 'x'},
        },
        {
          'tc': '15+10',
          'consultationPairs': [
            {
              'side': 'Only one',
              'members': [
                {'name': 'A'},
              ],
            },
          ],
        },
      ]) {
        final tour = Tour.fromJson(_tourJson('plain', info));
        expect(tour.info.consultationPairs.isEmpty, isTrue);
        expect(tour.info.toJson(), {'tc': '15+10'}, reason: '$info');
        expect(ConsultationPairRegistry.instance.isEmpty, isTrue);
      }
    });
  });
}

const _two = [
  {'name': 'Alpha One'},
  {'name': 'Beta Two'},
];
