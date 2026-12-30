import 'dart:math' as math;

import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/screens/my_space/widgets/space_player_strip.dart'
    show spaceSurname;
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart'
    show formatPlayerDisplayName;
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart'
    show isUnplayedGame;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';

/// Who a player is inside one event: their FIDE id, else their name.
String eventPlayerKey(PlayerCard player) {
  final id = player.fideId;
  return id != null && id > 0 ? '$id' : player.name.trim().toLowerCase();
}

/// One game of one player: the game, seen from their side.
class EventRound {
  EventRound({
    required this.game,
    required this.meWhite,
    this.number,
    this.startsAt,
    this.hidden = false,
  });

  final GamesTourModel game;
  final bool meWhite;

  /// The round's number, when the event numbers its rounds.
  final int? number;
  final DateTime? startsAt;

  /// The game is over and the reader has No Spoilers on: nothing on the page
  /// may say how it ended.
  final bool hidden;

  PlayerCard get me => meWhite ? game.whitePlayer : game.blackPlayer;
  PlayerCard get opponent => meWhite ? game.blackPlayer : game.whitePlayer;

  /// 1, ½ or 0 for this player; null until the game has a result.
  double? get points => hidden
      ? null
      : switch (game.effectiveGameStatus) {
          GameStatus.draw => 0.5,
          GameStatus.whiteWins => meWhite ? 1 : 0,
          GameStatus.blackWins => meWhite ? 0 : 1,
          _ => null,
        };

  late final bool live =
      !hidden && KnockoutMatchDetector.isMatchPlayGameLive(game);

  /// Decided without a game: a forfeit or a no-show.
  bool get unplayed => !hidden && isUnplayedGame(game);

  /// Whether the game goes into a head to head score.
  bool get counts => !hidden && versusCountsGame(game);

  String get roundName {
    if (number != null) return 'Round $number';
    final slug = KnockoutMatchDetector.formatRoundSlug(game.roundSlug);
    return slug.isEmpty ? 'This round' : slug;
  }
}

/// The games of an event, as the head to head page asks for them.
class HeadToHeadEvent {
  HeadToHeadEvent(
    List<GamesTourModel> games, {
    Map<String, DateTime?> roundStarts = const {},
    bool Function(GamesTourModel game)? hides,
  }) : _starts = roundStarts,
       _hides = hides ?? ((_) => false),
       _games = {},
       players = {} {
    // Read once for each round's name, not for every game and comparison.
    final numbers = <String?, int?>{};
    final natural = <String?, String>{};
    for (final game in games) {
      final slug = game.roundSlug;
      final number = numbers.putIfAbsent(slug, () => _roundNumber(slug));
      natural.putIfAbsent(slug, () => _natural(slug));
      for (final white in const [true, false]) {
        final me = white ? game.whitePlayer : game.blackPlayer;
        final key = eventPlayerKey(me);
        if (key.isEmpty) continue;
        players.putIfAbsent(key, () => me);
        (_games[key] ??= []).add(
          EventRound(
            game: game,
            meWhite: white,
            number: number,
            startsAt: _starts[game.roundId],
            hidden: game.effectiveGameStatus.isFinished && _hides(game),
          ),
        );
      }
    }
    for (final rounds in _games.values) {
      // One round without a start would make the order depend on which two
      // are compared, so starts decide only when every round has one.
      final timed = rounds.every((round) => round.startsAt != null);
      rounds.sort((a, b) {
        final byStart = timed ? a.startsAt!.compareTo(b.startsAt!) : 0;
        return byStart != 0 ? byStart : _inOrder(a, b, natural);
      });
    }
    final surnames = <String, int>{};
    for (final player in players.values) {
      final name = spaceSurname(player.name);
      surnames[name] = (surnames[name] ?? 0) + 1;
    }
    _shared = {
      for (final entry in surnames.entries)
        if (entry.value > 1) entry.key,
    };
    custom = games.any(
      (game) =>
          game.whitePlayer.customPoints != null ||
          game.blackPlayer.customPoints != null,
    );
  }

  HeadToHeadEvent._copy({
    required this._starts,
    required this._hides,
    required this._games,
    required this.players,
    required Set<String> shared,
    required this.custom,
  }) {
    _shared = shared;
  }

  final Map<String, DateTime?> _starts;
  final bool Function(GamesTourModel game) _hides;
  final Map<String, List<EventRound>> _games;
  final Map<String, PlayerCard> players;
  late final Set<String> _shared;

