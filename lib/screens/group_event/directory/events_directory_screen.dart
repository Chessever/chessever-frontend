import 'dart:async';
import 'dart:math';

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/screens/for_you/for_you_screen.dart'
    show ForYouPageTabs;
import 'package:chessever2/screens/group_event/directory/event_directory_card.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_filters.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_open.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_reader.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart'
    show
        GroupEventCategory,
        eventsListLinkRequestProvider,
        kEventsRootPageTopKey,
        kEventsSearchCloseKey,
        selectedGroupCategoryProvider;
import 'package:chessever2/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever2/screens/group_event/providers/home_live_first_provider.dart'
    show homeLiveEventIds;
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever2/screens/home/start_screen.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/games_section_header.dart';
import 'package:chessever2/widgets/home_top_bar.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/foundation.dart' show ValueListenable, setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// The Events section: every event the website's public timeline lists,
/// grouped in one scroll instead of behind scope choices.
///
/// Periods (Past, Current, Upcoming) and the month filter on Past and
/// Upcoming. Under Pinned, every event is in Major Events or Other Events
/// ([eventDirectoryGroups]), each of which folds with everything in it. Inside
/// them Current groups by activity (Live now, Playing later today, Playing
/// tomorrow, Between rounds), Past and Upcoming by month, in collapsible
/// sections.
///
/// With [root] true it is the dock's Events section in the home shell. With
/// [root] false it has its own back button and scroll chrome, and it is what
/// Discovery's Events tile opens.
class EventsDirectoryScreen extends HookConsumerWidget {
  const EventsDirectoryScreen({super.key, this.root = true});

  /// The dock's Events section in the home shell.
  final bool root;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final search = useMemoized(SearchModeController.new);
    useEffect(() => search.dispose, [search]);
    final ownChrome = useScrollChromeController();
    final shellChrome = root ? ScrollChromeScope.maybeOf(context) : null;
    final chrome = shellChrome ?? ownChrome;
    final ownsChrome = shellChrome == null;
    final openingCard = useRef<String?>(null);
    final query = useState('');

    final selectedCategory = ref.watch(selectedGroupCategoryProvider);
    final activePeriod = eventPeriodForCategory(selectedCategory);
    final activeCategory = categoryForEventPeriod(activePeriod);
    final pageController = useMemoized(
      () =>
          PageController(initialPage: EventPeriod.values.indexOf(activePeriod)),
    );
    useEffect(
      // The page view it drove is still mounted while this runs.
      () =>
          () => WidgetsBinding.instance.addPostFrameCallback(
            (_) => pageController.dispose(),
          ),
      [pageController],
    );
    final scrollControllers = {
      EventPeriod.past: useScrollController(),
      EventPeriod.current: useScrollController(),
      EventPeriod.upcoming: useScrollController(),
    };
    final searchScrollController = useScrollController();
    final pagingFlights = useRef(0);

