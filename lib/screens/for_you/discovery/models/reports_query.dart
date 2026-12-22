import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_address_codec.dart'
    as address;
import 'package:flutter/foundation.dart';

/// Contract limits of `search_report_games` (`docs/reports_search_contract.md`).
const int kReportsMaxQueryRunes = 200;
const int kReportsMaxQueryWords = 16;
const int kReportsMaxListValues = 100;
const int kReportsMinRating = 0;
const int kReportsMaxRating = 3500;

/// The canonical order report types are listed and story plies are chosen in.
const List<ReportGameType> kReportsTypePriority = [
  ReportGameType.missedChance,
  ReportGameType.brilliant,
  ReportGameType.upsideDown,
  ReportGameType.comeback,
  ReportGameType.oneBlunder,
  ReportGameType.greatEscape,
  ReportGameType.domination,
  ReportGameType.squeeze,
  ReportGameType.miniature,
  ReportGameType.marathon,
];

/// The time controls the filter dialog offers.
const List<String> _kDialogTimeControls = ['standard', 'rapid', 'blitz'];

/// Every time control the server knows, in the order they are sent.
/// `unknown` (an event with no time control) only comes from a link.
const List<String> _kTimeControls = [..._kDialogTimeControls, 'unknown'];

const Object _reportsKeep = Object();

/// Everything that narrows the Reports list: the multi-select report types,
/// the search text and every filter of `search_report_games`.
///
/// Filters combine with AND; values inside one filter combine with OR.
/// Invalid combinations are impossible to build through the setters below and
/// are also normalized in [toRpcParams] so a request never breaks the
/// contract (a 22023 error): colour and player-relative result need a player,
/// time control with all three lists selected means off, rating and date
/// bounds are ordered.
@immutable
class ReportsQuery {
  const ReportsQuery({
    this.types = const <ReportGameType>{},
    this.searchText = '',
    this.fideId,
    this.playerName,
    this.color,
    this.results = const <String>{},
    this.playerResults = const <String>{},
    this.timeControls = const <String>{},
    this.eco = const <String>[],
    this.ratingMin,
    this.ratingMax,
    this.ratingBasis = 'average',
    this.feds = const <String>{},
    this.titles = const <String>{},
    this.tourIds = const <String>{},
    this.eventName,
    this.dateFrom,
    this.dateTo,
  });

  /// Selected report types (multi-select, OR). Empty means All.
  final Set<ReportGameType> types;

  /// Search text as typed (trimmed when sent).
  final String searchText;

  /// Player FIDE id filter; with it [color] and [playerResults] are valid.
  final int? fideId;

  /// Display name of the picked player, only for the filter chip.
  final String? playerName;

  /// 'white' or 'black' for the picked player; null is any colour.
  final String? color;

  /// Absolute result values: 'white', 'black', 'draw'.
  final Set<String> results;

  /// Player-relative result values: 'win', 'draw', 'loss'.
  final Set<String> playerResults;

  /// 'standard', 'rapid', 'blitz', or 'unknown' from a link. The first three
  /// together (or none) means off.
  final Set<String> timeControls;

  /// ECO tokens: 'B90', 'B9', 'B', 'B20-B99', '?'.
  final List<String> eco;

  /// Inclusive rating bounds, or null. Full 0..3500 means off.
  final int? ratingMin;
  final int? ratingMax;

  /// 'average' (an unrated side counts 1800) or 'max' (higher known rating).
  final String ratingBasis;

  /// Federation codes (upper-case, e.g. IND).
  final Set<String> feds;

  /// Titles (upper-case, e.g. GM).
  final Set<String> titles;

  /// Event filter: the event's tour ids (all categories of one event).
  final Set<String> tourIds;
  final String? eventName;

  /// Inclusive UTC days.
  final DateTime? dateFrom;
  final DateTime? dateTo;

  bool get hasPlayer => fideId != null && fideId! > 0;

  String? get effectiveColor => hasPlayer ? color : null;

  Set<String> get effectivePlayerResults =>
      hasPlayer ? playerResults : const <String>{};

  /// All three FIDE lists selected is the same as none selected (off), as the
  /// Events filter and the URL codec do, with or without `unknown`.
  Set<String> get effectiveTimeControls =>
      timeControls.containsAll(_kDialogTimeControls)
      ? const <String>{}
      : timeControls;

  bool get hasRatingRange =>
      (ratingMin != null && ratingMin! > kReportsMinRating) ||
      (ratingMax != null && ratingMax! < kReportsMaxRating);