  /// The event counts points its own way (three for a win), so 1, ½ and 0
  /// do not add up to its standings.
  late final bool custom;

  /// Returns a lightweight view with only [updates] replaced, without
  /// rebuilding the rest of a large event.
  HeadToHeadEvent withUpdatedGames(Map<String, GamesTourModel> updates) {
    if (updates.isEmpty) return this;
    final touched = <String>{};
    for (final game in updates.values) {
      final whiteKey = eventPlayerKey(game.whitePlayer);
      final blackKey = eventPlayerKey(game.blackPlayer);
      if (whiteKey.isNotEmpty) touched.add(whiteKey);
      if (blackKey.isNotEmpty) touched.add(blackKey);
    }
    if (touched.isEmpty) return this;
    final nextGames = Map<String, List<EventRound>>.of(_games);
    var changed = false;
    for (final key in touched) {
      final rounds = _games[key];
      if (rounds == null) continue;
      List<EventRound>? copied;
      for (var i = 0; i < rounds.length; i++) {
        final round = rounds[i];
        final updated = updates[round.game.gameId];
        if (updated == null) continue;
        final nextHidden =
            updated.effectiveGameStatus.isFinished && _hides(updated);
        if (identical(updated, round.game) && nextHidden == round.hidden) {
          continue;
        }
        copied ??= [...rounds];
        copied[i] = EventRound(
          game: updated,
          meWhite: round.meWhite,
          number: round.number,
          startsAt: round.startsAt,
          hidden: nextHidden,
        );
      }
      if (copied != null) {
        nextGames[key] = copied;
        changed = true;
      }
    }
    if (!changed) return this;
    return HeadToHeadEvent._copy(
      starts: _starts,
      hides: _hides,
      games: nextGames,
      players: players,
      shared: _shared,
      custom: custom,
    );
  }

  List<EventRound> roundsOf(String key) => _games[key] ?? const [];

  /// The games [a] and [b] play against each other here, first game first.
  List<EventRound> between(String a, String b) =>
      _between[(a, b)] ??= _findBetween(a, b);

  final _between = <(String, String), List<EventRound>>{};

  List<EventRound> _findBetween(String a, String b) {
    final rounds = [
      for (final round in roundsOf(a))
        if (eventPlayerKey(round.opponent) == b) round,
    ];
    if (rounds.length < 2) return rounds;
    final starts = {for (final round in rounds) round.startsAt};
    if (!starts.contains(null) && starts.length == rounds.length) return rounds;
    final byId = {for (final round in rounds) round.game.gameId: round};
    final games = [for (final round in rounds) round.game];
    final ordered = games.map((game) => game.roundId).toSet().length == 1
        ? KnockoutMatchDetector.orderMatchPlayGamesChronologically(games)
        : KnockoutMatchDetector.groupByMatchesAcrossAllRounds(
            games,
          ).values.expand((match) => match);
    return [for (final game in ordered) ?byId[game.gameId]];
  }

  /// The surname, or the whole name where two players share it.
  String shortName(PlayerCard player) {
    final surname = spaceSurname(player.name);
    if (surname.length < 3 || _shared.contains(surname)) {
      return formatPlayerDisplayName(player.name);
    }
    return surname;
  }

  /// Players by their points so far, then by rating.
  List<String> ranked() {
    double points(String key) =>
        roundsOf(key).fold(0, (sum, round) => sum + (round.points ?? 0));
    final keys = players.keys.toList();
    final score = {for (final key in keys) key: points(key)};
    keys.sort((a, b) {
      final byPoints = score[b]!.compareTo(score[a]!);
      if (byPoints != 0) return byPoints;
      final byRating = players[b]!.rating.compareTo(players[a]!.rating);
      return byRating != 0 ? byRating : a.compareTo(b);
    });
    return keys;
  }

  /// The points of [key] up to round [index], or null when they would not
  /// match the event's standings: a round we have no game for, results that
  /// are hidden, or an event with its own points.
  double? pointsUpTo(String key, int index) {
    if (custom) return null;
    var sum = 0.0;
    final rounds = roundsOf(key);
    for (var i = 0; i <= index && i < rounds.length; i++) {
      if (rounds[i].number != i + 1 || rounds[i].hidden) return null;
      sum += rounds[i].points ?? 0;
    }
    return sum;
  }

