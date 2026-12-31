import 'dart:math' as math;

import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/bracket_game_result.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_round_name.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_stage_parser.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:flutter/foundation.dart';
import 'match_play_advancement.dart';

KnockoutBracket buildKnockoutBracket({
  required Tour selectedTour,
  required List<Tour> siblingTours,
  required Map<String, List<Round>> roundsByTourId,
  required Map<String, List<Games>> gamesByTourId,
  Set<String> liveTourIds = const {},
  Set<String> liveRoundIds = const {},
  DateTime? now,
}) {
  final effectiveNow = now ?? DateTime.now();
  final relevantTours = filterKnockoutSiblingTours(
    selectedTour: selectedTour,
    siblingTours: siblingTours,
  );
  final stageTours = relevantTours
      .where(
        (tour) => parseKnockoutTourStageDescriptor(tour.name).stage != null,
      )
      .toList();
  final selectedIsNamedStage = stageTours.any(
    (tour) => tour.id == selectedTour.id,
  );
  final sourceStandingsByTourId = <String, List<TournamentPlayer>>{
    for (final tour in siblingTours) tour.id: tour.players,
    selectedTour.id: selectedTour.players,
  };
  final isMultiTour =
      stageTours.length > 1 ||
      stageTours.any((tour) => tour.id != selectedTour.id);

  late final _StageSeedResult seedResult;
  if (isMultiTour) {
    final namedStageResult = _multiTourStageSeeds(
      stageTours,
      roundsByTourId: roundsByTourId,
      gamesByTourId: gamesByTourId,
    );
    final selectedRounds = roundsByTourId[selectedTour.id] ?? const <Round>[];
    final selectedGames = gamesByTourId[selectedTour.id] ?? const <Games>[];
    if (!selectedIsNamedStage &&
        (selectedRounds.isNotEmpty || selectedGames.isNotEmpty)) {
      final selectedResult = _singleTourStageSeeds(
        selectedTour,
        rounds: selectedRounds,
        games: selectedGames,
      );
      seedResult = _StageSeedResult(
        seeds: [...selectedResult.seeds, ...namedStageResult.seeds],
        ambiguousEvidence:
            selectedResult.ambiguousEvidence ||
            namedStageResult.ambiguousEvidence,
      );
    } else {
      seedResult = namedStageResult;
    }
  } else {
    seedResult = _singleTourStageSeeds(
      selectedTour,
      rounds: roundsByTourId[selectedTour.id] ?? const [],
      games: gamesByTourId[selectedTour.id] ?? const [],
    );
  }
  final seeds = seedResult.seeds..sort(_compareStageSeeds);
  final registry = _ParticipantRegistry(seeds.expand((seed) => seed.games));
  final namedStageTourIds = stageTours.map((tour) => tour.id).toSet();
  final seedCountByTourId = <String, int>{};
  for (final seed in seeds) {
    for (final tourId in seed.sourceTourIds) {
      seedCountByTourId.update(tourId, (count) => count + 1, ifAbsent: () => 1);
    }
  }

  final lengths = _knownMatchLengths(
    seeds,
    now: effectiveNow,
    lastDate: [
      for (final tour in relevantTours) ?tour.dates.lastOrNull,
      ?selectedTour.dates.lastOrNull,
    ].fold<DateTime?>(
      null,
      (last, date) => last == null || date.isAfter(last) ? date : last,
    ),
  );
  var discardedGameEvidence = false;
  final baseStages = <KnockoutStage>[];
  for (var index = 0; index < seeds.length; index++) {
    final seed = seeds[index];
    // A tour-level live flag identifies the active stage only when each source
    // tour is itself a named stage, or contributes exactly one seed. A generic
    // selected/root tour can coexist with sibling stages while still holding
    // several round-derived stages of its own.
    final allowTourLevelLive = seed.sourceTourIds.every(
      (tourId) =>
          namedStageTourIds.contains(tourId) || seedCountByTourId[tourId] == 1,
    );
    final matchResult = _buildMatches(
      seed,
      registry: registry,
      liveTourIds: liveTourIds,
      liveRoundIds: liveRoundIds,
      allowTourLevelLive: allowTourLevelLive,
      sourceStandingsByTourId: sourceStandingsByTourId,
    );
    discardedGameEvidence |= matchResult.discardedEvidence;
    final matches = [
      for (final match in matchResult.matches)
        _settledEarly(match, games: lengths[index]),
    ];
    final isLive =
        (allowTourLevelLive && seed.sourceTourIds.any(liveTourIds.contains)) ||
        seed.sourceRoundIds.any(liveRoundIds.contains) ||
        matches.any((match) => match.isLive);
    final hasFutureRound = seed.rounds.any(
      (round) =>
          round.startsAt != null && round.startsAt!.isAfter(effectiveNow),
    );
    final completionWindowEnded =
        seed.completionNotBefore != null &&
        !seed.completionNotBefore!.isAfter(effectiveNow);
    final state = _stageState(
      matches,
      isLive: isLive,
      hasFutureRound: hasFutureRound,
      completionWindowEnded: completionWindowEnded,
    );

    baseStages.add(
      KnockoutStage(
        key: seed.key,
        label: seed.label,
        sourceTourIds: seed.sourceTourIds,
        sourceRoundIds: seed.sourceRoundIds,
        order: index,
        state: state,
        isLive: isLive,
        matches: matches,
      ),
    );
  }

  final placedStages = _splitThirdPlaceFromFinals(baseStages);
  final publishedStages = _withKnownWinners(
    placedStages,
    _inferEdges(placedStages),
  );
  final progressedStages = applyMatchPlayAdvancement(publishedStages, {
    for (final tour in [...siblingTours, selectedTour])
      tour.id: tour.info.matchPlayBracket,
  });
  final edgeResult = _inferEdges(progressedStages);
  final stages = _withKnownWinners(progressedStages, edgeResult);

  String? currentStageKey;
  for (final stage in stages.reversed) {
    if (stage.isLive) {
      currentStageKey = stage.key;
      break;
    }
  }
  // Nothing live: the furthest stage whose pairings are published. That is
  // the round just played, or the next one once its pairings are out. Never
  // an empty future column: a deep link into an event that has not started
  // used to open on the empty Finals because it is the last incomplete stage.
  if (currentStageKey == null) {
    for (final stage in stages.reversed) {
      if (stage.matches.any((match) => match.games.isNotEmpty)) {
        currentStageKey = stage.key;
        break;
      }
    }
  }
  currentStageKey ??= stages.isEmpty ? null : stages.first.key;

  String? selectedStageKey;
  for (final stage in stages) {
    if (stage.sourceTourIds.contains(selectedTour.id)) {
      selectedStageKey = stage.key;
      break;
    }
  }
  selectedStageKey ??= currentStageKey;

  final isPartial =
      stages.isEmpty ||
      seedResult.ambiguousEvidence ||
      edgeResult.ambiguousEvidence ||
      discardedGameEvidence ||
      stages.any((stage) => !stage.isComplete || stage.matches.isEmpty);

  // Double elimination (Upper/Lower, Grand Final Reset) or games no stage
  // can hold: no confident single tree, so a clean stage list (contract
  // §4.5), never a broken bracket.
  final isStageList =
      stages.any((stage) => _laneStageKey.hasMatch(stage.key)) ||
      seedResult.ambiguousEvidence;

  return KnockoutBracket(
    stages: stages,
    edges: isStageList ? const <KnockoutEdge>[] : edgeResult.edges,
    selectedStageKey: selectedStageKey,
    currentStageKey: currentStageKey,
    isPartial: isPartial,
    isStageList: isStageList,
  );
}

