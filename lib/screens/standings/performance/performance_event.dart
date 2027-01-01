import 'dart:math' as math;

import 'package:chessever2/repository/supabase/tour/tour_repository.dart'
    show isDecidingStageOf;
import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show shortEventName;
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_online_ratings.dart'
    show onlineRatingKey;
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/online_ratings.dart';
import 'package:flutter/foundation.dart';

/// What one event says about all of its players: the table, who was seeded
/// where, and everybody's place after every round. Worked out once per event
/// and shared by every performance card opened in it. No widgets here.

enum PerformanceEventKind {
  /// Everybody plays for a place: a Swiss or a round-robin.
  places,
  knockout,
  teams,
}

/// One line of the event's table.
@immutable
class PerformanceEntry {
  const PerformanceEntry({
    required this.key,
    required this.name,
    required this.rating,
    required this.place,
    required this.seed,
    required this.points,
    required this.surplus,
    required this.placeAfter,
    required this.pointsAfter,
  });

  final String key;
  final String name;
  final int rating;
  final int place;
  final int seed;
  final double points;

  /// Points scored above (or below) what the ratings expected; null when no
  /// rated game was played.
  final double? surplus;

  /// The place and the points after round 1, 2, 3...; empty when the event's
  /// games do not add up to its table, so no place could be trusted.
  final List<int> placeAfter;
  final List<double> pointsAfter;
}

@immutable
class PerformanceEvent {
  const PerformanceEvent({
    required this.kind,
    required this.name,
    this.format,
    this.table = const [],
    this.roundsDone = 0,
    this.roundIsOn = false,
    this.totalRounds,
    this.finished = false,
    this.knowsEveryRound = false,
    this.hasOwnPoints = false,
    this.nextRoundStart,
    this.decidedIn,
    this.bracket,
    this.roundNumbers = const {},
    this.readAt,
  });

  final PerformanceEventKind kind;

  /// As the event names itself: "Norway Chess 2026 | Women".
  final String name;
  final String? format;

  /// First place first. Empty for a knockout or a team event.
  final List<PerformanceEntry> table;

  /// Rounds with every game over.
  final int roundsDone;

  /// The round after them has results already, and games still to finish.
  final bool roundIsOn;
  final int? totalRounds;
  final bool finished;

  /// Every round of (nearly) every player is here and adds up to the table.
  final bool knowsEveryRound;

  /// The table counts more than a point for a win: "13" is no "13 of 13".
  final bool hasOwnPoints;
  final DateTime? nextRoundStart;

  /// "the knockout", when another stage of the same event settles the title:
  /// first place here is not the win.
  final String? decidedIn;
  final KnockoutBracket? bracket;

  /// By round id.
  final Map<String, int> roundNumbers;

  /// When all of this was read; a match that ended yesterday is over.
  final DateTime? readAt;

  int? get roundsLeft => finished
      ? 0
      : totalRounds == null
      ? null
      : math.max(0, totalRounds! - roundsDone);

  PerformanceEntry? get leader => table.firstOrNull;

  static final _indexCache = Expando<_PerformanceEventIndex>(
    '_performanceEventIndex',
  );
  static final _swissRoundsRegex = RegExp(r'(\d+)[\s-]*rounds?\b');
  static final _roundRobinPlayersRegex = RegExp(
    r'(\d+)[\s-]*player.*round[\s-]*robin',
  );
  static final _plainRoundNumberRegex = RegExp(r'^\d{1,2}$');
  static final _namedRoundNumberRegex = RegExp(
    r'\b(?:round|runde|ronda|ronde|rd|r)[\s._-]*(\d{1,2})\b',
    caseSensitive: false,
  );
  static final _roundRobinRegex = RegExp(
    r'round[\s-]*robin',
    caseSensitive: false,
  );
  static final _groupSizeRegex = RegExp(
    r'^(\d+)[\s-]*player',
    caseSensitive: false,
  );