  static int _inOrder(
    EventRound a,
    EventRound b,
    Map<String?, String> natural,
  ) {
    if (a.number != b.number) {
      return (a.number ?? 9999).compareTo(b.number ?? 9999);
    }
    final aDay = a.game.bucketDate;
    final bDay = b.game.bucketDate;
    if (aDay != null && bDay != null && aDay != bDay) {
      return aDay.compareTo(bDay);
    }
    final bySlug = natural[a.game.roundSlug]!.compareTo(
      natural[b.game.roundSlug]!,
    );
    if (bySlug != 0) return bySlug;
    final byBoard = (a.game.boardNr ?? 9999).compareTo(b.game.boardNr ?? 9999);
    return byBoard != 0 ? byBoard : a.game.gameId.compareTo(b.game.gameId);
  }

  static final _digits = RegExp(r'\d+');
  static final _round = RegExp(r'\bround[-_\s]*(\d+)\b', caseSensitive: false);

  /// A round's name with its numbers written so that they sort as numbers.
  static String _natural(String? slug) =>
      (slug ?? '').replaceAllMapped(_digits, (m) => m[0]!.padLeft(4, '0'));

  static int? _roundNumber(String? slug) =>
      int.tryParse(_round.firstMatch(slug ?? '')?.group(1) ?? '');
}

/// The score of two players: what they played before, and what the games on
/// screen added to it.
class HeadToHeadHistory {
  const HeadToHeadHistory({
    required this.before,
    required this.added,
    this.since,
    this.last,
    this.classical = const VersusTally(),
  });

  /// [result] holds every game of theirs, [event] the ones they play in this
  /// event and [shown] the part of those the page has reached.
  factory HeadToHeadHistory.of(
    VersusPair pair, {
    required VersusScore score,
    required List<GamesTourModel> games,
    required List<EventRound> event,
    required List<EventRound> shown,
  }) {
    VersusScore scoreOf(Iterable<EventRound> rounds) => VersusScore.of(pair, [
      for (final round in rounds)
        if (versusCountsGame(round.game)) round.game,
    ]);
    DateTime dayOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);
    final here = scoreOf(event);
    final excluded = {for (final round in event) round.game.gameId};
    final gamesById = {for (final game in games) game.gameId};
    // Match finished event rounds that were deduplicated in favor of an
    // archive row so that row is never cited as "Last time...".
    final unmatched = [
      for (final round in event)
        if (round.game.gameStatus.isFinished &&
            !gamesById.contains(round.game.gameId))
          round,
    ];
    if (unmatched.isNotEmpty) {
      final archiveRows = [
        for (final game in games)
          if (game.source == GameSource.gamebase &&
              game.gameStatus.isFinished &&
              !excluded.contains(game.gameId))
            game,
      ];
      var remaining = unmatched;
      for (final near in [true, false]) {
        remaining = remaining.where((round) {
          final played = versusPlayedOn(round.game);
          if (played == null) return false;
          final day = dayOf(played);
          final aWhite = pair.a.holds(round.game.whitePlayer);
          final drawn = round.game.gameStatus == GameStatus.draw;
          final aWon =
              !drawn &&
              (round.game.gameStatus == GameStatus.whiteWins) == aWhite;
          final format = versusBroadcastFormat(round.game);
          final at = archiveRows.indexWhere((row) {
            final rowPlayed = row.lastMoveTime ?? versusPlayedOn(row);
            if (rowPlayed == null) return false;
            final rowAWhite = pair.a.holds(row.whitePlayer);
            final rowDrawn = row.gameStatus == GameStatus.draw;
            final rowAWon =
                !rowDrawn &&
                (row.gameStatus == GameStatus.whiteWins) == rowAWhite;
            if (rowDrawn != drawn || rowAWon != aWon) return false;
            if (rowAWhite != aWhite) return false;
            final apart = dayOf(rowPlayed).difference(day).inDays.abs();
            if (near) return apart <= 1;
            if (apart > 14) return false;
            final rowFormat = versusArchiveFormat(
              timeControl: row.timeControl,
              isOnline: row.isOnline,
              event: row.sectionName,
              canonicalEvent: row.tourSlug,
              eco: row.eco,
            );
            return rowFormat == format;
          });
          if (at < 0) return true;
          excluded.add(archiveRows.removeAt(at).gameId);
          return false;
        }).toList();
      }
    }
    final firstHere = [
      for (final round in event)
        if (versusPlayedOn(round.game) case final day?) dayOf(day),
    ].fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    DateTime? since;
    ({DateTime day, double points})? last;
    for (final game in games) {
      if (excluded.contains(game.gameId) || !game.gameStatus.isFinished) {
        continue;
      }
      final day = versusPlayedOn(game);
      if (day == null) continue;
      if (since == null || day.isBefore(since)) since = day;
      if (firstHere != null && !dayOf(day).isBefore(firstHere)) continue;
      if (last == null || day.isAfter(last.day)) {
        final aWhite = pair.a.holds(game.whitePlayer);
        last = (
          day: day,
          points: game.gameStatus == GameStatus.draw
              ? 0.5
              : (game.gameStatus == GameStatus.whiteWins) == aWhite
              ? 1
              : 0,
        );
      }
    }
    return HeadToHeadHistory(
      before: score.total.without(here.total),
      added: scoreOf(shown.where((round) => !round.hidden)).total,
      since: since,
      last: last,
      classical: (score.byPool['standard'] ?? const VersusTally()).without(
        here.byPool['standard'] ?? const VersusTally(),
      ),
    );
  }

  final VersusTally before;
  final VersusTally added;
  final DateTime? since;

  /// Their last game before this event: its day, and side A's points.
  final ({DateTime day, double points})? last;
  final VersusTally classical;

  VersusTally get total => before + added;
}

