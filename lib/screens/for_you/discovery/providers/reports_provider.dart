import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/for_you/discovery/data/discovery_repository.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';
import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/average_game_rating.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const kReportsFirstPageMaxAge = Duration(minutes: 2);
const kReportsPageSize = 30;

/// Discovery warms the real first page, including parsed cards, before a tap.
/// Only this page survives leaving Reports; the rest of the list is released.
/// An idle cache expires even when Discovery stays mounted, and failures are
/// released immediately so a later visit can retry.
final reportsFirstPageProvider = FutureProvider.autoDispose<AnalyzedGamesPage>((
  ref,
) async {
  final link = ref.keepAlive();
  final expiry = Timer(kReportsFirstPageMaxAge, link.close);
  ref.onDispose(expiry.cancel);
  try {
    return await ref
        .watch(discoveryRepositoryProvider)
        .fetchReportGamesPage();
  } catch (_) {
    expiry.cancel();
    link.close();
    rethrow;
  }
});

class ReportsPaginationState {
  const ReportsPaginationState({
    this.items = const [],
    this.storyPlies = const {},
    this.isLoading = false,
    this.isRefreshing = false,
    this.hasMore = true,
    this.searchAvailable = true,
    this.error,
  });

  final List<GamesTourModel> items;

  /// Where the filtered story starts in each loaded game (see
  /// [AnalyzedGamesPage.storyPlies]).
  final Map<String, int> storyPlies;
  final bool isLoading;
  final bool isRefreshing;
  final bool hasMore;

  /// False when the search RPC is missing and the legacy read is in use.
  final bool searchAvailable;
  final String? error;
}

/// Selected report types (multi-select, OR). Empty means All.
final reportsGameTypeProvider = StateProvider.autoDispose<Set<ReportGameType>>(
  (ref) => const <ReportGameType>{},
);

/// UTC calendar day from a shared date heading; null browses every day.
final reportsDateProvider = StateProvider.autoDispose<DateTime?>((ref) => null);

/// The settled search text sent to the server (debounced by the search field).
final reportsSearchQueryProvider = StateProvider.autoDispose<String>(
  (ref) => '',
);

/// The filter dialog's applied filters (everything except the type chips and
/// the search text).
final reportsFiltersProvider = StateProvider.autoDispose<ReportsQuery>(
  (ref) => const ReportsQuery(),
);

/// The one query the Reports list asks the server for: visible type chips,
/// debounced search text and the applied filters, with a shared day link
/// filling the date bounds when no explicit range is set.
final reportsQueryProvider = Provider.autoDispose<ReportsQuery>((ref) {
  final types = ref.watch(reportsGameTypeProvider);
  final day = ref.watch(reportsDateProvider);
  final search = ref.watch(reportsSearchQueryProvider);
  final filters = ref.watch(reportsFiltersProvider);
  return filters.copyWith(
    types: types,
    searchText: search,
    dateFrom: filters.dateFrom ?? day,
    dateTo: filters.dateTo ?? day,
  );
}, dependencies: [
  reportsGameTypeProvider,
  reportsDateProvider,
  reportsSearchQueryProvider,
  reportsFiltersProvider,
]);

final reportsPaginationProvider =
    StateNotifierProvider.autoDispose<
      ReportsPaginationNotifier,
      ReportsPaginationState
    >((ref) {
      final query = ref.watch(reportsQueryProvider);
      final useFirstPageCache = query.isDefault;
      return ReportsPaginationNotifier(
        ref.watch(discoveryRepositoryProvider),
        query: query,
        firstPage: useFirstPageCache
            ? ref.read(reportsFirstPageProvider.future)
            : null,
        reloadFirstPage: useFirstPageCache
            ? () => ref.refresh(reportsFirstPageProvider.future)
            : null,
      );
    }, dependencies: [reportsQueryProvider]);

/// Like Miniatures, show newest days first and highest average ratings within
/// each day. Sort all loaded cards together so page boundaries do not split a
/// day's ranking; pagination keeps its original server order and cursor.
final reportsGamesProvider = Provider.autoDispose<List<GamesTourModel>>((ref) {
  int averageRating(GamesTourModel game) => effectiveAverageGameRating(
    game.whitePlayer.rating,
    game.blackPlayer.rating,
  );

  final games = ref
      .watch(reportsPaginationProvider.select((state) => state.items))
      .toList(growable: false);
  games.sort((left, right) {
    final leftDay = _reportUtcDay(left.lastMoveTime);
    final rightDay = _reportUtcDay(right.lastMoveTime);
    if (leftDay != rightDay) {
      if (leftDay == null) return 1;
      if (rightDay == null) return -1;
      return rightDay.compareTo(leftDay);
    }
    final byRating = averageRating(right).compareTo(averageRating(left));
    if (byRating != 0) return byRating;
    return left.gameId.compareTo(right.gameId);
  });
  return List.unmodifiable(games);
}, dependencies: [reportsPaginationProvider]);

