import 'dart:math' as math;

import 'package:chessever2/repository/supabase/tour/published_tiebreak.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show StoryPlayer;
import 'package:chessever2/screens/standings/performance/performance_event.dart'
    show performanceScore;
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:flutter/foundation.dart';

/// An event's table told as steps: one for every score, the best on top. What
/// the Standings tab draws and what its pictures are made from. No widgets
/// here.

/// One player on a step.
@immutable
class StandingsStepRow {
  const StandingsStepRow({
    required this.player,
    required this.place,
    required this.points,
    required this.name,
    this.tiebreak,
  });

  final PlayerStandingModel player;
  final int place;

  /// Null for a player the table has no score for.
  final double? points;

  /// "Niemann", and "V Pranav" where the event has two of them.
  final String name;

  /// The value of the table's one shown tiebreak ([StandingsSteps.tiebreak]),
  /// where it orders the players of the step.
  final String? tiebreak;

  /// The player's country as an ISO2 code, empty when unknown.
  String get country =>
      CountryUtils.toIso2Code(player.countryCode).toUpperCase();
}

/// Everybody with the same score.
@immutable
class StandingsStep {
  const StandingsStep({
    required this.index,
    required this.points,
    required this.rows,
  });

  /// 0 for the best score.
  final int index;
  final double? points;
  final List<StandingsStepRow> rows;
}

@immutable
class StandingsSteps {
  const StandingsSteps._({
    required this.rows,
    required this.steps,
    required this.hasPodium,
    required this.hasTiebreaks,
    required this.tiebreak,
  });

  /// First place first.
  final List<StandingsStepRow> rows;
  final List<StandingsStep> steps;

  /// The first three stand out from the rest: not after a round or two, when
  /// half of the field is level.
  final bool hasPodium;
  final bool hasTiebreaks;

  /// What the rows' number is: "Buchholz Cut 1". Null when none is shown.
  final String? tiebreak;

  /// More than this many players do not fit on a screen or two: the steps
  /// under the first twenty places start folded.
  static const _allOpen = 24;
  bool get folds => rows.length > _allOpen;

  /// The steps of [players], or null for a table that is not told by its
  /// scores: nobody has a point yet, too few players, or places that do not
  /// follow from the points (a knockout, two groups in one list).
  static StandingsSteps? of(
    List<PlayerStandingModel> players, {
    bool over = false,
  }) {
    if (players.length < 3) return null;
    double pointsOf(PlayerStandingModel player) =>
        performanceScore(player.matchScore).$1 ?? -1;
    if (!players.any((player) => pointsOf(player) > 0)) return null;

    // A few late entries may hold more points than the players placed before
    // them, for as long as the official table does not count them: they stand
    // on their own step with the place they have. Any more of them, or one
    // near the top, and the places say something else than the points.
    var least = double.infinity;
    final out = <int>[];
    for (final (index, player) in players.indexed) {
      final points = pointsOf(player);
      if (points > least + .001) out.add(index);
      least = math.min(least, points);
    }
    if (out.isNotEmpty &&
        (out.first < 10 || out.length > players.length * .1)) {
      return null;
    }
    final table = out.isEmpty
        ? players
        : [
            for (final (_, player)
                in players.indexed.toList()..sort((a, b) {
                  final by = pointsOf(b.$2).compareTo(pointsOf(a.$2));
                  return by != 0 ? by : a.$1.compareTo(b.$1);
                }))
              player,
          ];
    final scores = [
      for (final player in table) performanceScore(player.matchScore),
    ];

    final names = _shortNames(table);
    final steps = <StandingsStep>[];
    final rows = <StandingsStepRow>[];
    final settling = _settling(table, scores);
    final shown = settling.shown;
    for (var from = 0; from < table.length;) {
      final points = scores[from].$1;
      var to = from + 1;
      while (to < table.length && scores[to].$1 == points) {
        to++;
      }
      final says = shown != null && settling.byStep[steps.length] == shown;
      final step = [
        for (var i = from; i < to; i++)
          StandingsStepRow(
            player: table[i],
            place: table[i].overallRank ?? players.indexOf(table[i]) + 1,
            points: points,
            name: names[i],
            tiebreak: says ? table[i].tiebreaks[shown].formattedPoints : null,
          ),
      ];
      steps.add(StandingsStep(index: steps.length, points: points, rows: step));
      rows.addAll(step);
      from = to;
    }

    final third = scores[2];
    final level = rows.where((r) => (r.points ?? -1) >= (third.$1 ?? 0)).length;
    return StandingsSteps._(
      rows: rows,
      steps: steps,
      hasPodium:
          rows.length > 3 &&
          (third.$1 ?? 0) > 0 &&
          (over || level <= 8 && (third.$2 ?? 3) >= 3),
      hasTiebreaks: settling.byStep.isNotEmpty,
      tiebreak: shown == null
          ? null
          : tiebreakName(table.first.tiebreaks[shown]),
    );
  }

