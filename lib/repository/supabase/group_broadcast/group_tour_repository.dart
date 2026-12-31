import 'package:flutter/foundation.dart';
import 'package:chessever2/repository/supabase/base_repository.dart';
import 'package:chessever2/repository/supabase/fetch_all_pages.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/text_limits.dart';
import 'package:chessever2/utils/postgrest_or.dart';
import 'package:country_picker/country_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _regexMeta = RegExp(r'[.*+?^${}()|[\]\\]');
final _locationTokenSplitter = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

const Map<String, String> _diacriticFoldMap = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a',
  'ă': 'a', 'ą': 'a',
  'ç': 'c', 'ć': 'c', 'č': 'c',
  'đ': 'd', 'ď': 'd',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e', 'ė': 'e',
  'ę': 'e', 'ě': 'e',
  'ğ': 'g',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ĩ': 'i', 'ī': 'i', 'ĭ': 'i',
  'į': 'i', 'ı': 'i', 'İ': 'i',
  'ł': 'l', 'ĺ': 'l', 'ļ': 'l', 'ľ': 'l',
  'ñ': 'n', 'ń': 'n', 'ņ': 'n', 'ň': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o',
  'ŏ': 'o', 'ő': 'o',
  'ŕ': 'r', 'ř': 'r',
  'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's',
  'ţ': 't', 'ť': 't',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ũ': 'u', 'ū': 'u', 'ŭ': 'u',
  'ů': 'u',
  'ý': 'y', 'ÿ': 'y',
  'ź': 'z', 'ż': 'z', 'ž': 'z',
  'ß': 'ss',
};

const Map<String, String> _accentClasses = {
  'a': '[aàáâãäåāăą]',
  'c': '[cçćč]',
  'd': '[dđď]',
  'e': '[eèéêëēĕėęě]',
  'g': '[gğ]',
  'i': '[iìíîïĩīĭįıİ]',
  'l': '[lłĺļľ]',
  'n': '[nñńņň]',
  'o': '[oòóôõöøōŏő]',
  'r': '[rŕř]',
  's': '[sśŝşš]',
  't': '[tţť]',
  'u': '[uùúûüũūŭů]',
  'y': '[yýÿ]',
  'z': '[zźżž]',
};

String _foldDiacritics(String raw) {
  final buffer = StringBuffer();
  for (final rune in raw.toLowerCase().runes) {
    if (rune >= 0x0300 && rune <= 0x036F) continue;
    final ch = String.fromCharCode(rune);
    buffer.write(_diacriticFoldMap[ch] ?? ch);
  }
  return buffer.toString();
}

String _escapeRegex(String raw) =>
    raw.replaceAllMapped(_regexMeta, (match) => '\\${match[0]}');

String _toAccentInsensitiveRegex(String raw) {
  final folded = _foldDiacritics(raw.trim());
  final buffer = StringBuffer();
  for (final rune in folded.runes) {
    final ch = String.fromCharCode(rune);
    buffer.write(_accentClasses[ch] ?? _escapeRegex(ch));
  }
  return buffer.toString();
}

List<Country>? _cachedCountries;

List<Country> _allCountries() => _cachedCountries ??= CountryService().getAll();

const Map<String, String> _explicitTwoLetterCountryAliases = {
  'US': 'US',
  'UK': 'GB',
};

const Map<String, String> _extraCountryAliases = {
  'america': 'US',
  'usa': 'US',
  'uk': 'GB',
  'britain': 'GB',
  'great britain': 'GB',
  'holland': 'NL',
  'uae': 'AE',
  'turkiye': 'TR',
  'turkey': 'TR',
  'czechia': 'CZ',
  'korea': 'KR',
  'south korea': 'KR',
  'russia': 'RU',
  'iran': 'IR',
  'viet nam': 'VN',
  'taiwan': 'TW',
  'ivory coast': 'CI',
  'north macedonia': 'MK',
  'macedonia': 'MK',
  'bosnia': 'BA',
};

/// Country name, variation, and 3-letter FIDE terms for [query], or `null`
/// when [query] is not a recognized country name or code.
List<String>? eventLocationCountryTerms(String query) =>
    _resolveCountryLocationTerms(query.trim());

List<String>? _resolveCountryLocationTerms(String trimmed) {
  final folded = _foldDiacritics(trimmed);
  final upper = trimmed.toUpperCase();

  Country? country;
  String? iso2;

  if (trimmed.length == 2) {
    iso2 = _explicitTwoLetterCountryAliases[upper];
  } else {
    final mappedIso2 = CountryUtils.countryNameToIso2(folded);
    if (mappedIso2.length == 2) {
      iso2 = mappedIso2;
    } else {
      iso2 = _extraCountryAliases[folded];
    }
    if (iso2 == null) {
      for (final candidate in _allCountries()) {
        if (_foldDiacritics(candidate.name) == folded) {
          country = candidate;
          iso2 = candidate.countryCode;
          break;
        }
      }
      if (iso2 == null && trimmed.length == 3) {
        final fromFide = CountryUtils.toIso2Code(upper);
        if (fromFide.length == 2) {
          iso2 = fromFide;
        } else {
          final byCode = CountryService().findByCode(upper);
          if (byCode != null) {
            country = byCode;
            iso2 = byCode.countryCode;
          }
        }
      }
    }
  }

  if (iso2 == null) return null;
  country ??= CountryService().findByCode(iso2);
  if (country == null) return null;

  final seen = <String>{};
  final terms = <String>[];
  void addTerm(String term) {
    final clean = term.trim();
    if (clean.isEmpty) return;
    if (seen.add(_foldDiacritics(clean))) {
      terms.add(clean);
    }
  }

  addTerm(country.name);
  for (final variation in CountryUtils.getGamebaseCountryVariations(
    country.name,
  )) {
    addTerm(variation);
  }
  if (trimmed.length >= 3) {
    addTerm(trimmed);
  }
  final fideCode = CountryUtils.toFideCode(iso2);
  if (fideCode.length == 3) {
    addTerm(fideCode);
  }
  return terms;
}

