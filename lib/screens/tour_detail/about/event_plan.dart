import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/about/event_rules.dart';
import 'package:chessever2/screens/tour_detail/about/event_story.dart';
import 'package:chessever2/screens/tour_detail/about/event_words.dart';
import 'package:chessever2/screens/tour_detail/about/knockout_story.dart';
import 'package:chessever2/screens/tour_detail/bracket/utils/knockout_round_name.dart';

enum PlanState { done, now, next }

/// One stage of an event: "19 rounds", "Semifinals".
class PlanStage {
  const PlanStage({
    required this.name,
    this.text = '',
    this.state = PlanState.next,
    this.status = '',
  });

  PlanStage saying(String text) =>
      PlanStage(name: name, text: text, state: state, status: status);

  final String name;

  /// How it is played, in whole sentences.
  final String text;
  final PlanState state;

  /// "Round 13 now", "Game 2 now".
  final String status;
}

/// How an event is played, from its first stage to the title.
class EventPlan {
  const EventPlan({
    required this.stages,
    this.brief = '',
    this.level = '',
    this.clock = '',
    this.tourName = '',
    this.knockout = false,
  });

  final List<PlanStage> stages;

  /// The stage on now in a few words: "Swiss", "4 games a match".
  final String brief;

  /// What decides a match that is level, where the rounds show it.
  final String level;
  final String clock;

  /// The section this is the plan of.
  final String tourName;
  final bool knockout;

  /// Two players, one winner.
  bool get match => stages.length == 1 && stages.single.name == _oneMatch;

  bool get isEmpty => stages.isEmpty;

  /// The stage on now, else the next one, else the last.
  int get current {
    final now = stages.indexWhere((stage) => stage.state != PlanState.done);
    return now < 0 ? stages.length - 1 : now;
  }

  /// The three stages around [current].
  List<PlanStage> get around {
    if (stages.length <= 3) return stages;
    final from = (current - 1).clamp(0, stages.length - 3);
    return stages.sublist(from, from + 3);
  }

  /// "Swiss · 15 min + 10 sec a move", else what the current stage is, in the
  /// first words of [rules] where they are written.
  String line({String? rules}) {
    final said = [
      if (brief.isNotEmpty)
        brief
      else if (_firstSentence(rules) case final first? when first.length <= 34)
        first,
      if (clock.isNotEmpty && clock.length <= 30) clock,
    ];
    return said.isNotEmpty || isEmpty
        ? said.join(' · ')
        : _firstSentence(stages[current].text) ?? '';
  }

  /// The stages and what is left to say after them, with the rules [written]
  /// for the event. What decides a shared first place is said at the playoff,
  /// and how a match is won at the match, not a second time below.
  ({List<PlanStage> stages, List<EventRule> rules}) explained(String written) {
    final rules = rulesInPoints(
      written,
      tour: tourName,
      knockout: knockout,
      match: match,
      clock: clock,
    );
    final stages = [...this.stages];
    if (match) {
      final how = [
        for (final rule in rules)
          if (rule.topic == RuleTopic.games || rule.topic == RuleTopic.win)
            rule,
      ];
      if (how.isNotEmpty) {
        stages[0] = stages.first.saying(how.map((rule) => rule.text).join(' '));
        rules.removeWhere(how.contains);
      }
    }
    final playoff = stages.indexWhere((stage) => stage.name == _playoff);
    final tie = rules.indexWhere((rule) => rule.topic == RuleTopic.level);
    if (playoff >= 0 && tie >= 0) {
      stages[playoff] = stages[playoff].saying(rules.removeAt(tie).text);
    } else if (tie < 0 && level.isNotEmpty) {
      rules.insert(0, EventRule(RuleTopic.level, 'If a match is level', level));
    }
    return (stages: stages, rules: rules);
  }

  /// "19 rounds, semifinals, final", for the facts of the event.
  String get summary =>
      capital(stages.map((stage) => stage.name.toLowerCase()).join(', '));
}