  /// The surname, with an initial or the whole first name where the event has
  /// it more than once.
  static List<String> _shortNames(List<PlayerStandingModel> table) {
    final people = [
      for (final player in table)
        StoryPlayer(
          fideId: player.fideId,
          name: player.name,
          federation: player.countryCode,
        ),
    ];
    String initialed(StoryPlayer p) => p.first.isEmpty
        ? p.last
        // "V Pranav": two letters are an initial already.
        : p.first.length < 3
        ? '${p.first} ${p.last}'
        : '${String.fromCharCode(p.first.runes.first)}. ${p.last}';
    Map<String, int> count(String Function(StoryPlayer) of) {
      final counts = <String, int>{};
      for (final person in people) {
        counts.update(of(person), (n) => n + 1, ifAbsent: () => 1);
      }
      return counts;
    }

    final surnames = count((p) => p.last);
    final shorts = count(initialed);
    return [
      for (final person in people)
        if (surnames[person.last] == 1)
          person.last
        else if (shorts[initialed(person)] == 1)
          initialed(person)
        else
          person.fullName,
    ];
  }

  /// By step the tiebreak that ordered its players, and the one the table
  /// shows: that of most players, if it has a name anybody knows. One number
  /// without a name, or two kinds of it in one column, say nothing.
  static ({Map<int, int> byStep, int? shown}) _settling(
    List<PlayerStandingModel> table,
    List<(double?, int?)> scores,
  ) {
    final byStep = <int, int>{};
    final players = <int, int>{};
    for (var from = 0, step = 0; from < table.length; step++) {
      var to = from + 1;
      while (to < table.length && scores[to].$1 == scores[from].$1) {
        to++;
      }
      if (_settledBy(table.sublist(from, to)) case final tie?) {
        byStep[step] = tie;
        players.update(tie, (n) => n + to - from, ifAbsent: () => to - from);
      }
      from = to;
    }
    int? shown;
    for (final MapEntry(key: tie, value: count) in players.entries) {
      if (tiebreakName(table.first.tiebreaks.elementAtOrNull(tie)) == null) {
        continue;
      }
      if (shown == null || count > players[shown]!) shown = tie;
    }
    return (byStep: byStep, shown: shown);
  }

  /// The first tiebreak that tells the players of a step apart. One that says
  /// nothing here (all equal), or that the order does not follow (a playoff
  /// settled it), is passed over.
  static int? _settledBy(List<PlayerStandingModel> step) {
    if (step.length < 2) return null;
    final many = step.map((player) => player.tiebreaks.length).reduce(math.min);
    num value(int row, int tie) => step[row].tiebreaks[tie].points;
    for (var tie = 0; tie < many; tie++) {
      var differs = false, falls = true;
      for (var row = 1; row < step.length; row++) {
        differs = differs || value(row, tie) != value(row - 1, tie);
        falls = falls && value(row, tie) <= value(row - 1, tie);
      }
      if (differs && falls) return tie;
    }
    return null;
  }
}

/// A published tiebreak in words a reader knows, or null. The sources write
/// "Buchholz Tie-Break Variable (2026) (Gamepoints, Cut1)" and "BH-C1".
String? tiebreakName(PublishedTiebreak? tiebreak) {
  if (tiebreak == null) return null;
  final words = tiebreak.description.toLowerCase();
  final code = (tiebreak.extendedCode ?? '').toUpperCase();
  bool says(String word, String short) =>
      words.contains(word) ||
      code.startsWith(short) ||
      words.toUpperCase().startsWith(short);
  final cut = RegExp(
    r'(?:cut[ -]?|/c|-c|bhc)(\d)',
  ).firstMatch('$words ${code.toLowerCase()}');
  if (says('sonneborn', 'SB')) return 'Sonneborn-Berger';
  if (says('buchholz', 'BH')) {
    return words.contains('median')
        ? 'Median Buchholz'
        : cut == null
        ? 'Buchholz'
        : 'Buchholz Cut ${cut[1]}';
  }
  if (says('direct encounter', 'DE')) return 'Direct encounter';
  if (says('progressive', 'PS')) return 'Progressive score';
  if (says('rating of opponents', 'ARO')) return 'Opponents’ average rating';
  if (says('won with black', 'BWG') || words.contains('wins with black')) {
    return 'Wins with Black';
  }
  if (says('played with black', 'BPG')) return 'Games with Black';
  if (says('number of wins', 'WIN') || code == 'WON') return 'Wins';
  return null;
}
