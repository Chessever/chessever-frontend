import 'package:chessever2/screens/head_to_head/head_to_head_event.dart'
    show pointsText;
import 'package:chessever2/screens/tour_detail/about/event_plan.dart'
    show playersSaid;
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/screens/tour_detail/about/knockout_story.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:intl/intl.dart';

const _numbers = [
  'no', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', //
  'nine', 'ten', 'eleven', 'twelve',
];

String countText(int n) => n < _numbers.length ? _numbers[n] : '$n';

String capital(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

String listText(List<String> names) => names.length < 2
    ? names.join()
    : '${names.take(names.length - 1).join(', ')} and ${names.last}';

/// "half a point", "one point", "1½ points".
String gapText(double points) => points == .5
    ? 'half a point'
    : points == 1
    ? 'one point'
    : '${pointsText(points)} points';

/// Dates in the reader's own time and clock.
class EventClock {
  const EventClock({required this.now, required this.day24});

  final DateTime now;
  final bool day24;

  static final DateFormat _time24Format = DateFormat('HH:mm');
  static final DateFormat _time12Format = DateFormat('h:mm a');
  static final DateFormat _fullDayFormat = DateFormat('EEEE, MMMM d');
  static final DateFormat _monthDayFormat = DateFormat('MMMM d');

  String time(DateTime at) =>
      (day24 ? _time24Format : _time12Format).format(at.toLocal());

  /// "Friday, October 9 at 7:00 PM".
  String dayAndTime(DateTime at) =>
      '${_fullDayFormat.format(at.toLocal())} at ${time(at)}';

  /// "in 3 days", "tomorrow at 11:00 AM", "today at 5:00 PM".
  String away(DateTime at) {
    final local = at.toLocal();
    final here = now.toLocal();
    final left = local.difference(here);
    if (left < const Duration(hours: 1)) {
      return left.isNegative ? 'any moment now' : 'in less than an hour';
    }
    final days = DateTime.utc(
      local.year,
      local.month,
      local.day,
    ).difference(DateTime.utc(here.year, here.month, here.day)).inDays;
    if (days == 0) return 'today at ${time(at)}';
    if (days == 1) return 'tomorrow at ${time(at)}';
    if (days < 14) return 'in $days days';
    return 'on ${_monthDayFormat.format(local)}';
  }
}

String meetsText(String? format) =>
    'Everyone meets everyone ${isDoubleFormat(format) ? 'twice' : 'once'}.';

/// How the event is played: "9 rounds.", "12 players, 11 rounds. Everyone
/// meets everyone once."
String shapeText({
  required EventSteps steps,
  required String? format,
  required bool knockout,
}) {
  final size = playersSaid(format);
  if (knockout) {
    return size == null
        ? 'A knockout, one winner.'
        : '$size places, one winner.';
  }
  final parts = [
    if (size != null) '$size players',
    if (steps.total > 0) '${steps.total} round${steps.total == 1 ? '' : 's'}',
  ];
  return [
    if (parts.isNotEmpty) '${parts.join(', ')}.',
    if (isRoundRobinFormat(format)) meetsText(format),
  ].join(' ');
}

/// The two lines over the race at [at].
(String, String) raceWords(
  EventRace race, {
  required double at,
  required bool over,
  required bool ranked,
  required bool qualifies,
  required String Function(EventRacer racer) nameOf,
  required Set<String> lovedKeys,
  required EventClock clock,
  DateTime? nextStart,
}) {
  final total = race.steps.total;
  // Two players play the games of one match.
  final match = race.racers.length == 2;
  final unit = match ? 'game' : 'round';
  final step = (at + .02).floor().clamp(0, race.last);
  final moving = at - step > .02;
  if (moving) {
    final next = step + 1;
    if (next > total) {
      final playoff = race.playoff;
      return playoff == null
          ? ('Playoff', 'The games for the title.')
          : (
              '${_named(race, playoff.a, nameOf)} v ${_named(race, playoff.b, nameOf)}',
              'The playoff for the title.',
            );
    }
    final left = total - next;
    return (
      '${capital(unit)} $next',
      left > 0
          ? '${capital(countText(left))} to go after this one.'
          : 'The last $unit.',
    );
  }
  if (race.byRound && step == 0) {
    return (
      '${race.racers.length} players, $total ${unit}s',
      'Press play to see the race.',
    );
  }

  final last = step == race.last;
  final leaders = race.leaders(step);
  final most = race.lead(step);
  final points = pointsText(most);
  final reached = race.byRound ? step : race.progress.done.clamp(0, total);
  final playing = last && race.progress.playing;
  final done = playing ? reached - (race.byRound ? 1 : 0) : reached;
  // During a round some have its result and some do not.
  final mixed =
      playing &&
      (!race.byRound ||
          race.racers.any(
            (racer) =>
                racer.rounds[step]?.any(
                  (round) => round.game.effectiveGameStatus.isFinished,
                ) ??
                false,
          ));
  final after = mixed
      ? 'so far'
      : done > 0
      ? 'after ${countText(done)} $unit${done == 1 ? '' : 's'}'
      : 'so far';

  if (over && last) {
    final winner = race.racers.first;
    final level = leaders.length;
    final playoff = race.playoff;
    final wins = qualifies ? 'finishes first' : 'wins';
    final outOf =
        race.halves &&
            total > 0 &&
            most <= total &&
            (winner.rounds.entries
                .where((entry) => entry.key <= total)
                .every((entry) => entry.value.length == 1))
        ? '$points out of $total'
        : '$points points';
    if (playoff?.winner case final key?) {
      final other = key == playoff!.a ? playoff.b : playoff.a;
      final champion = race[key] ?? winner;
      if (race.pointsAt(champion, total) == most) {
        return (
          '${nameOf(champion)} $wins',
          'Tied with ${_named(race, other, nameOf)} on $points, then won the '
              'playoff.',
        );
      }
    }
    if (level == 1) {
      final rest = race.racers.where((racer) => racer != winner);
      final second = rest.fold(
        0.0,
        (best, racer) => race.pointsAt(racer, step) > best
            ? race.pointsAt(racer, step)
            : best,
      );
      final chasing = [
        for (final racer in rest)
          if (race.pointsAt(racer, step) == second) racer,
      ];
      final behind = chasing.isEmpty
          ? ''
          : ', ${gapText(most - second)} ahead of '
                '${chasing.length == 1 ? nameOf(chasing.single) : '${countText(chasing.length)} players'}';
      return ('${nameOf(leaders.single)} $wins', '${capital(outOf)}$behind.');
    }
    if (ranked) {
      return ('${nameOf(winner)} $wins', '$outOf, first on tiebreak.');
    }
    return (
      level == 2
          ? '${listText([for (final racer in leaders) nameOf(racer)])} finish level'
          : '${capital(countText(level))} finish level',
      'They have $outOf.',
    );
  }

  if (race.hasPlayoffStep && step == total && leaders.length > 1) {
    return (
      '${leaders.length == 2 ? listText([for (final racer in leaders) nameOf(racer)]) : capital(countText(leaders.length))} tie on $points',
      'Nobody is ahead after the last $unit, so they play on for the title.',
    );
  }
  final title = most == 0
      ? 'The first $unit'
      : leaders.length == 1
      ? '${nameOf(leaders.single)} leads'
      : leaders.length == 2
      ? '${listText([for (final racer in leaders) nameOf(racer)])} lead'
      : '${capital(countText(leaders.length))} share the lead';
  final loved = [
    for (final racer in race.racers)
      if (lovedKeys.contains(racer.key) && !leaders.contains(racer)) racer,
  ].firstOrNull;
  final String gap;
  if (most == 0) {
    gap = '';
  } else if (loved != null) {
    gap =
        '${nameOf(loved)}, your favorite, is '
        '${gapText(most - race.pointsAt(loved, step))} behind.';
  } else if (leaders.length == 1) {
    final second = race.racers
        .where((racer) => racer != leaders.single)
        .fold(
          0.0,
          (best, racer) => race.pointsAt(racer, step) > best
              ? race.pointsAt(racer, step)
              : best,
        );
    gap = '${capital(gapText(most - second))} ahead $after.';
  } else {
    gap = 'They have $points $after.';
  }
  final now = playing && total > 0
      ? '${capital(unit)} ${race.progress.reached.clamp(1, total)}'
            // A match can end before all its games are played.
            '${match ? '' : ' of $total'} is being played.'
      : last && !over && nextStart != null
      ? '${capital(unit)} ${(done + 1).clamp(1, total)} starts ${clock.away(nextStart)}.'
      : '';
  return (
    title,
    // The gap first between rounds, the game being played first during one.
    (playing ? [now, gap] : [gap, now]).where((s) => s.isNotEmpty).join(' '),
  );
}

String _named(
  EventRace race,
  String key,
  String Function(EventRacer racer) nameOf,
) => switch (race[key]) {
  final racer? => nameOf(racer),
  null => key,
};

/// The two lines over a round of a broadcast that shows only some boards.
(String, String) boardsWords(
  EventBoards boards, {
  required double at,
  required bool over,
  required String Function(PlayerCard player) nameOf,
}) {
  final step = at.round().clamp(1, boards.last < 1 ? 1 : boards.last);
  final games = boards.games[step] ?? const [];
  final name = boards.steps.steps
      .where((s) => s.number == step)
      .firstOrNull
      ?.name;
  final round = name == null || name.isEmpty ? 'Round $step' : name;
  final open = games
      .where((game) => !game.effectiveGameStatus.isFinished)
      .length;
  final count = games.length;
  if (step == boards.last && boards.progress.playing) {
    return (
      '$round is being played',
      open == count && count > 1
          ? 'All ${countText(count)} boards shown here are still going. Tap one '
                'to watch.'
          : '${capital(countText(open))} of the ${countText(count)} boards '
                'shown here ${open == 1 ? 'is' : 'are'} still going. Tap one to '
                'watch.',
    );
  }
  if (over && step == boards.last) {
    if (boards.best() case (
      :final points,
      :final players,
    ) when players.length <= 3) {
      final names = listText([for (final player in players) nameOf(player)]);
      return names.length <= 17
          ? (
              '$names scored ${pointsText(points)}',
              'The best result on the boards shown here.',
            )
          : (
              '${capital(countText(players.length))} scored '
                  '${pointsText(points)}',
              '$names, the best result on the boards shown here.',
            );
    }
  }
  final draws = games
      .where((game) => game.effectiveGameStatus == GameStatus.draw)
      .length;
  return (
    count > 1 ? '$round, the top boards' : round,
    draws == 0
        ? 'No draws in ${countText(count)} game${count == 1 ? '' : 's'}. Tap one '
              'to open it.'
        : '${capital(countText(draws))} draw${draws == 1 ? '' : 's'} in '
              '${countText(count)} games. Tap one to open it.',
  );
}

/// The two lines over the knockout at [at].
(String, String) knockoutWords(
  KnockoutStory story, {
  required double at,
  required String Function(BracketParticipant player) nameOf,
  required bool Function(BracketParticipant player) isLoved,
}) {
  final stage = (at + 1e-6).floor().clamp(0, story.levels);
  if (at - stage > .001 && stage < story.levels) {
    final next = 1 << (story.levels - stage - 1);
    return (
      stage == story.levels - 1
          ? 'The final'
          : capital(stageInWords(story.labels[stage]).replaceFirst('the ', '')),
      'Game by game, until ${countText(next)} ${next == 1 ? 'is' : 'are'} left.',
    );
  }
  if (story.champion case final champion? when stage == story.levels) {
    final last = story.stages.last.single.duel;
    final rated = [
      for (final slot in story.stages.first) ...[
        ?slot.duel?.a,
        ?slot.duel?.b,
        ?slot.free,
      ],
    ].where((p) => (p.rating ?? 0) > (champion.rating ?? 0)).length;
    final beat = last == null
        ? ''
        : 'Beat ${nameOf(last.loser!)} ${pointsText(last.pointsOf(champion))}–'
              '${pointsText(last.pointsOf(last.loser!))} in the final.';
    return (
      '${nameOf(champion)} is the last one standing',
      (champion.rating ?? 0) > 0 && rated > 0
          ? '$beat ${capital(countText(rated))} of the last '
                '${1 << story.levels} were rated higher.'
          : beat,
    );
  }

  final now = stage == story.done;
  if (now && !story.over) {
    final label = story.labels[stage];
    final slots = story.stages[stage];
    final decided = story.decided(stage);
    if (story.playing || decided.isNotEmpty) {
      final live = [
        for (final slot in slots)
          if (slot.duel case final duel?
              when duel.started && duel.winner == null)
            duel,
      ];
      if (stage == story.levels - 1 && live.isNotEmpty) {
        return ('The final is being played', _scoreOf(live.single, nameOf));
      }
      final through = [for (final duel in decided) nameOf(duel.winner!)];
      final next = stage == story.levels - 2
          ? 'in the final'
          : 'through to the next round';
      final title = through.isEmpty
          ? '${capital(stageInWords(label).replaceFirst('the ', ''))}, '
                '${story.left(stage)} left'
          : through.length <= 2
          ? '${listText(through)} ${through.length == 1 ? 'is' : 'are'} $next'
          : '${capital(countText(through.length))} are $next';
      return (
        title,
        live.length == 1
            ? _scoreOf(live.single, nameOf)
            : live.isEmpty
            ? '${story.left(stage)} players are left.'
            : live.any((duel) => duel.match.isLive)
            ? '${capital(countText(live.length))} matches are still going.'
            : '${capital(countText(live.length))} matches are not decided yet.',
      );
    }
    if (stage == 0) {
      return (
        '${1 << story.levels} players, one winner',
        'Tap a player to see who they meet.',
      );
    }
  }
  if (stage == 0) {
    return (
      '${1 << story.levels} players',
      'One of them will be left. Press play to see who takes whose place.',
    );
  }

  final before = story.decided(stage - 1);
  final lost = [
    for (final duel in before)
      if (isLoved(duel.loser!)) duel,
  ].firstOrNull;
  final String line;
  if (lost != null) {
    line =
        '${nameOf(lost.loser!)}, your favorite, is out. Lost to '
        '${nameOf(lost.winner!)} '
        '${pointsText(lost.pointsOf(lost.loser!))}–'
        '${pointsText(lost.pointsOf(lost.winner!))}.';
  } else {
    KnockoutDuel? surprise;
    var most = 0;
    for (final duel in before) {
      final w = duel.winner!.rating ?? 0;
      final l = duel.loser!.rating ?? 0;
      if (w > 0 && l > 0 && l - w > most) {
        most = l - w;
        surprise = duel;
      }
    }
    line = surprise == null
        ? before.isEmpty
              ? ''
              : 'No surprises: the higher rated player won every match.'
        : 'The surprise: ${nameOf(surprise.winner!)}, rated '
              '${surprise.winner!.rating}, knocked out '
              '${nameOf(surprise.loser!)}, ${surprise.loser!.rating}.';
  }
  return ('${story.left(stage)} left', line);
}

String _scoreOf(
  KnockoutDuel duel,
  String Function(BracketParticipant player) nameOf,
) {
  final a = duel.match.participant1Score;
  final b = duel.match.participant2Score;
  if (a == b) {
    return '${nameOf(duel.a)} and ${nameOf(duel.b)} are level at '
        '${pointsText(a)}–${pointsText(b)}.';
  }
  final (front, back) = a > b ? (duel.a, duel.b) : (duel.b, duel.a);
  return '${nameOf(front)} leads ${nameOf(back)} '
      '${pointsText(a > b ? a : b)}–${pointsText(a > b ? b : a)}.';
}
