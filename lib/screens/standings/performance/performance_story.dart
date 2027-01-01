import 'dart:math' as math;

import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show StoryPlayer, eventInSentence, shortEventName, storyPlace, storySurname;
import 'package:chessever2/screens/standings/performance/performance_event.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:dartchess/dartchess.dart' show Chess, Setup;
import 'package:flutter/foundation.dart';

/// One player's event as the performance card tells it: the headline, the
/// color of the result, the tabs, the path through the places, why each game
/// is worth opening, and the points against what the ratings expected.
/// No widgets here.

/// Gold, silver and bronze are the places; green is a big climb or a match
/// won. The rest of the card stays in the app's own colors.
enum PerformanceTone { none, gold, silver, bronze, win }

enum PerformanceTab { stage, rating, place, games, performance }

/// "9.5", "10". One game is still "½".
String performancePoints(num points) {
  final rounded = (points * 100).round() / 100;
  return rounded % 1 == 0 ? '${rounded.toInt()}' : '$rounded';
}

String performanceSigned(num value, {int digits = 0}) {
  final text = value.abs().toStringAsFixed(digits);
  if (double.parse(text) == 0) return text;
  return value > 0 ? '+$text' : '−$text';
}

const _numbers = [
  'no',
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
];

String _number(int n) => n < _numbers.length ? _numbers[n] : '$n';

String _many(int n, String one, [String? more]) =>
    '${_number(n)} ${n == 1 ? one : more ?? '${one}s'}';

String _count(int n, String one) => '$n ${n == 1 ? one : '${one}s'}';

/// "half a point", "one point", "2.5 points".
String performanceGap(double points) => switch (points) {
  .5 => 'half a point',
  1 => 'one point',
  _ =>
    '${points % 1 == 0 ? _number(points.toInt()) : performancePoints(points)}'
        ' points',
};