  _PerformanceEventIndex _index() {
    var cached = _indexCache[this];
    if (cached != null) return cached;
    final byKey = <String, PerformanceEntry>{};
    final byPlainName = <String, PerformanceEntry?>{};
    for (final entry in table) {
      byKey.putIfAbsent(entry.key, () => entry);
      final plain = performancePlainName(entry.name);
      if (byPlainName.containsKey(plain)) {
        // Two people of the same name: the ID has to decide.
        byPlainName[plain] = null;
      } else {
        byPlainName[plain] = entry;
      }
    }
    cached = _PerformanceEventIndex(byKey, byPlainName);
    _indexCache[this] = cached;
    return cached;
  }

  PerformanceEntry? entryOf(String name, int? fideId) {
    if (table.isEmpty) return null;
    final idx = _index();
    final id = (fideId ?? 0) > 0 ? 'f$fideId' : null;
    if (id != null) {
      final byId = idx.byKey[id];
      if (byId != null) return byId;
    }
    return idx.byPlainName[performancePlainName(name)];
  }

  /// How many rounds the event has, from its own words or its rounds.
  static int? roundsIn(String? format, {required int listed}) {
    final text = format?.toLowerCase() ?? '';
    final swiss = _swissRoundsRegex.firstMatch(text);
    if (swiss != null) return math.max(int.parse(swiss[1]!), listed);
    final robin = _roundRobinPlayersRegex.firstMatch(text);
    if (robin != null) {
      final players = int.parse(robin[1]!);
      final once = players.isEven ? players - 1 : players;
      final times = text.contains('quadruple')
          ? 4
          : text.contains('triple')
          ? 3
          : text.contains('double')
          ? 2
          : 1;
      return math.max(once * times, listed);
    }
    return listed > 0 ? listed : null;
  }

  /// "Round 7", "round-7", "Round 7 | Armageddon" → 7.
  static int? roundNumber(String? name) {
    final plain = name?.trim() ?? '';
    if (_plainRoundNumberRegex.hasMatch(plain)) return int.parse(plain);
    final match = _namedRoundNumberRegex.firstMatch(name ?? '');
    return match == null ? null : int.parse(match[1]!);
  }

