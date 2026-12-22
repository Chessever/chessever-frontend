/// The Reports search and filter query and its address codec (Trello #1535).
///
/// The server contract is `docs/reports_search_contract.md` in
/// `chessever-frontend`. This file is the canonical Reports address codec
/// (`/app/reports[/<type|all>]?q=&types=&player=&color=&result=&presult=&tc=`
/// `&eco=&elo=&basis=&fed=&title=&event=&date=|from=&to=`); the key table is
/// in `docs/agents/deep-linking.md`. It is pure Dart with no imports,
/// because the phone carries a byte-for-byte copy
/// (`lib/screens/for_you/discovery/models/reports_address_codec.dart`) and maps
/// it to its own query model in `reports_link.dart`. Change the desktop file
/// first, then copy it over the phone's.
library;

/// The 10 report type keys the server accepts, in story order.
const List<String> kReportTypeKeys = [
  'missed_chance',
  'brilliant',
  'upside_down',
  'comeback',
  'one_blunder',
  'great_escape',
  'domination',
  'squeeze',
  'miniature',
  'marathon',
];

/// Absolute result values (`p_results`).
const List<String> kReportResultValues = ['white', 'black', 'draw'];

/// Player-relative result values (`p_player_results`), valid with a player.
const List<String> kReportPlayerResultValues = ['win', 'draw', 'loss'];

/// Time control values (`p_time_controls`). The UI shows the first three.
const List<String> kReportTimeControlValues = [
  'standard',
  'rapid',
  'blitz',
  'unknown',
];

/// Rating bases (`p_rating_basis`). Average is the default.
const List<String> kReportRatingBasisValues = ['average', 'max'];

const List<String> _uiTimeControls = ['standard', 'rapid', 'blitz'];

/// The longest query text sent to the server.
const int kReportsQueryMaxLength = 200;

/// The most distinct words the server accepts in a query, counted after its
/// fold (every run of characters that is not a letter or digit splits).
const int kReportsQueryMaxWords = 16;

/// The most values the server accepts in one list parameter.
const int kReportsMaxListValues = 100;

const Object _unset = Object();

/// One immutable Reports query: search text plus every server filter.
///
/// Active filters combine with AND; the values inside one filter with OR.
/// [playerName] is display data only: it is not part of the server query, the
/// address, equality or [queryKey].
class ReportsQuery {
  factory ReportsQuery({
    List<String> types = const [],
    String q = '',
    int? fideId,
    String? playerName,
    String? color,
    List<String> results = const [],
    List<String> playerResults = const [],
    List<String> timeControls = const [],
    String eco = '',
    int? ratingMin,
    int? ratingMax,
    String ratingBasis = 'average',
    List<String> feds = const [],
    List<String> titles = const [],
    List<String> tourIds = const [],
    String? eventName,
    DateTime? dateFrom,
    DateTime? dateTo,
  }) {
    final id = _normalizeFideId(fideId);
    var min = _normalizeRating(ratingMin);
    var max = _normalizeRating(ratingMax);
    // The whole scale is no bound, as on the phone.
    if (min != null && min <= 0) min = null;
    if (max != null && max >= 3500) max = null;
    if (min != null && max != null && min > max) {
      final swap = min;
      min = max;
      max = swap;
    }
    var from = _normalizeDay(dateFrom);
    var to = _normalizeDay(dateTo);
    if (from != null && to != null && from.isAfter(to)) {
      final swap = from;
      from = to;
      to = swap;
    }
    final tours = _normalizeTourIds(tourIds);
    final hasRating = min != null || max != null;
    return ReportsQuery._(
      types: _ordered(types, kReportTypeKeys),
      q: _normalizeQuery(q),
      fideId: id,
      playerName: id == null ? null : _normalizeName(playerName),
      color: id == null ? null : _normalizeColor(color),
      results: _ordered(results, kReportResultValues),
      playerResults:
          id == null
              ? const <String>[]
              : _ordered(playerResults, kReportPlayerResultValues),
      timeControls: _normalizeTimeControls(timeControls),
      eco: normalizeReportEco(eco),
      ratingMin: min,
      ratingMax: max,
      // The basis only means something with a bound.
      ratingBasis:
          hasRating && kReportRatingBasisValues.contains(ratingBasis)
              ? ratingBasis
              : 'average',
      feds: _normalizeCodes(feds, _fedPattern),
      titles: _normalizeCodes(titles, _titlePattern),
      tourIds: tours,
      eventName: tours.isEmpty ? null : _normalizeName(eventName),
      dateFrom: from,
      dateTo: to,
    );
  }

