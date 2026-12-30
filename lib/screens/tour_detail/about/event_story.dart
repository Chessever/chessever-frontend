import 'dart:math' as math;

import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/playoff_round.dart';

/// Where an event stands.
enum EventMoment {
  /// Nobody knows yet who plays.
  soon,

  /// The players are known, no game has begun.
  before,
  live,
  after,
}

/// One round of the event: a stop on the slider.
class EventStep {
  const EventStep({
    required this.number,
    required this.name,
    this.startsAt,
    this.playoff = false,
  });

  /// 1 for the first round; the playoff comes after the last.
  final int number;
  final String name;
  final DateTime? startsAt;
  final bool playoff;

  /// "round 7", "the playoff".
  String get inWords => playoff ? 'the playoff' : 'round $number';
}

final _numbered = RegExp(r'\bround[-_\s]*(\d+)\b', caseSensitive: false);
final _formatRounds = RegExp(
  '(\\d+|${_words.join('|')})\\s*-?\\s*rounds?\\b(?!\\s*-?\\s*robin)'
  '|rounds?\\s*[:=]?\\s*(\\d+)\\b',
  caseSensitive: false,
);
const _words = [
  'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', //
  'ten', 'eleven', 'twelve', 'thirteen',
];

int? _roundsIn(String? format) {
  final said = _formatRounds.firstMatch(format ?? '');
  final text = (said?.group(1) ?? said?.group(2) ?? '').toLowerCase();
  final word = _words.indexOf(text);
  return word < 0 ? int.tryParse(text) : word + 1;
}

/// The rounds a format names: 9 for "9-round Swiss".
int? roundsSaid(String? format) => _roundsIn(format);

final _roundRobin = RegExp(
  r'round\s*-?\s*robin|rond-?robin|berger|scheveningen',
  caseSensitive: false,
);
final _twice = RegExp(r'double|2x', caseSensitive: false);

/// The rounds of an event in the order they are played, and which one every
/// round id belongs to. Several rounds of the feed can be one round of the
/// event ("Round 3, Game 2").
class EventSteps {
  EventSteps._(this.steps, this._byRoundId, this.total);

  factory EventSteps.of({
    required List<Round> rounds,
    required List<GamesTourModel> games,
    String? format,
    int players = 0,
  }) => _buildEventSteps(
    known: {
      for (final round in rounds)
        round.id: (slug: round.slug, name: round.name, at: round.startsAt),
    },
    games: [
      for (final game in games)
        (roundId: game.roundId, roundSlug: game.roundSlug),
    ],
    format: format,
    players: players,
  );

  /// Lightweight variant for callers that already hold raw round start times
  /// and game rows, avoiding full `GamesTourModel` parsing.
  factory EventSteps.ofRawRounds({
    required Map<String, DateTime?> roundStarts,
    required Iterable<({String roundId, String? roundSlug})> games,
    String? format,
    int players = 0,
  }) => _buildEventSteps(
    known: {
      for (final entry in roundStarts.entries)
        entry.key: (slug: '', name: '', at: entry.value),
    },
    games: games,
    format: format,
    players: players,
  );