final RegExp _laneStageKey = RegExp(r':(?:upper|lower|reset):');

/// The unordered pair of a game's players (FIDE id, else name), or null.
String? _pairKey(Games game) {
  final players = game.players;
  if (players == null || players.length < 2) return null;
  String id(Player player) =>
      player.fideId > 0 ? 'fide:${player.fideId}' : 'name:${player.name}';
  final pair = [id(players[0]), id(players[1])]..sort();
  return pair.join('|');
}

/// A "Finals" stage that also holds the third-place match, split in two.
///
/// Some feeds put both deciding matches in the final rounds (2026 Turkish
/// Championship, "Finals | Game 1": Tarhan–Sanal on board 1, the semifinal
/// losers Kuru–Biçer on board 2). Read as one column, each semifinal feeds
/// both cards, so the routes cross and a semifinal settled on armageddon odds
/// gets no winner, because both its players "advance". The shape is exact:
/// two final cards, two semifinals, and each card takes one player from each
/// semifinal. The card holding a semifinal leader is the final; with no
/// leader to tell, the lower board is. The other card becomes the Third place
/// stage, which the layout hangs below the final with loser routes.
List<KnockoutStage> _splitThirdPlaceFromFinals(List<KnockoutStage> stages) {
  if (stages.length < 2 || stages.any(_isPlacementStage)) return stages;
  final finalIndex = stages.lastIndexWhere(
    (stage) => resolveLogicalKnockoutStage(stage.label, '')?.key == 'finals',
  );
  if (finalIndex < 1) return stages;
  final finals = stages[finalIndex];
  final semifinals = stages[finalIndex - 1];
  if (finals.matches.length != 2 || semifinals.matches.length != 2) {
    return stages;
  }
  bool takesOneFromEach(KnockoutMatch card) => semifinals.matches.every(
    (semifinal) =>
        (semifinal.containsParticipant(card.participant1.id) ? 1 : 0) +
            (semifinal.containsParticipant(card.participant2.id) ? 1 : 0) ==
        1,
  );
  if (!finals.matches.every(takesOneFromEach)) return stages;

  final leaders = {
    for (final semifinal in semifinals.matches)
      if (semifinal.leader != null) semifinal.leader!.id,
  };
  int leadersIn(KnockoutMatch card) =>
      (leaders.contains(card.participant1.id) ? 1 : 0) +
      (leaders.contains(card.participant2.id) ? 1 : 0);
  final first = finals.matches.first;
  final second = finals.matches.last;
  final championship = leadersIn(second) > leadersIn(first) ? second : first;
  final thirdPlace = identical(championship, first) ? second : first;

  KnockoutStage restage(
    KnockoutStage source, {
    String? key,
    String? label,
    required int order,
    List<KnockoutMatch>? matches,
  }) {
    final stageMatches = matches ?? source.matches;
    return KnockoutStage(
      key: key ?? source.key,
      label: label ?? source.label,
      sourceTourIds: source.sourceTourIds,
      sourceRoundIds: source.sourceRoundIds,
      order: order,
      state: source.state,
      isLive:
          matches == null
              ? source.isLive
              : stageMatches.any((match) => match.isLive),
      matches: stageMatches,
    );
  }

  return [
    ...stages.take(finalIndex),
    restage(finals, order: finals.order, matches: [championship]),
    restage(
      finals,
      key: '${finals.key}:third-place',
      label: 'Third place',
      order: finals.order + 1,
      matches: [thirdPlace],
    ),
    for (final stage in stages.skip(finalIndex + 1))
      restage(stage, order: stage.order + 1),
  ];
}

/// How many games a match of each of [seeds] has, 0 where that is not
/// certain. "Finals | Game 4" says four, but a stage can also get its rounds
/// one by one: it is certain while one of them is still to come, and after
/// [lastDate] where another stage has as many.
///
/// A match gives both players White as often, so three known games can be
/// three of four: an odd number needs another stage with as many. A round
/// without a start says nothing about what is still to come.
List<int> _knownMatchLengths(
  List<_StageSeed> seeds, {
  required DateTime now,
  required DateTime? lastDate,
}) {
  final counts = <int>[];
  final open = <bool>[];
  for (final seed in seeds) {
    var count = 0;
    var toCome = false;
    for (final round in seed.rounds) {
      final name = parseKnockoutRoundName(round.name, slug: round.slug);
      if (name.legKind != KnockoutLegKind.game) continue;
      count = math.max(count, name.legIndex ?? 0);
      final at = round.startsAt;
      toCome |= at != null && at.isAfter(now);
    }
    counts.add(count);
    open.add(toCome);
  }
  // A last day without a time is the whole of that day.
  final end = lastDate == null || lastDate.hour != 0 || lastDate.minute != 0
      ? lastDate
      : lastDate.add(const Duration(days: 1));
  final ended = end != null && now.isAfter(end);
  return [
    for (final (i, count) in counts.indexed)
      if (counts.indexed.any((other) => other.$1 != i && other.$2 == count))
        open[i] || ended ? count : 0
      else
        open[i] && count.isEven ? count : 0,
  ];
}