  String get effectiveRatingBasis =>
      hasRatingRange && ratingBasis == 'max' ? 'max' : 'average';

  bool get hasDateRange => dateFrom != null || dateTo != null;

  /// Number of active sheet filters (report types and the search box are
  /// visible on the page and not counted here).
  int get activeFilterCount {
    var count = 0;
    if (hasPlayer) count++;
    if (effectiveColor != null) count++;
    if (effectivePlayerResults.isNotEmpty) count++;
    if (results.isNotEmpty) count++;
    if (effectiveTimeControls.isNotEmpty) count++;
    if (eco.isNotEmpty) count++;
    if (hasRatingRange) count++;
    if (feds.isNotEmpty) count++;
    if (titles.isNotEmpty) count++;
    if (tourIds.isNotEmpty) count++;
    if (hasDateRange) count++;
    return count;
  }

  bool get hasActiveFilters => activeFilterCount > 0;

  /// Whether the list is the unfiltered first page (the cached one).
  bool get isDefault =>
      types.isEmpty &&
      normalizeReportsSearchText(searchText).isEmpty &&
      activeFilterCount == 0;

  /// Short labels of every active sheet filter, for the active-filter row.
  List<String> get activeFilterLabels {
    final labels = <String>[];
    if (hasPlayer) {
      final name = playerName?.trim();
      labels.add(
        'Player: ${name != null && name.isNotEmpty ? name : fideId}',
      );
    }
    if (effectiveColor case final color?) {
      labels.add(color == 'white' ? 'White' : 'Black');
    }
    if (effectivePlayerResults.isNotEmpty) {
      final values = [
        for (final v in const ['win', 'draw', 'loss'])
          if (effectivePlayerResults.contains(v))
            switch (v) {
              'win' => 'Win',
              'draw' => 'Draw',
              _ => 'Loss',
            },
      ];
      labels.add('Player: ${values.join(', ')}');
    }
    if (results.isNotEmpty) {
      final values = [
        for (final v in const ['white', 'black', 'draw'])
          if (results.contains(v))
            switch (v) {
              'white' => 'White wins',
              'black' => 'Black wins',
              _ => 'Draw',
            },
      ];
      labels.add('Result: ${values.join(', ')}');
    }
    if (effectiveTimeControls.isNotEmpty) {
      final values = [
        for (final v in _kTimeControls)
          if (effectiveTimeControls.contains(v))
            switch (v) {
              'standard' => 'Classical',
              'rapid' => 'Rapid',
              'blitz' => 'Blitz',
              _ => 'Unknown',
            },
      ];
      labels.add('Time control: ${values.join(', ')}');
    }
    if (eco.isNotEmpty) labels.add('ECO: ${eco.join(', ')}');
    if (hasRatingRange) {
      final min = ratingMin ?? kReportsMinRating;
      final max = ratingMax ?? kReportsMaxRating;
      final basis = effectiveRatingBasis == 'max' ? 'Higher' : 'Average';
      labels.add('$basis rating: $min-$max');
    }
    if (feds.isNotEmpty) labels.add('Fed: ${feds.join(', ')}');
    if (titles.isNotEmpty) labels.add('Title: ${titles.join(', ')}');
    if (tourIds.isNotEmpty) {
      final name = eventName?.trim();
      labels.add('Event: ${name != null && name.isNotEmpty ? name : tourIds.length}');
    }
    if (hasDateRange) {
      final from = dateFrom == null ? '…' : formatReportDay(dateFrom!);
      final to = dateTo == null ? '…' : formatReportDay(dateTo!);
      labels.add('Date: $from to $to');
    }
    return labels;
  }

