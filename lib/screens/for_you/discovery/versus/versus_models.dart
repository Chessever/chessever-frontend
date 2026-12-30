import 'dart:math' as math;

import 'package:chessever2/screens/player_profile/utils/gamebase_player_game_preview.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart'
    show isUnplayedGame, ratingPoolForGame;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/online_play.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';

/// One side of a Versus matchup: a FIDE-rated player, by FIDE id.
class VersusSide {
  const VersusSide.player({
    required int fideId,
    required this.name,
    this.title,
    this.rating,
    this.federation,
  }) : id = '$fideId';

  /// The FIDE id.
  final String id;
  final String name;
  final String? title;
  final int? rating;

  /// The flag beside the name.
  final String? federation;

  int? get fideId => int.tryParse(id);

  /// The name with the title before it, "GM Carlsen, Magnus".
  String get label {
    final t = title?.trim();
    return t == null || t.isEmpty ? name : '$t $name';
  }

  /// Whether [player] is this side.
  bool holds(PlayerCard player) =>
      player.fideId != null && '${player.fideId}' == id;

  @override
  bool operator ==(Object other) => other is VersusSide && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// A Versus matchup: two different players.
class VersusPair {
  const VersusPair(this.a, this.b);

  final VersusSide a;
  final VersusSide b;

  bool get isValid => a != b;

  /// Canonical ordering by numeric FIDE id so (A, B) and (B, A) share fetches.
  bool get isReversedCanonical => (a.fideId ?? 0) > (b.fideId ?? 0);

  VersusPair get canonical => isReversedCanonical ? VersusPair(b, a) : this;

  String get canonicalKey => '${canonical.a.id}:${canonical.b.id}';

  @override
  bool operator ==(Object other) =>
      other is VersusPair && other.a == a && other.b == b;

  @override
  int get hashCode => Object.hash(a, b);
}

/// Wins, draws and losses from side A's point of view.
class VersusTally {
  const VersusTally({this.aWins = 0, this.draws = 0, this.bWins = 0});

  final int aWins;
  final int draws;
  final int bWins;

  int get games => aWins + draws + bWins;
  double get aPoints => aWins + draws / 2;
  double get bPoints => bWins + draws / 2;

  VersusTally operator +(VersusTally other) => VersusTally(
    aWins: aWins + other.aWins,
    draws: draws + other.draws,
    bWins: bWins + other.bWins,
  );

  /// This tally seen from the opposite side.
  VersusTally flipped() =>
      VersusTally(aWins: bWins, draws: draws, bWins: aWins);

  /// This tally with [part] of it taken out, never below nothing.
  VersusTally without(VersusTally part) => VersusTally(
    aWins: math.max(0, aWins - part.aWins),
    draws: math.max(0, draws - part.draws),
    bWins: math.max(0, bWins - part.bWins),
  );

