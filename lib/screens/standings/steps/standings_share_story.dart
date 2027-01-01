import 'dart:math' as math;

import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show eventInSentence, shortEventName, storyPlace;
import 'package:chessever2/screens/standings/performance/performance_event.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart'
    show PerformanceHeadline, performanceGap, performancePoints;
import 'package:chessever2/screens/standings/steps/standings_steps.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart'
    show isUnplayedGame;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/playoff_round.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:country_picker/country_picker.dart' show CountryService;

/// The players of one country, best first.
typedef StandingsCountry = ({
  String federation,
  String name,
  List<StandingsStepRow> rows,
});

/// The words on the pictures of a table: who won or leads, and one true line
/// about a player. Nothing is called won that is still open, or that another
/// stage or a playoff settles.
class StandingsShareStory {
  StandingsShareStory({
    required this.table,
    required this.eventName,
    required this.event,
    required bool over,
    this.mine = const {},
    this.games = const [],
  }) : over = event?.finished ?? over;

  final StandingsSteps table;

  /// As the event names itself: "Norway Chess 2026 | Women".
  final String eventName;

  /// Null when it is still being read, or when this is only one of the
  /// tables the event has.
  final PerformanceEvent? event;
  final bool over;

  /// The reader's favorites in this table.
  final Set<StandingsStepRow> mine;
  final List<Games> games;

  late final String _named = () {
    final short = shortEventName(eventName);
    return short.isEmpty || short.length > 30
        ? 'the event'
        : eventInSentence(short);
  }();

  /// Under the event's name.
  String get moment {
    if (over) return 'Final standings';
    final done = event?.roundsDone ?? 0;
    final of = event?.totalRounds;
    final total = of == null ? '' : ' of $of';
    if (event?.roundIsOn ?? false) return 'During round ${done + 1}$total';
    return done > 0 ? 'After round $done$total' : 'Standings so far';
  }

  List<StandingsStepRow> get _first => table.steps.first.rows;

  /// Three players stand out, and the table ranks the whole event.
  bool get hasPodium =>
      table.hasPodium && (event == null || event!.table.isNotEmpty);

  /// Alone in first place.
  StandingsStepRow? get leader => _first.length == 1 ? _first.single : null;

  late final PerformanceHeadline podium = _sayPodium();

  PerformanceHeadline _sayPodium() {
    final event = this.event;
    final first = table.rows.first;
    final name = first.name;
    final points = first.points ?? 0;
    final alone = leader != null;
    final gap = alone && table.steps.length > 1
        ? points - (table.steps[1].points ?? 0)
        : 0.0;
    final after =
        !over && !(event?.roundIsOn ?? true) && (event?.roundsDone ?? 0) > 0
        ? ' after round ${event!.roundsDone}'
        : '';
    // Nothing is known of the event, or its table ranks nobody.
    if (event == null || event.table.isEmpty) {
      return PerformanceHeadline(
        ['$name ${over ? 'finished' : 'is'} first'],
        [alone ? 'with ${_count(points)}' : 'level on ${_count(points)}'],
      );
    }
    if (over && event.decidedIn != null) {
      return PerformanceHeadline(
        ['$name finished first'],
        ['before ${event.decidedIn}'],
      );
    }
    final playoff = hasPlayoffAfterRounds([
      for (final game in games) game.roundSlug,
    ]);
    if (over && !alone && !playoff && !table.hasTiebreaks) {
      // Nobody here knows what put one before the other.
      return _first.length == 2
          ? PerformanceHeadline(
              ['$name and ${_first[1].name}', '$name finished first'],
              ['finished level on ${_count(points)}'],
            )
          : PerformanceHeadline(
              ['$name finished first'],
              ['${_first.length} players on ${_count(points)}'],
            );
    }
    if (over) {
      final seed = event.entryOf(first.player.name, first.player.fideId)?.seed;
      return PerformanceHeadline(
        ['$name won $_named', '$name won the event'],
        [
          if (!alone && playoff)
            'after a playoff'
          else if (seed != null && seed - first.place >= 5)
            'as the ${storyPlace(seed)} seed'
          else if (!alone)
            'on tiebreak'
          else
            '${performanceGap(gap)} ahead',
        ],
      );
    }
    if (alone) {
      return PerformanceHeadline(
        ['$name leads $_named', '$name leads the event'],
        ['${performanceGap(gap)} ahead$after'],
      );
    }
    if (_first.length == 2) {
      return PerformanceHeadline(
        [
          '$name and ${_first[1].name} lead $_named',
          '$name and ${_first[1].name} lead',
        ],
        ['level on ${_count(points)}$after', 'level on ${_count(points)}'],
      );
    }
    return PerformanceHeadline(
      [
        '${_first.length} players lead $_named',
        '${_first.length} players lead',
      ],
      ['level on ${_count(points)}$after', 'level on ${_count(points)}'],
    );
  }