  /// [copyWith] that can clear nullable fields by passing null explicitly.
  ReportsQuery copyWith({
    Set<ReportGameType>? types,
    String? searchText,
    Object? fideId = _reportsKeep,
    Object? playerName = _reportsKeep,
    Object? color = _reportsKeep,
    Set<String>? results,
    Set<String>? playerResults,
    Set<String>? timeControls,
    List<String>? eco,
    Object? ratingMin = _reportsKeep,
    Object? ratingMax = _reportsKeep,
    String? ratingBasis,
    Set<String>? feds,
    Set<String>? titles,
    Set<String>? tourIds,
    Object? eventName = _reportsKeep,
    Object? dateFrom = _reportsKeep,
    Object? dateTo = _reportsKeep,
  }) {
    return ReportsQuery(
      types: types ?? this.types,
      searchText: searchText ?? this.searchText,
      fideId: identical(fideId, _reportsKeep) ? this.fideId : fideId as int?,
      playerName: identical(playerName, _reportsKeep)
          ? this.playerName
          : playerName as String?,
      color: identical(color, _reportsKeep) ? this.color : color as String?,
      results: results ?? this.results,
      playerResults: playerResults ?? this.playerResults,
      timeControls: timeControls ?? this.timeControls,
      eco: eco ?? this.eco,
      ratingMin: identical(ratingMin, _reportsKeep)
          ? this.ratingMin
          : ratingMin as int?,
      ratingMax: identical(ratingMax, _reportsKeep)
          ? this.ratingMax
          : ratingMax as int?,
      ratingBasis: ratingBasis ?? this.ratingBasis,
      feds: feds ?? this.feds,
      titles: titles ?? this.titles,
      tourIds: tourIds ?? this.tourIds,
      eventName: identical(eventName, _reportsKeep)
          ? this.eventName
          : eventName as String?,
      dateFrom: identical(dateFrom, _reportsKeep)
          ? this.dateFrom
          : dateFrom as DateTime?,
      dateTo: identical(dateTo, _reportsKeep) ? this.dateTo : dateTo as DateTime?,
    );
  }

  /// The filter part only, for the filter dialog (types and search stay on
  /// the page).
  ReportsQuery get filtersOnly =>
      copyWith(types: const <ReportGameType>{}, searchText: '');