/// [match] with its winner once the other player cannot catch up in the
/// [games] it has, where every game is worth one point. A final decided in
/// its third game must not wait for the day after.
KnockoutMatch _settledEarly(KnockoutMatch match, {required int games}) {
  final leader = match.leader;
  if (games == 0 || leader == null || match.isLive || match.winner != null) {
    return match;
  }
  final (one, two) = (match.participant1Score, match.participant2Score);
  final decided = match.games
      .where((game) => bracketGameResult(game) != BracketGameResult.undecided)
      .length;
  return one + two == decided && math.max(one, two) > games / 2
      ? match.copyWith(winner: leader)
      : match;
}

List<KnockoutStage> _withKnownWinners(
  List<KnockoutStage> baseStages,
  _EdgeInferenceResult edgeResult,
) {
  final stages = <KnockoutStage>[];
  for (var stageIndex = 0; stageIndex < baseStages.length; stageIndex++) {
    final stage = baseStages[stageIndex];
    final matches = stage.matches.map((match) {
      BracketParticipant? winner = match.winner;
      final advanced = edgeResult.advancedBySourceMatch[match.key];
      if (advanced != null && advanced.length == 1) {
        winner = match.participantById(advanced.single);
      }
      if (winner == null && stage.isComplete && match.isComplete) {
        winner = match.leader;
      }
      return winner == null ? match : match.copyWith(winner: winner);
    }).toList();
    stages.add(stage.copyWith(matches: matches));
  }
  return stages;
}

_StageSeedResult _multiTourStageSeeds(
  List<Tour> tours, {
  required Map<String, List<Round>> roundsByTourId,
  required Map<String, List<Games>> gamesByTourId,
}) {
  final grouped = <String, List<Tour>>{};
  final stages = <String, LogicalKnockoutStage>{};
  for (final tour in tours) {
    final stage = parseKnockoutTourStageDescriptor(tour.name).stage!;
    grouped.putIfAbsent(stage.key, () => []).add(tour);
    stages[stage.key] = stage;
  }

  final seeds = <_StageSeed>[];
  for (final entry in grouped.entries) {
    final sourceTours = entry.value..sort((a, b) => a.id.compareTo(b.id));
    final rounds =
        sourceTours
            .expand((tour) => roundsByTourId[tour.id] ?? const <Round>[])
            .toList()
          ..sort(_compareRounds);
    final games = sourceTours
        .expand((tour) => gamesByTourId[tour.id] ?? const <Games>[])
        .toList();
    final tourIds = sourceTours.map((tour) => tour.id).toList();
    final firstDate = sourceTours
        .map((tour) => tour.dates.isEmpty ? tour.createdAt : tour.dates.first)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    seeds.add(
      _StageSeed(
        key: _stageKey(tourIds, entry.key),
        label: stages[entry.key]!.label,
        semanticOrder: stages[entry.key]!.sortOrder,
        chronologicalOrder: firstDate,
        completionNotBefore: _completionNotBefore(
          sourceTours,
          rounds: rounds,
          games: games,
        ),
        sourceTourIds: tourIds,
        rounds: rounds,
        games: games,
      ),
    );
  }
  return _StageSeedResult(seeds: seeds, ambiguousEvidence: false);
}

