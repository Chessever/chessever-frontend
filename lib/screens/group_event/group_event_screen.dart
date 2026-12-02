import 'dart:async';
import 'dart:math';
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/event_favorite_players_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/group_event/widget/search_results_widget.dart';
import 'package:chessever2/screens/group_event/widget/all_events_tab_widget.dart';
import 'package:chessever2/screens/group_event/widget/events_load_error_state.dart';
import 'package:chessever2/screens/group_event/widget/upcoming_events_empty_state.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever2/screens/home/home_screen_provider.dart';
import 'package:chessever2/screens/home/start_screen.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever2/screens/group_event/providers/home_live_first_provider.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/providers/sorting_all_event_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup.dart';
import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/home_top_bar.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:chessever2/widgets/stable_height_slot.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:chessever2/widgets/live_first_capsule.dart';
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';

/// The Events section's lists: Past | Current | Upcoming
/// ([eventsHomeCategories]), plus [search] while a query is active. The
/// personalised feed is not an Events list; it lives in For You > Today.
enum GroupEventCategory { past, current, upcoming, search }

/// The Events segments shown when no search is active, in display order.
const eventsHomeCategories = <GroupEventCategory>[
  GroupEventCategory.past,
  GroupEventCategory.current,
  GroupEventCategory.upcoming,
];

/// The segments the Events switcher renders. Search is appended (never
/// inserted) so the home segments keep their page index while a query runs.
List<GroupEventCategory> visibleEventCategories({
  required bool hasActiveSearch,
}) => hasActiveSearch
    ? const [...eventsHomeCategories, GroupEventCategory.search]
    : eventsHomeCategories;

/// Provider for the current search query used in search tab
final searchTabQueryProvider = StateProvider<String>((ref) => '');

final _mappedName = {
  GroupEventCategory.past: 'Past',
  GroupEventCategory.current: 'Current',
  GroupEventCategory.upcoming: 'Upcoming',
  GroupEventCategory.search: 'Search',
};

/// The list Events opens on unless a Premium viewer picked another (hold a
/// segment, or hold the dock's Events slot while on it). Search is a
/// transient segment, never a start page.
const GroupEventCategory kDefaultEventsCategory = GroupEventCategory.current;

const String defaultEventsCategoryPrefsKey = 'default_events_tab_v1';

GroupEventCategory readDefaultEventsCategory() {
  final name = SharedPreferencesService.instance.prefsOrNull?.getString(
    defaultEventsCategoryPrefsKey,
  );
  if (name == null) return kDefaultEventsCategory;
  for (final category in eventsHomeCategories) {
    if (category.name == name) return category;
  }
  return kDefaultEventsCategory;
}

Future<void> writeDefaultEventsCategory(GroupEventCategory category) async {
  assert(eventsHomeCategories.contains(category));
  final prefs =
      SharedPreferencesService.instance.prefsOrNull ??
      await SharedPreferencesService.instance.ensureInitialized();
  await prefs?.setString(defaultEventsCategoryPrefsKey, category.name);
}

/// The Events segment label, shared with the start-screen confirmation.
String groupEventCategoryLabel(GroupEventCategory category) =>
    _mappedName[category]!;

final selectedGroupCategoryProvider = StateProvider<GroupEventCategory>(
  (ref) => readDefaultEventsCategory(),
);

final groupEventSearchTabControllerProvider =
    Provider<GroupEventSearchTabController>(GroupEventSearchTabController.new);

class GroupEventSearchTabController {
  GroupEventSearchTabController(this._ref);

  final Ref _ref;
  GroupEventCategory _categoryBeforeSearch = readDefaultEventsCategory();

  /// The list Events returns to when the search ends: the one the viewer was
  /// on before it began.
  GroupEventCategory get categoryBeforeSearch => _categoryBeforeSearch;

  void showSearch() {
    final currentCategory = _ref.read(selectedGroupCategoryProvider);
    if (currentCategory != GroupEventCategory.search) {
      _categoryBeforeSearch = currentCategory;
    }
    _ref.read(selectedGroupCategoryProvider.notifier).state =
        GroupEventCategory.search;
  }

