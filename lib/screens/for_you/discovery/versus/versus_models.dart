import 'package:chessever2/screens/player_profile/utils/gamebase_player_game_preview.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart'
    show isUnplayedGame, ratingPoolForGame;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';

/// What Versus compares: two players, or two federations.
enum VersusKind { players, countries }

/// One side of a Versus matchup: a FIDE-rated player (by FIDE id) or a
/// federation (by its FIDE code, `NOR`).
class VersusSide {
  static const historicalFederations = {'URS': 'Soviet Union (USSR)'};

  const VersusSide.player({
    required int fideId,
    required this.name,
    this.title,
    this.rating,
    this.federation,
  }) : kind = VersusKind.players,
       id = '$fideId';

  VersusSide.country(String fideCode)
    : kind = VersusKind.countries,
      id = fideCode.trim().toUpperCase(),
      name =
          historicalFederations[fideCode.trim().toUpperCase()] ??
          CountryUtils.getCountryName(fideCode.trim().toUpperCase()),
      title = null,
      rating = null,
      federation = fideCode.trim().toUpperCase();

  final VersusKind kind;

  /// The FIDE id of a player, the FIDE code of a country.
  final String id;
  final String name;
  final String? title;
  final int? rating;

  /// The flag beside the side: a player's federation, a country's own code.
  final String? federation;

  int? get fideId => kind == VersusKind.players ? int.tryParse(id) : null;

  /// The name with the title before it, "GM Carlsen, Magnus".
  String get label {
    final t = title?.trim();
    return t == null || t.isEmpty ? name : '$t $name';
  }

  /// Whether [player] plays for this side.
  bool holds(PlayerCard player) => switch (kind) {
    VersusKind.players => player.fideId != null && '${player.fideId}' == id,
    VersusKind.countries =>
      (player.federation.trim().isEmpty
                  ? player.countryCode
                  : player.federation)
              .trim()
              .toUpperCase() ==
          id,
  };

  @override
  bool operator ==(Object other) =>
      other is VersusSide && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

/// A Versus matchup: two different sides of one kind.
class VersusPair {
  const VersusPair(this.a, this.b);

  final VersusSide a;
  final VersusSide b;

  bool get isValid => a.kind == b.kind && a != b;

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