String _cap(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

final _fenWhitespaceRegex = RegExp(r'\s+');
final _fenLetterRegex = RegExp('[a-zA-Z]');
final _stageQuarterSemiRegex = RegExp(
  r'^(quarter|semi)[\s-]*finals?\b',
  caseSensitive: false,
);
final _roundOfRegex = RegExp(r'round of (\d+)');
final _finalStageRegex = RegExp(r'^(grand )?finals?$', caseSensitive: false);
final _placementStageRegex = RegExp(
  r'third|3rd|consolation|place',
  caseSensitive: false,
);
final _lowerBracketRegex = RegExp(r'\b(losers?|lower)\b', caseSensitive: false);
final _thirdWordRegex = RegExp('third', caseSensitive: false);
final _ordinalPlaceRegex = RegExp(
  r'\b(\d{1,2})(?:st|nd|rd|th)\b',
  caseSensitive: false,
);
final _numberedStageRegex = RegExp(r'^(round|leg|stage) \d');
final _factsLeadOutcomeRegex = RegExp('^(Won|Drew|Lost|Beat)');
final _factsRoundRegex = RegExp(r'round \d');
final _blitzMinutesRegex = RegExp(r'\d+');

/// One game of the event, from the player's side.
class PerformanceGame {
  PerformanceGame({
    required this.index,
    required this.game,
    required this.isWhite,
    required this.label,
    required this.unplayed,
    required this.myRating,
    required this.opponentRating,
    this.score,
    this.round,
    this.ratingChange,
    this.pairName,
  });

  /// Where it stands in the card's own list; the board opens at this game.
  final int index;
  final GamesTourModel game;
  final bool isWhite;

  /// "1", "½", "0", or what the event itself gives; "-" without a result.
  final String label;

  /// 1, 0.5 or 0; null without a result.
  final double? score;
  final bool unplayed;
  final int myRating;
  final int opponentRating;
  final int? round;
  final double? ratingChange;

  /// "Sarin & Ilfeld", when a consultation pair sat on the other side.
  final String? pairName;

  /// The player's place after this game's round and before it.
  int? placeAfter;
  int? placeBefore;

  /// How this opponent did in the event.
  PerformanceEntry? opponentEntry;

  /// "Round 7", or "Game 3" in a match.
  String title = '';

  PlayerCard get opponent => isWhite ? game.blackPlayer : game.whitePlayer;
  String get surname => pairName ?? storySurname(opponent.name);

  /// A double forfeit gives neither side a point.
  double? get opponentScore => score == null
      ? null
      : game.isDoubleForfeit
      ? 0
      : 1 - score!;

  bool get isPlaying => score == null && game.hasStarted;
  bool get isDecider => isArmageddonGame(game);

  /// A finished game with moves, one that says something about the player.
  bool get counts => score != null && !unplayed && !isDecider;

  int get gap =>
      opponentRating > 0 && myRating > 0 ? opponentRating - myRating : 0;

  /// Points expected from the ratings; null when one side has none.
  double? get expected => counts && myRating > 0 && opponentRating > 0
      ? performanceExpected(myRating, opponentRating)
      : null;

  int? get myClock => isWhite ? game.whiteClockSeconds : game.blackClockSeconds;
  int? get opponentClock =>
      isWhite ? game.blackClockSeconds : game.whiteClockSeconds;

  /// Full moves, read from the final position.
  late final int? moves = () {
    final parts = game.fen?.trim().split(_fenWhitespaceRegex);
    if (parts == null || parts.length < 6) return null;
    final number = int.tryParse(parts[5]);
    if (number == null) return null;
    final played = parts[1] == 'w' ? number - 1 : number;
    // Two moves and a result is a game the relay lost, not a short one.
    return played > 2 ? played : null;
  }();

  late final int pieces = _fenLetterRegex
      .allMatches(game.fen?.split(' ').first ?? '')
      .length;

  late final bool mate = () {
    if (score == null || score == .5 || game.fen == null) return false;
    try {
      return Chess.fromSetup(Setup.parseFen(game.fen!)).isCheckmate;
    } catch (_) {
      return false;
    }
  }();

  /// Why this game is worth opening, strongest first.
  List<PerformanceReason> reasons = const [];
  PerformanceReason? pick;
  bool faint = false;

  /// What stands under its board, its own among all of the card's, and the
  /// reason that is; the words of [pick] until the shelf is told.
  String? words;
  PerformanceReason? wordsFrom;
}

@immutable
class PerformanceReason {
  const PerformanceReason(
    this.kind,
    this.weight,
    this.long, {
    required this.short,
    this.also,
  });

  final String kind;
  final double weight;

  /// The headline under the big board.
  final String long;

  /// The second line under a small one.
  final String short;

  /// A second reason under the big board.
  final String? also;
}

/// A match of a knockout, from the player's side.
@immutable
class PerformanceMatch {
  const PerformanceMatch({
    required this.stage,
    required this.games,
    required this.won,
    required this.isLive,
    required this.isPlacement,
    this.playsFor,
    this.isTheFinal = false,
  });

  /// "Quarterfinals".
  final String stage;
  final List<PerformanceGame> games;

  /// Null while it is not decided.
  final bool? won;
  final bool isLive;

  /// The match for third place, or a consolation match.
  final bool isPlacement;

  /// The place the winner of a placement match takes: 3, 5, 7; null when its
  /// name does not say.
  final int? playsFor;

  /// The one match for first place. "Finals" with several matches in it also
  /// holds the one for third place, and nobody says which is which.
  final bool isTheFinal;

  PerformanceMatch decided(bool won) => PerformanceMatch(
    stage: stage,
    games: games,
    won: won,
    isLive: false,
    isPlacement: isPlacement,
    playsFor: playsFor,
    isTheFinal: isTheFinal,
  );

  PlayerCard get opponent => games.first.opponent;
  int get opponentRating => games.first.opponentRating;
  double get mine => games.fold(0, (sum, g) => sum + (g.score ?? 0));
  double get theirs => games.fold(0, (sum, g) => sum + (g.opponentScore ?? 0));
  bool get hasStarted => games.any((g) => g.score != null || g.isPlaying);
  double get expected => games.fold(0, (sum, g) => sum + (g.expected ?? 0));
  int get finished => games.where((g) => g.score != null).length;
}

/// A round of the path.
@immutable
class PerformanceStep {
  const PerformanceStep({
    required this.round,
    required this.place,
    this.game,
    this.bye = false,
  });

  final int round;
  final int place;
  final PerformanceGame? game;
  final bool bye;
}

/// A game (or a round without one) of the tower: where the running surplus
/// stood before it and after it.
@immutable
class PerformanceRung {
  const PerformanceRung({
    required this.from,
    required this.to,
    required this.side,
    this.game,
    this.round,
  });

  final double from;
  final double to;

  /// 1 when the tower is on the right here, so the names stand on the left.
  final int side;
  final PerformanceGame? game;
  final int? round;

  double get change => to - from;
}

@immutable
class PerformanceTower {
  const PerformanceTower({
    required this.rungs,
    required this.scored,
    required this.expected,
    required this.games,
    required this.rating,
    required this.standing,
  });

  final List<PerformanceRung> rungs;
  final double scored;
  final double expected;
  final int games;

  /// The rating the games were played at; null when it changed on the way.
  final int? rating;

  /// "more than 196 others", "7th most of all 232"; empty when unknown.
  final String standing;

  /// As the two numbers on the card differ, to one decimal.
  double get difference =>
      ((scored - double.parse(expected.toStringAsFixed(1))) * 10).round() / 10;
}

/// Two lines; the second may have shorter wordings for a narrow phone.
@immutable
class PerformanceHeadline {
  const PerformanceHeadline(this.first, this.second);
  final List<String> first;
  final List<String> second;
}

class PerformanceStory {
  PerformanceStory({
    required this.player,
    required this.playerTitle,
    required this.federation,
    required this.games,
    required this.event,
    required this.score,
    required this.scoreGames,
    required this.performance,
    required this.ratingDiff,
    required this.rating,
    this.fideId,
    this.team,
    this.pairName,
    this.allGames = true,
    this.estimate = false,
  }) : entry = event?.entryOf(player, fideId) {
    _connect();
  }

  final String player;
  final String? playerTitle;
  final String federation;
  final int? fideId;
  final String? team;

  /// "Sarin & Ilfeld", when the card is a consultation pair's.
  final String? pairName;
  final List<PerformanceGame> games;

  /// Null while the event is loading, or when nothing is known about it.
  final PerformanceEvent? event;
  final PerformanceEntry? entry;

  /// The numbers the card already works out.
  final double? score;
  final int? scoreGames;
  final int? performance;
  final int? ratingDiff;

  /// The rating the player came with.
  final int rating;

  /// False while the reader looks at one time control of a mixed event.
  final bool allGames;

  /// The rating change and the performance add up several time controls.
  final bool estimate;

  late final StoryPlayer _me = StoryPlayer(
    name: player,
    fideId: fideId,
    federation: federation,
  );
  String get fullName => pairName ?? _me.fullName;
  String get surname => pairName ?? _me.inSentence;

  bool get isKnockout =>
      allGames &&
      event?.kind == PerformanceEventKind.knockout &&
      matches.isNotEmpty;
  bool get isTeams => event?.kind == PerformanceEventKind.teams;
  bool get finished => event?.finished ?? false;
  bool get live => event != null && !finished;

  /// Nobody has a point yet: being level with all the others says nothing.
  bool get notBegun =>
      live &&
      _played.isEmpty &&
      event!.table.every((entry) => entry.points == 0);

  late final List<PerformanceGame> _played = [
    for (final game in games)
      if (game.counts) game,
  ];

  /// The place in the event, where a place means something.
  int? get place => isTeams || isKnockout ? null : entry?.place;

  void _connect() {
    final event = this.event;
    final entry = this.entry;
    for (final game in games) {
      if (event != null && game.opponent.name.isNotEmpty) {
        game.opponentEntry = event.entryOf(
          game.opponent.name,
          game.opponent.fideId,
        );
      }
      final round = game.round;
      final places = entry?.placeAfter ?? const <int>[];
      if (round != null && round >= 1 && round <= places.length) {
        game.placeAfter = places[round - 1];
        game.placeBefore = round > 1 ? places[round - 2] : null;
      }
      game.title = round == null ? 'Game ${game.index + 1}' : 'Round $round';
    }
    if (isKnockout) {
      for (final match in matches) {
        // A pairing nobody played takes no number.
        var played = 0;
        for (final game in match.games) {
          final started = game.score != null || game.isPlaying;
          game.title = 'Game ${started ? ++played : played + 1}';
        }
      }
    }
  }

  // ---- the path through the places ------------------------------------

  late final List<PerformanceStep> steps = () {
    final places = entry?.placeAfter ?? const <int>[];
    if (places.isEmpty || isKnockout || isTeams || !allGames) {
      return const <PerformanceStep>[];
    }
    final byRound = <int, PerformanceGame>{};
    for (final game in games) {
      if (game.round != null && !game.isDecider) {
        byRound.putIfAbsent(game.round!, () => game);
      }
    }
    final last = _lastThere ?? 0;
    // Someone who left is not drawn through the rounds they were not there.
    final end = _left && last > 0 ? last : places.length;
    final points = entry!.pointsAfter;
    return [
      for (var n = 1; n <= math.min(end, places.length); n++)
        PerformanceStep(
          round: n,
          place: places[n - 1],
          game: byRound[n],
          bye:
              byRound[n] == null &&
              points[n - 1] - (n > 1 ? points[n - 2] : 0) > 0,
        ),
    ];
  }();

  int? get _lastPlayed {
    int? last;
    for (final game in _played) {
      if (game.round != null) last = math.max(last ?? 0, game.round!);
    }
    return last;
  }

  /// The last round they played or had a bye in.
  int? get _lastThere {
    var last = _lastPlayed;
    if (last == null) return null;
    final points = entry?.pointsAfter ?? const <double>[];
    for (var n = last + 1; n <= points.length; n++) {
      if (points[n - 1] > points[n - 2]) last = n;
    }
    return last;
  }

  /// Only an event with every game here can say that somebody stopped.
  bool get _knows =>
      (event?.knowsEveryRound ?? false) &&
      (entry?.placeAfter.isNotEmpty ?? false);

  bool get _left =>
      _knows &&
      _lastThere != null &&
      // Paired again: they are back, or never left.
      !games.any((g) => g.score == null) &&
      event!.roundsDone - _lastThere! >= 2;

  bool get leftEarly => _left;

  double get _gap => math.max(0, event!.leader!.points - entry!.points);

  /// How the place compares with the seed: 3 far better, 0 as expected, −3
  /// far worse.
  int get _against {
    final entry = this.entry!;
    final up = entry.seed - entry.place;
    final far = up.abs();
    final seedPoints =
        event!.table[math.min(event!.table.length, entry.seed) - 1].points;
    final d = (entry.points - seedPoints).abs();
    final size = d >= 2 && far >= 25
        ? 3
        : d >= 1 && far >= 10
        ? 2
        : far > (d > 0 ? 5 : 20)
        ? 1
        : 0;
    return up < 0 ? -size : size;
  }

  // ---- the color ------------------------------------------------------

  PerformanceTone get tone {
    if (event == null || !games.any((g) => g.score != null && !g.unplayed)) {
      return PerformanceTone.none;
    }
    if (isTeams) return PerformanceTone.none;
    if (isKnockout) {
      final last = _lastDecided;
      if (last == null) return PerformanceTone.none;
      if (last.isTheFinal) {
        return last.won! ? PerformanceTone.gold : PerformanceTone.silver;
      }
      if (last.isPlacement) {
        return !last.won!
            ? PerformanceTone.none
            : last.playsFor == 3
            ? PerformanceTone.bronze
            : PerformanceTone.win;
      }
      return last.won! ? PerformanceTone.win : PerformanceTone.none;
    }
    final entry = this.entry;
    if (entry == null) return PerformanceTone.none;
    // After a round or two half of the field is level on points.
    if (live && event!.roundsDone < 3) return PerformanceTone.none;
    if (entry.place <= 3 && event!.table.length > 3) {
      // The medals are given out later, in the knockout.
      if (event!.decidedIn != null) return PerformanceTone.win;
      return switch (entry.place) {
        1 => PerformanceTone.gold,
        2 => PerformanceTone.silver,
        _ => PerformanceTone.bronze,
      };
    }
    if (entry.place == 1) return PerformanceTone.gold;
    return _against >= 1 &&
            entry.seed - entry.place >= math.max(5, .15 * event!.table.length)
        ? PerformanceTone.win
        : PerformanceTone.none;
  }

  // ---- the tabs -------------------------------------------------------

  bool get _hasShelfGames => games.any(
    (game) =>
        (game.counts && game.moves != null && game.game.hasStarted) ||
        (game.isPlaying && (game.game.fen ?? '').isNotEmpty),
  );

  bool get _hasTowerGames =>
      games.any((g) => g.score != null && !g.isDecider && g.expected != null);

  late final List<PerformanceTab> tabs = [
    if (isKnockout) PerformanceTab.stage,
    PerformanceTab.rating,
    if (steps.isNotEmpty) PerformanceTab.place,
    if (_hasShelfGames) PerformanceTab.games,
    if (performance != null && _hasTowerGames) PerformanceTab.performance,
  ];

  String tabValue(PerformanceTab tab, {bool estimate = false}) {
    final about = estimate ? '≈' : '';
    return switch (tab) {
      PerformanceTab.rating =>
        ratingDiff == null
            ? '–'
            : '$about${ratingDiff == 0 ? '±0' : performanceSigned(ratingDiff!)}',
      PerformanceTab.place => storyPlace(entry!.place),
      PerformanceTab.stage => _stageValue,
      PerformanceTab.games =>
        score == null || (scoreGames ?? 0) > 0 && !isInPoints
            ? scoreText
            : '$scoreText pts',
      PerformanceTab.performance =>
        performance == null ? '–' : '$about$performance',
    };
  }

  /// The score is not a share of the games: three points for a win.
  bool get isInPoints {
    final score = this.score ?? 0;
    final of = scoreGames ?? 0;
    if (score > of) return true;
    if (!(event?.hasOwnPoints ?? false)) return false;
    var results = 0.0;
    var missing = of;
    for (final game in games) {
      if (game.score == null) continue;
      results += game.score!;
      missing--;
    }
    // A game that is not here may have been won: up to a point each, the
    // score is still a share of the games.
    return score - results - math.max(0, missing) > .01;
  }

  /// "9.5 of 13"; an event that gives three points for a win has only
  /// "16.5" to say.
  String get scoreText {
    final score = this.score;
    final of = scoreGames;
    if (score == null) return '–';
    if (of == null || of == 0 || isInPoints) return performancePoints(score);
    return '${performancePoints(score)} of $of';
  }

  // ---- a knockout -----------------------------------------------------

  late final List<PerformanceMatch> matches = _readMatches();

  List<PerformanceMatch> _readMatches() {
    final bracket = event?.bracket;
    if (event?.kind != PerformanceEventKind.knockout || bracket == null) {
      return const [];
    }
    final byId = {for (final game in games) game.game.gameId: game};
    final found = <PerformanceMatch>[];
    for (final stage in bracket.stages) {
      final placement = _isPlacement(stage.label);
      for (final match in stage.matches) {
        if (match.isProjected) continue;
        final mine = [for (final id in match.sourceGameIds) ?byId.remove(id)]
          ..sort((a, b) => a.index.compareTo(b.index));
        if (mine.isEmpty) continue;
        final me = _isMe(match.participant1.name, match.participant1.fideId)
            ? match.participant1
            : match.participant2;
        final winner = match.winner;
        bool? won = winner == null ? null : winner == me;
        if (won == null && !match.isLive && _isOver(mine)) {
          final margin = mine.fold<double>(0, (sum, g) => sum + g.score! - .5);
          if (margin != 0) won = margin > 0;
        }
        found.add(
          PerformanceMatch(
            stage: _stageName(stage.label),
            games: mine,
            won: won,
            isLive: match.isLive || mine.any((g) => g.isPlaying),
            isPlacement: placement,
            playsFor: placement ? _playsFor(stage.label) : null,
            isTheFinal:
                _isFinal(stage.label) &&
                stage.matches.where((m) => !m.isProjected).length == 1,
          ),
        );
      }
    }
    // Stages can come in the order they were written down, not played.
    found.sort((a, b) {
      final by = (_size(b.stage) ?? 0).compareTo(_size(a.stage) ?? 0);
      return _size(a.stage) != null && _size(b.stage) != null && by != 0
          ? by
          : a.games.first.index.compareTo(b.games.first.index);
    });
    // Whoever plays on has won the match before.
    for (var i = 0; i < found.length - 1; i++) {
      final match = found[i];
      if (match.won != null ||
          match.isLive ||
          found[i + 1].isPlacement ||
          match.stage == found[i + 1].stage) {
        continue;
      }
      // A double elimination lets the loser play on, one bracket down.
      if (match.mine < match.theirs) {
        if (_isLower(found[i + 1].stage)) found[i] = match.decided(false);
      } else {
        found[i] = match.decided(true);
      }
    }
    return found;
  }

  /// A match of many games in one sitting has no winner on file until the
  /// organizer confirms it. Half a day after its last move it is over all the
  /// same. One game a day is a different match: a lead there decides nothing.
  bool _isOver(List<PerformanceGame> match) {
    if (match.any((g) => g.score == null)) return false;
    if (finished) return true;
    final now = event?.readAt;
    if (now == null || match.length < 4) return false;
    if (match.map((g) => g.game.roundId).toSet().length > 1) return false;
    return match.every(
      (g) =>
          g.game.lastMoveTime != null &&
          now.difference(g.game.lastMoveTime!).inHours >= 12,
    );
  }

  bool _isMe(String name, int? id) => (id ?? 0) > 0 && (fideId ?? 0) > 0
      ? id == fideId
      : performancePlainName(name) == performancePlainName(player);

  /// "Semifinal 2" is one of the semifinals.
  static String _stageName(String stage) {
    final match = _stageQuarterSemiRegex.firstMatch(stage.trim());
    return match == null ? stage : '${_cap(match[1]!.toLowerCase())}finals';
  }

  /// How many players are left in a stage; null for "Round 3".
  static int? _size(String stage) {
    final s = stage.toLowerCase();
    if (_isPlacement(stage)) return 1;
    if (_isFinal(stage)) return 2;
    if (s.startsWith('semi')) return 4;
    if (s.startsWith('quarter')) return 8;
    final of = _roundOfRegex.firstMatch(s);
    return of == null ? null : int.parse(of[1]!);
  }

  static bool _isFinal(String stage) => _finalStageRegex.hasMatch(stage.trim());

  static bool _isPlacement(String stage) =>
      _placementStageRegex.hasMatch(stage);

  static bool _isLower(String stage) => _lowerBracketRegex.hasMatch(stage);

  /// "Third Place" → 3, "5th Place Match" → 5, "7th/8th place" → 7. A longer
  /// range ("5th-8th place") is a stage on the way, not the match for 5th.
  static int? _playsFor(String stage) {
    if (_thirdWordRegex.hasMatch(stage)) return 3;
    final places = [
      for (final match in _ordinalPlaceRegex.allMatches(stage))
        int.parse(match[1]!),
    ];
    return switch (places) {
      [final place] => place,
      [final place, final next] when next == place + 1 => place,
      _ => null,
    };
  }

  PerformanceMatch? get _lastDecided =>
      matches.where((m) => m.won != null).lastOrNull;

  /// The stage a winner goes on to; null after the last one.
  String? get nextStage {
    final last = matches.lastOrNull;
    if (last == null || last.won != true || last.isPlacement) return null;
    if (_isFinal(last.stage)) return null;
    final known = switch (_size(last.stage)) {
      4 => 'Final',
      8 => 'Semifinals',
      16 => 'Quarterfinals',
      final int size => 'Round of ${size ~/ 2}',
      null => null,
    };
    if (known != null) return known;
    final stages = event!.bracket!.stages;
    final at = stages.indexWhere((s) => s.label == last.stage);
    for (final stage in stages.skip(at + 1)) {
      if (!_isPlacement(stage.label)) return _stageName(stage.label);
    }
    return null;
  }

  static String _short(String stage) {
    final s = stage.toLowerCase();
    if (_isFinal(stage)) return 'Final';
    if (s.contains('semi')) return 'Last 4';
    if (s.contains('quarter')) return 'Last 8';
    final of = _roundOfRegex.firstMatch(s);
    return of == null ? stage : 'Last ${of[1]}';
  }

  static String _said(String stage) {
    final s = stage.toLowerCase();
    if (_isFinal(stage)) return 'the final';
    if (s == 'semifinal' || s == 'quarterfinal') return 'the ${s}s';
    return _numberedStageRegex.hasMatch(s) ? s : 'the $s';
  }

  String get _stageValue {
    final last = matches.last;
    if (last.isTheFinal && last.won != null) {
      return last.won! ? '1st' : '2nd';
    }
    if (last.playsFor case final place? when last.won != null) {
      return storyPlace(last.won! ? place : place + 1);
    }
    return _short(nextStage ?? last.stage);
  }

  // ---- the headline ---------------------------------------------------

  late final PerformanceHeadline? headline = _sayIt();

  PerformanceHeadline? _sayIt() {
    final event = this.event;
    if (event == null) return _sayScore();
    final short = shortEventName(event.name);
    final named = short.isEmpty || short.length > 30
        ? 'the event'
        : eventInSentence(short);
    if (isKnockout) return _sayKnockout(named);
    if (isTeams || entry == null || !allGames) return _sayScore();

    final entry_ = entry!;
    if (notBegun) {
      final seed = entry_.seed == 1 ? 'top' : storyPlace(entry_.seed);
      return games.any((g) => g.isPlaying)
          ? PerformanceHeadline(['Plays the first game,'], ['as the $seed seed'])
          : PerformanceHeadline(
              ['Starts as the $seed seed'],
              ['of ${event.table.length} players'],
            );
    }
    final left = event.roundsLeft;
    final pl = storyPlace(entry_.place);
    final togo = left == null || left == 0
        ? null
        // Two players play the games of one match.
        : '${_many(left, event.table.length == 2 ? 'game' : 'round')} to go';
    final of = event.table.length;
    if (_knows) {
      if (_played.isEmpty && games.every((g) => !g.isPlaying)) {
        return PerformanceHeadline(
          [live ? 'Has not played' : 'Did not play'],
          ['in $named', 'in the event'],
        );
      }
      if (_left) {
        final last = _lastThere!;
        return live
            ? PerformanceHeadline(['Has not played'], ['since round $last'])
            : PerformanceHeadline(
                ['Left after ${_many(last, 'round')}'],
                [
                  entry_.points == 0
                      ? 'without a point'
                      : 'with ${performanceGap(entry_.points)}',
                ],
              );
      }
      if (_played.isNotEmpty &&
          event.roundsDone - (_lastPlayed ?? event.roundsDone) == 1 &&
          steps.lastOrNull?.game == null &&
          !(steps.lastOrNull?.bye ?? false) &&
          entry_.place > 3) {
        return live
            ? PerformanceHeadline(
                ['Missed round ${event.roundsDone}'],
                ['and is now $pl'],
              )
            : PerformanceHeadline(
                ['Missed the last round'],
                ['and finished $pl'],
              );
      }
    }
    if (score == null && _played.isEmpty) return null;
    final seeded = 'as the ${storyPlace(entry_.seed)} seed';
    final sharing = [
      for (final other in event.table)
        if (other.key != entry_.key && other.place == entry_.place) other,
    ];
    if (finished && event.decidedIn != null && entry_.place <= 3) {
      return PerformanceHeadline(
        ['Finished $pl,'],
        ['before ${event.decidedIn}'],
      );
    }
    if (finished && entry_.place == 1 && sharing.isNotEmpty) {
      return PerformanceHeadline(
        ['Shared first,'],
        [
          if (sharing.length == 1) 'with ${storySurname(sharing.first.name)}',
          'with ${_many(sharing.length, 'other')}',
        ],
      );
    }
    if (finished && entry_.place == 1) {
      return PerformanceHeadline(
        ['Won $named', 'Won the event'],
        [entry_.seed == 1 ? 'as the top seed' : seeded],
      );
    }
    final gap = _gap;
    final leader = event.leader!;
    final others = [
      for (final other in event.table)
        if (other.key != entry_.key && other.points == entry_.points) other,
    ];
    if (live && gap == 0) {
      final second = event.table.length < 2 ? null : event.table[1].points;
      final ahead = second == null || others.isNotEmpty
          ? 0.0
          : entry_.points - second;
      if (ahead > 0) {
        return PerformanceHeadline(
          ['Leads by ${performanceGap(ahead)}${togo == null ? '' : ','}'],
          [togo ?? 'in $named'],
        );
      }
      final n = others.length;
      final crowd = n == 1 ? 'one other' : '${_number(n)} others';
      return PerformanceHeadline(
        ['Shares the lead,'],
        [
          if (n == 1) 'level with ${storySurname(others.first.name)}',
          if (n == 2)
            'level with ${storySurname(others[0].name)}'
                ' and ${storySurname(others[1].name)}',
          'level with $crowd',
        ],
      );
    }
    if (finished && entry_.place <= 3) {
      final them = storySurname(leader.name);
      return PerformanceHeadline(
        ['Came ${entry_.place == 2 ? 'second' : 'third'},'],
        gap > 0
            ? [
                '${performanceGap(gap)} behind $them',
                '${performanceGap(gap)} behind',
              ]
            : ['level with $them on points', 'level with the winner'],
      );
    }
    final size = _against;
    if (live &&
        left != null &&
        gap <= math.min(left, math.max(.5, math.min(2, left / 3)))) {
      return PerformanceHeadline(
        ['${_cap(performanceGap(gap))} off the lead${size == 3 ? '' : ','}'],
        [size == 3 ? seeded : togo ?? '$pl of $of'],
      );
    }
    if (finished && entry_.place <= 20 && entry_.place * 2 <= of + 1) {
      return PerformanceHeadline(
        ['Finished $pl,'],
        size.abs() >= 2
            ? ['seeded ${storyPlace(entry_.seed)}']
            : gap > 0
            ? [
                if (event.decidedIn == null)
                  '${performanceGap(gap)} behind the winner',
                '${performanceGap(gap)} behind first',
              ]
            : [
                event.decidedIn == null
                    ? 'level with the winner'
                    : 'level with first',
              ],
      );
    }
    if (entry_.seed == entry_.place) {
      return PerformanceHeadline(
        [live ? 'Just where seeded,' : 'Exactly where seeded,'],
        ['$pl of $of'],
      );
    }
    return PerformanceHeadline(
      ['${live ? 'Now' : 'Finished'} $pl,'],
      [
        switch (size) {
          3 => 'far better than expected',
          2 => 'better than the seeding',
          1 => 'a little above the seeding',
          0 => 'close to the seeding',
          -1 => 'a little below the seeding',
          -2 => 'short of the seeding',
          _ => live ? 'a hard event so far' : 'a hard tournament',
        },
      ],
    );
  }

  PerformanceHeadline? _sayScore() {
    final score = this.score;
    final of = scoreGames;
    if (score == null || of == null || of == 0) return null;
    final club = team?.trim() ?? '';
    return PerformanceHeadline(
      [
        isInPoints
            ? '${performancePoints(score)} points'
            : '${performancePoints(score)} from ${_count(of, 'game')}',
      ],
      [
        if (isTeams && club.isNotEmpty) 'for ${_theTeam(club)}',
        if (performance != null) 'a performance of $performance',
        if (isInPoints) 'from ${_count(of, 'game')}' else 'in the event',
      ].take(1).toList(),
    );
  }

  static String _theTeam(String team) {
    final name = team.replaceFirst(' of America', '');
    return const {
          'United States',
          'USA',
          'Netherlands',
          'Philippines',
          'Czech Republic',
          'United Arab Emirates',
          'Faroe Islands',
          'Dominican Republic',
          'Maldives',
          'Bahamas',
        }.contains(name)
        ? 'the $name'
        : name;
  }

  PerformanceHeadline _sayKnockout(String named) {
    final last = matches.last;
    final won = matches.where((m) => m.won == true).length;
    final wins = '${_many(won, 'match', 'matches')} won';
    final them = storySurname(last.opponent.name);
    final result =
        '${performancePoints(last.mine)}–${performancePoints(last.theirs)}';
    // Points can weigh more than games: then the games' score says nothing.
    final agrees = last.won == null || last.won == (last.mine > last.theirs);
    if (last.won != null && _isFinal(last.stage) && !last.isTheFinal) {
      return PerformanceHeadline(
        ['${last.won! ? 'Beat' : 'Lost to'} $them,'],
        [agrees ? '$result in the finals' : 'in the finals'],
      );
    }
    if (last.won == true) {
      if (last.isTheFinal) {
        return PerformanceHeadline(['Won $named', 'Won the event'], [wins]);
      }
      if (last.isPlacement) {
        final place = last.playsFor;
        return PerformanceHeadline(
          [
            place == null
                ? 'Beat $them,'
                : place == 3
                ? 'Came third,'
                : 'Finished ${storyPlace(place)},',
          ],
          [
            place == null
                ? (agrees ? '$result in the last match' : 'in the last match')
                : agrees
                ? '$result against $them'
                : 'ahead of $them',
          ],
        );
      }
      final next = nextStage;
      return PerformanceHeadline(
        [
          next != null
              ? 'Into ${_said(next)},'
              : agrees
              ? 'Beat $them $result,'
              : 'Beat $them,',
        ],
        [wins],
      );
    }
    if (last.won == false) {
      if (last.isTheFinal) {
        return PerformanceHeadline(
          ['Came second,'],
          [
            if (agrees) '$result against $them in the final',
            'lost the final to $them',
            'lost the final',
          ],
        );
      }
      if (last.isPlacement) {
        final place = last.playsFor;
        return PerformanceHeadline(
          [
            place == null
                ? 'Lost to $them,'
                : place == 3
                ? 'Came fourth,'
                : 'Finished ${storyPlace(place + 1)},',
          ],
          [
            place == null
                ? (agrees ? '$result in the last match' : 'in the last match')
                : agrees
                ? '$result against $them'
                : 'behind $them',
          ],
        );
      }
      return PerformanceHeadline(
        ['Out in ${_said(last.stage)},'],
        [
          won > 0
              ? wins
              : agrees
              ? '$result against $them'
              : 'against $them',
        ],
      );
    }
    final ahead = last.mine - last.theirs;
    return PerformanceHeadline(
      ['In ${_said(last.stage)},'],
      [
        if (!last.hasStarted)
          'against $them'
        else if (ahead == 0)
          'level with $them, $result'
        else
          '$result against $them',
      ],
    );
  }

  // ---- the games, and why each deserves the time ----------------------

  /// Best first; a game being played comes before everything.
  late final List<PerformanceGame> shelf = _study();

  static const _again = .55;

  List<PerformanceGame> _study() {
    final seen = <String>{};
    final list = [
      for (final game in games)
        if (game.counts &&
            game.moves != null &&
            game.game.hasStarted &&
            seen.add(game.game.gameId))
          game,
    ];
    final playing = [
      for (final game in games)
        if (game.isPlaying && (game.game.fen ?? '').isNotEmpty) game,
    ];
    if (list.isEmpty) return playing;

    PerformanceGame? top(
      Iterable<PerformanceGame> from,
      num Function(PerformanceGame) f,
    ) {
      final all = from.toList();
      if (all.length < 2) return null;
      return all.reduce((a, b) => f(b) > f(a) ? b : a);
    }

    int slow(PerformanceGame g) => g.myClock == null || g.opponentClock == null
        ? 1 << 20
        : math.max(g.myClock!, g.opponentClock!);

    final event = this.event;
    final table = event?.table ?? const <PerformanceEntry>[];
    final wins = list.where((g) => g.score == 1);
    final longest = top(list, (g) => g.moves!);
    final quickest = top(wins, (g) => -g.moves!);
    final strongest = top(list, (g) => g.opponentRating);
    final tightest = top(list, (g) => -slow(g));
    final last = list.last;
    // "Both nearly out of time" is 15 seconds in blitz, 40 in a longer game.
    final low = list.any((g) => g.game.isBlitzGame) ? 15 : 40;
    final lastCall =
        finished && last.round != null && last.round == event?.totalRounds;

    for (final g in list) {
      final them = g.surname;
      final reasons = <PerformanceReason>[];
      void add(
        String kind,
        num weight,
        String long, {
        required String short,
        String? also,
      }) => reasons.add(
        PerformanceReason(
          kind,
          weight.toDouble(),
          long,
          short: short,
          also: also,
        ),
      );
      final beat = switch (g.score) {
        1 => 'Beat',
        0 => 'Lost to',
        _ => 'Drew with',
      };
      final now = g.placeAfter, before = g.placeBefore;
      final up = now != null && before != null ? before - now : 0;
      final round = g.round ?? 0;
      if (lastCall && identical(g, last) && now == 1) {
        add(
          'place',
          100,
          before != null && before > 1
              ? '${storyPlace(before)} before this game, 1st after it'
              : 'The last round, with 1st place to hold',
          short: 'For 1st place',
        );
      } else if (lastCall &&
          identical(g, last) &&
          g.score == 1 &&
          now != null &&
          now <= 20 &&
          up > 0) {
        add(
          'place',
          52,
          'From ${storyPlace(before!)} to ${storyPlace(now)} in the last round',
          short: 'Up to ${storyPlace(now)}',
          also: 'Up from ${storyPlace(before)} to ${storyPlace(now)}.',
        );
      }
      if (!identical(g, last) &&
          g.score == 1 &&
          now == 1 &&
          (before ?? 0) > 1 &&
          round > 2) {
        add(
          'lead',
          45 + 3.5 * round,
          'This win put $surname in first place',
          short: 'Took the lead',
          also: 'Took the lead.',
        );
      }
      final gap = g.gap;
      if (g.score == 1 && gap >= 40) {
        add(
          'upset',
          26 + gap / 5,
          'Beat a player rated $gap points higher',
          short: 'Rated $gap higher',
          also: 'Opponent rated $gap points higher.',
        );
      }
      if (g.score == .5 && gap >= 90) {
        add(
          'held',
          16 + gap / 6,
          'Drew with a player rated $gap points higher',
          short: 'Rated $gap higher',
          also: 'Opponent rated $gap points higher.',
        );
      }
      if (g.score == 0 && gap <= -150) {
        add(
          'slip',
          8 - gap / 10,
          'An upset: $them is rated ${-gap} points lower',
          short: 'Rated ${-gap} lower',
          also: 'Opponent rated ${-gap} points lower.',
        );
      }
      final rival = g.opponentEntry;
      if (rival != null && table.length > 6 && rival.place <= 3) {
        final pl = storyPlace(rival.place);
        final first = rival.place == 1;
        add(
          'rival',
          38 - rival.place * 3,
          '$beat $them, ${live
              ? first
                    ? 'who leads the event'
                    : 'now $pl'
              : first
              ? event!.decidedIn == null
                    ? 'who won the event'
                    : 'who finished first'
              : 'who finished $pl'}',
          short: live
              ? first
                    ? 'The leader'
                    : '$them is $pl'
              : first && event!.decidedIn == null
              ? 'The winner'
              : '$them came $pl',
          also: live ? '$them is now $pl.' : '$them finished $pl.',
        );
      }
      if (rival != null && table.length > 12 && rival.seed <= 5) {
        final seed = rival.seed == 1 ? 'top' : storyPlace(rival.seed);
        add(
          'names',
          35 - rival.seed,
          '$beat the $seed seed, rated ${g.opponentRating}',
          short: 'The $seed seed',
          also: '$them was the $seed seed.',
        );
      } else if (identical(g, strongest) && g.opponentRating > 0) {
        add(
          'names',
          20,
          'The highest-rated opponent, ${g.opponentRating}',
          short: 'The highest rated',
          also: 'The highest-rated opponent here.',
        );
      }
      if (identical(g, longest)) {
        add(
          'longest',
          24 + g.moves! / 10,
          '${g.moves} moves, the longest of the ${list.length} games',
          short: 'The longest',
          also: 'The longest of the ${list.length} games.',
        );
      }
      final clock = slow(g);
      if (clock <= low) {
        final less = math.min(g.myClock!, g.opponentClock!);
        add(
          'time',
          (identical(g, tightest) ? 30 : 20) + (clock <= low / 2 ? 6 : 0),
          'Both nearly out of time: $clock and $less seconds left',
          short: 'Both under ${((clock + 1) / 5).ceil() * 5} seconds',
          also: 'Clocks at the end: $clock and $less seconds.',
        );
      }
      if (g.mate) {
        add(
          'mate',
          32,
          g.score == 1 ? '$surname gave checkmate' : 'It ended in checkmate',
          short: 'Checkmate',
        );
      }
      if (g.pieces == 2) {
        add(
          'bare',
          27,
          'Played on until only the two kings were left',
          short: 'Only kings left',
          also: 'Only the two kings were left.',
        );
      }
      if (identical(g, quickest) && g.moves! <= 40) {
        add(
          'quick',
          26,
          'Won in ${g.moves} moves, the quickest win here',
          short: 'The quickest win',
          also: 'The quickest win here.',
        );
      }
      if (!isKnockout && identical(g, wins.firstOrNull) && round > 3) {
        add(
          'first',
          31,
          'The first win of the event, in round $round',
          short: 'The first win',
          also: 'The first win of the event.',
        );
      }
      if (g.score == 1 && up >= 10 && round > 3 && now! < 60) {
        add(
          'climb',
          20 + up / 2,
          'Up $up places with this win, to ${storyPlace(now)}',
          short: 'Up to ${storyPlace(now)}',
          also: 'Up $up places, to ${storyPlace(now)}.',
        );
      }
      g.reasons = reasons;
    }

    // Strongest first. A kind of reason counts for less each time it has been
    // used, so the shelf does not repeat itself.
    final used = <String, int>{};
    final decay = <double>[1.0];
    double decayFor(int count) {
      while (decay.length <= count) {
        decay.add(decay.last * _again);
      }
      return decay[count];
    }

    double worth(PerformanceReason r) => r.weight * decayFor(used[r.kind] ?? 0);

    final baseValues = List<double>.generate(
      list.length,
      (i) => (list[i].score ?? 0) * 8 + list[i].gap / 60,
      growable: false,
    );
    final byKind = <String, List<int>>{};
    for (var i = 0; i < list.length; i++) {
      for (final r in list[i].reasons) {
        (byKind[r.kind] ??= <int>[]).add(i);
      }
    }

    double computeValue(int index) {
      final reasons = list[index].reasons;
      if (reasons.isEmpty) return baseValues[index];
      var maxWeight = 0.0;
      var totalWeight = 0.0;
      for (final r in reasons) {
        final w = worth(r);
        if (w > maxWeight) maxWeight = w;
        totalWeight += w;
      }
      // Equivalent to maxWeight + 0.3 * (totalWeight - maxWeight).
      return 0.7 * maxWeight + 0.3 * totalWeight + baseValues[index];
    }

    final cachedValues = List<double>.generate(
      list.length,
      computeValue,
      growable: false,
    );
    final picked = List<bool>.filled(list.length, false, growable: false);
    final best = <PerformanceGame>[];
    for (var step = 0; step < list.length; step++) {
      var bestIndex = -1;
      var bestValue = double.negativeInfinity;
      for (var i = 0; i < list.length; i++) {
        if (picked[i]) continue;
        final v = cachedValues[i];
        if (bestIndex < 0 || v > bestValue) {
          bestIndex = i;
          bestValue = v;
        }
      }
      picked[bestIndex] = true;
      final g = list[bestIndex];
      PerformanceReason? pick;
      var pickWorth = double.negativeInfinity;
      for (final r in g.reasons) {
        final w = worth(r);
        if (pick == null || w > pickWorth) {
          pick = r;
          pickWorth = w;
        }
      }
      g.pick = pick;
      if (pick != null) {
        g.faint = pickWorth < 13;
        used[pick.kind] = (used[pick.kind] ?? 0) + 1;
        final affected = byKind[pick.kind];
        if (affected != null) {
          for (final idx in affected) {
            if (!picked[idx]) cachedValues[idx] = computeValue(idx);
          }
        }
      }
      best.add(g);
    }
    // A nearly empty board does not get the big place while a fuller one has
    // a good reason.
    if (best.first.pieces <= 5) {
      final at = best.indexWhere(
        (g) => g.pieces > 5 && g.pick != null && !g.faint,
      );
      if (at > 0) best.insert(0, best.removeAt(at));
    }
    _tellApart(list);
    return [...playing, ...best];
  }

  /// No two boards say the same. Where they would, the later game of the
  /// event keeps the sentence and the earlier one says it shorter, gives
  /// another reason of its own, or says how it went and in which round.
  static void _tellApart(List<PerformanceGame> list) {
    final said = <String>{};
    for (final g in list.reversed) {
      final others = [
        for (final r in g.reasons)
          if (!identical(r, g.pick)) r,
      ]..sort((a, b) => b.weight.compareTo(a.weight));
      final did = inMoves(g).split(' ').first;
      final title = g.title.toLowerCase();
      final against = g.score == 1
          ? 'Beat'
          : g.score == 0
          ? 'Lost to'
          : 'Drew with';
      final ways = <(String, PerformanceReason?)>[
        if (g.pick case final pick?) ...[
          (pick.long, pick),
          (pick.short, pick),
        ] else
          (inMoves(g), null),
        for (final r in others) (r.long, r),
        if (title.isNotEmpty) ('$did in $title', null),
        ('$against ${g.surname}${title.isEmpty ? '' : ' in $title'}', null),
      ];
      final (words, from) = ways.firstWhere(
        (way) => !said.contains(way.$1),
        orElse: () => ways.last,
      );
      said.add(words);
      g
        ..words = words
        ..wordsFrom = from;
    }
  }

  /// "Won in 48 moves".
  static String inMoves(PerformanceGame g) {
    final did = switch (g.score) {
      1 => 'Won',
      0 => 'Lost',
      _ => 'Drew',
    };
    return g.moves == null ? did : '$did in ${_count(g.moves!, 'move')}';
  }

  /// The headline under a big board.
  static String says(PerformanceGame g) => g.isPlaying
      ? 'Playing now'
      : g.words ?? g.pick?.long ?? inMoves(g);

  /// The quiet line under it: what the headline has not said yet.
  static String facts(PerformanceGame g, {bool lead = false}) {
    if (g.isPlaying) return '${g.title}, against ${g.surname}';
    final said = says(g);
    final told = _factsLeadOutcomeRegex.hasMatch(said);
    final counted = said.contains('${g.moves} move');
    final what = g.mate && !said.contains('checkmate')
        ? '${g.score == 1 ? 'Won by' : 'Lost to'} checkmate'
              ' in ${g.moves} moves'
        : told
        ? (counted ? '' : _count(g.moves!, 'move'))
        : counted
        ? inMoves(g).split(' ').first
        : inMoves(g);
    final lower = said.toLowerCase();
    final round =
        lower.contains(_factsRoundRegex) ||
            g.title.isNotEmpty && lower.contains(g.title.toLowerCase())
        ? ''
        : g.title.toLowerCase();
    final line = _cap([what, round].where((t) => t.isNotEmpty).join(', '));
    if (!lead) return line;
    final others = [
      for (final r in g.reasons)
        if (r.also != null && !identical(r, g.wordsFrom)) r,
    ]..sort((a, b) => b.weight.compareTo(a.weight));
    if (others.isEmpty) return line;
    return line.isEmpty ? others.first.also! : '$line. ${others.first.also}';
  }

  // ---- the points against the ratings ---------------------------------

  static const _near = .25;

  late final PerformanceTower tower = _build();

  PerformanceTower _build() {
    final rungs = <PerformanceRung>[];
    var cum = 0.0, scored = 0.0, expected = 0.0;
    var count = 0;
    final ratings = <int>{};
    final byRound = !isKnockout && _knows && allGames;
    var next = 1;
    var side = 0;
    final walked = <(double, double, PerformanceGame?, int?)>[];
    for (final g in games) {
      if (g.score == null || g.isDecider) continue;
      if (byRound && g.round != null) {
        for (; next < g.round!; next++) {
          walked.add((cum, cum, null, next));
        }
        next = math.max(next, g.round! + 1);
      }
      final e = g.expected;
      final from = cum;
      if (e != null) {
        cum += g.score! - e;
        scored += g.score!;
        expected += e;
        ratings.add(g.myRating);
        count++;
      }
      walked.add((from, cum, g, g.round));
    }
    // Names stand on the side where the tower is not.
    side = cum < 0 ? -1 : 1;
    for (final (_, to, _, _) in walked) {
      if (to.abs() > _near) {
        side = to < 0 ? -1 : 1;
        break;
      }
    }
    for (final (from, to, game, round) in walked) {
      if (to > _near) {
        side = 1;
      } else if (to < -_near) {
        side = -1;
      }
      rungs.add(
        PerformanceRung(
          from: from,
          to: to,
          side: side,
          game: game,
          round: round,
        ),
      );
    }
    final difference =
        ((scored - double.parse(expected.toStringAsFixed(1))) * 10).round() /
        10;
    return PerformanceTower(
      rungs: rungs,
      scored: scored,
      expected: expected,
      games: count,
      rating: ratings.length == 1 ? ratings.single : null,
      standing: _standing(cum, difference),
    );
  }

  String _standing(double mine, double difference) {
    if (!_knows || isKnockout || isTeams || !allGames) return '';
    final others = [
      for (final other in event!.table)
        if (other.key != entry?.key && other.surplus != null) other.surplus!,
    ];
    if (others.length < 5 || difference.abs() < .1) return '';
    final more = others.where((v) => v > mine).length;
    final less = others.where((v) => v < mine).length;
    if (difference > 0) {
      if (more == 0) return 'the most of all ${others.length + 1}';
      if (more < 10 && more * 4 < others.length) {
        return '${storyPlace(more + 1)} most of all ${others.length + 1}';
      }
      return less >= 10 ? 'more than $less others' : '';
    }
    return less >= 10 ? '$less others ${live ? 'are' : 'were'} lower' : '';
  }

  // ---- the end of the path --------------------------------------------

  /// "10 points from 13 rounds, one point clear".
  String? get pathScore {
    if (steps.isEmpty) return null;
    final entry = this.entry!;
    // The table already has what was scored in the round still being played.
    final scored = live && !_left && steps.length <= entry.pointsAfter.length
        ? entry.pointsAfter[steps.length - 1]
        : entry.points;
    final points =
        '${scored == .5 ? 'Half a point' : '${performancePoints(scored)} '
                  '${scored == 1 ? 'point' : 'points'}'}'
        ' from ${_count(steps.length, 'round')}';
    if (live || _left) return points;
    if (entry.place == 1) {
      final clear = event!.table.length < 2
          ? 0.0
          : entry.points - event!.table[1].points;
      return clear > 0 ? '$points, ${performanceGap(clear)} clear' : points;
    }
    final gap = _gap;
    return gap > 0 && gap <= 3
        ? '$points, ${performanceGap(gap)} behind'
              ' ${storySurname(event!.leader!.name)}'
        : points;
  }

  /// How a tie was settled, or what the points still allow.
  String? get pathNote {
    if (steps.isEmpty || _left) return null;
    final entry = this.entry!;
    final table = event!.table;
    final level = [
      for (final other in table)
        if (other.key != entry.key && other.points == entry.points) other,
    ];
    if (!live) {
      if (level.isEmpty) return null;
      final who = level.length > 3
          ? '${_number(level.length)} others'
          : _list([for (final other in level) storySurname(other.name)]);
      if (level.any((other) => other.place == entry.place)) {
        return 'Level with $who.';
      }
      return 'Level with $who. Tiebreaks put $surname '
          '${entry.place == 1 ? 'first' : storyPlace(entry.place)}.';
    }
    final left = event!.roundsLeft;
    if (left == null || left == 0 || table.length < 2) return null;
    if (entry.place != 1) return null;
    final need = table[1].points + left - entry.points + .5;
    if (need <= 0) return 'Nobody can catch $surname any more.';
    return null;
  }

  static String _list(List<String> names) => names.length < 2
      ? names.join()
      : '${names.take(names.length - 1).join(', ')} and ${names.last}';
}

extension on GamesTourModel {
  bool get isBlitzGame {
    final minutes = _blitzMinutesRegex.firstMatch(timeControlText ?? '')?[0];
    if (minutes != null && minutes.length < 3) return int.parse(minutes) < 10;
    return (fideTimeControl ?? timeControl ?? '').toLowerCase().contains(
      'blitz',
    );
  }
}