/// Opens the board one half-move before a report's featured ply. Report
/// plies are one-based, and the board uses -1 for the starting position.
Map<String, int> reportBoardMovesBeforeMoment(Map<String, int> storyPlies) => {
  for (final MapEntry(:key, :value) in storyPlies.entries)
    key: math.max(-1, value - 2),
};

int? _reportUtcDay(DateTime? date) {
  if (date == null) return null;
  final utc = date.toUtc();
  return utc.year * 10000 + utc.month * 100 + utc.day;
}

/// One in-flight page at a time. Refresh supersedes earlier requests without
/// letting a late response replace the fresh list or advance its cursor.
class ReportsPaginationNotifier extends StateNotifier<ReportsPaginationState> {
  ReportsPaginationNotifier(
    this._repository, {
    Future<AnalyzedGamesPage>? firstPage,
    this.reloadFirstPage,
    this.query = const ReportsQuery(),
  }) : super(const ReportsPaginationState()) {
    unawaited(_fetch(reset: true, firstPage: firstPage));
  }

  final DiscoveryRepository _repository;
  final ReportsQuery query;
  final Future<AnalyzedGamesPage> Function()? reloadFirstPage;
  AnalyzedGamesCursor? _cursor;
  final Set<String> _seenIds = {};
  int _request = 0;
  bool _retryRefresh = true;

  Future<void> refresh() => _fetch(reset: true);

  Future<void> loadNextPage() async {
    if (!mounted || state.isLoading || !state.hasMore || state.error != null) {
      return;
    }
    await _fetch(reset: false);
  }

  Future<void> retry() async {
    if (!mounted || state.isLoading || state.error == null) return;
    await _fetch(reset: _retryRefresh);
  }

  Future<void> _fetch({
    required bool reset,
    Future<AnalyzedGamesPage>? firstPage,
  }) async {
    if (!mounted) return;
    final request = ++_request;
    final after = reset ? null : _cursor;
    _retryRefresh = reset;
    state = ReportsPaginationState(
      items: state.items,
      storyPlies: state.storyPlies,
      isLoading: true,
      isRefreshing: reset && state.items.isNotEmpty,
      hasMore: state.hasMore,
      searchAvailable: state.searchAvailable,
    );
    try {
      final page =
          await (firstPage ??
              (reset && reloadFirstPage != null
                  ? reloadFirstPage!()
                  : _repository.fetchReportGamesPage(
                      pageSize: kReportsPageSize,
                      query: query,
                      after: after,
                    )));
      if (!mounted || request != _request) return;
      if (page.nextCursor != null && page.nextCursor == after) {
        throw StateError('Report pagination did not advance');
      }
      if (reset) _seenIds.clear();
      final items = <GamesTourModel>[
        if (!reset) ...state.items,
        for (final game in page.items)
          if (_seenIds.add(game.gameId)) game,
      ];
      _cursor = page.nextCursor;
      state = ReportsPaginationState(
        items: List.unmodifiable(items),
        storyPlies: Map.unmodifiable({
          if (!reset) ...state.storyPlies,
          ...page.storyPlies,
        }),
        hasMore: page.nextCursor != null,
        searchAvailable: page.searchAvailable,
      );
    } catch (error) {
      if (!mounted || request != _request) return;
      state = ReportsPaginationState(
        items: state.items,
        storyPlies: state.storyPlies,
        hasMore: state.hasMore,
        searchAvailable: error is ReportsSearchUnavailable
            ? false
            : state.searchAvailable,
        error: error is ReportsSearchUnavailable
            ? "Search isn't available right now"
            : error is ReportGameTypesUnavailable
            ? 'Report filters are not available yet. Choose All to browse reports.'
            : state.items.isEmpty
            ? "Couldn't load reports"
            : reset
            ? "Couldn't refresh reports"
            : "Couldn't load more reports",
      );
    }
  }
}
