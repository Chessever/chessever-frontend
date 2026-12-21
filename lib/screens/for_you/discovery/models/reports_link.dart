import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_address_codec.dart'
    as address;
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';

/// Reports links (`/app/reports[/<type|all>]?…`) on the phone.
///
/// The address format is the shared codec, `reports_address_codec.dart`, a
/// byte-for-byte copy of desktop's `lib/desktop/reports/reports_query.dart`.
/// This file only maps between that codec's query and the phone's
/// [ReportsQuery]; it adds no rules of its own. The key table is in
/// `docs/reports_search_contract.md` ("Links").

/// Every query key a Reports link may carry. Any other key leaves the link
/// to the website, like every other catalog route.
const Set<String> kReportsLinkKeys = {
  'q',
  'types',
  'player',
  'color',
  'result',
  'presult',
  'tc',
  'eco',
  'elo',
  'basis',
  'date',
  'from',
  'to',
  'fed',
  'title',
  'event',
};

final Map<String, ReportGameType> _typesByKey = {
  for (final type in ReportGameType.values) type.key: type,
};

/// Reads a Reports link into the phone's query. Each key is validated on its
/// own: a bad value is dropped and the rest kept. An unknown or retired type
/// in the path opens All. Old links (`/app/reports/<type>?date=`) read as
/// before.
ReportsQuery reportsQueryFromLink(Uri uri) =>
    reportsQueryFromAddress(address.parseReportsQuery(uri));

/// The phone's query for a codec query.
ReportsQuery reportsQueryFromAddress(address.ReportsQuery query) =>
    ReportsQuery(
      types: {
        for (final key in query.types)
          if (_typesByKey[key] case final type?) type,
      },
      searchText: query.q,
      fideId: query.fideId,
      playerName: query.playerName,
      color: query.color,
      results: query.results.toSet(),
      playerResults: query.playerResults.toSet(),
      timeControls: query.timeControls.toSet(),
      eco: address.reportEcoTokens(query.eco),
      ratingMin: query.ratingMin,
      ratingMax: query.ratingMax,
      ratingBasis: query.ratingBasis,
      feds: query.feds.toSet(),
      titles: query.titles.toSet(),
      tourIds: query.tourIds.toSet(),
      eventName: query.eventName,
      dateFrom: query.dateFrom,
      dateTo: query.dateTo,
    );

/// The codec query for the phone's query (normalized by the codec: defaults
/// and impossible combinations drop out).
address.ReportsQuery reportsAddressFor(ReportsQuery query) =>
    address.ReportsQuery(
      types: [for (final type in query.types) type.key],
      q: query.searchText,
      fideId: query.hasPlayer ? query.fideId : null,
      playerName: query.playerName,
      color: query.effectiveColor,
      results: query.results.toList(),
      playerResults: query.effectivePlayerResults.toList(),
      timeControls: query.effectiveTimeControls.toList(),
      eco: query.eco.join(','),
      ratingMin: query.ratingMin,
      ratingMax: query.ratingMax,
      ratingBasis: query.effectiveRatingBasis,
      feds: query.feds.toList(),
      titles: query.titles.toList(),
      tourIds: query.tourIds.toList(),
      eventName: query.eventName,
      dateFrom: query.dateFrom,
      dateTo: query.dateTo,
    );

/// The canonical `https://chessever.com/app/reports…` link for [query]:
/// the one desktop and the website write for the same query.
Uri reportsLinkUri(ReportsQuery query) => Uri.parse(
  'https://chessever.com${address.reportsQueryUri(reportsAddressFor(query))}',
);