  const ReportsQuery._({
    required this.types,
    required this.q,
    required this.fideId,
    required this.playerName,
    required this.color,
    required this.results,
    required this.playerResults,
    required this.timeControls,
    required this.eco,
    required this.ratingMin,
    required this.ratingMax,
    required this.ratingBasis,
    required this.feds,
    required this.titles,
    required this.tourIds,
    required this.eventName,
    required this.dateFrom,
    required this.dateTo,
  });

  /// Nothing selected: every saved report, newest first.
  static const ReportsQuery empty = ReportsQuery._(
    types: [],
    q: '',
    fideId: null,
    playerName: null,
    color: null,
    results: [],
    playerResults: [],
    timeControls: [],
    eco: '',
    ratingMin: null,
    ratingMax: null,
    ratingBasis: 'average',
    feds: [],
    titles: [],
    tourIds: [],
    eventName: null,
    dateFrom: null,
    dateTo: null,
  );

  /// Report type keys, in [kReportTypeKeys] order.
  final List<String> types;

  /// Search text as typed, trimmed and clamped to the server's limits.
  final String q;

  /// Chosen player's FIDE id, or null.
  final int? fideId;

  /// Display name for [fideId], when known. Not sent to the server.
  final String? playerName;

  /// `white` or `black`, only with [fideId].
  final String? color;

  /// Absolute results, in [kReportResultValues] order.
  final List<String> results;

  /// Player-relative results, in [kReportPlayerResultValues] order.
  final List<String> playerResults;

  /// Time controls, in [kReportTimeControlValues] order.
  final List<String> timeControls;

  /// Normalized ECO expression (codes, families, ranges and `?`), or ''.
  final String eco;

  /// Inclusive average (or max) rating bounds.
  final int? ratingMin;
  final int? ratingMax;

  /// `average` (default) or `max`.
  final String ratingBasis;

  /// Upper-cased federation codes.
  final List<String> feds;

  /// Upper-cased titles.
  final List<String> titles;

  /// Tour ids of the chosen event (an event's categories are its tours),
  /// sorted, at most [kReportsMaxListValues].
  final List<String> tourIds;

  /// Display name for [tourIds], when known. Not sent to the server.
  final String? eventName;

  /// Inclusive UTC day bounds.
  final DateTime? dateFrom;
  final DateTime? dateTo;

  bool get isDefault =>
      types.isEmpty &&
      q.isEmpty &&
      fideId == null &&
      color == null &&
      results.isEmpty &&
      playerResults.isEmpty &&
      timeControls.isEmpty &&
      eco.isEmpty &&
      ratingMin == null &&
      ratingMax == null &&
      ratingBasis == 'average' &&
      feds.isEmpty &&
      titles.isEmpty &&
      tourIds.isEmpty &&
      dateFrom == null &&
      dateTo == null;

  bool get hasSearch => q.isNotEmpty;

  bool get hasFilters => activeFilterCount > 0;

  bool get hasAnyNarrowing => hasSearch || hasFilters;

  /// The number of active filter dimensions, not counting the search text.
  /// One report type is a tab, not a filter; several are a filter. The
  /// colour and player-result filters travel with the player.
  int get activeFilterCount {
    var count = 0;
    if (types.length > 1) count++;
    if (fideId != null) count++;
    if (color != null) count++;
    if (playerResults.isNotEmpty) count++;
    if (results.isNotEmpty) count++;
    if (timeControls.isNotEmpty) count++;
    if (eco.isNotEmpty) count++;
    if (ratingMin != null || ratingMax != null) count++;
    if (feds.isNotEmpty) count++;
    if (titles.isNotEmpty) count++;
    if (tourIds.isNotEmpty) count++;
    if (dateFrom != null || dateTo != null) count++;
    return count;
  }

