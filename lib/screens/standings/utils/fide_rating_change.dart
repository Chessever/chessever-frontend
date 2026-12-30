import 'dart:math' as math;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/fide_time_control_pool.dart';

const scorecardRatingPools = {
  'standard': 'Classical',
  'rapid': 'Rapid',
  'blitz': 'Blitz',
};

typedef ScorecardFormatStats = ({
  int? performance,
  int? ratingDiff,
  double score,
  int totalGames,
});
typedef ScorecardRatedResult = ({
  double opponentRating,
  double score,
  double? ratingChange,
});

// "Time forfeit" is PGN's word for a loss on the clock: a played game.
final _unplayedTermination = RegExp(
  r'\[Termination\s+"(?![^"]*\btime\s+forfeit\b)'
  r'[^"]*\b(?:forfeit|unplayed|walkover|abandoned)\b[^"]*"\]',
  caseSensitive: false,
);
final _resultStillOpen = RegExp(r'\[Result\s+"\*"\]');
// chess.com's whole record of a game nobody moved in.
final _noShowTermination = RegExp(
  r'\[Termination\s+"(?:timeout|resigned|aborted)"\]',
  caseSensitive: false,
);
final _pgnHeaderLine = RegExp(r'^\s*\[[^\n]*\]\s*$', multiLine: true);
final _pgnComment = RegExp(r'\{[^}]*\}');
final _sanMove = RegExp(
  r'(?:^|[\s.])(?:[KQRBN][a-h]?[1-8]?x?)?[a-h](?:x[a-h])?[1-8](?:=[QRBN])?'
  r'[+#!?]*(?=\s|$)',
);

/// Whether a PGN holds a second move: Black's reply to the first.
bool _pgnHasReply(String pgn) {
  final moves = pgn
      .replaceAll(_pgnHeaderLine, ' ')
      .replaceAll(_pgnComment, ' ');
  final first = _sanMove.firstMatch(moves);
  return first != null && _sanMove.hasMatch(moves.substring(first.end));
}

final _playedMove = RegExp(r'(?:^|\s)1\s*\.{1,3}\s*(?:[a-hKQRBN]|[O0]-[O0])');

/// Armageddon has no Classical, Rapid, or Blitz scorecard filter.
String? scorecardFormatForGame(
  GamesTourModel game, {
  String? roundName,
  String? stageName,
}) {
  if (isArmageddonGame(game) ||
      (roundName?.toLowerCase().contains('armageddon') ?? false)) {
    return null;
  }
  final pool = ratingPoolForGame(
    game,
    roundName: roundName,
    stageName: stageName,
  );
  return scorecardRatingPools.containsKey(pool) ? pool : null;
}

/// A finished game one side never played: a forfeit, a walkover, or a game
/// that ended after White's first move with Black still to reply.
///
/// FIDE rates a game only when both players have made a move (Rating
/// Regulations B.02, 5.1), and Lichess publishes no rating change for one
/// that has fewer than two. The tournament still counts its point.
///
/// The one-move case is read from the position: Black to move on move 1.
/// A result with no move at all is unplayed only when its PGN says so; a
/// board that was simply not relayed looks the same otherwise. The
/// tournament list loads the PGN of both kinds of row (`tourIndexNeedsPgn`),
/// which also catches a played game whose stored position never left move 1.
final _fenSpacesRegex = RegExp(r'\s+');

bool isUnplayedGame(GamesTourModel game) {
  if (game.isDoubleForfeit) return true;
  if (!game.gameStatus.isFinished) return false;
  final fen = game.fen?.trim().split(_fenSpacesRegex);
  final fullMove = fen != null && fen.length >= 6 ? int.tryParse(fen[5]) : null;
  // Both sides have moved: rated, whatever word the termination carries.
  if (fullMove != null && fullMove >= 2) return false;
  final pgn = game.pgn ?? '';
  if (pgn.isNotEmpty && _pgnHasReply(pgn)) return false;
  if (_unplayedTermination.hasMatch(pgn)) return true;
  // A row loaded while the game was live keeps that position and PGN when
  // only its result is patched in. Its position is not the final one.
  if (_resultStillOpen.hasMatch(pgn) || pgn.trimRight().endsWith('*')) {
    return false;
  }
  if (!game.hasStarted) {
    return !_playedMove.hasMatch(pgn) && _noShowTermination.hasMatch(pgn);
  }
  return fullMove == 1 && fen![1] == 'b';
}

bool isScorecardRatedGame(GamesTourModel game) {
  if (!game.gameStatus.isFinished ||
      isUnplayedGame(game) ||
      isArmageddonGame(game)) {
    return false;
  }
  final pgn = game.pgn ?? '';
  // Don't turn a published result with no moves into an Elo change.
  final board = game.fen?.trim().split(' ').first;
  return game.hasStarted ||
      _playedMove.hasMatch(pgn) ||
      (board != null &&
          board.isNotEmpty &&
          board != 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR' &&
          !pgn.contains('[SetUp "1"]'));
}

ScorecardFormatStats summarizeScorecardFormat(
  List<ScorecardRatedResult> games,
) {
  final score = games.fold(0.0, (sum, game) => sum + game.score);
  return (
    score: score,
    totalGames: games.length,
    performance: calculateFidePerformanceRating(
      opponentRatings: [for (final game in games) game.opponentRating],
      score: score,
    ),
    ratingDiff: games.isEmpty || games.any((game) => game.ratingChange == null)
        ? null
        : games.fold(0.0, (sum, game) => sum + game.ratingChange!).round(),
  );
}