    final months = ref.watch(eventsDirectoryMonthsProvider);
    final words = query.value;
    final liveIds = homeLiveEventIds(
      strict: ref.watch(liveGroupBroadcastIdsProvider).valueOrNull,
      mirror: ref.watch(liveBroadcastIdsProvider),
    );
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);

    // A minute clock keeps countdown labels and Current ordering honest while
    // visible without rebuilding the root directory shell or Past/Upcoming.
    final nowNotifier = useMemoized(
      () => ValueNotifier<DateTime>(DateTime.now()),
      const [],
    );
    useEffect(() => nowNotifier.dispose, [nowNotifier]);
    final foreground = TickerMode.valuesOf(context).enabled;
    useEffect(() {
      if (!foreground) return null;
      final timer = Timer.periodic(const Duration(minutes: 1), (_) {
        nowNotifier.value = DateTime.now();
      });
      return timer.cancel;
    }, [foreground, nowNotifier]);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) chrome.show();
      });
      return null;
    }, [activeCategory]);

    ref.listen<BottomNavBarReTapRequest>(bottomNavBarReTapRequestProvider, (
      previous,
      next,
    ) {
      if (!root || next.item != BottomNavBarItem.tournaments) return;
      if (previous != null && previous.sequence == next.sequence) return;
      chrome.show();
      final list = scrollControllers[activePeriod]!;
      if (list.hasClients) {
        unawaited(list.springToOffset(0, context: context));
      }
    });
    ref.listen<int>(eventsListLinkRequestProvider, (_, _) {
      if (!root) return;
      if (search.isSearching) search.close();
    });
    ref.listen<int>(appResumedSignalProvider, (_, _) {
      if (activePeriod != EventPeriod.current) return;
      // Down the list nothing moves; back at the top the minute clock reads
      // it again.
      final list = scrollControllers[EventPeriod.current]!;
      if (list.hasClients && list.offset > _holdOffset) return;
      final selection = eventDirectorySelection(
        period: EventPeriod.current,
        months: months,
        query: '',
      );
      ref.invalidate(eventDirectoryPageProvider(selection));
    });
    ref.listen<GroupEventCategory>(selectedGroupCategoryProvider, (
      previous,
      next,
    ) {
      if (previous == null || next == GroupEventCategory.search) return;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) FocusScope.of(context).unfocus();
      });
    });

    useEffect(() {
      final newIndex = EventPeriod.values.indexOf(activePeriod);
      // Flying past it to another tab is not being there.
      if (pageController.hasClients &&
          (pageController.page?.round() != newIndex ||
              pageController.headsElsewhere(newIndex))) {
        pagingFlights.value++;
        PageSpring.to(
          pageController,
          newIndex,
          context: context,
        ).then((_) => pagingFlights.value--);
      }
      return null;
    }, [activePeriod]);

    void selectPeriod(EventPeriod period) {
      if (period == activePeriod) {
        final list = scrollControllers[period]!;
        if (list.hasClients) {
          list.animateTo(
            0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
          );
        }
        return;
      }
      Telemetry.screenTab(context, 'events_${period.name}', method: 'tap');
      ref.read(selectedGroupCategoryProvider.notifier).state =
          categoryForEventPeriod(period);
    }

    void selectMonth(String? month) {
      Telemetry.log(TelemetryEvents.listFilterChanged, {
        'list': 'events_directory',
        'filter_key': 'month',
        'filter_value': month ?? 'all',
      });
      ref
          .read(eventsDirectoryMonthsProvider.notifier)
          .update((values) => {...values, activePeriod: month});
    }

    void resetSearch() {
      query.value = '';
    }

    Future<void> openCard(EventCardData card) async {
      if (openingCard.value != null) return;
      openingCard.value = '${card.slug}|${card.edition ?? ''}';
      try {
        await openEventDirectoryCard(context, ref, card);
      } finally {
        openingCard.value = null;
      }
    }

    final tabs = ForYouPageTabs(
      dotScope: 'events.tab',
      pageController: pageController,
      selectedIndex: EventPeriod.values.indexOf(activePeriod),
      labels: [for (final period in EventPeriod.values) period.label],
      onSelected: (index) => selectPeriod(EventPeriod.values[index]),
      onHold: root
          ? (index) => unawaited(
              makeStartScreenDefault(
                context,
                ref,
                section: BottomNavBarItem.tournaments,
                page: eventsStartPage(
                  categoryForEventPeriod(EventPeriod.values[index]),
                ),
              ),
            )
          : null,
      holdHint: (index) => startScreenHint(
        BottomNavBarItem.tournaments,
        eventsStartPage(categoryForEventPeriod(EventPeriod.values[index])),
      ),
    );
    final header = MediaQuery.removeViewPadding(
      context: context,
      removeTop: true,
      child: HomeTopBarFrame(
        child: root
            ? tabs
            : Row(
                children: [
                  const PageBackButton(key: ValueKey('events_back')),
                  Expanded(child: tabs),
                ],
              ),
      ),
    );
    final searchHeader = Padding(
      padding: EdgeInsets.only(top: _searchRowTop(context)),
      child: SearchModeHeader(
        hintText: 'Search',
        rotatingHints: const ['event', 'city', 'country'],
        textFieldKey: e2eKey(E2eIds.eventsSearchField),
        closeKey: const ValueKey(kEventsSearchCloseKey),
      ),
    );

    final showMonthButton = activePeriod != EventPeriod.current;
    final monthLabel = eventMonthLabel(months[activePeriod]);
    final monthButton = InkFab(
      key: const ValueKey('events_month_fab'),
      label: months[activePeriod] == null
          ? 'Filter events by month'
          : 'Events in $monthLabel. Change month',
      on: months[activePeriod] != null,
      glyph: (color, size) =>
          Icon(Icons.calendar_month_outlined, size: size, color: color),
      onTap: () async {
        final selected = await showEventMonthPicker(
          context,
          month: months[activePeriod],
          today: today,
          past: activePeriod == EventPeriod.past,
        );
        if (context.mounted && selected != null) {
          selectMonth(selected.isEmpty ? null : selected);
        }
      },
    );

    final Widget fabs = SlidingFabs(
      controller: chrome,
      child: InkFabStack(
        children: [
          if (showMonthButton) monthButton,
          SearchInkFab(
            key: e2eKey(E2eIds.eventsSearchButton),
            label: 'Search events',
          ),
        ],
      ),
    );

    void turnedTo(EventPeriod period) {
      Telemetry.screenTab(context, 'events_${period.name}', method: 'swipe');
      ref.read(selectedGroupCategoryProvider.notifier).state =
          categoryForEventPeriod(period);
    }

    // The pages a tapped tab flies past are no choice. A finger that stops
    // the flight on one of them chose it.
    void cameToRest(int index) {
      final marked = ref.read(selectedGroupCategoryProvider);
      if (marked != GroupEventCategory.search &&
          eventPeriodForCategory(marked) != EventPeriod.values[index]) {
        turnedTo(EventPeriod.values[index]);
      }
    }

    final pages = PageView.builder(
      controller: pageController,
      physics: search.pagePhysics(),
      itemCount: EventPeriod.values.length,
      onPageChanged: (index) {
        if (pagingFlights.value == 0 && index < EventPeriod.values.length) {
          turnedTo(EventPeriod.values[index]);
        }
      },
      itemBuilder: (context, index) {
        final period = EventPeriod.values[index];
        final selection = eventDirectorySelection(
          period: period,
          months: months,
          query: '',
        );
        return TickerMode(
          enabled: period == activePeriod,
          child: _EventDirectoryList(
            key: ValueKey(period),
            period: period,
            selection: selection,
            liveIds: period == EventPeriod.current ? liveIds : const {},
            nowListenable: nowNotifier,
            scrollController: scrollControllers[period]!,
            onOpen: openCard,
            onClearSearch: resetSearch,
          ),
        );
      },
    );
    // The lists stay under a search, so closing it finds them as they were.
    final lists = ListenableBuilder(
      listenable: search,
      builder: (context, _) {
        final searching = search.isSearching && words.isNotEmpty;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: searching,
              child: TickerMode(
                enabled: !searching,
                child: PagesAtRest(
                  controller: pageController,
                  onRest: cameToRest,
                  child: pages,
                ),
              ),
            ),
            if (searching)
              Material(
                color: colors.background,
                child: _EventDirectorySearchList(
                  query: words,
                  nowListenable: nowNotifier,
                  liveIds: liveIds,
                  scrollController: searchScrollController,
                  onOpen: openCard,
                  onClearSearch: resetSearch,
                ),
              ),
          ],
        );
      },
    );

    final page = Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: colors.background,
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
        color: colors.background,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.contentMaxWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                CollapsingChrome(
                  controller: chrome,
                  statusInset: MediaQuery.viewPaddingOf(context).top,
                  // The group headings stay at the top of the list, and must
                  // not end up under the clock.
                  foldsInset: false,
                  child: SearchModeHeaderSlot(
                    header: header,
                    search: searchHeader,
                  ),
                ),
                Expanded(
                  child: _OwnChromeRegion(
                    key: root ? const ValueKey(kEventsRootPageTopKey) : null,
                    controller: chrome,
                    owned: ownsChrome,
                    child: lists,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return SearchModeHost(
      controller: search,
      chrome: chrome,
      onOpen: resetSearch,
      onQuery: (value) {
        query.value = String.fromCharCodes(value.trim().runes.take(100));
      },
      onClose: resetSearch,
      child: root ? ScaffoldMessenger(child: page) : page,
    );
  }
}