  /// A copy with any field replaced. Nullable fields take `null` to clear;
  /// unset keeps the current value. Everything is normalized again.
  ReportsQuery copyWith({
    List<String>? types,
    String? q,
    Object? fideId = _unset,
    Object? playerName = _unset,
    Object? color = _unset,
    List<String>? results,
    List<String>? playerResults,
    List<String>? timeControls,
    String? eco,
    Object? ratingMin = _unset,
    Object? ratingMax = _unset,
    String? ratingBasis,
    List<String>? feds,
    List<String>? titles,
    List<String>? tourIds,
    Object? eventName = _unset,
    Object? dateFrom = _unset,
    Object? dateTo = _unset,
  }) {
    return ReportsQuery(
      types: types ?? this.types,
      q: q ?? this.q,
      fideId: identical(fideId, _unset) ? this.fideId : fideId as int?,
      playerName:
          identical(playerName, _unset)
              ? this.playerName
              : playerName as String?,
      color: identical(color, _unset) ? this.color : color as String?,
      results: results ?? this.results,
      playerResults: playerResults ?? this.playerResults,
      timeControls: timeControls ?? this.timeControls,
      eco: eco ?? this.eco,
      ratingMin:
          identical(ratingMin, _unset) ? this.ratingMin : ratingMin as int?,
      ratingMax:
          identical(ratingMax, _unset) ? this.ratingMax : ratingMax as int?,
      ratingBasis: ratingBasis ?? this.ratingBasis,
      feds: feds ?? this.feds,
      titles: titles ?? this.titles,
      tourIds: tourIds ?? this.tourIds,
      eventName:
          identical(eventName, _unset) ? this.eventName : eventName as String?,
      dateFrom:
          identical(dateFrom, _unset) ? this.dateFrom : dateFrom as DateTime?,
      dateTo: identical(dateTo, _unset) ? this.dateTo : dateTo as DateTime?,
    );
  }

  /// The query as the server reads it. Names are excluded.
  String get queryKey => reportsQueryUri(this).toString();

  /// Address query parameters, defaults omitted, in one fixed order.
  Map<String, String> toQueryParameters() {
    final params = <String, String>{};
    if (q.isNotEmpty) params['q'] = q;
    if (types.length > 1) params['types'] = types.join(',');
    if (fideId != null) params['player'] = '$fideId';
    if (color != null && fideId != null) params['color'] = color!;
    if (results.isNotEmpty) params['result'] = results.join(',');
    if (playerResults.isNotEmpty && fideId != null) {
      params['presult'] = playerResults.join(',');
    }
    if (timeControls.isNotEmpty) params['tc'] = timeControls.join(',');
    if (eco.isNotEmpty) params['eco'] = eco;
    final elo = _eloParameter(ratingMin, ratingMax);
    if (elo != null) params['elo'] = elo;
    if (ratingBasis == 'max') params['basis'] = 'max';
    final from = dateFrom;
    final to = dateTo;
    if (from != null && to != null && from == to) {
      // One day keeps the legacy `date=` link every app already reads.
      params['date'] = _dayString(from);
    } else {
      if (from != null) params['from'] = _dayString(from);
      if (to != null) params['to'] = _dayString(to);
    }
    if (feds.isNotEmpty) params['fed'] = feds.join(',');
    if (titles.isNotEmpty) params['title'] = titles.join(',');
    if (tourIds.isNotEmpty) params['event'] = tourIds.join(',');
    return params;
  }

  /// The address path: the single type's key, `all` when narrowed otherwise,
  /// and the bare path when nothing is selected.
  String get path {
    if (types.length == 1) return '/app/reports/${types.single}';
    if (isDefault) return '/app/reports';
    return '/app/reports/all';
  }

  @override
  bool operator ==(Object other) =>
      other is ReportsQuery &&
      q == other.q &&
      fideId == other.fideId &&
      color == other.color &&
      eco == other.eco &&
      ratingMin == other.ratingMin &&
      ratingMax == other.ratingMax &&
      ratingBasis == other.ratingBasis &&
      dateFrom == other.dateFrom &&
      dateTo == other.dateTo &&
      _sameList(types, other.types) &&
      _sameList(results, other.results) &&
      _sameList(playerResults, other.playerResults) &&
      _sameList(timeControls, other.timeControls) &&
      _sameList(feds, other.feds) &&
      _sameList(titles, other.titles) &&
      _sameList(tourIds, other.tourIds);

