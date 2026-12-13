// Knockout round names in every language: the shared contract
// `_hubs/chessever/contracts/knockout-round-names-contract.md`, implemented
// alike on the phone, desktop/app.chessever.com and chessever.com, and held
// to one corpus (`test/fixtures/knockout_round_names_corpus.json`).
//
// A round name is a STAGE part ("Semifinals", "Тур 3", "Cuartos de final")
// and LEG parts ("Game 2", "Eşitlik Bozma Maçları", "Départages"), split by
// `|`, ` - `, ` – `, ` — `, `:` or a `.` before a word ("Round 4.Tiebreaks").
// Pure Dart: no Flutter import, so desktop can carry the file as is.

/// One recognised elimination stage.
class KnockoutStageName {
  const KnockoutStageName({
    required this.key,
    required this.label,
    required this.sortOrder,
    this.isCustom = false,
  });

  /// The contract's stage key: `final`, `third-place`, `semifinal`,
  /// `quarterfinal`, `round-of-N`, `round-N`, or the folded prefix for one no
  /// vocabulary knows (contract §4.2, `group-a` for "Group A | Game 1").
  final String key;

  /// English label for a recognised stage; the prefix as written for a
  /// custom one.
  final String label;

  /// Bracket order, earliest stage first.
  final int sortOrder;

  /// An unknown prefix, labelled as written (contract §4.2).
  final bool isCustom;
}

/// What kind of leg a round is inside its stage (contract §3).
enum KnockoutLegKind {
  /// The round names only its stage ("Semifinals", "Тур 3").
  none('none'),

  /// Game N, Leg N, Partida N, Oyun N, Игра N...
  game('game'),

  /// Tiebreak, Playoff, Desempate, Départages, Eşitlik Bozma, Тай-брейк...
  tiebreak('tiebreak'),

  /// Armageddon, Altın Puan, Sudden death.
  decider('decider'),

  /// Rapid, Blitz, Hızlı, Блиц: a time control named as the leg.
  timeControl('time-control'),

  /// The grand final played again ("Grand Final Reset").
  reset('reset');

  const KnockoutLegKind(this.id);

  /// The corpus spelling.
  final String id;
}

/// A double-elimination lane (contract §4.5).
enum KnockoutLane {
  upper('upper', 'Upper Bracket'),
  lower('lower', 'Lower Bracket');

  const KnockoutLane(this.id, this.label);

  final String id;
  final String label;
}

/// A parsed round name.
class KnockoutRoundName {
  const KnockoutRoundName({
    required this.stage,
    required this.lane,
    required this.legKind,
    required this.legIndex,
  });

  /// Null when the name is only a leg ("Tiebreak 1 | Game 2", "1a Partida")
  /// or names nothing this parser can place.
  final KnockoutStageName? stage;
  final KnockoutLane? lane;
  final KnockoutLegKind legKind;
  final int? legIndex;

  /// The name is a leg and nothing else: it decides some stage, but does not
  /// say which (contract §4.3).
  bool get isBareLeg => stage == null && legKind != KnockoutLegKind.none;
}

/// Parses one round name (contract §1-§4). [name] is read as written; it is
/// normalised here.
///
/// [slug] is read only when the name gives no stage
/// ("quarter-finals--game-1"); the name's legs still win when it has text.
KnockoutRoundName parseKnockoutRoundName(String name, {String slug = ''}) {
  final fromName = _parseName(name);
  final cleanSlug = slug.trim().toLowerCase();
  if (fromName.stage != null || cleanSlug.isEmpty) return fromName;
  final fromSlug = _parseName(
    cleanSlug
        .replaceAll(RegExp(r'--+'), ' | ')
        .replaceAll(RegExp(r'[-_]+'), ' '),
  );
  if (fromSlug.stage == null) return fromName;
  if (name.trim().isEmpty) return fromSlug;
  return KnockoutRoundName(
    stage: fromSlug.stage,
    lane: fromName.lane ?? fromSlug.lane,
    legKind: fromName.legKind,
    legIndex: fromName.legIndex,
  );
}

