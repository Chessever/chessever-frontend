import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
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

    test('short and full labels', () {
      final sarin = pairs.lookup('GM Nihal Sarin & Etan IIfeld')!;
      expect(sarin.shortLabel, 'Sarin & Ilfeld');
      expect(sarin.fullLabel, 'GM Nihal Sarin & Etan Ilfeld');

      final hassabis = pairs.lookup(
        'GM Nodirbek Abdusattorov & Demis Hassabis',
      )!;
      expect(hassabis.shortLabel, 'Abdusattorov & Hassabis');
      expect(
        hassabis.fullLabel,
        'GM Nodirbek Abdusattorov & CM Demis Hassabis',
      );

      final oShea = pairs.lookup("GM Gawain Jones & Colm O'Shea")!;
      expect(oShea.shortLabel, "Jones & O'Shea");

      final bodhana = pairs.lookup('IM Bodhana Sivanandan & Ali Mortazavi')!;
      expect(bodhana.fullLabel, 'IM Bodhana Sivanandan & IM Ali Mortazavi');
    });

    test('member initials come from the member, never the raw side', () {
      final pair = pairs.lookup('GM Nihal Sarin & Etan IIfeld')!;
      expect(pair.members.map((m) => m.initials), ['NS', 'EI']);
    });

    test('a name that is not in the map is not a pair', () {
      expect(pairs.lookup('Sarin, Nihal'), isNull);
      expect(pairs.lookup('Nihal Sarin'), isNull);
      expect(pairs.lookup('BOSNIA & HERZEGOVINA1'), isNull);
      expect(pairs.lookup(null), isNull);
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

    test('the first valid entry for a key wins', () {
      final pairs = ConsultationPairs.parse([
        {
          'side': 'Side X',
          'members': [
            {'name': 'First One'},
            {'name': 'First Two'},
          ],
        },
        {
          'side': ' side x ',
          'members': [
            {'name': 'Second One'},
            {'name': 'Second Two'},
          ],
        },
      ]);
      expect(pairs.pairs, hasLength(1));
      expect(pairs.lookup('SIDE X')!.members.first.name, 'First One');
    });

    test('member fields are normalised or dropped', () {
      final member = ConsultationPairMember.tryParse({
        'name': '  Demis Hassabis ',
        'title': ' cm ',
        'fideId': '401307',
        'fed': ' eng ',
        'short': ' Demis ',
      })!;
      expect(member.name, 'Demis Hassabis');
      expect(member.title, 'CM');
      expect(member.fideId, 401307);
      expect(member.fed, 'ENG');
      expect(member.shortName, 'Demis');

      for (final fideId in <Object?>[0, -5, 1.5, 'abc', '', null, true]) {
        expect(
          ConsultationPairMember.tryParse({
            'name': 'X Y',
            'fideId': fideId,
          })!.fideId,
          isNull,
          reason: '$fideId',
        );
      }
      expect(
        ConsultationPairMember.tryParse({'name': 'X', 'fideId': 2.0})!.fideId,
        2,
      );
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

    test('other member fields are normalised or dropped', () {
      expect(
        ConsultationPairMember.tryParse({'name': 'X', 'title': '  '})!.title,
        isNull,
      );
      for (final fed in <Object?>['INDIA', 'IN', '1ND', 7, null]) {
        expect(
          ConsultationPairMember.tryParse({'name': 'X', 'fed': fed})!.fed,
          isNull,
          reason: '$fed',
        );
      }
      expect(ConsultationPairMember.tryParse({'name': ''}), isNull);
      expect(ConsultationPairMember.tryParse('Nihal Sarin'), isNull);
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

    test('a tour that loses its pairs leaves the registry', () {
      Tour.fromJson(_tourJson('y4zMp0Kj', {'consultationPairs': _fixture()}));
      expect(ConsultationPairRegistry.instance.isEmpty, isFalse);
      Tour.fromJson(_tourJson('y4zMp0Kj', const {}));
      expect(ConsultationPairRegistry.instance.isEmpty, isTrue);
      expect(
        ConsultationPairRegistry.instance.isPairSide(
          'GM Nihal Sarin & Etan IIfeld',
        ),
        isFalse,
      );
    });
  });

  group('PlayerCard', () {
    PlayerCard card({ConsultationPair? pair}) => PlayerCard(
      name: 'GM Nihal Sarin & Etan IIfeld',
      federation: '',
      title: '',
      rating: 0,
      countryCode: '',
      team: null,
      pair: pair,
    );

    test('the pair is optional and never changes the side identity', () {
      final pair = ConsultationPairs.parse(
        _fixture(),
      ).lookup('GM Nihal Sarin & Etan IIfeld');
      final paired = card().copyWith(pair: pair);
      expect(paired.name, 'GM Nihal Sarin & Etan IIfeld');
      expect(paired.fideId, isNull);
      expect(paired.pair, pair);
      expect(card().pair, isNull);
      expect(card(), card());
      expect(card().hashCode, card().hashCode);
      expect(paired.hashCode, card().hashCode);
      expect(paired == card(), isFalse);
    });

    test('resolveConsultationPair reads the card first, then the registry', () {
      expect(resolveConsultationPair(card(), 'y4zMp0Kj'), isNull);
      ConsultationPairRegistry.instance.record(
        'y4zMp0Kj',
        ConsultationPairs.parse(_fixture()),
      );
      expect(
        resolveConsultationPair(card(), 'y4zMp0Kj')?.shortLabel,
        'Sarin & Ilfeld',
      );
      expect(resolveConsultationPair(card(), 'another-tour'), isNull);
    });
  });
}

const _two = [
  {'name': 'Alpha One'},
  {'name': 'Beta Two'},
];