  /// The event from its table and all of its games.
  factory PerformanceEvent.withPlaces({
    required String name,
    required String? format,
    required List<PlayerStandingModel> standings,
    required List<GamesTourModel> games,
    Map<String, int> roundNumbers = const {},
    int? totalRounds,

    /// [totalRounds] only counts the rounds listed so far. Many events add
    /// theirs day by day, so the last one listed need not be the last.
    bool roundsMayGrow = false,
    bool completed = false,
    DateTime? nextRoundStart,
    String? decidedIn,

    /// The chess.com ratings of a chess.com event, which count there.
    EventOnlineRatings? online,
  }) {
    int ratingIn(GamesTourModel game, PlayerCard player) => online == null
        ? player.rating
        : online.ratingIn(game.gameId, onlineRatingKey(player)) ?? 0;
    final ids = _Identities(standings, games);
    final sums = <String, _Sums>{};
    for (final (index, player) in standings.indexed) {
      final (points, played) = performanceScore(player.matchScore);
      sums.putIfAbsent(
        ids.of(player.name, player.fideId),
        () => _Sums(
          player: player,
          place: player.overallRank ?? index + 1,
          official: points,
          officialPlayed: played,
        ),
      );
    }

    var lastStarted = 0;
    final openRounds = <int>{};
    final numbers = {...roundNumbers};
    final seen = <(int, String, String, bool)>{};
    for (final game in games) {
      final n =
          roundNumbers[game.roundId] ??
          roundNumber(game.roundSlug) ??
          roundNumber(game.roundId);
      if (n == null || n < 1 || n > 60) continue;
      numbers[game.roundId] = n;
      final white = ids.of(game.whitePlayer.name, game.whitePlayer.fideId);
      final black = ids.of(game.blackPlayer.name, game.blackPlayer.fideId);
      final forfeit = game.isDoubleForfeit;
      final whiteScore = forfeit
          ? 0.0
          : standardResultValueForSide(game.gameStatus, isWhite: true);
      final blackScore = forfeit
          ? 0.0
          : standardResultValueForSide(game.gameStatus, isWhite: false);
      if (whiteScore == null || blackScore == null) {
        openRounds.add(n);
        sums[white]?.open.add(n);
        sums[black]?.open.add(n);
        continue;
      }
      final decider = isArmageddonGame(game);
      // The source stores some games twice; a place counts them once.
      final pair = white.compareTo(black) < 0
          ? (n, white, black, decider)
          : (n, black, white, decider);
      if (!seen.add(pair)) continue;
      lastStarted = math.max(lastStarted, n);
      final points = aggregateBroadcastResultPoints(
        standardWhitePoints: whiteScore,
        standardBlackPoints: blackScore,
        whiteCustomPoints: game.whitePlayer.customPoints,
        blackCustomPoints: game.blackPlayer.customPoints,
      );
      sums[white]?.add(n, points.white, black, counts: !decider);
      sums[black]?.add(n, points.black, white, counts: !decider);
      if (decider || isUnplayedGame(game)) continue;
      final a = ratingIn(game, game.whitePlayer);
      final b = ratingIn(game, game.blackPlayer);
      if (a <= 0 || b <= 0) continue;
      final expected = performanceExpected(a, b);
      sums[white]?.addSurplus(whiteScore - expected);
      sums[black]?.addSurplus(blackScore - (1 - expected));
    }

    final roundsDone = lastStarted == 0
        ? 0
        : openRounds.contains(lastStarted) && !completed
        ? lastStarted - 1
        : lastStarted;
    final finished =
        completed ||
        (!roundsMayGrow && totalRounds != null && roundsDone >= totalRounds);
    // A round that has just begun has few of its points yet: what the games
    // cover is judged by the rounds that are over.
    final covered = roundsDone > 0 ? roundsDone : lastStarted;

    for (final sum in sums.values) {
      sum.settle(lastStarted, live: !finished);
    }
    // A game has one point to share, a round half a point for everybody and a
    // little more with byes. A table with more than both counts its own way.
    final published = sums.values.fold(
      0.0,
      (sum, s) => sum + (s.official ?? 0),
    );
    final hasOwnPoints =
        published > seen.length * 1.3 &&
        published > sums.length * lastStarted * .5 * 1.3;
    final knowsEveryRound =
        roundsDone > 0 &&
        sums.length > 1 &&
        _addsUp(sums.values, rounds: covered);
    // A table made from the top boards alone ranks nobody: being first in it
    // is not winning the event.
    final isRanking =
        !_isTwoGroups(sums, format) &&
        (lastStarted == 0 ||
            _covers(
              sums.values.fold(
                0,
                (sum, s) => sum + (s.official ?? s.inGamesBy(covered)),
              ),
              sums.length,
              covered,
            ));

    final seeds = _seeds(sums, byDraw: _isRoundRobin(format));
    final placesAfter = <String, List<int>>{
      for (final key in sums.keys) key: [],
    };
    final pointsAfter = <String, List<double>>{
      for (final key in sums.keys) key: [],
    };
    if (knowsEveryRound) {
      final running = <String, double>{for (final key in sums.keys) key: 0};
      for (var n = 1; n <= roundsDone; n++) {
        for (final MapEntry(:key, :value) in sums.entries) {
          running[key] = running[key]! + (value.byRound[n] ?? 0);
        }
        final ties = {
          for (final MapEntry(:key, :value) in sums.entries)
            key: value.buchholz(n, running),
        };
        final order = sums.keys.toList()
          ..sort((a, b) {
            var by = running[b]!.compareTo(running[a]!);
            if (by != 0) return by;
            by = ties[b]!.$1.compareTo(ties[a]!.$1);
            if (by != 0) return by;
            by = ties[b]!.$2.compareTo(ties[a]!.$2);
            return by != 0 ? by : seeds[a]!.compareTo(seeds[b]!);
          });
        for (final (index, key) in order.indexed) {
          placesAfter[key]!.add(index + 1);
          pointsAfter[key]!.add(running[key]!);
        }
      }
      // The published place is the place, once nothing newer is played.
      if (roundsDone == lastStarted) {
        for (final MapEntry(:key, :value) in sums.entries) {
          placesAfter[key]![roundsDone - 1] = value.place;
        }
      }
    }

    final table = [
      for (final MapEntry(:key, :value) in sums.entries)
        PerformanceEntry(
          key: key,
          name: value.player.name,
          rating: value.player.shownRating ?? 0,
          place: value.place,
          seed: seeds[key]!,
          points: value.official ?? value.total,
          surplus: value.rated == 0 ? null : value.surplus,
          placeAfter: value.trusted ? placesAfter[key]! : const [],
          pointsAfter: value.trusted ? pointsAfter[key]! : const [],
        ),
    ]..sort((a, b) => a.place.compareTo(b.place));

    return PerformanceEvent(
      kind: PerformanceEventKind.places,
      name: name,
      format: format,
      table: isRanking ? table : const [],
      roundsDone: roundsDone,
      roundIsOn: !finished && lastStarted > roundsDone,
      totalRounds: !roundsMayGrow
          ? totalRounds
          : finished
          ? roundsDone
          : null,
      finished: finished,
      knowsEveryRound: knowsEveryRound,
      hasOwnPoints: hasOwnPoints,
      nextRoundStart: finished ? null : nextRoundStart,
      decidedIn: decidedIn,
      roundNumbers: numbers,
    );
  }