_StageSeedResult _singleTourStageSeeds(
  Tour tour, {
  required List<Round> rounds,
  required List<Games> games,
}) {
  final roundIdsWithGames = {for (final game in games) game.roundId};
  final sortedRounds = <Round>[];
  final resolved = <String, _ResolvedRound>{};
  for (final round in List<Round>.from(rounds)..sort(_compareRounds)) {
    final stage = resolveLogicalKnockoutStage(
      round.name,
      round.slug,
      tourName: tour.name,
    );
    // A round no stage owns, with no game and no schedule, is a leftover the
    // source feed created and abandoned (2026 Turkish Championship:
    // "Armageddon", "Tiebreak 1 | Game 2", stamped at the epoch, never
    // played). It proves nothing, so it opens no column and never joins
    // "Other pairings". A named stage published ahead of its games stays: it
    // is the reserved slot of a future round.
    if (stage == null &&
        round.startsAt == null &&
        !roundIdsWithGames.contains(round.id)) {
      continue;
    }
    sortedRounds.add(round);
    if (stage != null) resolved[round.id] = _ResolvedRound(round, stage);
  }

  if (resolved.isEmpty) {
    final tourStage = parseKnockoutTourStageDescriptor(tour.name).stage;
    final fallback =
        tourStage ??
        const LogicalKnockoutStage(
          key: 'bracket',
          label: 'Bracket',
          sortOrder: 2000,
        );
    return _StageSeedResult(
      seeds: [
        _StageSeed(
          key: _stageKey([tour.id], fallback.key),
          label: fallback.label,
          semanticOrder: fallback.sortOrder,
          chronologicalOrder: _firstDate(tour, sortedRounds, games),
          completionNotBefore: _completionNotBefore(
            [tour],
            rounds: sortedRounds,
            games: games,
          ),
          sourceTourIds: [tour.id],
          rounds: sortedRounds,
          games: games,
        ),
      ],
      ambiguousEvidence: sortedRounds.isNotEmpty || games.isNotEmpty,
    );
  }

  final roundsByStage = <String, List<Round>>{};
  final stageDefinitions = <String, LogicalKnockoutStage>{};
  for (final item in resolved.values) {
    roundsByStage.putIfAbsent(item.stage.key, () => []).add(item.round);
    stageDefinitions[item.stage.key] = item.stage;
  }

  final unresolvedRounds = sortedRounds
      .where((round) => !resolved.containsKey(round.id))
      .toList();
  var ambiguous = false;
  if (unresolvedRounds.isNotEmpty) {
    if (roundsByStage.length == 1) {
      roundsByStage.values.single.addAll(unresolvedRounds);
    } else {
      // Never an "Other pairings" column (contract §4.2-4.3): a bare leg
      // joins the stage whose time window holds it, any other name is a
      // stage of its own, as written. Same rule as the Games tab
      // (`groupSingleTourKnockoutSourceRounds`).
      final stageTimes = {
        for (final entry in roundsByStage.entries)
          entry.key: [
            for (final round in entry.value) round.startsAt ?? round.createdAt,
          ],
      };
      // Pairings each stage holds, to place a bare leg by its players first.
      final pairsByStage = <String, Set<String>>{};
      for (final entry in roundsByStage.entries) {
        final roundIds = {for (final round in entry.value) round.id};
        pairsByStage[entry.key] = {
          for (final game in games)
            if (roundIds.contains(game.roundId)) ?_pairKey(game),
        };
      }
      for (final round in unresolvedRounds) {
        String? key;
        if (parseKnockoutRoundName(round.name).isBareLeg) {
          final pairs = {
            for (final game in games)
              if (game.roundId == round.id) ?_pairKey(game),
          };
          final byPair = [
            for (final entry in pairsByStage.entries)
              if (entry.value.intersection(pairs).isNotEmpty) entry.key,
          ];
          key =
              byPair.length == 1
                  ? byPair.single
                  : stageForBareLegByTime(
                    round.startsAt ?? round.createdAt,
                    stageTimes,
                  );
        }
        if (key != null) {
          roundsByStage[key]!.add(round);
          continue;
        }
        final own = unplacedRoundStage(round.name);
        roundsByStage.putIfAbsent(own.key, () => []).add(round);
        stageDefinitions[own.key] = own;
      }
    }
  }

  final stageForRoundId = <String, String>{};
  for (final entry in roundsByStage.entries) {
    for (final round in entry.value) {
      stageForRoundId[round.id] = entry.key;
    }
  }
  final gamesByStage = <String, List<Games>>{};
  final unassignedGames = <Games>[];
  for (final game in games) {
    final stageKey = stageForRoundId[game.roundId];
    if (stageKey == null) {
      unassignedGames.add(game);
    } else {
      gamesByStage.putIfAbsent(stageKey, () => []).add(game);
    }
  }
  if (unassignedGames.isNotEmpty) {
    if (roundsByStage.length == 1) {
      gamesByStage
          .putIfAbsent(roundsByStage.keys.single, () => [])
          .addAll(unassignedGames);
    } else {
      ambiguous = true;
    }
  }

  final seeds = <_StageSeed>[];
  for (final entry in roundsByStage.entries) {
    final stage = stageDefinitions[entry.key]!;
    final stageRounds = entry.value..sort(_compareRounds);
    final stageGames = gamesByStage[entry.key] ?? const <Games>[];
    seeds.add(
      _StageSeed(
        key: _stageKey([tour.id], stage.key),
        label: stage.label,
        semanticOrder: stage.sortOrder,
        chronologicalOrder: _firstDate(tour, stageRounds, stageGames),
        completionNotBefore: _completionNotBefore(
          [tour],
          rounds: stageRounds,
          games: stageGames,
        ),
        sourceTourIds: [tour.id],
        rounds: stageRounds,
        games: stageGames,
      ),
    );
  }

  if (unassignedGames.isNotEmpty && roundsByStage.length > 1) {
    // Games whose round row is not loaded yet: grouped under their own round
    // slug, never an "Other pairings" pile. The bracket cannot place them,
    // so it shows a stage list ([KnockoutBracket.isStageList]).
    final bySlug = <String, List<Games>>{};
    for (final game in unassignedGames) {
      final slug = game.roundSlug.trim();
      bySlug.putIfAbsent(slug.isEmpty ? game.roundId : slug, () => []).add(game);
    }
    for (final entry in bySlug.entries) {
      final stage = unplacedRoundStage(entry.key.replaceAll(RegExp(r'[-_]+'), ' '));
      seeds.add(
        _StageSeed(
          key: _stageKey([tour.id], stage.key),
          label: stage.label,
          semanticOrder: stage.sortOrder,
          chronologicalOrder: _firstDate(tour, const <Round>[], entry.value),
          completionNotBefore: _completionNotBefore(
            [tour],
            rounds: const <Round>[],
            games: entry.value,
          ),
          sourceTourIds: [tour.id],
          rounds: const <Round>[],
          games: entry.value,
        ),
      );
    }
  }

  return _StageSeedResult(seeds: seeds, ambiguousEvidence: ambiguous);
}

