final _numbered = RegExp(r'\bround[-_\s]*\d+\b', caseSensitive: false);
final _playoff = RegExp(
  r'play-?_?\s?off|tie-?_?\s?break|armageddon',
  caseSensitive: false,
);

/// A round played after the last one only to break a tie ("Playoff | Rapid",
/// "tiebreaks"). Its games never count in the table of a round robin or an
/// open. "Round 3 | Armageddon" is part of round 3.
bool isPlayoffRound(String? name) {
  final text = name ?? '';
  return !_numbered.hasMatch(text) && _playoff.hasMatch(text);
}

/// Whether [rounds] are those of a round robin or an open with a playoff
/// after it, not of a knockout whose matches have tiebreaks.
bool hasPlayoffAfterRounds(Iterable<String?> rounds) {
  final names = rounds.toSet();
  return names.any(isPlayoffRound) &&
      names.where((name) => _numbered.hasMatch(name ?? '')).length >= 3;
}