  static bool _isRoundRobin(String? format) =>
      _roundRobinRegex.hasMatch(format ?? '');

  /// Two groups on one page never meet, so nobody has a place among both:
  /// "6-player double round-robin" with twelve names.
  static bool _isTwoGroups(Map<String, _Sums> sums, String? format) {
    final size = _groupSizeRegex.firstMatch(format?.trim() ?? '');
    if (size == null || int.parse(size[1]!) * 2 > sums.length) return false;
    final playing = {
      for (final MapEntry(:key, :value) in sums.entries)
        if (value.opponents.isNotEmpty) key,
    };
    final reached = <String>{};
    final next = playing.take(1).toList();
    while (next.isNotEmpty) {
      final key = next.removeLast();
      if (!reached.add(key)) continue;
      next.addAll([
        for (final (_, opponent) in sums[key]!.opponents)
          if (playing.contains(opponent)) opponent,
      ]);
    }
    return reached.length < playing.length;
  }

  /// How much of the event a set of points covers: every round gives half a
  /// point per player.
  static bool _covers(double points, int players, int rounds) =>
      players > 1 && points >= players * rounds * .5 * .72;

  /// Do the games here make up the table? A broadcast of the top boards alone
  /// does not, and places worked out from it would be wrong.
  static bool _addsUp(Iterable<_Sums> sums, {required int rounds}) {
    if (!_covers(
      sums.fold(0, (sum, s) => sum + s.inGamesBy(rounds)),
      sums.length,
      rounds,
    )) {
      return false;
    }
    return sums.where((s) => s.trusted).length >= sums.length * .8;
  }

  /// A Swiss names its starting rank; a round-robin draws lots, so there the
  /// ratings say who was expected where.
  static Map<String, int> _seeds(
    Map<String, _Sums> sums, {
    required bool byDraw,
  }) {
    final numbers = {
      for (final sum in sums.values)
        if ((sum.player.startNumber ?? 0) > 0) sum.player.startNumber!,
    };
    if (!byDraw && numbers.isNotEmpty && numbers.length == sums.length) {
      final order = sums.keys.toList()
        ..sort(
          (a, b) => sums[a]!.player.startNumber!.compareTo(
            sums[b]!.player.startNumber!,
          ),
        );
      return {for (final (index, key) in order.indexed) key: index + 1};
    }
    final order = sums.keys.toList()
      ..sort((a, b) {
        final by = (sums[b]!.player.shownRating ?? 0).compareTo(
          sums[a]!.player.shownRating ?? 0,
        );
        return by != 0 ? by : sums[a]!.place.compareTo(sums[b]!.place);
      });
    return {for (final (index, key) in order.indexed) key: index + 1};
  }
}

