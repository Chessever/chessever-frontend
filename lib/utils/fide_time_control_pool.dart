/// Which FIDE rating list a game belongs to: `standard`, `rapid` or `blitz`.
///
/// The list decides the K-factor and the rating a change is counted from, so
/// a wrong list is a wrong number: a 2523 classical player with a rapid
/// rating of 2201 has K 10 in one and K 40 in the other.
///
/// A section (a tour) says what it is in three places, and this file reads
/// them in the order they can be trusted:
///
/// 1. The section's own clock (`tours.info.tc`), by FIDE arithmetic. Where a
///    clock and a label disagree in production, the clock is right: 3+2 is
///    blitz whatever the form said.
/// 2. `tours.info.fideTC` when it says rapid or blitz. Lichess pre-fills this
///    field with `standard`, so `standard` there is not a statement.
/// 3. The event's label (`group_broadcasts.time_control`): one value for
///    every section of an event, and wrong for classical sections whose
///    clock the data hub misreads (`90/40 + 30 min + 30 sec/move` was stored
///    as rapid).
///
/// Organizers clone a section and forget its clock, so the section's name
/// can overrule the clock: see [resolveTourFidePool].
///
/// Pure Dart on purpose: every string in `tours.info.tc` can be run through
/// it from a script.
library;

const _standard = 'standard';
const _rapid = 'rapid';
const _blitz = 'blitz';

/// `standard`, `rapid` or `blitz` for a stored pool word, else null.
String? normalizeFidePool(String? raw) {
  switch (raw?.trim().toLowerCase()) {
    case 'standard':
    case 'classical':
      return _standard;
    case 'rapid':
      return _rapid;
    case 'blitz':
      return _blitz;
  }
  return null;
}

final _nameStandard = RegExp(r'\b(?:standard|classical)\b');
// "Rápido", "Rapidas": the Spanish and Portuguese sections of production.
final _nameRapid = RegExp(r'\b(?:rapid|rapidplay|r[a\u00e1]pid[ao]s?)\b');
final _nameBlitz = RegExp(r'\bblitz\b');
final _nameSeparator = RegExp(r'[|:]');

Set<String> _poolsNamedIn(String text) => {
  if (_nameStandard.hasMatch(text)) _standard,
  if (_nameRapid.hasMatch(text)) _rapid,
  if (_nameBlitz.hasMatch(text)) _blitz,
};

/// The one list a section's name spells out, or null when it names none or
/// more than one. [ownPart] is true when the word stands in the section's
/// own part of the name, after a `|` or `:` ("... | Standard",
/// "...: Super Rapidplay", "World Rapid & Blitz | Blitz"), and not in the
/// event's ("Blitz Fuel Invitational | GM-A"). "Classic" is not read: whole
/// events are named so.
({String pool, bool ownPart})? _poolNamedBy(String? sectionName) {
  final name = sectionName?.toLowerCase();
  if (name == null || name.isEmpty) return null;
  final parts = name.split(_nameSeparator);
  if (parts.length > 1) {
    final last = _poolsNamedIn(parts.last);
    if (last.length == 1) return (pool: last.single, ownPart: true);
    final own = _poolsNamedIn(parts.skip(1).join(' '));
    if (own.length == 1) return (pool: own.single, ownPart: true);
  }
  final named = _poolsNamedIn(name);
  return named.length == 1 ? (pool: named.single, ownPart: false) : null;
}

/// The rating list of a section, from what the section says about itself.
///
/// [declared] is `tours.info.fideTC` (or the older `fideTc`), [clockText] is
/// `tours.info.tc`, [eventLabel] is `group_broadcasts.time_control`, and
/// [sectionName] is `tours.name`.
///
/// The clock decides, with one exception. A section cloned from another
/// keeps the other's clock: the classical section of a triathlon reading
/// "10 minutes + 5 seconds", a Super Rapidplay reading "40 moves in 90 min".
/// When the section's name spells out a different list than its clock, the
/// clock is the copy and the name is read instead, provided the word stands
/// in the section's own part of the name ("... | Blitz") or a rapid/blitz
/// `fideTC` says the same. A rapid/blitz `fideTC` on the clock's side keeps
/// the clock.
///
/// With no clock to read, the name comes before the event's label: the
/// section's own part of it first, then a rapid/blitz `fideTC`, then a list
/// anywhere in the name ("... International Open Rapid ... 2026").
String resolveTourFidePool({
  String? declared,
  String? clockText,
  String? eventLabel,
  String? sectionName,
}) {
  final stated = normalizeFidePool(declared);
  final explicit = stated == _rapid || stated == _blitz ? stated : null;
  final named = _poolNamedBy(sectionName);
  final fromClock = fidePoolFromTimeControlText(clockText);
  if (fromClock != null) {
    final clockIsACopy =
        named != null &&
        named.pool != fromClock &&
        explicit != fromClock &&
        (named.ownPart || explicit == named.pool);
    return clockIsACopy ? named.pool : fromClock;
  }
  if (named != null && named.ownPart) return named.pool;
  if (explicit != null) return explicit;
  if (named != null) return named.pool;
  final label = eventLabel?.trim().toLowerCase();
  if (label == null || label.isEmpty || label == 'classical') return _standard;
  return label;
}