KnockoutRoundName _parseName(String name) {
  final parts = splitKnockoutRoundName(name);
  if (parts.isEmpty) return _empty;

  KnockoutStageName? stage;
  KnockoutLane? lane;
  final legs = _LegAccumulator();
  var stagePartIndex = -1;

  for (var index = 0; index < parts.length; index++) {
    final part = parts[index];
    final laned = _stripLane(part.folded);
    lane ??= laned.lane;
    if (stage == null) {
      final found = _stageWithRemainder(laned.text);
      if (found != null) {
        stage = found.stage;
        stagePartIndex = index;
        if (found.remainder.isNotEmpty) legs.addPhrase(found.remainder);
        continue;
      }
    }
    legs.addPhrase(laned.text);
  }

  if (stage == null && parts.length > 1) {
    // §4.2: an unknown prefix before a separator is a stage of its own,
    // labelled as written. A bare leg before the separator is not.
    final first = parts.first;
    final laned = _stripLane(first.folded);
    if (laned.text.isNotEmpty && _legPhrase(laned.text) == null) {
      stage = KnockoutStageName(
        key: _slug(first.folded),
        label: first.original,
        sortOrder: 2000,
        isCustom: true,
      );
      stagePartIndex = 0;
      final rest = _LegAccumulator();
      for (final part in parts.skip(1)) {
        rest.addPhrase(_stripLane(part.folded).text);
      }
      return KnockoutRoundName(
        stage: stage,
        lane: lane,
        legKind: rest.kind,
        legIndex: rest.index,
      );
    }
  }

  assert(stagePartIndex >= -1);
  return KnockoutRoundName(
    stage: stage,
    lane: lane,
    legKind: legs.kind,
    legIndex: legs.index,
  );
}

const _empty = KnockoutRoundName(
  stage: null,
  lane: null,
  legKind: KnockoutLegKind.none,
  legIndex: null,
);

/// Lower-case, diacritics folded (ş→s, ı→i, é→e, ã→a, ł→l, ё→е), whitespace
/// collapsed, and spaced compound words joined ("Тай - Брейк" →
/// "тай-брейк", "Tie - break" → "tie-break") so a spaced hyphen inside a
/// word is never read as a separator.
String foldKnockoutRoundName(String value) {
  final buffer = StringBuffer();
  for (final rune in value.toLowerCase().runes) {
    // Combining marks (U+0300-U+036F), e.g. the dot "İ".toLowerCase() leaves.
    if (rune >= 0x300 && rune <= 0x36f) continue;
    final char = String.fromCharCode(rune);
    buffer.write(_fold[char] ?? char);
  }
  var folded = buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  for (final compound in _spacedCompounds) {
    folded = folded.replaceAllMapped(compound, (m) => '${m[1]}-${m[2]}');
  }
  return folded;
}

/// One stage-or-leg part of a round name.
class KnockoutRoundNamePart {
  const KnockoutRoundNamePart(this.original, this.folded);

  /// As written, trimmed.
  final String original;

  /// [foldKnockoutRoundName] of [original].
  final String folded;
}

/// Splits a round name at its separators (contract §1): `|`, `:` (not
/// between two digits), a dash with a space on either side, an en or em dash,
/// and a `.` followed by a word when a word comes before it ("Round
/// 4.Tiebreaks"). A `.` after a lone ordinal ("3.lük", "1. Runde", "2.
/// Oyun") or between digits ("Round 3.1") is not a separator.
List<KnockoutRoundNamePart> splitKnockoutRoundName(String name) {
  var original = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (original.isEmpty) return const [];
  // Join spaced compounds first ("Тай - Брейк"), so their dash stays inside.
  for (final compound in _spacedCompoundsOriginal) {
    original = original.replaceAllMapped(compound, (m) => '${m[1]}-${m[2]}');
  }
  final pieces = <String>[];
  var start = 0;
  void cut(int at) {
    pieces.add(original.substring(start, at));
    start = at + 1;
  }

  for (var i = 0; i < original.length; i++) {
    final char = original[i];
    final prev = i > 0 ? original[i - 1] : '';
    final next = i + 1 < original.length ? original[i + 1] : '';
    if (char == '|' || char == '\u2013' || char == '\u2014') {
      cut(i);
    } else if (char == ':') {
      if (!(_isDigit(prev) && _isDigit(next))) cut(i);
    } else if (char == '-') {
      if (prev == ' ' || next == ' ') cut(i);
    } else if (char == '.') {
      final after = original.substring(i + 1).trimLeft();
      if (after.isEmpty || !_isLetter(after[0])) continue;
      var j = i - 1;
      while (j >= 0 && _isDigit(original[j])) {
        j--;
      }
      if (j == i - 1) {
        // A word right before the dot.
        if (j >= 0 && _isLetter(original[j])) cut(i);
        continue;
      }
      // A number before the dot: a separator only when a word precedes it.
      final before = original.substring(0, j + 1).trimRight();
      if (before.isNotEmpty && _isLetter(before[before.length - 1])) cut(i);
    }
  }
  pieces.add(original.substring(start));
  return [
    for (final piece in pieces)
      if (piece.trim().isNotEmpty)
        KnockoutRoundNamePart(piece.trim(), foldKnockoutRoundName(piece)),
  ];
}