  static EventSteps _buildEventSteps({
    required Map<String, ({String slug, String name, DateTime? at})> known,
    required Iterable<({String roundId, String? roundSlug})> games,
    String? format,
    int players = 0,
  }) {
    final map = Map<String, ({String slug, String name, DateTime? at})>.of(
      known,
    );
    for (final game in games) {
      final existing = map[game.roundId];
      if (existing == null) {
        map[game.roundId] = (
          slug: game.roundSlug ?? '',
          name: KnockoutMatchDetector.formatRoundSlug(game.roundSlug),
          at: null,
        );
      } else if (existing.slug.isEmpty && existing.name.isEmpty) {
        map[game.roundId] = (
          slug: game.roundSlug ?? '',
          name: KnockoutMatchDetector.formatRoundSlug(game.roundSlug),
          at: existing.at,
        );
      }
    }
    int? numberOf(({String slug, String name, DateTime? at}) round) =>
        int.tryParse(
          (_numbered.firstMatch(round.slug) ?? _numbered.firstMatch(round.name))
                  ?.group(1) ??
              '',
        );
    final playoffs = <String>[];
    final regular = <String>[];
    for (final MapEntry(key: id, value: round) in map.entries) {
      (numberOf(round) == null &&
                  (isPlayoffRound(round.slug) || isPlayoffRound(round.name))
              ? playoffs
              : regular)
          .add(id);
    }
    int byStart(String a, String b) {
      final x = map[a]!, y = map[b]!;
      if (x.at != null && y.at != null) return x.at!.compareTo(y.at!);
      if (x.at != null) return -1;
      if (y.at != null) return 1;
      return x.slug.compareTo(y.slug);
    }

    final byRoundId = <String, int>{};
    final starts = <int, DateTime?>{};
    final names = <int, String>{};
    final allNumbered = regular.every((id) => numberOf(map[id]!) != null);
    if (!allNumbered) regular.sort(byStart);
    for (final (index, id) in regular.indexed) {
      final round = map[id]!;
      final number = allNumbered ? numberOf(round)! : index + 1;
      if (number < 1 || number > 60) continue;
      byRoundId[id] = number;
      final first = starts[number];
      if (round.at != null && (first == null || round.at!.isBefore(first))) {
        starts[number] = round.at;
      }
      names[number] = allNumbered ? 'Round $number' : round.name;
    }
    final published = byRoundId.values.fold(0, math.max);
    final planned =
        _roundsIn(format) ??
        (isRoundRobinFormat(format) && players > 2
            ? (players.isEven ? players - 1 : players) *
                  (isDoubleFormat(format) ? 2 : 1)
            : 0);
    final total = planned > published && planned <= 30 ? planned : published;
    if (playoffs.isNotEmpty) {
      playoffs.sort(byStart);
      for (final id in playoffs) {
        byRoundId[id] = total + 1;
      }
    }
    return EventSteps._(
      [
        for (var n = 1; n <= total; n++)
          EventStep(
            number: n,
            name: names[n] ?? 'Round $n',
            startsAt: starts[n],
          ),
        if (playoffs.isNotEmpty)
          EventStep(
            number: total + 1,
            name: 'Playoff',
            startsAt: map[playoffs.first]!.at,
            playoff: true,
          ),
      ],
      byRoundId,
      total,
    );
  }

  final List<EventStep> steps;
  final Map<String, int> _byRoundId;

  /// Rounds that count in the table, without a playoff.
  final int total;

  int? ofGame(GamesTourModel game) => _byRoundId[game.roundId];

  int? ofRoundId(String roundId) => _byRoundId[roundId];

  bool get hasPlayoff => steps.isNotEmpty && steps.last.playoff;

  List<EventStep> get timed => [
    for (final step in steps)
      if (step.startsAt != null) step,
  ];
}

bool isRoundRobinFormat(String? format) => _roundRobin.hasMatch(format ?? '');

bool isDoubleFormat(String? format) => _twice.hasMatch(format ?? '');

/// How far the games of an event have come.
class EventProgress {
  const EventProgress({required this.done, required this.playing});

  factory EventProgress.of(
    EventSteps steps,
    List<GamesTourModel> games, {
    required DateTime now,
  }) {
    final byStep = <int, List<GamesTourModel>>{};
    for (final game in games) {
      final step = steps.ofGame(game);
      if (step != null) (byStep[step] ??= []).add(game);
    }
    bool begun(GamesTourModel game) =>
        game.effectiveGameStatus.isFinished ||
        KnockoutMatchDetector.isMatchPlayGameLive(game);
    final started = [
      for (final MapEntry(:key, :value) in byStep.entries)
        if (value.any(begun)) key,
    ];
    if (started.isEmpty) return const EventProgress(done: 0, playing: false);
    final current = started.reduce(math.max);
    final open = byStep[current]!.where(
      (game) => !game.effectiveGameStatus.isFinished,
    );
    // A board nobody closed must not keep a round open for days.
    final at = steps.steps
        .where((step) => step.number == current)
        .firstOrNull
        ?.startsAt;
    final stale = at != null && now.difference(at) > const Duration(hours: 14);
    final playing = open.isNotEmpty && !stale;
    return EventProgress(
      done: playing ? current - 1 : current,
      playing: playing,
    );
  }