  static String _count(double points) =>
      '${performancePoints(points)} ${points == 1 ? 'point' : 'points'}';

  /// The countries of the table, the one with most players first.
  late final List<StandingsCountry> countries = () {
    final byCode = <String, List<StandingsStepRow>>{};
    for (final row in table.rows) {
      final code = row.player.countryCode.trim().toUpperCase();
      if (CountryUtils.isWithoutCountry(code) ||
          !FederationFlag.hasVisibleFlag(code)) {
        continue;
      }
      (byCode[code] ??= []).add(row);
    }
    final countries = [
      for (final MapEntry(:key, :value) in byCode.entries)
        (federation: key, name: standingsCountryName(key), rows: value),
    ];
    // Stable: level countries stay in the order of their best player.
    final order = {
      for (final (index, country) in countries.indexed)
        country.federation: index,
    };
    return countries..sort((a, b) {
      final by = b.rows.length.compareTo(a.rows.length);
      return by != 0
          ? by
          : order[a.federation]!.compareTo(order[b.federation]!);
    });
  }();

  /// The reader's own country ([iso2]) when it plays, else the largest.
  StandingsCountry? countryFor(String iso2) =>
      countries
          .where((country) => country.rows.first.country == iso2)
          .firstOrNull ??
      countries.firstOrNull;

  PerformanceHeadline country(StandingsCountry country) {
    final best = country.rows.first;
    return PerformanceHeadline(
      ['${country.name} at $_named'],
      [
        if (country.rows.length == 1)
          '${best.name} ${over ? 'finished' : 'is'} ${storyPlace(best.place)}'
        else
          '${country.rows.length} players, ${best.name} best',
        if (country.rows.length > 1) '${country.rows.length} players',
      ],
    );
  }

  late final List<StandingsStepRow> favorites = [
    for (final row in table.rows)
      if (mine.contains(row)) row,
  ];

  PerformanceHeadline get favoritesLine => PerformanceHeadline(
    [favorites.length == 1 ? 'My player' : 'My players'],
    ['at $_named', 'at the event'],
  );

  final _lines = <StandingsStepRow, String>{};

  /// One line about a player's event, from what really happened.
  String line(StandingsStepRow row) => _lines[row] ??= _tell(row);

  String _tell(StandingsStepRow row) {
    final event = this.event;
    final entry = event?.entryOf(row.player.name, row.player.fideId);
    final (_, played) = performanceScore(row.player.matchScore);
    final many = table.rows.length > 20;
    final climbed = entry == null ? 0 : entry.seed - row.place;
    final seeded = entry == null ? '' : 'Seeded ${storyPlace(entry.seed)}';
    if (row.place == 1 && leader != null && event != null) {
      if (!over) return 'Leads the event';
      if (event.decidedIn == null && event.table.isNotEmpty) {
        return climbed >= 5
            ? 'Won it as the ${storyPlace(entry!.seed)} seed'
            : 'Won the event';
      }
    }
    if (many && climbed >= 60 && row.place <= table.rows.length * .4) {
      return '$seeded, up $climbed places';
    }

    final results = _resultsOf(row);
    final games = results.length;
    final lost = [
      for (final result in results)
        if (result.score == 0) result,
    ];
    final won = [
      for (final result in results)
        if (result.score == 1) result,
    ];
    // Every game of theirs is here, so what is missing did not happen.
    final whole = games > 0 && (played == null || games >= played - 1);
    var run = 0, best = 0, last = 0;
    for (final result in results) {
      run = result.score == 1 ? run + 1 : 0;
      best = math.max(best, run);
      last = run;
    }
    final strong = [
      for (final result in won)
        if (result.seed <= 12 && result.seed < (entry?.seed ?? 0)) result,
    ]..sort((a, b) => a.seed.compareTo(b.seed));
    if (whole && lost.isEmpty && games > 5) return 'Unbeaten in $games games';
    if (last >= 3) return 'Won the last ${_number(last)} games';
    if (strong.length > 1) {
      return 'Beat ${strong[0].name} and ${strong[1].name}';
    }
    final led = entry?.placeAfter.lastIndexOf(1) ?? -1;
    if (many && led > 3) return 'Was first after round ${led + 1}';
    if (whole && lost.length == 1 && games > 5) {
      return 'Lost only to ${lost.single.name}';
    }
    if (strong.isNotEmpty) return 'Beat ${strong.single.name}';
    if (best >= 4) return 'Won ${_number(best)} in a row';
    if (many && climbed <= -50) return '$seeded, down ${-climbed} places';
    if (many && climbed >= 40) return '$seeded, up $climbed places';
    if (games > 0) {
      final drawn = games - won.length - lost.length;
      return [
        if (won.isNotEmpty) '${won.length} ${won.length == 1 ? 'win' : 'wins'}',
        if (drawn > 0) '$drawn ${drawn == 1 ? 'draw' : 'draws'}',
        if (lost.isNotEmpty)
          '${lost.length} ${lost.length == 1 ? 'loss' : 'losses'}',
      ].join(', ');
    }
    final rating = row.player.shownRating;
    return rating == null ? '' : 'Rated $rating';
  }