bool _isDigit(String char) =>
    char.isNotEmpty && char.codeUnitAt(0) >= 0x30 && char.codeUnitAt(0) <= 0x39;

bool _isLetter(String char) =>
    char.isNotEmpty && char.toLowerCase() != char.toUpperCase();

/// The contract's stage key for a stage key the phone's bracket code uses
/// (`finals`, `semifinals`, `quarterfinals`), lane prefix kept
/// (`lower:finals` → `lower:final`).
String knockoutContractStageKey(String key) {
  if (key.startsWith('custom:')) return key.substring('custom:'.length);
  final colon = key.lastIndexOf(':');
  final lane = colon < 0 || key.startsWith('custom:')
      ? ''
      : key.substring(0, colon + 1);
  final stage = lane.isEmpty ? key : key.substring(colon + 1);
  final contract = switch (stage) {
    'finals' => 'final',
    'semifinals' => 'semifinal',
    'quarterfinals' => 'quarterfinal',
    _ => stage,
  };
  return '$lane$contract';
}

// ---------------------------------------------------------------------------
// Stages (contract §2)

final _finalStage = const KnockoutStageName(
  key: 'final',
  label: 'Finals',
  sortOrder: 7000,
);

KnockoutStageName _roundStage(int number) => KnockoutStageName(
  key: 'round-$number',
  label: 'Round $number',
  sortOrder: 1000 + number,
);

KnockoutStageName _roundOfStage(int size) => KnockoutStageName(
  key: 'round-of-$size',
  label: 'Round of $size',
  sortOrder: 3000 - size,
);

const _quarterfinal = KnockoutStageName(
  key: 'quarterfinal',
  label: 'Quarterfinals',
  sortOrder: 4000,
);
const _semifinal = KnockoutStageName(
  key: 'semifinal',
  label: 'Semifinals',
  sortOrder: 5000,
);
const _thirdPlace = KnockoutStageName(
  key: 'third-place',
  label: 'Third place',
  sortOrder: 6000,
);

typedef _StageRule = ({RegExp pattern, KnockoutStageName Function(Match) of});