/// The plan of [tour].
///
/// [before] are the sections that lead to it (the 19 rounds of a knockout of
/// four), [later] the ones it leads to. [games] counts the games of its
/// knockout matches.
EventPlan planOf({
  required Tour tour,
  required EventSteps steps,
  required EventProgress progress,
  required int players,
  required bool over,
  required DateTime now,
  required bool knockout,
  KnockoutStory? story,
  List<Tour> before = const [],
  List<Tour> later = const [],
  StageGames games = const StageGames.unknown(),
}) {
  final clock = clockInWords(tour.info.tc);
  if (!knockout) {
    final unit = players == 2 ? 'Game' : 'Round';
    final own = _roundsStage(
      format: tour.info.format,
      rounds: steps.total,
      players: players,
      goOn: _placesIn(later, players),
      last: later.isEmpty,
      state: over
          ? PlanState.done
          : progress.reached > 0
          ? PlanState.now
          : PlanState.next,
      status: over || progress.reached == 0
          ? ''
          : progress.playing
          ? progress.reached > steps.total
                ? 'Playoff now'
                : '$unit ${progress.reached} now'
          : progress.done < steps.total
          ? '$unit ${progress.done + 1} is next'
          : '',
    );
    return EventPlan(
      stages: [
        ?own,
        if (steps.hasPlayoff && later.isEmpty)
          PlanStage(
            name: _playoff,
            text: progress.reached > steps.total
                ? 'First place was shared.'
                : 'Only if first place is shared.',
            state: over
                ? PlanState.done
                : progress.reached > steps.total
                ? PlanState.now
                : PlanState.next,
          ),
        ..._stagesAhead(later, players, now: now),
      ],
      brief: _systemOf(tour.info.format),
      clock: clock,
      tourName: tour.name,
    );
  }

  final stages = <PlanStage>[
    if (before.length == 1)
      ?_roundsStage(
        format: before.single.info.format,
        rounds: roundsSaid(before.single.info.format) ?? 0,
        players: before.single.players.length,
        goOn: story == null ? 0 : story.stages.first.length * 2,
        last: false,
        state: PlanState.done,
      )
    else if (before.length > 1)
      PlanStage(
        name: 'Groups',
        text: '${capital(countText(before.length))} groups.',
        state: PlanState.done,
      ),
  ];
  var brief = '';
  if (story != null) {
    // Before the first game the draw can already name later opponents.
    final done = progress.reached == 0 ? 0 : story.done;
    final size = playersSaid(tour.info.format) ?? 0;
    if (before.isEmpty && size > story.stages.first.length * 2) {
      stages.add(
        PlanStage(
          name: '$size players',
          text: 'Whoever loses a match is out.',
          state: PlanState.done,
        ),
      );
    }
    for (final (i, slots) in story.stages.indexed) {
      final count = games.sure(story, i);
      final title = slots.length == 1;
      final on = i == done && progress.reached > 0;
      stages.add(
        PlanStage(
          name: title ? 'Final' : story.labels[i],
          text: [
            if (!title) '${capital(countText(slots.length * 2))} players.',
            if (count > 0)
              '${capital(_gamesText(count, title: title, words: true))}.',
          ].join(' '),
          state: i < done
              ? PlanState.done
              : on
              ? PlanState.now
              : PlanState.next,
          status: on && story.playing ? _gameOn(slots) : '',
        ),
      );
      if (i == done || i == story.levels - 1 && done == story.levels) {
        brief = count > 0 ? _gamesText(count, title: title) : 'Knockout';
      }
    }
  } else {
    stages.add(
      PlanStage(
        name: 'Knockout',
        text: 'Whoever loses a match is out.',
        state: over ? PlanState.done : PlanState.now,
      ),
    );
    brief = 'Knockout';
  }
  return EventPlan(
    stages: stages,
    brief: brief,
    level: games.tiebreaks ? 'A tiebreak decides it.' : '',
    clock: clock,
    tourName: tour.name,
    knockout: true,
  );
}

String _gamesText(int games, {required bool title, bool words = false}) {
  final count = games == 1
      ? 'One game'
      : '${words ? countText(games) : games} games';
  return title ? count : '$count a match';
}

/// "Game 2 now" where every match still going is at the same game.
String _gameOn(List<KnockoutSlot> slots) {
  final at = {
    for (final slot in slots)
      if (slot.duel case final duel?
          when duel.match.isLive && duel.winner == null)
        duel.results.length + 1,
  };
  return at.length == 1 ? 'Game ${at.single} now' : 'Now';
}

/// The rounds everyone plays; null when nothing says how many.
PlanStage? _roundsStage({
  required String? format,
  required int rounds,
  required int players,
  required int goOn,
  required bool last,
  required PlanState state,
  String status = '',
}) {
  // The players tell a match, where they are known: "Match Play" is for 16,
  // and one for the world title was called by the names of the two.
  final match = players > 0
      ? players == 2
      : RegExp(
          r'^\s*(\d+-player )?match\b',
          caseSensitive: false,
        ).hasMatch(format ?? '');
  if (rounds <= 0 && !match) return null;
  final count = players > 0 ? players : playersSaid(format) ?? 0;
  return PlanStage(
    name: match ? _oneMatch : '$rounds round${rounds == 1 ? '' : 's'}',
    text: [
      if (match) 'Two players, one winner.',
      if (match && rounds > 1) '$rounds games.',
      if (!match && count > 2) '$count players.',
      if (isRoundRobinFormat(format))
        meetsText(format)
      else if (_swiss.hasMatch(format ?? ''))
        'Everyone plays every round, each time against somebody with about '
            'the same score.',
      if (goOn > 0)
        'The best ${countText(goOn)} go on.'
      else if (last && !match)
        'Most points wins.',
    ].join(' '),
    state: state,
    status: status,
  );
}

const _oneMatch = 'One match';
const _playoff = 'Playoff';