  /// Rounds that are over.
  final int done;

  /// The next one is being played.
  final bool playing;

  /// The round on the board now, or the last one played.
  int get reached => playing ? done + 1 : done;
}

/// Whether the games on ChessEver are all the games of the event. A broadcast
/// of the top boards alone shows it in who comes and goes: players turn up
/// late, vanish for rounds and come back.
bool coversWholeEvent({
  required EventSteps steps,
  required List<GamesTourModel> games,
  required int reached,
  required int listed,
  String? format,
}) {
  final rounds = <String, Set<int>>{};
  for (final game in games) {
    final step = steps.ofGame(game);
    if (step == null || step > steps.total || step > math.max(1, reached)) {
      continue;
    }
    for (final player in [game.whitePlayer, game.blackPlayer]) {
      final key = eventPlayerKey(player);
      if (key.isNotEmpty) (rounds[key] ??= {}).add(step);
    }
  }
  return coversWholeEventFromPlayerRounds(
    playerRounds: rounds,
    reached: reached,
    listed: listed,
    format: format,
  );
}

/// Shared coverage rule over each player's played regular-round numbers.
bool coversWholeEventFromPlayerRounds({
  required Map<String, Set<int>> playerRounds,
  required int reached,
  required int listed,
  String? format,
}) {
  final seen = playerRounds.length;
  if (seen == 0) return false;
  if (listed > seen * 1.15 + 2) return false;
  if (isRoundRobinFormat(format)) return true;
  if (reached < 2) return true;
  var fromTheStart = 0;
  var gaps = 0;
  for (final played in playerRounds.values) {
    final first = played.reduce(math.min);
    final last = played.reduce(math.max);
    if (first == 1) fromTheStart++;
    if (last - first + 1 - played.length >= 2) gaps++;
  }
  return fromTheStart / seen >= .83 && gaps / seen <= .06;
}

/// A player in the race.
class EventRacer {
  EventRacer({
    required this.key,
    required this.card,
    required this.rank,
    required this.table,
    required this.points,
    required this.rounds,
    this.exact = true,
    this.standing,
  });

  final String key;
  final PlayerCard card;

  /// Place in the table, and the points it gives.
  final int rank;
  final double? table;

  /// Points after each round, the start first.
  final List<double> points;

  /// [points] add up to the table's.
  final bool exact;

  /// Their games by round.
  final Map<int, List<EventRound>> rounds;
  final PlayerStandingModel? standing;

  double after(int step) =>
      points.isEmpty ? 0 : points[step.clamp(0, points.length - 1)];

  /// The game they are playing in [step].
  EventRound? liveIn(int step) => rounds[step]
      ?.where((round) => !round.game.effectiveGameStatus.isFinished)
      .firstOrNull;
}

/// Two players who played on for the title.
class EventPlayoff {
  const EventPlayoff({
    required this.a,
    required this.b,
    required this.aPoints,
    required this.bPoints,
    required this.over,
  });

  final String a;
  final String b;
  final double aPoints;
  final double bPoints;
  final bool over;

  String? get winner => !over || aPoints == bPoints
      ? null
      : aPoints > bPoints
      ? a
      : b;
}

/// A round robin or an open as a race for points.
class EventRace {
  EventRace._({
    required this.racers,
    required this.steps,
    required this.progress,
    required this.byRound,
    required this.playoff,
    required this.halves,
  }) : _byKey = {for (final racer in racers) racer.key: racer};