  VersusTally _add(_Outcome outcome) => switch (outcome) {
    _Outcome.a => VersusTally(aWins: aWins + 1, draws: draws, bWins: bWins),
    _Outcome.draw => VersusTally(aWins: aWins, draws: draws + 1, bWins: bWins),
    _Outcome.b => VersusTally(aWins: aWins, draws: draws, bWins: bWins + 1),
  };
}

enum _Outcome { a, draw, b }

/// The formats Versus splits a score by, in the order it shows them: the
/// three FIDE lists, then Chess960 (Freestyle), which is no FIDE list and
/// never counts as classical.
const versusPools = ['standard', 'rapid', 'blitz', 'freestyle'];

// Every name of Chess960 in the broadcasts whose games start from a shuffled
// back rank (15,700 games, December 2026), glued ones included: "Szachy960",
// "Chess9LX", "FreeXstyle", and FRC for Fischer Random Chess. Clutch Chess:
// The Legends (Kasparov's matches) is Chess960 and says so nowhere; the other
// Clutch events are standard chess.
final _chess960Event = RegExp(
  r'free[\s-]?x?style|fis[cs]?h?er[\s-]*r?andom|fischer(?:schach|sjakk)'
  r'|(?<!\d)960\b|9lx\b|\bfrc\b|\brandom chess\b'
  r'|clutch chess:? the legends',
  caseSensitive: false,
);

/// Whether an event name says Chess960: Freestyle Chess, Fischer Random,
/// Saint Louis's 9LX. Every Chess960 game Carlsen and Caruana have in the
/// archive (36 of 245, December 2026) carries one of these in its event.
bool versusIsChess960Event(String? name) =>
    name != null && _chess960Event.hasMatch(name);

/// Whether a game is Chess960: its event or round says so ([names]) and it
/// has no opening code. An ECO code is of standard chess, so it is what keeps
/// the blitz of "Rapid & Blitz Chess & Fischer Random Championships" in: of
/// the broadcast games that start from a shuffled back rank, one in thousands
/// carries a code (December 2026).
bool versusIsChess960({required Iterable<String?> names, String? eco}) =>
    const {'', '?'}.contains(eco?.trim() ?? '') &&
    names.any(versusIsChess960Event);

// Rapid series whose archive (TWIC) event names carry no "Rapid": the
// Champions Chess Tour finals ("CCT Final KO 2023") and Clutch Chess, both
// played at rapid controls over the board.
final _rapidEvent = RegExp(
  r'\brapid|\bcct\b|champions chess tour|\bclutch\b',
  caseSensitive: false,
);
final _blitzEvent = RegExp(r'blitz|armageddon|bullet', caseSensitive: false);

/// The format of one archive game (gamebase `/api/player/{id}/games`):
/// `standard`, `rapid`, `blitz` or `freestyle`.
///
/// The archive's own bucket is a first guess and wrong in two known ways:
/// it calls Chess960 classical, and with no TimeControl tag it calls every
/// game classical, online rapid events and the CCT finals included. So a
/// Chess960 event is `freestyle` whatever its bucket, and a classical
/// bucket stands only for a game over the board whose event names no
/// faster control. Online classical is the online rapid events of 2020-21
/// (Clutch Chess, Chessable Masters, Carlsen Invitational, FTX Crypto Cup).
String versusArchiveFormat({
  required String? timeControl,
  required bool isOnline,
  String? event,
  String? canonicalEvent,
  String? eco,
  String? variant,
}) {
  // The archive's own answer, read from the start position, comes first.
  if (variant == 'chess960' ||
      variant == null &&
          versusIsChess960(names: [event, canonicalEvent], eco: eco)) {
    return 'freestyle';
  }
  switch (timeControl?.trim().toUpperCase()) {
    case 'RAPID':
      return 'rapid';
    case 'BLITZ':
    case 'BULLET':
      return 'blitz';
  }
  final names = '${event ?? ''} | ${canonicalEvent ?? ''}';
  if (_blitzEvent.hasMatch(names)) return 'blitz';
  if (isOnline || _rapidEvent.hasMatch(names)) return 'rapid';
  return 'standard';
}

/// The format of one broadcast game: Chess960 by its event's name, else its
/// FIDE list by [ratingPoolForGame], the rule every rating surface uses.
/// An Armageddon decider (Norway Chess files them as "Round 5 Armageddon")
/// is blitz whatever its event's control.
String versusBroadcastFormat(GamesTourModel game) {
  if (versusIsChess960(
    names: [game.sectionName, game.roundSlug],
    eco: game.eco,
  )) {
    return 'freestyle';
  }
  if (_blitzEvent.hasMatch(game.roundSlug ?? '')) return 'blitz';
  return ratingPoolForGame(game);
}

/// The head-to-head score between [VersusPair.a] and [VersusPair.b] over a
/// list of games.
class VersusScore {
  const VersusScore({
    required this.total,
    required this.byPool,
    required this.aAsWhite,
    required this.aAsBlack,
    required this.counted,
  });

  final VersusTally total;

  /// [total] split by format ([versusPools]).
  final Map<String, VersusTally> byPool;

  /// Chess960 on its own: Head to Head leaves it out until it is asked for.
  VersusTally get chess960 => byPool['freestyle'] ?? const VersusTally();

  /// [total] split by the colour side A had.
  final VersusTally aAsWhite;
  final VersusTally aAsBlack;

  /// The IDs of the scored games.
  final Set<String> counted;

  static const empty = VersusScore(
    total: VersusTally(),
    byPool: {},
    aAsWhite: VersusTally(),
    aAsBlack: VersusTally(),
    counted: {},
  );

