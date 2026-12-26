import 'package:flutter/foundation.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:country_picker/country_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:chessever2/widgets/search/search_result_model.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:chessever2/utils/player_name_search.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:chessever2/repository/gamebase/memorial_player.dart';
import 'package:chessever2/repository/gamebase/memorial_player_local_search.dart';

const _countryPlayerCacheTtl = Duration(minutes: 10);
final _countryPlayerCache = <String, _CountryPlayerCacheEntry>{};

/// Shortest query the combined search runs. Below it every search surface
/// shows its resting state (recent searches, the hint), never "No results".
const kMinSearchQueryLength = 2;

bool isSearchableQuery(String query) =>
    query.trim().length >= kMinSearchQueryLength;

// Cache recent search results to avoid re-fetching
const _searchCacheTtl = Duration(seconds: 30);
final _searchCache = <String, _SearchCacheEntry>{};

class _SearchCacheEntry {
  final EnhancedSearchResult result;
  final DateTime cachedAt;

  _SearchCacheEntry({required this.result, required this.cachedAt});

  bool get isFresh => DateTime.now().difference(cachedAt) < _searchCacheTtl;
}

@visibleForTesting
List<SearchResult> dedupeTournamentSearchResultsByLogicalEvent(
  List<SearchResult> results,
) {
  if (results.length < 2) {
    return List<SearchResult>.of(results, growable: false);
  }

  final byLogicalEvent = <String, SearchResult>{};
  for (final result in results) {
    final key = _logicalEventKey(result.tournament);
    final existing = byLogicalEvent[key];
    if (existing == null ||
        _tournamentPreferenceScore(result) >
            _tournamentPreferenceScore(existing)) {
      byLogicalEvent[key] = result;
    }
  }

  return byLogicalEvent.values.toList(growable: false);
}

String _logicalEventKey(GroupEventCardModel event) {
  // Dedupe is scoped by source so calendar/community events never erase
  // Lichess broadcasts. Undated rows do not have enough identity to merge
  // safely, so their id stays in the key.
  if (event.startDate == null && event.endDate == null) {
    return [event.eventSource.name, 'undated', event.id].join('|');
  }
  final eventDate = event.startDate ?? event.endDate;
  final baseTitle = _canonicalEventTitle(event.title, eventDate);
  return [
    event.eventSource.name,
    baseTitle,
    _dateKey(event.startDate),
    _dateKey(event.endDate),
  ].join('|');
}