  /// Whether this query can be answered by the legacy table read when the
  /// RPC is missing: All, one type, and one UTC day at most (§2.1).
  bool get canUseLegacyFallback {
    if (normalizeReportsSearchText(searchText).isNotEmpty) return false;
    if (types.length > 1) return false;
    if (activeFilterCount > 0) {
      // Only a single-day filter is allowed in the legacy path.
      if (activeFilterCount != 1 || !hasDateRange) return false;
      if (dateFrom == null || dateTo == null) return false;
      if (!_sameDay(dateFrom!, dateTo!)) return false;
    }
    return true;
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Parameters for `search_report_games` (and `count_report_games`, without
  /// cursor/limit). Never sends a parameter that breaks the contract.
  Map<String, dynamic> toRpcParams({
    int limit = 30,
    String? afterTime,
    String? afterId,
  }) {
    final params = <String, dynamic>{'p_limit': limit.clamp(1, 100)};
    final query = normalizeReportsSearchText(searchText);
    if (query.isNotEmpty) params['p_query'] = query;

    if (types.isNotEmpty) {
      params['p_types'] = [
        for (final type in kReportsTypePriority)
          if (types.contains(type)) type.key,
      ];
    }
    if (hasPlayer) {
      params['p_fide_id'] = fideId;
      if (effectiveColor case final color?) params['p_color'] = color;
      if (effectivePlayerResults.isNotEmpty) {
        params['p_player_results'] = [
          for (final v in const ['win', 'draw', 'loss'])
            if (effectivePlayerResults.contains(v)) v,
        ];
      }
    }
    if (results.isNotEmpty) {
      params['p_results'] = [
        for (final v in const ['white', 'black', 'draw'])
          if (results.contains(v)) v,
      ];
    }
    if (effectiveTimeControls.isNotEmpty) {
      params['p_time_controls'] = [
        for (final v in _kTimeControls)
          if (effectiveTimeControls.contains(v)) v,
      ];
    }
    if (eco.isNotEmpty) params['p_eco'] = eco.take(kReportsMaxListValues).toList();
    if (hasRatingRange) {
      final min = ratingMin;
      final max = ratingMax;
      if (min != null && min > kReportsMinRating) params['p_rating_min'] = min;
      if (max != null && max < kReportsMaxRating) params['p_rating_max'] = max;
      if (effectiveRatingBasis == 'max') params['p_rating_basis'] = 'max';
    }
    if (feds.isNotEmpty) {
      params['p_feds'] = feds.take(kReportsMaxListValues).toList();
    }
    if (titles.isNotEmpty) {
      params['p_titles'] = titles.take(kReportsMaxListValues).toList();
    }
    if (tourIds.isNotEmpty) {
      params['p_tour_ids'] = tourIds.take(kReportsMaxListValues).toList();
    }
    if (dateFrom != null) params['p_date_from'] = formatReportDay(dateFrom!);
    if (dateTo != null) params['p_date_to'] = formatReportDay(dateTo!);
    if (afterId != null) {
      params['p_after_id'] = afterId;
      if (afterTime != null) params['p_after_time'] = afterTime;
    }
    return params;
  }

  /// Parameters for `count_report_games` (same filters, no cursor or limit).
  Map<String, dynamic> toCountParams() {
    final params = toRpcParams();
    params.remove('p_limit');
    params.remove('p_after_time');
    params.remove('p_after_id');
    return params;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReportsQuery &&
        setEquals(other.types, types) &&
        other.searchText == searchText &&
        other.fideId == fideId &&
        other.playerName == playerName &&
        other.color == color &&
        setEquals(other.results, results) &&
        setEquals(other.playerResults, playerResults) &&
        setEquals(other.timeControls, timeControls) &&
        listEquals(other.eco, eco) &&
        other.ratingMin == ratingMin &&
        other.ratingMax == ratingMax &&
        other.ratingBasis == ratingBasis &&
        setEquals(other.feds, feds) &&
        setEquals(other.titles, titles) &&
        setEquals(other.tourIds, tourIds) &&
        other.eventName == eventName &&
        other.dateFrom == dateFrom &&
        other.dateTo == dateTo;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(types),
    searchText,
    fideId,
    playerName,
    color,
    Object.hashAllUnordered(results),
    Object.hashAllUnordered(playerResults),
    Object.hashAllUnordered(timeControls),
    Object.hashAll(eco),
    ratingMin,
    ratingMax,
    ratingBasis,
    Object.hashAllUnordered(feds),
    Object.hashAllUnordered(titles),
    Object.hashAllUnordered(tourIds),
    eventName,
    dateFrom,
    dateTo,
  );
}

/// Trim, cap at 200 code points and 16 words, as the server requires.
/// Normal text is sent exactly as typed; only an over-limit value is cut.
///
/// Words are counted as the server counts them after its fold: runs of
/// letters, digits and combining marks, so punctuation splits ("1.e4" is two
/// words, "caro-kann" two), and a repeated word counts once. Text cut at 200
/// runes is trimmed again. The rule is the shared codec's
/// ([address.ReportsQuery]), so the phone, desktop and a link all agree.
String normalizeReportsSearchText(String raw) => address.ReportsQuery(q: raw).q;

/// `YYYY-MM-DD` in UTC, for `p_date_from` / `p_date_to`.
String formatReportDay(DateTime day) {
  final utc = day.toUtc();
  return '${utc.year.toString().padLeft(4, '0')}-'
      '${utc.month.toString().padLeft(2, '0')}-'
      '${utc.day.toString().padLeft(2, '0')}';
}

/// A UTC calendar day from `YYYY-MM-DD` (never local midnight).
DateTime? parseReportDay(String? value) {
  if (value == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value.trim());
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  return date;
}

final RegExp _reportEcoToken = RegExp(
  r'^([A-E][0-9]{0,2})(?:-([A-E][0-9]{0,2}))?$',
);

/// Parses the ECO filter text into `p_eco` tokens: codes (`B90`), families
/// (`B9`, `B`), ranges (`B20-B99`, `B2-C`) and `?` (no ECO), comma or space
/// separated. Returns the normalized tokens or a readable error.
({List<String> tokens, String? error}) parseReportsEcoTokens(String raw) {
  final tokens = <String>[];
  final seen = <String>{};
  for (final part in raw.split(RegExp(r'[,\s]+'))) {
    var token = part.trim().toUpperCase();
    if (token.isEmpty) continue;
    if (token == '?') {
      if (seen.add('?')) tokens.add('?');
      continue;
    }
    final match = _reportEcoToken.firstMatch(token);
    if (match == null) {
      return (
        tokens: const <String>[],
        error: 'Use ECO codes like B90, B20-B99 or ? for none',
      );
    }
    final lo = (match.group(1)!).padRight(3, '0');
    final hi = (match.group(2) ?? match.group(1)!).padRight(3, '9');
    if (lo.compareTo(hi) > 0) {
      return (tokens: const <String>[], error: '$token runs backwards');
    }
    token = match.group(2) == null
        ? match.group(1)!
        : '${match.group(1)}-${match.group(2)}';
    if (seen.add(token)) tokens.add(token);
  }
  return (tokens: tokens, error: null);
}

/// Parses federation codes: three letters each, comma or space separated.
List<String> parseReportsFeds(String raw) {
  final feds = <String>[];
  final seen = <String>{};
  for (final part in raw.split(RegExp(r'[,\s]+'))) {
    final code = part.trim().toUpperCase();
    if (code.length != 3 || !RegExp(r'^[A-Z]{3}$').hasMatch(code)) continue;
    if (seen.add(code)) feds.add(code);
  }
  return feds;
}
