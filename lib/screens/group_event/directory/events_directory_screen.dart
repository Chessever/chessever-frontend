import 'dart:async';
import 'dart:math';

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/screens/for_you/for_you_screen.dart'
    show ForYouPageTabs;
import 'package:chessever2/screens/group_event/directory/event_directory_card.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_filters.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_hearts.dart';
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
import 'package:chessever2/widgets/stable_height_slot.dart';
import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// The Events section: every event the website's public timeline lists,
/// grouped in one scroll instead of behind scope choices.
///
/// Periods (Past, Current, Upcoming) and the month filter on Past and
/// Upcoming. Current groups by activity (Pinned, Live now, Playing later
/// today, Playing tomorrow, Between rounds, Coming up, Latest results); Past
/// and Upcoming group by month. Each group is a collapsible section.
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

    // A minute clock keeps the countdowns and the current activity ordering
    // honest while the page is visible.
    final now = useState(DateTime.now());
    final foreground = TickerMode.valuesOf(context).enabled;
    useEffect(() {
      if (!foreground) return null;
      final timer = Timer.periodic(const Duration(minutes: 1), (_) {
        now.value = DateTime.now();
      });
      return timer.cancel;
    }, [foreground]);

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
      final selection = eventDirectorySelection(
        period: EventPeriod.current,
        months: months,
        query: words,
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
      if (pageController.hasClients &&
          pageController.page?.round() != newIndex) {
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

    final lists = StableHeightSlot(
      child: ListenableBuilder(
        listenable: search,
        builder: (context, _) {
          if (search.isSearching && words.isNotEmpty) {
            return Material(
              color: colors.background,
              child: _EventDirectorySearchList(
                query: words,
                now: now.value,
                liveIds: liveIds,
                scrollController: searchScrollController,
                onOpen: openCard,
                onClearSearch: resetSearch,
              ),
            );
          }
          return PageView.builder(
            controller: pageController,
            physics: search.pagePhysics(),
            itemCount: EventPeriod.values.length,
            onPageChanged: (index) {
              if (pagingFlights.value == 0 &&
                  index < EventPeriod.values.length) {
                final period = EventPeriod.values[index];
                Telemetry.screenTab(
                  context,
                  'events_${period.name}',
                  method: 'swipe',
                );
                ref.read(selectedGroupCategoryProvider.notifier).state =
                    categoryForEventPeriod(period);
              }
            },
            itemBuilder: (context, index) {
              final period = EventPeriod.values[index];
              final selection = eventDirectorySelection(
                period: period,
                months: months,
                query: words,
              );
              return _EventDirectoryList(
                key: ValueKey(period),
                period: period,
                selection: selection,
                liveIds: liveIds,
                now: now.value,
                scrollController: scrollControllers[period]!,
                onOpen: openCard,
                onClearSearch: resetSearch,
              );
            },
          );
        },
      ),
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
      owned ? ScrollChromeRegion(controller: controller, child: child) : child;
}

/// One period's list: Current grouped by activity, Past and Upcoming by
/// month, as collapsible sections in one scroll.
class _EventDirectoryList extends ConsumerStatefulWidget {
  const _EventDirectoryList({
    super.key,
    required this.period,
    required this.selection,
    required this.liveIds,
    required this.now,
    required this.scrollController,
    required this.onOpen,
    required this.onClearSearch,
  });

  final EventPeriod period;
  final EventDirectorySelection selection;
  final Set<String> liveIds;
  final DateTime now;
  final ScrollController scrollController;
  final ValueChanged<EventCardData> onOpen;
  final VoidCallback onClearSearch;

  @override
  ConsumerState<_EventDirectoryList> createState() =>
      _EventDirectoryListState();
}

class _EventDirectoryListState extends ConsumerState<_EventDirectoryList>
    with AutomaticKeepAliveClientMixin {
  static const double _holdOffset = 24;
  List<EventDirectoryMergedPage> _more = const [];
  bool _loadingMore = false;
  bool _failedMore = false;
  int _generation = 0;
  EventDirectoryMergedPage? _lastFirst;
  late DateTime _lastNow;
  final Set<String> _collapsed = {};

  // Grouping inputs hold still while the reader is down the list and catch up
  // back at the top.
  DateTime? _groupNow;
  Set<String> _groupLiveIds = const {};
  Map<String, int> _groupHearts = const {};
  EventDirectorySelection? _groupSelection;
  Map<String, int> _lastHearts = const {};
  bool _refreshSnapshots = false;
  bool _catchUpScheduled = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _lastNow = widget.now;
  }

  @override
  void didUpdateWidget(covariant _EventDirectoryList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection != widget.selection) {
      _generation++;
      _more = const [];
      _loadingMore = false;
      _failedMore = false;
      _lastFirst = null;
      _collapsed.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.scrollController.hasClients) {
          widget.scrollController.jumpTo(0);
        }
      });
    }
    if (oldWidget.now != widget.now) {
      final changed = _lastNow != widget.now;
      _lastNow = widget.now;
      if (changed &&
          widget.period == EventPeriod.current &&
          (!widget.scrollController.hasClients ||
              widget.scrollController.offset <= 0)) {
        _generation++;
        _more = const [];
        _loadingMore = false;
        _failedMore = false;
        final selection = widget.selection;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) ref.invalidate(eventDirectoryPageProvider(selection));
        });
      }
    }
  }

  Future<void> _loadMore(int next) async {
    if (_loadingMore || next <= widget.selection.page) return;
    final generation = _generation;
    final selection = widget.selection;
    setState(() {
      _loadingMore = true;
      _failedMore = false;
    });
    try {
      final page = await ref.read(eventDirectoryReaderProvider).directoryAll((
        period: selection.period,
        query: selection.query,
        date: selection.date,
        month: selection.month,
        page: next,
      ));
      if (!mounted ||
          generation != _generation ||
          selection != widget.selection) {
        return;
      }
      setState(() => _more = [..._more, page]);
    } catch (_) {
      if (mounted &&
          generation == _generation &&
          selection == widget.selection) {
        setState(() => _failedMore = true);
      }
    } finally {
      if (mounted &&
          generation == _generation &&
          selection == widget.selection) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _refresh() async {
    _generation++;
    final generation = _generation;
    final selection = widget.selection;
    setState(() {
      _more = const [];
      _failedMore = false;
      _loadingMore = false;
      _refreshSnapshots = true;
    });
    ref.invalidate(eventDirectoryPageProvider(selection));
    try {
      await ref.read(eventDirectoryPageProvider(selection).future);
    } catch (_) {
      if (mounted && generation == _generation) {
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

  bool _snapshotsOld() {
    final current = widget.period == EventPeriod.current;
    final live = current ? widget.liveIds : const <String>{};
    final hearts = current ? _lastHearts : const <String, int>{};
    return _groupNow != widget.now ||
        _groupSelection != widget.selection ||
        !setEquals(_groupLiveIds, live) ||
        !mapEquals(_groupHearts, hearts);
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

  List<EventCardData> _collect(List<EventDirectoryMergedPage> pages) {
    final out = <EventCardData>[];
    final seen = <(String, String?)>{};
    for (final page in pages) {
      for (final card in [...page.major, ...page.chesscom, ...page.other]) {
        if (seen.add((card.slug, card.edition))) out.add(card);
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = context.colors;
    final selection = widget.selection;
    final firstAsync = ref.watch(eventDirectoryPageProvider(selection));
    final first = firstAsync.valueOrNull;
    if (first != null) _lastFirst = first;
    final shownFirst = first ?? _lastFirst;
    final pages = [if (shownFirst != null) shownFirst, ..._more];
    final next = pages.lastOrNull?.nextPage;
    final cards = _collect(pages);

    final current = selection.period == EventPeriod.current;
    final favorites = ref.watch(favoriteEventsProvider).valueOrNull;
    final starredAt = favorites == null
        ? null
        : eventDirectoryStarredAt(favorites);

    var hearts = const <String, int>{};
    if (current) {
      final heartsAsync = ref.watch(
        eventsDirectoryHeartsProvider(eventsDirectoryHeartsKey(cards)),
      );
      final latest = heartsAsync.valueOrNull;
      if (latest != null) _lastHearts = latest;
      hearts = _lastHearts;
    }

    final atTop =
        !widget.scrollController.hasClients ||
        widget.scrollController.offset <= _holdOffset;
    if (_groupNow == null ||
        atTop ||
        _groupSelection != selection ||
        _refreshSnapshots) {
      _groupNow = widget.now;
      _groupLiveIds = current ? widget.liveIds : const {};
      _groupHearts = current ? hearts : const {};
      _groupSelection = selection;
      _refreshSnapshots = false;
    }
    final groupNow = _groupNow!;
    final groupLive = _groupLiveIds;
    final groupHearts = _groupHearts;

    final shownCards = current
        ? cards
        : shownDirectoryCards(
            selection.period,
            cards,
            pages.lastOrNull?.completeUntil,
          );
    final groups = current
        ? currentEventGroups(
            cards,
            groupNow,
            liveEventIds: groupLive,
            starredAt: starredAt,
            hearts: (card) => eventCardHearts(card, groupHearts),
          )
        : monthSections(selection.period, shownCards, starredAt: starredAt);
    final sections = [
      for (final entry in groups.entries)
        (title: entry.key, cards: entry.value),
    ];

    final holdingBack =
        !current && next != null && shownCards.isEmpty && pages.isNotEmpty;
    if (holdingBack &&
        !firstAsync.isLoading &&
        !firstAsync.hasError &&
        !_loadingMore &&
        !_failedMore) {
      final generation = _generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            generation != _generation ||
            selection != widget.selection ||
            _loadingMore ||
            _failedMore) {
          return;
        }
        unawaited(_loadMore(next));
      });
    }

    final showMore = next != null;
    final endClearance = _endClearance(
      context,
      clearsFloatingButtons: true,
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

    final cardNow = widget.now;
    final cardLive = current ? widget.liveIds : const <String>{};

    Widget body;
    if (firstAsync.hasError &&
        !firstAsync.hasValue &&
        shownFirst == null &&
        !firstAsync.isLoading) {
      body = message(
        "Couldn't load events",
        action: actionButton(
          'Retry',
          () => ref.invalidate(eventDirectoryPageProvider(selection)),
        ),
      );
    } else if (holdingBack && _failedMore) {
      body = message(
        "Couldn't load events",
        action: actionButton('Retry', () => unawaited(_loadMore(next))),
      );
    } else if (pages.isEmpty || holdingBack) {
      body = _DirectorySkeleton(endClearance: endClearance);
    } else if (sections.isEmpty) {
      body = message(
        'No events match these filters.',
        action: selection.query.isNotEmpty
            ? actionButton('Clear search', widget.onClearSearch)
            : null,
      );
    } else {
      final slivers = <Widget>[];
      for (final section in sections) {
        final expanded = !_collapsed.contains(section.title);
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(bottom: expanded ? 6.sp : 2.sp),
              child: GamesSectionHeader(
                title: section.title,
                gameCount: section.cards.length,
                countNoun: 'event',
                isExpanded: expanded,
                toggleLabel: section.title,
                onToggle: () => _toggleSection(section.title),
              ),
            ),
          ),
        );
        if (expanded) {
          slivers.add(
            SliverList.builder(
              itemCount: section.cards.length,
              itemBuilder: (context, index) => Padding(
                padding: EdgeInsets.only(bottom: 12.sp),
                child: EventDirectoryCard(
                  card: section.cards[index],
                  now: cardNow,
                  live: section.cards[index].isLiveAmong(cardLive),
                  onOpen: () => widget.onOpen(section.cards[index]),
                ),
              ),
            ),
          );
        }
      }
      if (showMore) {
        slivers.add(
          SliverToBoxAdapter(
            child: Center(
              child: TextButton(
                onPressed: _loadingMore
                    ? null
                    : () => unawaited(_loadMore(next)),
                child: Text(
                  _loadingMore
                      ? 'Loading…'
                      : _failedMore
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
                !_failedMore &&
                showMore) {
              unawaited(_loadMore(next));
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
                padding: EdgeInsets.fromLTRB(
                  HomeTopBarMetrics.horizontalPadding,
                  HomeTopBarMetrics.contentGap,
                  HomeTopBarMetrics.horizontalPadding,
                  endClearance,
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
    required bool clearsFloatingButtons,
    required int regularButtonsAbove,
  }) {
    final viewInset = MediaQuery.viewPaddingOf(context).bottom;
    if (!clearsFloatingButtons) return viewInset + 12.sp;
    final barShare = max(0.0, MediaQuery.paddingOf(context).bottom - viewInset);
    return InkFabStack.reach(context, regularAbove: regularButtonsAbove) +
        barShare;
  }
}

/// The full-page search: all three periods, Current, Upcoming then Past,
/// ignoring the month. Paging is per period.
class _EventDirectorySearchList extends ConsumerStatefulWidget {
  const _EventDirectorySearchList({
    required this.query,
    required this.now,
    required this.liveIds,
    required this.scrollController,
    required this.onOpen,
    required this.onClearSearch,
  });

  final String query;
  final DateTime now;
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

  final Map<EventPeriod, List<EventDirectoryMergedPage>> _more = {};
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
      _more.clear();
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

  Future<void> _loadMore(EventPeriod period, int next) async {
    if (_loading.contains(period)) return;
    final generation = _generation;
    final selection = _selection(period);
    setState(() {
      _loading.add(period);
      _failed.remove(period);
    });
    try {
      final page = await ref.read(eventDirectoryReaderProvider).directoryAll((
        period: selection.period,
        query: selection.query,
        date: selection.date,
        month: null,
        page: next,
      ));
      if (!mounted || generation != _generation) return;
      setState(() => (_more[period] ??= []).add(page));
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
    final pages = <EventPeriod, List<EventDirectoryMergedPage>>{};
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
        pages[period] = [first, ...?_more[period]];
      }
    }
    final endClearance = _EventDirectoryListState._endClearance(
      context,
      clearsFloatingButtons: true,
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
    if (!anyValue && anyError) {
      return message(
        "Couldn't search events",
        actions: [
          actionButton('Retry', () {
            for (final selection in selections.values) {
              ref.invalidate(eventDirectoryPageProvider(selection));
            }
          }),
        ],
      );
    }

    final seen = <(String, String?)>{};
    final sections = <(EventPeriod, List<EventCardData>, int?)>[];
    for (final period in _periods) {
      final list = pages[period] ?? const <EventDirectoryMergedPage>[];
      final cards = <EventCardData>[];
      for (final page in list) {
        for (final card in [...page.major, ...page.chesscom, ...page.other]) {
          if (seen.add((card.slug, card.edition))) cards.add(card);
        }
      }
      if (cards.isNotEmpty) {
        sections.add((period, cards, list.lastOrNull?.nextPage));
      }
    }

    if (sections.isEmpty) {
      return message(
        'No events match these filters.',
        actions: [actionButton('Clear search', widget.onClearSearch)],
      );
    }

    final slivers = <Widget>[];
    for (final (period, cards, next) in sections) {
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
                now: widget.now,
                live: period == EventPeriod.current
                    ? cards[index].isLiveAmong(widget.liveIds)
                    : false,
                onOpen: () => widget.onOpen(cards[index]),
              ),
            ),
          ),
        );
      }
      if (next != null) {
        slivers.add(
          SliverToBoxAdapter(
            child: Center(
              child: TextButton(
                onPressed: _loading.contains(period)
                    ? null
                    : () => unawaited(_loadMore(period, next)),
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
        itemCount: 7,
        separatorBuilder: (_, _) => SizedBox(height: 12.sp),
        itemBuilder: (_, _) => const EventDirectoryCardPending(),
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