List<String>? _resolvePlaceLocationTokens(String trimmed) {
  if (trimmed.length < 3) return null;
  final rawTokens =
      _foldDiacritics(trimmed)
          .split(_locationTokenSplitter)
          .where((token) => token.isNotEmpty)
          .toList();
  if (rawTokens.isEmpty) return null;
  if (!rawTokens.any((token) => token.length >= 3)) return null;

  final tokens =
      rawTokens.length == 1
          ? rawTokens
          : rawTokens.where((token) => token.length >= 2).take(4).toList();
  return tokens.isEmpty ? null : tokens;
}

/// Accent-tolerant POSIX ERE patterns passed to Postgres `imatch` on
/// `tours.info->>location`.
///
/// Country queries produce a single word-boundary alternation (so `"india"`
/// matches `"India"` and `"IND"` without matching `"Indiana"` or `"Indias"`).
/// Non-country place queries produce up to four word-start patterns (ANDed).
@visibleForTesting
List<String> eventLocationSearchPatterns(String query) {
  final trimmed = query.trim();
  if (trimmed.length < 2) return const [];

  final countryTerms = _resolveCountryLocationTerms(trimmed);
  if (countryTerms != null && countryTerms.isNotEmpty) {
    final body = countryTerms.map(_toAccentInsensitiveRegex).join('|');
    return ['(^|[^[:alnum:]])($body)([^[:alnum:]]|\$)'];
  }

  final tokens = _resolvePlaceLocationTokens(trimmed);
  if (tokens == null) return const [];
  return [
    for (final token in tokens)
      '(^|[^[:alnum:]])${_toAccentInsensitiveRegex(token)}',
  ];
}

/// Dart-side counterpart to [eventLocationSearchPatterns] for filtering and
/// ranking events returned with a location string.
bool matchesEventLocation(String? location, String query) {
  final cleanLocation = location?.trim() ?? '';
  final trimmed = query.trim();
  if (cleanLocation.isEmpty || trimmed.length < 2) return false;

  final foldedLocation = _foldDiacritics(cleanLocation);
  final countryTerms = _resolveCountryLocationTerms(trimmed);
  if (countryTerms != null && countryTerms.isNotEmpty) {
    final escaped = countryTerms
        .map((term) => _escapeRegex(_foldDiacritics(term)))
        .join('|');
    final pattern = RegExp(
      r'(?:^|[^\p{L}\p{N}])(?:' + escaped + r')(?:[^\p{L}\p{N}]|$)',
      caseSensitive: false,
      unicode: true,
    );
    return pattern.hasMatch(foldedLocation);
  }

  final tokens = _resolvePlaceLocationTokens(trimmed);
  if (tokens == null) return false;
  for (final token in tokens) {
    final pattern = RegExp(
      r'(?:^|[^\p{L}\p{N}])' + _escapeRegex(token),
      caseSensitive: false,
      unicode: true,
    );
    if (!pattern.hasMatch(foldedLocation)) return false;
  }
  return true;
}

final groupBroadcastRepositoryProvider =
    AutoDisposeProvider<GroupBroadcastRepository>((ref) {
      return GroupBroadcastRepository();
    });

class GroupBroadcastRepository extends BaseRepository {
  /// Fetch group broadcasts matching any provided IDs or names.
  Future<List<GroupBroadcast>> getGroupBroadcastsByIdsOrNames(
    List<String> identifiers,
  ) async {
    if (identifiers.isEmpty) return <GroupBroadcast>[];

    return handleApiCall(() async {
      final values = identifiers
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toSet()
          .toList(growable: false);

      if (values.isEmpty) {
        return <GroupBroadcast>[];
      }

      final resultsById = <String, GroupBroadcast>{};

      final byIdResponse = await supabase
          .from('group_broadcasts')
          .select()
          .inFilter('id', values);

      for (final json in byIdResponse as List) {
        final broadcast = GroupBroadcast.fromJson(json);
        resultsById[broadcast.id] = broadcast;
      }

      final byNameResponse = await supabase
          .from('group_broadcasts')
          .select()
          .inFilter('name', values);

      for (final json in byNameResponse as List) {
        final broadcast = GroupBroadcast.fromJson(json);
        resultsById[broadcast.id] = broadcast;
      }

      return resultsById.values.toList(growable: false);
    });
  }

  /// Fetch the group broadcasts named any of [names], in batches of
  /// [chunk] so a long list never becomes one enormous `in.(...)` query.
  Future<List<GroupBroadcast>> getGroupBroadcastsByNames(
    List<String> names, {
    int chunk = 50,
  }) async {
    final values = names
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (values.isEmpty) return <GroupBroadcast>[];
    return handleApiCall(() async {
      final byId = <String, GroupBroadcast>{};
      for (var at = 0; at < values.length; at += chunk) {
        final end = at + chunk < values.length ? at + chunk : values.length;
        final response = await supabase
            .from('group_broadcasts')
            .select()
            .inFilter('name', values.sublist(at, end));
        for (final json in response as List) {
          final broadcast = GroupBroadcast.fromJson(json);
          byId[broadcast.id] = broadcast;
        }
      }
      return byId.values.toList(growable: false);
    });
  }

  /// Get tour IDs that belong to current (non-past) events
  /// These are tours whose parent group_broadcast is ongoing or upcoming (not completed)
  /// Returns tour IDs that can be matched against games.tour_id
  Future<Set<String>> getCurrentTourIds() async {
    return handleApiCall(() async {
      // First get current group_broadcast IDs
      // Using dynamic type to prevent Dart from optimizing away null check
      final dynamic currentGroupsResponse = await supabase
          .from('group_broadcasts_current')
          .select('id');

      // Handle null response gracefully
      if (currentGroupsResponse == null) {
        return <String>{};
      }

      final currentGroupIds =
          (currentGroupsResponse as List)
              .map((row) => row['id'] as String)
              .toSet();

      if (currentGroupIds.isEmpty) {
        return <String>{};
      }

      // Then get tour IDs that belong to these group_broadcasts
      // Using dynamic type to prevent Dart from optimizing away null check
      final dynamic toursResponse = await supabase
          .from('tours')
          .select('id, group_broadcast_id')
          .inFilter('group_broadcast_id', currentGroupIds.toList());

      // Handle null response gracefully
      if (toursResponse == null) {
        return <String>{};
      }

      return (toursResponse as List).map((row) => row['id'] as String).toSet();
    });
  }

