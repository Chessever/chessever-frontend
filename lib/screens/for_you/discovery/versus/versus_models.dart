import 'package:chessever2/screens/standings/utils/fide_rating_change.dart'
    show isUnplayedGame, ratingPoolForGame;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/country_utils.dart';

/// What Versus compares: two players, or two federations.
enum VersusKind { players, countries }

/// One side of a Versus matchup: a FIDE-rated player (by FIDE id) or a
/// federation (by its FIDE code, `NOR`).
class VersusSide {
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
      name = CountryUtils.getCountryName(fideCode.trim().toUpperCase()),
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
    VersusKind.countries => player.federation.trim().toUpperCase() == id,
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

  VersusTally _add(_Outcome outcome) => switch (outcome) {
    _Outcome.a => VersusTally(aWins: aWins + 1, draws: draws, bWins: bWins),
    _Outcome.draw => VersusTally(aWins: aWins, draws: draws + 1, bWins: bWins),
    _Outcome.b => VersusTally(aWins: aWins, draws: draws, bWins: bWins + 1),
  };
}

enum _Outcome { a, draw, b }

/// The FIDE lists Versus splits a score by, in the order it shows them.
const versusPools = ['standard', 'rapid', 'blitz'];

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

  /// [total] split by FIDE list (`standard`, `rapid`, `blitz`), from
  /// [ratingPoolForGame]: the one rule every rating surface uses.
  final Map<String, VersusTally> byPool;

  /// [total] split by the colour side A had.
  final VersusTally aAsWhite;
  final VersusTally aAsBlack;

  /// The ids of the games in the score.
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
      final pool = ratingPoolForGame(game);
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

/// A score as chess writes it: 5½, ½, 0.
String versusPoints(double points) {
  final whole = points.floor();
  final half = points - whole >= 0.5;
  if (!half) return '$whole';
  return whole == 0 ? '½' : '$whole½';
}
