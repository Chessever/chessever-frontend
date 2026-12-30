import 'package:chessever2/screens/head_to_head/head_to_head_event.dart'
    show eventPlayerKey;
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';

PlayerCard cardOfParticipant(BracketParticipant player) => PlayerCard(
  name: player.name,
  federation: player.federation ?? '',
  title: player.title ?? '',
  rating: player.rating ?? 0,
  countryCode: player.federation ?? '',
  team: null,
  fideId: player.fideId,
);

/// One match on the ground two players share.
class KnockoutDuel {
  /// [games] is how many games the match has, 0 where that is not known.
  KnockoutDuel(this.match, {int games = 0})
    : a = match.participant1,
      b = match.participant2,
      results = _results(match) {
    winner = match.winner ?? _outOfReach(games);
  }

  final KnockoutMatch match;
  final BracketParticipant a;
  final BracketParticipant b;

  /// Points of [a] in every finished game, first game first.
  final List<double> results;

  /// Who went on. The bracket names a finalist the winner only the day after,
  /// in case another game is still to be published; nobody has to wait for
  /// that once the other cannot catch up.
  late final BracketParticipant? winner;
  BracketParticipant? get loser => winner == null
      ? null
      : winner == a
      ? b
      : a;
  bool get started => results.isNotEmpty || match.isLive;

  double pointsOf(BracketParticipant player) =>
      player == a ? match.participant1Score : match.participant2Score;

  /// The player with more than half of [games], where every game is worth one
  /// point.
  BracketParticipant? _outOfReach(int games) {
    final (one, two) = (match.participant1Score, match.participant2Score);
    if (games == 0 || one + two != results.length) return null;
    return one > games / 2
        ? a
        : two > games / 2
        ? b
        : null;
  }

  static List<double> _results(KnockoutMatch match) {
    final games = <GamesTourModel>[];
    for (final row in match.games) {
      try {
        games.add(GamesTourModel.fromGameIndex(row));
      } catch (_) {
        // A game without its two players yet.
      }
    }
    final a = eventPlayerKey(cardOfParticipant(match.participant1));
    return [
      for (final game
          in KnockoutMatchDetector.orderMatchPlayGamesChronologically(games))
        ?switch (game.effectiveGameStatus) {
          GameStatus.draw => .5,
          GameStatus.whiteWins =>
            eventPlayerKey(game.whitePlayer) == a ? 1.0 : 0.0,
          GameStatus.blackWins =>
            eventPlayerKey(game.whitePlayer) == a ? 0.0 : 1.0,
          _ => null,
        },
    ];
  }
}

/// A place in the draw: the match played there, or the player who came
/// through without one.
class KnockoutSlot {
  const KnockoutSlot({this.duel, this.free});

  final KnockoutDuel? duel;
  final BracketParticipant? free;

  BracketParticipant? get through => duel?.winner ?? free;
}

/// A knockout as ground cut in half again and again: one piece for every
/// player still in, and the winner of a match takes both.
class KnockoutStory {
  KnockoutStory._({
    required this.stages,
    required this.labels,
    required this.done,
  });