class _OwnChromeRegion extends StatelessWidget {
  const _OwnChromeRegion({
    super.key,
    required this.controller,
    required this.owned,
    required this.child,
  });

  final ScrollChromeController controller;
  final bool owned;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      owned
          ? ScrollChromeRegion(
              controller: controller,
              quickRevealOnly: true,
              child: child,
            )
          : child;
}

const _pinnedTitle = 'Pinned';

typedef _DirectoryGroup = ({
  EventDirectoryGroup group,
  Map<String, List<EventCardData>> sections,
  int count,
});
typedef _DirectoryLayout = ({
  List<EventCardData>? pinned,
  List<_DirectoryGroup> groups,
});

/// Past this offset the reader is down the list, and its order holds still.
const double _holdOffset = 24;

/// One period's list: Major Events, then Other Events, each grouped by
/// activity (Current) or by month (Past and Upcoming), in one scroll.
class _EventDirectoryList extends ConsumerStatefulWidget {
  const _EventDirectoryList({
    super.key,
    required this.period,
    required this.selection,
    required this.liveIds,
    required this.nowListenable,
    required this.scrollController,
    required this.onOpen,
    required this.onClearSearch,
  });

  final EventPeriod period;
  final EventDirectorySelection selection;
  final Set<String> liveIds;
  final ValueListenable<DateTime> nowListenable;
  final ScrollController scrollController;
  final ValueChanged<EventCardData> onOpen;
  final VoidCallback onClearSearch;

  @override
  ConsumerState<_EventDirectoryList> createState() =>
      _EventDirectoryListState();
}