_MatchBuildResult _buildMatches(
  _StageSeed seed, {
  required _ParticipantRegistry registry,
  required Set<String> liveTourIds,
  required Set<String> liveRoundIds,
  required bool allowTourLevelLive,
  required Map<String, List<TournamentPlayer>> sourceStandingsByTourId,
}) {
  final roundOrder = <String, int>{
    for (var index = 0; index < seed.rounds.length; index++)
      seed.rounds[index].id: index,
  };
  final feedOrder = <String, int>{
    for (var index = 0; index < seed.games.length; index++)
      seed.games[index].id: index,
  };
  final grouped = <String, List<Games>>{};
  var discarded = false;

  for (final game in seed.games) {
    final players = game.players;
    if (players == null || players.length < 2) {
      discarded = true;
      continue;
    }
    final firstId = registry.idFor(players[0]);
    final secondId = registry.idFor(players[1]);
    if (firstId == null || secondId == null || firstId == secondId) {
      discarded = true;
      continue;
    }
    final ids = [firstId, secondId]..sort();
    final matchup = '${ids[0]}\u0000${ids[1]}';
    grouped.putIfAbsent(matchup, () => []).add(game);
  }

  // Match-play (Speed Chess Championship): every match of the stage is one
  // round of many games, played on different days. Unplayed games carry a
  // placeholder date until their first move, and a 0-move game in a live
  // round is not being played. Such a match is ordered by game, and is live
  // only while one of its games is in play. A pairing qualifies when it has
  // two games in one round; the whole stage does when most of its pairings
  // do, so one duplicated row elsewhere never changes an ordinary stage.
  final matchPlayPairs = grouped.values.where(_hasRepeatedGamesInOneRound);
  final stageIsMatchPlay =
      grouped.length > 1 && matchPlayPairs.length * 2 > grouped.length;

  final matches = <KnockoutMatch>[];
  final firstFeedOrderByMatchKey = <String, int>{};
  for (final matchGames in grouped.values) {
    final isMatchPlay =
        stageIsMatchPlay || _hasRepeatedGamesInOneRound(matchGames);
    // Contract §5, within one match: when A varies across its games, A is
    // the game and B the board (2026 Turkish Championship: 3.2, 4.2, 5.2,
    // 6.2, 7.1; sorting by B put 7.1 first). Only when A is the same for all
    // of them is B the game (chess.com match files: SCC `04.01` ...
    // `04.21`, Women's SCC `2.1` ... `2.14`).
    final tagOrder = roundTagGameOrder(matchGames.map((game) => game.pgn));
    matchGames.sort((a, b) {
      final aTag = tagOrder.byPgn[a.pgn];
      final bTag = tagOrder.byPgn[b.pgn];
      if (tagOrder.firstPartIsGame && aTag != null && bTag != null) {
        final byTag = aTag.compareTo(bTag);
        if (byTag != 0) return byTag;
      }
      final round = (roundOrder[a.roundId] ?? 1 << 30).compareTo(
        roundOrder[b.roundId] ?? 1 << 30,
      );
      if (round != 0) return round;
      // A shared A (chess.com match files, SCC `04.01` ... `04.21`): B is
      // the game, in any stage.
      if (!tagOrder.firstPartIsGame) {
        final order =
            isMatchPlay
                ? compareMatchPlayGames(a, b)
                : (aTag != null && bTag != null
                    ? compareMatchPlayGameIndex(a.pgn, b.pgn)
                    : 0);
        if (order != 0) return order;
      }
      final date = isMatchPlay ? 0 : _gameDate(a).compareTo(_gameDate(b));
      if (date != 0) return date;
      final board = (a.boardNr ?? 1 << 30).compareTo(b.boardNr ?? 1 << 30);
      if (board != 0) return board;
      return (feedOrder[a.id] ?? 1 << 30).compareTo(feedOrder[b.id] ?? 1 << 30);
    });

    final firstGamePlayers = matchGames.first.players!;
    final participant1 = registry.participantFor(firstGamePlayers[0])!;
    final participant2 = registry.participantFor(firstGamePlayers[1])!;
    var participant1Score = 0.0;
    var participant2Score = 0.0;
    var allDecided = true;
    var isLive = false;

    for (final game in matchGames) {
      final result = bracketGameResult(game);
      if (result == BracketGameResult.undecided) allDecided = false;
      // Stale tour/round live markers must never paint a decided game as live.
      isLive |=
          result == BracketGameResult.undecided &&
          (isMatchPlay
              ? _hasPlayedMove(game)
              : ((allowTourLevelLive && liveTourIds.contains(game.tourId)) ||
                    liveRoundIds.contains(game.roundId) ||
                    (game.lastMove != null && game.lastMove!.isNotEmpty)));
      if (result == BracketGameResult.undecided) continue;

      final whiteId = registry.idFor(game.players![0]);
      final participant1IsWhite = whiteId == participant1.id;
      double standardWhitePoints;
      double standardBlackPoints;
      switch (result) {
        case BracketGameResult.whiteWin:
          standardWhitePoints = 1;
          standardBlackPoints = 0;
          break;
        case BracketGameResult.blackWin:
          standardWhitePoints = 0;
          standardBlackPoints = 1;
          break;
        case BracketGameResult.draw:
          standardWhitePoints = 0.5;
          standardBlackPoints = 0.5;
          break;
        case BracketGameResult.doubleForfeit:
          standardWhitePoints = 0;
          standardBlackPoints = 0;
          break;
        case BracketGameResult.undecided:
          continue;
      }
      final points = aggregateBroadcastResultPoints(
        standardWhitePoints: standardWhitePoints,
        standardBlackPoints: standardBlackPoints,
        whiteCustomPoints: game.players![0].customPoints,
        blackCustomPoints: game.players![1].customPoints,
      );
      if (participant1IsWhite) {
        participant1Score += points.white;
        participant2Score += points.black;
      } else {
        participant1Score += points.black;
        participant2Score += points.white;
      }
    }

    final matchTourIds = matchGames.map((game) => game.tourId).toSet();
    final sourceStandings = matchTourIds.length == 1
        ? sourceStandingsByTourId[matchTourIds.single]
        : null;
    if (sourceStandings != null && sourceStandings.isNotEmpty) {
      final completedGames = matchGames
          .where(
            (game) => bracketGameResult(game) != BracketGameResult.undecided,
          )
          .length;
      final officialScore = resolveOfficialMatchScoreFromStandings(
        standings: sourceStandings,
        firstName: participant1.name,
        firstFideId: participant1.fideId,
        secondName: participant2.name,
        secondFideId: participant2.fideId,
        completedGames: completedGames,
      );
      if (officialScore != null) {
        participant1Score = officialScore.first;
        participant2Score = officialScore.second;
      }
    }

    final BracketParticipant? leader = participant1Score == participant2Score
        ? null
        : participant1Score > participant2Score
        ? participant1
        : participant2;
    final ids = [participant1.id, participant2.id]..sort();
    final key =
        '${seed.key}:match:'
        '${Uri.encodeComponent(ids[0])}--${Uri.encodeComponent(ids[1])}';
    firstFeedOrderByMatchKey[key] = matchGames
        .map((game) => feedOrder[game.id] ?? 1 << 30)
        .reduce(math.min);
    int? minimumBoard;
    for (final game in matchGames) {
      if (game.boardNr == null) continue;
      minimumBoard = minimumBoard == null
          ? game.boardNr
          : math.min(minimumBoard, game.boardNr!);
    }

    matches.add(
      KnockoutMatch(
        key: key,
        stageKey: seed.key,
        participant1: participant1,
        participant2: participant2,
        games: matchGames,
        participant1Score: participant1Score,
        participant2Score: participant2Score,
        leader: leader,
        winner: null,
        minimumBoardOrder: minimumBoard,
        isComplete: matchGames.isNotEmpty && allDecided,
        isLive: isLive,
      ),
    );
  }

  matches.sort((a, b) {
    final board = (a.minimumBoardOrder ?? 1 << 30).compareTo(
      b.minimumBoardOrder ?? 1 << 30,
    );
    if (board != 0) return board;
    final feed = (firstFeedOrderByMatchKey[a.key] ?? 1 << 30).compareTo(
      firstFeedOrderByMatchKey[b.key] ?? 1 << 30,
    );
    return feed != 0 ? feed : a.key.compareTo(b.key);
  });
  return _MatchBuildResult(matches: matches, discardedEvidence: discarded);
}