/// One player's games of the event, added up.
class _Sums {
  _Sums({
    required this.player,
    required this.place,
    required this.official,
    required this.officialPlayed,
  });

  final PlayerStandingModel player;
  final int place;
  final double? official;
  final int? officialPlayed;

  final Map<int, double> byRound = {};
  final List<(int, String)> opponents = [];
  int games = 0;
  int rated = 0;
  double surplus = 0;
  bool trusted = false;

  double get total => byRound.values.fold(0, (sum, points) => sum + points);

  /// Points from the games alone, byes left out, by round.
  final Map<int, double> _gamePoints = {};

  /// Rounds with a game of theirs still going on: no bye there.
  final Set<int> open = {};

  double inGamesBy(int round) => _gamePoints.entries.fold(
    0,
    (sum, entry) => entry.key > round ? sum : sum + entry.value,
  );

  void add(int round, double points, String opponent, {required bool counts}) {
    byRound[round] = (byRound[round] ?? 0) + points;
    _gamePoints[round] = (_gamePoints[round] ?? 0) + points;
    if (!counts) return;
    games++;
    opponents.add((round, opponent));
  }

  void addSurplus(double value) {
    rated++;
    surplus += value;
  }

  /// Points the table has and no game explains are byes in the rounds without
  /// a game. More than three of them is a broadcast with games missing.
  void settle(int rounds, {required bool live}) {
    final score = official;
    if (score == null) {
      trusted = games > 0;
      return;
    }
    var extra = score - total;
    var byes = 0;
    if (extra > .01) {
      final without = [
        for (var n = 1; n <= rounds; n++)
          if (!byRound.containsKey(n) && !open.contains(n)) n,
      ];
      final each = without.isEmpty ? 0.0 : extra / without.length;
      final even = (each - 1).abs() < .01 || (each - .5).abs() < .01;
      for (final n in without) {
        if (extra < .01) break;
        final give = even
            ? each
            : extra >= 1
            ? 1.0
            : extra;
        byRound[n] = give;
        extra -= give;
        byes++;
      }
    }
    final playedMore = (officialPlayed ?? 0) > games + byes;
    trusted = live
        ? extra.abs() <= 1.01 && byes <= 3
        : extra.abs() < .01 && byes <= 3 && !playedMore;
  }

  /// The opponents' points after round [n] without the lowest, then with it.
  (double, double) buchholz(int n, Map<String, double> running) {
    var sum = 0.0;
    double? lowest;
    var count = 0;
    for (final (round, opponent) in opponents) {
      if (round > n) continue;
      final points = running[opponent] ?? 0;
      sum += points;
      count++;
      if (lowest == null || points < lowest) lowest = points;
    }
    return (count > 1 ? sum - lowest! : 0, sum);
  }
}

class _Identities {
  _Identities(List<PlayerStandingModel> players, List<GamesTourModel> games) {
    void add(String name, int? id) {
      if ((id ?? 0) <= 0) return;
      _byName.putIfAbsent(performancePlainName(name), () => {}).add(id!);
    }

    for (final player in players) {
      add(player.name, player.fideId);
    }
    for (final game in games) {
      add(game.whitePlayer.name, game.whitePlayer.fideId);
      add(game.blackPlayer.name, game.blackPlayer.fideId);
    }
  }

  final Map<String, Set<int>> _byName = {};

  String of(String name, int? id) {
    if ((id ?? 0) > 0) return 'f$id';
    final plain = performancePlainName(name);
    final known = _byName[plain];
    return known != null && known.length == 1 ? 'f${known.single}' : 'n$plain';
  }
}

class _PerformanceEventIndex {
  const _PerformanceEventIndex(this.byKey, this.byPlainName);

  final Map<String, PerformanceEntry> byKey;
  final Map<String, PerformanceEntry?> byPlainName;
}