  /// This score seen from side B instead of side A.
  VersusScore flipped() => VersusScore(
    total: total.flipped(),
    byPool: {for (final e in byPool.entries) e.key: e.value.flipped()},
    // Canonical A-as-White is reversed A-as-Black, with wins/losses flipped.
    aAsWhite: aAsBlack.flipped(),
    aAsBlack: aAsWhite.flipped(),
    counted: counted,
  );

  /// Two scores of the same matchup over different games.
  VersusScore operator +(VersusScore other) => VersusScore(
    total: total + other.total,
    byPool: {
      for (final pool in {...byPool.keys, ...other.byPool.keys})
        pool:
            (byPool[pool] ?? const VersusTally()) +
            (other.byPool[pool] ?? const VersusTally()),
    },
    aAsWhite: aAsWhite + other.aAsWhite,
    aAsBlack: aAsBlack + other.aAsBlack,
    counted: {...counted, ...other.counted},
  );

  /// Scores [games] for [pair]. A game counts when it is finished, was
  /// played over the board (a forfeit or a result with no move does not,
  /// [isUnplayedGame]), and has side A on one colour and side B on the
  /// other. Games still in play, and boards where one side plays itself
  /// (two players of one federation), are listed but not scored.
  static VersusScore of(VersusPair pair, Iterable<GamesTourModel> games) {
    var total = const VersusTally();
    var white = const VersusTally();
    var black = const VersusTally();
    final pools = <String, VersusTally>{};
    final counted = <String>{};
    for (final game in games) {
      final read = _read(pair, game);
      if (read == null || !counted.add(game.gameId)) continue;
      final (aWhite, outcome) = read;
      total = total._add(outcome);
      if (aWhite) {
        white = white._add(outcome);
      } else {
        black = black._add(outcome);
      }
      final pool = versusBroadcastFormat(game);
      pools[pool] = (pools[pool] ?? const VersusTally())._add(outcome);
    }
    return VersusScore(
      total: total,
      byPool: pools,
      aAsWhite: white,
      aAsBlack: black,
      counted: counted,
    );
  }

  /// Side A's colour in [game] and how it ended for them; null when it does
  /// not count.
  static (bool, _Outcome)? _read(VersusPair pair, GamesTourModel game) {
    if (!versusCountsGame(game)) return null;
    final bool aWhite;
    if (pair.a.holds(game.whitePlayer) && pair.b.holds(game.blackPlayer)) {
      aWhite = true;
    } else if (pair.b.holds(game.whitePlayer) &&
        pair.a.holds(game.blackPlayer)) {
      aWhite = false;
    } else {
      return null;
    }
    return switch (game.gameStatus) {
      GameStatus.draw => (aWhite, _Outcome.draw),
      GameStatus.whiteWins => (aWhite, aWhite ? _Outcome.a : _Outcome.b),
      GameStatus.blackWins => (aWhite, aWhite ? _Outcome.b : _Outcome.a),
      _ => null,
    };
  }
}

/// A matchup's games counted once by everything the card offers to choose
/// (format, online, side A's colour), so that the score of any of those
/// choices is a sum of a few numbers and not another walk through the games.
/// The search and the rest of the filter sheet are already applied.
class VersusFacets {
  VersusFacets._(this._tallies);

  /// Counts [archive] and the [broadcasts] on top of it, as [narrowing]
  /// leaves them before its own format, online, colour and Chess960 choices.
  factory VersusFacets.of(
    VersusPair pair,
    VersusNarrowing narrowing, {
    required List<VersusArchiveGame> archive,
    required List<GamesTourModel> broadcasts,
  }) {
    final tallies = <(String, bool, bool?), VersusTally>{};
    final seen = <String>{};
    void add((String, bool, bool?) kind, _Outcome outcome) =>
        tallies[kind] = (tallies[kind] ?? const VersusTally())._add(outcome);
    for (final game in archive) {
      if (!narrowing._archiveRest(game) || !seen.add(game.id)) continue;
      add((game.format, game.card.isOnline, game.aWhite), game._outcome);
    }
    for (final game in broadcasts) {
      final read = VersusScore._read(pair, game);
      if (read == null || !narrowing._broadcastRest(game)) continue;
      if (!seen.add(game.gameId)) continue;
      final (aWhite, outcome) = read;
      add((versusBroadcastFormat(game), game.isOnline, aWhite), outcome);
    }
    return VersusFacets._(tallies);
  }