_EdgeInferenceResult _inferEdges(List<KnockoutStage> stages) {
  final edges = <KnockoutEdge>[];
  final advanced = <String, Set<String>>{};
  final edgeKeys = <String>{};
  var ambiguousEvidence = false;

  for (
    var destinationIndex = 1;
    destinationIndex < stages.length;
    destinationIndex++
  ) {
    final destination = stages[destinationIndex];
    if (_isAmbiguousStage(destination)) continue;
    for (final destinationMatch in destination.matches) {
      for (final participant in [
        destinationMatch.participant1,
        destinationMatch.participant2,
      ]) {
        for (
          var sourceIndex = destinationIndex - 1;
          sourceIndex >= 0;
          sourceIndex--
        ) {
          if (_isAmbiguousStage(stages[sourceIndex])) continue;
          final sources = stages[sourceIndex].matches
              .where((match) => match.containsParticipant(participant.id))
              .toList();
          if (sources.isEmpty) continue;
          if (sources.length != 1) {
            ambiguousEvidence = true;
            break;
          }
          final source = sources.single;
          final edgeKey =
              '${source.key}\u0000${destinationMatch.key}\u0000${participant.id}';
          if (edgeKeys.add(edgeKey)) {
            edges.add(
              KnockoutEdge(
                sourceMatchKey: source.key,
                destinationMatchKey: destinationMatch.key,
                participantId: participant.id,
              ),
            );
            // A later appearance in a placement branch (for example a bronze
            // match) is real connector evidence, but it proves elimination,
            // not advancement toward the championship match.
            if (!_isPlacementStage(destination)) {
              advanced.putIfAbsent(source.key, () => {}).add(participant.id);
            }
          }
          break;
        }
      }
    }
  }

  return _EdgeInferenceResult(
    edges: edges,
    advancedBySourceMatch: advanced,
    ambiguousEvidence: ambiguousEvidence,
  );
}

bool _isAmbiguousStage(KnockoutStage stage) =>
    stage.key.endsWith(':other-pairings') ||
    stage.label.toLowerCase() == 'other pairings';

bool _hasRepeatedGamesInOneRound(List<Games> matchGames) {
  final seenRounds = <String>{};
  for (final game in matchGames) {
    if (!seenRounds.add(game.roundId)) return true;
  }
  return false;
}

// The feed stamps last_move / last_move_time on the first move; a start
// position is not evidence (Chess960 and set-up games start elsewhere).
bool _hasPlayedMove(Games game) =>
    game.lastMove?.trim().isNotEmpty == true || game.lastMoveTime != null;

/// Order of two games of one match-play match.
///
/// The PGN `[Round]` game index decides when both games carry it. Rated
/// finished rows arrive without their PGN (the index preview omits it), so
/// otherwise a game that was played or decided comes before an unplayed
/// shell, played games go by their last move, and the caller's board order
/// settles the rest. Dates are never used: shells carry a placeholder day.
@visibleForTesting
int compareMatchPlayGames(Games a, Games b) {
  final aIndex = _gameIndexParts(a.pgn);
  final bIndex = _gameIndexParts(b.pgn);
  if (aIndex != null && bIndex != null) {
    final index = _compareIndexParts(aIndex, bIndex);
    if (index != 0) return index;
  }
  final aPlayed =
      _hasPlayedMove(a) || bracketGameResult(a) != BracketGameResult.undecided;
  final bPlayed =
      _hasPlayedMove(b) || bracketGameResult(b) != BracketGameResult.undecided;
  if (aPlayed != bPlayed) return aPlayed ? -1 : 1;
  final aTime = a.lastMoveTime;
  final bTime = b.lastMoveTime;
  if (aPlayed && aTime != null && bTime != null) return aTime.compareTo(bTime);
  return 0;
}

final _pgnRoundTag = RegExp(r'\[Round\s+"([^"]*)"\]');

/// The game order a match's `[Round "A.B"]` tags give (contract §5).
///
/// When the match's tags carry more than one first part, A is the game
/// (`firstPartIsGame`) and [byPgn] maps each tagged PGN to its A. When they
/// all share A, A is the stage and B the game ([compareMatchPlayGames]).
/// [gameNumbers] is the game number of each tagged PGN under that rule (A,
/// else B), empty when the tags do not number every tagged game once.
({bool firstPartIsGame, Map<String?, int> byPgn, Map<String?, int> gameNumbers})
roundTagGameOrder(Iterable<String?> pgns) {
  final byPgn = <String?, int>{};
  final second = <String?, int?>{};
  for (final pgn in pgns) {
    final first = roundTagFirstPart(pgn);
    if (first == null) continue;
    byPgn[pgn] = first;
    second[pgn] = _roundTagSecondPart(pgn);
  }
  final firstPartIsGame = byPgn.values.toSet().length > 1;
  Map<String?, int> gameNumbers;
  if (firstPartIsGame) {
    gameNumbers = byPgn;
  } else if (byPgn.length > 1 && second.values.every((b) => b != null)) {
    gameNumbers = {for (final entry in second.entries) entry.key: entry.value!};
  } else {
    gameNumbers = const {};
  }
  if (gameNumbers.values.toSet().length != gameNumbers.length) {
    gameNumbers = const {};
  }
  return (
    firstPartIsGame: firstPartIsGame,
    byPgn: byPgn,
    gameNumbers: gameNumbers,
  );
}