String _canonicalEventTitle(String title, DateTime? eventDate) {
  // Broadcast stages are stored as "Parent event | Section"; search should
  // surface the parent event once, not every section row.
  final withoutStage = title.split('|').first;
  var normalized = withoutStage.toLowerCase().trim();
  final year = eventDate?.year;
  if (year != null) {
    normalized =
        normalized
            .replaceFirst(RegExp(r'\b' + year.toString() + r'\s*$'), '')
            .trim();
  }
  final withoutOpenSuffix =
      normalized.replaceFirst(RegExp(r'\b(?:open)\s*$'), '').trim();
  if (withoutOpenSuffix.split(RegExp(r'\s+')).length >= 3) {
    normalized = withoutOpenSuffix;
  }
  return normalized
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _dateKey(DateTime? date) {
  if (date == null) return 'unknown';
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// Coarse relevance bucket for ordering event search results.
///
/// Raw scores carry length-ratio noise: every title hit lands between 91 and
/// 100, and a shorter title or one that merely starts with the query wins by a
/// fraction. Sorting on that buried "41st European Chess Club Cup 2026" under
/// 2022-2024 events for "european" (Trello #1346). An exact title match keeps
/// its own top tier; every other title hit shares one tier so recency decides.
int _tournamentMatchTier(double score) {
  const exactTitleScore = 99.5;
  const titleMatchFloor = 91.0;
  if (score >= exactTitleScore) return 1000;
  if (score >= titleMatchFloor) return 999;
  return score.floor();
}

/// Words that tell no event from another: "chess" and "FIDE", but not the
/// brand "Chess.com", and "and" however it is written.
final _fillerEventWord = RegExp(r'\bfide\b|\bchess\b(?![.\s]?com\b)|\band\b|&');

/// The edition a title opens with: "41st European Club Cup", "2023 FIDE World
/// Rapid Championship".
final _leadingEdition = RegExp(r'^(?:\d+(?:st|nd|rd|th)|(?:19|20)\d\d)\s+');

final _eventWord = RegExp(r'[\p{L}\p{N}]+', unicode: true);

/// An event that began this recently is the current edition of its series.
const _currentEdition = Duration(days: 548);

String _withoutFillerWords(String lowerName) => lowerName
    .replaceAll(_fillerEventWord, ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

Iterable<String> _eventWords(String lowerName) =>
    _eventWord.allMatches(lowerName).map((match) => match[0]!);

/// Orders event [results] for [query], each group newest first:
///
/// 1. named by it (the title starts with it), of the last 18 months or ahead
/// 2. running now, with every typed word in the title
/// 3. named by it, but older
/// 4. titles that contain it
/// 5. the rest, better matches first
///
/// Readers type "world championship" for the "FIDE World Chess Championship",
/// so filler words do not count, unless the query has no other. Nor does the
/// edition a title opens with, unless the query opens with a number itself.
/// The website orders by the same rule (`sortEventsForSearch` there).
@visibleForTesting
void sortTournamentSearchResults(
  List<SearchResult> results,
  String query, {
  required DateTime now,
}) {
  final typed = query.toLowerCase().trim();
  final typedKey = _withoutFillerWords(typed);
  final wanted = typedKey.isEmpty ? typed : typedKey;
  final wantedWords = _eventWords(wanted).toList();
  final typedNumber = wanted.startsWith(RegExp(r'\d'));
  DateTime? dayOf(DateTime? time) {
    final utc = time?.toUtc();
    return utc == null ? null : DateTime.utc(utc.year, utc.month, utc.day);
  }

  final today = dayOf(now)!;
  final currentSince = today.subtract(_currentEdition);

  int groupOf(GroupEventCardModel event) {
    final lower = event.title.toLowerCase().trim();
    var name = typedKey.isEmpty ? lower : _withoutFillerWords(lower);
    if (!typedNumber) name = name.replaceFirst(_leadingEdition, '');
    final start = dayOf(event.startDate);
    final end = dayOf(event.endDate);

    final named = name.startsWith(wanted);
    if (named && start != null && !start.isBefore(currentSince)) return 1;
    if (start != null &&
        end != null &&
        !start.isAfter(today) &&
        !end.isBefore(today)) {
      final words = _eventWords(name).toList();
      if (wantedWords.every(
        (wanted) => words.any((word) => word.startsWith(wanted)),
      )) {
        return 2;
      }
    }
    if (named) return 3;
    return name.contains(wanted) ? 4 : 5;
  }

  final groups = {
    for (final result in results) result: groupOf(result.tournament),
  };
  results.sort((a, b) {
    final byGroup = groups[a]!.compareTo(groups[b]!);
    if (byGroup != 0) return byGroup;
    // The phone's list also holds near misses from its saved events, which
    // the website's does not: they stay under real matches.
    if (groups[a] == 5) {
      final byTier = _tournamentMatchTier(
        b.score,
      ).compareTo(_tournamentMatchTier(a.score));
      if (byTier != 0) return byTier;
    }

    final aDate = a.tournament.startDate;
    final bDate = b.tournament.startDate;
    if (aDate != null && bDate != null) {
      final byDate = bDate.compareTo(aDate);
      if (byDate != 0) return byDate;
    } else if (aDate != null) {
      return -1;
    } else if (bDate != null) {
      return 1;
    }
    final byElo = b.tournament.maxAvgElo.compareTo(a.tournament.maxAvgElo);
    if (byElo != 0) return byElo;
    return a.tournament.title.compareTo(b.tournament.title);
  });
}

int _tournamentPreferenceScore(SearchResult result) {
  const noStageBonus = 40000;
  const matchingYearBonus = 20000;
  const maxEloBonus = 9999;
  const searchTermsBonus = 999;
  const matchScoreBonus = 999;

  final event = result.tournament;
  var score = event.maxAvgElo.clamp(0, maxEloBonus);
  final title = event.title.toLowerCase();
  final eventYear = event.startDate?.year ?? event.endDate?.year;

  // Preference order: parent/stageless title > matching year > event strength
  // > rich search terms > query match score.
  if (!title.contains('|')) {
    score += noStageBonus;
  }
  if (eventYear != null && title.contains(eventYear.toString())) {
    score += matchingYearBonus;
  }
  if (event.searchTerms.length > 1) {
    score += event.searchTerms.length.clamp(0, searchTermsBonus);
  }
  score += result.score.round().clamp(0, matchScoreBonus);
  return score;
}

final supabaseCombinedSearchProvider = AutoDisposeFutureProvider.family<
  EnhancedSearchResult,
  String
>((ref, query) async {
  if (!isSearchableQuery(query)) return EnhancedSearchResult.empty();

  final trimmedQuery = query.trim();

  // Check cache first
  final cacheKey = trimmedQuery.toLowerCase();
  final cached = _searchCache[cacheKey];
  if (cached != null && cached.isFresh) {
    debugPrint('[Search] Cache hit for "$trimmedQuery"');
    return cached.result;
  }
  final detectedCountryIso2 = _detectCountryIsoCode(trimmedQuery);
  final detectedFideCode =
      detectedCountryIso2 != null
          ? CountryUtils.toFideCode(detectedCountryIso2)
          : null;
  final isCountrySearch =
      detectedCountryIso2 != null && detectedFideCode != null;
  final countryIso2 = detectedCountryIso2;
  final fideCountryCode = detectedFideCode;
  final normalizedCountryKey = fideCountryCode?.toUpperCase();

  // Run all searches in parallel for better performance
  final List<String> liveIds =
      ref.read(liveGroupBroadcastIdsProvider).valueOrNull ??
      await ref.read(liveGroupBroadcastIdsProvider.future);

  final parallelResults = await Future.wait([
    // 1. Supabase RPC for events
    ref
        .read(groupBroadcastRepositoryProvider)
        .searchGroupBroadcastsFromSupabase(trimmedQuery)
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => <GroupBroadcast>[],
        )
        .catchError((_) => <GroupBroadcast>[]),
    // 2. Country players (if applicable)
    isCountrySearch && normalizedCountryKey != null
        ? _fetchTopCountryPlayers(
          fideCode: normalizedCountryKey,
          countryIso2: countryIso2!,
        )
        : Future.value(<SearchResult>[]),
    // 3. Direct chess_players search
    _fetchPlayersByName(query: trimmedQuery, limit: 25),
    // 4. Bundled reviewed Memorial index. This performs no network or database
    // work and therefore cannot lengthen existing player/event queries.
    searchBundledMemorialPlayers(
      query: trimmedQuery,
      includeWithoutGames: true,
      limit: 25,
    ).catchError((_) => <MemorialPlayerSearchMatch>[]),
    // 5. Local cache searches (tournaments only - local player results are
    // discarded downstream, so don't pay for scoring them).
    ref
        .read(groupBroadcastLocalStorage(GroupEventCategory.current))
        .searchTournamentsWithScoring(trimmedQuery, liveIds)
        .catchError((_) => EnhancedSearchResult.empty()),
    ref
        .read(groupBroadcastLocalStorage(GroupEventCategory.past))
        .searchTournamentsWithScoring(trimmedQuery, liveIds)
        .catchError((_) => EnhancedSearchResult.empty()),
    ref
        .read(groupBroadcastLocalStorage(GroupEventCategory.upcoming))
        .searchTournamentsWithScoring(trimmedQuery, liveIds)
        .catchError((_) => EnhancedSearchResult.empty()),
  ]);

  final rawBroadcasts = parallelResults[0] as List<GroupBroadcast>;
  final countryPlayerResults = parallelResults[1] as List<SearchResult>;
  final directPlayerResults = parallelResults[2] as List<SearchResult>;
  final memorialMatches = parallelResults[3] as List<MemorialPlayerSearchMatch>;
  final memorialPlayers = memorialMatches
      .map((match) => match.player)
      .toList(growable: false);
  final localSearchCurrent = parallelResults[4] as EnhancedSearchResult;
  final localSearchPast = parallelResults[5] as EnhancedSearchResult;
  final localSearchUpcoming = parallelResults[6] as EnhancedSearchResult;

  // Country queries: FTS includes player names + federations in search_fts,
  // so e.g. "norway" surfaces "… Championship for Prisoners" because a player
  // there is from NOR. For a country term, the tournament list should be
  // events whose NAME references the country. Match on word-prefix so short
  // codes ("us", "no") don't slip in via mid-word substrings ("August").
  final qLowerForFilter = trimmedQuery.toLowerCase();
  final broadcasts =
      isCountrySearch
          ? rawBroadcasts
              .where((b) => _nameStartsWithToken(b.name, qLowerForFilter))
              .toList()
          : rawBroadcasts;

  debugPrint(
    '[Search] Query: "$trimmedQuery", results: ${broadcasts.length} events, ${directPlayerResults.length} players',
  );

  String key(String s) => s.toLowerCase().trim();

  broadcasts.sort((a, b) {
    final keyA = key(a.name);
    final keyB = key(b.name);
    final qLower = trimmedQuery.toLowerCase();

    /* 1. exact match first */
    final aExact = keyA == qLower;
    final bExact = keyB == qLower;
    if (aExact && !bExact) return -1;
    if (!aExact && bExact) return 1;

    /* 2. starts-with beats contains */
    final aStart = keyA.startsWith(qLower);
    final bStart = keyB.startsWith(qLower);
    if (aStart && !bStart) return -1;
    if (!aStart && bStart) return 1;

    /* 3. contains beats no match */
    final aContain = keyA.contains(qLower);
    final bContain = keyB.contains(qLower);
    if (aContain && !bContain) return -1;
    if (!aContain && bContain) return 1;

    /* 4. most recent first (by start date descending) */
    final aDate = a.dateStart;
    final bDate = b.dateStart;
    if (aDate != null && bDate != null) {
      final dateCompare = bDate.compareTo(aDate); // descending: newer first
      if (dateCompare != 0) return dateCompare;
    } else if (aDate != null) {
      return -1; // a has date, b doesn't -> a comes first
    } else if (bDate != null) {
      return 1; // b has date, a doesn't -> b comes first
    }

    /* 5. max avg elo as tiebreaker */
    return (b.maxAvgElo ?? 0).compareTo(a.maxAvgElo ?? 0);
  });

  final tournamentResults = <SearchResult>[];
  final playerResults = <SearchResult>[];
  final allPlayers = <SearchPlayer>[];

  for (final gb in broadcasts) {
    final tourEventModel = GroupEventCardModel.fromGroupBroadcast(gb, liveIds);
    final tournamentMatch = bestFlexibleEventSearchMatch(
      query: trimmedQuery,
      name: gb.name,
      aliases: gb.search,
    );

    if (tournamentMatch.score > 10.0) {
      tournamentResults.add(
        SearchResult(
          tournament: tourEventModel,
          score: tournamentMatch.score,
          matchedText: tournamentMatch.matchedText,
          type: SearchResultType.tournament,
        ),
      );
    }

    // Note: We no longer create SearchPlayers from broadcast search terms
    // because they lack FIDE IDs. Player search results now come entirely
    // from chess_players table which has comprehensive FIDE data.
  }
  final broadcastById = <String, GroupBroadcast>{
    for (final b in broadcasts) b.id: b,
  };

  /// Returns tournament start date for sorting (null if not found)
  DateTime? playerTournamentDate(SearchResult r) {
    final b = broadcastById[r.tournament.id];
    return b?.dateStart;
  }

  // Normalize name for comparison (handles "Lastname, Firstname" vs "Firstname Lastname")
  String normalizeName(String name) {
    final parts =
        name
            .toLowerCase()
            .replaceAll(',', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim()
            .split(' ')
            .where((p) => p.isNotEmpty)
            .toList();
    parts.sort();
    return parts.join(' ');
  }

  // Add chess_players results and attach reviewed memorial routing to the
  // existing row when both sources describe the same person. This preserves
  // the established player identity while making no-ID memorials discoverable.
  final memorialByFideId = <String, MemorialPlayer>{
    for (final player in memorialPlayers)
      if ((player.fideId ?? '').isNotEmpty) player.fideId!: player,
  };
  String playerIdentityKey(SearchResult result) {
    final player = result.player;
    if (player?.fideId != null && player!.fideId! > 0) {
      return 'fide:${player.fideId}';
    }
    final memorialIdentity = player?.memorialSourceIdentity?.trim();
    if (memorialIdentity != null && memorialIdentity.isNotEmpty) {
      return 'memorial:${memorialIdentity.toLowerCase()}';
    }
    return 'name:${normalizeName(player?.name ?? result.matchedText)}';
  }

  final consumedMemorialKeys = <String>{};
  for (final result in directPlayerResults) {
    final player = result.player;
    if (player == null) {
      playerResults.add(result);
      continue;
    }
    final memorial =
        player.fideId == null
            ? null
            : memorialByFideId[player.fideId.toString()];
    if (memorial == null) {
      playerResults.add(result);
      continue;
    }
    consumedMemorialKeys.add(memorial.profileKey);
    playerResults.add(
      SearchResult(
        tournament: result.tournament,
        score: result.score,
        matchedText: result.matchedText,
        type: result.type,
        player: player.copyWith(
          gamebasePlayerId:
              player.gamebasePlayerId ?? memorial.gamebasePlayerId,
          memorialSourceIdentity: memorial.sourceIdentity,
          memorialRouteId: memorial.routeId,
        ),
      ),
    );
  }
  for (final match in memorialMatches) {
    final memorial = match.player;
    if (consumedMemorialKeys.contains(memorial.profileKey)) continue;
    playerResults.add(_memorialSearchResult(match));
  }

  // Merge country results by reviewed identity. Name-only fallback applies only
  // to ordinary records that carry neither a Memorial identity nor a FIDE ID.
  if (countryPlayerResults.isNotEmpty) {
    final byIdentity = <String, SearchResult>{
      for (final r in playerResults) playerIdentityKey(r): r,
    };

    for (final countryResult in countryPlayerResults) {
      final key = playerIdentityKey(countryResult);
      final existing = byIdentity[key];
      if (existing == null) {
        byIdentity[key] = countryResult;
      } else {
        // Prefer player with FIDE ID
        final existingHasFideId =
            existing.player?.fideId != null && existing.player!.fideId! > 0;
        final newHasFideId =
            countryResult.player?.fideId != null &&
            countryResult.player!.fideId! > 0;
        if (newHasFideId && !existingHasFideId) {
          byIdentity[key] = countryResult;
        } else if (existingHasFideId == newHasFideId) {
          // Both have or both lack FIDE ID - prefer higher rating
          final existingElo = existing.player?.rating ?? 0;
          final newElo = countryResult.player?.rating ?? 0;
          if (newElo > existingElo) {
            byIdentity[key] = countryResult;
          }
        }
      }
    }
    playerResults
      ..clear()
      ..addAll(byIdentity.values);
  }

  // Merge resilient local-search results from ALL categories (current, past,
  // upcoming). This ensures we find events even if Supabase RPC is slow or
  // returns limited results
  final allLocalSearches = [
    localSearchCurrent,
    localSearchPast,
    localSearchUpcoming,
  ];
  for (final localSearch in allLocalSearches) {
    if (localSearch.tournamentResults.isNotEmpty) {
      final existingIds = {for (final r in tournamentResults) r.tournament.id};
      for (final t in localSearch.tournamentResults) {
        if (existingIds.contains(t.tournament.id)) continue;
        // Country queries must hit the event name, not a player's federation.
        if (isCountrySearch &&
            !_nameStartsWithToken(t.tournament.title, qLowerForFilter)) {
          continue;
        }
        tournamentResults.add(t);
        existingIds.add(t.tournament.id);
      }
    }

    // Skip local search player results - they lack FIDE data
    // Player search now relies entirely on chess_players table
  }

  // Final deduplication uses reviewed identity, never a name-only merge for a
  // Memorial player. Common names can legitimately describe different people.
  final deduped = <String, SearchResult>{};
  for (final r in playerResults) {
    final key = playerIdentityKey(r);
    final existing = deduped[key];
    if (existing == null) {
      deduped[key] = r;
    } else {
      // Prefer the one with FIDE ID
      final existingHasFideId =
          existing.player?.fideId != null && existing.player!.fideId! > 0;
      final newHasFideId = r.player?.fideId != null && r.player!.fideId! > 0;
      if (newHasFideId && !existingHasFideId) {
        deduped[key] = r;
      } else if (existingHasFideId == newHasFideId) {
        // Both have or both lack FIDE ID - prefer higher rating
        final existingRating = existing.player?.rating ?? 0;
        final newRating = r.player?.rating ?? 0;
        if (newRating > existingRating) {
          deduped[key] = r;
        }
      }
    }
  }
  playerResults
    ..clear()
    ..addAll(
      deduped.values.map((result) {
        final player = result.player;
        if (player == null) return result;
        final memorial =
            player.fideId == null
                ? null
                : memorialByFideId[player.fideId.toString()];
        if (memorial == null) return result;
        return SearchResult(
          tournament: result.tournament,
          score: result.score,
          matchedText: result.matchedText,
          type: result.type,
          player: player.copyWith(
            gamebasePlayerId:
                player.gamebasePlayerId ?? memorial.gamebasePlayerId,
            memorialSourceIdentity: memorial.sourceIdentity,
            memorialRouteId: memorial.routeId,
          ),
        );
      }),
    );

  playerResults.sort((a, b) {
    // 0. Country match boost (when searching by country)
    if (isCountrySearch) {
      final aMatch = a.player?.fed?.toUpperCase() == fideCountryCode;
      final bMatch = b.player?.fed?.toUpperCase() == fideCountryCode;
      if (aMatch != bMatch) return bMatch ? -1 : 1;
    }

    // 1. Reviewed Memorial identities are as trustworthy as valid FIDE IDs.
    final aHasReviewedIdentity =
        (a.player?.fideId != null && a.player!.fideId! > 0) ||
        (a.player?.memorialSourceIdentity?.trim().isNotEmpty ?? false);
    final bHasReviewedIdentity =
        (b.player?.fideId != null && b.player!.fideId! > 0) ||
        (b.player?.memorialSourceIdentity?.trim().isNotEmpty ?? false);
    if (aHasReviewedIdentity != bHasReviewedIdentity) {
      return aHasReviewedIdentity ? -1 : 1;
    }

    // 2. Match score (higher = better match)
    final aScore = playerNameSearchMatchScore(
      a.player?.memorialSourceIdentity?.trim().isNotEmpty ?? false
          ? a.matchedText
          : a.player?.name ?? a.matchedText,
      trimmedQuery,
    );
    final bScore = playerNameSearchMatchScore(
      b.player?.memorialSourceIdentity?.trim().isNotEmpty ?? false
          ? b.matchedText
          : b.player?.name ?? b.matchedText,
      trimmedQuery,
    );
    if (aScore != bScore) return bScore.compareTo(aScore);

    // 3. ELO (higher first)
    final aElo = a.player?.rating ?? 0;
    final bElo = b.player?.rating ?? 0;
    if (aElo != bElo) return bElo.compareTo(aElo);

    // 4. most recent tournament date first
    final aDate = playerTournamentDate(a);
    final bDate = playerTournamentDate(b);
    if (aDate != null && bDate != null) {
      final dateCompare = bDate.compareTo(aDate); // descending: newer first
      if (dateCompare != 0) return dateCompare;
    } else if (aDate != null) {
      return -1; // a has date, b doesn't -> a comes first
    } else if (bDate != null) {
      return 1; // b has date, a doesn't -> b comes first
    }

    // 5. alphabetical
    return a.matchedText.compareTo(b.matchedText);
  });
  if (playerResults.length > 20) {
    playerResults.removeRange(20, playerResults.length);
  }
  // Append country-based players to allPlayers list for completeness
  for (final result in countryPlayerResults) {
    if (result.player != null) {
      allPlayers.add(result.player!);
    }
  }

  final dedupedTournamentResults = dedupeTournamentSearchResultsByLogicalEvent(
    tournamentResults,
  );
  sortTournamentSearchResults(
    dedupedTournamentResults,
    trimmedQuery,
    now: DateTime.now(),
  );
  final searchResult = EnhancedSearchResult(
    tournamentResults: dedupedTournamentResults,
    playerResults: playerResults,
    allPlayers: allPlayers,
    countryFedCode: fideCountryCode,
  );

  // Cache the result. Empty results are not cached: a transient network
  // failure in any of the parallel fetches would otherwise pin "no results"
  // for this exact query for 30s while a reordered query works fine.
  if (searchResult.isNotEmpty) {
    _searchCache[cacheKey] = _SearchCacheEntry(
      result: searchResult,
      cachedAt: DateTime.now(),
    );
  }

  return searchResult;
});

/// True when any whitespace/punctuation-separated word in `name` starts with
/// `token` (lowercase). Avoids mid-word false positives like "us" → "August".
bool _nameStartsWithToken(String name, String token) {
  if (token.isEmpty) return true;
  final lowered = name.toLowerCase();
  for (final word in lowered.split(RegExp(r'[^a-z0-9]+'))) {
    if (word.isNotEmpty && word.startsWith(token)) return true;
  }
  return false;
}

/// Detects ISO-2 country code from a user query.
/// Supports ISO2/ISO3/FIDE codes and country names.
String? _detectCountryIsoCode(String query) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return null;

  final upper = trimmed.toUpperCase();
  final countryService = CountryService();

  // Direct code match (ISO2/ISO3)
  final byCode = countryService.findByCode(upper);
  if (byCode != null) return byCode.countryCode;

  // FIDE code -> ISO2
  final isoFromFide = CountryUtils.toIso2Code(upper);
  if (isoFromFide.length == 2 &&
      countryService.findByCode(isoFromFide) != null) {
    return isoFromFide;
  }

  // Name match — case-insensitive. CountryService.findByName compares names
  // with EXACT case (country.name == name), so "norway" (how users actually
  // type it) misses "Norway" and returns null. That disables country-search
  // filtering entirely, letting unrelated events (player-federation FTS hits,
  // fuzzy local matches) leak into the results. Compare lower-cased instead.
  final allCountries = countryService.getAll();
  final lowerName = trimmed.toLowerCase();
  for (final country in allCountries) {
    if (country.name.toLowerCase() == lowerName) return country.countryCode;
  }

  // Try words split (also case-insensitive) e.g. "norway chess" -> Norway.
  for (final part in trimmed.split(RegExp(r'[ ,]+'))) {
    if (part.isEmpty) continue;
    final lowerPart = part.toLowerCase();
    for (final country in allCountries) {
      if (country.name.toLowerCase() == lowerPart) return country.countryCode;
    }
  }

  return null;
}

/// Fetches top players for a country directly from Supabase chess_players.
Future<List<SearchResult>> _fetchTopCountryPlayers({
  required String fideCode,
  required String countryIso2,
  int limit = 30,
}) async {
  final cached = _countryPlayerCache[fideCode];
  if (cached != null && cached.isFresh) {
    return cached.results;
  }

  try {
    final supabase = Supabase.instance.client;
    final rows = await supabase
        .from('chess_players')
        .select('fideid, name, title, rating, country')
        .eq('country', fideCode)
        .or('rating.lt.3300,rating.is.null')
        .order('rating', ascending: false, nullsFirst: false)
        .limit(limit);

    final country = CountryService().findByCode(countryIso2)?.name ?? fideCode;
    final placeholderTournament = GroupEventCardModel(
      id: 'country_$fideCode',
      title: '$country players',
      dates: '',
      maxAvgElo: 0,
      timeUntilStart: '',
      tourEventCategory: TourEventCategory.completed,
      timeControl: 'Standard',
      endDate: null,
      startDate: null,
      location: country,
      searchTerms: const [],
    );

    final results =
        (rows as List)
            .map((row) {
              final fideId = row['fideid'] as int?;
              final name = row['name'] as String?;
              if (name == null || name.isEmpty) return null;
              final player = SearchPlayer(
                id: 'country_${fideId ?? name.hashCode}',
                name: name,
                title: row['title'] as String?,
                rating: (row['rating'] as num?)?.toInt(),
                fideId: fideId,
                fed: row['country'] as String?,
                tournamentId: placeholderTournament.id,
                tournamentName: placeholderTournament.title,
              );
              return SearchResult(
                tournament: placeholderTournament,
                score: 95.0,
                matchedText: name,
                type: SearchResultType.player,
                player: player,
              );
            })
            .whereType<SearchResult>()
            .toList();

    _countryPlayerCache[fideCode] = _CountryPlayerCacheEntry(
      results: results,
      cachedAt: DateTime.now(),
    );
    return results;
  } catch (_) {
    return [];
  }
}

/// Fetches players by name search via the `search_chess_players` RPC.
/// Word-order insensitive ("guy gov" == "gov, guy") with a server-side
/// trigram fallback for typos/diacritics when no strict match exists.
///
/// Multi-word queries also run a word-wise `ilike` fallback so reordered
/// fragments like "Imran Md" still surface "Md Imran" / "Imran, Md".
Future<List<SearchResult>> _fetchPlayersByName({
  required String query,
  int limit = 10,
}) async {
  if (query.trim().length < 2) return [];

  try {
    final supabase = Supabase.instance.client;
    final searchQuery = query.trim();
    final byFideId = <int, Map<String, dynamic>>{};
    final byName = <String, Map<String, dynamic>>{};

    void collectRows(dynamic rows) {
      if (rows is! List) return;
      for (final row in rows) {
        if (row is! Map) continue;
        final map = Map<String, dynamic>.from(row);
        final name = map['name'] as String?;
        if (name == null || name.isEmpty) continue;
        final fideId = map['fideid'] as int?;
        if (fideId != null && fideId > 0) {
          byFideId.putIfAbsent(fideId, () => map);
        } else {
          byName.putIfAbsent(name.toLowerCase(), () => map);
        }
      }
    }

    try {
      final rows = await supabase
          .rpc(
            'search_chess_players',
            params: {'search_query': searchQuery, 'max_results': limit},
          )
          .timeout(const Duration(seconds: 5));
      collectRows(rows);
    } catch (_) {
      // RPC can fail or be missing in some envs; fall through to ilike.
    }

    final words =
        searchQuery
            .replaceAll(',', ' ')
            .split(RegExp(r'\s+'))
            .where((word) => word.length >= 2)
            .toList();

    // Word-order fallback when the RPC is sparse or order-sensitive.
    if (words.length >= 2 && byFideId.length + byName.length < limit) {
      try {
        var builder = supabase
            .from('chess_players')
            .select('fideid, name, title, rating, country');
        for (final word in words) {
          builder = builder.ilike('name', '%$word%');
        }
        final fallbackRows = await builder
            .or('rating.lt.3300,rating.is.null')
            .order('rating', ascending: false, nullsFirst: false)
            .limit(limit)
            .timeout(const Duration(seconds: 5));
        collectRows(fallbackRows);
      } catch (_) {
        // Ignore fallback failures; RPC results (if any) still apply.
      }
    }

    final placeholderTournament = GroupEventCardModel(
      id: 'player_search',
      title: 'Player Search',
      dates: '',
      maxAvgElo: 0,
      timeUntilStart: '',
      tourEventCategory: TourEventCategory.completed,
      timeControl: 'Standard',
      endDate: null,
      startDate: null,
      location: '',
      searchTerms: const [],
    );

    final results = <SearchResult>[];
    for (final row in [...byFideId.values, ...byName.values]) {
      final fideId = row['fideid'] as int?;
      final name = row['name'] as String?;
      if (name == null || name.isEmpty) continue;

      final matchScore = playerNameSearchMatchScore(name, searchQuery);
      if (matchScore <= 0) continue;

      final player = SearchPlayer(
        id: 'search_${fideId ?? name.hashCode}',
        name: name,
        title: row['title'] as String?,
        rating: (row['rating'] as num?)?.toInt(),
        fideId: fideId,
        fed: row['country'] as String?,
        tournamentId: placeholderTournament.id,
        tournamentName: placeholderTournament.title,
      );
      results.add(
        SearchResult(
          tournament: placeholderTournament,
          score: matchScore.toDouble(),
          matchedText: name,
          type: SearchResultType.player,
          player: player,
        ),
      );
    }

    results.sort((a, b) {
      final scoreCompare = b.score.compareTo(a.score);
      if (scoreCompare != 0) return scoreCompare;
      final aElo = a.player?.rating ?? 0;
      final bElo = b.player?.rating ?? 0;
      return bElo.compareTo(aElo);
    });

    if (results.length > limit) {
      return results.sublist(0, limit);
    }
    return results;
  } catch (_) {
    return [];
  }
}

SearchResult _memorialSearchResult(MemorialPlayerSearchMatch match) {
  final memorial = match.player;
  final placeholderTournament = GroupEventCardModel(
    id: 'memorial_${memorial.routeId}',
    title: 'Chess Memorial',
    dates: '',
    maxAvgElo: 0,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.completed,
    timeControl: 'Standard',
    endDate: null,
    startDate: null,
    location: '',
    searchTerms: const [],
  );
  final player = SearchPlayer(
    id: memorial.profileKey,
    name: memorial.name,
    title: memorial.title,
    rating: memorial.ratingClassical > 0 ? memorial.ratingClassical : null,
    fideId: int.tryParse(memorial.fideId ?? ''),
    fed: memorial.fed.isEmpty ? null : memorial.fed,
    tournamentId: placeholderTournament.id,
    tournamentName: placeholderTournament.title,
    gamebasePlayerId: memorial.gamebasePlayerId,
    memorialSourceIdentity: memorial.sourceIdentity,
    memorialRouteId: memorial.routeId,
  );
  return SearchResult(
    tournament: placeholderTournament,
    score: match.score.toDouble(),
    matchedText: match.matchedText,
    type: SearchResultType.player,
    player: player,
  );
}

class _CountryPlayerCacheEntry {
  _CountryPlayerCacheEntry({required this.results, required this.cachedAt});

  final List<SearchResult> results;
  final DateTime cachedAt;

  bool get isFresh =>
      DateTime.now().difference(cachedAt) < _countryPlayerCacheTtl;
}