String? _firstSentence(String? text) =>
    RegExp(r'^[^.\n]+').firstMatch(text ?? '')?.group(0)?.trim();

final _swiss = RegExp('swiss', caseSensitive: false);

String _systemOf(String? format) => isRoundRobinFormat(format)
    ? 'Round robin'
    : _swiss.hasMatch(format ?? '')
    ? 'Swiss'
    : '';

/// How many go on to [later]: the field of a plain knockout.
int _placesIn(List<Tour> later, int players) {
  if (later.length != 1) return 0;
  final size =
      playersSaid(later.single.info.format) ?? later.single.players.length;
  return size > 1 && size <= 16 && size & (size - 1) == 0 && size < players
      ? size
      : 0;
}

List<PlanStage> _stagesAhead(
  List<Tour> later,
  int players, {
  required DateTime now,
}) {
  if (later.isEmpty) return const [];
  final ends = [for (final tour in later) ?tour.dates.lastOrNull];
  final state = ends.isNotEmpty && ends.every((end) => end.isBefore(now))
      ? PlanState.done
      : PlanState.next;
  final places = _placesIn(later, players);
  return [
    if (places == 0) PlanStage(name: 'Knockout', state: state),
    if (places == 16) PlanStage(name: 'Round of 16', state: state),
    if (places >= 8)
      PlanStage(name: 'Quarterfinals', text: 'Eight players.', state: state),
    if (places >= 4)
      PlanStage(name: 'Semifinals', text: 'Four players.', state: state),
    if (places > 0)
      PlanStage(name: 'Final', text: 'For the title.', state: state),
  ];
}

/// "206" of "206-player knockout".
int? playersSaid(String? format) => int.tryParse(
  RegExp(
        r'(\d+)\s*-?\s*players?\b',
        caseSensitive: false,
      ).firstMatch(format ?? '')?.group(1) ??
      '',
);

/// The clock as a reader says it: "3 min + 2 sec a move" for "3+2", "90 min
/// for 40 moves" for "90 min / 40 moves".
String clockInWords(String? tc) {
  final text = (tc ?? '').trim();
  final short = RegExp(r'^(\d+)\s*\+\s*(\d+)$').firstMatch(text);
  if (short != null) return '${short[1]} min + ${short[2]} sec a move';
  return text
      .replaceAllMapped(
        RegExp(r'(\d+) min\s*/\s*(\d+) moves'),
        (m) => '${m[1]} min for ${m[2]} moves',
      )
      .replaceAll(RegExp(r'\s*/\s*move\b'), ' a move')
      .replaceAll(RegExp(r'\s*\|\s*'), '\n');
}

/// The games of each knockout stage, counted from the published rounds.
class StageGames {
  const StageGames.unknown()
    : _games = const {},
      _open = const {},
      tiebreaks = false;

  StageGames._(this._games, this._open, this.tiebreaks);

  factory StageGames.of(
    Map<String, List<Round>> rounds, {
    required Map<String, String> tourNames,
    required DateTime now,
  }) {
    final games = <String, int>{};
    final open = <String>{};
    var tiebreaks = false;
    for (final MapEntry(key: tour, value: list) in rounds.entries) {
      // A stage can be a section of its own: "World Cup | Semifinals".
      final section = _stageKey((tourNames[tour] ?? '').split('|').last);
      for (final round in list) {
        final name = parseKnockoutRoundName(round.name, slug: round.slug);
        final stage = name.stage?.key ?? section;
        if (name.legKind == KnockoutLegKind.tiebreak ||
            name.legKind == KnockoutLegKind.decider) {
          tiebreaks = true;
        }
        if (stage == null || name.legKind != KnockoutLegKind.game) continue;
        final number = name.legIndex ?? 0;
        if (number > (games[stage] ?? 0)) games[stage] = number;
        final at = round.startsAt;
        if (at == null || at.isAfter(now)) open.add(stage);
      }
    }
    return StageGames._(games, open, tiebreaks);
  }

  final Map<String, int> _games;

  /// Stages with a numbered game still to come.
  final Set<String> _open;

  /// Whether some match went to a tiebreak, or can.
  final bool tiebreaks;

  /// The games a match of [label] has, 0 where that is not certain: the
  /// rounds of a stage can be published one by one. It is where one of them
  /// is still to come, or where another stage has as many.
  int inStage(String label) {
    final key = _stageKey(label);
    final count = _games[key] ?? 0;
    return count > 0 &&
            (_open.contains(key) ||
                _games.entries.any(
                  (other) => other.key != key && other.value == count,
                ))
        ? count
        : 0;
  }

  /// As [inStage]; a stage that is over also says it itself.
  int sure(KnockoutStory story, int stage) => stage < story.done
      ? _games[_stageKey(story.labels[stage])] ?? 0
      : inStage(story.labels[stage]);

  static String? _stageKey(String label) =>
      parseKnockoutRoundName(label).stage?.key;
}