// Every pattern matches a whole folded phrase. Order matters: specific
// before general ("1/8 финала" before "финал", "final match" before legs).
final List<_StageRule> _stageRules = [
  (
    pattern: RegExp(
      r'^(?:(?:duel|match|game|play[- ]?off)s? for (?:the )?(?:3rd|third)(?: place)?'
      r'|(?:3rd|third)[ -]?place(?: (?:match|game|play[- ]?off))?'
      r'|bronze(?: medal)?(?: (?:match|game|final))?|consolation(?: (?:match|final))?'
      r'|3\.? ?l[iu]k(?: mac\w*)?|ucunculuk(?: mac\w*)?'
      r'|tercer (?:puesto|lugar)|(?:partido|match|duelo) (?:por|for) (?:el )?(?:3(?:er|o)?|tercer) (?:puesto|lugar)'
      r'|terceiro lugar|disputa (?:do|de) 3(?:o)? lugar'
      r'|3e place|troisieme place|petite finale|match pour la 3e place'
      r'|spiel um platz 3|kleines finale|finale um platz 3'
      r'|finalina|terzo posto|finale (?:per il )?3(?:o)? posto'
      r'|матч за (?:3|третье)(?:-е)? место|за (?:3|третье)(?:-е)? место)$',
    ),
    of: (m) => _thirdPlace,
  ),
  (
    pattern: RegExp(
      r'^(?:1/8 финала|1/8|octavos(?: de final)?|oitavas(?: de final)?'
      r'|huitiemes(?: de finale)?|achtelfinale?|ottavi(?: di finale)?)$',
    ),
    of: (m) => _roundOfStage(16),
  ),
  (
    pattern: RegExp(
      r'^(?:1/16 финала|1/16|dieciseisavos(?: de final)?|16th?-?finals?)$',
    ),
    of: (m) => _roundOfStage(32),
  ),
  (pattern: RegExp(r'^(?:1/32 финала|1/32)$'), of: (m) => _roundOfStage(64)),
  (
    pattern: RegExp(
      r'^(?:quarter[ -]?finals?|qfs?|quarters|ceyrek final\w*'
      r'|cuartos(?: de final)?|quartas(?: de final)?|quarts? de finale'
      r'|viertelfinale?|quarti(?: di finale)?|четвертьфинал[а-я]*|1/4(?: финала)?)$',
    ),
    of: (m) => _quarterfinal,
  ),
  (
    pattern: RegExp(
      r'^(?:semi[ -]?finals?|semi[ -]?finales?|semis|sfs?|yari ?final\w*'
      r'|demi[ -]?finales?|halbfinale?|semifinale|полуфинал[а-я]*|1/2(?: финала)?)$',
    ),
    of: (m) => _semifinal,
  ),
  (
    pattern: RegExp(
      r'^(?:(?:grand[ -]?)?finals?|grandfinal|finales?|final match|finale match'
      r'|finali|sampiyonluk(?: mac\w*)?|финал[а-я]*)$',
    ),
    of: (m) => _finalStage,
  ),
  (
    pattern: RegExp(r'^(?:round of|last|son|top) (\d+)$'),
    of: (m) => _roundOfStage(int.parse(m[1]!)),
  ),
  // "R16" is the round of 16; "R1" … "R7" are rounds.
  (
    pattern: RegExp(r'^(?:r ?(16|32|64|128)|ro ?(\d+))$'),
    of: (m) => _roundOfStage(int.parse(m[1] ?? m[2]!)),
  ),
  (pattern: RegExp(r'^last sixteen$'), of: (m) => _roundOfStage(16)),
  (
    pattern: RegExp(
      r'^(?:round|r|tur|тур|ronda|rodada|ronde|runde|turno|raund|раунд|tour)'
      r' ?(\d+)(?:[._]\d+)?$',
    ),
    of: (m) => _roundStage(int.parse(m[1]!)),
  ),
  (
    pattern: RegExp(
      r'^(\d+)(?:\.|st|nd|rd|th|e|a|o|er|eme|ª|º)? ?'
      r'(?:round|tur|тур|ronda|rodada|ronde|runde|turno|raund|раунд|tour)$',
    ),
    of: (m) => _roundStage(int.parse(m[1]!)),
  ),
];

KnockoutStageName? _stageOfPhrase(String phrase) {
  for (final rule in _stageRules) {
    final match = rule.pattern.firstMatch(phrase);
    if (match != null) return rule.of(match);
  }
  return null;
}

/// A stage at the start of [phrase], with what follows it when that is legs
/// or a "A vs B" pairing: "round 4 tiebreaks", "ronda 10 mollet vs barbera",
/// "final match armagedao".
({KnockoutStageName stage, String remainder})? _stageWithRemainder(
  String phrase,
) {
  if (phrase.isEmpty) return null;
  final whole = _stageOfPhrase(phrase);
  if (whole != null) return (stage: whole, remainder: '');
  final words = phrase.split(' ');
  for (var take = words.length - 1; take >= 1; take--) {
    final head = words.take(take).join(' ');
    final stage = _stageOfPhrase(head);
    if (stage == null) continue;
    final rest = words.skip(take).join(' ');
    if (_legPhrase(rest) != null) return (stage: stage, remainder: rest);
    if (_pairing.hasMatch(' $rest ')) return (stage: stage, remainder: '');
  }
  // A stage after the leg: "Тай-брейк 2 тур" is the tiebreak of round 2.
  for (var skip = 1; skip < words.length; skip++) {
    final stage = _stageOfPhrase(words.skip(skip).join(' '));
    if (stage == null) continue;
    final head = words.take(skip).join(' ');
    if (_legPhrase(head) != null) return (stage: stage, remainder: head);
  }
  return null;
}