/// B in a two-part `[Round "A.B"]`, else null.
int? _roundTagSecondPart(String? pgn) {
  if (pgn == null) return null;
  final head = pgn.length > 4096 ? pgn.substring(0, 4096) : pgn;
  final parts = (_pgnRoundTag.firstMatch(head)?.group(1)?.trim() ?? '').split(
    '.',
  );
  return parts.length == 2 ? int.tryParse(parts[1].trim()) : null;
}

/// A in a PGN's `[Round "A.B"]` (or `[Round "A"]`), else null.
int? roundTagFirstPart(String? pgn) {
  if (pgn == null) return null;
  final head = pgn.length > 4096 ? pgn.substring(0, 4096) : pgn;
  final tag = _pgnRoundTag.firstMatch(head)?.group(1)?.trim();
  if (tag == null || tag.isEmpty) return null;
  return int.tryParse(tag.split('.').first.trim());
}

/// Game order from two PGN `[Round]` tags: "01.02" is game 2 of stage 1,
/// "1.2.3" game 3 of set 2. A row without a numeric tag sorts after one with
/// it. Board numbers are not used: the feed renumbers them.
@visibleForTesting
int compareMatchPlayGameIndex(String? leftPgn, String? rightPgn) {
  final left = _gameIndexParts(leftPgn);
  final right = _gameIndexParts(rightPgn);
  if (left == null || right == null) {
    if (left == null && right == null) return 0;
    return left == null ? 1 : -1;
  }
  return _compareIndexParts(left, right);
}

int _compareIndexParts(List<int> left, List<int> right) {
  for (var i = 0; i < math.max(left.length, right.length); i++) {
    final a = i < left.length ? left[i] : -1;
    final b = i < right.length ? right[i] : -1;
    if (a != b) return a.compareTo(b);
  }
  return 0;
}

List<int>? _gameIndexParts(String? pgn) {
  if (pgn == null) return null;
  final tag = _pgnRoundTag.firstMatch(pgn)?.group(1)?.trim();
  if (tag == null || tag.isEmpty) return null;
  final parts = tag.split('.');
  if (parts.length < 2) return null;
  final numbers = <int>[];
  // The first part is the stage, shared by every game of the round.
  for (final part in parts.skip(1)) {
    final value = int.tryParse(part.trim());
    if (value == null) return null;
    numbers.add(value);
  }
  return numbers;
}

KnockoutStageState _stageState(
  List<KnockoutMatch> matches, {
  required bool isLive,
  required bool hasFutureRound,
  required bool completionWindowEnded,
}) {
  if (matches.isEmpty) return KnockoutStageState.upcoming;
  if (!isLive &&
      completionWindowEnded &&
      !hasFutureRound &&
      matches.every((match) => match.isComplete)) {
    return KnockoutStageState.completed;
  }
  final hasDecidedGame = matches.any(
    (match) => match.participant1Score > 0 || match.participant2Score > 0,
  );
  return isLive || hasDecidedGame
      ? KnockoutStageState.inProgress
      : KnockoutStageState.upcoming;
}

bool _isPlacementStage(KnockoutStage stage) {
  final value = '${stage.key} ${stage.label}'.toLowerCase();
  return value.contains('third-place') ||
      value.contains('third place') ||
      value.contains('3rd place') ||
      value.contains('bronze') ||
      value.contains('consolation') ||
      value.contains('placement');
}

int _compareStageSeeds(_StageSeed a, _StageSeed b) {
  final semantic = a.semanticOrder.compareTo(b.semanticOrder);
  if (semantic != 0) return semantic;
  final chronological = a.chronologicalOrder.compareTo(b.chronologicalOrder);
  return chronological != 0 ? chronological : a.key.compareTo(b.key);
}

int _compareRounds(Round a, Round b) {
  final date = (a.startsAt ?? a.createdAt).compareTo(b.startsAt ?? b.createdAt);
  if (date != 0) return date;
  final leg = _roundLegOrder(a).compareTo(_roundLegOrder(b));
  return leg != 0 ? leg : a.id.compareTo(b.id);
}

int _roundLegOrder(Round round) {
  final value = '${round.name} ${round.slug}'.toLowerCase();
  final decimal = RegExp(r'round\s+\d+[._](\d+)').firstMatch(value);
  if (decimal != null) return int.parse(decimal.group(1)!);
  final game = RegExp(r'(?:game|leg)[ -]?(\d+)').firstMatch(value);
  if (game != null) return int.parse(game.group(1)!);
  if (value.contains('tiebreak') || value.contains('tie-break')) return 100;
  if (value.contains('rapid')) return 110;
  if (value.contains('blitz')) return 120;
  if (value.contains('armageddon')) return 130;
  return 0;
}

DateTime _firstDate(Tour tour, List<Round> rounds, List<Games> games) {
  if (rounds.isNotEmpty) return rounds.first.startsAt ?? rounds.first.createdAt;
  final gameDates =
      games.map(_gameDate).where((date) => date != _epoch).toList()..sort();
  if (gameDates.isNotEmpty) return gameDates.first;
  return tour.dates.isEmpty ? tour.createdAt : tour.dates.first;
}

DateTime? _completionNotBefore(
  Iterable<Tour> tours, {
  required Iterable<Round> rounds,
  required Iterable<Games> games,
}) {
  DateTime? latest;
  for (final tour in tours) {
    if (tour.dates.isEmpty) continue;
    final listedEnd = tour.dates.last;
    // Broadcast `dates` are calendar days, normally encoded at midnight.
    // Waiting until the following day prevents a decided first leg from
    // becoming a terminal winner while another leg can still be published.
    final boundary = listedEnd.isUtc
        ? DateTime.utc(listedEnd.year, listedEnd.month, listedEnd.day + 1)
        : DateTime(listedEnd.year, listedEnd.month, listedEnd.day + 1);
    if (latest == null || boundary.isAfter(latest)) latest = boundary;
  }
  if (latest != null) return latest;

  // Some imported broadcasts have no calendar `dates`. In that case a
  // bounded grace window after the latest round/game evidence is conservative
  // enough for an unpublished extra leg, while still letting old completed
  // finals settle instead of remaining "in progress" forever.
  DateTime? latestEvidence;
  for (final round in rounds) {
    final value = round.startsAt ?? round.createdAt;
    if (latestEvidence == null || value.isAfter(latestEvidence)) {
      latestEvidence = value;
    }
  }
  for (final game in games) {
    final value = _gameDate(game);
    if (value == _epoch) continue;
    if (latestEvidence == null || value.isAfter(latestEvidence)) {
      latestEvidence = value;
    }
  }
  return latestEvidence?.add(const Duration(days: 7));
}