  void restorePreviousTab() {
    if (_ref.read(selectedGroupCategoryProvider) != GroupEventCategory.search) {
      return;
    }
    _ref.read(selectedGroupCategoryProvider.notifier).state =
        _categoryBeforeSearch;
  }
}

/// Opens the Events lists: the dock's Events section ([openHomeSection]),
/// never a second copy of it over the home shell. Discovery's Events tile,
/// Search's Coming up section and anything else that used to push the page
/// come through here.
///
/// Only with no home shell under [context]'s navigator (a page reached with
/// no Home under it, a page pumped alone in a test) is the page pushed, with
/// its back ([eventsScreenRoute]).
Future<void> openEventsScreen(
  BuildContext context, {
  String navigationType = 'link',
}) {
  HapticFeedbackService.navigation();
  if (openHomeSection(
    context,
    BottomNavBarItem.tournaments,
    navigationType: navigationType,
  )) {
    return Future<void>.value();
  }
  return Navigator.of(context).push(eventsScreenRoute());
}

/// The pushed Events page's route, for a caller with no home shell to hand
/// it to ([openEventsScreen]). Named as the `/group_event_screen` route is,
/// so the store-update reminder treats it the same way.
///
/// The page is its own Scaffold (its floating buttons and snacks need one
/// of their own), so the route holds it bare.
Route<void> eventsScreenRoute() => MaterialPageRoute<void>(
  settings: const RouteSettings(name: eventsScreenRouteName),
  builder: (_) => const GroupEventScreen(),
);

/// The pushed Events page's route name (`main.dart`'s named route too).
const String eventsScreenRouteName = '/group_event_screen';

/// Builds the body of one Events list around the scroll controller the screen
/// owns for it (re-tapping the nav item scrolls that controller to the top).
typedef GroupEventPageBuilder =
    Widget Function(
      BuildContext context,
      GroupEventCategory category,
      ScrollController scrollController,
    );

/// The Events lists: Current, Upcoming and Past, and their search.
///
/// Two ways in. As the dock's Events section ([root]) it wears the bar every
/// root wears ([HomeTopBarFrame], its title and Filters on the centre line,
/// no way back), folding on the home shell's chrome so the dock leaves and
/// comes back with it; its floating buttons ride over the dock as Home's
/// do; a second tap on the dock's slot takes the open list to its top; and
/// holding a segment makes it the start screen. Pushed (the default: the
/// `/group_event_screen` route, and [openEventsScreen] with no home shell
/// under it) it has its back, its own chrome and no dock.
///
/// The search is the page's full-page search ([SearchModeHost]), as on an
/// event's page: the Search button in the thumb's reach opens it, its glass
/// becoming the field in the bar's place, Filters riding along. While it
/// holds words its hits ([SearchResultsWidget]) stand in for the lists;
/// Cancel, back, or the keyboard put away with nothing typed bring the
/// lists back as they were left.
class GroupEventScreen extends HookConsumerWidget {
  const GroupEventScreen({super.key, this.root = false, this.pageBuilder});

  /// The dock's Events section in the home shell.
  final bool root;

  /// Replaces the list bodies, so widget tests can drive the screen (its top
  /// bar above all) without the network- and database-backed lists. Null in
  /// the app.
  @visibleForTesting
  final GroupEventPageBuilder? pageBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The page's search: the host below owns whether it is open, the field,
    // its focus and the query; the page hears the settled query.
    final search = useMemoized(SearchModeController.new);
    useEffect(() => search.dispose, [search]);
    final selectedTourEvent = ref.watch(selectedGroupCategoryProvider);
    final searchQuery = ref.watch(searchTabQueryProvider);
    final appliedFilterState = ref.watch(eventAppliedFilterProvider);

    int activeFilterCount(FilterPopupState state) {
      return state.formatsAndStates.length +
          (state.hasEloFilter ? 1 : 0) +
          (state.eco.isAll ? 0 : 1);
    }

