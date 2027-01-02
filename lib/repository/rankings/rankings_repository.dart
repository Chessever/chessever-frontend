import 'dart:async';
import 'dart:convert';

import 'package:chessever2/screens/favorites/rankings/ranking_filters.dart';
import 'package:chessever2/utils/transient_request_retry.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

/// One list as chessever.com ranks it: a category (`classical-women-leaders`)
/// or a federation, by time control, active players or all of them. With
/// [search] the matches keep their place in that whole list.
typedef RankingQuery = ({
  String? category,
  String? country,
  RankingTimeControl list,
  bool all,
  String search,
});

/// The website's name for a group of a time control's list.
String rankingCategorySlug(RankingTimeControl list, RankingCategory group) =>
    '${list.name}-${switch (group) {
      RankingCategory.overall => 'rating-leaders',
      RankingCategory.women => 'women-leaders',
      RankingCategory.juniors => 'junior-prospects',
      RankingCategory.girls => 'girls-prospects',
    }}';

/// The website's three lists beside the time controls. Classical only.
enum FeaturedRanking {
  grandmasters('grandmaster-leaders', 'GMs'),
  womenGrandmasters('women-grandmaster-leaders', 'WGMs'),
  federationLeaders('federation-leaders', 'Best of each country');

  const FeaturedRanking(this.slug, this.label);
  final String slug;
  final String label;
}

class RankedPlayer {
  RankedPlayer.fromJson(Map<String, dynamic> json, RankingTimeControl list)
    : fideId = (json['fideid'] as num).toInt(),
      listRank = (json['rank'] as num?)?.toInt(),
      name = json['name'] as String? ?? '',
      title = json['title'] as String?,
      federation = json['country'] as String? ?? '',
      classical = (json['rating'] as num?)?.toInt(),
      rating = (json[list.ratingColumn] as num?)?.toInt(),
      peakRating = (json['${_peak(list)}peak_rating'] as num?)?.toInt(),
      peakPeriod = DateTime.tryParse(
        json['${_peak(list)}peak_rating_period'] as String? ?? '',
      ),
      birthYear = (json['birthday'] as num?)?.toInt(),
      inactive = isFideInactiveFlag(json['flag'] as String?);

  static String _peak(RankingTimeControl list) => switch (list) {
    RankingTimeControl.classical => '',
    RankingTimeControl.rapid => 'rapid_',
    RankingTimeControl.blitz => 'blitz_',
  };

  final int fideId;

  /// The place in the whole list, sent with search results only.
  final int? listRank;
  final String name;
  final String? title;
  final String federation;
  final int? classical;

  /// In the time control the list is ranked by, as the peak is.
  final int? rating;
  final int? peakRating;
  final DateTime? peakPeriod;
  final int? birthYear;
  final bool inactive;
}

class RankedFederation {
  RankedFederation.fromJson(Map<String, dynamic> json)
    : code = json['code'] as String,
      name = json['name'] as String,
      rank = (json['rank'] as num?)?.toInt(),
      average = (json['topTenAverage'] as num?)?.toInt();

  final String code;
  final String name;

  /// FIDE's own order, by [average]: its ten best active players, classical.
  /// Null for a federation with fewer.
  final int? rank;
  final int? average;
}

/// A federation's numbers in one list. A count the server could not make is
/// null.
typedef FederationFacts = ({
  int? players,
  int? grandmasters,
  int? women,
  int? juniors,
});

class MemorialEntry {
  MemorialEntry.fromJson(Map<String, dynamic> json)
    : rank = (json['rank'] as num).toInt(),
      name = json['name'] as String,
      title = json['title'] as String?,
      federation = json['lastFederationCode'] as String? ?? '',
      federationName = json['federationName'] as String? ?? '',
      born = _year(json['born']),
      died = _year(json['died']),
      peakRating = (json['peakRating'] as num?)?.toInt(),
      peakYear = _year(json['peakDate']),
      routeId = (json['profilePath'] as String?)?.split('/').last,
      wikipediaUrl = json['wikipediaUrl'] as String?;

  static int? _year(Object? date) => date is String && date.length >= 4
      ? int.tryParse(date.substring(0, 4))
      : null;

  final int rank;
  final String name;
  final String? title;
  final String federation;
  final String federationName;
  final int? born;
  final int? died;
  final int? peakRating;
  final int? peakYear;

  /// The identity their profile links carry: a FIDE id or a Memorial one.
  final String? routeId;
  final String? wikipediaUrl;
}

typedef MemorialCatalog = ({
  List<MemorialEntry> players,
  int addedSinceLaunch,
  Uri? contribute,
});

/// An answer other than 200, worded for `userFacingError`.
class RankingsRequestException implements Exception {
  const RankingsRequestException(this.statusCode);
  final int statusCode;

  @override
  String toString() => 'Rankings request failed: HTTP $statusCode';
}

/// Reads what chessever.com's Rankings read, from the same address, so a
/// place, a tie and a total are the same in both.
class RankingsRepository {
  RankingsRepository(this._client);
  final http.Client _client;

