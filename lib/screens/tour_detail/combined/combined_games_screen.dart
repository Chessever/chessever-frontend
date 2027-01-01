import 'dart:async';

import 'package:chessever2/providers/event_pin_refresh_provider.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show BoardNavigationListPolicy;
import 'package:chessever2/screens/group_event/widget/tour_loading_widget.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_before_start_provider.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_before_start_view.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_quick_actions.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_pin_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/views/games_tour_screen.dart'
    show NoGamesPlaceholder;
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_list_view.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/search_list_resume.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_player_marks.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_no_matches.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/widgets/scroll_to_top_bus.dart';
import 'package:chessever2/widgets/games_section_header.dart';
import 'package:chessever2/widgets/live_tag.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart'
    show RoundStatus;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// The Games tab while the event is shown in Combined: every category's
/// rounds in one list, in a single category's round order, one card per
/// round with every category's boards under it (strongest first).
///
/// It paints with the same list, cards, view modes and live streams as the
/// single-category tab; only the grouping differs.
class CombinedGamesScreen extends ConsumerStatefulWidget {
  const CombinedGamesScreen({super.key});

  @override
  ConsumerState<CombinedGamesScreen> createState() =>
      _CombinedGamesScreenState();
}

class _CombinedGamesScreenState extends ConsumerState<CombinedGamesScreen>
    with ScrollToTopListenerMixin, AutomaticKeepAliveClientMixin {
  final ItemScrollController _scrollController = ItemScrollController();
  final ItemPositionsListener _positionsListener =
      ItemPositionsListener.create();

  /// A round created after the schedule was read has no name or start time
  /// yet. Re-read the schedule for it, but not on every rebuild.
  static const Duration _scheduleRefreshInterval = Duration(seconds: 20);
  DateTime? _scheduleRefreshedAt;

  /// The reader's place in every category while a search's hits stand in
  /// for them, handed back as the search ends.
  final SearchListResume _resume = SearchListResume();

  /// The query whose hits are on screen, to tell new hits from a rebuild.
  String? _hitsQuery;

  @override
  bool get wantKeepAlive => true;

  @override
  void onScrollToTopRequested() {
    if (!_scrollController.isAttached) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scrollController.jumpTo(index: 0);
      return;
    }
    // On the tabs' spring, as every other list's way back to its top.
    final spring = SpringCurve.of(PageSpring.motion);
    _scrollController.scrollTo(
      index: 0,
      duration: spring.duration,
      curve: spring,
    );
  }

  /// Where the list built now starts, and each query's hits read from their
  /// top (the list is kept while the reader types, filtered in place).
  ListResumePoint? _startFor(CombinedGamesPresentation presentation) {
    final start = _resume.resolve(
      searching: presentation.isSearchMode,
      positions: _positionsListener,
    );
    if (start != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _resume.consumed());
    }
    final query = presentation.isSearchMode ? presentation.searchQuery : null;
    final newHits = query != null && _hitsQuery != null && query != _hitsQuery;
    _hitsQuery = query;
    if (newHits) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.isAttached) return;
        if (ListResumePoint.capture(_positionsListener) != null) {
          _scrollController.jumpTo(index: 0);
        }
      });
    }
    return start;
  }

  void _refreshScheduleIfStale() {
    final now = DateTime.now();
    final last = _scheduleRefreshedAt;
    if (last != null && now.difference(last) < _scheduleRefreshInterval) {
      return;
    }
    _scheduleRefreshedAt = now;
    final tourIds = ref.read(combinedCategoriesProvider).tourIds;
    ref.invalidate(combinedRoundsProvider(combinedRoundsKey(tourIds)));
  }

  Future<void> _handleRefresh() async {
    HapticFeedbackService.medium();
    FocusScope.of(context).unfocus();
    final tourIds = ref.read(combinedCategoriesProvider).tourIds;
    _scheduleRefreshedAt = DateTime.now();
    ref.invalidate(combinedRoundsProvider(combinedRoundsKey(tourIds)));
    try {
      await Future.wait<void>([
        ref.read(tourDetailScreenProvider.notifier).refreshTourDetails(),
        for (final tourId in tourIds)
          ref.read(gamesTourProvider(tourId).notifier).refreshGames(),
        refreshEventGamesLiveIds(ref),
      ]);
    } catch (_) {
      // Boards already on screen stay; the next poll repairs the rest.
    }
  }

  /// A board is pinned into its own category, so the pin is the same one the
  /// single-category view shows.
  Future<void> _togglePin(GamesTourModel game) async {
    await ref
        .read(gamesPinprovider(game.tourId).notifier)
        .togglePin(gameId: game.gameId, sourceTourId: game.tourId);
    if (!mounted) return;
    final eventId = ref.read(selectedBroadcastModelProvider)?.id;
    if (eventId != null && eventId.isNotEmpty) {
      ref.read(eventPinRefreshProvider(eventId).notifier).state++;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final presentation = ref.watch(combinedGamesPresentationProvider);
    final viewMode = ref.watch(gamesListViewModeProvider);

    ref.listen<bool>(
      combinedRoundSectionsProvider.select(
        (value) => value.hasUnscheduledRounds,
      ),
      (_, hasUnscheduledRounds) {
        if (hasUnscheduledRounds) _refreshScheduleIfStale();
      },
    );

    if (presentation.isLoading) return const TourLoadingWidget();
    final startAt = _startFor(presentation);

    if (presentation.layout.itemCount == 0) {
      final before = presentation.isSearchMode || presentation.error != null
          ? null
          : ref.watch(eventBeforeStartProvider);
      return RefreshIndicator(
        onRefresh: _handleRefresh,
        color: context.colors.textPrimaryMuted,
        backgroundColor: context.colors.surfaceRecessed,
        displacement: 60.h,
        strokeWidth: 3.w,
        child: before != null && before.wholeEvent
            ? EventBeforeStartView(event: before, listsPairings: false)
            : SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: _emptyState(context, presentation),
              ),
      );
    }

    final isSearchMode = presentation.isSearchMode;
    return RefreshIndicator(
      onRefresh: _handleRefresh,
      color: context.colors.textPrimaryMuted,
      backgroundColor: context.colors.surfaceRecessed,
      displacement: 60.h,
      strokeWidth: 3.w,
      // No flames over several sections, but an event all the same: its cards
      // show the ratings of an event.
      child: EventPlayerMarks(
        onFire: const {},
        unbeaten: const {},
        pool: 'standard',
        child: GamesListView(
          // The hits and every category are two lists: the hits start at their
          // top, every category comes back where the reader left it.
          key: ValueKey('combined_games_${viewMode.name}_search_$isSearchMode'),
          startAt: startAt,
          gamesByRound: presentation.gamesByRound,
          gamesData: GamesScreenModel(
            gamesTourModels: presentation.layout.orderedGames,
            pinnedGamedIs: presentation.pinnedGameIds,
            isSearchMode: isSearchMode,
            searchQuery: isSearchMode ? presentation.searchQuery : null,
          ),
          gamesListViewMode: viewMode,
          itemScrollController: _scrollController,
          itemPositionsListener: _positionsListener,
          isSearchMode: isSearchMode,
          layout: presentation.layout,
          onPinToggle: _togglePin,
          // The board screen pages through the combined list, in this order,
          // instead of reloading one category's games.
          navigationListPolicy: BoardNavigationListPolicy.preserve,
          roundHeaderBuilder: (context, entry, isExpanded, onToggle) {
            // One heading per round; each category's label sits under it.
            return GamesSectionHeader(
              title: presentation.cardTitles[entry.round.id] ?? entry.round.name,
              detail: TimeUtils.roundStart(entry.round.startsAt),
              trailing: [
                if (entry.round.roundStatus == RoundStatus.live) const LiveTag(),
              ],
              isExpanded: isExpanded,
              onToggle: onToggle,
            );
          },
        ),
      ),
    );
  }

  Widget _emptyState(
    BuildContext context,
    CombinedGamesPresentation presentation,
  ) {
    if (presentation.isSearchMode) {
      return EventGamesNoMatches(query: presentation.searchQuery);
    }
    final error = presentation.error;
    if (error != null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(24.sp, 40.h, 24.sp, 0),
        child: Text(
          userFacingError(error),
          style: AppTypography.textMdRegular.copyWith(
            color: context.colors.textPrimary,
          ),
          textAlign: TextAlign.center,
        ),
      );
    }
    return const NoGamesPlaceholder();
  }
}