  /// [standings] is the table of the Standings tab: this page never shows
  /// other points than that table does. Round by round is told only when the
  /// games add up to it.
  factory EventRace.of({
    required HeadToHeadEvent event,
    required List<PlayerStandingModel> standings,
    required EventSteps steps,
    required EventProgress progress,
  }) {
    final reached = progress.reached;
    final regular = math.min(reached, steps.total);
    final cards = <String, PlayerCard>{};
    final tables =
        <String, ({int rank, double? points, PlayerStandingModel row})>{};
    for (final (index, row) in standings.indexed) {
      final card = cardOfStanding(row);
      final key = eventPlayerKey(card);
      if (key.isEmpty || tables.containsKey(key)) continue;
      cards[key] = event.players[key] ?? card;
      tables[key] = (
        rank: row.overallRank ?? index + 1,
        points: double.tryParse((row.matchScore ?? '').split('/').first.trim()),
        row: row,
      );
    }
    for (final MapEntry(:key, :value) in event.players.entries) {
      cards.putIfAbsent(key, () => value);
    }

    final rounds = <String, Map<int, List<EventRound>>>{};
    var wholePoints = true;
    final gains = <String, List<double>>{};
    for (final key in cards.keys) {
      final mine = <int, List<EventRound>>{};
      final gain = List<double>.filled(regular + 1, 0);
      for (final round in event.roundsOf(key)) {
        final step = steps.ofGame(round.game);
        if (step == null) continue;
        (mine[step] ??= []).add(round);
        if (step > regular) continue;
        final points = _pointsOf(round);
        if (points == null) continue;
        gain[step] += points;
        if ((points * 2) % 1 != 0) wholePoints = false;
      }
      rounds[key] = mine;
      gains[key] = gain;
    }

    // The table can be a round behind the games. The round it stands at is
    // the one most players' points agree with.
    double sum(String key, int step) =>
        gains[key]!.take(step + 1).fold(0, (a, b) => a + b);
    var fits = -1;
    var tableAt = regular;
    for (var step = regular; step >= math.max(0, progress.done - 1); step--) {
      final count = tables.entries
          .where((e) => e.value.points == sum(e.key, step))
          .length;
      if (count > fits) {
        fits = count;
        tableAt = step;
      }
    }

    final isLiveRound =
        progress.playing && regular == progress.reached && regular > 0;
    final done = progress.done;
    var checked = 0;
    final off = <String>{};
    for (final MapEntry(:key, :value) in tables.entries) {
      final table = value.points;
      if (table == null) continue;
      checked++;
      final missing = [
        for (var step = 1; step <= tableAt; step++)
          if (!rounds[key]!.containsKey(step)) step,
      ];
      final more = table - sum(key, tableAt);
      if (more == 0) continue;
      // Points without a game are byes: known when every missing round must
      // have given the same.
      final each = missing.isEmpty ? -1.0 : more / missing.length;
      if (each == .5 || each == 1) {
        for (final step in missing) {
          gains[key]![step] = each;
        }
        continue;
      }
      // During a live round, official standings can temporarily lag behind
      // finished games or step half a round ahead of the games feed.
      if (isLiveRound) {
        final moreDone = table - sum(key, done);
        if (moreDone == 0) continue;
        final missingDone = [
          for (var step = 1; step <= done; step++)
            if (!rounds[key]!.containsKey(step)) step,
        ];
        final eachDone = missingDone.isEmpty
            ? -1.0
            : moreDone / missingDone.length;
        if (eachDone == .5 || eachDone == 1) {
          for (final step in missingDone) {
            gains[key]![step] = eachDone;
          }
          continue;
        }
        final hasOpenLiveGame =
            rounds[key]![regular]?.any(
              (round) => !round.game.effectiveGameStatus.isFinished,
            ) ??
            false;
        if (hasOpenLiveGame &&
            moreDone > 0 &&
            moreDone <= 1.0 &&
            (moreDone * 2) % 1 == 0) {
          continue;
        }
      }
      off.add(key);
    }

    final racers = <EventRacer>[];
    for (final MapEntry(:key, :value) in cards.entries) {
      final table = tables[key];
      var at = 0.0;
      racers.add(
        EventRacer(
          key: key,
          card: value,
          rank: table?.rank ?? 1 << 20,
          table: table?.points,
          points: [for (final gain in gains[key]!) at += gain],
          rounds: rounds[key]!,
          exact: !off.contains(key),
          standing: table?.row,
        ),
      );
    }
    racers.sort((a, b) {
      final byRank = a.rank.compareTo(b.rank);
      return byRank != 0 ? byRank : a.card.name.compareTo(b.card.name);
    });
    final front = racers.take(racers.length <= 16 ? 16 : 8);
    final byRound =
        regular > 0 &&
        front.every((racer) => !off.contains(racer.key)) &&
        off.length <= checked * .1;

    return EventRace._(
      racers: racers,
      steps: steps,
      progress: progress,
      byRound: byRound,
      halves: wholePoints,
      playoff: _playoffOf(event, steps, progress),
    );
  }