  final Map<(String, bool, bool?), VersusTally> _tallies;

  /// The score of [narrowing]'s format, online, colour and Chess960 choices.
  /// It names no games: [VersusScore.counted] is empty.
  VersusScore scoreOf(VersusNarrowing narrowing) {
    var total = const VersusTally();
    var white = const VersusTally();
    var black = const VersusTally();
    final pools = <String, VersusTally>{};
    for (final MapEntry(key: (format, online, aWhite), value: tally)
        in _tallies.entries) {
      if (!narrowing._choice(format, online, aWhite)) continue;
      total += tally;
      if (aWhite == true) white += tally;
      if (aWhite == false) black += tally;
      pools[format] = (pools[format] ?? const VersusTally()) + tally;
    }
    return VersusScore(
      total: total,
      byPool: pools,
      aAsWhite: white,
      aAsBlack: black,
      counted: const {},
    );
  }
}

/// One archive game between side A and side B, read from a row of
/// gamebase `/api/player/{a}/games?opponentId={b}`, which carries side A's
/// `color` and `outcome`.
class VersusArchiveGame {
  const VersusArchiveGame({
    required this.card,
    required this.format,
    required this.aWon,
    required this.drawn,
    required this.aWhite,
    this.site,
  });

  static VersusArchiveGame? fromRow(Map<String, dynamic> row) {
    if (twicRowText(row, 'id') == null) return null;
    final outcome = row['outcome'];
    if (!const {'win', 'draw', 'loss'}.contains(outcome)) return null;
    final preview = gamebasePlayerGamePreview(row, source: GameSource.gamebase);
    final event = row['event']?.toString();
    final site = row['site']?.toString();
    final slug = eventSlugOfSite(site);
    // The archive's own mark reads only TWIC's "chess.com INT", so an online
    // event that came through a broadcast stands there as over the board.
    final card = preview.copyWith(
      isOnline:
          preview.isOnline ||
          isPlayedOnline(
            location: slug == null ? site : null,
            names: [event, preview.tourSlug, slug],
          ),
    );
    return VersusArchiveGame(
      card: card,
      format: versusArchiveFormat(
        timeControl: card.timeControl,
        isOnline: card.isOnline,
        event: event,
        canonicalEvent: card.tourSlug,
        eco: row['eco']?.toString(),
        variant: row['variant']?.toString(),
      ),
      aWon: outcome == 'win',
      drawn: outcome == 'draw',
      aWhite: switch (row['color']) {
        'white' => true,
        'black' => false,
        _ => null,
      },
      site: site,
    );
  }

  /// The lightweight preview carries the archive ID used to fetch the full PGN.
  final GamesTourModel card;
  String get id => card.gameId;
  final String format;
  final bool aWon;
  final bool drawn;
  final bool? aWhite;
  final String? site;

  bool get bWon => !aWon && !drawn;

  _Outcome get _outcome => aWon
      ? _Outcome.a
      : drawn
      ? _Outcome.draw
      : _Outcome.b;