    final filterBadgeCount = activeFilterCount(appliedFilterState);

    // The segments are the lists alone: the search's hits stand in for them
    // while it is open, under the search header that takes their place.
    const visibleCategories = eventsHomeCategories;
    // A selection no segment shows (the older Search segment) opens Current
    // instead of whatever page the index clamp would land on.
    final activeCategory = visibleCategories.contains(selectedTourEvent)
        ? selectedTourEvent
        : GroupEventCategory.current;

    final pageController = usePageController(
      initialPage: visibleCategories.indexOf(activeCategory),
    );
    final pastScrollController = useScrollController();
    final currentScrollController = useScrollController();
    final upcomingScrollController = useScrollController();
    final searchScrollController = useScrollController();
    // Category changes still moving the pages: the pages passed on the way
    // pick no category. A count, as a category tapped mid-flight turns the
    // spring toward it and the guard holds until the last one lands.
    final pagingFlights = useRef(0);
    final ownChrome = useScrollChromeController();
    // As the dock's section the bar folds on the home shell's chrome, the
    // one the dock rides: they leave and come back together. Pushed (or
    // pumped alone), the page folds its own. The search host shows it as the
    // search opens and closes, and holds it while the field has the
    // keyboard.
    final shellChrome = root ? ScrollChromeScope.maybeOf(context) : null;
    final chrome = shellChrome ?? ownChrome;
    final ownsChrome = shellChrome == null;