class _EventDirectoryListState extends ConsumerState<_EventDirectoryList>
    with AutomaticKeepAliveClientMixin {
  /// What is shown: the last first pages read, and what was read on.
  EventDirectoryFeeds? _feeds;
  EventDirectoryFeeds? _firstPages;

  /// Up to where each group is whole. A group's own moves only when that
  /// group reads on, so more of the others never adds a major event above
  /// what is being read.
  Map<EventDirectoryGroup, DateTime?> _until = const {};
  bool _readOn = false;
  EventDirectoryGroup? _loadingGroup;
  final Set<EventDirectoryGroup> _failedGroups = {};
  int _generation = 0;
  late DateTime _lastNow;
  final Set<String> _collapsed = {};

  /// Outlives a change of month, unlike the sections inside.
  final Set<EventDirectoryGroup> _collapsedGroups = {};
  final Map<EventDirectoryGroup, GlobalKey> _groupTops = {
    for (final group in EventDirectoryGroup.values) group: GlobalKey(),
  };

  // Grouping inputs hold still while the reader is down the list and catch up
  // back at the top.
  DateTime? _groupNow;
  Set<String> _groupLiveIds = const {};
  EventDirectorySelection? _groupSelection;
  bool _refreshSnapshots = false;
  bool _catchUpScheduled = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _lastNow = widget.nowListenable.value;
    if (widget.period == EventPeriod.current) {
      widget.nowListenable.addListener(_onMinuteTick);
    }
    _showOfflineCopy();
  }

  @override
  void dispose() {
    if (widget.period == EventPeriod.current) {
      widget.nowListenable.removeListener(_onMinuteTick);
    }
    super.dispose();
  }

  void _onMinuteTick() {
    if (!mounted) return;
    final nextNow = widget.nowListenable.value;
    if (_lastNow == nextNow) return;
    _lastNow = nextNow;
    if (widget.period == EventPeriod.current &&
        (!widget.scrollController.hasClients ||
            widget.scrollController.offset <= 0)) {
      final selection = widget.selection;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.invalidate(eventDirectoryPageProvider(selection));
      });
    }
  }

  /// The list as last read, while it is read again.
  void _showOfflineCopy() {
    final copy = ref
        .read(eventDirectoryReaderProvider)
        .offlineCopy(widget.selection);
    if (copy != null) _show(copy);
  }

  void _show(EventDirectoryFeeds feeds) {
    _generation++;
    _feeds = feeds;
    _until = {
      for (final group in EventDirectoryGroup.values)
        group: feeds.completeUntil(group),
    };
    _readOn = false;
    _loadingGroup = null;
    _failedGroups.clear();
  }

  @override
  void didUpdateWidget(covariant _EventDirectoryList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nowListenable != widget.nowListenable ||
        oldWidget.period != widget.period) {
      if (oldWidget.period == EventPeriod.current) {
        oldWidget.nowListenable.removeListener(_onMinuteTick);
      }
      if (widget.period == EventPeriod.current) {
        widget.nowListenable.addListener(_onMinuteTick);
      }
      _lastNow = widget.nowListenable.value;
    }
    if (oldWidget.selection != widget.selection) {
      _generation++;
      _feeds = null;
      _firstPages = null;
      _collapsed.clear();
      _showOfflineCopy();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.scrollController.hasClients) {
          widget.scrollController.jumpTo(0);
        }
      });
    }
  }

  List<EventCardData> _cardsOf(
    EventDirectoryGroup group,
    DateTime? Function(EventCardData card)? starredAt,
  ) => shownDirectoryCards(
    widget.period,
    _feeds!.groups[group]!,
    _until[group],
    starredAt: starredAt,
  );

  Future<void> _loadMore(EventDirectoryGroup group) async {
    if (_loadingGroup != null || !(_feeds?.hasMore(group) ?? false)) return;
    final generation = _generation;
    final selection = widget.selection;
    bool stale() => !mounted || generation != _generation;
    setState(() {
      _loadingGroup = group;
      _failedGroups.remove(group);
    });
    final before = _cardsOf(group, null).length;
    try {
      // A page can hold nothing new for this group: read on until it grows, a
      // few pages at most.
      for (var i = 0; i < 4 && _feeds!.hasMore(group); i++) {
        final feeds = await ref
            .read(eventDirectoryReaderProvider)
            .readOn(_feeds!, _feeds!.toReadFor(group), selection);
        if (stale()) return;
        setState(() {
          _feeds = feeds;
          _until = {..._until, group: feeds.completeUntil(group)};
          _readOn = true;
        });
        if (_cardsOf(group, null).length > before) break;
      }
    } catch (_) {
      if (!stale()) setState(() => _failedGroups.add(group));
    } finally {
      if (!stale()) setState(() => _loadingGroup = null);
    }
  }

  Future<void> _refresh() async {
    final selection = widget.selection;
    setState(() => _refreshSnapshots = true);
    ref.invalidate(eventDirectoryPageProvider(selection));
    try {
      await ref.read(eventDirectoryPageProvider(selection).future);
    } catch (_) {
      if (mounted && selection == widget.selection) {
        showAppSnack(context, "Couldn't refresh events");
      }
    }
  }

  void _toggleSection(String title) {
    HapticFeedbackService.buttonPress();
    setState(() {
      if (!_collapsed.remove(title)) _collapsed.add(title);
    });
  }

  void _toggleGroup(EventDirectoryGroup group) {
    HapticFeedbackService.buttonPress();
    // Its heading may be held at the top from far down the group: go back to
    // where the group starts, so the next one follows it when it folds.
    final top = _groupTops[group]!.currentContext?.findRenderObject();
    final controller = widget.scrollController;
    if (!_collapsedGroups.contains(group) &&
        top != null &&
        controller.hasClients) {
      final start = RenderAbstractViewport.of(
        top,
      ).getOffsetToReveal(top, 0).offset;
      if (controller.offset > start) controller.jumpTo(max(0, start));
    }
    setState(() {
      if (!_collapsedGroups.remove(group)) _collapsedGroups.add(group);
    });
  }

  bool _snapshotsOld() {
    return _groupNow != widget.nowListenable.value ||
        _groupSelection != widget.selection ||
        !setEquals(_groupLiveIds, widget.liveIds);
  }

  void _scheduleCatchUp() {
    if (_catchUpScheduled) return;
    _catchUpScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _catchUpScheduled = false;
      if (!mounted || !_snapshotsOld()) return;
      final controller = widget.scrollController;
      if (controller.hasClients && controller.offset > _holdOffset) return;
      setState(() {});
    });
  }

  // What the sections below were worked out from, and the result: a fold, a
  // minute or a star elsewhere must not sort a long list again.
  EventDirectoryFeeds? _lastFeeds;
  Map<EventDirectoryGroup, DateTime?>? _lastUntil;
  DateTime? _lastGroupNow;
  Set<String>? _lastGroupLiveIds;
  List<FavoriteEvent>? _lastFavorites;
  _DirectoryLayout _laidOut = const (pinned: null, groups: []);

  _DirectoryLayout _layout(List<FavoriteEvent>? favorites) {
    if (identical(_feeds, _lastFeeds) &&
        identical(_until, _lastUntil) &&
        identical(_groupNow, _lastGroupNow) &&
        identical(_groupLiveIds, _lastGroupLiveIds) &&
        identical(favorites, _lastFavorites)) {
      return _laidOut;
    }
    _lastFeeds = _feeds;
    _lastUntil = _until;
    _lastGroupNow = _groupNow;
    _lastGroupLiveIds = _groupLiveIds;
    _lastFavorites = favorites;
    final starredAt = favorites == null
        ? null
        : eventDirectoryStarredAt(favorites);
    Map<String, List<EventCardData>> sectionsOf(List<EventCardData> cards) =>
        widget.period == EventPeriod.current
        ? currentEventGroups(
            cards,
            _groupNow!,
            liveEventIds: _groupLiveIds,
            starredAt: starredAt,
          )
        : monthSections(widget.period, cards, starredAt: starredAt);

    // What the reader starred leads the page, whichever group it is from.
    final pinned = <EventCardData>[];
    final groups = <_DirectoryGroup>[];
    for (final group in EventDirectoryGroup.values) {
      final sections = sectionsOf(_cardsOf(group, starredAt));
      pinned.addAll(sections.remove(_pinnedTitle) ?? const []);
      if (sections.isNotEmpty || _feeds!.hasMore(group)) {
        groups.add((
          group: group,
          sections: sections,
          count: sections.values.fold(0, (sum, cards) => sum + cards.length),
        ));
      }
    }
    return _laidOut = (
      pinned: pinned.isEmpty ? null : sectionsOf(pinned)[_pinnedTitle],
      groups: groups,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = context.colors;
    final selection = widget.selection;
    final firstAsync = ref.watch(eventDirectoryPageProvider(selection));
    final first = firstAsync.valueOrNull;

    final current = selection.period == EventPeriod.current;
    // Past lists do not pin starred events, so skip subscribing to favorites.
    final favorites = selection.period == EventPeriod.past
        ? null
        : ref.watch(favoriteEventsProvider).valueOrNull;

    final atTop =
        !widget.scrollController.hasClients ||
        widget.scrollController.offset <= _holdOffset;
    // A newer first page takes over at once, but not from under a reader who
    // has read on: it waits for the top.
    if (first != null &&
        !identical(first, _firstPages) &&
        (!_readOn || atTop || _refreshSnapshots)) {
      _firstPages = first;
      _show(first);
    }
    if (_groupNow == null ||
        atTop ||
        _groupSelection != selection ||
        _refreshSnapshots) {
      _groupNow = widget.nowListenable.value;
      // The same ids in a new set are no news.
      if (!setEquals(_groupLiveIds, widget.liveIds)) {
        _groupLiveIds = widget.liveIds;
      }
      _groupSelection = selection;
      _refreshSnapshots = false;
    }
    final (:pinned, :groups) = _feeds == null
        ? const (pinned: null, groups: <_DirectoryGroup>[])
        : _layout(favorites);

    final endClearance = _endClearance(
      context,
      regularButtonsAbove: widget.period == EventPeriod.current ? 0 : 1,
    );

    Widget message(String text, {Widget? action}) => Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 28.sp),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: AppTypography.textSmMedium.copyWith(
                color: colors.textSecondary,
                fontSize: 14.f,
                height: 1.45,
              ),
            ),
            if (action != null) ...[SizedBox(height: 14.h), action],
          ],
        ),
      ),
    );

    Widget actionButton(String label, VoidCallback onTap) => TextButton(
      onPressed: () {
        HapticFeedbackService.buttonPress();
        onTap();
      },
      child: Text(
        label,
        style: AppTypography.textSmMedium.copyWith(
          color: colors.accentText,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    final cardNow = widget.nowListenable.value;
    final cardLive = current ? widget.liveIds : const <String>{};

    Widget body;
    if (firstAsync.hasError &&
        !firstAsync.hasValue &&
        _feeds == null &&
        !firstAsync.isLoading) {
      body = message(
        "Couldn't load events",
        action: actionButton(
          'Retry',
          () => ref.invalidate(eventDirectoryPageProvider(selection)),
        ),
      );
    } else if (_feeds == null) {
      body = _DirectorySkeleton(endClearance: endClearance);
    } else if (pinned == null && groups.isEmpty) {
      body = message(
        selection.month == null && selection.query.isEmpty
            ? 'No events here right now.'
            : 'No events match these filters.',
        action: selection.query.isNotEmpty
            ? actionButton('Clear search', widget.onClearSearch)
            : null,
      );
    } else {
      final sides = EdgeInsets.symmetric(
        horizontal: HomeTopBarMetrics.horizontalPadding,
      );
      List<Widget> section(String title, List<EventCardData> cards, String id) {
        final expanded = !_collapsed.contains(id);
        return [
          SliverPadding(
            padding: sides,
            sliver: SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(bottom: expanded ? 6.sp : 2.sp),
                child: GamesSectionHeader(
                  title: title,
                  gameCount: cards.length,
                  countNoun: 'event',
                  isExpanded: expanded,
                  toggleLabel: title,
                  underGroup: id != _pinnedTitle,
                  onToggle: () => _toggleSection(id),
                ),
              ),
            ),
          ),
          if (expanded)
            SliverPadding(
              padding: sides,
              sliver: SliverList.builder(
                itemCount: cards.length,
                itemBuilder: (context, index) => Padding(
                  padding: EdgeInsets.only(bottom: 12.sp),
                  child: EventDirectoryCard(
                    card: cards[index],
                    now: cardNow,
                    nowListenable: widget.period == EventPeriod.past
                        ? null
                        : widget.nowListenable,
                    live: cards[index].isLiveAmong(cardLive),
                    onOpen: () => widget.onOpen(cards[index]),
                  ),
                ),
              ),
            ),
        ];
      }

      final slivers = <Widget>[
        if (pinned != null) ...section(_pinnedTitle, pinned, _pinnedTitle),
        for (final (index, (:group, :sections, :count)) in groups.indexed)
          SliverMainAxisGroup(
            key: ValueKey(group),
            slivers: [
              SliverToBoxAdapter(
                child: SizedBox(
                  key: _groupTops[group],
                  // A pause before each chapter but the page's first.
                  height: index > 0 || pinned != null ? 16.sp : 0,
                ),
              ),
              PinnedHeaderSliver(
                child: _DirectoryGroupHeader(
                  title: group.label,
                  count: count,
                  more: _feeds!.hasMore(group),
                  isExpanded: !_collapsedGroups.contains(group),
                  onToggle: () => _toggleGroup(group),
                ),
              ),
              if (!_collapsedGroups.contains(group)) ...[
                for (final MapEntry(key: title, value: cards)
                    in sections.entries)
                  ...section(title, cards, '${group.name}/$title'),
                if (_feeds!.hasMore(group))
                  SliverToBoxAdapter(
                    child: Center(
                      child: TextButton(
                        onPressed: _loadingGroup != null
                            ? null
                            : () => unawaited(_loadMore(group)),
                        child: Text(
                          _loadingGroup == group
                              ? 'Loading…'
                              : _failedGroups.contains(group) ||
                                    _feeds!.failed.isNotEmpty
                              ? 'Retry loading events'
                              : 'Load more',
                          style: AppTypography.textSmMedium.copyWith(
                            color: colors.accentText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
      ];
      // The end of the scroll is the last group's end; the one above it grows
      // only when asked, or the last could never be reached.
      final endGroup = groups.lastOrNull?.group;
      body = NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0 &&
              notification.metrics.axis == Axis.vertical) {
            final metrics = notification.metrics;
            if (metrics.pixels <= _holdOffset && _snapshotsOld()) {
              _scheduleCatchUp();
            }
            if (metrics.pixels > 0 &&
                metrics.maxScrollExtent > 0 &&
                metrics.extentAfter < 320 &&
                endGroup != null &&
                !_collapsedGroups.contains(endGroup) &&
                !_failedGroups.contains(endGroup) &&
                _feeds!.failed.isEmpty) {
              unawaited(_loadMore(endGroup));
            }
          }
          return false;
        },
        child: RefreshIndicator(
          onRefresh: _refresh,
          color: colors.textSecondary,
          backgroundColor: colors.surface,
          displacement: 60.h,
          strokeWidth: 3.w,
          child: CustomScrollView(
            controller: widget.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.only(
                  top: HomeTopBarMetrics.contentGap,
                  bottom: endClearance,
                ),
                sliver: SliverMainAxisGroup(slivers: slivers),
              ),
            ],
          ),
        ),
      );
    }

    return body;
  }

  static double _endClearance(
    BuildContext context, {
    required int regularButtonsAbove,
  }) {
    final viewInset = MediaQuery.viewPaddingOf(context).bottom;
    final barShare = max(0.0, MediaQuery.paddingOf(context).bottom - viewInset);
    return InkFabStack.reach(context, regularAbove: regularButtonsAbove) +
        barShare;
  }
}

/// The heading of Major Events or Other Events: a size above the sections in
/// it, and held at the top while its events scroll under it, so the group
/// folds from anywhere in it.
class _DirectoryGroupHeader extends StatelessWidget {
  const _DirectoryGroupHeader({
    required this.title,
    required this.count,
    required this.more,
    required this.isExpanded,
    required this.onToggle,
  });

  final String title;
  final int count;

  /// The website has more than [count] of them.
  final bool more;
  final bool isExpanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.background,
      child: Semantics(
        header: true,
        expanded: isExpanded,
        child: InkWell(
          onTap: onToggle,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: HomeTopBarMetrics.horizontalPadding + 2.sp,
              vertical: 10.sp,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.textXlBold.copyWith(
                            color: colors.textPrimary,
                            fontSize: 21.f,
                            height: 1.25,
                          ),
                        ),
                      ),
                      if (count > 0)
                        Text(
                          '  $count${more ? '+' : ''}',
                          maxLines: 1,
                          style: AppTypography.textSmMedium.copyWith(
                            color: colors.textSecondary,
                            fontSize: 15.f,
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(width: 12.w),
                Icon(
                  isExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: colors.textPrimary,
                  size: 24.sp,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The full-page search: all three periods, Current, Upcoming then Past,
/// ignoring the month. Paging is per period.
class _EventDirectorySearchList extends ConsumerStatefulWidget {
  const _EventDirectorySearchList({
    required this.query,
    required this.nowListenable,
    required this.liveIds,
    required this.scrollController,
    required this.onOpen,
    required this.onClearSearch,
  });

  final String query;
  final ValueListenable<DateTime> nowListenable;
  final Set<String> liveIds;
  final ScrollController scrollController;
  final ValueChanged<EventCardData> onOpen;
  final VoidCallback onClearSearch;

  @override
  ConsumerState<_EventDirectorySearchList> createState() =>
      _EventDirectorySearchListState();
}

class _EventDirectorySearchListState
    extends ConsumerState<_EventDirectorySearchList> {
  static const _periods = [
    EventPeriod.current,
    EventPeriod.upcoming,
    EventPeriod.past,
  ];

  /// Lists read further than their first pages, with the first pages they
  /// began from.
  final Map<EventPeriod, (EventDirectoryFeeds, EventDirectoryFeeds)> _further =
      {};
  final Set<EventPeriod> _loading = {};
  final Set<EventPeriod> _failed = {};
  final Set<EventPeriod> _collapsed = {};
  int _generation = 0;

  EventDirectorySelection _selection(EventPeriod period) =>
      eventDirectorySelection(
        period: period,
        months: const {},
        query: widget.query,
      );

  @override
  void didUpdateWidget(covariant _EventDirectorySearchList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _generation++;
      _further.clear();
      _loading.clear();
      _failed.clear();
      _collapsed.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.scrollController.hasClients) {
          widget.scrollController.jumpTo(0);
        }
      });
    }
  }

  static List<EventDirectoryFilter> _unread(EventDirectoryFeeds feeds) => [
    for (final filter in EventDirectoryFilter.values)
      if (feeds.nextPage(filter) != null) filter,
  ];

  EventDirectoryFeeds _read(EventPeriod period, EventDirectoryFeeds first) {
    final further = _further[period];
    return further != null && identical(further.$1, first) ? further.$2 : first;
  }

  Future<void> _loadMore(EventPeriod period, EventDirectoryFeeds first) async {
    if (_loading.contains(period)) return;
    final feeds = _read(period, first);
    final generation = _generation;
    setState(() {
      _loading.add(period);
      _failed.remove(period);
    });
    try {
      final more = await ref
          .read(eventDirectoryReaderProvider)
          .readOn(feeds, _unread(feeds), _selection(period));
      if (!mounted || generation != _generation) return;
      setState(() => _further[period] = (first, more));
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _failed.add(period));
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading.remove(period));
      }
    }
  }

  void _togglePeriod(EventPeriod period) {
    HapticFeedbackService.buttonPress();
    setState(() {
      if (!_collapsed.remove(period)) _collapsed.add(period);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final selections = {
      for (final period in _periods) period: _selection(period),
    };
    final firsts = <EventPeriod, EventDirectoryFeeds>{};
    var anyLoading = false;
    var anyError = false;
    var anyValue = false;
    for (final period in _periods) {
      final async = ref.watch(eventDirectoryPageProvider(selections[period]!));
      final first = async.valueOrNull;
      if (async.isLoading && !async.hasValue) anyLoading = true;
      if (async.hasError && !async.hasValue) anyError = true;
      if (first != null) {
        anyValue = true;
        firsts[period] = first;
      }
    }
    final endClearance = _EventDirectoryListState._endClearance(
      context,
      regularButtonsAbove: 0,
    );

    Widget message(String text, {List<Widget> actions = const []}) => Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 28.sp),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: AppTypography.textSmMedium.copyWith(
                color: colors.textSecondary,
                fontSize: 14.f,
                height: 1.45,
              ),
            ),
            if (actions.isNotEmpty) ...[
              SizedBox(height: 10.h),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8.w,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    );

    Widget actionButton(String label, VoidCallback onTap) => TextButton(
      onPressed: () {
        HapticFeedbackService.buttonPress();
        onTap();
      },
      child: Text(
        label,
        style: AppTypography.textSmMedium.copyWith(
          color: colors.accentText,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

    if (!anyValue && anyLoading) {
      return _DirectorySkeleton(endClearance: endClearance);
    }
    final failure = message(
      "Couldn't search events",
      actions: [
        actionButton('Retry', () {
          for (final selection in selections.values) {
            ref.invalidate(eventDirectoryPageProvider(selection));
          }
        }),
      ],
    );
    if (!anyValue && anyError) return failure;

    final seen = <(String, String?)>{};
    final sections =
        <(EventPeriod, List<EventCardData>, EventDirectoryFeeds)>[];
    for (final period in _periods) {
      final first = firsts[period];
      if (first == null) continue;
      final feeds = _read(period, first);
      final cards = [
        for (final group in feeds.groups.values)
          for (final card in group)
            // A quiet Chess.com list adds its next and latest events to
            // Current: they are in the other two.
            if ((period != EventPeriod.current ||
                    card.isLiveAmong(widget.liveIds) ||
                    card.state == 'current') &&
                seen.add(card.address))
              card,
      ];
      if (cards.isNotEmpty) sections.add((period, cards, first));
    }

    if (sections.isEmpty && anyLoading) {
      return _DirectorySkeleton(endClearance: endClearance);
    }
    if (sections.isEmpty && anyError) return failure;
    if (sections.isEmpty) {
      return message(
        'No events match these filters.',
        actions: [actionButton('Clear search', widget.onClearSearch)],
      );
    }

    final slivers = <Widget>[];
    for (final (period, cards, first) in sections) {
      final expanded = !_collapsed.contains(period);
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(bottom: expanded ? 6.sp : 2.sp),
            child: GamesSectionHeader(
              title: period.label,
              gameCount: cards.length,
              countNoun: 'event',
              isExpanded: expanded,
              toggleLabel: period.label,
              onToggle: () => _togglePeriod(period),
            ),
          ),
        ),
      );
      if (expanded) {
        slivers.add(
          SliverList.builder(
            itemCount: cards.length,
            itemBuilder: (context, index) => Padding(
              padding: EdgeInsets.only(bottom: 12.sp),
              child: EventDirectoryCard(
                card: cards[index],
                now: widget.nowListenable.value,
                nowListenable: period == EventPeriod.past
                    ? null
                    : widget.nowListenable,
                live: period == EventPeriod.current
                    ? cards[index].isLiveAmong(widget.liveIds)
                    : false,
                onOpen: () => widget.onOpen(cards[index]),
              ),
            ),
          ),
        );
      }
      if (_unread(_read(period, first)).isNotEmpty) {
        slivers.add(
          SliverToBoxAdapter(
            child: Center(
              child: TextButton(
                onPressed: _loading.contains(period)
                    ? null
                    : () => unawaited(_loadMore(period, first)),
                child: Text(
                  _loading.contains(period)
                      ? 'Loading…'
                      : _failed.contains(period)
                      ? 'Retry loading events'
                      : 'Load more',
                  style: AppTypography.textSmMedium.copyWith(
                    color: colors.accentText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    return CustomScrollView(
      controller: widget.scrollController,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            HomeTopBarMetrics.horizontalPadding,
            HomeTopBarMetrics.contentGap,
            HomeTopBarMetrics.horizontalPadding,
            endClearance,
          ),
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ],
    );
  }
}

class _DirectorySkeleton extends StatelessWidget {
  const _DirectorySkeleton({required this.endClearance});

  final double endClearance;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Skeletonizer(
      enabled: true,
      effect: ShimmerEffect(
        baseColor: colors.surfaceRecessed,
        highlightColor: colors.divider,
        duration: const Duration(seconds: 1),
      ),
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          HomeTopBarMetrics.horizontalPadding,
          HomeTopBarMetrics.contentGap,
          HomeTopBarMetrics.horizontalPadding,
          endClearance,
        ),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 8,
        separatorBuilder: (_, _) => SizedBox(height: 12.sp),
        // A group's heading and its first section's stand over the cards.
        itemBuilder: (_, index) => index > 0
            ? const EventDirectoryCardPending()
            : Padding(
                padding: EdgeInsets.fromLTRB(2.sp, 12.sp, 2.sp, 2.sp),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Bone(width: 156, height: 22, uniRadius: 5),
                    SizedBox(height: 22.sp),
                    const Bone(width: 112, height: 16, uniRadius: 4),
                  ],
                ),
              ),
      ),
    );
  }
}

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