/// FIDE's line between the lists, for a clock of [baseSeconds] plus
/// [incrementSeconds] a move: the time a player has for 60 moves.
String _poolForSeconds(int baseSeconds, int incrementSeconds) {
  final seconds = baseSeconds + 60 * incrementSeconds;
  if (seconds <= 600) return _blitz;
  if (seconds < 3600) return _rapid;
  return _standard;
}

final _pgnTimeControlTag = RegExp(r'\[TimeControl "(\d+)(?:\+(\d+))?"\]');

/// The rating list a game's own `[TimeControl "A+B"]` tag names, or null when
/// the tag is missing, is not one plain clock, or can be read two ways.
///
/// PGN counts the base in seconds, but most organizer files write minutes:
/// `90+30` is ninety minutes, not ninety seconds. A base of 300 or more is
/// seconds. Below that, a base that is no whole number of minutes when read
/// as seconds (90, 45, 15, 10) is minutes, and 180 or 240 is seconds (three
/// or four minutes). 60 and 120 are both a real blitz clock and a real
/// classical one, so they are left to the section unless both readings agree.
///
/// Two more are left to the section: a lone number under 60 (`"30"`, `"5"`:
/// in production that is the increment of a clock whose base was lost), and
/// ten minutes flat ([isTenMinuteFlatPgnTimeControlTag]).
String? fidePoolFromPgnTimeControlTag(String? pgn) {
  if (pgn == null || pgn.isEmpty) return null;
  final tag = _pgnTimeControlTag.firstMatch(pgn);
  if (tag == null) return null;
  final base = int.tryParse(tag.group(1)!);
  final increment = int.tryParse(tag.group(2) ?? '0');
  if (base == null || increment == null || base <= 0) return null;
  if (tag.group(2) == null && base < 60) return null;
  if (increment == 0 && (base == 600 || base == 10)) return null;
  if (base >= 300) return _poolForSeconds(base, increment);

  final asSeconds = _poolForSeconds(base, increment);
  final asMinutes = _poolForSeconds(base * 60, increment);
  if (asSeconds == asMinutes) return asSeconds;
  final secondsMakeSense = base % 60 == 0;
  final minutesMakeSense = base < 180;
  if (secondsMakeSense == minutesMakeSense) return null;
  return secondsMakeSense ? asSeconds : asMinutes;
}

final _tenMinuteFlatTag = RegExp(r'\[TimeControl "(?:600(?:\+0)?|10\+0)"\]');

/// A game tagged with ten minutes and no increment. That is blitz by FIDE's
/// letter and run as rapid by the events that use it, so the section says
/// which; it is never a classical game.
bool isTenMinuteFlatPgnTimeControlTag(String? pgn) =>
    pgn != null && _tenMinuteFlatTag.hasMatch(pgn);

const _minuteUnit =
    r"(?:minutes|minutos|minuten|minute|minuto|mins|min|mn|dakika|dak|m|')"
    r'(?![a-z])\.?';
const _secondUnit =
    r'(?:seconds|second|secs|sec|segundos|segundo|segs|seg|sekunden|sekund|sek'
    r'|saniye|san|s|")'
    r'(?![a-z])\.?';

final _digit = RegExp(r'\d');
final _number = RegExp(r'\d+');
final _whitespace = RegExp(r'\s+');
// Typographic primes and quotes, and a stray combining accent.
final _primes = RegExp('[\u2018\u2019\u2032\u00b4\u0060\u0301]');
final _doublePrimes = RegExp('[\u201c\u201d\u2033]');
final _leadingMinuteUnit = RegExp('^\\s*$_minuteUnit');
final _leadingSecondUnit = RegExp('^\\s*$_secondUnit');