  Future<Map<String, dynamic>> _get(
    List<String> path, [
    Map<String, String> query = const {},
  ]) => retryTransientRead(() async {
    final response = await _client
        .get(
          Uri(
            scheme: 'https',
            host: 'chessever.com',
            pathSegments: ['api', 'chess-players', ...path],
            queryParameters: query.isEmpty ? null : query,
          ),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw RankingsRequestException(response.statusCode);
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  });

  Future<({List<RankedPlayer> players, String? nextCursor})> players(
    RankingQuery query, {
    String? cursor,
    int? limit,
  }) async {
    final country = query.country;
    final json = await _get(
      country == null ? ['category', query.category!] : ['country', country],
      {
        if (country != null) 'list': query.list.name,
        if (query.all) 'scope': 'all',
        if (query.search.isNotEmpty) 'q': query.search,
        if (limit != null) 'limit': '$limit',
        'cursor': ?cursor,
      },
    );
    return (
      players: [
        for (final row in json['players'] as List)
          RankedPlayer.fromJson(row as Map<String, dynamic>, query.list),
      ],
      nextCursor: json['nextCursor'] as String?,
    );
  }

  Future<List<RankedFederation>> federations() async => [
    for (final row in (await _get(['federations']))['federations'] as List)
      RankedFederation.fromJson(row as Map<String, dynamic>),
  ];

  Future<FederationFacts> federationFacts(RankingQuery query) async {
    final json = await _get(
      ['country', query.country!, 'overview'],
      {'list': query.list.name, if (query.all) 'scope': 'all'},
    );
    return (
      players: (json['ratedPlayers'] as num?)?.toInt(),
      grandmasters: (json['grandmasters'] as num?)?.toInt(),
      women: (json['women'] as num?)?.toInt(),
      juniors: (json['juniors'] as num?)?.toInt(),
    );
  }

  Future<MemorialCatalog> memorial() async {
    final json = await _get(['memorial']);
    final players = [
      for (final row in json['players'] as List)
        MemorialEntry.fromJson(row as Map<String, dynamic>),
    ];
    final launched = (json['launchCount'] as num?)?.toInt() ?? players.length;
    final contribute = Uri.tryParse(json['contributionUrl'] as String? ?? '');
    return (
      players: players,
      addedSinceLaunch: players.length - launched,
      contribute: contribute?.scheme == 'https' ? contribute : null,
    );
  }
}

final rankingsRepositoryProvider = Provider<RankingsRepository>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return RankingsRepository(client);
});

final rankedFederationsProvider =
    FutureProvider.autoDispose<List<RankedFederation>>(
      (ref) => ref.watch(rankingsRepositoryProvider).federations(),
    );

final federationFactsProvider = FutureProvider.autoDispose
    .family<FederationFacts, RankingQuery>(
      (ref, query) =>
          ref.watch(rankingsRepositoryProvider).federationFacts(query),
    );

final memorialCatalogProvider = FutureProvider.autoDispose<MemorialCatalog>(
  (ref) => ref.watch(rankingsRepositoryProvider).memorial(),
);

/// The three best of the world list, for Discovery's tile.
final rankingsPodiumProvider = FutureProvider.autoDispose<List<RankedPlayer>>((
  ref,
) async {
  final page = await ref.watch(rankingsRepositoryProvider).players((
    category: rankingCategorySlug(
      RankingTimeControl.classical,
      RankingCategory.overall,
    ),
    country: null,
    list: RankingTimeControl.classical,
    all: false,
    search: '',
  ), limit: 3);
  return page.players;
});

class RankedPlayersState {
  const RankedPlayersState({
    this.players = const [],
    this.nextCursor,
    this.loading = true,
    this.error,
  });

  final List<RankedPlayer> players;
  final String? nextCursor;
  final bool loading;

  /// The last read failed. What was read before it stays.
  final Object? error;
}

/// One list, read a page at a time.
final rankedPlayersProvider = StateNotifierProvider.autoDispose
    .family<RankedPlayersNotifier, RankedPlayersState, RankingQuery>(
      (ref, query) =>
          RankedPlayersNotifier(ref.watch(rankingsRepositoryProvider), query)
            ..load(),
    );

class RankedPlayersNotifier extends StateNotifier<RankedPlayersState> {
  RankedPlayersNotifier(this._repository, this._query)
    : super(const RankedPlayersState());

  final RankingsRepository _repository;
  final RankingQuery _query;
  bool _reading = false;

  /// The first page, or the one after what is listed.
  Future<void> load() async {
    if (_reading || !mounted) return;
    final listed = state.players;
    final cursor = state.nextCursor;
    if (listed.isNotEmpty && cursor == null) return;
    _reading = true;
    state = RankedPlayersState(players: listed, nextCursor: cursor);
    try {
      final page = await _repository.players(_query, cursor: cursor);
      if (!mounted) return;
      final seen = {for (final player in listed) player.fideId};
      state = RankedPlayersState(
        players: [
          ...listed,
          for (final player in page.players)
            if (seen.add(player.fideId)) player,
        ],
        nextCursor: page.nextCursor == cursor ? null : page.nextCursor,
        loading: false,
      );
    } catch (error) {
      if (!mounted) return;
      state = RankedPlayersState(
        players: listed,
        nextCursor: cursor,
        loading: false,
        error: error,
      );
    } finally {
      _reading = false;
    }
  }
}