final _plainNamePunctuation = RegExp(r"[.,'’`-]+");
final _plainNameSpaces = RegExp(r'\s+');
final _womenSectionRegex = RegExp(
  r'\b(women|girls?|female)\b',
  caseSensitive: false,
);
final _decidingStagePatterns = <(RegExp, String)>[
  (RegExp(r'knock-?out', caseSensitive: false), 'the knockout'),
  (RegExp(r'play-?offs?', caseSensitive: false), 'the playoffs'),
  (RegExp(r'\bfinals?\b', caseSensitive: false), 'the final'),
  (RegExp(r'tie-?breaks?', caseSensitive: false), 'the tiebreak'),
];
final _performanceScoreRegex = RegExp(r'(\d+(?:\.\d+)?)\s*(?:/\s*(\d+))?');
final _boardsSectionRegex = RegExp(r'^Boards?\s*\d', caseSensitive: false);
final _worldsShortRegex = RegExp(
  r'^(Women’s )?World (U\d+ (Girls )?)?(Rapid|Blitz)$',
);
final _eventYearRegex = RegExp(r'\b20\d\d\b');
final _fidePrefixRegex = RegExp(r'^FIDE\s+');
final _weeklyMonthDateRegex = RegExp(
  r'\b(January|February|March|April|May|June|July|August|September|'
  r'October|November|December) \d{1,2},? 20\d\d$',
);
final _trailingYearRegex = RegExp(r',? 20\d\d$');

/// "Carlsen, Magnus" and "Magnus Carlsen" are one name.
String performancePlainName(String name) {
  final words =
      name
          .toLowerCase()
          .replaceAll(_plainNamePunctuation, ' ')
          .split(_plainNameSpaces)
          .where((word) => word.isNotEmpty)
          .toList()
        ..sort();
  return words.join(' ');
}

/// "the knockout", when one of an event's [sections] settles the title that
/// [section] only leads to. Null when first place there is the title.
String? performanceDecidedIn(String section, Iterable<String> sections) {
  // The women's playoffs settle nothing for the open groups beside them.
  final isWomenSection = _womenSectionRegex.hasMatch(section);
  final stages = [
    for (final name in sections)
      if (name != section &&
          _womenSectionRegex.hasMatch(name) == isWomenSection &&
          isDecidingStageOf(name, section))
        name.split('|').last,
  ];
  for (final (said, words) in _decidingStagePatterns) {
    if (stages.any(said.hasMatch)) return words;
  }
  return null;
}

/// "9.5 / 13" → (9.5, 13); "4.5" → (4.5, null).
(double?, int?) performanceScore(String? text) {
  final match = _performanceScoreRegex.firstMatch(text ?? '');
  if (match == null) return (null, null);
  return (double.parse(match[1]!), int.tryParse(match[2] ?? ''));
}

/// The points a player rated [mine] is expected to take from one rated
/// [theirs], with FIDE's 400-point limit.
double performanceExpected(int mine, int theirs) {
  final gap = (theirs - mine).clamp(-400, 400);
  return 1 / (1 + math.pow(10, gap / 400));
}

/// The event's name for one line, longest first: the whole of it, then
/// without what is not needed to know which event it is.
List<String> performanceEventForms(String name) {
  final parts = [
    for (final part in name.split('|'))
      // Pages of one big open are not sections of it.
      if (part.trim() case final text
          when text.isNotEmpty && !_boardsSectionRegex.hasMatch(text))
        text,
  ];
  if (parts.isEmpty) return const [];
  final full = parts.join(' | ');
  final short = shortEventName(full);
  final worlds = _worldsShortRegex.hasMatch(short);
  final title = worlds ? '$short Championship' : short;
  final year = _eventYearRegex.firstMatch(parts.first)?.group(0);
  final sections = worlds ? '' : parts.skip(1).map((s) => ' | $s').join();
  return {
    full,
    full.replaceFirst(_fidePrefixRegex, ''),
    // A weekly event is told apart by its day: "Titled Tuesday December 22".
    if (_weeklyMonthDateRegex.hasMatch(full))
      full.replaceFirst(_trailingYearRegex, ''),
    if (year != null && !title.contains(year)) '$title $year$sections',
    '$title$sections',
    if (year != null && !title.contains(year)) '$title $year',
    title,
    short,
  }.toList();
}
