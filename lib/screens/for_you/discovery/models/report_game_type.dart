/// Stable wire keys shared with the optional Cloudflare game-story metadata.
/// Stories can overlap; length is independent. Null means All Reports.
///
/// Deadlock was retired for Brilliant in 39.17.2. The server still writes its
/// tag for older builds; this build ignores it, and an old `/reports/deadlock`
/// link opens All ([kRetiredReportGameTypeKeys]).
enum ReportGameType {
  missedChance(
    'missed_chance',
    'Missed Chance',
    'A player throws away a clearly winning position and does not win.',
  ),
  brilliant(
    'brilliant',
    'Brilliant',
    'A player finds a Brilliant move: a sound sacrifice the engine confirms.',
  ),
  upsideDown(
    'upside_down',
    'Upside Down',
    'Control changes sides multiple times.',
  ),
  comeback(
    'comeback',
    'Comeback',
    'The winner recovers from a clearly losing position.',
  ),
  oneBlunder(
    'one_blunder',
    'One Blunder',
    'One major mistake creates a lasting losing position.',
  ),
  greatEscape(
    'great_escape',
    'Great Escape',
    'A player saves a draw from a clearly losing position.',
  ),
  domination(
    'domination',
    'Domination',
    'The winner holds a clear advantage for much of the game.',
  ),
  squeeze(
    'squeeze',
    'Squeeze',
    'The winner gradually builds an edge and converts it.',
  ),
  miniature(
    'miniature',
    'Miniature',
    'A decisive game that finishes in under 25 moves.',
  ),
  marathon(
    'marathon',
    'Marathon',
    'A completed game lasting 80 moves or more.',
  );

  const ReportGameType(this.key, this.label, this.description);
  final String key;
  final String label;
  final String description;
}

/// Report type keys older builds shared that no longer name a type here.
const kRetiredReportGameTypeKeys = {'deadlock'};

class ReportGameTypesUnavailable implements Exception {
  const ReportGameTypesUnavailable();
}