  /// Everyone, in the order of the table.
  final List<EventRacer> racers;
  final EventSteps steps;
  final EventProgress progress;

  /// The race can be told round by round. Otherwise only the table as it
  /// stands is known.
  final bool byRound;

  /// Points come in halves, as 1, ½ and 0 give.
  final bool halves;
  final EventPlayoff? playoff;
  final Map<String, EventRacer> _byKey;
  final Map<int, double> _leadByStep = {};
  final Map<int, Map<String, int>> _placesByStep = {};

  EventRacer? operator [](String key) => _byKey[key];

  bool get small => racers.length <= 16;

  /// The last stop: the round being played, the last one over, the playoff.
  int get last => byRound
      ? math.max(
          math.min(progress.reached, steps.total),
          hasPlayoffStep ? steps.total + 1 : 0,
        )
      : 0;

  bool get hasPlayoffStep => steps.hasPlayoff && progress.reached > steps.total;

  double pointsAt(EventRacer racer, int step) =>
      byRound ? racer.after(math.min(step, steps.total)) : racer.table ?? 0;

  double lead(int step) => _leadByStep.putIfAbsent(
    step,
    () =>
        racers.fold(0, (most, racer) => math.max(most, pointsAt(racer, step))),
  );

  List<EventRacer> leaders(int step) {
    final most = lead(step);
    return [
      for (final racer in racers)
        if (pointsAt(racer, step) == most) racer,
    ];
  }

  int place(EventRacer racer, int step) {
    final ranks = _placesByStep.putIfAbsent(step, () {
      final scores = [
        for (final r in racers) (key: r.key, points: pointsAt(r, step)),
      ]..sort((a, b) => b.points.compareTo(a.points));
      final map = <String, int>{};
      for (var i = 0; i < scores.length; i++) {
        map[scores[i].key] =
            i > 0 && scores[i].points == scores[i - 1].points
            ? map[scores[i - 1].key]!
            : i + 1;
      }
      return map;
    });
    return ranks[racer.key] ?? 1;
  }

  /// Who has a lane after every round, first to last. In a small event that
  /// is everyone, level players staying as they stood until the table is
  /// there. In a large one it is the front of that round, the players the
  /// reader follows, and then the best of the table.
  List<List<EventRacer>> lanes({
    int front = 6,
    int most = 8,
    bool Function(EventRacer racer)? isLoved,
  }) {
    final result = <List<EventRacer>>[];
    int byTable(EventRacer a, EventRacer b) => a.rank.compareTo(b.rank);
    int byRating(EventRacer a, EventRacer b) =>
        b.card.rating.compareTo(a.card.rating);
    final loved = isLoved == null
        ? const <EventRacer>[]
        : (racers.where((r) => r.exact && isLoved(r)).toList()..sort(byRating))
              .take(2)
              .toList();
    final seeds = [...racers]..sort(byRating);
    for (var step = 0; step <= last; step++) {
      final before = !small || step == 0
          ? null
          : {for (final (i, racer) in result[step - 1].indexed) racer.key: i};
      final table =
          step == last && (step > 0 || !byRound) || !small && step > 0;
      int order(EventRacer a, EventRacer b) {
        final byPoints = pointsAt(b, step).compareTo(pointsAt(a, step));
        if (byPoints != 0) return byPoints;
        if (table) return byTable(a, b);
        return before == null
            ? byRating(a, b)
            : before[a.key]!.compareTo(before[b.key]!);
      }

      if (small) {
        result.add([...racers]..sort(order));
        continue;
      }
      final ranked = [
        for (final racer in racers)
          if (racer.exact || !byRound) racer,
      ]..sort(order);
      final cast = <EventRacer>{...ranked.take(front), ...loved};
      for (final racer in step == 0 && byRound ? seeds : ranked) {
        if (cast.length >= most) break;
        cast.add(racer);
      }
      result.add(cast.toList()..sort(order));
    }
    return result;
  }