  /// This archive game seen from side B instead of side A.
  VersusArchiveGame flipped() => VersusArchiveGame(
    card: card,
    format: format,
    aWon: bWon,
    drawn: drawn,
    aWhite: aWhite == null ? null : !aWhite!,
    site: site,
  );
}

/// The finished games of archive [rows], one per id.
List<VersusArchiveGame> versusArchiveGames(
  Iterable<Map<String, dynamic>> rows,
) {
  final seen = <String>{};
  return [
    for (final row in rows)
      if (VersusArchiveGame.fromRow(row) case final game?)
        if (seen.add(game.id)) game,
  ];
}

/// The score of archive [games], from side A.
VersusScore versusScoreOfArchive(Iterable<VersusArchiveGame> games) {
  var total = const VersusTally();
  var white = const VersusTally();
  var black = const VersusTally();
  final pools = <String, VersusTally>{};
  final counted = <String>{};
  for (final game in games) {
    if (!counted.add(game.id)) continue;
    final outcome = game._outcome;
    total = total._add(outcome);
    if (game.aWhite == true) white = white._add(outcome);
    if (game.aWhite == false) black = black._add(outcome);
    pools[game.format] = (pools[game.format] ?? const VersusTally())._add(
      outcome,
    );
  }
  return VersusScore(
    total: total,
    byPool: pools,
    aAsWhite: white,
    aAsBlack: black,
    counted: counted,
  );
}

/// Scores archive rows of side A's games against side B: each row carries
/// side A's `color` and `outcome`; a row with no outcome is left out.
VersusScore versusScoreFromArchive(Iterable<Map<String, dynamic>> rows) =>
    versusScoreOfArchive(versusArchiveGames(rows));

/// The day a broadcast game was played. Multi-month leagues can run months
/// past [dateStart], while a replayed old broadcast can stamp today's date
/// far before or more than a year after [dateStart].
DateTime? versusPlayedOn(GamesTourModel game) {
  final day = game.gameDay ?? game.lastMoveTime;
  final start = game.dateStart;
  if (day == null || start == null) return day ?? start;
  final diff = day.difference(start).inDays;
  return diff < -31 || diff > 365 ? null : day;
}

/// The finished [broadcasts] of [pair] that [archive] does not have yet.
///
/// The archive gets a game days after it was played, so a score read from it
/// alone misses this week's games. Games within 14 days before [archive]'s
/// newest game enter dedup too, so same-day blitz games and out-of-order
/// recent events are never dropped while already-archived rows match 1-to-1.
/// The two carry no shared id, so a broadcast game is the archive's when side
/// A had the same colour and result within a day of it, or within two weeks
/// in the same format (some archive events carry their first day on every
/// game). Each archive game stands for one broadcast game, or a blitz match
/// would lose games.
///
/// [event] holds the ids of the event open on screen: its games are always
/// in the score, whatever the archive's newest day.
List<GamesTourModel> versusGamesNotInArchive(
  VersusPair pair,
  List<VersusArchiveGame> archive,
  Iterable<GamesTourModel> broadcasts, {
  Set<String> event = const {},
}) {
  DateTime dayOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);
  DateTime? newest;
  for (final row in archive) {
    final played = row.card.lastMoveTime;
    if (played == null) continue;
    final day = dayOf(played);
    if (newest == null || day.isAfter(newest)) newest = day;
  }
  final cutoff = newest?.subtract(const Duration(days: 14));
  final seen = <String>{};
  var left = <(GamesTourModel, DateTime?)>[];
  for (final game in broadcasts) {
    if (!versusCountsGame(game) || !seen.add(game.gameId)) continue;
    final played = versusPlayedOn(game);
    final day = played == null ? null : dayOf(played);
    if (event.contains(game.gameId) ||
        day != null && cutoff != null && !day.isBefore(cutoff)) {
      left.add((game, day));
    }
  }
  final open = [...archive];
  // Near days first, so a loose match never takes another game's row.
  for (final near in [true, false]) {
    left = left.where((candidate) {
      final (game, day) = candidate;
      if (day == null) return true;
      final aWhite = pair.a.holds(game.whitePlayer);
      final drawn = game.gameStatus == GameStatus.draw;
      final aWon =
          !drawn && (game.gameStatus == GameStatus.whiteWins) == aWhite;
      final at = open.indexWhere((row) {
        final played = row.card.lastMoveTime;
        if (played == null || row.drawn != drawn || row.aWon != aWon) {
          return false;
        }
        if (row.aWhite != null && row.aWhite != aWhite) return false;
        final apart = dayOf(played).difference(day).inDays.abs();
        return near
            ? apart <= 1
            : apart <= 14 && row.format == versusBroadcastFormat(game);
      });
      if (at < 0) return true;
      open.removeAt(at);
      return false;
    }).toList();
  }
  return [for (final (game, _) in left) game];
}

/// What narrows a matchup: the search's words and the filter sheet. Both
/// narrow the score and the games under it alike, so the card always
/// scores what the list shows.
class VersusNarrowing {
  VersusNarrowing({required this.filter, this.query = ''});

  final GameFilter filter;
  final String query;

  /// Whether the reader narrowed nothing. Chess960 is left out even then.
  bool get isNone =>
      !filter.copyWith(addChess960: false).hasActiveFilters &&
      query.trim().isEmpty;

  /// Whether Chess960 counts: asked for, or named by the Opening filter's
  /// "Chess960 & unclassified".
  bool get chess960 => filter.addChess960 || filter.eco.isUnknownEco;

  static final _spaces = RegExp(r'\s+');

