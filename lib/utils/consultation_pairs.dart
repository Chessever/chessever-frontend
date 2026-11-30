// Consultation pairs (`tours.info.consultationPairs`): one rule, four copies.
//
// Pure Dart on purpose (no Flutter import), so chessever_frontend_desktop
// carries the same file at the same path (written for language version 3.7,
// so no null-aware elements). The web copy is
// chessever_web_frontend `src/broadcast/lib/consultation-pairs.ts`. Change
// one, change all, each with the London Chess Classic 2026 Pro Biz Cup
// fixture (tour `y4zMp0Kj`) in its tests.
//
// A side of a board can be a PAIR playing one board together (a pro and a
// business partner). The feed gives one string per side ("GM Nihal Sarin &
// Etan IIfeld") with no FIDE id, title, federation or rating. The tour's
// `info.consultationPairs` names the members. Every pair behaviour is gated on
// an exact (trimmed, case-insensitive) match of that side string: no map, no
// match, or a malformed map leaves the side exactly as it was. Never split a
// name on " & " by itself: team names like "BOSNIA & HERZEGOVINA1" exist.
//
// The side string stays the side's identity everywhere (standings, scorecard
// ids, favourites, score lookups). A member's FIDE id is display and
// per-member profile data only; it never replaces the side's identity.

/// The lookup key for a side name: trimmed and lower-cased.
String consultationSideKey(String side) => side.trim().toLowerCase();

final RegExp _whitespace = RegExp(r'\s+');
final RegExp _federation = RegExp(r'^[A-Z]{3}$');

/// One member of a pair, in display order (the pro first).
class ConsultationPairMember {
  const ConsultationPairMember({
    required this.name,
    this.title,
    this.fideId,
    this.fed,
    this.short,
  });

  /// Display name, "Given Surname" ("Nihal Sarin").
  final String name;

  /// Upper-case FIDE title ("GM"), or null.
  final String? title;

  /// Positive FIDE id, or null. Display and profile data only.
  final int? fideId;

  /// Upper-case three-letter federation ("IND"), or null.
  final String? fed;

  /// Explicit short display name, or null to use the last token of [name].
  final String? short;

  /// The member's name in tight slots: [short], else the last
  /// whitespace-separated token of [name] ("Colm O'Shea" -> "O'Shea").
  String get shortName {
    final explicit = short;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final tokens = name.trim().split(_whitespace);
    return tokens.isEmpty ? name.trim() : tokens.last;
  }

  /// `[title ]name` ("GM Nihal Sarin", "Etan Ilfeld").
  String get fullLabel => title == null ? name : '$title $name';

  /// Up to two letters: the first letter of the first and last name tokens
  /// ("Nihal Sarin" -> "NS"), upper-cased.
  String get initials {
    final tokens = [
      for (final token in name.trim().split(_whitespace))
        if (token.isNotEmpty) token,
    ];
    if (tokens.isEmpty) return '';
    String first(String token) => String.fromCharCode(token.runes.first);
    if (tokens.length == 1) return first(tokens.first).toUpperCase();
    return '${first(tokens.first)}${first(tokens.last)}'.toUpperCase();
  }

  /// Parses one member; null when it is not valid (no non-empty name).
  static ConsultationPairMember? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final name = _text(raw['name']);
    if (name == null) return null;
    final title = _text(raw['title'])?.toUpperCase();
    final fed = _text(raw['fed'])?.toUpperCase();
    return ConsultationPairMember(
      name: name,
      title: title,
      fideId: _positiveInt(raw['fideId']),
      fed: fed != null && _federation.hasMatch(fed) ? fed : null,
      short: _text(raw['short']),
    );
  }

  Map<String, Object> toJson() => {
    'name': name,
    if (title != null) 'title': title!,
    if (fideId != null) 'fideId': fideId!,
    if (fed != null) 'fed': fed!,
    if (short != null) 'short': short!,
  };

  @override
  bool operator ==(Object other) =>
      other is ConsultationPairMember &&
      other.name == name &&
      other.title == title &&
      other.fideId == fideId &&
      other.fed == fed &&
      other.short == short;

  @override
  int get hashCode => Object.hash(name, title, fideId, fed, short);

  @override
  String toString() => 'ConsultationPairMember($fullLabel, fideId: $fideId)';
}

/// One side of a board played by two or more people together.
class ConsultationPair {
  const ConsultationPair({required this.side, required this.members});