  static double? _pointsOf(EventRound round) {
    final status = round.game.effectiveGameStatus;
    if (round.hidden || !status.isFinished) return null;
    final points = aggregateBroadcastResultPoints(
      standardWhitePoints: standardResultValueForSide(status, isWhite: true)!,
      standardBlackPoints: standardResultValueForSide(status, isWhite: false)!,
      whiteCustomPoints: round.game.whitePlayer.customPoints,
      blackCustomPoints: round.game.blackPlayer.customPoints,
    );
    return round.meWhite ? points.white : points.black;
  }

  static EventPlayoff? _playoffOf(
    HeadToHeadEvent event,
    EventSteps steps,
    EventProgress progress,
  ) {
    if (!steps.hasPlayoff) return null;
    final points = <String, double>{};
    var open = false;
    for (final key in event.players.keys) {
      for (final round in event.roundsOf(key)) {
        if (steps.ofGame(round.game) != steps.total + 1) continue;
        points[key] = (points[key] ?? 0) + (round.points ?? 0);
        if (round.points == null) open = true;
      }
    }
    if (points.length != 2) return null;
    final [a, b] = points.keys.toList();
    return EventPlayoff(
      a: a,
      b: b,
      aPoints: points[a]!,
      bPoints: points[b]!,
      over: !open || !progress.playing,
    );
  }
}

/// The player of a table row, as the games name them.
PlayerCard cardOfStanding(PlayerStandingModel row) => PlayerCard(
  name: row.name,
  federation: row.countryCode,
  title: row.title ?? '',
  rating: row.hasRating ? row.score : 0,
  countryCode: row.countryCode,
  team: row.team,
  fideId: row.fideId,
);

/// The rounds of a broadcast that shows only some boards.
class EventBoards {
  EventBoards({
    required this.steps,
    required this.progress,
    required this.games,
  });

  factory EventBoards.of({
    required EventSteps steps,
    required EventProgress progress,
    required List<GamesTourModel> games,
    bool Function(PlayerCard player)? isFavorite,
  }) {
    final byStep = <int, List<GamesTourModel>>{};
    for (final game in games) {
      final step = steps.ofGame(game);
      if (step == null || step > progress.reached) continue;
      (byStep[step] ??= []).add(game);
    }
    int loved(GamesTourModel game) =>
        isFavorite != null &&
            (isFavorite(game.whitePlayer) || isFavorite(game.blackPlayer))
        ? 0
        : 1;
    for (final row in byStep.values) {
      final rank = {for (final game in row) game: loved(game)};
      row.sort((a, b) {
        final byLove = rank[a]!.compareTo(rank[b]!);
        if (byLove != 0) return byLove;
        final byBoard = (a.boardNr ?? 9999).compareTo(b.boardNr ?? 9999);
        return byBoard != 0 ? byBoard : a.gameId.compareTo(b.gameId);
      });
    }
    return EventBoards(steps: steps, progress: progress, games: byStep);
  }

  final EventSteps steps;
  final EventProgress progress;
  final Map<int, List<GamesTourModel>> games;

  int get last => progress.reached;

  /// The best score among those whose every game was shown.
  ({double points, List<PlayerCard> players})? best() {
    final sums = <String, (PlayerCard, double, int)>{};
    for (final MapEntry(:key, :value) in games.entries) {
      if (key > steps.total) continue;
      for (final game in value) {
        for (final white in [true, false]) {
          final player = white ? game.whitePlayer : game.blackPlayer;
          final points = standardResultValueForSide(
            game.effectiveGameStatus,
            isWhite: white,
          );
          if (points == null) continue;
          final id = eventPlayerKey(player);
          final (_, sum, count) = sums[id] ?? (player, 0.0, 0);
          sums[id] = (player, sum + points, count + 1);
        }
      }
    }
    final whole = [
      for (final entry in sums.values)
        if (entry.$3 == steps.total) entry,
    ];
    if (whole.length < 2) return null;
    final most = whole.map((entry) => entry.$2).reduce(math.max);
    return (
      points: most,
      players: [
        for (final entry in whole)
          if (entry.$2 == most) entry.$1,
      ],
    );
  }
}