final RegExp _pairing = RegExp(r'\s(?:vs?\.?|versus|contra|против)\s');

// ---------------------------------------------------------------------------
// Lanes (contract §4.5)

({KnockoutLane? lane, String text}) _stripLane(String phrase) {
  final match = RegExp(
    r'^(upper|winners?|lower|losers?)(?:\x27)?(?: bracket)?(?: |$)',
  ).firstMatch(phrase);
  if (match == null) return (lane: null, text: phrase);
  final word = match[1]!;
  final lane = word.startsWith('upper') || word.startsWith('winner')
      ? KnockoutLane.upper
      : KnockoutLane.lower;
  return (lane: lane, text: phrase.substring(match.end).trim());
}

// ---------------------------------------------------------------------------
// Legs (contract §3)

typedef _LegWord = ({RegExp pattern, KnockoutLegKind kind});

// Each pattern matches leg words at the start of the remaining text.
final List<_LegWord> _legWords = [
  (
    pattern: RegExp(r'^(?:bracket )?reset(?=\s|$)'),
    kind: KnockoutLegKind.reset,
  ),
  (
    pattern: RegExp(
      r'^(?:armageddon|armagedon|armagedao|армагеддон|altin puan(?: oyunu)?'
      r'|sudden[ -]?death)(?=\s|$)',
    ),
    kind: KnockoutLegKind.decider,
  ),
  (
    pattern: RegExp(
      r'^(?:tie[ -]?breaks?|tiebreaker?s?|play[ -]?offs?|тай-брейк[а-я]*'
      r'|desempates?|departages?|esitlik bozma(?: mac\w*)?|stichkampf\w*'
      r'|spareggi?o?|barrage|переигровк[а-я]*|tb)(?=\s|$)',
    ),
    kind: KnockoutLegKind.tiebreak,
  ),
  (
    pattern: RegExp(
      r'^(?:rapid|blitz|bullet|hizli|быстр[а-я]*|блиц|rapida|rapide|schnellschach)'
      r'(?=\s|$)',
    ),
    kind: KnockoutLegKind.timeControl,
  ),
  (
    pattern: RegExp(
      r'^(?:games?|legs?|match(?:es)?|parties?|partidas?|partite?|partita'
      r'|oyun(?:u|lari)?|игр[аы]|парти[яи]|spiel|mac(?:i|lari)?)(?=\s|$)',
    ),
    kind: KnockoutLegKind.game,
  ),
];

/// Number forms inside a leg phrase: "2", "1a", "2.", "3o", "#2".
final RegExp _legNumber = RegExp(
  r'^#?(\d+)(?:\.|a|o|ª|º|st|nd|rd|th|e)?(?=\s|$)',
);

/// Words that may sit inside a leg phrase without meaning anything
/// ("Tiebreak 2 тур", "Rapid Tiebreak Round 1", "Game of the match").
final RegExp _legFiller = RegExp(
  r'^(?:round|tur|тур|ronda|rodada|ronde|runde|turno|de|del|da|do|of|the|des|du|la|le|el|des|und|and|et|y|e|и|set|serie|series|games?)(?=\s|$)',
);

class _LegAccumulator {
  final _seen = <({KnockoutLegKind kind, int? index})>[];

  void addPhrase(String phrase) {
    final parsed = _legPhrase(phrase);
    if (parsed != null) _seen.addAll(parsed);
  }

  KnockoutLegKind get kind {
    var best = KnockoutLegKind.none;
    for (final leg in _seen) {
      if (_rank(leg.kind) > _rank(best)) best = leg.kind;
    }
    return best;
  }

  /// The game number when a game leg names one ("Game 2", "2a Partida",
  /// "1. Oyun"), else the number on the strongest leg ("Tiebreak 2").
  int? get index {
    final best = kind;
    if (best == KnockoutLegKind.none) return null;
    for (final leg in _seen) {
      if (leg.kind == KnockoutLegKind.game && leg.index != null) {
        return leg.index;
      }
    }
    for (final leg in _seen) {
      if (leg.kind == best && leg.index != null) return leg.index;
    }
    return null;
  }

  static int _rank(KnockoutLegKind kind) => switch (kind) {
    KnockoutLegKind.none => 0,
    KnockoutLegKind.game => 1,
    KnockoutLegKind.timeControl => 2,
    KnockoutLegKind.tiebreak => 3,
    KnockoutLegKind.decider => 4,
    KnockoutLegKind.reset => 5,
  };
}

