/// TIME-CONTROL SEGMENTS OF ONE MATCH.
///
/// Chess.com's Speed Chess Championship plays every match as consecutive
/// segments at falling time controls: 5+1, then 3+1, then 1+1, each for a
/// fixed time, so the number of games in each varies. Its broadcast shows the
/// score of each segment beside the match total, which is their sum. Bullet
/// Brawl, knockout tiebreaks (rapid, then blitz, then armageddon) and any
/// match that changes clocks between games read the same way.
///
/// The rule, identical on the phone and here (this file is shared byte for
/// byte; change one, copy it to the other, run its test in both):
///  - Input: one match's games, game 1 first. Each carries its PGN
///    `TimeControl` tag, whether it has been played (a move or a result), and
///    side A's and side B's points once finished.
///  - Unplayed shells are skipped: a pre-created board's clock is the
///    organiser's placeholder, and it scores nothing.
///  - Played games are cut into runs of the same time control, in game order.
///  - ACTIVE only when there are 2+ runs and no time control comes back after
///    another one took over. Anything else (one clock, a played game whose
///    clock is unknown or unreadable, A-B-A) returns an empty list, and the
///    caller renders exactly what it rendered before.
///  - Each segment's points are side A's and side B's over its finished
///    games; the match total is the sum of the segments.
///  - The tempo (for the icon) is the 40-move estimate `base + 40 * inc`:
///    under 180 s bullet, under 480 s blitz, under 1500 s rapid, else
///    classical. 1+1 is bullet; 3+1 and 5+1 are blitz.
library;

/// One game of a match as [matchTimeControlSegments] reads it.
class MatchSegmentGame {
  const MatchSegmentGame({
    required this.id,
    required this.timeControl,
    required this.played,
    this.aPoints,
    this.bPoints,
  });

  final String id;

  /// The PGN `TimeControl` tag (`300+1`), or null when unknown.
  final String? timeControl;

  /// The game has a move or a result. Shells are false.
  final bool played;

  /// Side A's and side B's points; both null until the game is finished.
  final double? aPoints;
  final double? bPoints;

  bool get isFinished => aPoints != null && bPoints != null;
}

/// The speed of a segment, for its icon.
enum MatchTempo { bullet, blitz, rapid, classical }

/// One run of consecutive played games at the same time control.
class MatchTimeControlSegment {
  const MatchTimeControlSegment({
    required this.timeControl,
    required this.label,
    required this.tempo,
    required this.firstGame,
    required this.lastGame,
    required this.gameIds,
    required this.aPoints,
    required this.bPoints,
    required this.finishedGames,
  });

  /// Normalized PGN clock in seconds: `300+1`.
  final String timeControl;

  /// The clock in minutes, as broadcasts write it: `5+1`, `1+1`, `½+0`.
  final String label;
  final MatchTempo tempo;

  /// 1-based numbers of this segment's first and last game among the
  /// match's played games.
  final int firstGame;
  final int lastGame;

  /// The segment's played games, in game order.
  final List<String> gameIds;

  /// Side A's and side B's points over the segment's finished games.
  final double aPoints;
  final double bPoints;
  final int finishedGames;

  int get gameCount => gameIds.length;
}