/// Words that mean the text holds more than one control: a festival's
/// sections, classical rounds with a rapid playoff, a match of several games.
final _severalControls = RegExp(
  r'\||&|\band\b|\bvs\b|\bopponent\b|\brounds?\b|\brondas?\b|\brunden?\b'
  r'|tie[- ]?breaks?|play[- ]?offs?|\btb\b|\bfinals?\b|armag|\bsections?\b'
  r'|\bboards?\b|\bgames\b|\bstages?\b|\d\s*x\b|\bx\s*\d'
  // A range such as "R1-4" or "1-3:", but not "1h30/40 - 30' + 30''".
  r'''|(?<![\d.,:])\d{1,2}\s?-\s?\d{1,2}(?![\d'"])''',
);

final _standardWord = RegExp(
  r'\b(?:classical|classic|cl[a\u00e1]sico|standard|std)\b',
);
final _rapidWord = RegExp(r'\brapid\b');
final _blitzWord = RegExp(r'\bblitz\b');

/// What may stand in front of the clock: a pool word, a bracket, "G/", and
/// "all moves in".
final _leadIn = RegExp(
  r'^(?:(?:classical|classic|cl[a\u00e1]sico|standard|std|rapid|blitz)\s*[:\-]?\s*)?'
  r'[\[(]*'
  r'(?:(?:game|g)\s*[:/]?\s*(?=\d))?'
  r'(?:all moves in\s+)?',
);

final _movesInLead = RegExp(r'^\d{2}\s*moves?\s+in\s+');
final _hoursLead = RegExp(
  r'^[1-9]\d?(?:[.,]\d)?\s*(?:hours?|horas?|hrs?|h)(?![a-z])',
);
final _colonLead = RegExp(r'^([1-9]):([0-5]\d)(?:\.00)?\s*\+\s*(\d{0,2})');
final _movesSlashLead = RegExp(r'^(\d{2,3})\s*/\s*(\d{2,3})(?!\d)');
final _leadingNumber = RegExp(r'^(\d{1,4})\s*');
final _bareClockContext = RegExp(r'^(?:\+|/|;|d\s*\d)');
final _secondsClock = RegExp(r'^(\d{3,4})\s*\+\s*(\d{1,2})$');
// "90+30 / 15+10": a second clock after the first.
final _secondBareClock = RegExp(r'^\+\s*\d{1,2}(?!\d).*?\d{1,3}\s*\+\s*\d');
// "60+1", "120+0": one and two minutes, written in seconds.
final _bulletIncrement = RegExp(r'^\+\s*[0-4](?!\d)');
final _delayMark = RegExp(r'(?:^|[\s;,/])d$');
final _fromMove = RegExp(
  r'\b(?:from|desde|starting)\b[^0-9+]{0,40}\d{1,2}(?:st|nd|rd|th)?',
);

// A section's clock is the same string on every one of its games, and the
// scorecard asks for each game on every build. Null answers are kept too.
final _readClocks = <String, String?>{};

/// The rating list a section's clock text (`tours.info.tc`) describes, or
/// null when the text is not one clock this can read with certainty.
///
/// It answers or it declines; it never guesses. A text with several controls
/// (`Rounds 1-11: 90+30 | Playoff: 15+10`), a number it cannot place, or the
/// exact ten-minute line with no increment (blitz by FIDE's letter, sold as
/// rapid by the events that use it) all return null, and the caller falls
/// back to the section's label and the event's.
///
/// A clock is rapid when base minutes plus increment seconds is more than 10
/// and less than 60 (the time for 60 moves), blitz at 10 or less, standard at
/// 60 or more. Any clock whose first period is an hour or longer is standard,
/// whatever follows it.
String? fidePoolFromTimeControlText(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  if (_readClocks.containsKey(raw)) return _readClocks[raw];
  if (_readClocks.length >= 512) _readClocks.clear();
  return _readClocks[raw] = _readClockText(raw);
}