  @override
  int get hashCode => Object.hash(
    q,
    fideId,
    color,
    eco,
    ratingMin,
    ratingMax,
    ratingBasis,
    dateFrom,
    dateTo,
    Object.hashAll(types),
    Object.hashAll(results),
    Object.hashAll(playerResults),
    Object.hashAll(timeControls),
    Object.hashAll(feds),
    Object.hashAll(titles),
    Object.hashAll(tourIds),
  );

  @override
  String toString() => 'ReportsQuery($queryKey)';
}

/// The address for [query]: `/app/reports[/<type|all>][?…]`.
Uri reportsQueryUri(ReportsQuery query) {
  final params = query.toQueryParameters();
  return Uri(path: query.path, queryParameters: params.isEmpty ? null : params);
}

/// Reads a Reports address. Each key is validated on its own; an invalid or
/// unknown value is dropped without voiding the others.
ReportsQuery parseReportsQuery(Uri uri) {
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  var pathType = '';
  final reportsIndex = segments.indexOf('reports');
  if (reportsIndex >= 0 && reportsIndex + 1 < segments.length) {
    pathType = segments[reportsIndex + 1].trim().toLowerCase();
  }
  if (!kReportTypeKeys.contains(pathType)) pathType = '';

  final params = uri.queryParameters;
  String? value(String key) {
    final raw = params[key]?.trim();
    return raw == null || raw.isEmpty ? null : raw;
  }

  var types = <String>[];
  final typesParam = value('types');
  if (typesParam != null) {
    types = _ordered(typesParam.split(','), kReportTypeKeys);
  }
  if (types.isEmpty && pathType.isNotEmpty) types = [pathType];

  final q = _normalizeQuery(value('q') ?? '');

  final playerRaw = value('player');
  int? fideId;
  if (playerRaw != null && RegExp(r'^\d{1,10}$').hasMatch(playerRaw)) {
    final parsed = int.tryParse(playerRaw);
    if (parsed != null && parsed > 0) fideId = parsed;
  }

  final colorRaw = value('color')?.toLowerCase();
  final color =
      fideId != null && (colorRaw == 'white' || colorRaw == 'black')
          ? colorRaw
          : null;

  List<String> words(String key) => [
    for (final word in (value(key) ?? '').split(','))
      if (word.trim().isNotEmpty) word.trim().toLowerCase(),
  ];
  final results = _ordered(words('result'), kReportResultValues);
  final playerResults =
      fideId == null
          ? const <String>[]
          : _ordered(words('presult'), kReportPlayerResultValues);

  final tcRaw = value('tc');
  final timeControls =
      tcRaw == null
          ? <String>[]
          : _normalizeTimeControls(
            tcRaw.split(',').map((s) => s.trim().toLowerCase()),
          );

  // Each ECO token is read on its own: a bad one is dropped, not the key.
  final eco = normalizeReportEco(value('eco') ?? '', lenient: true);

  final eloRaw = value('elo');
  int? ratingMin;
  int? ratingMax;
  if (eloRaw != null) {
    final dash = eloRaw.indexOf('-');
    String? lowText;
    String? highText;
    if (dash < 0) {
      lowText = eloRaw;
    } else {
      lowText = eloRaw.substring(0, dash).trim();
      highText = eloRaw.substring(dash + 1).trim();
    }
    int? parseBound(String? text, {required bool low}) {
      if (text == null || text.isEmpty) return null;
      if (!RegExp(r'^\d{1,4}$').hasMatch(text)) return low ? -1 : -2;
      return int.tryParse(text)?.clamp(0, 3500).toInt();
    }

    var low = parseBound(lowText, low: true);
    var high = parseBound(highText, low: false);
    if (low == -1 || high == -2) {
      low = null;
      high = null;
    }
    if (low != null && high != null && low > high) {
      final swap = low;
      low = high;
      high = swap;
    }
    ratingMin = low;
    ratingMax = high;
  }

  final basis = value('basis')?.toLowerCase() == 'max' ? 'max' : 'average';

  DateTime? dateFrom;
  DateTime? dateTo;
  final legacyDay = _parseDay(value('date'));
  if (legacyDay != null) {
    dateFrom = legacyDay;
    dateTo = legacyDay;
  } else {
    dateFrom = _parseDay(value('from'));
    dateTo = _parseDay(value('to'));
    if (dateFrom != null && dateTo != null && dateFrom.isAfter(dateTo)) {
      final swap = dateFrom;
      dateFrom = dateTo;
      dateTo = swap;
    }
  }

  final feds = splitReportCodes(value('fed') ?? '');
  final titles = splitReportCodes(value('title') ?? '');
  final tourIds = (value('event') ?? '').split(',');

  return ReportsQuery(
    types: types,
    q: q,
    fideId: fideId,
    color: color,
    results: results,
    playerResults: playerResults,
    timeControls: timeControls,
    eco: eco,
    ratingMin: ratingMin,
    ratingMax: ratingMax,
    ratingBasis: basis,
    feds: feds,
    titles: titles,
    tourIds: tourIds,
    dateFrom: dateFrom,
    dateTo: dateTo,
  );
}