final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

DateTime _gameDate(Games game) =>
    game.gameDay ?? game.dateStart ?? game.lastMoveTime ?? _epoch;

String _stageKey(List<String> tourIds, String logicalStageKey) {
  final ids = List<String>.from(tourIds)..sort();
  return 'stage:${ids.join('+')}:$logicalStageKey';
}

class _ResolvedRound {
  const _ResolvedRound(this.round, this.stage);

  final Round round;
  final LogicalKnockoutStage stage;
}

class _StageSeed {
  const _StageSeed({
    required this.key,
    required this.label,
    required this.semanticOrder,
    required this.chronologicalOrder,
    required this.completionNotBefore,
    required this.sourceTourIds,
    required this.rounds,
    required this.games,
  });

  final String key;
  final String label;
  final int semanticOrder;
  final DateTime chronologicalOrder;
  final DateTime? completionNotBefore;
  final List<String> sourceTourIds;
  final List<Round> rounds;
  final List<Games> games;

  List<String> get sourceRoundIds =>
      rounds.map((round) => round.id).toSet().toList();
}

class _StageSeedResult {
  const _StageSeedResult({
    required this.seeds,
    required this.ambiguousEvidence,
  });

  final List<_StageSeed> seeds;
  final bool ambiguousEvidence;
}

class _MatchBuildResult {
  const _MatchBuildResult({
    required this.matches,
    required this.discardedEvidence,
  });

  final List<KnockoutMatch> matches;
  final bool discardedEvidence;
}

class _EdgeInferenceResult {
  const _EdgeInferenceResult({
    required this.edges,
    required this.advancedBySourceMatch,
    required this.ambiguousEvidence,
  });

  final List<KnockoutEdge> edges;
  final Map<String, Set<String>> advancedBySourceMatch;
  final bool ambiguousEvidence;
}

class _ParticipantRegistry {
  _ParticipantRegistry(Iterable<Games> games) {
    final fideIdsByName = <String, Set<int>>{};
    final players = <Player>[];
    for (final game in games) {
      for (final player in game.players ?? const <Player>[]) {
        players.add(player);
        final name = _normalizedPlayerName(player.name);
        if (name.isEmpty || player.fideId <= 0) continue;
        fideIdsByName.putIfAbsent(name, () => {}).add(player.fideId);
      }
    }
    for (final entry in fideIdsByName.entries) {
      if (entry.value.length == 1) {
        _fideIdByName[entry.key] = entry.value.single;
      }
    }
    for (final player in players) {
      final id = idFor(player);
      if (id == null) continue;
      final current = _dataById[id];
      _dataById[id] = current == null
          ? _ParticipantData.fromPlayer(id, player)
          : current.merge(player);
    }
  }

  final Map<String, int> _fideIdByName = {};
  final Map<String, _ParticipantData> _dataById = {};

  String? idFor(Player player) {
    final name = _normalizedPlayerName(player.name);
    if (name.isEmpty || _isPlaceholderParticipantName(name)) return null;
    final fideId = player.fideId > 0 ? player.fideId : _fideIdByName[name];
    return fideId == null ? 'name:$name' : 'fide:$fideId';
  }

  BracketParticipant? participantFor(Player player) {
    final id = idFor(player);
    return id == null ? null : _dataById[id]?.participant;
  }
}

class _ParticipantData {
  const _ParticipantData({
    required this.id,
    required this.name,
    required this.fideId,
    required this.federation,
    required this.title,
    required this.rating,
  });

  factory _ParticipantData.fromPlayer(String id, Player player) =>
      _ParticipantData(
        id: id,
        name: _titleFreeDisplayName(player.name),
        fideId: player.fideId > 0 ? player.fideId : null,
        federation: player.fed.trim().isEmpty ? null : player.fed.trim(),
        title: player.title.trim().isEmpty ? null : player.title.trim(),
        rating: player.rating > 0 ? player.rating : null,
      );

  final String id;
  final String name;
  final int? fideId;
  final String? federation;
  final String? title;
  final int? rating;

  _ParticipantData merge(Player player) => _ParticipantData(
    id: id,
    name: name.isNotEmpty ? name : _titleFreeDisplayName(player.name),
    fideId: fideId ?? (player.fideId > 0 ? player.fideId : null),
    federation:
        federation ?? (player.fed.trim().isEmpty ? null : player.fed.trim()),
    title: title ?? (player.title.trim().isEmpty ? null : player.title.trim()),
    rating: rating ?? (player.rating > 0 ? player.rating : null),
  );

  BracketParticipant get participant => BracketParticipant(
    id: id,
    name: name,
    fideId: fideId,
    federation: federation,
    title: title,
    rating: rating,
  );
}

String _normalizedPlayerName(String name) => _titleFreeDisplayName(
  name,
).toLowerCase().replaceAll('’', "'").replaceAll(RegExp(r'\s+'), ' ').trim();

bool _isPlaceholderParticipantName(String name) {
  final normalized = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9?]+'), ' ')
      .trim();
  return normalized == '?' ||
      normalized == 'tbd' ||
      normalized == 'tba' ||
      normalized == 'unknown' ||
      normalized == 'unknown player' ||
      normalized == 'to be determined' ||
      normalized.startsWith('winner of ') ||
      normalized.startsWith('loser of ');
}

String _titleFreeDisplayName(String name) => name
    .trim()
    .replaceFirst(
      RegExp(
        r'^(?:(?:GM|IM|FM|CM|WGM|WIM|WFM|WCM|NM|WNM)\.?\s+)+',
        caseSensitive: false,
      ),
      '',
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