/// The legs a phrase consists of, or null when anything in it is not a leg
/// word, a number or filler. A number belongs to the leg word before it,
/// else to the one after it ("1a partida", "2. oyun").
List<({KnockoutLegKind kind, int? index})>? _legPhrase(String phrase) {
  var rest = phrase.trim();
  if (rest.isEmpty) return null;
  final legs = <({KnockoutLegKind kind, int? index})>[];
  int? pendingNumber;
  var sawLegWord = false;
  while (rest.isNotEmpty) {
    final number = _legNumber.firstMatch(rest);
    if (number != null) {
      final value = int.parse(number[1]!);
      if (legs.isNotEmpty && legs.last.index == null) {
        legs[legs.length - 1] = (kind: legs.last.kind, index: value);
      } else {
        pendingNumber ??= value;
      }
      rest = rest.substring(number.end).trim();
      continue;
    }
    _LegWord? word;
    Match? wordMatch;
    for (final candidate in _legWords) {
      final match = candidate.pattern.firstMatch(rest);
      if (match != null) {
        word = candidate;
        wordMatch = match;
        break;
      }
    }
    if (word != null && wordMatch != null) {
      sawLegWord = true;
      legs.add((kind: word.kind, index: pendingNumber));
      pendingNumber = null;
      rest = rest.substring(wordMatch.end).trim();
      continue;
    }
    final filler = sawLegWord || legs.isNotEmpty
        ? _legFiller.firstMatch(rest)
        : null;
    if (filler != null) {
      rest = rest.substring(filler.end).trim();
      continue;
    }
    // Punctuation between legs ("Blitz Playoff 1 — Game 1" splits earlier;
    // "Game 1/2" and "(rapid)" stay here).
    final punctuation = RegExp(r'^[()\[\]/,;+&]+').firstMatch(rest);
    if (punctuation != null) {
      rest = rest.substring(punctuation.end).trim();
      continue;
    }
    return null;
  }
  return sawLegWord ? legs : null;
}

// ---------------------------------------------------------------------------
// Normalisation tables

const Map<String, String> _fold = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ā': 'a',
  'ă': 'a',
  'ą': 'a',
  'æ': 'ae',
  'ç': 'c',
  'ć': 'c',
  'č': 'c',
  'ď': 'd',
  'đ': 'd',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ę': 'e',
  'ě': 'e',
  'ğ': 'g',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ī': 'i',
  'ı': 'i',
  'ł': 'l',
  'ľ': 'l',
  'ñ': 'n',
  'ń': 'n',
  'ň': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ø': 'o',
  'ō': 'o',
  'ő': 'o',
  'œ': 'oe',
  'ř': 'r',
  'ś': 's',
  'š': 's',
  'ş': 's',
  'ș': 's',
  'ß': 'ss',
  'ť': 't',
  'ț': 't',
  'ţ': 't',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ū': 'u',
  'ů': 'u',
  'ű': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ź': 'z',
  'ż': 'z',
  'ž': 'z',
  'ё': 'е',
  '\u00a0': ' ',
  '’': "'",
};

/// Compound words whose hyphen is often typed with spaces.
final List<RegExp> _spacedCompounds = [
  RegExp(r'(тай)\s*[-–—]\s*(брейк)', unicode: true),
  RegExp(r'(tie)\s+[-–—]\s*(breaks?)'),
  RegExp(r'(tie)\s*[-–—]\s+(breaks?)'),
  RegExp(r'(play)\s+[-–—]\s*(offs?)'),
  RegExp(r'(play)\s*[-–—]\s+(offs?)'),
  RegExp(r'(semi|demi|quarter)\s+[-–—]\s*(final\w*)'),
  RegExp(r'(semi|demi|quarter)\s*[-–—]\s+(final\w*)'),
];
final List<RegExp> _spacedCompoundsOriginal = [
  for (final pattern in _spacedCompounds)
    RegExp(pattern.pattern, caseSensitive: false, unicode: true),
];

String _slug(String folded) => folded
    .replaceAll('&', ' and ')
    .replaceAll(RegExp(r'[^a-z0-9а-я]+', unicode: true), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');