    // A new segment opens with its bar in view.
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) chrome.show();
      });
      return null;
    }, [activeCategory]);

    ScrollController scrollControllerFor(GroupEventCategory category) {
      return switch (category) {
        GroupEventCategory.past => pastScrollController,
        GroupEventCategory.upcoming => upcomingScrollController,
        GroupEventCategory.search => searchScrollController,
        GroupEventCategory.current => currentScrollController,
      };
    }

    useEffect(() {
      final newIndex = visibleCategories.indexOf(activeCategory);
      if (newIndex >= 0 &&
          pageController.hasClients &&
          pageController.page?.round() != newIndex) {
        pagingFlights.value++;
        PageSpring.to(
          pageController,
          newIndex,
          context: context,
        ).then((_) => pagingFlights.value--);
      }
      return null;
    }, [activeCategory, visibleCategories]);

    ref.listen<GroupEventCategory>(selectedGroupCategoryProvider, (
      previous,
      next,
    ) {
      if (previous == null || next == GroupEventCategory.search) return;

      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          FocusScope.of(context).unfocus();
          // ignore: unused_result
          ref.refresh(groupEventScreenProvider);
        }
      });
    });

    // Live first just came on over Current: bring its top, now the live
    // events, into view. From another segment Current opens fresh.
    void showCurrentTop() {
      if (activeCategory != GroupEventCategory.current ||
          !currentScrollController.hasClients) {
        return;
      }
      currentScrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }

    // The dock's Events slot tapped again (or Events opened while it is
    // the section in view): the open list goes back to its top on a
    // spring, with its bars.
    ref.listen<BottomNavBarReTapRequest>(bottomNavBarReTapRequestProvider, (
      previous,
      next,
    ) {
      if (!root || next.item != BottomNavBarItem.tournaments) return;
      if (previous != null && previous.sequence == next.sequence) return;
      chrome.show();
      final list = _showsSearchHits(search, searchQuery)
          ? searchScrollController
          : scrollControllerFor(activeCategory);
      if (list.hasClients) {
        unawaited(list.springToOffset(0, context: context));
      }
    });

    // Past pages in as its end comes near: on a scroll, and on a change of
    // the list's size or its viewport (a page landing, a spinner going, the
    // bars folding), so a list that stops short of the screen asks for the
    // next page without waiting for a scroll that cannot come.
    void onScroll() {
      if (!context.mounted ||
          activeCategory != GroupEventCategory.past ||
          !pastScrollController.hasClients) {
        return;
      }
      final position = pastScrollController.position;
      if (!position.hasContentDimensions) return;
      if (position.maxScrollExtent - position.pixels <= 200) {
        ref.read(groupEventScreenProvider.notifier).loadMorePast();
      }
    }

    useEffect(() {
      pastScrollController.addListener(onScroll);
      return () => pastScrollController.removeListener(onScroll);
    }, [pastScrollController, activeCategory]);

    // The segments share the top bar's gutter.
    final horizontalPadding = HomeTopBarMetrics.horizontalPadding;

    // Live first floats over the search button while an event is in play,
    // while its count is not known yet, or while it is on; the lists' ends
    // clear both then.
    final liveFirstShown = showsHomeLiveFirst(
      liveCount: ref.watch(eventsLiveEventCountProvider),
      on: ref.watch(homeEventsLiveFirstProvider),
    );

    void openFilters() {
      ref.read(filterPopupProvider.notifier).setState(appliedFilterState);
      showAlertModal<void>(
        context: context,
        horizontalPadding: 0,
        child: FilterPopup(
          onApplyFilters: (filterState) {
            ref.read(eventAppliedFilterProvider.notifier).state = filterState;
            ref.invalidate(forYouEventsProvider);
          },
          onResetFilters: () {
            ref.read(eventAppliedFilterProvider.notifier).state =
                defaultFilterPopupState;
            ref.invalidate(forYouEventsProvider);
          },
        ),
      );
    }

    // The search's hits are this page's own: a search opens empty, whatever
    // an earlier visit left in the shared query, and closing it hands the
    // lists back.
    void resetSearchQuery() {
      searchAnimatedEventIds.clear();
      ref.read(searchTabQueryProvider.notifier).state = '';
    }

    void onSearchQuery(String query) {
      searchAnimatedEventIds.clear();
      ref.read(searchTabQueryProvider.notifier).state = query;
    }

    // The bar: the page's name on the roots' centre line, its way back when
    // pushed, and Filters on the far gutter, reachable without opening the
    // search. The search header carries the same Filters at the same spot
    // ([SearchModeShared]), so the glyph holds still through the morph.
    final header = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _EventsBar(
          root: root,
          child: HomeTopBarTitleRow(
            // The dock's section has no way back; the dock holds Profile,
            // so no avatar either.
            leading: root
                ? null
                : const PageBackButton(key: ValueKey('events_back')),
            title: const HomeTopBarTitle('Events'),
            trailing: [
              SearchModeShared(
                id: SearchModeFilterButton,
                child: SearchModeFilterButton.bare(
                  key: e2eKey(E2eIds.eventsFilterButton),
                  count: filterBadgeCount,
                  onTap: openFilters,
                ),
              ),
            ],
          ),
        ),
        // As a root the page starts under the band, and the segments open
        // it on the roots' one lead-in, where every root's first content
        // starts.
        SizedBox(
          key: root ? const ValueKey(kEventsRootPageTopKey) : null,
          height: root ? HomeTopBarMetrics.contentGap : 16.h,
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: _SegmentedSwitcher(
            root: root,
            selectedTourEvent: activeCategory,
            visibleCategories: visibleCategories,
            onSelectedChanged: (index) {
              final newCategory = visibleCategories[index];
              // The segment in view tapped again: its list to the top.
              if (newCategory == activeCategory) {
                final controller = scrollControllerFor(newCategory);
                if (controller.hasClients) {
                  controller.animateTo(
                    0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                  );
                }
                return;
              }
              ref.read(selectedGroupCategoryProvider.notifier).state =
                  newCategory;
            },
          ),
        ),
        SizedBox(height: 12.h),
      ],
    );

    // The search row on the bar's centre line, so the field lands where the
    // title row stood and the shared Filters glyph holds its height.
    final searchHeader = Padding(
      padding: EdgeInsets.only(top: _searchRowTop(context)),
      child: SearchModeHeader(
        hintText: 'Search',
        rotatingHints: const ['player', 'tournament', 'FIDE country'],
        textFieldKey: e2eKey(E2eIds.eventsSearchField),
        closeKey: const ValueKey(kEventsSearchCloseKey),
        trailing: [
          SearchModeShared(
            id: SearchModeFilterButton,
            child: SearchModeFilterButton(
              key: const ValueKey('events_search_filters'),
              count: filterBadgeCount,
              onTap: openFilters,
            ),
          ),
        ],
      ),
    );

    final lists = NotificationListener<ScrollMetricsNotification>(
      // The list in a page, one scrollable below the pager: Past asks for
      // its next page when its end comes into reach without a scroll.
      onNotification: (notification) {
        if (notification.depth == 1 &&
            notification.metrics.axis == Axis.vertical) {
          onScroll();
        }
        return false;
      },
      child: StableHeightSlot(
        child: PageView.builder(
          controller: pageController,
          // A search belongs to the list it opened on.
          physics: search.pagePhysics(),
          itemCount: visibleCategories.length,
          onPageChanged: (index) {
            if (pagingFlights.value == 0 && index < visibleCategories.length) {
              final newCategory = visibleCategories[index];
              ref.read(selectedGroupCategoryProvider.notifier).state =
                  newCategory;
            }
          },
          itemBuilder: (context, index) {
            if (index >= visibleCategories.length) {
              return const SizedBox.shrink();
            }
            final currentCategory = visibleCategories[index];
            final isPast = currentCategory == GroupEventCategory.past;
            final isUpcoming = currentCategory == GroupEventCategory.upcoming;
            final scrollController = scrollControllerFor(currentCategory);

            // Only load data for the currently selected tab. Heavy
            // tabs keep their provider caches, not their widget trees.
            if (currentCategory != activeCategory) {
              return const SizedBox.shrink();
            }

            final buildPage = pageBuilder;
            if (buildPage != null) {
              return buildPage(context, currentCategory, scrollController);
            }

            return ref
                .watch(groupEventScreenProvider)
                .when(
                  data: (filteredEvents) {
                    final isLoadingMore =
                        isPast &&
                        ref
                            .read(groupEventScreenProvider.notifier)
                            .isFetchingMore;

                    // Get favorites from unified favorites system (Supabase + local cache)
                    final favoritesAsync = ref.watch(favoriteEventsProvider);
                    final favoriteEvents = favoritesAsync.valueOrNull ?? [];

                    // Extract event IDs from favorites
                    final allFavorites = favoriteEvents
                        .map((e) => e.eventId)
                        .where((id) => id.isNotEmpty)
                        .toList();

                    // Build timestamp map for sorting within groups
                    final favoriteTimestamps = <String, DateTime>{};
                    for (final fav in favoriteEvents) {
                      favoriteTimestamps[fav.eventId] = fav.createdAt;
                    }

                    // Get cached favorite player data (populated by event cards as they render)
                    final cachedEventFavoritePlayers = ref.watch(
                      eventFavoritePlayersCacheProvider,
                    );

                    // Past keeps its date order; Upcoming keeps its
                    // soonest-first order with starred events pinned
                    // on top; Current ranks favourites and hearts.
                    final List<GroupEventCardModel> finalEvents;
                    if (isPast) {
                      finalEvents = filteredEvents;
                    } else if (isUpcoming) {
                      finalEvents = sortUpcomingEvents(
                        filteredEvents,
                        starredIds: allFavorites.toSet(),
                      );
                    } else {
                      // Live first is laid over the ranking here
                      // too: re-ranking the favourites would undo
                      // the order the list arrives in.
                      final liveFirst = ref.watch(homeEventsLiveFirstProvider);
                      finalEvents = currentEventsDisplayOrder(
                        events: filteredEvents,
                        sorter: ref.read(tournamentSortingServiceProvider),
                        favorites: allFavorites,
                        eventFavoritePlayersMap: cachedEventFavoritePlayers,
                        favoriteTimestamps: favoriteTimestamps,
                        liveFirst: liveFirst,
                        liveIds: liveFirst
                            ? homeLiveEventIds(
                                strict: ref
                                    .watch(liveGroupBroadcastIdsProvider)
                                    .valueOrNull,
                                mirror: ref.watch(liveBroadcastIdsProvider),
                              )
                            : const <String>{},
                      );
                    }
                    return RefreshIndicator(
                      onRefresh: ref
                          .read(homeScreenProvider)
                          .onEventsPullRefresh,
                      color: context.colors.textSecondary,
                      backgroundColor: context.colors.surface,
                      displacement: 60.h,
                      strokeWidth: 3.w,
                      child: isUpcoming && finalEvents.isEmpty
                          ? UpcomingEventsEmptyState(
                              filtersActive: filterBadgeCount > 0,
                              onResetFilters: () {
                                HapticFeedbackService.buttonPress();
                                ref
                                        .read(
                                          eventAppliedFilterProvider.notifier,
                                        )
                                        .state =
                                    defaultFilterPopupState;
                                ref.invalidate(forYouEventsProvider);
                              },
                              scrollController: scrollController,
                            )
                          : AllEventsTabWidget(
                              filteredEvents: finalEvents,
                              onSelect: (tourEventCardModel) => ref
                                  .read(groupEventScreenProvider.notifier)
                                  .onSelectTournament(
                                    context: context,
                                    id: tourEventCardModel.id,
                                  ),
                              isLoadingMore: isLoadingMore,
                              paged: isPast,
                              scrollController: scrollController,
                              clearsFloatingButtons: true,
                              regularButtonsAbove: liveFirstShown ? 1 : 0,
                            ),
                    );
                  },
                  loading: () => SkeletonWidget(
                    child: AllEventsTabWidget(
                      onSelect: (_) {},
                      filteredEvents: List.generate(
                        10,
                        (index) => GroupEventCardModel(
                          id: 'tour_001',
                          title: 'World Chess Championship 2025',
                          dates: 'Mar 15 - 25,2025',
                          timeUntilStart: 'Starts in 8 months',
                          tourEventCategory:
                              TourEventCategory.values[Random().nextInt(
                                TourEventCategory.values.length,
                              )],
                          maxAvgElo: 0,
                          timeControl: 'Standard',
                          endDate: null,
                          startDate: null,
                        ),
                      ),
                    ),
                  ),
                  // A failed load (nothing cached to fall back on)
                  // says so and offers Retry on every tab; only a
                  // successful empty load shows an empty state.
                  error: (error, stackTrace) => RefreshIndicator(
                    onRefresh: ref.read(homeScreenProvider).onEventsPullRefresh,
                    color: context.colors.textSecondary,
                    backgroundColor: context.colors.surface,
                    displacement: 60.h,
                    strokeWidth: 3.w,
                    child: EventsLoadErrorState(
                      key: ValueKey(
                        'events_load_error_${currentCategory.name}',
                      ),
                      error: error,
                      fallbackMessage: isUpcoming
                          ? "Couldn't load upcoming events."
                          : "Couldn't load these events.",
                      scrollController: scrollController,
                      onRetry: () {
                        HapticFeedbackService.buttonPress();
                        unawaited(
                          ref
                              .read(groupEventScreenProvider.notifier)
                              .loadTours(),
                        );
                      },
                    ),
                  ),
                );
          },
        ),
      ),
    );

    // The page's floating buttons in the thumb's reach (Trello #1420), in
    // the slot every page's use ([SlidingFabs] over an [InkFabStack]), on
    // the window's insets: the search at the foot, Live first above it.
    // They step away with the bar as the list scrolls; searching, the
    // search button's glass becomes the field and Live first steps back.
    // A snack raised here lands above them rather than over them (as the
    // dock's section, through a messenger of its own: see the end of this
    // build).
    final Widget fabs = SlidingFabs(
      controller: chrome,
      child: InkFabStack(
        children: [
          if (liveFirstShown)
            EventsLiveFirstFab(
              key: const ValueKey(kHomeLiveFirstButtonKey),
              onTurnedOn: showCurrentTop,
            ),
          SearchInkFab(
            key: e2eKey(E2eIds.eventsSearchButton),
            label: 'Search events',
          ),
        ],
      ),
    );
    final page = Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: context.colors.background,
      // As the dock's section the shell hands this Scaffold the dock's slot
      // as bottom padding beyond the home indicator's: lifted by that
      // share, the buttons stand where Home's stand over the dock, and leave
      // and come back with the dock.
      floatingActionButton: root
          ? Padding(
              padding: EdgeInsets.only(
                bottom: max(
                  0.0,
                  MediaQuery.paddingOf(context).bottom -
                      MediaQuery.viewPaddingOf(context).bottom,
                ),
              ),
              child: fabs,
            )
          : fabs,
      body: Material(
        key: e2eKey(E2eIds.eventsRoot),
        color: context.colors.background,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.contentMaxWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                // The status bar's inset stays put; the bar under it scrolls
                // away with the list and back (X-style), the title row and
                // the segments together. Searching, the search header takes
                // their place.
                SizedBox(height: MediaQuery.viewPaddingOf(context).top),
                CollapsingChrome(
                  controller: chrome,
                  child: SearchModeHeaderSlot(
                    header: header,
                    search: searchHeader,
                  ),
                ),
                Expanded(
                  child: _OwnChromeRegion(
                    controller: chrome,
                    owned: ownsChrome,
                    child: ListenableBuilder(
                      listenable: search,
                      builder: (context, _) {
                        final hits = _showsSearchHits(search, searchQuery);
                        final buildPage = pageBuilder;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            // Kept, not rebuilt: closing the search brings
                            // the list back where the reader left it.
                            Offstage(
                              offstage: hits,
                              child: TickerMode(enabled: !hits, child: lists),
                            ),
                            if (hits)
                              Material(
                                color: context.colors.background,
                                child: buildPage != null
                                    ? buildPage(
                                        context,
                                        GroupEventCategory.search,
                                        searchScrollController,
                                      )
                                    : SearchResultsWidget(
                                        scrollController:
                                            searchScrollController,
                                        searchQuery: searchQuery,
                                      ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // As the dock's section this Scaffold stands inside the shell's, and a
    // messenger shows snacks only on the outermost Scaffold of a nested set:
    // the shell's, whose button slot is empty on Events, so a snack would
    // land on the dock, right over Live first. With a messenger of its own
    // the page's snacks stay on this Scaffold, above Live first, as on the
    // pushed page.
    return SearchModeHost(
      controller: search,
      chrome: chrome,
      onOpen: resetSearchQuery,
      onQuery: onSearchQuery,
      onClose: resetSearchQuery,
      child: root ? ScaffoldMessenger(child: page) : page,
    );
  }
}

/// The page's search hits stand in for its lists: the search is open and
/// holds a settled query.
bool _showsSearchHits(SearchModeController search, String query) =>
    search.isSearching && query.isNotEmpty;

/// The key of Cancel in the Events search row.
const String kEventsSearchCloseKey = 'events_search_close';

/// Above the search row: its centre on the bar's, where the title row's is
/// ([HomeTopBarMetrics.topGap], then the row centred on
/// [HomeTopBarMetrics.rowExtent]). The search row stands as tall as the
/// field, and at least [SearchHeaderMetrics.rowHeight].
double _searchRowTop(BuildContext context) {
  final searchRow = max(
    SearchHeaderMetrics.rowHeight,
    HomeTopBarMetrics.fieldExtent(context),
  );
  return max(
    0.0,
    HomeTopBarMetrics.topGap +
        (HomeTopBarMetrics.rowExtent(context) - searchRow) / 2,
  );
}

/// The key of the line the dock's Events page starts on, under the bar.
const String kEventsRootPageTopKey = 'events_root_page_top';

/// The Events bar: the title row on the row every root shares. As the
/// dock's section it is the root's band ([HomeTopBarFrame]: the row as tall
/// as every root's, the gap under it), its status bar strip left outside the
/// part that folds; pushed, the older form, the row as tall as its content.
class _EventsBar extends StatelessWidget {
  const _EventsBar({required this.root, required this.child});

  final bool root;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!root) return HomeTopBarFrame(statusBar: false, child: child);
    return MediaQuery.removeViewPadding(
      context: context,
      removeTop: true,
      child: HomeTopBarFrame(child: child),
    );
  }
}

/// The lists' scroll region when the page folds its own bar. The dock's
/// section needs none: the shell's region already holds the whole page,
/// and a second one would move the bars twice for every scroll.
class _OwnChromeRegion extends StatelessWidget {
  const _OwnChromeRegion({
    required this.controller,
    required this.owned,
    required this.child,
  });

  final ScrollChromeController controller;
  final bool owned;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      owned ? ScrollChromeRegion(controller: controller, child: child) : child;
}

class _SegmentedSwitcher extends ConsumerWidget {
  const _SegmentedSwitcher({
    required this.root,
    required this.selectedTourEvent,
    required this.visibleCategories,
    required this.onSelectedChanged,
  });

  /// The dock's section: holding a segment makes it the start screen.
  final bool root;
  final GroupEventCategory selectedTourEvent;
  final List<GroupEventCategory> visibleCategories;
  final ValueChanged<int> onSelectedChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = [
      for (final category in visibleCategories) _mappedName[category]!,
    ];
    final optionLabels = [
      for (final label in options)
        // Above the default size a label scales down rather than wrap
        // into a second line the strip would clip.
        if (context.textGrowth > 1)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1, softWrap: false),
          )
        else
          Text(label),
    ];

    return SegmentedSwitcher(
      dotScope: 'events.tab',
      height: context.textExtent(40.h),
      backgroundColor: context.colors.popup,
      selectedBackgroundColor: context.colors.popup,
      options: options,
      optionLabels: optionLabels,
      currentSelection: visibleCategories
          .indexOf(selectedTourEvent)
          .clamp(0, visibleCategories.length - 1),
      onSelectionChanged: onSelectedChanged,
      notifyOnReselect: true,
      // As the dock's section a held segment makes it the start screen, as
      // the Events tab's did before 38.18. Search is a transient segment
      // and never a start page.
      longPressFor: root
          ? (index) {
              final category = visibleCategories[index];
              if (category == GroupEventCategory.search) return null;
              return () => unawaited(
                makeStartScreenDefault(
                  context,
                  ref,
                  section: BottomNavBarItem.tournaments,
                  page: eventsStartPage(category),
                ),
              );
            }
          : null,
      longPressHint: root
          ? (index) => startScreenHint(
              BottomNavBarItem.tournaments,
              eventsStartPage(visibleCategories[index]),
            )
          : null,
    );
  }
}