  /// Get group_broadcast IDs that contain tours with any of the given favorite player FIDE IDs
  Future<Set<String>> getEventIdsWithFavoritePlayers(
    List<int> favoriteFideIds,
  ) async {
    if (favoriteFideIds.isEmpty) return {};

    return handleApiCall(() async {
      // Query tours that have players matching any favorite FIDE ID
      // and return their group_broadcast_id
      final response = await supabase
          .from('tours')
          .select('group_broadcast_id, players')
          .not('group_broadcast_id', 'is', null);

      final matchingIds = <String>{};

      for (final row in response as List) {
        final groupBroadcastId = row['group_broadcast_id'] as String?;
        if (groupBroadcastId == null || groupBroadcastId.isEmpty) continue;

        final players = row['players'] as List?;
        if (players == null || players.isEmpty) continue;

        // Check if any player's fideId matches our favorites
        for (final player in players) {
          if (player is Map) {
            final fideId = player['fideId'];
            if (fideId != null) {
              final fideIdInt =
                  fideId is int ? fideId : int.tryParse(fideId.toString());
              if (fideIdInt != null && favoriteFideIds.contains(fideIdInt)) {
                matchingIds.add(groupBroadcastId);
                break; // Found a match, no need to check other players
              }
            }
          }
        }
      }

      return matchingIds;
    });
  }