/// Splits a federation or title field on commas and spaces.
List<String> splitReportCodes(String raw) => [
  for (final part in raw.split(RegExp(r'[\s,]+')))
    if (part.trim().isNotEmpty) part.trim(),
];

/// Whether every code in [raw] is a federation (three letters).
bool reportFedsAreValid(String raw) =>
    splitReportCodes(raw).every((c) => _fedPattern.hasMatch(c.toUpperCase()));

/// Whether every code in [raw] is a title (one to four letters).
bool reportTitlesAreValid(String raw) =>
    splitReportCodes(raw).every((c) => _titlePattern.hasMatch(c.toUpperCase()));

/// The ECO tokens the server's `p_eco` takes (`B90`, `B9`, `B`, `B20-B99`,
/// `?`), split from a normalized [ReportsQuery.eco].
List<String> reportEcoTokens(String eco) =>
    eco.isEmpty ? const [] : eco.split(',');

/// Normalizes an ECO expression: upper case, comma-, space- or
/// `+`-separated codes, families, ranges (`B20-B99`, `B2-C`) and `?`, sorted,
/// deduplicated and capped at [kReportsMaxListValues]. Strict (the default)
/// returns '' when any token is malformed or a range runs backwards; with
/// [lenient] such tokens are dropped and the rest kept (an address).
String normalizeReportEco(String raw, {bool lenient = false}) {
  final valid = <String>[];
  // Spaces around a range dash belong to the range: "B20 - B99".
  final text = raw.toUpperCase().replaceAll(RegExp(r'\s*-\s*'), '-');
  for (final token in text.split(RegExp(r'[\s,+]+'))) {
    if (token.isEmpty) continue;
    final normalized = _ecoToken(token);
    if (normalized == null) {
      if (lenient) continue;
      return '';
    }
    valid.add(normalized);
  }
  valid.sort();
  final seen = <String>{};
  final unique = <String>[];
  for (final token in valid) {
    if (unique.length >= kReportsMaxListValues) break;
    if (seen.add(token)) unique.add(token);
  }
  return unique.join(',');
}

String? _ecoToken(String token) {
  if (token == '?') return token;
  final range = RegExp(
    r'^([A-E])(\d{1,2})?-([A-E])(\d{1,2})?$',
  ).firstMatch(token);
  if (range != null) {
    final low = _ecoBound(range.group(1)!, range.group(2), high: false);
    final high = _ecoBound(range.group(3)!, range.group(4), high: true);
    if (low.compareTo(high) > 0) return null;
    return '$low-$high';
  }
  if (RegExp(r'^[A-E](\d{1,2})?$').hasMatch(token)) return token;
  return null;
}

/// Whether [raw] is an acceptable ECO expression (blank is acceptable).
bool reportEcoIsValid(String raw) =>
    raw.trim().isEmpty || normalizeReportEco(raw).isNotEmpty;

String _ecoBound(String letter, String? digits, {required bool high}) {
  final number = (digits ?? '').padRight(2, high ? '9' : '0');
  return '$letter$number';
}