  /// The search's words, split once and not again for every game.
  late final List<String> _words = query
      .toLowerCase()
      .split(_spaces)
      .where((w) => w.isNotEmpty)
      .toList(growable: false);

  /// What the card itself offers to choose, which [VersusFacets] keeps apart
  /// from the rest.
  bool _choice(String format, bool online, bool? aWhite) =>
      _format(format) && _online(online) && _color(aWhite);

  bool _format(String format) => switch (filter.timeControl) {
    GameTimeControlFilter.all => chess960 || format != 'freestyle',
    GameTimeControlFilter.classical => format == 'standard',
    GameTimeControlFilter.rapid => format == 'rapid',
    GameTimeControlFilter.blitz => format == 'blitz',
  };

  bool _year(DateTime? date) {
    final narrowed =
        filter.minYear != GameFilter.defaultMinYear ||
        filter.maxYear != DateTime.now().year;
    if (!narrowed) return true;
    if (date == null) return false;
    return date.year >= filter.minYear && date.year <= filter.maxYear;
  }

  bool _online(bool isOnline) => switch (filter.online) {
    GameOnlineFilter.all => true,
    GameOnlineFilter.online => isOnline,
    GameOnlineFilter.otb => !isOnline,
  };

  /// Side A's colour: the sheet's Color reads as the left side's.
  bool _color(bool? aWhite) => switch (filter.color) {
    GameColorFilter.all => true,
    GameColorFilter.white => aWhite == true,
    GameColorFilter.black => aWhite == false,
  };

  bool _result({required bool whiteWon, required bool drawn}) =>
      switch (filter.result) {
        GameResultFilter.all => true,
        GameResultFilter.draw => drawn,
        GameResultFilter.whiteWins => whiteWon,
        GameResultFilter.blackWins => !drawn && !whiteWon,
      };

  bool _hasWords(Iterable<String?> fields) {
    final words = _words;
    if (words.isEmpty) return true;
    final text = fields.whereType<String>().join(' ').toLowerCase();
    return words.every(text.contains);
  }

  bool archive(VersusArchiveGame game) =>
      _choice(game.format, game.card.isOnline, game.aWhite) &&
      _archiveRest(game);

  bool _archiveRest(VersusArchiveGame game) {
    final card = game.card;
    final date = card.lastMoveTime;
    final aWhite = game.aWhite;
    final whiteWon = aWhite == null ? false : (aWhite ? game.aWon : game.bWon);
    return _year(date) &&
        filter.eco.matches(card.eco) &&
        (filter.result == GameResultFilter.all ||
            aWhite != null && _result(whiteWon: whiteWon, drawn: game.drawn)) &&
        _hasWords([
          card.tourSlug,
          game.site,
          card.openingName,
          card.eco,
          card.whitePlayer.name,
          card.blackPlayer.name,
          if (date != null) '${date.year}',
        ]);
  }

  bool broadcast(VersusPair pair, GamesTourModel game) {
    final aWhite = pair.a.holds(game.whitePlayer)
        ? true
        : (pair.a.holds(game.blackPlayer) ? false : null);
    return _choice(versusBroadcastFormat(game), game.isOnline, aWhite) &&
        _broadcastRest(game);
  }

  bool _broadcastRest(GamesTourModel game) {
    final day =
        versusPlayedOn(game) ??
        game.dateStart ??
        game.gameDay ??
        game.lastMoveTime;
    return _year(day) &&
        filter.eco.matches(game.eco) &&
        filter.result.matches(game.gameStatus) &&
        _hasWords([
          game.sectionName,
          game.openingName,
          game.eco,
          game.whitePlayer.name,
          game.blackPlayer.name,
          if (day != null) '${day.year}',
        ]);
  }
}

/// Whether a game goes into a Versus score: finished, with a move played,
/// and not a forfeit.
bool versusCountsGame(GamesTourModel game) {
  if (!game.gameStatus.isFinished) return false;
  if (isUnplayedGame(game)) return false;
  return game.hasStarted || game.fen != null && !_isStartFen(game.fen!);
}

bool _isStartFen(String fen) =>
    fen.trim().split(' ').first ==
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR';

/// A score with a half point as a decimal: 53.5, 0.5, 40.
String versusPoints(double points) {
  final whole = points.floor();
  return points - whole >= 0.5 ? '$whole.5' : '$whole';
}
