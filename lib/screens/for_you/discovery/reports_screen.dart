import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/screens/for_you/discovery/reports_share.dart';
import 'package:chessever2/widgets/paywall/game_report_access.dart';
import 'dart:async';

import 'package:chessever2/screens/collections/event_view_shell.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart';
import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/screens/for_you/discovery/providers/reports_provider.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_game_cards.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/report_type_chips.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/reports_filter_dialog.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/todays_miniatures_section.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/scroll_cache.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessever2/widgets/search_no_matches.dart';
import 'package:chessever2/widgets/quick_list_toggles.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:chessever2/widgets/games_section_header.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Saved reports, progressively loaded on the existing game-card design.
/// A single page: the report types stand where tabs would, the layout
/// toggle sits in the header, and the search floats over the list. Opened,
/// the search takes the title row's place and leaves the report types in
/// reach under it.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});
  static Future<void> open(BuildContext context) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ReportsScreen()));
  }

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  final SearchModeController _search = SearchModeController();

  /// The settled query sent to the server (300 ms after typing pauses, or
  /// immediately when the field is emptied/closed).
  String _query = '';

  @override
  void initState() {
    super.initState();
    // A link's search text: the search opens on its words, without the
    // keyboard, as the list loads them.
    final linked = ref.read(reportsSearchQueryProvider);
    if (linked.isNotEmpty) {
      _query = linked;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _search.isSearching) return;
        _search.open(focus: false);
        _search.text.value = TextEditingValue(
          text: linked,
          selection: TextSelection.collapsed(offset: linked.length),
        );
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _searchFor(String value) {
    final query = value.trim();
    if (query != _query) setState(() => _query = query);
    if (ref.read(reportsSearchQueryProvider) != query) {
      ref.read(reportsSearchQueryProvider.notifier).state = query;
    }
  }

  Future<void> _openFilters() async {
    if (!ref.read(reportsPaginationProvider).searchAvailable) return;
    HapticFeedbackService.buttonPress();
    final current = ref.read(reportsQueryProvider);
    final result = await showReportsFilterDialog(
      context: context,
      currentQuery: current,
    );
    if (result == null || !mounted) return;
    ref.read(reportsFiltersProvider.notifier).state = result;
    // The dialog owns the dates from here on; drop a shared-day link so
    // clearing the date range in the dialog really clears it.
    if (ref.read(reportsDateProvider) != null) {
      ref.read(reportsDateProvider.notifier).state = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    inAppMessageRoutes.identify(context, 'reports');
    final types = ref.watch(reportsGameTypeProvider);
    final filters = ref.watch(reportsQueryProvider);
    final searchAvailable = ref.watch(
      reportsPaginationProvider.select((state) => state.searchAvailable),
    );
    return EventViewShell(
      title: 'Analysis',
      titleIcon: Icon(Icons.assessment_rounded),
      tabs: const ['Reports'],
      actions: [
        // The list's layout, in the header as on an event's Games tab: the
        // list's top is the list's own. Its slot is the back button's width,
        // so the title keeps the centre of the screen. A button node of its
        // own, or a screen reader folds it into the title.
        // Every Games list's own board-view button; the switcher gives the
        // tap feedback.
        SizedBox(
          width: kMinInteractiveDimension,
          child: Center(
            child: Semantics(
              container: true,
              child: BoardViewToggleButton(
                onTap: () =>
                    ref.read(gamesListViewModeSwitcher).toggleViewMode(),
              ),
            ),
          ),
        ),
      ],
      // The chips scroll edge to edge and pad themselves.
      tabStripPadding: EdgeInsets.zero,
      tabStripOverride: ReportTypeChips(
        // A chip shares its own type with everything else the list holds.
        onLongPress: (context, type) => showReportsShareMenu(
          context,
          ref.read(reportsQueryProvider).copyWith(types: {?type}),
        ),
        selected: types,
        onSelected: (next) {
          if (setEquals(next, ref.read(reportsGameTypeProvider))) return;
          HapticFeedbackService.selection();
          ref.read(reportsGameTypeProvider.notifier).state = next;
        },
      ),
      // The search runs on the server over every saved report, not only the
      // pages already loaded. The report types stay under the field, so the
      // types searched in can change without leaving the search.
      search: EventViewSearch(
        controller: _search,
        label: 'Search reports',
        hintText: 'Search players, event, opening',
        textFieldKey: const ValueKey('reports_search'),
        keepsTabStrip: true,
        onQuery: _searchFor,
        onClose: () => _searchFor(''),
        onFilters: searchAvailable ? _openFilters : null,
        filterKey: const ValueKey('reports_filter_button'),
        badgeCount: filters.activeFilterCount,
      ),
      pageBuilder: (context, _) =>
          _ReportsGames(query: _query, onClearQuery: _search.text.clear),
    );
  }
}

class _ReportsGames extends ConsumerStatefulWidget {
  const _ReportsGames({required this.query, required this.onClearQuery});

  final String query;

  /// Empties the search's words, from the list's no-hits line.
  final VoidCallback onClearQuery;

  @override
  ConsumerState<_ReportsGames> createState() => _ReportsGamesState();
}

class _ReportsGamesState extends ConsumerState<_ReportsGames> {
  bool _checkScheduled = false;
  bool _opening = false;

  Future<void> _openReport(List<GamesTourModel> games, int index) async {
    if (_opening) return;
    _opening = true;
    try {
      if (!await ensureGameReportAccess(context) || !mounted) return;
      final plies = ref.read(reportsPaginationProvider).storyPlies;
      openDiscoveryGame(
        context,
        ref,
        games,
        index,
        initialMoveIndexByGameId: plies.isEmpty
            ? null
            : reportBoardMovesBeforeMoment(plies),
      );
    } finally {
      _opening = false;
    }
  }

  /// Days the reader folded.
  final Set<DateTime?> _collapsedDates = {};

  /// Days folded while names are searched: every day opens as a search
  /// starts, so its hits are in view, and the reader's own folds come back
  /// once the search is emptied.
  final Set<DateTime?> _searchCollapsed = {};
  Set<DateTime?> get _folds =>
      widget.query.isEmpty ? _collapsedDates : _searchCollapsed;

  final EventViewSearchPlace _place = EventViewSearchPlace();

  @override
  void didUpdateWidget(_ReportsGames oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query == widget.query) return;
    if (widget.query.isEmpty) _searchCollapsed.clear();
    _place.queryChanged(context, widget.query);
  }

  DateTime? _dayOf(GamesTourModel game) {
    final date = game.lastMoveTime?.toUtc();
    return date == null ? null : DateTime.utc(date.year, date.month, date.day);
  }

  void _toggleDay(DateTime? day) {
    setState(() {
      final folds = _folds;
      if (!folds.remove(day)) folds.add(day);
    });
    _checkAfterLayout();
  }

  List<_ReportRow> _rows(List<GamesTourModel> games, int columns) {
    final rows = <_ReportRow>[];
    // The presentation provider keeps each day together in rating order.
    for (var start = 0; start < games.length;) {
      final day = _dayOf(games[start]);
      var end = start + 1;
      while (end < games.length && _dayOf(games[end]) == day) {
        end++;
      }
      rows.add(_ReportDay(day, games[start].gameId));
      if (!_folds.contains(day)) {
        for (var index = start; index < end; index += columns) {
          rows.add(
            _ReportGamesRow(
              index,
              (end - index).clamp(0, columns),
              index + columns >= end,
            ),
          );
        }
      }
      start = end;
    }
    return rows;
  }

  Widget _buildRow(_ReportRow row, List<GamesTourModel> games, int columns) =>
      switch (row) {
        _ReportDay(:final day, :final firstGameId) => Padding(
          key: ValueKey('reports_day_$firstGameId'),
          padding: EdgeInsets.only(bottom: GamesSectionHeader.gap),
          child: ReportsDateShareHeader(
            query: ref.read(reportsQueryProvider),
            date: day?.toIso8601String().split('T').first,
            dateLabel: TimeUtils.gameDay(day),
            isExpanded: !_folds.contains(day),
            onToggle: () => _toggleDay(day),
          ),
        ),
        _ReportGamesRow(:final start, :final count, :final isLast) => Padding(
          key: ValueKey('reports_row_${games[start].gameId}'),
          padding: EdgeInsets.only(bottom: isLast ? 16.h : 12.h),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var column = 0; column < columns; column++) ...[
                if (column > 0) SizedBox(width: 12.sp),
                Expanded(
                  child: column < count
                      ? DiscoveryGameCard(
                          games: games,
                          index: start + column,
                          streamEnabled: false,
                          // The day heads the group: the strip names the event
                          // and its opening code instead of final clocks.
                          finishedFooter: FinishedFooterStyle.eventOnly,
                          onOpen: (games, index) =>
                              unawaited(_openReport(games, index)),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      };

  void _checkAfterLayout() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      if (!mounted) return;
      final reports = ref.read(reportsPaginationProvider);
      if (reports.isLoading || !reports.hasMore || reports.error != null) {
        return;
      }
      final scroll = PrimaryScrollController.maybeOf(context);
      if (scroll == null || !scroll.hasClients) return;
      // An entirely filtered page must keep advancing, even if the loading
      // placeholder happens to be taller than the viewport in board mode.
      if (reports.items.isEmpty || scroll.position.extentAfter <= 600) {
        unawaited(ref.read(reportsPaginationProvider.notifier).loadNextPage());
      }
    });
  }

  void _resetForNewList() {
    _collapsedDates.clear();
    _searchCollapsed.clear();
    // Another list: a search closed later starts it at its top, not at a
    // place kept in the last one.
    _place.forget();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scroll = PrimaryScrollController.maybeOf(context);
      if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(reportsGameTypeProvider, (previous, next) {
      _resetForNewList();
    });
    ref.listen(reportsFiltersProvider, (previous, next) {
      if (previous != next) _resetForNewList();
    });
    final types = ref.watch(reportsGameTypeProvider);
    // What the rows are made of. That a page is loading is watched where it
    // shows, so it does not build every card again in the middle of a scroll;
    // only the first one decides what the list itself is.
    final reports = ref.watch(
      reportsPaginationProvider.select(
        (s) => (
          items: s.items,
          hasMore: s.hasMore,
          error: s.error,
          searchAvailable: s.searchAvailable,
          firstLoading: s.items.isEmpty && s.isLoading,
        ),
      ),
    );
    ref.listen(reportsPaginationProvider, (_, _) => _checkAfterLayout());
    final mode = ref.watch(gamesListViewModeProvider);
    final filterLabels = ref.watch(
      reportsQueryProvider.select((query) => query.activeFilterLabels),
    );
    final items = ref.watch(reportsGamesProvider);
    return LayoutBuilder(
      builder: (context, constraints) => _buildContent(
        context,
        constraints.maxWidth,
        types: types,
        filterLabels: filterLabels,
        reports: reports,
        mode: mode,
        items: items,
      ),
    );
  }

  void _clearFilters() {
    HapticFeedbackService.selection();
    ref.read(reportsFiltersProvider.notifier).state = const ReportsQuery();
    if (ref.read(reportsDateProvider) != null) {
      ref.read(reportsDateProvider.notifier).state = null;
    }
  }

  Widget _buildContent(
    BuildContext context,
    double availableWidth, {
    required Set<ReportGameType> types,
    required List<String> filterLabels,
    required _ReportsShown reports,
    required GamesListViewMode mode,
    required List<GamesTourModel> items,
  }) {
    final perRow = mode == GamesListViewMode.chessBoardGrid
        ? ResponsiveHelper.columnsForWidth(
            availableWidth -
                2 * ResponsiveHelper.adaptive(phone: 16.w, tablet: 24.w),
            minItemWidth: 220,
            spacing: 16.w,
            minColumns: 2,
            maxColumns: 4,
          )
        : 1;
    final rows = _rows(items, perRow);
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 16.w,
      tablet: 24.w,
    );
    final notifier = ref.read(reportsPaginationProvider.notifier);
    _checkAfterLayout();
    // The list filters from what it holds, at once: it now shows the
    // query's results.
    _place.settle(context);
    final searching = widget.query.isNotEmpty;
    // Every report searched and none matched: the one no-hits line every
    // searched list shows, on the list's gutter where its first row would
    // be ([SearchNoMatches] keeps that place itself).
    final noHits =
        searching &&
        items.isEmpty &&
        reports.error == null &&
        !reports.firstLoading &&
        !reports.hasMore;
    final noFilterHits =
        !searching &&
        filterLabels.isNotEmpty &&
        items.isEmpty &&
        reports.error == null &&
        !reports.firstLoading &&
        !reports.hasMore;

    final list = NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification.metrics.axis == Axis.vertical) {
          _checkAfterLayout();
        }
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0 &&
              notification.metrics.axis == Axis.vertical) {
            _checkAfterLayout();
          }
          return false;
        },
        child: RefreshIndicator(
          color: context.colors.textPrimary,
          backgroundColor: context.colors.surface,
          onRefresh: () async {
            HapticFeedbackService.medium();
            ref.invalidate(discoveryAnalyzedGamesProvider);
            ref.invalidate(discoveryReviewCurveProvider);
            await notifier.refresh();
          },
          child: CustomScrollView(
            key: const PageStorageKey('reports_scroll'),
            primary: true,
            scrollCacheExtent: kListScrollCacheExtent,
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(child: SizedBox(height: noHits ? 0 : 12.h)),
              if (!reports.searchAvailable)
                const SliverToBoxAdapter(
                  child: DiscoveryNotice(
                    text: "Search isn't available right now",
                  ),
                ),
              if (filterLabels.isNotEmpty)
                SliverToBoxAdapter(
                  child: _activeFiltersBar(context, filterLabels),
                ),
              // Reports holds the analyzed ones; the Miniatures database holds
              // every short game there is.
              if (types.length == 1 &&
                  types.contains(ReportGameType.miniature) &&
                  !searching)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: DiscoveryAction(
                        key: const ValueKey('reports_all_short_games'),
                        label: 'All short games',
                        arrow: true,
                        onTap: () => TodaysMiniaturesSection.open(context),
                      ),
                    ),
                  ),
                ),
              if (items.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 8.h,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildRow(rows[index], items, perRow),
                      childCount: rows.length,
                      addAutomaticKeepAlives: false,
                    ),
                  ),
                )
              else if (reports.error == null &&
                  (reports.firstLoading || reports.hasMore))
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 8.h,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The first day's heading comes with the games: its
                        // room is kept, or they would land lower.
                        const _DayHeadingRoom(),
                        DiscoveryGameListSkeleton(
                          count: mode == GamesListViewMode.gamesCard
                              ? 6
                              : perRow * 2,
                          gridColumns: perRow,
                          padded: false,
                          viewMode: mode,
                        ),
                      ],
                    ),
                  ),
                )
              else if (noHits)
                SearchNoMatches.sliver(
                  key: const ValueKey('reports_no_matches'),
                  query: widget.query,
                  subject: 'reports',
                  onClear: widget.onClearQuery,
                )
              else if (noFilterHits)
                SliverToBoxAdapter(
                  child: DiscoveryNotice(
                    text: 'No reports match these filters.',
                    actionLabel: 'Clear filters',
                    onAction: _clearFilters,
                  ),
                )
              else if (reports.error == null)
                SliverToBoxAdapter(
                  child: DiscoveryNotice(
                    text: types.isEmpty
                        ? 'Analyzed games will appear here when a report is available.'
                        : types.length == 1
                        ? 'No ${types.single.label} reports yet.'
                        : 'No reports match these types.',
                  ),
                ),
              if (reports.error != null)
                SliverToBoxAdapter(
                  child: DiscoveryNotice(
                    text: reports.error!,
                    actionLabel: 'Retry',
                    onAction: () => unawaited(notifier.retry()),
                  ),
                )
              else if (items.isNotEmpty)
                const SliverToBoxAdapter(child: _ReportsFoot()),
              // The list ends clear of the home indicator, and of the
              // floating search button while it is there (giving way with
              // it as the search opens).
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 24.h + MediaQuery.viewPaddingOf(context).bottom,
                ),
              ),
              const SliverToBoxAdapter(child: EventViewSearchButtonGap()),
            ],
          ),
        ),
      ),
    );
    return Consumer(
      builder: (context, ref, list) => EventViewSearchList(
        busy: ref.watch(
          reportsPaginationProvider.select(
            (s) => s.isLoading && s.items.isNotEmpty,
          ),
        ),
        child: list!,
      ),
      child: list,
    );
  }

  Widget _activeFiltersBar(BuildContext context, List<String> labels) {
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 16.w,
      tablet: 24.w,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        4.h,
        horizontalPadding,
        4.h,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        child: Row(
          children: [
            for (final label in labels) ...[
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
                decoration: BoxDecoration(
                  color: context.colors.surfaceRecessed,
                  borderRadius: BorderRadius.circular(8.br),
                ),
                child: Text(
                  label,
                  style: AppTypography.textXsMedium.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
              ),
              SizedBox(width: 8.w),
            ],
            GestureDetector(
              key: const ValueKey('reports_clear_filters'),
              onTap: _clearFilters,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 6.h),
                child: Text(
                  'Clear all',
                  style: AppTypography.textXsBold.copyWith(
                    color: context.colors.accentText,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The part of [ReportsPaginationState] the list is drawn from.
typedef _ReportsShown = ({
  List<GamesTourModel> items,
  bool hasMore,
  String? error,
  bool searchAvailable,
  bool firstLoading,
});

/// The height of a day's heading and the gap under it, with nothing drawn.
class _DayHeadingRoom extends StatelessWidget {
  const _DayHeadingRoom();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Visibility(
      visible: false,
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: Padding(
        padding: EdgeInsets.only(bottom: GamesSectionHeader.gap),
        child: GamesSectionHeader(title: ' ', onToggle: () {}),
      ),
    ),
  );
}

/// Under the last report: the next page on its way, or that there is none.
class _ReportsFoot extends ConsumerWidget {
  const _ReportsFoot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (loading, hasMore) = ref.watch(
      reportsPaginationProvider.select(
        (s) => (s.isLoading && !s.isRefreshing, s.hasMore),
      ),
    );
    if (loading) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 24.h),
        child: Center(
          child: SizedBox(
            width: 24.sp,
            height: 24.sp,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: context.colors.textPrimary,
              semanticsLabel: 'Loading more reports',
            ),
          ),
        ),
      );
    }
    if (hasMore) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 16.h),
      child: Center(
        child: Text(
          'No more reports',
          style: AppTypography.textXsRegular.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

sealed class _ReportRow {
  const _ReportRow();
}

class _ReportDay extends _ReportRow {
  const _ReportDay(this.day, this.firstGameId);
  final DateTime? day;
  final String firstGameId;
}

class _ReportGamesRow extends _ReportRow {
  const _ReportGamesRow(this.start, this.count, this.isLast);
  final int start;
  final int count;
  final bool isLast;
}