/// The server's word: a run of letters, digits and combining marks (its fold
/// strips the marks after NFD, so they never split a word there).
final RegExp _queryWord = RegExp(r'[\p{L}\p{N}\p{M}]+', unicode: true);

String _normalizeQuery(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), ' ');
  var text = cleaned.trim();
  if (text.isEmpty) return '';
  final runes = text.runes.toList(growable: false);
  if (runes.length > kReportsQueryMaxLength) {
    text = String.fromCharCodes(runes.take(kReportsQueryMaxLength)).trimRight();
  }
  // Count words as the server does after its fold: punctuation splits
  // ("1.e4", "caro-kann", a pasted address), and repeated words count once.
  // The text is cut before the first word past the limit.
  final seen = <String>{};
  for (final match in _queryWord.allMatches(text)) {
    if (seen.add(match.group(0)!.toLowerCase()) &&
        seen.length > kReportsQueryMaxWords) {
      text = text.substring(0, match.start).trimRight();
      break;
    }
  }
  return text;
}

int? _normalizeFideId(int? value) =>
    value != null && value > 0 && value <= 9007199254740991 ? value : null;

String? _normalizeName(String? raw) {
  final text = raw?.trim();
  return text == null || text.isEmpty ? null : text;
}

String? _normalizeColor(String? raw) {
  final value = raw?.trim().toLowerCase();
  return value == 'white' || value == 'black' ? value : null;
}

int? _normalizeRating(int? value) => value?.clamp(0, 3500).toInt();

DateTime? _normalizeDay(DateTime? value) {
  if (value == null) return null;
  final utc = value.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day);
}

List<String> _ordered(Iterable<String> values, List<String> order) {
  final present = <String>{};
  for (final raw in values) {
    final value = raw.trim();
    if (order.contains(value)) present.add(value);
  }
  return List.unmodifiable([
    for (final value in order)
      if (present.contains(value)) value,
  ]);
}

List<String> _normalizeTimeControls(Iterable<String> values) {
  final mapped = <String>[];
  for (final raw in values) {
    final value = raw.trim().toLowerCase();
    if (value == 'classical') {
      mapped.add('standard');
    } else if (kReportTimeControlValues.contains(value)) {
      mapped.add(value);
    }
  }
  final ordered = _ordered(mapped, kReportTimeControlValues);
  // The three lists the UI offers cover every report but the few with an
  // unknown label, so all three (with or without `unknown`) is off.
  if (_uiTimeControls.every(ordered.contains)) return const [];
  return ordered;
}

final RegExp _fedPattern = RegExp(r'^[A-Z]{3}$');
final RegExp _titlePattern = RegExp(r'^[A-Z]{1,4}$');

/// Upper-cased codes matching [pattern], sorted, at most 100.
List<String> _normalizeCodes(Iterable<String> values, RegExp pattern) {
  final set = <String>{};
  for (final raw in values) {
    final value = raw.trim().toUpperCase();
    if (pattern.hasMatch(value)) set.add(value);
    if (set.length >= kReportsMaxListValues) break;
  }
  final list = set.toList()..sort();
  return List.unmodifiable(list);
}

final RegExp _tourIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

/// Tour ids keep their case; sorted, at most 100.
List<String> _normalizeTourIds(Iterable<String> values) {
  final set = <String>{};
  for (final raw in values) {
    final value = raw.trim();
    if (_tourIdPattern.hasMatch(value)) set.add(value);
    if (set.length >= kReportsMaxListValues) break;
  }
  final list = set.toList()..sort();
  return List.unmodifiable(list);
}

String? _eloParameter(int? min, int? max) {
  if (min == null && max == null) return null;
  return '${min ?? ''}-${max ?? ''}';
}

String _dayString(DateTime day) {
  final utc = day.toUtc();
  return '${utc.year.toString().padLeft(4, '0')}-'
      '${utc.month.toString().padLeft(2, '0')}-'
      '${utc.day.toString().padLeft(2, '0')}';
}

DateTime? _parseDay(String? raw) {
  if (raw == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw.trim());
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final value = DateTime.utc(year, month, day);
  if (value.year != year || value.month != month || value.day != day) {
    return null;
  }
  return value;
}

bool _sameList(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