  /// The player's finished games in the order of their rounds.
  List<({double score, String name, int seed})> _resultsOf(
    StandingsStepRow row,
  ) {
    final id = row.player.fideId ?? 0;
    final plain = performancePlainName(row.player.name);
    bool isMe(String name, int? fideId) => id > 0 && (fideId ?? 0) > 0
        ? fideId == id
        : performancePlainName(name) == plain;
    final results = <({int round, double score, String name, int seed})>[];
    final seen = <(int, String)>{};
    for (final game in games) {
      final players = game.players;
      if (players == null || players.length < 2) continue;
      if (!isMe(players[0].name, players[0].fideId) &&
          !isMe(players[1].name, players[1].fideId)) {
        continue;
      }
      final GamesTourModel model;
      try {
        model = GamesTourModel.fromGameIndex(game);
      } catch (_) {
        continue;
      }
      if (isUnplayedGame(model) || isArmageddonGame(model)) continue;
      final white = isMe(model.whitePlayer.name, model.whitePlayer.fideId);
      final score = standardResultValueForSide(
        model.gameStatus,
        isWhite: white,
      );
      if (score == null) continue;
      final round =
          event?.roundNumbers[game.roundId] ??
          PerformanceEvent.roundNumber(game.roundSlug) ??
          99;
      final opponent = white ? model.blackPlayer : model.whitePlayer;
      // The source stores some games twice.
      if (!seen.add((round, performancePlainName(opponent.name)))) continue;
      final known = _rowOf(opponent.name, opponent.fideId);
      results.add((
        round: round,
        score: score,
        name: known?.name ?? opponent.name.split(',').first.trim(),
        seed: event?.entryOf(opponent.name, opponent.fideId)?.seed ?? 9999,
      ));
    }
    results.sort((a, b) => a.round.compareTo(b.round));
    return [
      for (final result in results)
        (score: result.score, name: result.name, seed: result.seed),
    ];
  }

  late final Map<int, StandingsStepRow> _byId = {
    for (final row in table.rows)
      if ((row.player.fideId ?? 0) > 0) row.player.fideId!: row,
  };
  late final Map<String, StandingsStepRow> _byName = {
    for (final row in table.rows) performancePlainName(row.player.name): row,
  };
  StandingsStepRow? _rowOf(String name, int? fideId) =>
      _byId[fideId] ?? _byName[performancePlainName(name)];

  static const _words = [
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
  static String _number(int n) => n < _words.length ? _words[n] : '$n';
}

final _countries = CountryService();

/// "India" for IND, short enough for a headline ("USA"); the code itself for
/// one nobody can name.
String standingsCountryName(String federation) {
  if (const {'USA', 'UAE'}.contains(federation)) return federation;
  final named = CountryUtils.getCountryName(federation);
  if (named.isNotEmpty) return named;
  final iso2 = FederationFlag.iso2Of(federation);
  return (iso2 == null ? null : _countries.findByCode(iso2)?.name) ??
      federation;
}