  VersusTally _add(_Outcome outcome, [int count = 1]) => switch (outcome) {
    _Outcome.a => VersusTally(aWins: aWins + count, draws: draws, bWins: bWins),
    _Outcome.draw => VersusTally(
      aWins: aWins,
      draws: draws + count,
      bWins: bWins,
    ),
    _Outcome.b => VersusTally(aWins: aWins, draws: draws, bWins: bWins + count),
  };
}

enum _Outcome { a, draw, b }

/// The formats Versus splits a score by, in the order it shows them: the
/// three FIDE lists, then Chess960 (Freestyle), which is no FIDE list and
/// never counts as classical.
const versusPools = ['standard', 'rapid', 'blitz', 'freestyle'];

final _chess960Event = RegExp(
  r'freestyle|fischer\s*random|fischerandom|chess\s*960|\b960\b|\b9lx\b',
  caseSensitive: false,
);

/// Whether an event name says Chess960: Freestyle Chess, Fischer Random,
/// Saint Louis's 9LX. Every Chess960 game Carlsen and Caruana have in the
/// archive (36 of 245, December 2026) carries one of these in its event.
bool versusIsChess960Event(String? name) =>
    name != null && _chess960Event.hasMatch(name);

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
}) {
  if (versusIsChess960Event(event) || versusIsChess960Event(canonicalEvent)) {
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
  if (versusIsChess960Event(game.sectionName)) return 'freestyle';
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

  /// [total] split by the colour side A had.
  final VersusTally aAsWhite;
  final VersusTally aAsBlack;

  /// Individually scored game IDs. Server aggregates have no client-side ID list.
  final Set<String> counted;

  static const empty = VersusScore(
    total: VersusTally(),
    byPool: {},
    aAsWhite: VersusTally(),
    aAsBlack: VersusTally(),
    counted: {},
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
      if (!versusCountsGame(game)) continue;
      final bool aWhite;
      if (pair.a.holds(game.whitePlayer) && pair.b.holds(game.blackPlayer)) {
        aWhite = true;
      } else if (pair.b.holds(game.whitePlayer) &&
          pair.a.holds(game.blackPlayer)) {
        aWhite = false;
      } else {
        continue;
      }
      final outcome = switch (game.gameStatus) {
        GameStatus.draw => _Outcome.draw,
        GameStatus.whiteWins => aWhite ? _Outcome.a : _Outcome.b,
        GameStatus.blackWins => aWhite ? _Outcome.b : _Outcome.a,
        _ => null,
      };
      if (outcome == null || !counted.add(game.gameId)) continue;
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
    final card = gamebasePlayerGamePreview(row, source: GameSource.gamebase);
    return VersusArchiveGame(
      card: card,
      format: versusArchiveFormat(
        timeControl: card.timeControl,
        isOnline: card.isOnline,
        event: row['event']?.toString(),
        canonicalEvent: card.tourSlug,
      ),
      aWon: outcome == 'win',
      drawn: outcome == 'draw',
      aWhite: switch (row['color']) {
        'white' => true,
        'black' => false,
        _ => null,
      },
      site: row['site']?.toString(),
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
}

/// Add the exact archive aggregates, including games beyond the loaded pages.
VersusScore addCountryArchiveScore(
  VersusScore broadcasts,
  String sideA,
  List<dynamic> groups,
) {
  var total = broadcasts.total;
  var white = broadcasts.aAsWhite;
  var black = broadcasts.aAsBlack;
  final pools = {...broadcasts.byPool};
  for (final group in groups.cast<Map<String, dynamic>>()) {
    final aWhite = group['whiteFed'] == sideA;
    final n = group['count'] as int;
    final pool = group['pool'] as String;
    final outcome = switch (group['result']) {
      'W' => aWhite ? _Outcome.a : _Outcome.b,
      'B' => aWhite ? _Outcome.b : _Outcome.a,
      'D' => _Outcome.draw,
      _ => throw const FormatException('Invalid archive result'),
    };
    total = total._add(outcome, n);
    if (aWhite) {
      white = white._add(outcome, n);
    } else {
      black = black._add(outcome, n);
    }
    pools[pool] = (pools[pool] ?? const VersusTally())._add(outcome, n);
  }
  return VersusScore(
    total: total,
    byPool: pools,
    aAsWhite: white,
    aAsBlack: black,
    counted: broadcasts.counted,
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
    final outcome = game.aWon
        ? _Outcome.a
        : game.drawn
        ? _Outcome.draw
        : _Outcome.b;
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

/// What narrows a matchup: the search's words and the filter sheet. Both
/// narrow the score and the games under it alike, so the card always
/// scores what the list shows.
class VersusNarrowing {
  const VersusNarrowing({required this.filter, this.query = ''});

  final GameFilter filter;
  final String query;

  bool get isNone => !filter.hasActiveFilters && query.trim().isEmpty;

  List<String> get _words => query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList(growable: false);

  bool _format(String format) => switch (filter.timeControl) {
    GameTimeControlFilter.all => true,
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

  bool archive(VersusArchiveGame game) {
    final card = game.card;
    final date = card.lastMoveTime;
    final aWhite = game.aWhite;
    final whiteWon = aWhite == null ? false : (aWhite ? game.aWon : game.bWon);
    return _format(game.format) &&
        _year(date) &&
        _online(card.isOnline) &&
        _color(aWhite) &&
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
    final day = game.dateStart ?? game.gameDay ?? game.lastMoveTime;
    return _format(versusBroadcastFormat(game)) &&
        _year(day) &&
        _online(game.isOnline) &&
        _color(aWhite) &&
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