/// The match's time-control segments in game order, or an empty list when
/// the match does not change clocks (see the library comment).
List<MatchTimeControlSegment> matchTimeControlSegments(
  List<MatchSegmentGame> games,
) {
  final played = [
    for (final game in games)
      if (game.played) game,
  ];
  if (played.length < 2) return const <MatchTimeControlSegment>[];

  final clocks = <_Clock>[];
  for (final game in played) {
    final clock = _Clock.parse(game.timeControl);
    if (clock == null) return const <MatchTimeControlSegment>[];
    clocks.add(clock);
  }

  final segments = <MatchTimeControlSegment>[];
  final closed = <String>{};
  var start = 0;
  for (var index = 1; index <= played.length; index++) {
    if (index < played.length && clocks[index].key == clocks[start].key) {
      continue;
    }
    final clock = clocks[start];
    // A clock that already had its run and comes back is not a segment
    // structure this rule can name.
    if (!closed.add(clock.key)) return const <MatchTimeControlSegment>[];
    var aPoints = 0.0;
    var bPoints = 0.0;
    var finished = 0;
    for (final game in played.sublist(start, index)) {
      if (!game.isFinished) continue;
      aPoints += game.aPoints!;
      bPoints += game.bPoints!;
      finished++;
    }
    segments.add(
      MatchTimeControlSegment(
        timeControl: clock.key,
        label: clock.label,
        tempo: clock.tempo,
        firstGame: start + 1,
        lastGame: index,
        gameIds: List<String>.unmodifiable([
          for (final game in played.sublist(start, index)) game.id,
        ]),
        aPoints: aPoints,
        bPoints: bPoints,
        finishedGames: finished,
      ),
    );
    start = index;
  }
  if (segments.length < 2) return const <MatchTimeControlSegment>[];
  return List<MatchTimeControlSegment>.unmodifiable(segments);
}

/// The value of a PGN's `TimeControl` tag, or null. Reads only the tag
/// section, never a long movetext.
String? pgnTimeControlTag(String? pgn) {
  if (pgn == null || pgn.isEmpty) return null;
  final head = pgn.length > 4096 ? pgn.substring(0, 4096) : pgn;
  final value = _timeControlTag.firstMatch(head)?.group(1)?.trim();
  return value == null || value.isEmpty ? null : value;
}

final RegExp _timeControlTag = RegExp(
  r'^\s*\[TimeControl\s+"([^"]*)"\s*\]',
  multiLine: true,
);

/// The broadcast label of a PGN clock (`300+1` -> `5+1`), or null when the
/// tag is not a readable clock.
String? matchTimeControlLabel(String? timeControl) =>
    _Clock.parse(timeControl)?.label;

/// The tempo of a PGN clock, or null when the tag is not a readable clock.
MatchTempo? matchTimeControlTempo(String? timeControl) =>
    _Clock.parse(timeControl)?.tempo;

class _Clock {
  const _Clock(this.base, this.increment);

  /// Seconds.
  final num base;
  final num increment;

  /// Reads the first period of a PGN clock: `300+1`, `300`, `40/5400+30:...`.
  static _Clock? parse(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return null;
    var period = value.split(':').first.trim();
    final slash = period.indexOf('/');
    if (slash >= 0) period = period.substring(slash + 1).trim();
    final parts = period.split('+');
    if (parts.length > 2) return null;
    final base = num.tryParse(parts.first.trim());
    if (base == null || base <= 0 || base.isNaN || base.isInfinite) {
      return null;
    }
    final increment = parts.length == 2 ? num.tryParse(parts[1].trim()) : 0;
    if (increment == null ||
        increment < 0 ||
        increment.isNaN ||
        increment.isInfinite) {
      return null;
    }
    return _Clock(base, increment);
  }

  String get key => '${_number(base)}+${_number(increment)}';

  String get label => '${_minutes(base)}+${_number(increment)}';

  MatchTempo get tempo {
    final estimate = base + 40 * increment;
    if (estimate < 180) return MatchTempo.bullet;
    if (estimate < 480) return MatchTempo.blitz;
    if (estimate < 1500) return MatchTempo.rapid;
    return MatchTempo.classical;
  }

  static String _number(num value) =>
      value == value.truncate() ? '${value.truncate()}' : '$value';

  static String _minutes(num seconds) {
    if (seconds % 60 == 0) return '${(seconds / 60).truncate()}';
    if (seconds == 15) return '¼';
    if (seconds == 30) return '½';
    if (seconds == 45) return '¾';
    if (seconds < 60) return '${_number(seconds)}s';
    final minutes = seconds / 60;
    // 90 s -> 1.5; anything finer keeps its seconds.
    if ((minutes * 2) == (minutes * 2).truncate()) {
      return _number(minutes);
    }
    return '${_number(seconds)}s';
  }
}