  /// Fetch all group broadcasts with optional pagination, sorting, and filters
  Future<List<GroupBroadcast>> getCurrentGroupBroadcasts({
    int? limit,
    int? offset,
    String orderBy = 'max_avg_elo',
    bool ascending = false,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
  }) async {
    return handleApiCall(() async {
      PostgrestFilterBuilder<PostgrestList> filterQuery =
          supabase.from('group_broadcasts_current').select();

      // Apply time control filter (blitz, rapid, standard)
      if (timeControlFilters != null && timeControlFilters.isNotEmpty) {
        filterQuery = filterQuery.inFilter('time_control', timeControlFilters);
      }

      // Apply ELO range filters
      if (minElo != null) {
        filterQuery = filterQuery.gte('max_avg_elo', minElo);
      }
      if (maxElo != null) {
        filterQuery = filterQuery.lte('max_avg_elo', maxElo);
      }

      PostgrestTransformBuilder<PostgrestList> query = filterQuery;
      query = query.order(orderBy, ascending: ascending);

      if (limit != null) {
        query = query.limit(limit);
      }

      if (offset != null) {
        query = query.range(offset, offset + (limit ?? 100) - 1);
      }

      final dynamic response = await query;
      if (response == null) return <GroupBroadcast>[];
      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  /// Fetch the For You feed with current-window, status, time-control and Elo
  /// filters resolved in Postgres. This avoids the client fetching broad pages
  /// from `group_broadcasts_current` and looping until a live/completed match
  /// appears.
  Future<List<GroupBroadcast>> getForYouGroupBroadcasts({
    int limit = 20,
    int offset = 0,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
    Set<String>? statusFilters,
  }) async {
    return handleApiCall(() async {
      final response = await supabase.rpc(
        'get_for_you_group_broadcasts',
        params: {
          'p_limit': limit,
          'p_offset': offset,
          'p_time_controls': timeControlFilters ?? const <String>[],
          'p_min_elo': minElo,
          'p_max_elo': maxElo,
          'p_statuses': statusFilters?.toList() ?? const <String>[],
        },
      );

      if (response == null) return <GroupBroadcast>[];
      final rows = (response as List).cast<Map<String, dynamic>>();
      if (rows.isEmpty) return <GroupBroadcast>[];

      // Today pages through its own RPC. Add pin metadata for only this page
      // so the feed's eligibility and offsets still come from that RPC.
      var pins = const <String, dynamic>{};
      try {
        final pinned = await supabase
            .from('group_broadcasts_current')
            .select('id,pinned_at')
            .inFilter('id', rows.map((row) => row['id'] as String).toList())
            .not('pinned_at', 'is', null)
            .timeout(const Duration(seconds: 2));
        pins = {
          for (final row in pinned) row['id'] as String: row['pinned_at'],
        };
      } catch (error) {
        debugPrint('[ForYou] Event pins unavailable: $error');
      }
      return [
        for (final row in rows)
          GroupBroadcast.fromJson({
            ...row,
            if (pins.containsKey(row['id'])) 'pinned_at': pins[row['id']],
          }),
      ];
    });
  }

  Future<List<GroupBroadcast>> getCurrentGroupBroadcastsByIds(
    List<String> ids,
  ) async {
    if (ids.isEmpty) return <GroupBroadcast>[];

    const chunk = 50;
    // The ids travel in the address: too many at once would be refused.
    return handleApiCall(() async {
      final responses = await Future.wait([
        for (var at = 0; at < ids.length; at += chunk)
          supabase
              .from('group_broadcasts_current')
              .select()
              .inFilter('id', ids.skip(at).take(chunk).toList()),
      ]);

      return [
        for (final response in responses)
          for (final json in response) GroupBroadcast.fromJson(json),
      ];
    });
  }

  /// The upcoming view, admin pins first (newest pin first), then by
  /// [orderBy]: whatever [limit] cuts off, it is never a pinned event.
  Future<List<GroupBroadcast>> getUpcomingGroupBroadcasts({
    int? limit,
    int? offset,
    String orderBy = 'max_avg_elo',
    bool ascending = false,
  }) async {
    return handleApiCall(() async {
      PostgrestTransformBuilder<PostgrestList> query =
          supabase.from('group_broadcasts_upcoming').select();

      query = query
          .order('pinned_at', ascending: false, nullsFirst: false)
          .order(orderBy, ascending: ascending);

      if (limit != null) {
        query = query.limit(limit);
      }

      if (offset != null) {
        query = query.range(offset, offset + (limit ?? 100) - 1);
      }

      final dynamic response = await query;
      if (response == null) return <GroupBroadcast>[];
      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  // group_broadcast_repository.dart
  Future<List<GroupBroadcast>> getPastGroupBroadcasts({
    int? limit,
    int? offset,
    String orderBy = 'date_end',
    bool ascending = false,
  }) async {
    return handleApiCall(() async {
      PostgrestTransformBuilder<PostgrestList> query =
          supabase.from('group_broadcasts_past').select();

      query = query.order(orderBy, ascending: ascending);

      if (limit != null) query = query.limit(limit);
      if (offset != null) query = query.range(offset, offset + limit! - 1);

      final dynamic response = await query;
      if (response == null) return <GroupBroadcast>[];

      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  /// One page of the group broadcasts that run during the local calendar
  /// month [selectedYear]/[selectedMonth].
  ///
  /// Matches every row whose span overlaps the month, including one that
  /// starts before it and ends after it, read the way
  /// `calendarEventDaySpan` reads dates: a lone start or end is a one-day
  /// event and a reversed pair is read forwards. The month is bounded by the
  /// device's local midnights, sent as UTC instants to match the
  /// `timestamptz` columns. Rows are ordered with `id` as the tiebreak, so
  /// paging by [offset] neither skips nor repeats a row.
  Future<List<GroupBroadcast>> getCurrentMonthGroupBroadcasts({
    required int selectedYear,
    required int selectedMonth,
    int limit = 50,
    int? offset,
    String orderBy = 'date_end',
    bool ascending = false,
  }) async {
    return handleApiCall(() async {
      final from =
          DateTime(selectedYear, selectedMonth).toUtc().toIso8601String();
      final until =
          DateTime(selectedYear, selectedMonth + 1).toUtc().toIso8601String();

      var query = supabase
          .from('group_broadcasts')
          .select()
          .or(
            'and(date_start.lt.$until,date_end.gte.$from),'
            'and(date_end.lt.$until,date_start.gte.$from),'
            'and(date_end.is.null,date_start.gte.$from,date_start.lt.$until),'
            'and(date_start.is.null,date_end.gte.$from,date_end.lt.$until)',
          )
          .order(orderBy, ascending: ascending);
      if (orderBy != 'id') query = query.order('id', ascending: true);

      final start = offset ?? 0;
      final dynamic response = await query.range(start, start + limit - 1);
      if (response == null) return <GroupBroadcast>[];

      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  /// Fetch a single group broadcast by its [id]
  Future<GroupBroadcast> getGroupBroadcastById(String id) async {
    return handleApiCall(() async {
      // 1) Direct match on group_broadcasts (existing behaviour)
      final directMatch = await _getGroupBroadcastByIdOrNull(id);
      if (directMatch != null) return directMatch;

      // 2) The incoming ID might actually be a tour_id (common for For You tab)
      final tourRow = await _getTourRowById(id);
      if (tourRow != null) {
        // If the tour knows its group_broadcast_id, prefer the canonical record
        final groupBroadcastId = tourRow['group_broadcast_id'] as String?;
        if (groupBroadcastId != null && groupBroadcastId.isNotEmpty) {
          final fromGroupId = await _getGroupBroadcastByIdOrNull(
            groupBroadcastId,
          );
          if (fromGroupId != null) return fromGroupId;
        }

        // Fall back to a synthesized GroupBroadcast from the tour row
        return _mapTourRowToGroupBroadcast(tourRow);
      }

      // 3) The provided ID might already be the group_broadcast_id stored on tours
      final tourByGroupId = await _getTourRowByGroupId(id);
      if (tourByGroupId != null) {
        return _mapTourRowToGroupBroadcast(
          tourByGroupId,
          overrideGroupBroadcastId: id,
        );
      }

      throw PostgrestException(
        message: 'No rows found',
        code: 'PGRST116',
        details: null,
        hint: null,
      );
    });
  }

  /// Resolve a ChessEver event from a broadcast/event [slug].
  ///
  /// Lichess-backed rows usually match `tours.slug` exactly. Chess.com/TWIC
  /// rows can only carry a parent event identity (for example Titled Tuesday),
  /// so after the exact tour lookup we also resolve against `group_broadcasts`
  /// ids and normalized names.
  Future<GroupBroadcast?> getGroupBroadcastBySlug(String slug) async {
    final trimmed = slug.trim();
    if (trimmed.isEmpty) return null;
    return handleApiCall<GroupBroadcast?>(() async {
      final tourRow = await _getTourRowBySlug(trimmed);
      if (tourRow == null) {
        return _getGroupBroadcastByNormalizedIdentity(trimmed);
      }

      // Prefer the canonical group_broadcasts record when the tour links one.
      final groupBroadcastId = tourRow['group_broadcast_id'] as String?;
      if (groupBroadcastId != null && groupBroadcastId.isNotEmpty) {
        final fromGroupId = await _getGroupBroadcastByIdOrNull(
          groupBroadcastId,
        );
        if (fromGroupId != null) return fromGroupId;
      }

      // Fall back to a synthesized GroupBroadcast from the tour row.
      return _mapTourRowToGroupBroadcast(tourRow);
    });
  }

  /// Whether [id] is a row of `group_broadcasts_past`, the view behind
  /// Events > Past.
  Future<bool> isPastGroupBroadcast(String id) async {
    return handleApiCall(() async {
      final row = await supabase
          .from('group_broadcasts_past')
          .select('id')
          .eq('id', id)
          .maybeSingle();
      return row != null;
    });
  }

  Future<GroupBroadcast> getPastGroupBroadcastById(String id) async {
    return handleApiCall(() async {
      final response =
          await supabase
              .from('group_broadcasts_past')
              .select()
              .eq('id', id)
              .single();

      return GroupBroadcast.fromJson(response);
    });
  }

  /// What a search reads of an event. The inner join leaves out events without
  /// a section: a renamed event can leave an empty row under its old name,
  /// which opened to nothing.
  static const String _searchColumns =
      'id, created_at, name, search, max_avg_elo, date_start, date_end, '
      'time_control, tours!inner(id, location:info->>location)';

  Future<List<GroupBroadcast>> searchGroupBroadcastsFromSupabase(
    String query,
  ) async {
    // A link can carry a search too, past the search box and its limit.
    final trimmedQuery = clipSearchText(query);
    if (trimmedQuery.isEmpty) return [];

    try {
      final resultsById = <String, GroupBroadcast>{};

      // Use full-text search with search_fts column (GIN indexed) for performance.
      // Prefer AND of prefix tokens; fall back to OR when AND is too sparse so
      // multi-word queries (dates, extra descriptors) do not hide the event.
      final telling = _extractSearchTokens(trimmedQuery);
      final searchTerms = telling.isNotEmpty
          ? telling
          : _everyWord(trimmedQuery);
      final ftsAndQuery = searchTerms.map((t) => '$t:*').join(' & ');
      final ftsOrQuery = searchTerms.map((t) => '$t:*').join(' | ');
      final locationPatterns = eventLocationSearchPatterns(trimmedQuery);

      Future<void> runFts(String ftsQuery) async {
        final res = await supabase
            .from('group_broadcasts')
            .select(_searchColumns)
            .textSearch('search_fts', ftsQuery)
            .order('date_start', ascending: false, nullsFirst: false)
            .limit(80)
            .limit(1, referencedTable: 'tours');

        final resList = res as List?;
        debugPrint('[Search] FTS "$ftsQuery" results: ${resList?.length ?? 0}');

        if (resList != null) {
          for (final row in resList) {
            final broadcast = GroupBroadcast.fromJson(row);
            resultsById[broadcast.id] = broadcast;
          }
        }
      }

      Future<List<GroupBroadcast>> runLocationSearch() async {
        if (locationPatterns.isEmpty) return const [];
        try {
          var locationQuery = supabase
              .from('group_broadcasts')
              .select(_searchColumns);
          for (final pattern in locationPatterns) {
            locationQuery = locationQuery.filter(
              'tours.info->>location',
              'imatch',
              pattern,
            );
          }
          final res = await locationQuery
              .order('date_start', ascending: false, nullsFirst: false)
              .limit(80)
              .limit(1, referencedTable: 'tours');

          final resList = res as List?;
          debugPrint('[Search] Location query results: ${resList?.length ?? 0}');
          if (resList == null) return const [];
          return [for (final row in resList) GroupBroadcast.fromJson(row)];
        } catch (e) {
          debugPrint('[Search] Location query error: $e');
          return const [];
        }
      }

      final (_, locationMatches) =
          await (
            searchTerms.isEmpty ? Future<void>.value() : runFts(ftsAndQuery),
            runLocationSearch(),
          ).wait;
      for (final broadcast in locationMatches) {
        final existing = resultsById[broadcast.id];
        if (existing == null ||
            (existing.location == null && broadcast.location != null)) {
          resultsById[broadcast.id] = broadcast;
        }
      }
      if (resultsById.length < 20 &&
          telling.length > 1 &&
          ftsOrQuery != ftsAndQuery) {
        await runFts(ftsOrQuery);
      }

      // Fallback: if FTS returns few results, also try ilike on name (and
      // word-order variants for multi-token queries). Always run it for
      // brand-glue queries ("chess com" tokenizes to the junk token "com",
      // which floods FTS with 80 unrelated hits and would otherwise suppress
      // this pass), so the punctuation-normalized name match still lands.
      final nameVariants = _nameSearchVariants(trimmedQuery);
      final hasBrandGlue = RegExp(
        r'\bchess[\s.]?com\b',
        caseSensitive: false,
      ).hasMatch(trimmedQuery);
      if (resultsById.length < 20 || hasBrandGlue) {
        for (final nameQuery in nameVariants) {
          final trigramRes = await supabase
              .from('group_broadcasts')
              .select(_searchColumns)
              .ilike('name', '%$nameQuery%')
              .order('date_start', ascending: false, nullsFirst: false)
              .limit(40)
              .limit(1, referencedTable: 'tours');

          final trigramList = trigramRes as List?;
          if (trigramList != null) {
            for (final row in trigramList) {
              final broadcast = GroupBroadcast.fromJson(row);
              resultsById.putIfAbsent(broadcast.id, () => broadcast);
            }
          }
        }
      }

      // Sort final results by date_start descending (latest events first).
      final results =
          resultsById.values.toList()..sort((a, b) {
            final aDate = a.dateStart;
            final bDate = b.dateStart;
            if (aDate == null && bDate == null) return 0;
            if (aDate == null) return 1;
            if (bDate == null) return -1;
            return bDate.compareTo(aDate); // Descending: latest first
          });

      return results;
    } catch (e) {
      debugPrint('[Search] Error: $e');
      return [];
    }
  }

  /// Every group broadcast in [year], read page by page.
  ///
  /// One capped request ordered by date silently drops the end of the year,
  /// which is every upcoming event, as soon as the year outgrows the cap.
  /// Only the columns [GroupBroadcast.fromJson] reads are selected: the
  /// unused `search_fts` column alone more than doubles each row.
  Future<List<GroupBroadcast>> getGroupBroadcastsForYear({required int year}) {
    return fetchAllPages<GroupBroadcast>(
      (offset, limit) => _getGroupBroadcastsForYearPage(
        year: year,
        offset: offset,
        limit: limit,
      ),
      keyOf: (broadcast) => broadcast.id,
    );
  }

  Future<List<GroupBroadcast>> _getGroupBroadcastsForYearPage({
    required int year,
    required int offset,
    required int limit,
  }) async {
    return handleApiCall(() async {
      final startOfYear = DateTime(year, 1, 1);
      final endOfYear = DateTime(year, 12, 31, 23, 59, 59);

      final startDateStr = startOfYear.toIso8601String();
      final endDateStr = endOfYear.toIso8601String();

      final dynamic response = await supabase
          .from('group_broadcasts')
          .select(
            'id, created_at, name, search, max_avg_elo, date_start, date_end, '
            'time_control, broadcast_writer',
          )
          .or(
            'and(date_start.gte.$startDateStr,date_start.lte.$endDateStr),'
            'and(date_end.gte.$startDateStr,date_end.lte.$endDateStr)',
          )
          .order('date_start', ascending: true)
          .order('id', ascending: true)
          .range(offset, offset + limit - 1);

      if (response == null) return <GroupBroadcast>[];
      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  Future<GroupBroadcast?> _getGroupBroadcastByIdOrNull(String id) async {
    final response =
        await supabase
            .from('group_broadcasts')
            .select()
            .eq('id', id)
            .maybeSingle();

    if (response == null) return null;
    return GroupBroadcast.fromJson(response);
  }

  Future<Map<String, dynamic>?> _getTourRowById(String id) async {
    return supabase.from('tours').select().eq('id', id).maybeSingle();
  }

  Future<Map<String, dynamic>?> _getTourRowBySlug(String slug) async {
    // limit(1) over maybeSingle(): a slug can repeat across category tours
    // (Open, U17, ...) that share a parent broadcast.
    final response = await supabase
        .from('tours')
        .select()
        .eq('slug', slug)
        .limit(1);
    if (response.isEmpty) return null;
    return response.first;
  }

  Future<Map<String, dynamic>?> _getTourRowByGroupId(String id) async {
    // Use limit(1) instead of maybeSingle() because events with categories
    // (U17, U19, Open, etc.) have multiple tours with the same group_broadcast_id
    final response = await supabase
        .from('tours')
        .select()
        .eq('group_broadcast_id', id)
        .limit(1);
    if (response.isEmpty) return null;
    return response.first;
  }

  Future<GroupBroadcast?> _getGroupBroadcastByNormalizedIdentity(
    String value,
  ) async {
    final targets = _broadcastIdentityVariants(value);
    if (targets.isEmpty) return null;

    final idCandidates = <String>{
      value.trim(),
      for (final target in targets) target.replaceAll('-', '_'),
    }..removeWhere((id) => id.isEmpty);

    for (final id in idCandidates) {
      final direct = await _getGroupBroadcastByIdOrNull(id);
      if (direct != null) return direct;
    }

    final queryTokens = targets.first
        .split('-')
        .where((token) => token.length > 2 && int.tryParse(token) == null)
        .take(3)
        .toList(growable: false);
    if (queryTokens.length < 2) return null;

    final response = await supabase
        .from('group_broadcasts')
        .select()
        .ilike('name', '%${queryTokens.join('%')}%')
        .limit(80);

    for (final row in response as List) {
      final json = Map<String, dynamic>.from(row as Map);
      if (_rowMatchesBroadcastIdentity(json, targets)) {
        return GroupBroadcast.fromJson(json);
      }
    }

    return null;
  }

  bool _rowMatchesBroadcastIdentity(
    Map<String, dynamic> row,
    Set<String> targets,
  ) {
    final values = <String>[
      if (row['id'] != null) row['id'].toString(),
      if (row['name'] != null) row['name'].toString(),
    ];

    for (final value in values) {
      final variants = _broadcastIdentityVariants(value);
      if (variants.any(targets.contains)) return true;
    }
    return false;
  }

  Set<String> _broadcastIdentityVariants(String value) {
    final normalized = _normalizeBroadcastIdentity(value);
    if (normalized.isEmpty) return const <String>{};

    final tokens = normalized.split('-');
    final unpadded = tokens
        .map((token) {
          final number = int.tryParse(token);
          if (number == null || number >= 100) return token;
          return number.toString();
        })
        .join('-');
    final padded = tokens
        .map((token) {
          final number = int.tryParse(token);
          if (number == null || number >= 10 || number <= 0) return token;
          return number.toString().padLeft(2, '0');
        })
        .join('-');

    return <String>{normalized, unpadded, padded};
  }

  String _normalizeBroadcastIdentity(String value) {
    final dashed = value.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '-',
    );
    return dashed.replaceAll(RegExp(r'^-+|-+$'), '');
  }

  static const Set<String> _searchStopWords = {
    'arena',
    'blitz',
    'challenge',
    'chess',
    'championship',
    'championships',
    'tournament',
    'festival',
    'open',
    'classic',
    'cup',
    'final',
    'finals',
    'men',
    'memorial',
    'women',
    'girls',
    'boys',
    'rapid',
    'team',
    'teams',
    'event',
  };

  /// The words of a search that has only words half the events share, or none
  /// in Latin letters. "chess festival" went to the server as one piece, which
  /// it cannot read, and found 8 events of 191.
  static List<String> _everyWord(String query) => query
      .toLowerCase()
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((word) => word.isNotEmpty)
      .toSet()
      .toList();

  List<String> _extractSearchTokens(String query) {
    // Keep dots that sit INSIDE a token so domain-style names survive as one
    // token. The FTS parser stores "Chess.com" as the single lexeme
    // 'chess.com', so splitting it into "chess" + "com" both drops "chess"
    // (a stop word) and leaves a junk "com" token that matches nothing useful.
    final normalized =
        query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9.]+'), ' ').trim();
    if (normalized.isEmpty) return const [];
    final tokens = <String>{};
    for (final raw in normalized.split(RegExp(r'\s+'))) {
      // Drop stray leading/trailing dots ("chess.com." -> "chess.com").
      final token = raw.replaceAll(RegExp(r'^\.+|\.+$'), '');
      if (token.isEmpty || _searchStopWords.contains(token)) continue;
      tokens.add(token);
    }
    return tokens.toList();
  }

  List<String> _nameSearchVariants(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final variants = <String>{trimmed};
    // "Chess.com" gets typed glued ("chesscom"), spaced ("chess com") or
    // dotted; map every spelling to the canonical dotted form so an ilike on
    // the event name matches regardless of how the user punctuated it.
    final chessCom = RegExp(r'\bchess[\s.]?com\b', caseSensitive: false);
    if (chessCom.hasMatch(trimmed)) {
      variants.add(trimmed.replaceAll(chessCom, 'chess.com'));
      variants.add(trimmed.replaceAll(chessCom, 'chess com'));
    }

    final tokens = _extractSearchTokens(trimmed);
    if (tokens.length >= 2) {
      // One request each, one after the other.
      variants.addAll(tokens.where((token) => token.length >= 6).take(4));
    }

    return variants.toList(growable: false);
  }

  /// Fetch the (id, slug) of the primary tour under a group_broadcast.
  /// "Primary" = oldest by `created_at`, which mirrors the order Lichess
  /// reports its broadcast tournaments and matches the URL slug Lichess
  /// uses on `lichess.org/broadcast/<slug>/<id>`. Returns null when the
  /// group has no tour rows (e.g. synthesized broadcasts).
  Future<({String id, String slug})?> getPrimaryTourSlugAndId(
    String groupBroadcastId,
  ) async {
    return handleApiCall(() async {
      final dynamic response = await supabase
          .from('tours')
          .select('id, slug')
          .eq('group_broadcast_id', groupBroadcastId)
          .order('created_at', ascending: true)
          .limit(1);

      if (response == null) return null;
      final list = response as List;
      if (list.isEmpty) return null;
      final row = list.first as Map<String, dynamic>;
      final id = row['id'] as String?;
      final slug = row['slug'] as String?;
      if (id == null || id.isEmpty || slug == null || slug.isEmpty) {
        return null;
      }
      return (id: id, slug: slug);
    });
  }

  /// Get tour IDs that belong to a specific group_broadcast
  /// Used to fetch games for a single event in the For You tab
  Future<List<String>> getTourIdsForGroupBroadcast(
    String groupBroadcastId,
  ) async {
    return handleApiCall(() async {
      final dynamic response = await supabase
          .from('tours')
          .select('id')
          .eq('group_broadcast_id', groupBroadcastId);

      if (response == null) return <String>[];

      return (response as List).map((row) => row['id'] as String).toList();
    });
  }

  /// The tours of each of [groupBroadcastIds], in one read. Used by Today's
  /// live-board check, once per feed load.
  Future<Map<String, List<String>>> getTourIdsByGroupBroadcastIds(
    List<String> groupBroadcastIds,
  ) async {
    if (groupBroadcastIds.isEmpty) return <String, List<String>>{};
    return handleApiCall(() async {
      final dynamic response = await supabase
          .from('tours')
          .select('id, group_broadcast_id')
          .inFilter('group_broadcast_id', groupBroadcastIds);
      if (response == null) return <String, List<String>>{};
      final tourIds = <String, List<String>>{};
      for (final row in response as List) {
        final tourId = row['id'] as String?;
        final groupId = row['group_broadcast_id'] as String?;
        if (tourId == null || groupId == null || groupId.isEmpty) continue;
        tourIds.putIfAbsent(groupId, () => <String>[]).add(tourId);
      }
      return tourIds;
    });
  }

  /// Get mapping from tour_id to group_broadcast_id for given tour IDs
  /// This is used to group games by their parent event (group_broadcast) in For You tab
  Future<Map<String, String>> getTourToGroupBroadcastMapping(
    List<String> tourIds,
  ) async {
    if (tourIds.isEmpty) return {};

    return handleApiCall(() async {
      // Using dynamic type to prevent Dart from optimizing away null check
      final dynamic response = await supabase
          .from('tours')
          .select('id, group_broadcast_id')
          .inFilter('id', tourIds);

      // Handle null response gracefully
      if (response == null) {
        return <String, String>{};
      }

      final mapping = <String, String>{};
      for (final row in response as List) {
        final tourId = row['id'] as String?;
        final groupBroadcastId = row['group_broadcast_id'] as String?;
        if (tourId != null &&
            groupBroadcastId != null &&
            groupBroadcastId.isNotEmpty) {
          mapping[tourId] = groupBroadcastId;
        }
      }
      return mapping;
    });
  }

  /// Get GroupBroadcast details with average ELO for given group_broadcast IDs
  /// Returns a map of group_broadcast_id → GroupBroadcast (with maxAvgElo populated)
  Future<Map<String, GroupBroadcast>> getGroupBroadcastsWithElo(
    List<String> groupBroadcastIds,
  ) async {
    if (groupBroadcastIds.isEmpty) return {};

    return handleApiCall(() async {
      final dynamic response = await supabase
          .from('group_broadcasts')
          .select(
            'id, name, max_avg_elo, date_start, date_end, time_control, created_at, search',
          )
          .inFilter('id', groupBroadcastIds);

      if (response == null) return <String, GroupBroadcast>{};
      final result = <String, GroupBroadcast>{};
      for (final row in response as List) {
        final broadcast = GroupBroadcast.fromJson(row);
        result[broadcast.id] = broadcast;
      }
      return result;
    });
  }

  /// Get group broadcasts by country location.
  /// Queries tours table for location match, then fetches corresponding group_broadcasts.
  /// Returns results sorted with current+upcoming events first, then past events by date.
  ///
  /// [countryName] - The country name (e.g., "Turkey")
  /// [countryCode] - Optional ISO 2-letter code (e.g., "TR") for better matching
  Future<List<GroupBroadcast>> getGroupBroadcastsByCountry({
    required String countryName,
    String? countryCode,
    String? searchQuery,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      // Build all country name variations for robust matching
      // Database locations may contain: "TUR", "Turkiye", "Turkey", etc.
      final searchVariations = _buildCountrySearchVariations(
        countryName: countryName,
        countryCode: countryCode,
      );

      // Step 1: Query tours with country location filter to get group_broadcast_ids
      // Build OR filter for all country variations
      // Use end-of-string matching (%, Country) since locations are formatted as "City, Country"
      // This prevents false positives like "Turkistan, Kazakhstan" matching Turkey
      final orConditions = searchVariations
          .map((v) => orLike(const ['info->>location'], '%${escapeLike(v)}'))
          .join(',');

      var tourQuery = supabase
          .from('tours')
          .select(
            'id, group_broadcast_id, name, slug, info, dates, avg_elo, search, created_at',
          )
          .or(orConditions);

      // Add search filter if provided
      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        tourQuery = tourQuery.ilike('name', '%${searchQuery.trim()}%');
      }

      final tourResponse = await tourQuery;

      if ((tourResponse as List).isEmpty) {
        return <GroupBroadcast>[];
      }

      // Step 2: Collect unique group_broadcast_ids and tour data for fallback
      final groupBroadcastIds = <String>{};
      final tourDataById = <String, Map<String, dynamic>>{};

      for (final tour in tourResponse) {
        final groupId = tour['group_broadcast_id'] as String?;
        final tourId = tour['id'] as String;
        tourDataById[tourId] = tour;

        if (groupId != null && groupId.isNotEmpty) {
          groupBroadcastIds.add(groupId);
        }
      }

      // Step 3: Fetch actual group_broadcasts for those that have group_broadcast_id
      Map<String, GroupBroadcast> groupBroadcastsMap = {};
      if (groupBroadcastIds.isNotEmpty) {
        groupBroadcastsMap = await getGroupBroadcastsWithElo(
          groupBroadcastIds.toList(),
        );
      }

      // Step 4: Build result list - use group_broadcast if available, otherwise create from tour
      final seenIds = <String>{};
      final results = <GroupBroadcast>[];

      for (final tour in tourResponse) {
        final groupId = tour['group_broadcast_id'] as String?;
        final tourId = tour['id'] as String;

        GroupBroadcast? broadcast;

        if (groupId != null &&
            groupId.isNotEmpty &&
            groupBroadcastsMap.containsKey(groupId)) {
          // Use the actual group_broadcast
          if (!seenIds.contains(groupId)) {
            broadcast = groupBroadcastsMap[groupId];
            seenIds.add(groupId);
          }
        } else {
          // Create synthetic GroupBroadcast from tour data
          if (!seenIds.contains(tourId)) {
            broadcast = _mapTourRowToGroupBroadcast(tour);
            seenIds.add(tourId);
          }
        }

        if (broadcast != null) {
          results.add(broadcast);
        }
      }

      // Step 5: Sort with current+upcoming first, then past events
      final now = DateTime.now();
      results.sort((a, b) {
        final aIsCurrent = _isCurrentOrUpcoming(a, now);
        final bIsCurrent = _isCurrentOrUpcoming(b, now);

        // Current/upcoming events come first
        if (aIsCurrent && !bIsCurrent) return -1;
        if (!aIsCurrent && bIsCurrent) return 1;

        // Within same category, sort by start date (most recent first for past, soonest first for upcoming)
        final aDate = a.dateStart ?? a.dateEnd ?? a.createdAt;
        final bDate = b.dateStart ?? b.dateEnd ?? b.createdAt;

        if (aIsCurrent) {
          // For current/upcoming: soonest first
          return aDate.compareTo(bDate);
        } else {
          // For past: most recent first
          return bDate.compareTo(aDate);
        }
      });

      // Step 6: Apply pagination
      final paginatedResults = results.skip(offset).take(limit).toList();

      return paginatedResults;
    });
  }

  /// Check if event is current or upcoming (not past)
  bool _isCurrentOrUpcoming(GroupBroadcast broadcast, DateTime now) {
    final endDate = broadcast.dateEnd;
    final startDate = broadcast.dateStart;

    // If we have end date and it's in the past, it's completed
    if (endDate != null && now.isAfter(endDate)) {
      return false;
    }

    // If we only have start date and it's more than a week in the past, consider it past
    if (endDate == null && startDate != null) {
      final weekAfterStart = startDate.add(const Duration(days: 7));
      if (now.isAfter(weekAfterStart)) {
        return false;
      }
    }

    return true;
  }

  GroupBroadcast _mapTourRowToGroupBroadcast(
    Map<String, dynamic> tourRow, {
    String? overrideGroupBroadcastId,
  }) {
    final dates =
        (tourRow['dates'] as List?)
            ?.whereType<String>()
            .map((d) => DateTime.tryParse(d))
            .whereType<DateTime>()
            .toList() ??
        <DateTime>[];

    final info = tourRow['info'] as Map<String, dynamic>?;
    final timeControl = info?['fideTc'] as String? ?? info?['tc'] as String?;

    final search =
        (tourRow['search'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        <String>[];

    final fallbackSearch =
        <String?>[
          tourRow['slug'] as String?,
          tourRow['name'] as String?,
          tourRow['id'] as String?,
        ].whereType<String>().where((e) => e.isNotEmpty).toList();

    // Get group_broadcast_id, treating empty string as null
    final groupBroadcastIdFromRow = tourRow['group_broadcast_id'] as String?;
    final effectiveGroupBroadcastId =
        (groupBroadcastIdFromRow?.isNotEmpty == true)
            ? groupBroadcastIdFromRow
            : null;

    return GroupBroadcast(
      id:
          overrideGroupBroadcastId ??
          effectiveGroupBroadcastId ??
          tourRow['id'] as String,
      createdAt:
          tourRow['created_at'] != null
              ? DateTime.tryParse(tourRow['created_at'] as String) ??
                  DateTime.now()
              : DateTime.now(),
      name:
          (tourRow['name'] as String?) ??
          (tourRow['slug'] as String?) ??
          'Tournament',
      search: {...search, ...fallbackSearch}.toList(),
      maxAvgElo: tourRow['avg_elo'] as int?,
      dateStart: dates.isNotEmpty ? dates.first : null,
      dateEnd:
          dates.length > 1
              ? dates.last
              : dates.isNotEmpty
              ? dates.first
              : null,
      timeControl: timeControl,
    );
  }

  /// Build a list of country name variations for robust location matching.
  /// Database locations may contain various formats:
  /// - FIDE code: "TUR", "GER", "USA"
  /// - Official name: "Turkiye", "Germany", "United States"
  /// - Common name: "Turkey", "USA"
  List<String> _buildCountrySearchVariations({
    required String countryName,
    String? countryCode,
  }) {
    final variations = <String>{};

    // Add the original country name
    variations.add(countryName);

    // Add gamebase variations (e.g., Turkey -> Turkiye)
    final gamebaseVariations = CountryUtils.getGamebaseCountryVariations(
      countryName,
    );
    variations.addAll(gamebaseVariations);

    // If we have the ISO2 country code, add FIDE code variation
    if (countryCode != null && countryCode.isNotEmpty) {
      final fideCode = CountryUtils.toFideCode(countryCode);
      if (fideCode.isNotEmpty) {
        variations.add(fideCode);
      }
      // Also add the ISO2 code itself (some locations might use "TR" instead of "TUR")
      variations.add(countryCode.toUpperCase());
    }

    return variations.toList();
  }
}