/// Simple FIDE K-factor fallback for the rating selected by the event's
/// time-control bucket.
///
/// The caller must pass the rating that is actually used for the calculation:
/// standard/classical for standard events, rapid for rapid events, and blitz
/// for blitz events. If that selected rating is 2400 or higher, use K=10.
int fideKFactorForSelectedRating(num selectedRating) {
  return selectedRating >= 2400 ? 10 : 20;
}

/// Scorecard fallback K-factor used only when FIDE's published K value is not
/// available from `chess_players`.
int scoreCardFallbackKFactorForSelectedRating(
  num selectedRating, {
  String? title,
  String? timeControl,
}) {
  if (selectedRating >= 2400) {
    return fideKFactorForSelectedRating(selectedRating);
  }

  final tc = timeControl?.toLowerCase();
  if (tc == 'rapid' || tc == 'blitz') {
    return 20;
  }

  if (title != null) {
    final normalizedTitle = title.toUpperCase();
    if (normalizedTitle == 'GM' || normalizedTitle == 'IM') {
      return 10;
    }
  }

  return fideKFactorForSelectedRating(selectedRating);
}

double calculateFideRatingChange({
  required num playerRating,
  required num opponentRating,
  required double actualScore,
  int? kFactor,
}) {
  final ratingDiff = (opponentRating - playerRating)
      .clamp(-400, 400)
      .toDouble();
  final expectedScore = 1 / (1 + math.pow(10, ratingDiff / 400.0));
  final resolvedKFactor = kFactor ?? fideKFactorForSelectedRating(playerRating);
  return resolvedKFactor * (actualScore - expectedScore);
}

final _namedRatingFormat = RegExp(
  r'\b(blitz|rapid|fast[\s_-]+classic(?:al)?|classical)\b',
  caseSensitive: false,
);

String? _namedPool(String? label) {
  final pools = {
    for (final match in _namedRatingFormat.allMatches(label ?? ''))
      switch (match.group(1)!.toLowerCase()) {
        'blitz' => 'blitz',
        'rapid' => 'rapid',
        _ => 'standard',
      },
  };
  return pools.length == 1 ? pools.single : null;
}

/// Keep separate FIDE rating lists separate, even inside a single event.
///
/// The most specific statement wins: the round's name, then the game's own
/// `[TimeControl]` tag, then the stage's name, then the game's section (its
/// clock, its FIDE label), and only last the event's one label for all of its
/// sections. That label is wrong for classical sections the data hub reads
/// as rapid, which gave a 2523 player the K of a 2201 rapid rating.
String ratingPoolForGame(
  GamesTourModel game, {
  String? roundName,
  String? stageName,
}) {
  // Mixed-format broadcasts can give every board the enclosing event's
  // default pool. The explicit round format also distinguishes Fast Classic
  // from a rapid game with a similarly short first time-control period.
  final namedPool =
      _namedPool(roundName) ?? _namedPool(game.roundSlug?.replaceAll('_', '-'));
  if (namedPool != null) return namedPool;
  // A knockout tour can contain classical games and rapid/blitz tiebreaks.
  // Complex tags, and tags that read two ways, are left to the section.
  final taggedPool = fidePoolFromPgnTimeControlTag(game.pgn);
  if (taggedPool != null) return taggedPool;
  // Only a broadcast row describes its section. An imported PGN keeps its
  // own TimeControl header as the clock text, in seconds ("60+0" is bullet).
  final ofSection = game.source == GameSource.supabase;
  final pool =
      _namedPool(stageName) ??
      resolveTourFidePool(
        declared: ofSection ? game.fideTimeControl : null,
        clockText: ofSection ? game.timeControlText : null,
        eventLabel: game.timeControl,
        sectionName: ofSection ? game.sectionName : null,
      );
  // Ten minutes flat is rapid or blitz as its section has it, and a
  // tiebreak of that length inside a classical section is blitz.
  return pool == 'standard' && isTenMinuteFlatPgnTimeControlTag(game.pgn)
      ? 'blitz'
      : pool;
}

/// FIDE's dp conversion table, shared with the Direct server's performanceExpr.
/// A linear interpolation (800 * score / played - 400) is not this table.
int? calculateFidePerformanceRating({
  required List<double> opponentRatings,
  required double score,
}) {
  if (opponentRatings.isEmpty || opponentRatings.any((rating) => rating <= 0)) {
    return null;
  }
  if (score < 0 || score > opponentRatings.length) return null;
  const dp = [
    0,
    7,
    14,
    21,
    29,
    36,
    43,
    50,
    57,
    65,
    72,
    80,
    87,
    95,
    102,
    110,
    117,
    125,
    133,
    141,
    149,
    158,
    166,
    175,
    184,
    193,
    202,
    211,
    220,
    230,
    240,
    251,
    262,
    273,
    284,
    296,
    309,
    322,
    336,
    351,
    366,
    383,
    401,
    422,
    444,
    470,
    501,
    538,
    589,
    677,
    800,
  ];
  final percentage = (100 * score / opponentRatings.length).round();
  final adjustment = dp[(percentage - 50).abs()] * (percentage >= 50 ? 1 : -1);
  final average =
      opponentRatings.reduce((a, b) => a + b) / opponentRatings.length;
  return (average + adjustment).round();
}