  /// Null when the event has no single tree to draw.
  ///
  /// [gamesIn] says how many games a match of a stage has, by its label.
  static KnockoutStory? of(
    KnockoutBracket bracket, {
    int Function(String label)? gamesIn,
  }) {
    if (bracket.isStageList || bracket.isEmpty) return null;
    final stages = [
      for (final stage in bracket.stages)
        if (stage.matches.isNotEmpty &&
            !stage.key.contains('third-place') &&
            !stage.label.toLowerCase().contains('third place') &&
            !stage.matches.every((match) => match.feedsLosers))
          stage,
    ];
    // Stages nobody is in yet are drawn as empty ground anyway.
    while (stages.isNotEmpty &&
        stages.last.matches.every(
          (match) => !_known(match.participant1) && !_known(match.participant2),
        )) {
      stages.removeLast();
    }
    if (stages.isEmpty) return null;

    KnockoutDuel duelOf(KnockoutMatch match, String stage) =>
        KnockoutDuel(match, games: gamesIn?.call(stage) ?? 0);
    final last = [
      for (final match in stages.last.matches)
        duelOf(match, stages.last.label),
    ];
    if (!_isPowerOfTwo(last.length)) return null;
    final slots = <List<KnockoutSlot>>[
      [for (final duel in last) KnockoutSlot(duel: duel)],
    ];
    var first = stages.length - 1;
    while (first > 0 && slots.first.length < 16) {
      final byPlayer = <String, KnockoutDuel>{};
      final byMatch = <String, KnockoutDuel>{};
      for (final match in stages[first - 1].matches) {
        final duel = duelOf(match, stages[first - 1].label);
        byMatch[match.key] = duel;
        byPlayer[duel.a.id] = duel;
        byPlayer[duel.b.id] = duel;
      }
      final row = <KnockoutSlot>[];
      final used = <String>{};
      for (final slot in slots.first) {
        final feeders = slot.duel?.match.feederMatchKeys ?? const <String>[];
        for (final (side, player) in [slot.duel?.a, slot.duel?.b].indexed) {
          final duel = player != null && _known(player)
              ? byPlayer[player.id]
              : side < feeders.length
              ? byMatch[feeders[side]]
              : null;
          if (duel != null && used.add(duel.match.key)) {
            row.add(KnockoutSlot(duel: duel));
          } else {
            row.add(
              KnockoutSlot(
                free: player != null && _known(player) ? player : null,
              ),
            );
          }
        }
      }
      // Every match of the stage has its place, or this is no plain tree.
      if (used.length != byMatch.length) {
        // The last pairings can be out for some matches only: the others take
        // the empty places in their own order.
        final left = [
          for (final duel in byMatch.values)
            if (!used.contains(duel.match.key)) duel,
        ];
        final empty = [
          for (final (i, slot) in row.indexed)
            if (slot.duel == null && slot.free == null) i,
        ];
        if (left.length > empty.length) break;
        for (final (i, duel) in left.indexed) {
          row[empty[i]] = KnockoutSlot(duel: duel);
        }
      }
      if (row.where((slot) => slot.duel != null).length * 2 < row.length) break;
      slots.insert(0, row);
      first--;
    }
    if (slots.first.length > 16) return null;

    // Stages that are not published yet: the ground they will be played on.
    final labels = [for (final stage in stages.sublist(first)) stage.label];
    while (slots.last.length > 1) {
      slots.add(List.filled(slots.last.length ~/ 2, const KnockoutSlot()));
      labels.add(_stageName(slots.last.length));
    }
    var done = 0;
    while (done < slots.length &&
        slots[done].every((slot) => slot.through != null)) {
      done++;
    }
    return KnockoutStory._(stages: slots, labels: labels, done: done);
  }

  /// First stage first; every stage has half the places of the one before.
  final List<List<KnockoutSlot>> stages;
  final List<String> labels;

  /// Stages every match of which is decided.
  final int done;

  int get levels => stages.length;
  bool get started =>
      stages.any((stage) => stage.any((slot) => slot.duel?.started ?? false));
  bool get over => done == levels;
  BracketParticipant? get champion => over ? stages.last.single.through : null;

  bool get playing =>
      !over &&
      stages[done].any((slot) {
        final duel = slot.duel;
        return duel != null && duel.started && duel.winner == null;
      });

  /// Who stands on piece [index] once [stage] stages are over.
  BracketParticipant? holder(int stage, int index) {
    if (stage == levels) return champion;
    final slot = stages[stage][index ~/ 2];
    if (slot.duel case final duel?) {
      final player = index.isEven ? duel.a : duel.b;
      if (_known(player)) return player;
    }
    if (slot.free != null) return slot.free;
    return stage == 0 ? null : stages[stage - 1][index].through;
  }

  /// Players still in after [stage] stages, the matches already decided in
  /// the next one counted.
  int left(int stage) {
    final all = 1 << (levels - stage);
    if (stage != done || over) return all;
    return all -
        stages[stage].where((slot) => slot.duel?.winner != null).length;
  }

  /// The duels of [stage] that are decided, in the order of the draw.
  List<KnockoutDuel> decided(int stage) => [
    for (final slot in stages[stage])
      if (slot.duel case final duel? when duel.winner != null) duel,
  ];

  /// The match [player] won in [stage], if there was one.
  KnockoutDuel? wonBy(BracketParticipant player, int stage) => stage < 0
      ? null
      : stages[stage]
            .map((slot) => slot.duel)
            .nonNulls
            .where((duel) => duel.winner == player)
            .firstOrNull;

  static bool _known(BracketParticipant player) =>
      player.name.trim().isNotEmpty &&
      player.name.trim().toUpperCase() != 'TBD' &&
      player.name.trim() != '?';

  static bool _isPowerOfTwo(int n) => n > 0 && n <= 16 && n & (n - 1) == 0;

  static String _stageName(int matches) => switch (matches) {
    1 => 'Final',
    2 => 'Semifinals',
    4 => 'Quarterfinals',
    _ => 'Round of ${matches * 2}',
  };
}

/// "the semifinals", "round 5".
String stageInWords(String label) {
  final low = label.trim().toLowerCase();
  if (low == 'finals' || low == 'final') return 'the final';
  return RegExp(r'^round \d+$').hasMatch(low) ? low : 'the $low';
}