  /// The exact side string the feed uses (`games.players[].name`).
  final String side;

  /// Two or more members, in display order.
  final List<ConsultationPairMember> members;

  /// The lookup key of [side].
  String get key => consultationSideKey(side);

  /// Member short names joined with " & " ("Sarin & Ilfeld"): tab titles,
  /// pins, game titles, wherever a surname stands for a 1v1 player.
  String get shortLabel => members.map((m) => m.shortName).join(' & ');

  /// Members as `[title ]name` joined with " & "
  /// ("GM Nihal Sarin & Etan Ilfeld"): wherever a full name is used, and the
  /// screen-reader text of every pair label.
  String get fullLabel => members.map((m) => m.fullLabel).join(' & ');

  /// Parses one entry; null when it is not valid (no side, or fewer than two
  /// valid members).
  static ConsultationPair? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final side = raw['side'];
    if (side is! String || side.trim().isEmpty) return null;
    final rawMembers = raw['members'];
    if (rawMembers is! List) return null;
    // No null-aware elements: the desktop repo is on language version 3.7.
    final members = <ConsultationPairMember>[];
    for (final rawMember in rawMembers) {
      final member = ConsultationPairMember.tryParse(rawMember);
      if (member != null) members.add(member);
    }
    if (members.length < 2) return null;
    return ConsultationPair(side: side, members: List.unmodifiable(members));
  }

  Map<String, Object> toJson() => {
    'side': side,
    'members': [for (final member in members) member.toJson()],
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ConsultationPair ||
        other.side != side ||
        other.members.length != members.length) {
      return false;
    }
    for (var i = 0; i < members.length; i++) {
      if (other.members[i] != members[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(side, Object.hashAll(members));

  @override
  String toString() => 'ConsultationPair($side -> $fullLabel)';
}

/// The parsed `info.consultationPairs` of one tour.
class ConsultationPairs {
  const ConsultationPairs._(this.pairs, this._byKey);

  /// No pairs: every side renders as a single player.
  static const ConsultationPairs none = ConsultationPairs._(
    <ConsultationPair>[],
    <String, ConsultationPair>{},
  );

  /// Valid entries in source order, duplicates of an earlier key dropped.
  final List<ConsultationPair> pairs;
  final Map<String, ConsultationPair> _byKey;

  bool get isEmpty => pairs.isEmpty;
  bool get isNotEmpty => pairs.isNotEmpty;

  /// Parses `info.consultationPairs`. Anything but a list is no pairs;
  /// invalid entries are skipped and the first valid entry for a key wins.
  static ConsultationPairs parse(Object? raw) {
    if (raw is! List) return none;
    final pairs = <ConsultationPair>[];
    final byKey = <String, ConsultationPair>{};
    for (final entry in raw) {
      final pair = ConsultationPair.tryParse(entry);
      if (pair == null || byKey.containsKey(pair.key)) continue;
      byKey[pair.key] = pair;
      pairs.add(pair);
    }
    if (pairs.isEmpty) return none;
    return ConsultationPairs._(List.unmodifiable(pairs), byKey);
  }

  /// The pair whose side matches [sideName] (trimmed, case-insensitive), or
  /// null: then the side is a single player and nothing changes.
  ConsultationPair? lookup(String? sideName) {
    if (sideName == null || _byKey.isEmpty) return null;
    return _byKey[consultationSideKey(sideName)];
  }

  List<Map<String, Object>> toJson() => [
    for (final pair in pairs) pair.toJson(),
  ];
}

String? _text(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

final RegExp _digits = RegExp(r'^\d+$');

/// The largest integer a JSON number holds exactly (2^53 - 1), the web copy's
/// `Number.isSafeInteger` bound.
const int _maxSafeInteger = 9007199254740991;

/// A positive safe integer from a JSON number or a string of digits only, as
/// the web copy reads it ("401307" yes; "4e5", "12.0", "+5", 1e20 no).
int? _positiveInt(Object? value) {
  num? number;
  if (value is num) {
    number = value;
  } else if (value is String && _digits.hasMatch(value.trim())) {
    number = int.tryParse(value.trim());
  }
  if (number == null || !number.isFinite) return null;
  if (number <= 0 || number > _maxSafeInteger) return null;
  if (number != number.truncateToDouble()) return null;
  return number.toInt();
}
