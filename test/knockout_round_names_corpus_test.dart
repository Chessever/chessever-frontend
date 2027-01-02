// The shared knockout round-name corpus
// (`_hubs/chessever/contracts/knockout-round-names-contract.md` §6), run
// through the phone's real parser and ordering. The fixture is byte-identical
// in chessever-frontend, chessever_frontend_desktop and chessever_web_frontend.
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_round_name.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_ordering.dart';
import 'package:flutter_test/flutter_test.dart';

class _Case {
  _Case(Map<String, dynamic> json)
    : name = json['name'] as String,
      slug = json['slug'] as String? ?? '',
      lang = json['lang'] as String,
      stageKey =
          (json['expect'] as Map<String, dynamic>)['stageKey'] as String?,
      lane = (json['expect'] as Map<String, dynamic>)['lane'] as String?,
      legKind = (json['expect'] as Map<String, dynamic>)['legKind'] as String,
      legIndex = (json['expect'] as Map<String, dynamic>)['legIndex'] as int?;

  final String name;
  final String slug;
  final String lang;
  final String? stageKey;
  final String? lane;
  final String legKind;
  final int? legIndex;
}

List<_Case> _loadCorpus() {
  final json =
      jsonDecode(
            File(
              'test/fixtures/knockout_round_names_corpus.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  return [
    for (final entry in json['cases'] as List<dynamic>)
      _Case(entry as Map<String, dynamic>),
  ];
}

void main() {
  final corpus = _loadCorpus();

  test('the corpus is not empty and every case is unique', () {
    expect(corpus.length, greaterThanOrEqualTo(100));
    expect(
      corpus.map((entry) => '${entry.name}|${entry.slug}').toSet(),
      hasLength(corpus.length),
    );
  });

  group('parseKnockoutRoundName', () {
    test('reads every round name of the corpus', () {
      for (final entry in corpus) {
        printOnFailure('${entry.lang}: ${entry.name} ${entry.slug}');

        final parsed = parseKnockoutRoundName(entry.name, slug: entry.slug);
        expect(
          (
            stageKey: parsed.stage?.key,
            lane: parsed.lane?.id,
            legKind: parsed.legKind.id,
            legIndex: parsed.legIndex,
          ),
          (
            stageKey: entry.stageKey,
            lane: entry.lane,
            legKind: entry.legKind,
            legIndex: entry.legIndex,
          ),
        );
      }
    });
  });

  group('resolveLogicalKnockoutStage', () {
    test('resolves every round name of the corpus', () {
      for (final entry in corpus) {
        printOnFailure('${entry.lang}: ${entry.name} ${entry.slug}');

        final stage = resolveLogicalKnockoutStage(entry.name, entry.slug);
        final expected = entry.stageKey;
        if (expected == null) {
          expect(stage, isNull);
          return;
        }
        expect(knockoutContractStageKey(stage!.key), _bracketKey(entry));
        // A custom prefix is labelled as written.
        if (stage.key.startsWith('custom:')) {
          expect(entry.name.startsWith(stage.label), isTrue);
        }
      }
    });
  });

  group('ordering never depends on names', () {
    final now = DateTime.utc(2026, 12, 14, 12);
    // Every corpus name is one round, a day apart in corpus order, with
    // boards; the round in the middle is live. The order must follow time
    // alone: live first, then newest first, whatever the names say.
    final dated = [
      for (var index = 0; index < corpus.length; index++)
        GamesAppBarModel(
          id: 'r$index',
          name: corpus[index].name,
          startsAt: DateTime.utc(2026, 8, 1).add(Duration(days: index)),
          roundStatus: index == corpus.length ~/ 2
              ? RoundStatus.live
              : RoundStatus.completed,
        ),
    ];

    test('started rounds: live first, then newest first', () {
      final sorted = sortRoundsForDisplay(
        dated,
        resolveDate: (round) => round.startsAt,
        hasGames: (_) => true,
        hasStartedActivity: (_) => true,
        isRoundFullyPlayed: (round) => round.roundStatus != RoundStatus.live,
        now: now,
      );
      final live = 'r${corpus.length ~/ 2}';
      expect(sorted.first.id, live);
      expect(sorted.skip(1).map((round) => round.id), [
        for (var index = corpus.length - 1; index >= 0; index--)
          if ('r$index' != live) 'r$index',
      ]);
    });

    test('undated rounds go last in both directions', () {
      final undated = [
        for (var index = 0; index < corpus.length; index += 7)
          GamesAppBarModel(
            id: 'u$index',
            name: corpus[index].name,
            startsAt: null,
            roundStatus: RoundStatus.completed,
          ),
      ];
      for (final ascending in [true, false]) {
        final sorted = [...undated, ...dated.take(20)]
          ..sort(
            (a, b) => compareRoundsByStart(
              a,
              b,
              ascending: ascending,
              resolveDate: (round) => round.startsAt,
            ),
          );
        expect(sorted.skip(20).map((round) => round.id).toSet(), {
          for (final round in undated) round.id,
        }, reason: 'ascending: $ascending');
      }
    });
  });

  test(
    'Games-tab grouping places every corpus round, never in Other pairings',
    () {
      // All corpus names as rounds of one knockout tour, each with games.
      final rounds = [
        for (var index = 0; index < corpus.length; index++)
          Round(
            id: 'r$index',
            slug: corpus[index].slug,
            tourId: 'tour',
            tourSlug: 'tour',
            name: corpus[index].name,
            createdAt: DateTime.utc(2026, 8, 1).add(Duration(days: index)),
            startsAt: DateTime.utc(2026, 8, 1).add(Duration(days: index)),
            url: '',
          ),
      ];
      final groups = groupSingleTourKnockoutSourceRounds(
        sourceRounds: rounds,
        roundModels: [
          for (final round in rounds)
            GamesAppBarModel(
              id: round.id,
              name: round.name,
              startsAt: round.startsAt,
              roundStatus: RoundStatus.completed,
              sourceRoundIds: [round.id],
            ),
        ],
        gameRoundIds: [for (final round in rounds) round.id],
      );
      expect(
        groups.map((group) => group.stage.label),
        isNot(contains('Other pairings')),
      );
      final placed = {
        for (final group in groups)
          for (final round in group.sourceRounds) round.id: group.stage,
      };
      expect(placed.keys.toSet(), {for (final round in rounds) round.id});
      for (var index = 0; index < corpus.length; index++) {
        final expected = corpus[index].stageKey;
        if (expected == null) continue;
        expect(
          knockoutContractStageKey(placed['r$index']!.key),
          _bracketKey(corpus[index]),
          reason: '${corpus[index].name} ${corpus[index].slug}',
        );
      }
    },
  );
}

/// The stage a corpus case lands in on the phone's bracket and Games tab, in
/// contract spelling: a lane or a grand final reset is a stage of its own
/// (`lower:final`, `reset:final`).
String? _bracketKey(_Case entry) {
  final expected = entry.stageKey;
  if (expected == null) return null;
  if (entry.legKind == 'reset') return 'reset:$expected';
  final lane = entry.lane;
  return lane == null ? expected : '$lane:$expected';
}