/// The key of the Events lists' Live first button.
const String kHomeLiveFirstButtonKey = 'events_live_first_button';

/// Live first on the Events lists (Trello #1420), the live mark on a glass
/// disc ([LiveFirstCapsule]) floating where the thumb rests. Its tooltip and
/// what is read aloud count exactly the events a press lifts (Current's
/// events in play under its filters, [eventsLiveEventCountProvider]),
/// leaving the number out until it is known; one tap lists the live events
/// first, from any segment ([pressHomeEventsLiveFirst]). It only reorders
/// ([LiveFirstMode.reorder]): every event stays listed. It is there while an
/// event is in play, while the count is not known, or while it is on
/// ([showsHomeLiveFirst]), so a flag left on can always be turned off. A
/// regular disc over the page's search button, as on an event's Games.
/// [onTurnedOn] runs once it has come on.
class EventsLiveFirstFab extends ConsumerWidget {
  const EventsLiveFirstFab({super.key, this.onTurnedOn});

  final VoidCallback? onTurnedOn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(homeEventsLiveFirstProvider);
    final liveCount = ref.watch(eventsLiveEventCountProvider);
    if (!showsHomeLiveFirst(liveCount: liveCount, on: on)) {
      return const SizedBox.shrink();
    }
    return LiveFirstCapsule(
      subject: 'events',
      size: InkFabSize.regular,
      on: on,
      liveCount: liveCount,
      onTap: () {
        if (pressHomeEventsLiveFirst(context: context, ref: ref)) {
          onTurnedOn?.call();
        }
      },
    );
  }
}