/// The share of the points a rating gives [a] against [b], by the Elo table's
/// own formula; null without both ratings.
double? expectedScore(int a, int b) =>
    a <= 0 || b <= 0 ? null : 1 / (1 + math.pow(10, (b - a) / 400));

/// "4½", "0", "½".
String pointsText(double points) {
  final whole = points.floor();
  final half = points - whole >= 0.5;
  return half ? '${whole == 0 ? '' : whole}½' : '$whole';
}

const _low = [
  'no', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', //
  'nine', 'ten',
];

String _count(int n, String one, String many) =>
    '${n < _low.length ? _low[n] : n} ${n == 1 ? one : many}';

String _capital(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// The two lines above the photos for one round of a tournament.
(String, String) roundWords(
  HeadToHeadEvent event,
  EventRound round, {
  required String Function(DateTime at) day,
}) {
  final me = event.shortName(round.me);
  final opponent = event.shortName(round.opponent);
  final meKey = eventPlayerKey(round.me);
  final name = round.roundName;
  final index = event
      .roundsOf(meKey)
      .indexWhere((other) => other.game.gameId == round.game.gameId);
  if (round.hidden) {
    return ('$me v $opponent', '$name. No Spoilers hides the result.');
  }
  final points = round.points;
  if (points == null) {
    if (!round.live) {
      final at = round.startsAt;
      final colour = '$me has ${round.meWhite ? 'White' : 'Black'}.';
      return (
        '$me v $opponent',
        at == null ? '$name. $colour' : '$name, ${day(at)}. $colour',
      );
    }
    final theirs = event.roundsOf(eventPlayerKey(round.opponent));
    final at = theirs.indexWhere(
      (other) => other.game.gameId == round.game.gameId,
    );
    final mine = event.pointsUpTo(meKey, index - 1);
    final other = event.pointsUpTo(eventPlayerKey(round.opponent), at - 1);
    final score = index == 0 || mine == null || other == null
        ? ''
        : mine == other
        ? ' Both have ${pointsText(mine)}.'
        : ' $me has ${pointsText(mine)}, $opponent ${pointsText(other)}.';
    return ('$me v $opponent', '$name, being played now.$score');
  }
  final title = round.unplayed
      ? points == 0
            ? '$me did not play'
            : '$me won without playing'
      : points == 1
      ? '$me beat $opponent'
      : points == 0
      ? '$me lost to $opponent'
      : '$me drew with $opponent';
  final total = event.pointsUpTo(meKey, index);
  final games = index + 1;
  return (
    title,
    total == null
        ? '$name.'
        : '$name: now ${pointsText(total)} from $games '
              '${games == 1 ? 'game' : 'games'}.',
  );
}

/// The two lines above the photos for a match of several games.
///
/// [upTo] is how many of the finished games the page has reached, [won] the
/// side the event itself names as the winner (true for the left one), and
/// [whatIf] a result the reader tries for the game being played.
(String, String) matchWords({
  required String a,
  required String b,
  required List<EventRound> games,
  required int upTo,
  required String Function(int index) label,
  required String Function(DateTime at) day,
  String stage = '',
  bool? won,
  double? whatIf,
}) {
  final played = [
    for (final game in games)
      if (game.points != null) game,
  ];
  final reached = played.take(upTo).toList();
  final aPoints = reached.fold<double>(0, (sum, g) => sum + g.points!);
  final bPoints = reached.length - aPoints;
  String score(double x, double y) => '${pointsText(x)}–${pointsText(y)}';
  String standing(double x, double y) => x == y
      ? 'It is level at ${score(x, y)}.'
      : '${x > y ? a : b} leads ${score(math.max(x, y), math.min(x, y))}.';
  final live = games.indexWhere((game) => game.live);
  final hidden = games.any((game) => game.hidden);

  if (played.isEmpty && live < 0) {
    if (hidden) return ('$a v $b', 'No Spoilers hides the results.');
    final at = games.firstOrNull?.startsAt;
    return (
      '$a meets $b',
      [
            if (stage.isNotEmpty) stage,
            if (at != null) day(at),
          ].join(', ').trim().isEmpty
          ? 'The match has not started.'
          : '${[if (stage.isNotEmpty) stage, if (at != null) day(at)].join(', ')}.',
    );
  }
  if (upTo < played.length) {
    if (upTo == 0) return ('$a v $b', 'Before the first game.');
    final last = reached.last;
    final name = label(games.indexOf(last));
    final points = last.points!;
    return (
      points == 0.5
          ? '$name is a draw'
          : '${points == 1 ? a : b} wins ${_lower(name)}',
      standing(aPoints, bPoints),
    );
  }
  if (live >= 0) {
    if (whatIf != null) {
      final x = aPoints + whatIf;
      final y = bPoints + 1 - whatIf;
      final how = whatIf == 0.5
          ? 'If they draw'
          : 'If ${whatIf == 1 ? a : b} wins';
      return (
        x == y ? 'Then it is level' : 'Then ${x > y ? a : b} leads',
        '$how ${_lower(label(live))}, it is ${score(math.max(x, y), math.min(x, y))}.',
      );
    }
    return (
      '${label(live)} is being played',
      played.isEmpty
          ? 'The first game of the match.'
          : standing(aPoints, bPoints),
    );
  }
  if (hidden) return ('$a v $b', 'No Spoilers hides the results.');
  if (won != null) {
    final wins = reached.where((g) => g.points == (won ? 1 : 0)).length;
    final draws = reached.where((g) => g.points == 0.5).length;
    final losses = reached.length - wins - draws;
    // All in words or all in figures, never both in one line.
    final words = [wins, draws, losses].every((n) => n < _low.length);
    String part(int n, String one, String many) =>
        words ? _count(n, one, many) : '$n ${n == 1 ? one : many}';
    final parts = [
      if (wins > 0) part(wins, 'win', 'wins'),
      if (draws > 0) part(draws, 'draw', 'draws'),
      if (losses > 0) part(losses, 'loss', 'losses'),
    ];
    final list = parts.length < 2
        ? parts.join()
        : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
    return (
      '${won ? a : b} beat ${won ? b : a}',
      '${score(math.max(aPoints, bPoints), math.min(aPoints, bPoints))}: '
          '$list.',
    );
  }
  return (
    aPoints == bPoints
        ? '$a and $b are level'
        : '${aPoints > bPoints ? a : b} leads ${aPoints > bPoints ? b : a}',
    '${score(math.max(aPoints, bPoints), math.min(aPoints, bPoints))} after '
        '${_count(reached.length, 'game', 'games')}.',
  );
}

String _lower(String text) =>
    text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);

/// The line over the score bar: how often they played.
String metText(HeadToHeadHistory history) {
  final games = history.total.games;
  if (history.before.games == 0) {
    return history.added.games == 1
        ? 'This was their first game'
        : 'They had never played before';
  }
  if (games == 1) return 'They have played once before';
  final times = games == 2 ? 'twice' : '$games times';
  final since = history.since;
  return 'They have played $times${since == null ? '' : ' since ${since.year}'}';
}

/// "Classical 3–0, 1 draw", or null when they have fewer than two.
String? classicalText(HeadToHeadHistory history) {
  final c = history.classical;
  if (c.games < 2) return null;
  final draws = c.draws == 0
      ? ''
      : ', ${c.draws} ${c.draws == 1 ? 'draw' : 'draws'}';
  return 'Classical ${c.aWins}–${c.bWins}$draws';
}

/// "Three wins", for a list's own heading.
String gamesText(int n) => _capital(_count(n, 'game', 'games'));