String? _readClockText(String raw) {
  final text = _cleanClockText(raw);
  if (text.isEmpty || text.contains('bullet')) return null;
  final words = {
    if (_standardWord.hasMatch(text)) _standard,
    if (_rapidWord.hasMatch(text)) _rapid,
    if (_blitzWord.hasMatch(text)) _blitz,
  };
  if (words.length > 1) return null;
  final word = words.isEmpty ? null : words.single;
  if (!_digit.hasMatch(text)) return word;
  if (_severalControls.hasMatch(text)) return null;

  final clock = _poolFromClock(text.replaceFirst(_leadIn, ''));
  if (clock == null) return null;
  // "Rapid 3' + 2''" names one list and describes another.
  return word == null || word == clock ? clock : null;
}

String _cleanClockText(String raw) {
  var text = raw
      .toLowerCase()
      .replaceAll(_primes, "'")
      .replaceAll(_doublePrimes, '"')
      .replaceAll("''", '"')
      .replaceAll(_whitespace, ' ')
      .trim();
  // A value saved with its quotation marks: "10 min + 5 sec".
  if (text.startsWith('"')) {
    text = text.substring(1);
    if (text.endsWith('"')) text = text.substring(0, text.length - 1);
    text = text.trim();
  }
  return text;
}

String? _poolFromClock(String clock) {
  var text = clock;
  // "40 moves in 90 min, then 30 minutes with 30 seconds added per move".
  final movesIn = _movesInLead.firstMatch(text);
  if (movesIn != null) text = text.substring(movesIn.end);

  if (_hoursLead.hasMatch(text)) return _standard;
  // "1:30 + 30s/move" is an hour and a half. "3:00 + 2" is three minutes.
  final colon = _colonLead.firstMatch(text);
  if (colon != null) {
    final hours = int.parse(colon.group(1)!);
    final increment = int.tryParse(colon.group(3)!) ?? 0;
    final hoursAndMinutes =
        hours <= 2 && (colon.group(2) != '00' || increment >= 10);
    return hoursAndMinutes ? _standard : null;
  }

  // "90/40 + 30 min + 30 sec/move" and the US "40/90, SD/30": minutes and a
  // move count, in either order. One of the two is the period.
  final movesSlash = _movesSlashLead.firstMatch(text);
  if (movesSlash != null) {
    final a = int.parse(movesSlash.group(1)!);
    final b = int.parse(movesSlash.group(2)!);
    return (a > b ? a : b) >= 60 ? _standard : null;
  }

  final lead = _leadingNumber.firstMatch(text);
  if (lead == null) return null;
  final base = int.parse(lead.group(1)!);
  var rest = text.substring(lead.end);
  if (_leadingSecondUnit.hasMatch(rest)) return null;
  final unit = _leadingMinuteUnit.firstMatch(rest);
  if (unit != null) {
    rest = rest.substring(unit.end);
  } else {
    // A number with no unit is a clock only when a clock follows it.
    if (base >= 300) {
      final seconds = _secondsClock.firstMatch(text);
      if (seconds == null) return null;
      final increment = int.parse(seconds.group(2)!);
      if (base == 600 && increment == 0) return null;
      return _poolForSeconds(base, increment);
    }
    if (base > 120 || !_bareClockContext.hasMatch(rest)) return null;
    // "30+ players" has a mark and no clock behind it.
    if (!_digit.hasMatch(rest)) return null;
    if (base >= 60 && _secondBareClock.hasMatch(rest)) return null;
    if ((base == 60 || base == 120) && _bulletIncrement.hasMatch(rest)) {
      return null;
    }
  }
  if (base <= 0 || base > 600) return null;
  if (base >= 60) return _standard;

  var increment = 0;
  final number = _number.firstMatch(rest);
  if (number != null) {
    final before = rest.substring(0, number.start).trimRight();
    var after = rest.substring(number.end);
    if (_leadingMinuteUnit.hasMatch(after)) return null;
    final seconds = _leadingSecondUnit.firstMatch(after);
    final marked =
        before.endsWith('+') ||
        before.endsWith(';') ||
        _delayMark.hasMatch(before);
    if (seconds == null && !marked) return null;
    // "2 min 30 sec" is a length of time, not a base and an increment.
    if (before.isEmpty) return null;
    final parsed = int.tryParse(number.group(0)!);
    if (parsed == null || parsed > 60) return null;
    increment = parsed;
    if (seconds != null) after = after.substring(seconds.end);
    // "from move 1" is not a second clock.
    if (_digit.hasMatch(after.replaceAll(_fromMove, ' '))) return null;
  }

  final total = base + increment;
  if (total >= 60) return _standard;
  if (total > 10) return _rapid;
  if (total == 10 && increment == 0) return null;
  return _blitz;
}
