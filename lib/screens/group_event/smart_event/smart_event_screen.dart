import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/widgets/window_metrics_dismissal.dart';
import 'package:chessever2/widgets/glass_dropdown.dart';
import 'package:chessever2/widgets/paywall/premium_game_access.dart';
import 'package:chessever2/widgets/paywall/past_event_access.dart'
    show ensureEventGameAccess;

import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/widgets/ink_fab.dart';
import 'package:chessever2/widgets/live_first_capsule.dart';
import 'package:chessever2/widgets/quick_list_toggles.dart'
    show BoardViewToggleButton;
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessever2/screens/favorites/widgets/games_list_refetch_line.dart';
import 'package:chessever2/screens/group_event/smart_event/saved_smart_event_editor.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_shortcut.dart';
import 'package:chessever2/screens/group_event/smart_event/starred_smart_events_screen.dart';
import 'package:chessever2/utils/smart_event_mutation.dart';
import 'package:chessever2/widgets/app_snack.dart';

export 'smart_event_shortcut.dart';

import 'package:chessever2/main.dart' show routeObserver;
import 'package:chessever2/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart'
    show GameRepository;
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/for_you/open_for_you_event.dart';
import 'package:chessever2/screens/group_event/group_event_screen.dart'
    show GroupEventCategory;
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/widget/appbar_icons_widget.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_feed_refresher.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_premium_gate.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/utils/event_time_control.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/grid_game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart'
    show premiumAccessProvider;
import 'package:chessever2/utils/scroll_cache.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/time_utils.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/event_card/event_card.dart';
import 'package:chessever2/widgets/event_card/smart_event_star.dart';
import 'package:chessever2/widgets/fluid_shimmer_painter.dart';
import 'package:chessever2/widgets/game_filter/game_filter_dialog.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_tiers.dart';
import 'package:chessever2/widgets/generic_error_widget.dart';
import 'package:chessever2/widgets/scroll_to_top_bus.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:chessever2/widgets/home_top_bar.dart' show PageTitle;
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/widgets/search_no_matches.dart';
import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

const smartEventTabLabels = <String>['About', 'Games', 'Events'];

/// Index of Games in [smartEventTabLabels].
const smartEventGamesTab = 1;

/// Full event view for generated level games — an aggregate of every matching
/// game across broadcasts, not just currently-running events. Renders the
/// familiar About / Games / Events tabbed shell. Games paginate one day
/// at a time ([smartAggregateEventRepositoryProvider]) so first paint is the
/// newest day rather than a multi-thousand-row fetch.
class SmartEventScreen extends ConsumerStatefulWidget {
  const SmartEventScreen({
    required this.request,
    this.initialTab = smartEventGamesTab,
    this.showFilters = true,
    super.key,
  });

  final SmartEventRequest request;

  /// The tab it opens on, an index into [smartEventTabLabels]. A smart event
  /// push names it so its tap always lands on the games it counted.
  final int initialTab;

  /// Whether the header (and the search) offer Filters. Off when the Search
  /// tab opens a smart event: there it is exactly what was searched for, and
  /// the title's tier dropdown still moves its level.
  final bool showFilters;

  @override
  ConsumerState<SmartEventScreen> createState() => _SmartEventScreenState();
}

class _SmartEventScreenState extends ConsumerState<SmartEventScreen>
    with SingleTickerProviderStateMixin {
  static const _tabs = smartEventTabLabels;

  // Default to Games because this surface is opened from a generated games card.
  late int _index = widget.initialTab.clamp(0, _tabs.length - 1);
  late final PageController _page = PageController(initialPage: _index);

  /// The header (title row and tabs) and the floating search scroll away
  /// with the list and come back as it scrolls up (X-style).
  late final ScrollChromeController _chrome = ScrollChromeController(
    vsync: this,
  );

  /// The Games or Events tab's full-page search (Trello #1420), run by the
  /// app's one search mode ([SearchModeHost]): the field takes the header's
  /// place over the same tab, filtered, and one query drives both tabs. It
  /// lives on the screen, not a tab, for that reason. Closing it clears the
  /// query; the filters stay, as they are the smart event's criteria,
  /// applied or discarded on the way out.
  final SearchModeController _search = SearchModeController();

  /// The settled query ('' with no search): the Games tab keys its server
  /// query on it, the Events tab narrows its event cards by it.
  String _query = '';

  /// The page reads [SearchModeController.isSearching] for the tab lock,
  /// the back handling and the lists' end (nothing floats while searching).
  void _onSearchMode() {
    if (mounted) setState(() {});
  }

  void _onQuery(String query) {
    if (query == _query || !mounted) return;
    setState(() => _query = query);
  }

  // Local tier filter: starts from the saved request's tier (its Elo floor,
  // so "GM Rapid" defaults the filter to GM and a 2700 floor to Super GM)
  // and is mutated by the app bar dropdown without leaving the screen.
  late String _tier = _initialTier(widget.request);

  /// In-event dialog filter, owned here (not by the Games tab) so the exit
  /// flow can compare it against the request's generating criteria and offer
  /// to apply + save the overrides. Seeded from those criteria, so the root
  /// filters that created this smart event arrive pre-selected and counted
  /// by the filter-button badge.
  late GameFilter _filter = widget.request.seedGameFilter();

  /// The last applied/saved identity of this smart event. Starts as the
  /// opening request and is re-pointed every time the user confirms an
  /// apply — so dirty-tracking measures against what is actually persisted,
  /// not against the (stale) opening request.
  late SmartEventRequest _baselineRequest = widget.request;
  SavedSmartEventEditor? _editor;
  bool _saving = false;
  bool _confirmingLeave = false;

  final ScrollToTopBus _scrollToTopBus = ScrollToTopBus();

  /// The tier [request] stands for, read from its Elo floor, never from its
  /// name ("Super GM Games" does not start with a tier word): the strongest
  /// tier the floor reaches, 'All' with no floor.
  static String _initialTier(SmartEventRequest request) {
    if (!request.hasEloRange) return 'All';
    return smartTierAtOrBelow(request.minElo)?.name ?? 'All';
  }

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearchMode);
  }

  @override
  void dispose() {
    _search
      ..removeListener(_onSearchMode)
      ..dispose();
    _page.dispose();
    _scrollToTopBus.dispose();
    _chrome.dispose();
    super.dispose();
  }

  /// Set on a tab tap: the pager's spring through the pages between is
  /// not a swipe.
  DateTime? _tabTappedAt;

  void _logTab(int i, String method) {
    if (i < 0 || i >= _tabs.length) return;
    if (method == 'swipe' &&
        _tabTappedAt != null &&
        DateTime.now().difference(_tabTappedAt!) <
            const Duration(milliseconds: 900)) {
      return;
    }
    final tab = _tabs[i].toLowerCase().replaceAll(RegExp(r'[^a-z]+'), '_');
    Telemetry.screenTab(context, 'smart_event_$tab', method: method);
  }

  void _select(int i) {
    if (_index == i) {
      _scrollToTopBus.request();
      return;
    }
    // The tabs only answer with the search closed (it holds its tab), so
    // there is no keyboard to drop here.
    _tabTappedAt = DateTime.now();
    _logTab(i, 'tap');
    _chrome.show();
    setState(() => _index = i);
    // On a real spring, as the header's other motion: a tab tapped while
    // the pages still move turns them toward it, carrying their speed.
    unawaited(_page.springTo(i, context: context));
  }

  /// The no-hits line's way back: empties the field, which the list hears
  /// at once as an empty query. The filters stay: they are the smart
  /// event's own criteria, changed only from Filters.
  void _clearSearchWords() => _search.text.clear();

  /// The request as the user currently sees it: the saved one re-keyed by
  /// the dialog's criteria overrides ([SmartEventRequest
  /// .withGameFilterOverrides]) and the tier dropdown ([SmartEventRequest
  /// .withTierSelection]) so naming, caption, Elo floor and favorite
  /// identity all follow the overridden config. The Games / Events tabs
  /// load through [SmartEventRequest.withNeutralEloRange] and carry the
  /// selected tier threshold in the query filter instead, so any tier —
  /// including ones BELOW the saved floor — can actually fetch its games.
  SmartEventRequest get _effectiveRequest {
    var updated = _baselineRequest.withGameFilterOverrides(_filter);
    if (_tier != _initialTier(_baselineRequest)) {
      updated = updated.withTierSelection(_tier);
    }
    return updated;
  }

  /// Whether the user diverged from the criteria this smart event was
  /// generated from — the dimensions a smart event is keyed on (tier
  /// threshold, live/completed state, time control, opening). Result / year /
  /// OTB-online / sort tweaks are view-only narrowing and never dirty the
  /// config.
  bool get _isConfigDirty {
    final seed = _baselineRequest.seedGameFilter();
    return _tier != _initialTier(_baselineRequest) ||
        _filter.live != seed.live ||
        _filter.timeControl != seed.timeControl ||
        _filter.eco != seed.eco;
  }

  // Overrides stay local until the user confirms them on the way out (back
  // navigation or the save button) — nothing is persisted while exploring.
  void _setTier(String tier) {
    if (_tier == tier) return;
    setState(() => _tier = tier);
  }

  void _setFilter(GameFilter filter) {
    if (_filter == filter) return;
    setState(() => _filter = filter);
  }

  /// Persists the overridden config: when this smart event is saved,
  /// rewrites the favorite row to the re-keyed request (identity embeds the
  /// Elo floor, and even an identity-stable change must refresh the stored
  /// criteria metadata). The Today and Current filters are the reader's own
  /// and stay as they are: no smart event is drawn from them any more.
  Future<bool> _applyConfigChanges() async {
    if (_saving) return false;
    final updated = _effectiveRequest;
    final editor = _editor ??= SavedSmartEventEditor(
      ProviderScope.containerOf(context, listen: false),
    );
    setState(() => _saving = true);
    try {
      await editor.apply(_baselineRequest, updated);
      if (mounted) setState(() => _baselineRequest = updated);
      return true;
    } catch (error) {
      if (mounted) {
        showAppSnack(context, error.toString(), tone: AppSnackTone.danger);
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Back navigation with a dirty config: confirm that the new configuration
  /// gets applied + saved, or let the user discard it and leave as-is.
  /// Dismissing the dialog (tap outside) stays on the screen.
  Future<void> _confirmLeaveWithChanges() async {
    if (_saving || _confirmingLeave) return;
    _confirmingLeave = true;
    try {
      final navigator = Navigator.of(context);
      final confirmed = await showSmoothConfirmDialog(
        context: context,
        title: 'Apply changes?',
        message: _editor?.recoveryRequired == true
            ? 'The previous save is incomplete. Retry to recover and save it. Stay here to manage Starred Smart Events.'
            : 'You changed the filters this smart event was built from. '
                  'Leaving will apply and save the new configuration.',
        confirmText: 'Apply & leave',
        cancelText: _editor?.recoveryRequired == true ? 'Stay' : 'Discard',
      );
      if (!mounted || confirmed == null) return;
      if (!confirmed && _editor?.recoveryRequired == true) return;
      if (confirmed && !await _applyConfigChanges()) return;
      if (!mounted) return;
      navigator.pop();
    } finally {
      _confirmingLeave = false;
    }
  }

  /// The criteria this smart event stands for, as the list's filter: its
  /// own level, time control, status and opening, which it opens with.
  GameFilter get _baselineCriteria {
    final seed = _baselineRequest.seedGameFilter();
    return _mergeTierIntoFilter(seed, _initialTier(_baselineRequest)) ?? seed;
  }

  /// The criteria the list is narrowed by now, the title's tier included.
  GameFilter get _currentCriteria =>
      _mergeTierIntoFilter(_filter, _tier) ?? _filter;

  /// How many criteria the reader changed from the ones this smart event
  /// opened with (or was last saved with), the tier picked in the title
  /// dropdown included. A preset or an opening opens with a clean Filters:
  /// its own level or opening is what it is, not a filter on it.
  int get _changedCriteria =>
      _currentCriteria.changedFilterCount(_baselineCriteria);

  /// [_changedCriteria] plus any sort: worn by Filters, in the header and in
  /// the search alike.
  int get _criteriaCount => _changedCriteria + _currentCriteria.activeSortCount;

  /// Every dimension is offered — including the ones that GENERATED this
  /// smart event, which arrive pre-selected (seeded on the screen state) and
  /// act as overrides of the event's config, applied + saved on confirmed
  /// exit.
  Future<void> _openFilterDialog() async {
    final result = await showGameFilterDialog(
      context: context,
      // Level mirrors the app bar tier dropdown — seed it from the current
      // tier so both override surfaces present one config.
      currentFilter: _filter.copyWith(minRating: _tierFloor(_tier)),
      // The smart event's own tiers, Super GM included, so a 2700 floor
      // comes back as 2700 instead of settling on GM.
      levelTiers: kSmartEventRatingTiers,
      showSortSection: _index == 1,
      // Color filters by a target player's color; this aggregate has no
      // target player, so the section would be inert.
      showColorFilter: false,
      // Smart events aggregate ongoing broadcasts — every game is from the
      // current year, so a year range is redundant.
      showYearFilter: false,
    );
    if (result != null && mounted) {
      // The Level pick routes back into the tier dropdown (single owner of
      // the Elo dimension); the threshold is re-merged per query by
      // [_mergeTierIntoFilter]. The dialog offers no opening, so the
      // opening this smart event is built on stays as it was.
      _setFilter(
        result.copyWith(
          minRating: GameFilter.defaultMinRating,
          eco: _filter.eco,
        ),
      );
      _setTier(_tierForMinRating(result.minRating));
    }
  }

  @override
  Widget build(BuildContext context) {
    inAppMessageRoutes.identify(context, 'smart-event');
    final searching = _search.isSearching;
    final searchHint = _index == 2 ? 'Search events' : 'Search games';

    // While a search's words narrow the tabs, the list they narrowed stays
    // loaded: clearing the field or closing the search puts it back at
    // once, where the reader left it, instead of fetching it again.
    if (_query.isNotEmpty) {
      ref.watch(
        smartAggregateEventRepositoryProvider(
          SmartEventGamesQuery(
            request: widget.request.withNeutralEloRange(),
            filter: _mergeTierIntoFilter(_filter, _tier),
          ),
        ).select((_) => true),
      );
    }

    return _SmartEventRequestScope(
      request: widget.request,
      child: _SmartTierFilterScope(
        tier: _tier,
        onTierChanged: _setTier,
        filter: _filter,
        onFilterChanged: _setFilter,
        changedCriteria: _changedCriteria,
        tabIndex: _index,
        searchQuery: _query,
        searching: searching,
        onClearSearch: _clearSearchWords,
        child: PopScope(
          // A dirty config intercepts the pop (back button, system back,
          // swipe-back) so the changes can be confirmed-applied or
          // discarded. While searching, back belongs to the search: the
          // host's own PopScope, registered after this one (it sits inside
          // it), closes it, so this one lets it through.
          canPop: searching || (!_isConfigDirty && !_saving),
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || _search.isSearching || !_isConfigDirty) return;
            _confirmLeaveWithChanges();
          },
          child: SearchModeHost(
            controller: _search,
            chrome: _chrome,
            // Every settled query is a server-side search across ALL games
            // of the included events: not one per keystroke.
            debounce: const Duration(milliseconds: 350),
            onQuery: _onQuery,
            child: Scaffold(
              backgroundColor: context.colors.background,
              // In the thumb's reach where the pinned search row used to
              // sit (Trello #1420). The host hides it while searching and
              // flies the glass back into it on close.
              floatingActionButton: SlidingFabs(
                controller: _chrome,
                child: _SmartEventFabs(tabIndex: _index),
              ),
              body: SafeArea(
                // The top inset is the shared header's own (below).
                top: false,
                bottom: false,
                child: AbsorbPointer(
                  absorbing: _saving,
                  child: Stack(
                    fit: StackFit.passthrough,
                    children: [
                      Column(
                        children: [
                          // Every page's back row starts here, so the chevron
                          // sits at one height across pages and in the search.
                          SizedBox(
                            height: MediaQuery.viewPaddingOf(context).top + 4.h,
                          ),
                          // Folds up under the status bar as the list scrolls
                          // down, comes back as it scrolls up.
                          CollapsingChrome(
                            controller: _chrome,
                            child: SearchModeHeaderSlot(
                              header: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _AppBar(
                                    request: _effectiveRequest,
                                    savedRequest: _baselineRequest,
                                    isDirty: _isConfigDirty,
                                    onApplyChanges: _applyConfigChanges,
                                    criteriaCount: _criteriaCount,
                                    onFilters: _openFilterDialog,
                                    showFilters: widget.showFilters,
                                  ),
                                  SizedBox(height: 8.h),
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: SearchHeaderMetrics.gutter,
                                    ),
                                    child: SegmentedSwitcher(
                                      dotScope: 'smart_event.tab',
                                      height: SegmentedSwitcher.standardHeight(
                                        context,
                                      ),
                                      options: _tabs,
                                      initialSelection: _index,
                                      currentSelection: _index,
                                      onSelectionChanged: _select,
                                      notifyOnReselect: true,
                                    ),
                                  ),
                                  SizedBox(
                                    height: SearchHeaderMetrics.bottomGap,
                                  ),
                                ],
                              ),
                              search: SearchModeHeader(
                                hintText: searchHint,
                                closeKey: const ValueKey(
                                  'smart_event_search_close',
                                ),
                                // The list's own controls, as the header draws
                                // them: the layout toggle, then Filters on the
                                // gutter, shared with the header's (it holds
                                // still through the morph). Without Filters in
                                // the header there is none here either: the two
                                // are one shared glyph.
                                trailing: [
                                  const SmartEventGamesLayoutButton(),
                                  if (widget.showFilters)
                                    SearchModeShared(
                                      id: SearchModeFilterButton,
                                      child: SearchModeFilterButton(
                                        key: const ValueKey(
                                          'smart_event_search_filters',
                                        ),
                                        count: _criteriaCount,
                                        onTap: _openFilterDialog,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: ScrollChromeRegion(
                              controller: _chrome,
                              child: ScrollToTopScope(
                                bus: _scrollToTopBus,
                                child: PageView(
                                  controller: _page,
                                  // Searching holds the tab: the search belongs
                                  // to it.
                                  physics: _search.pagePhysics(),
                                  onPageChanged: (i) {
                                    if (_index != i) _logTab(i, 'swipe');
                                    if (_index != i) _chrome.show();
                                    setState(() => _index = i);
                                  },
                                  children: const [
                                    _AboutTab(),
                                    _GamesTab(),
                                    _EventsTab(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Carries the screen's tier filter, the dialog filter and the active tab
/// index down to the app bar and tab content. The dropdown writes through
/// [onTierChanged], the Games tab's filter dialog through [onFilterChanged];
/// the Games/Events tabs read [tier] + [filter] to filter what they
/// render. The app bar hides the dropdown when [tabIndex] is 0 (About) since
/// the About tab summarizes the saved aggregate, not a filtered view.
class _SmartTierFilterScope extends InheritedWidget {
  const _SmartTierFilterScope({
    required this.tier,
    required this.onTierChanged,
    required this.filter,
    required this.onFilterChanged,
    required this.changedCriteria,
    required this.tabIndex,
    required this.searchQuery,
    required this.searching,
    required this.onClearSearch,
    required super.child,
  });

  final String tier;
  final ValueChanged<String> onTierChanged;
  final GameFilter filter;
  final ValueChanged<GameFilter> onFilterChanged;

  /// How many criteria the reader changed from the ones the smart event
  /// opened with ([_SmartEventScreenState._changedCriteria]).
  final int changedCriteria;
  final int tabIndex;

  /// Committed (debounced) text of the screen-level search field. The Games
  /// tab keys its server query on it; the Events tab uses the same query to
  /// narrow its event cards.
  final String searchQuery;

  /// The full-page search is open: nothing floats over the lists, so they
  /// end clear of the home indicator only.
  final bool searching;

  /// Empties the search's words, from a list's no-hits line.
  final VoidCallback onClearSearch;

  /// Whether the reader narrowed the list: words searched, or a criterion
  /// changed from the ones it opened with. An untouched GM or opening
  /// smart event with nothing to show says so plainly, not "no matches".
  bool get narrowed => searchQuery.isNotEmpty || changedCriteria > 0;

  static _SmartTierFilterScope of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_SmartTierFilterScope>();
    assert(scope != null, '_SmartTierFilterScope was not found');
    return scope!;
  }

  @override
  bool updateShouldNotify(_SmartTierFilterScope oldWidget) {
    return tier != oldWidget.tier ||
        filter != oldWidget.filter ||
        changedCriteria != oldWidget.changedCriteria ||
        tabIndex != oldWidget.tabIndex ||
        searchQuery != oldWidget.searchQuery ||
        searching != oldWidget.searching;
  }
}

/// The smart event's floating search (Trello #1420): on Games and Events,
/// the two tabs the one query narrows; About has nothing to search. Under
/// the page's [SearchModeHost] it hands off: the tap opens the search and
/// its glass flies into the field, back again on close. The criteria count
/// is worn by Filters in the header, so the button does not repeat it.
class _SmartEventFabs extends StatelessWidget {
  const _SmartEventFabs({required this.tabIndex});

  final int tabIndex;

  @override
  Widget build(BuildContext context) {
    // Every page's composition ([InkFabStack]), even for one button; the
    // lists end clear of its reach ([InkFabStack.reach]).
    return InkFabStack(
      children: [
        if (tabIndex != 0)
          SearchInkFab(
            key: const ValueKey('smart_event_search_fab'),
            label: tabIndex == 2 ? 'Search events' : 'Search games',
          ),
      ],
    );
  }
}

/// The row a Games or Events list keeps while more can load: one height
/// whether the next page is loading (its spinner) or not, so the list never
/// changes length at the page point. A list that grew or shrank there would
/// read to the scroll chrome as the reader scrolling, and tug the bars.
class _PageSlot extends StatelessWidget {
  const _PageSlot({required this.loading});

  final bool loading;

  static const double _spinner = 20;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('smart_event_page_slot'),
      height: 32.h + _spinner,
      child: loading
          ? const Center(
              child: SizedBox.square(
                dimension: _spinner,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : null,
    );
  }
}

/// In [_PageSlot]'s place when a Repertoire feed's read of an older day
/// failed: what went wrong, in the app's words, and the one way on. The days
/// already loaded stay above it.
class _PageRetry extends StatelessWidget {
  const _PageRetry({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      key: const ValueKey('smart_event_page_retry'),
      padding: EdgeInsets.fromLTRB(8.w, 4.h, 8.w, 12.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTypography.textSmMedium.copyWith(
              color: colors.textSecondary,
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: colors.accentText,
              minimumSize: const Size(64, 44),
              textStyle: AppTypography.textSmBold,
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// Where a gated Repertoire feed's preview stops ([RepertoireSmartEventGames
/// .premiumGated]): the last cards fade into the page, then the lock, what
/// is left, and the one way on, the paywall with its watch-an-ad choice.
/// Drawn as the Explorer's own Premium stop is.
class _RepertoireUnlockRow extends StatelessWidget {
  const _RepertoireUnlockRow({required this.onUnlock, required this.fade});

  final VoidCallback onUnlock;

  /// The list's side gutter: the fade reaches across the cards' full width.
  final double fade;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fadeHeight = 96.h;
    return Stack(
      key: const ValueKey('repertoire_unlock_row'),
      clipBehavior: Clip.none,
      children: [
        // Over the last cards, painted after them: they fade into the page.
        Positioned(
          top: -fadeHeight,
          left: -fade,
          right: -fade,
          height: fadeHeight,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colors.background.withValues(alpha: 0),
                    colors.background,
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16.sp, 4.h, 16.sp, 24.h),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 360.w),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 24.ic,
                    color: colors.textSecondary,
                  ),
                  SizedBox(height: 10.sp),
                  Text(
                    'More games are waiting',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 13.f,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 4.sp),
                  Text(
                    'Watch an ad or upgrade to open these games and see '
                    'all of them.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 11.f,
                      height: 1.3,
                    ),
                  ),
                  SizedBox(height: 14.sp),
                  FilledButton(
                    key: const ValueKey('repertoire_unlock_games'),
                    onPressed: onUnlock,
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.brand,
                      foregroundColor: colors.inkOnAccent,
                      minimumSize: Size(0, 44.sp),
                      padding: EdgeInsets.symmetric(horizontal: 20.sp),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8.br),
                      ),
                      textStyle: TextStyle(
                        fontSize: 14.f,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Unlock all games'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Keeps what a Repertoire feed's reader is looking at in place when a
/// refresh merges games in above it.
///
/// Before the build that carries the change, [capture] notes where the rows
/// on screen sit in the list. On the list's next layout, the first of them
/// still listed decides: the scroll offset moves by however far that row
/// moved, in the same frame ([_RenderAnchorSliver]). At the top of the list
/// nothing is held, so new games arrive in view.
class _RepertoireScrollAnchor {
  /// The row showing each game id, or a day header's `h:` key.
  final Map<String, _RenderAnchorProbe> _probes = {};
  _RenderAnchorSliver? _list;

  /// Rows on screen at [capture], top first: an id and where its row began.
  List<(String, double)>? _held;

  /// Corrections the list itself asked for since [capture]; they move every
  /// row by the same amount and are not the merge's doing.
  double _listCorrection = 0;

  void _register(_RenderAnchorProbe probe) {
    for (final id in probe.ids) {
      _probes[id] = probe;
    }
  }

  void _unregister(_RenderAnchorProbe probe, List<String> ids) {
    for (final id in ids) {
      if (identical(_probes[id], probe)) _probes.remove(id);
    }
  }

  void capture() {
    final list = _list;
    if (list == null || !list.attached || list.geometry == null) return;
    final top = list.constraints.scrollOffset;
    if (top <= 0) {
      _held = null;
      return;
    }
    final bottom = top + list.constraints.remainingPaintExtent;
    final held = <(String, double)>[];
    for (final MapEntry(key: id, value: probe) in _probes.entries) {
      final offset = probe.offsetIn(list);
      if (offset == null || !probe.hasSize) continue;
      if (offset + probe.size.height <= top || offset >= bottom) continue;
      held.add((id, offset));
    }
    if (held.isEmpty) return;
    held.sort((a, b) => a.$2.compareTo(b.$2));
    _held = held;
    _listCorrection = 0;
    list.markNeedsLayout();
  }

  /// After [list] laid its rows out: how far to move the scroll offset, or
  /// null for nowhere.
  double? _correctionAfterLayout(_RenderAnchorSliver list, double? own) {
    final held = _held;
    if (held == null) return null;
    if (own != null) {
      // The list moves every row first; it lays out again after.
      _listCorrection += own;
      return null;
    }
    _held = null;
    final shift = _listCorrection;
    _listCorrection = 0;
    for (final (id, before) in held) {
      final now = _probes[id]?.offsetIn(list);
      if (now == null) continue;
      final moved = math.max(
        now - before - shift,
        -list.constraints.scrollOffset,
      );
      return moved.abs() > 0.5 ? moved : null;
    }
    return null;
  }
}

/// A Repertoire feed's list: [ListView.builder] whose rows can be held in
/// place by [holder].
class _AnchoredListView extends ListView {
  _AnchoredListView({
    required this.holder,
    super.key,
    super.controller,
    super.scrollCacheExtent,
    super.padding,
    super.physics,
    required super.itemBuilder,
    super.findChildIndexCallback,
    super.itemCount,
  }) : super.builder();

  final _RepertoireScrollAnchor holder;

  @override
  Widget buildChildLayout(BuildContext context) =>
      _AnchorSliver(anchor: holder, sliver: super.buildChildLayout(context));
}

class _AnchorSliver extends SingleChildRenderObjectWidget {
  const _AnchorSliver({required this.anchor, required Widget sliver})
    : super(child: sliver);

  final _RepertoireScrollAnchor anchor;

  @override
  _RenderAnchorSliver createRenderObject(BuildContext context) =>
      _RenderAnchorSliver(anchor);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAnchorSliver renderObject,
  ) => renderObject.anchor = anchor;
}

class _RenderAnchorSliver extends RenderProxySliver {
  _RenderAnchorSliver(this._anchor);

  _RepertoireScrollAnchor _anchor;
  set anchor(_RepertoireScrollAnchor value) {
    if (identical(value, _anchor)) return;
    if (identical(_anchor._list, this)) _anchor._list = null;
    _anchor = value;
    if (attached) _anchor._list = this;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _anchor._list = this;
  }

  @override
  void detach() {
    if (identical(_anchor._list, this)) _anchor._list = null;
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    final correction = _anchor._correctionAfterLayout(
      this,
      geometry!.scrollOffsetCorrection,
    );
    if (correction != null) {
      geometry = SliverGeometry(scrollOffsetCorrection: correction);
    }
  }
}

/// Tells a [_RepertoireScrollAnchor] which games (or which day header) a row
/// of the list shows.
class _AnchorProbe extends SingleChildRenderObjectWidget {
  const _AnchorProbe({
    required this.anchor,
    required this.ids,
    required super.child,
  });

  final _RepertoireScrollAnchor anchor;
  final List<String> ids;

  @override
  _RenderAnchorProbe createRenderObject(BuildContext context) =>
      _RenderAnchorProbe(anchor, ids);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAnchorProbe renderObject,
  ) => renderObject
    ..anchor = anchor
    ..ids = ids;
}

class _RenderAnchorProbe extends RenderProxyBox {
  _RenderAnchorProbe(this._anchor, this._ids);

  _RepertoireScrollAnchor _anchor;
  set anchor(_RepertoireScrollAnchor value) {
    if (identical(value, _anchor)) return;
    if (attached) {
      _anchor._unregister(this, _ids);
      value._register(this);
    }
    _anchor = value;
  }

  List<String> _ids;
  List<String> get ids => _ids;
  set ids(List<String> value) {
    if (listEquals(value, _ids)) return;
    if (attached) _anchor._unregister(this, _ids);
    _ids = value;
    if (attached) _anchor._register(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _anchor._register(this);
  }

  @override
  void detach() {
    _anchor._unregister(this, _ids);
    super.detach();
  }

  /// Where this row begins in [list]'s scroll extent as last laid out, or
  /// null while [list] does not lay it out (kept alive off screen, moved and
  /// not laid out yet, or in another list).
  double? offsetIn(RenderSliver list) {
    if (!attached) return null;
    var dy = 0.0;
    RenderObject node = this;
    while (true) {
      final parent = node.parent;
      if (parent == null) return null;
      final data = node.parentData;
      if (parent is RenderSliverMultiBoxAdaptor) {
        if (!identical(parent.parent, list) ||
            data is! SliverMultiBoxAdaptorParentData ||
            data.keptAlive ||
            data.layoutOffset == null) {
          return null;
        }
        return data.layoutOffset! + dy;
      }
      if (data is BoxParentData) dy += data.offset.dy;
      node = parent;
    }
  }
}

/// Where a Games or Events list ends, as its last row: clear of the home
/// indicator, and of the floating search while it floats. That room gives
/// way on the search's own timeline as the search opens, as on every Games
/// list, so a reader at the very end never sees it jump.
class _ListEnd extends StatelessWidget {
  const _ListEnd();

  @override
  Widget build(BuildContext context) {
    final indicator = MediaQuery.viewPaddingOf(context).bottom;
    return SearchModeListEnd(
      base: 8.h + indicator,
      buttons: InkFabStack.extent(),
    );
  }
}

/// The games layout toggle: the list toolbar's own board-view button (a bare
/// 20pt glyph on a 44pt target, the Filters glyph's size beside it), in the
/// page header and in the search header alike, as every Games list draws it.
class SmartEventGamesLayoutButton extends ConsumerWidget {
  const SmartEventGamesLayoutButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The switcher gives the tap feedback. A button node of its own, so a
    // screen reader never folds it into a neighbour.
    return Semantics(
      container: true,
      child: BoardViewToggleButton(
        onTap: () => ref.read(gamesListViewModeSwitcher).toggleViewMode(),
      ),
    );
  }
}

/// A quiet line along the top of a tab while its list waits for a new
/// query's games, the list it had kept on screen under it: the one sign of
/// the wait, with no spinner or skeleton over the games. The Games lists'
/// own line ([GamesListRefetchLine]), so every surface reads a pending
/// search the same way. Put it in a [Stack] over the list; it takes no
/// room, so nothing moves when it comes or goes.
class _QueryProgress extends StatelessWidget {
  const _QueryProgress({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) => Positioned(
    top: 0,
    left: 0,
    right: 0,
    child: GamesListRefetchLine(active: loading),
  );
}

/// Where a tab's list stands as the search changes what it shows. A
/// search's words start their games from the top; clearing them (the field
/// emptied, or the search closed) puts the list back where the reader left
/// it. Each move lands in the layout of the frame whose games changed, so no
/// frame paints the new games at the old place, and the list is never
/// rebuilt: only its offset moves.
class _QueryScroll {
  final _SettlingScrollController controller = _SettlingScrollController();

  /// The query the list's games are for.
  String _shown = '';
  String get shown => _shown;

  /// Where the list stood when a search's words first changed it.
  double? _before;

  /// The list now shows [query]'s games. Call from the build that puts them
  /// on screen.
  void show(String query) {
    if (query == _shown) return;
    final was = _shown;
    _shown = query;
    if (!controller.hasClients) return;
    if (was.isEmpty) {
      _before = controller.offset;
      controller.settleAt(0);
    } else if (query.isEmpty) {
      final before = _before;
      _before = null;
      if (before != null) controller.settleAt(before);
    } else {
      controller.settleAt(0);
    }
  }

  void dispose() => controller.dispose();
}

/// A list controller that can put its list at an offset during the list's
/// next layout ([settleAt]), before that frame paints. A jump after the
/// frame would paint one frame of the new games at the old offset first.
class _SettlingScrollController extends ScrollController {
  double? _target;

  /// The list has been laid out once at [_target] this frame.
  bool _tried = false;

  /// Puts the list at [offset] (within its content) in this frame's layout.
  /// Dropped if the reader is scrolling it then: their hand wins.
  void settleAt(double offset) {
    if (!hasClients) return;
    final position = this.position;
    if (position is! _SettlingScrollPosition) return;
    _target = offset;
    _tried = false;
    position._relayout();
    // Never carried into a later layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _target = null;
      _tried = false;
    });
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _SettlingScrollPosition(
      owner: this,
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
    );
  }
}

class _SettlingScrollPosition extends ScrollPositionWithSingleContext {
  _SettlingScrollPosition({
    required this.owner,
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  final _SettlingScrollController owner;

  /// Lays the list out again this frame (its viewport listens), so a
  /// target set during the build lands in this frame's layout even when
  /// the games themselves did not change size.
  void _relayout() => notifyListeners();

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final target = owner._target;
    if (target != null) {
      if (activity is! IdleScrollActivity) {
        owner._target = null;
      } else if (!owner._tried && (target - pixels).abs() > 0.5) {
        // The layout-time correction: the viewport lays out again at the
        // target in this same frame. Not clamped to this pass's extent: a
        // lazy list only knows how far it reaches around where it was laid
        // out, which is still the old games' place. Tried once, so the
        // layout always settles.
        owner._tried = true;
        correctPixels(math.max(minScrollExtent, target));
        return false;
      } else {
        owner._target = null;
        // Laid out at the target: within the games it now knows of.
        final double settled = pixels
            .clamp(minScrollExtent, math.max(minScrollExtent, maxScrollExtent))
            .toDouble();
        if (settled != pixels) {
          correctPixels(settled);
          return false;
        }
      }
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}

/// The server-bound filter: the user's dialog filter tightened by the
/// selected tier threshold. The tier travels HERE (not in the request) so
/// switching tiers refetches exactly that floor — including floors below the
/// saved request's Elo floor.
GameFilter? _mergeTierIntoFilter(GameFilter filter, String tier) {
  final floor = _tierFloor(tier);
  var merged = filter;
  if (floor > merged.minRating) {
    merged = merged.copyWith(minRating: floor);
  }
  return merged.hasActiveFilters ? merged : null;
}

/// Tier thresholds keyed off the game's average Elo — the same scalar the
/// smart event pipeline uses to build, filter and sort these events. Every
/// tier is an open-ended floor (CM 2200+ ... Super GM 2700+), from the one
/// table ([kSmartEventTiers]). Product decision (2026-06-11): a closed band
/// like CM 2200–2299 surfaces games nobody asked for; every tier should
/// behave like GM — that level and everything above.
int _tierFloor(String tier) => smartTierFloor(tier);

/// Reverse of [_tierFloor]: maps the filter dialog's Level pick back onto
/// the app bar tier dropdown, keeping the two Elo override surfaces in sync.
/// 2700 stays Super GM.
String _tierForMinRating(int minRating) =>
    smartTierAtOrBelow(minRating)?.name ?? 'All';

bool _gameMatchesTier(GamesTourModel game, String tier) {
  if (tier == 'All') return true;
  final avgElo = smartGameAverageElo(game);
  if (avgElo <= 0) return false;
  return avgElo >= _tierFloor(tier);
}

/// Exposes the tier gate so the reported GM+ boards (2591-2371 and 2521-2440,
/// both averaging 2481) stay excluded no matter how this file is refactored.
@visibleForTesting
bool smartGameMatchesTierForTest(GamesTourModel game, String tier) =>
    _gameMatchesTier(game, tier);

/// The Games and Events lists' scroll keeper ([_QueryScroll]), so a test can
/// drive it under a list of its own: call `show` from the build that puts a
/// query's games on screen.
@visibleForTesting
({ScrollController controller, void Function(String query) show})
smartEventQueryScrollForTest() {
  final keeper = _QueryScroll();
  return (controller: keeper.controller, show: keeper.show);
}

class _AppBar extends ConsumerWidget {
  const _AppBar({
    required this.request,
    required this.savedRequest,
    required this.isDirty,
    required this.onApplyChanges,
    required this.criteriaCount,
    required this.onFilters,
    this.showFilters = true,
  });

  /// The request with the user's current tier + filter overrides folded in.
  final SmartEventRequest request;

  /// The request the screen was opened with — a saved favorite still lives
  /// under THIS identity until the overrides are applied.
  final SmartEventRequest savedRequest;
  final bool isDirty;
  final Future<bool> Function() onApplyChanges;

  /// What narrows the list ([_SmartEventScreenState._criteriaCount]), worn
  /// by Filters here as in the search.
  final int criteriaCount;
  final VoidCallback onFilters;

  /// Filters at the end of the row ([SmartEventScreen.showFilters]).
  final bool showFilters;

  Future<bool> _confirmApplyChanges(BuildContext context) async {
    final confirmed = await showSmoothConfirmDialog(
      context: context,
      title: 'Apply changes?',
      message:
          'Your new filter configuration will be applied and saved to '
          '${request.displayName}.',
      confirmText: 'Apply',
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // While exploring, the star always belongs to the saved identity. Saving
    // migrates that intentional state; a star on unrelated target criteria
    // must never be mistaken for this event's source subscription.
    final savedFavorite = ref.watch(
      smartEventSavedFavoriteProvider(savedRequest.criteriaKey),
    );
    final busy = ref.watch(smartEventMutationBusyProvider);
    final spaceDraft = smartEventSpaceDraft(savedRequest);
    final inSpace = ref.watch(spaceShortcutExistsProvider(spaceDraft.key));

    final menu = Builder(
      builder: (menuContext) => Semantics(
        label: 'More options',
        child: AppBarIcons(
          image: SvgAsset.threeDots,
          boxed: false,
          onTap: () {
            HapticFeedbackService.cardTap();
            unawaited(
              showLibraryContextMenu(
                context: menuContext,
                actions: [
                  if (!isDirty)
                    LibraryMenuAction(
                      icon: inSpace
                          ? Icons.dashboard_customize
                          : Icons.dashboard_customize_outlined,
                      label: inSpace
                          ? 'Remove from My Space'
                          : 'Add to My Space',
                      enabled: !busy,
                      onSelected: () => toggleSpaceShortcut(
                        context: context,
                        ref: ref,
                        draft: spaceDraft,
                      ),
                    ),
                  if (isDirty)
                    LibraryMenuAction(
                      icon: Icons.check_circle_outline_rounded,
                      label: 'Apply changes to ${request.displayName}',
                      enabled: !busy,
                      onSelected: () async {
                        if (await _confirmApplyChanges(context) &&
                            context.mounted) {
                          await onApplyChanges();
                        }
                      },
                    ),
                  LibraryMenuAction(
                    icon: savedFavorite == null
                        ? Icons.star_outline_rounded
                        : Icons.star_rounded,
                    label: savedFavorite == null
                        ? 'Star saved event'
                        : 'Unstar saved event / stop notifications',
                    enabled: !busy,
                    onSelected: () => toggleSmartEventFavorite(
                      context: context,
                      request: savedRequest,
                    ),
                  ),
                  LibraryMenuAction(
                    icon: Icons.notifications_outlined,
                    label: 'Starred Smart Events',
                    onSelected: () => openStarredSmartEvents(context),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    // The back row every page shares (SearchHeaderMetrics): the chevron at
    // the leading inset, exactly where the search header's sits, and
    // Filters last, on the gutter, as on every page's header. Bare glyphs
    // (Trello #1420): no tile behind the toggle, the ⋮ or Filters.
    return SizedBox(
      height: _TitleSelector.rowHeight(context),
      child: NavigationToolbar(
        // The title centres on the screen while it fits between the two
        // sides, and slides off centre rather than truncating when it is
        // long (the saved name on About).
        middleSpacing: 8,
        leading: Padding(
          padding: EdgeInsetsDirectional.only(
            start: SearchHeaderMetrics.leadingInset,
          ),
          // Pops through maybePop, so the screen's PopScope can intercept
          // a dirty config and offer to apply + save it.
          child: const Center(widthFactor: 1, child: PageBackButton()),
        ),
        middle: _AppBarTitle(request: request),
        trailing: Padding(
          padding: EdgeInsetsDirectional.only(
            end: math.max(
              0.0,
              SearchHeaderMetrics.gutter - SearchHeaderMetrics.trailingReach,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SmartEventGamesLayoutButton(),
              menu,
              // Reachable without opening the search, and last, on the
              // gutter, as the search header carries it: one glyph that
              // holds still as the search opens and closes.
              if (showFilters)
                SearchModeShared(
                  id: SearchModeFilterButton,
                  child: SearchModeFilterButton(
                    key: const ValueKey('smart_event_filters'),
                    count: criteriaCount,
                    onTap: onFilters,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tab-aware app bar title.
///
/// About tab (index 0): plain static label — the saved request's display
/// name — since the About tab summarizes the aggregate that was actually
/// saved, not a filtered slice.
///
/// Games / Events tabs: the stadium-chip dropdown, which writes the
/// selected tier into [_SmartTierFilterScope] so the visible games / events
/// re-filter without leaving the screen.
class _AppBarTitle extends StatelessWidget {
  const _AppBarTitle({required this.request});

  final SmartEventRequest request;

  @override
  Widget build(BuildContext context) {
    final scope = _SmartTierFilterScope.of(context);

    if (scope.tabIndex == 0) {
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        // Named in the one title voice every pushed page shares.
        child: PageTitle(
          request.displayName,
          key: const ValueKey('smart_title_static'),
        ),
      );
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: _TitleSelector(
        key: const ValueKey('smart_title_dropdown'),
        selectedTier: scope.tier,
        onSelected: scope.onTierChanged,
      ),
    );
  }
}

/// Stadium-chip dropdown that swaps the active tier filter (Super GM / GM /
/// IM / FM / CM, from [kSmartEventTiers]) for the current screen. Visual
/// language matches the regular event view's [CategoryDropdown] —
/// shimmer-bordered chip when closed, kPrimary tint when open, scale + fade
/// overlay panel.
class _TitleSelector extends StatefulWidget {
  const _TitleSelector({
    required this.selectedTier,
    required this.onSelected,
    super.key,
  });

  final String selectedTier;
  final ValueChanged<String> onSelected;

  /// The chip's padding around its one line.
  static EdgeInsets get chipPadding =>
      EdgeInsets.symmetric(horizontal: 14.sp, vertical: 8.sp);

  /// The chip's edge, which a [Container] adds to its padding.
  static const double chipBorder = 1;

  /// The header's back row: the back button's target, or the title as the
  /// reader's text size draws it (this chip, or the saved name on About),
  /// whichever is taller. The row needs a height of its own because it
  /// centres the title on the screen ([NavigationToolbar]).
  static double rowHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle style) =>
        scaler.scale(style.fontSize ?? 14) * (style.height ?? 1.2);
    final chip =
        chipPadding.vertical +
        2 * chipBorder +
        line(AppTypography.textSmMedium);
    final name = line(AppTypography.textMdMedium);
    return math
        .max(SearchHeaderMetrics.rowHeight, math.max(chip, name))
        .ceilToDouble();
  }

  @override
  State<_TitleSelector> createState() => _TitleSelectorState();
}

class _TitleSelectorState extends State<_TitleSelector>
    with TickerProviderStateMixin {
  late final AnimationController _shimmerController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  )..repeat();

  _TierPanel? _panel;

  /// Panels folding shut after a close: each takes itself away when its
  /// fold is done, or with the chip if the chip leaves first.
  final Set<_TierPanel> _folding = <_TierPanel>{};
  bool _isOpen = false;

  @override
  void dispose() {
    _removeOverlay();
    _shimmerController.dispose();
    super.dispose();
  }

  static final _tierOptions = <String>[
    for (final tier in kSmartEventTiers) tier.name,
  ];

  /// Takes every panel away now, folding or not.
  void _removeOverlay() {
    _panel?.dispose();
    _panel = null;
    for (final panel in _folding) {
      panel.dispose();
    }
    _folding.clear();
  }

  void _dropFolded(_TierPanel panel) {
    _folding.remove(panel);
    panel.dispose();
  }

  void _open() {
    if (_isOpen) return;
    // The chip is laid out, so the panel goes in now, in the frame the chip
    // turns open, rather than one frame later.
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return;
    HapticFeedbackService.selection();
    final overlayState = Overlay.of(context);
    final triggerSize = renderBox.size;
    final overlayBox = overlayState.context.findRenderObject() as RenderBox;
    final triggerOffset = overlayBox.globalToLocal(
      renderBox.localToGlobal(Offset.zero),
    );
    final screenSize = MediaQuery.of(context).size;
    // A panel still folding from the last close gives way to the new one.
    _removeOverlay();

    final closing = ValueNotifier<bool>(false);
    late final _TierPanel panel;
    final entry = OverlayEntry(
      builder: (_) => WindowMetricsDismissal(
        // The window changed: the panel no longer hangs from the chip.
        onChanged: () => _close(instant: true),
        child: _TierOverlay(
          closing: closing,
          onFolded: () => _dropFolded(panel),
          triggerSize: triggerSize,
          triggerOffset: triggerOffset,
          screenWidth: screenSize.width,
          options: _tierOptions,
          currentTier: widget.selectedTier,
          onDismiss: _close,
          onSelect: _onSelect,
        ),
      ),
    );
    panel = _panel = _TierPanel(entry, closing);
    overlayState.insert(entry);
    _shimmerController.stop();
    setState(() => _isOpen = true);
  }

  /// Folds the panel shut into the chip, like every anchored menu
  /// ([GlassFold]); the chip turns closed at once and the page under the
  /// folding panel already takes taps. [instant] takes it away now.
  void _close({bool instant = false}) {
    if (!_isOpen) return;
    final panel = _panel;
    _panel = null;
    if (panel != null) {
      if (instant) {
        panel.dispose();
      } else {
        _folding.add(panel);
        panel.fold();
      }
    }
    if (!mounted) return;
    setState(() => _isOpen = false);
    _shimmerController.repeat();
  }

  void _onSelect(String next) {
    HapticFeedbackService.selection();
    _close();
    if (next != widget.selectedTier) widget.onSelected(next);
  }

  String _triggerLabel() {
    // Every tier is an open-ended threshold, so each gets the "+"; the
    // strongest has nothing above it and reads as itself.
    final tier = widget.selectedTier;
    if (tier == 'All' || tier == kSmartEventTiers.first.name) return tier;
    return '$tier+';
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _isOpen ? _close() : _open(),
      // The shimmer never stops. The painter repaints itself from the
      // controller and the boundary keeps the rest of the screen out of it.
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _isOpen
              ? null
              : FluidShimmerPainter(
                  progress: _shimmerController,
                  shimmerColor: kPrimaryColor.withValues(alpha: 0.4),
                  borderRadius: 14.br,
                ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: _TitleSelector.chipPadding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14.br),
              color: _isOpen
                  ? kPrimaryColor.withValues(alpha: 0.15)
                  : context.colors.textPrimary.withValues(alpha: 0.06),
              border: Border.all(
                color: _isOpen
                    ? context.colors.accentText.withValues(alpha: 0.4)
                    : context.colors.textPrimary.withValues(alpha: 0.12),
                width: _TitleSelector.chipBorder,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _triggerLabel(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmMedium.copyWith(
                      color: _isOpen
                          ? context.colors.accentText
                          : context.colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                SizedBox(width: 6.sp),
                AnimatedRotation(
                  turns: _isOpen ? 0.5 : 0,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18.ic,
                    color: _isOpen
                        ? context.colors.accentText
                        : context.colors.textPrimary.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An open tier panel: its overlay entry and the switch that folds it.
class _TierPanel {
  _TierPanel(this.entry, this._closing);

  final OverlayEntry entry;
  final ValueNotifier<bool> _closing;
  bool _disposed = false;

  /// Folds the panel shut; it is dropped once the fold is done.
  void fold() {
    if (!_disposed) _closing.value = true;
  }

  /// Takes the panel away now (safe from a dispose: removing during a frame
  /// defers the overlay's rebuild to the end of it).
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    entry.remove();
    entry.dispose();
    _closing.dispose();
  }
}

/// Floating panel anchored under [_TitleSelector]'s chip: the popover
/// glass ([GlassPopoverLayer]), scaled in from the top on the anchored
/// menus' spring with every row drawn from the first frame and folded shut
/// back into the chip on close, over their dim with the chip left lit,
/// kPrimary check mark on the active tier.
class _TierOverlay extends StatelessWidget {
  const _TierOverlay({
    required this.closing,
    required this.onFolded,
    required this.triggerSize,
    required this.triggerOffset,
    required this.screenWidth,
    required this.options,
    required this.currentTier,
    required this.onDismiss,
    required this.onSelect,
  });

  /// Turns true to fold the panel shut; [onFolded] once it has.
  final ValueListenable<bool> closing;
  final VoidCallback onFolded;
  final Size triggerSize;
  final Offset triggerOffset;
  final double screenWidth;
  final List<String> options;
  final String currentTier;
  final VoidCallback onDismiss;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final panelWidth = (screenWidth - 32.w).clamp(220.0, 320.w);
    final leftOffset = (screenWidth - panelWidth) / 2;
    final topOffset = triggerOffset.dy + triggerSize.height + 8.sp;

    return GlassPopoverLayer(
      left: leftOffset,
      top: topOffset,
      onDismiss: onDismiss,
      closing: closing,
      onClosed: onFolded,
      // The chip stays lit, readable as what the panel hangs from.
      hole: RRect.fromRectAndRadius(
        triggerOffset & triggerSize,
        Radius.circular(14.br),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: GlassPopoverPanel(
          width: panelWidth,
          constraints: BoxConstraints(
            maxHeight:
                (MediaQuery.sizeOf(context).height -
                        MediaQuery.paddingOf(context).bottom -
                        topOffset -
                        12)
                    .clamp(0.0, double.infinity),
          ),
          borderRadius: BorderRadius.circular(16.br),
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.symmetric(vertical: 6.sp),
            children: [
              for (var i = 0; i < options.length; i++)
                _TierOptionRow(
                  tier: options[i],
                  isSelected: options[i] == currentTier,
                  onTap: () => onSelect(options[i]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TierOptionRow extends StatelessWidget {
  const _TierOptionRow({
    required this.tier,
    required this.isSelected,
    required this.onTap,
  });

  final String tier;
  final bool isSelected;
  final VoidCallback onTap;

  String get _displayLabel => smartTierNamed(tier)?.longLabel ?? 'All games';

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 12.sp),
        color: isSelected
            ? kPrimaryColor.withValues(alpha: 0.10)
            : Colors.transparent,
        child: Row(
          children: [
            Expanded(
              child: Text(
                _displayLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.textSmMedium.copyWith(
                  color: isSelected
                      ? context.colors.accentText
                      : context.colors.textPrimary,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            if (isSelected)
              Icon(
                Icons.check_rounded,
                size: 18.ic,
                color: context.colors.accentText,
              ),
          ],
        ),
      ),
    );
  }
}

class _SmartEventRequestScope extends InheritedWidget {
  const _SmartEventRequestScope({required this.request, required super.child});

  final SmartEventRequest request;

  static SmartEventRequest of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_SmartEventRequestScope>();
    assert(scope != null, 'SmartEventRequestScope was not found');
    return scope!.request;
  }

  @override
  bool updateShouldNotify(_SmartEventRequestScope oldWidget) {
    return request != oldWidget.request;
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({this.message = noGamesNow, super.key});

  static const noGamesNow = 'No games right now';

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32.sp),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.sports_esports_outlined,
              size: 40.sp,
              color: context.colors.textPrimaryMuted,
            ),
            SizedBox(height: 12.h),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTypography.textSmMedium.copyWith(
                color: context.colors.textPrimaryMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The side margin of the smart event's game lists, as the event page's
/// Games list has it.
double _listInset() => ResponsiveHelper.adaptive(phone: 16.sp, tablet: 24.sp);

/// Full-tab shimmer for a tab's first load only (nothing loaded yet to keep
/// on screen) — same padding as the loaded list so swapping in the real
/// cards doesn't shift layout. A later query keeps its list on screen under
/// [_QueryProgress] instead.
class _GamesShimmerList extends StatelessWidget {
  const _GamesShimmerList({super.key});

  @override
  Widget build(BuildContext context) {
    final inset = _listInset();
    return ListView(
      padding: EdgeInsets.fromLTRB(inset, 8.sp, inset, 24.sp),
      physics: const NeverScrollableScrollPhysics(),
      children: const [_GameCardShimmerColumn(cardCount: 8)],
    );
  }
}

/// Shimmer game-card placeholders — the mock-card technique from
/// TourLoadingWidget, for [_GamesShimmerList].
class _GameCardShimmerColumn extends StatelessWidget {
  const _GameCardShimmerColumn({this.cardCount = 6});

  final int cardCount;

  @override
  Widget build(BuildContext context) {
    final mockPlayer = PlayerCard(
      name: 'name',
      federation: 'federation',
      title: 'title',
      rating: 0,
      countryCode: 'USA',
      team: 'team',
    );
    final mockGame = GamesTourModel(
      roundId: 'roundId',
      tourId: 'tourId',
      gameId: 'gameId',
      whitePlayer: mockPlayer,
      blackPlayer: mockPlayer,
      whiteTimeDisplay: 'whiteTimeDisplay',
      blackTimeDisplay: 'blackTimeDisplay',
      whiteClockCentiseconds: 180000,
      blackClockCentiseconds: 180000,
      gameStatus: GameStatus.whiteWins,
    );
    return Column(
      children: [
        for (var i = 0; i < cardCount; i++)
          SkeletonWidget(
            ignoreContainers: true,
            child: Padding(
              padding: EdgeInsets.only(bottom: 12.sp),
              child: GameCard(
                onTap: () {},
                matchComparison: MatchWithComparison(
                  game: mockGame,
                  comparison: MatchComparison.sameOrder,
                ),
                onPinToggle: (_) {},
                pinnedIds: const [],
              ),
            ),
          ),
      ],
    );
  }
}

/// The request every Repertoire feed reads under. Which games it holds is
/// its match's to say, so the request names no opening.
SmartEventRequest _repertoireRequest() => SmartEventRequest(
  source: SmartEventSource.forYou,
  tierLabel: 'My Repertoire',
  titleSuffix: '',
  minElo: GameFilter.defaultMinRating,
  maxElo: GameFilter.absoluteMaxRating,
  caption: '',
  countSingular: 'game',
  countPlural: 'games',
  events: const [],
);

/// The query [RepertoireSmartEventGames] reads for the same [filter] and
/// [match]. Watch [smartAggregateEventRepositoryProvider] with it to show
/// the feed's state outside its list (a failed older page, a server that
/// answers by ECO code alone), or to call `loadMore` and `refresh` on its
/// notifier.
SmartEventGamesQuery repertoireFeedQuery({
  required GameFilter filter,
  required RepertoireMatch match,
}) => SmartEventGamesQuery(
  request: _repertoireRequest().withNeutralEloRange(),
  filter: _mergeTierIntoFilter(filter.copyWith(eco: GameEcoFilter.all), 'All'),
  repertoire: match,
);

/// Reuses the Smart Event game rows, date pagination, live updates and Board
/// navigation without its public event header, starring or share actions.
///
/// The games are the ones [match] matches, by position or ECO code: the
/// whole repertoire's match, or one entry's. While [active] and on screen,
/// the feed reads its newest days again about every 30 seconds, when the app
/// resumes and when the UTC day turns.
class RepertoireSmartEventGames extends StatelessWidget {
  const RepertoireSmartEventGames({
    required this.filter,
    required this.match,
    this.active = true,
    this.emptyMessage = 'No games have reached your repertoire yet.',
    this.footer,
    this.narrowable = true,
    this.replayFens = const [],
    this.premiumGated = false,
    super.key,
  });

  /// The reader's view controls: sort, rating, result, time control. Its ECO
  /// part is not read; [match] decides which games are listed.
  final GameFilter filter;

  final RepertoireMatch match;

  /// False while the feed is built but not seen, such as a tab the reader is
  /// not on: it stops refreshing itself, its cards hold no live stream and
  /// nothing in it animates.
  final bool active;

  /// What the list says when no game matches and the reader narrowed
  /// nothing.
  final String emptyMessage;

  /// The list's last row once every day is loaded, also under
  /// [emptyMessage]: the way on from the feed, such as one entry's older
  /// games.
  final Widget? footer;

  /// False where the page hides the feed's layout and filters: an empty
  /// list then says [emptyMessage] whatever filters are saved, never "No
  /// matching games" with nothing on screen to change them.
  final bool narrowable;
  final List<String> replayFens;

  /// The feed holds Premium games (a saved opening's). Without Premium
  /// access, a rewarded window included ([premiumAccessProvider]), it shows
  /// its first [kRepertoireFreePreviewGames] games and then its unlock row;
  /// opening a game, or scrolling on past the last one, opens the paywall
  /// with the watch-an-ad choice ([repertoirePremiumPromptProvider]).
  final bool premiumGated;

  @override
  Widget build(BuildContext context) {
    final view = filter.copyWith(eco: GameEcoFilter.all);
    return _SmartEventRequestScope(
      request: _repertoireRequest(),
      child: _SmartTierFilterScope(
        tier: 'All',
        onTierChanged: (_) {},
        filter: view,
        onFilterChanged: (_) {},
        changedCriteria: narrowable ? view.activeFilterCount : 0,
        tabIndex: smartEventGamesTab,
        searchQuery: '',
        // This route has no floating search button to leave clearance for.
        searching: true,
        onClearSearch: () {},
        child: _GamesTab(
          isRepertoire: true,
          repertoire: match,
          replayFens: replayFens,
          refreshActive: active,
          emptyMessage: emptyMessage,
          footer: footer,
          premiumGated: premiumGated,
        ),
      ),
    );
  }
}

class _GamesTab extends ConsumerStatefulWidget {
  const _GamesTab({
    this.isRepertoire = false,
    this.repertoire,
    this.replayFens = const [],
    this.refreshActive = true,
    this.emptyMessage,
    this.footer,
    this.premiumGated = false,
  });

  final bool isRepertoire;

  /// Set for a Repertoire feed: what its games are matched by.
  final RepertoireMatch? repertoire;
  final List<String> replayFens;

  /// Whether a Repertoire feed is seen: it refreshes itself, streams its
  /// live cards and animates only while it is.
  final bool refreshActive;

  /// A Repertoire feed's own words for a list with no game.
  final String? emptyMessage;

  /// A Repertoire feed's last row once every day is loaded.
  final Widget? footer;

  /// See [RepertoireSmartEventGames.premiumGated].
  final bool premiumGated;

  @override
  ConsumerState<_GamesTab> createState() => _GamesTabState();
}

class _GamesTabState extends ConsumerState<_GamesTab>
    with
        WidgetsBindingObserver,
        RouteAware,
        AutomaticKeepAliveClientMixin,
        ScrollToTopListenerMixin {
  // Keep the tab alive when the PageView swaps it offscreen: disposal would
  // drop the autoDispose aggregate provider (full refetch on return) plus
  // the search text, scroll offset and collapsed sections.
  @override
  bool get wantKeepAlive => true;

  /// The list's controller, moved as a search changes the games
  /// ([_QueryScroll]).
  final _QueryScroll _queryScroll = _QueryScroll();
  ScrollController get _scrollController => _queryScroll.controller;

  @override
  void onScrollToTopRequested() {
    animateScrollControllerToTop(_scrollController);
  }

  static const Duration _scrollIdleDelay = Duration(milliseconds: 180);

  Timer? _scrollIdleTimer;
  bool _routeSubscribed = false;
  bool _routeIsCurrent = true;
  bool _appIsResumed = true;
  bool _liveCardsPausedForScroll = false;
  late final StateController<Set<String>> _liveGameCardsPauseReasons;

  String get _liveCardsPauseReason => 'smart_event_games_scroll_$hashCode';

  bool _repertoireLiveFirst = false;

  /// A gated feed without access ([_GamesTab.premiumGated]).
  bool get _locked => widget.premiumGated && !ref.read(premiumAccessProvider);

  /// Set by [build]: the gated list stops at its unlock row, with games
  /// left out. Then older days are not read, and pushing on past the row
  /// asks for Premium ([_scrollGate]).
  bool _previewCut = false;
  final RepertoireFeedScrollGate _scrollGate = RepertoireFeedScrollGate();
  bool _askingPremium = false;

  /// One paywall at a time; true when the reader may go on.
  Future<bool> _askPremium(String feature) async {
    if (_askingPremium || !mounted) return false;
    _askingPremium = true;
    try {
      return await ref.read(repertoirePremiumPromptProvider)(
        context,
        feature,
        rewarded: true,
      );
    } finally {
      _askingPremium = false;
    }
  }

  /// The paywall asked from the list itself: past its last preview row, or
  /// from the unlock row. Unlocked, the next days load at once.
  Future<void> _askToSeeMore(String feature) async {
    var granted = false;
    try {
      granted = await _askPremium(feature);
    } finally {
      _scrollGate.closed();
    }
    if (granted && mounted && !_locked) _requestOlderDays();
  }

  /// Pushing on past a gated list's last row (a drag, or a fling that runs
  /// into its end) opens the paywall once ([RepertoireFeedScrollGate]).
  void _gateScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) _scrollGate.dragStarted();
      return;
    }
    final delta = switch (notification) {
      ScrollUpdateNotification(:final scrollDelta) => scrollDelta ?? 0,
      OverscrollNotification(:final overscroll) => overscroll,
      _ => 0.0,
    };
    if (_askingPremium) return;
    if (_scrollGate.shouldOpen(
      extentAfter: notification.metrics.extentAfter,
      delta: delta,
    )) {
      unawaited(_askToSeeMore(kRepertoireScrollFeature));
    }
  }

  /// Only a Repertoire feed keeps itself current; see [_refreshRepertoire].
  RepertoireFeedRefresher? _repertoireRefresher;

  /// Holds a Repertoire feed's rows in place when its games change under the
  /// reader ([_holdPlaceAcrossMerge]).
  final _RepertoireScrollAnchor _scrollAnchor = _RepertoireScrollAnchor();
  SmartEventGamesQuery? _anchorQuery;
  SmartAggregateEvent? _anchorMain;
  SmartAggregateEvent? _anchorLive;

  /// When the same Repertoire feed's games change from one build to the
  /// next (a refresh merged games in, an older day was appended), notes
  /// where the rows on screen sit before the list lays out again. A new
  /// query, a reload or the first load holds nothing.
  void _holdPlaceAcrossMerge(
    SmartEventGamesQuery query,
    AsyncValue<SmartAggregateEvent> main,
    SmartAggregateEvent? live,
  ) {
    final listed = main.valueOrNull;
    final changed =
        query == _anchorQuery &&
        ((_anchorMain != null &&
                listed != null &&
                !identical(listed, _anchorMain)) ||
            (_anchorLive != null &&
                live != null &&
                !identical(live, _anchorLive)));
    if (changed) _scrollAnchor.capture();
    _anchorQuery = query;
    _anchorMain = listed;
    _anchorLive = live;
  }

  ChessboardView get _viewSource => widget.isRepertoire
      ? ChessboardView.myRepertoire
      : ChessboardView.smartEvent;

  /// The dialog filter is owned by the screen state (seeded from the smart
  /// event's generating criteria, applied + saved on confirmed exit); this
  /// tab reads and writes it through the scope.
  GameFilter get _filter => _SmartTierFilterScope.of(context).filter;

  /// Search is owned by the screen too (its field takes the header's
  /// place); this tab keys its server query on the settled text.
  String get _query => _SmartTierFilterScope.of(context).searchQuery;

  /// Last successfully loaded aggregate. Tier switches, settled queries and
  /// filter edits re-key the query provider; rendering this while the new
  /// fetch is in flight keeps the list on screen instead of flashing a
  /// spinner or a false empty state.
  SmartAggregateEvent? _lastLoadedEvent;

  /// A Repertoire feed's Live games as last read, shown while their next
  /// read is in flight or failed ([build]).
  SmartAggregateEvent? _lastLiveEvent;

  /// The games the list last showed for its own query and controls, and
  /// whether controls narrowed them. While a new fetch is in flight and
  /// narrowing the last loaded games leaves nothing, these stay on screen
  /// (under [_QueryProgress]) until the answer lands: never a skeleton.
  List<GamesTourModel>? _settledGames;
  bool _settledNarrowed = false;

  /// Track collapsed state for chronological date sections — mirrors the
  /// Countrymen / Favorites games tabs. A search's hits show every section
  /// open without touching it, so the sections come back as they were.
  final Set<String> _collapsedDates = {};

  @override
  void initState() {
    super.initState();
    _liveGameCardsPauseReasons = ref.read(
      liveGameCardsPauseReasonsProvider.notifier,
    );
    WidgetsBinding.instance.addObserver(this);
    if (widget.repertoire != null) {
      _repertoireRefresher = RepertoireFeedRefresher(
        onRefresh: _refreshRepertoire,
        // Day headers read the calendar: Today is another day now.
        onDayChanged: () {
          if (mounted) setState(() {});
        },
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_routeSubscribed) {
      final route = ModalRoute.of(context);
      if (route != null) {
        routeObserver.subscribe(this, route);
        _routeSubscribed = true;
        _routeIsCurrent = route.isCurrent;
      }
    }
    _syncRepertoireRefresh();
  }

  @override
  void didUpdateWidget(covariant _GamesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRepertoireRefresh();
  }

  /// The refresh timer runs only while the feed is seen: its route on top,
  /// the app in front, and the feed marked active by its owner.
  void _syncRepertoireRefresh() {
    _repertoireRefresher?.setVisible(
      _routeIsCurrent && _appIsResumed && widget.refreshActive,
    );
  }

  /// One background pass ([RepertoireFeedRefresher]): the list reads its
  /// days again, merged by game id into what is loaded, and its Live section
  /// takes the games in play from that same read
  /// ([SmartAggregateEventNotifier.absorbLive]). Nothing is invalidated, so
  /// the list keeps its rows and its offset, unless the pass asks for a
  /// reload ([SmartEventRefresh.reload]). A pass that fails changes nothing
  /// and says nothing; the next one asks again.
  Future<void> _refreshRepertoire() async {
    if (!mounted) return;
    final main = _repertoireQuery();
    final live = _repertoireLiveQuery(main);
    final pass = await ref
        .read(smartAggregateEventRepositoryProvider(main).notifier)
        .refresh();
    if (!mounted) return;
    if (pass.reload) {
      ref.invalidate(smartAggregateEventRepositoryProvider(main));
      ref.invalidate(smartAggregateEventRepositoryProvider(live));
    } else if (!pass.failed) {
      final liveFeed = smartAggregateEventRepositoryProvider(live);
      if (ref.read(liveFeed).hasError) {
        // Its first load failed: it loads again on its own.
        await ref.read(liveFeed.notifier).refresh();
      } else {
        ref.read(liveFeed.notifier).absorbLive(pass);
      }
    }
    if (!mounted) return;
    // A busy day is read less often.
    _repertoireRefresher?.interval = RepertoireFeedRefresher.intervalFor(
      ref
          .read(smartAggregateEventRepositoryProvider(main).notifier)
          .largestDayRows,
    );
    // Day headers are named against the reader's calendar: past local
    // midnight "Today" is another day, whether or not a game changed.
    final today = _localDay();
    if (today != _headersNamedOn) setState(() => _headersNamedOn = today);
  }

  /// Set when the reader's own pull to refresh failed: the list they had
  /// stays on screen ([build]) until a read succeeds.
  bool _pullFailed = false;

  /// The pull in flight waits on this; [dispose] ends the wait.
  Completer<AsyncValue<SmartAggregateEvent>?>? _pullSettled;

  /// A pull to refresh loads the feed again from the top, its Live section
  /// too, and asks for the position read again even after the server
  /// answered by ECO code alone ([GameRepository.retryRepertoireRpcs]). The
  /// list and its Live games stay on screen meanwhile ([_lastLoadedEvent],
  /// [_lastLiveEvent]). A pull that fails says why and keeps both.
  Future<void> _pullRepertoire() async {
    if (!mounted) return;
    GameRepository.retryRepertoireRpcs();
    final main = _repertoireQuery();
    final feed = smartAggregateEventRepositoryProvider(main);
    ref.invalidate(feed);
    ref.invalidate(
      smartAggregateEventRepositoryProvider(_repertoireLiveQuery(main)),
    );
    final settled = Completer<AsyncValue<SmartAggregateEvent>?>();
    _pullSettled = settled;
    final subscription = ref.listenManual(feed, (_, next) {
      if (!next.isLoading && !settled.isCompleted) settled.complete(next);
    }, fireImmediately: true);
    final result = await settled.future;
    subscription.close();
    if (identical(_pullSettled, settled)) _pullSettled = null;
    if (!mounted || result == null || !result.hasError) return;
    setState(() => _pullFailed = true);
    showAppSnack(
      context,
      userFacingError(result.error),
      tone: AppSnackTone.danger,
    );
  }

  static DateTime _localDay() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  /// The local day a Repertoire feed's headers were last named on.
  DateTime _headersNamedOn = _localDay();

  /// A Repertoire feed whose last read of an older day failed shows the
  /// failure with a retry ([_PageRetry]); scrolling does not ask again on
  /// its own.
  bool get _olderDaysFailed =>
      widget.isRepertoire && _lastLoadedEvent?.loadMoreError != null;

  SmartEventGamesQuery _repertoireQuery() {
    final tabScope = _SmartTierFilterScope.of(context);
    return SmartEventGamesQuery(
      request: _SmartEventRequestScope.of(context).withNeutralEloRange(),
      filter: _dataFilterForTier(tabScope.tier),
      searchQuery: tabScope.searchQuery,
      repertoire: widget.repertoire,
    );
  }

  /// The newest live day of [main]'s games, read apart from the days the
  /// reader has paged through.
  SmartEventGamesQuery _repertoireLiveQuery(SmartEventGamesQuery main) =>
      SmartEventGamesQuery(
        request: main.request,
        filter: (main.filter ?? GameFilter()).copyWith(
          live: GameLiveFilter.live,
        ),
        repertoire: main.repertoire,
      );

  @override
  void dispose() {
    final pull = _pullSettled;
    if (pull != null && !pull.isCompleted) pull.complete(null);
    _repertoireRefresher?.dispose();
    if (_routeSubscribed) {
      routeObserver.unsubscribe(this);
    }
    _scrollIdleTimer?.cancel();
    _setLiveCardsPausedForScroll(false);
    WidgetsBinding.instance.removeObserver(this);
    _queryScroll.dispose();
    super.dispose();
  }

  @override
  void didPush() {
    _setRouteActive(true);
  }

  @override
  void didPopNext() {
    _setRouteActive(true);
  }

  @override
  void didPushNext() {
    _setRouteActive(false);
  }

  @override
  void didPop() {
    _setRouteActive(false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    _setAppResumed(state == AppLifecycleState.resumed);
  }

  void _setRouteActive(bool isActive) {
    if (!mounted || _routeIsCurrent == isActive) return;
    setState(() => _routeIsCurrent = isActive);
    _syncRepertoireRefresh();
    if (!isActive) {
      _scrollIdleTimer?.cancel();
      _setLiveCardsPausedForScroll(false);
    }
  }

  void _setAppResumed(bool isResumed) {
    if (!mounted || _appIsResumed == isResumed) return;
    setState(() => _appIsResumed = isResumed);
    _syncRepertoireRefresh();
    if (!isResumed) {
      _scrollIdleTimer?.cancel();
      _setLiveCardsPausedForScroll(false);
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;

    if (_previewCut) {
      // A preview reads no older day: the reader is asked instead.
      _gateScroll(notification);
    } else if (notification.metrics.extentAfter <= 420 && !_olderDaysFailed) {
      _requestOlderDays();
    }

    if (notification is ScrollEndNotification) {
      _scheduleScrollIdle();
      return false;
    }

    if (notification is UserScrollNotification &&
        notification.direction == ScrollDirection.idle) {
      _scheduleScrollIdle();
      return false;
    }

    if (notification is ScrollStartNotification ||
        notification is ScrollUpdateNotification ||
        notification is OverscrollNotification ||
        notification is UserScrollNotification) {
      _markScrolling();
    }

    return false;
  }

  void _requestOlderDays() {
    if (!mounted) return;
    final request = _SmartEventRequestScope.of(context);
    final tabScope = _SmartTierFilterScope.of(context);
    final query = SmartEventGamesQuery(
      request: request.withNeutralEloRange(),
      filter: _dataFilterForTier(tabScope.tier),
      searchQuery: tabScope.searchQuery,
      repertoire: widget.repertoire,
    );
    ref.read(smartAggregateEventRepositoryProvider(query).notifier).loadMore();
  }

  void _markScrolling() {
    _setLiveCardsPausedForScroll(true);
    _scrollIdleTimer?.cancel();
    _scrollIdleTimer = Timer(_scrollIdleDelay, _markScrollIdle);
  }

  void _scheduleScrollIdle() {
    _scrollIdleTimer?.cancel();
    _scrollIdleTimer = Timer(_scrollIdleDelay, _markScrollIdle);
  }

  void _markScrollIdle() {
    _setLiveCardsPausedForScroll(false);
  }

  void _setLiveCardsPausedForScroll(bool paused) {
    if (_liveCardsPausedForScroll == paused) return;
    _liveCardsPausedForScroll = paused;
    setLiveGameCardsPausedWithNotifier(
      _liveGameCardsPauseReasons,
      reason: _liveCardsPauseReason,
      paused: paused,
    );
  }

  void _toggleDateSection(String dateKey) {
    HapticFeedback.lightImpact();
    setState(() {
      if (_collapsedDates.contains(dateKey)) {
        _collapsedDates.remove(dateKey);
      } else {
        _collapsedDates.add(dateKey);
      }
    });
  }

  /// The server-bound filter: the dialog filter tightened by the selected
  /// tier threshold (see [_mergeTierIntoFilter]).
  GameFilter? _dataFilterForTier(String tier) =>
      _mergeTierIntoFilter(_filter, tier);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tabScope = _SmartTierFilterScope.of(context);
    // Keep the Games subtree mounted beneath pushed routes and sibling tabs.
    // Replacing it with an empty box used to detach the ListView, release the
    // autoDispose aggregate provider, and recreate both on return. This makes
    // AutomaticKeepAlive fulfill its contract for the data and scroll tree,
    // not only for this State object's fields.
    final request = _SmartEventRequestScope.of(context);
    final tier = tabScope.tier;
    // A Repertoire feed kept under another one (the whole repertoire under
    // one entry's games, either under the saved list) holds its rows and its
    // place, but no live stream and no engine: it costs nothing unseen.
    final seen = !widget.isRepertoire || widget.refreshActive;
    final allowStockfishFallback = seen;
    final smartQuery = SmartEventGamesQuery(
      request: request.withNeutralEloRange(),
      filter: _dataFilterForTier(tier),
      searchQuery: _query,
      repertoire: widget.repertoire,
    );
    final async = ref.watch(smartAggregateEventRepositoryProvider(smartQuery));
    // Query the newest qualifying live day independently of the pages the
    // reader has already scrolled through. The ordinary feed remains intact.
    final live = widget.isRepertoire
        ? ref.watch(
            smartAggregateEventRepositoryProvider(
              _repertoireLiveQuery(smartQuery),
            ),
          )
        : null;
    final liveNow = live?.valueOrNull;
    if (liveNow != null) _lastLiveEvent = liveNow;
    // While the Live read is in flight (a pull, a reload, a changed filter)
    // or after it failed, the Live games stay as last read: the Live group
    // never leaves the top and comes back under the reader's finger. The
    // next refresh replaces them ([_refreshRepertoire]).
    final liveEvent =
        liveNow ??
        (live != null && (live.isLoading || live.hasError)
            ? _lastLiveEvent
            : null);
    if (widget.isRepertoire) {
      _holdPlaceAcrossMerge(smartQuery, async, liveEvent);
    }
    final promoted = liveEvent == null
        ? const <GamesTourModel>[]
        : _applySmartGameControls(
            liveEvent.games,
            liveEvent.gameEventNames,
          ).where(GameFilterHelper.isInPlay).toList();
    final showLiveButton =
        widget.isRepertoire && (_repertoireLiveFirst || promoted.isNotEmpty);
    final viewMode = ref.watch(gamesListViewModeProvider);
    final inset = _listInset();
    final locked = widget.premiumGated && !ref.watch(premiumAccessProvider);

    Widget buildLoaded(
      SmartAggregateEvent event,
      List<GamesTourModel> games, {
      required bool narrowed,
      required String shownQuery,
    }) {
      final hitsOpen = shownQuery.isNotEmpty;

      final isGrid = viewMode == GamesListViewMode.chessBoardGrid;
      // Size boards from their width budget, including near-square unfolded
      // windows where landscape alone does not justify four columns.
      final gridColumns = ResponsiveHelper.columnsForWidth(
        MediaQuery.sizeOf(
              context,
            ).width.clamp(0, ResponsiveHelper.contentMaxWidth) -
            2 * inset,
        minItemWidth: 220,
        spacing: 16.sp,
        minColumns: 2,
        maxColumns: 4,
      );
      final columns = isGrid ? gridColumns : 1;
      final liveIds = _repertoireLiveFirst
          ? {for (final game in promoted) game.gameId}
          : const <String>{};
      var lead = liveIds.isEmpty ? const <GamesTourModel>[] : promoted;
      var rest = games.where((game) => !liveIds.contains(game.gameId)).toList();
      // A day header counts its day's games, those past the preview too.
      final dayCounts = <String, int>{};
      for (final game in rest) {
        final key = DateFormat('yyyy-MM-dd').format(_gameDay(game));
        dayCounts[key] = (dayCounts[key] ?? 0) + 1;
      }
      var cut = false;
      if (locked) {
        final preview = repertoirePreview(
          lead: lead,
          rest: rest,
          cap: kRepertoireFreePreviewGames,
        );
        lead = preview.lead;
        rest = preview.rest;
        cut = preview.hidden;
      }
      _previewCut = cut;
      final flatSort =
          widget.isRepertoire &&
          _filter.sorts.isNotEmpty &&
          _filter.sorts.first.field != GamebaseSortField.date;
      final rows = [
        if (liveIds.isNotEmpty) ...[
          _GameListRow.header(
            _DateHeaderData(dateKey: 'live', gameCount: liveIds.length),
          ),
          ..._flatRows(lead, columns),
        ],
        if (flatSort)
          ..._flatRows(rest, columns)
        else
          ..._buildDayRows(
            rest,
            gridColumns: columns,
            expandAll: hitsOpen,
            dayCounts: dayCounts,
          ),
      ];
      final displayed = [...lead, ...rest];
      // The board swipes in the order the cards show. A Repertoire feed
      // groups its days (or keeps its own sort), so it takes the rows' order;
      // a collapsed day is not on screen and not in the swipe. Emptiness is
      // still [displayed]'s: collapsing every day must keep the headers.
      final boardOrder = widget.isRepertoire
          ? [
              for (final row in rows)
                if (row.gridGames case final games?)
                  ...games
                else if (row.game case final game?)
                  game,
            ]
          : displayed;
      final targets = <String, List<String>>{
        if (widget.replayFens.isNotEmpty)
          for (final game in displayed) game.gameId: widget.replayFens,
      };
      final gamesData = GamesScreenModel(
        gamesTourModels: boardOrder,
        pinnedGamedIs: event.pinnedGameIds,
      );
      final liveBatchKeyByGameId = liveBatchKeysForGames(
        games: displayed,
        scopePrefix: 'smart_event:${request.scopeId}',
      );
      // A Repertoire feed's way on (an entry's older games) comes after its
      // last day, never between two pages.
      // A preview ends in its unlock row instead.
      final footer = cut || event.hasMore || event.isLoadingMore
          ? null
          : widget.footer;
      final rowCount =
          (displayed.isEmpty
              ? 1
              : rows.length +
                    (cut || event.hasMore || event.isLoadingMore ? 1 : 0)) +
          (footer == null ? 0 : 1);
      // The row at [i]: the list's end, a Repertoire feed's footer, the
      // empty line, the older-days slot, a day header, a grid row or a card.
      Widget buildRow(BuildContext context, int i) {
        if (i == rowCount) {
          // The capsule floats over the list's end, above the home
          // indicator: the last card clears both.
          if (showLiveButton) {
            return SizedBox(height: InkFabStack.reach(context));
          }
          return const _ListEnd();
        }
        if (footer != null && i == rowCount - 1) {
          // An empty list has no gutter of its own (see padding).
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: displayed.isEmpty ? inset : 0,
            ),
            child: footer,
          );
        }
        if (displayed.isEmpty) {
          // Narrowed to nothing: the one no-hits line every searched
          // list shows, with the words echoed and a way to clear them.
          return narrowed
              ? SearchNoMatches(
                  key: const ValueKey('smart_games_filter_empty'),
                  query: shownQuery,
                  onClear: shownQuery.isEmpty ? null : tabScope.onClearSearch,
                )
              : _EmptyState(
                  key: const ValueKey('smart_games_filter_empty'),
                  message: widget.emptyMessage ?? _EmptyState.noGamesNow,
                );
        }
        if (i >= rows.length && cut) {
          return _RepertoireUnlockRow(
            fade: inset,
            onUnlock: () =>
                unawaited(_askToSeeMore(kRepertoireUnlockRowFeature)),
          );
        }
        if (i >= rows.length) {
          final failure = widget.isRepertoire ? event.loadMoreError : null;
          if (failure != null && !event.isLoadingMore) {
            return _PageRetry(
              message: userFacingError(
                failure,
                fallback: 'Couldn’t load older games.',
              ),
              onRetry: _requestOlderDays,
            );
          }
          return _PageSlot(loading: event.isLoadingMore);
        }
        final row = rows[i];
        if (row.header != null) {
          final header = row.header!;
          return Padding(
            padding: EdgeInsets.only(bottom: 12.h),
            child: _DateHeader(
              dateLabel: header.dateKey == 'live'
                  ? 'Live'
                  : _formatDateHeader(header.dateKey),
              gameCount: header.gameCount,
              isExpanded: hitsOpen || !_collapsedDates.contains(header.dateKey),
              // A search's hits keep every day open (and its own
              // collapsed state untouched), as the event page's
              // rounds do.
              onToggle: hitsOpen || header.dateKey == 'live'
                  ? null
                  : () => _toggleDateSection(header.dateKey),
            ),
          );
        }
        if (row.gridGames != null) {
          final rowGames = row.gridGames!;
          return Padding(
            padding: EdgeInsets.only(bottom: row.isLastInSection ? 16.h : 12.h),
            child: Row(
              children: [
                for (int j = 0; j < gridColumns; j++) ...[
                  if (j > 0) SizedBox(width: 12.sp),
                  Expanded(
                    child: j < rowGames.length
                        ? _buildGridGame(
                            rowGames[j],
                            boardOrder,
                            gamesData,
                            liveBatchKeyByGameId[rowGames[j].gameId],
                            allowStockfishFallback,
                            streamEnabled: seen,
                            replayTargets: targets,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          );
        }
        final game = row.game!;
        // The index into the list the board is given ([gamesData]):
        // with Live first on, the promoted games lead it.
        final gameIndex = boardOrder.indexWhere((g) => g.gameId == game.gameId);
        return Padding(
          padding: EdgeInsets.only(bottom: row.isLastInSection ? 16.h : 12.h),
          child: GameCardWrapperWidget(
            key: ValueKey('smart_${game.gameId}'),
            game: game,
            gamesData: gamesData,
            gameIndex: gameIndex < 0 ? 0 : gameIndex,
            isChessBoardVisible: viewMode == GamesListViewMode.chessBoard,
            viewSource: _viewSource,
            onReturnFromChessboard: (_) {},
            liveBatchKey: liveBatchKeyByGameId[game.gameId],
            allowStockfishFallback: allowStockfishFallback,
            streamEnabled: seen,
            initialFenCandidatesByGameId: targets,
            navigationListPolicy: widget.isRepertoire
                ? BoardNavigationListPolicy.preserve
                : null,
            finishedFooter:
                widget.isRepertoire && viewMode == GamesListViewMode.gamesCard
                ? FinishedFooterStyle.repertoire
                : null,
            onBeforeOpen: () => _guardGameOpen(context, game),
          ),
        );
      }

      final listKey = PageStorageKey<String>(
        // Every Repertoire feed shares one request; its match tells the
        // whole repertoire's offset from one entry's.
        'smart_event_games_${request.scopeId}'
        '${widget.repertoire == null ? '' : ':${widget.repertoire.hashCode}'}',
      );
      // Narrowed to nothing, the no-hits line keeps the list's gutter itself
      // ([SearchNoMatches]).
      final listPadding = displayed.isEmpty
          ? EdgeInsets.zero
          : EdgeInsets.fromLTRB(inset, 8.sp, inset, 0);
      const listPhysics = AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      );
      final Widget list;
      if (widget.isRepertoire) {
        // Each row is keyed by what it shows, so a refresh that merges games
        // in moves the rows' elements with them, and each row tells the
        // anchor which games it holds: what the reader is looking at stays
        // where it is ([_RepertoireScrollAnchor]).
        String rowKey(int i) {
          if (i == rowCount) return 'end';
          if (footer != null && i == rowCount - 1) return 'footer';
          if (displayed.isEmpty) return 'empty';
          if (i >= rows.length) return 'older';
          final row = rows[i];
          if (row.header case final header?) return 'h:${header.dateKey}';
          if (row.gridGames case final grid?) {
            return 'grid:${grid.map((game) => game.gameId).join(',')}';
          }
          return 'g:${row.game!.gameId}';
        }

        List<String> anchorIds(int i) {
          if (displayed.isEmpty || i >= rows.length) return const [];
          final row = rows[i];
          if (row.header case final header?) return ['h:${header.dateKey}'];
          if (row.gridGames case final grid?) {
            return [for (final game in grid) game.gameId];
          }
          return [row.game!.gameId];
        }

        Map<String, int>? indexByKey;
        list = _AnchoredListView(
          holder: _scrollAnchor,
          key: listKey,
          controller: _scrollController,
          scrollCacheExtent: kListScrollCacheExtent,
          padding: listPadding,
          physics: listPhysics,
          itemCount: rowCount + 1,
          findChildIndexCallback: (key) {
            if (key is! ValueKey<String>) return null;
            indexByKey ??= {for (var i = 0; i <= rowCount; i++) rowKey(i): i};
            return indexByKey![key.value];
          },
          itemBuilder: (context, i) => KeyedSubtree(
            key: ValueKey<String>(rowKey(i)),
            child: _AnchorProbe(
              anchor: _scrollAnchor,
              ids: anchorIds(i),
              child: buildRow(context, i),
            ),
          ),
        );
      } else {
        list = ListView.builder(
          key: listKey,
          controller: _scrollController,
          scrollCacheExtent: kListScrollCacheExtent,
          padding: listPadding,
          physics: listPhysics,
          // Its last row is the list's end ([_ListEnd]).
          itemCount: rowCount + 1,
          itemBuilder: buildRow,
        );
      }
      return NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: RefreshIndicator(
          color: context.colors.accentText,
          backgroundColor: context.colors.surface,
          onRefresh: widget.isRepertoire
              // Loads the feed again from the top; the list stays on screen
              // meanwhile, and a failure says why.
              ? _pullRepertoire
              : () async {
                  // Re-resolve the criteria's membership from the server,
                  // then refresh every tab's slice of the aggregate, not
                  // just this query.
                  ref.invalidate(smartEventResolvedEventsProvider);
                  ref.invalidate(smartAggregateEventRepositoryProvider);
                },
          child: list,
        ),
      );
    }

    final current = async.valueOrNull;
    if (current != null) {
      _lastLoadedEvent = current;
      _pullFailed = false;
    }
    // A re-keyed query (settled search, tier switch, filter edit) in flight:
    // the last loaded games stay on screen meanwhile. After a Repertoire
    // feed's pull to refresh failed they stay too ([_pullRepertoire] said
    // why), until a read succeeds.
    final stale =
        current == null && (async.isLoading || (_pullFailed && async.hasError))
        ? _lastLoadedEvent
        : null;
    final event = current ?? stale;

    // Fade between the three tab-level states (shimmer / error / content)
    // instead of hard-swapping; rebuilds within the data state keep the same
    // key, so the list itself never re-animates or remounts.
    Widget content;
    if (event != null) {
      var games = _applySmartGameControls(event.games, event.gameEventNames);
      var narrowed = tabScope.narrowed;
      var shownQuery = _query;
      if (current != null) {
        _settledGames = games;
        _settledNarrowed = narrowed;
      } else {
        // Narrowing only ever drops games, so what narrowing the last
        // loaded games leaves belongs to the new answer too and shows at
        // once. With nothing left, or a query cleared (the last loaded games
        // are the old hits, not the list), the list as it was stays until
        // the answer lands.
        final cleared = _query.isEmpty && _queryScroll.shown.isNotEmpty;
        if ((games.isEmpty || cleared) && _settledGames != null) {
          games = _settledGames!;
          narrowed = _settledNarrowed;
          shownQuery = _queryScroll.shown;
        }
      }
      // Hits start from the top; the list comes back where it was when the
      // words are cleared or the search closes.
      _queryScroll.show(shownQuery);
      content = KeyedSubtree(
        key: const ValueKey('smart_games_data'),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            buildLoaded(
              event,
              games,
              narrowed: narrowed,
              shownQuery: shownQuery,
            ),
            if (showLiveButton)
              PositionedDirectional(
                end: kFloatingActionButtonMargin,
                // The feed's page runs under the home indicator; a button
                // in the Scaffold's own slot is lifted over it, so this one
                // is too.
                bottom:
                    kFloatingActionButtonMargin +
                    MediaQuery.viewPaddingOf(context).bottom,
                child: InkFabStack(
                  children: [
                    LiveFirstCapsule(
                      key: const ValueKey('repertoire_live_first'),
                      on: _repertoireLiveFirst,
                      liveCount: promoted.length,
                      onTap: () {
                        setState(
                          () => _repertoireLiveFirst = !_repertoireLiveFirst,
                        );
                        if (_repertoireLiveFirst &&
                            _scrollController.hasClients) {
                          _scrollController.jumpTo(0);
                        }
                      },
                    ),
                  ],
                ),
              ),
            _QueryProgress(loading: stale != null && async.isLoading),
          ],
        ),
      );
    } else if (async.hasError) {
      content = GenericErrorWidget(
        key: const ValueKey('smart_games_error'),
        // A Repertoire feed says what failed (offline, a timeout) in the
        // app's own words; a smart event keeps its one line.
        message: widget.isRepertoire ? userFacingError(async.error) : null,
        onRetry: () {
          ref.invalidate(smartAggregateEventRepositoryProvider(smartQuery));
          // A Repertoire feed's Live games are a read of their own.
          if (widget.isRepertoire) {
            ref.invalidate(
              smartAggregateEventRepositoryProvider(
                _repertoireLiveQuery(smartQuery),
              ),
            );
          }
        },
      );
    } else {
      content = const _GamesShimmerList(key: ValueKey('smart_games_loading'));
    }
    return TickerMode(
      // Preserve the subtree and provider while a child route covers it, but
      // do not spend frames animating an invisible list or a backgrounded app.
      enabled:
          _routeIsCurrent && _appIsResumed && tabScope.tabIndex == 1 && seen,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: content,
      ),
    );
  }

  List<GamesTourModel> _applySmartGameControls(
    List<GamesTourModel> source,
    Map<String, String> gameEventNames,
  ) {
    final query = _query.toLowerCase();
    final tier = _SmartTierFilterScope.of(context).tier;
    final filtered = source
        .where((game) {
          if (!_gameMatchesTier(game, tier)) return false;
          if (!_matchesSmartGameFilter(game, _filter)) return false;
          if (query.isEmpty) return true;
          final eventName = gameEventNames[game.gameId]?.toLowerCase() ?? '';
          return game.whitePlayer.name.toLowerCase().contains(query) ||
              game.blackPlayer.name.toLowerCase().contains(query) ||
              eventName.contains(query) ||
              (game.eco?.toLowerCase().contains(query) ?? false) ||
              (game.openingName?.toLowerCase().contains(query) ?? false);
        })
        .toList(growable: false);

    if (_filter.sorts.isEmpty) return filtered;

    final sorted = List<GamesTourModel>.from(filtered);
    sorted.sort((a, b) {
      for (final criterion in _filter.sorts) {
        final comparison = _compareBySortCriterion(a, b, criterion);
        if (comparison != 0) return comparison;
      }
      return 0;
    });
    return sorted;
  }

  bool _matchesSmartGameFilter(GamesTourModel game, GameFilter filter) {
    if (filter.live != GameLiveFilter.all) {
      final isLive = GameFilterHelper.isLiveNow(game);
      final isCompleted = game.effectiveGameStatus.isFinished;
      if (filter.live == GameLiveFilter.live && !isLive) return false;
      if (filter.live == GameLiveFilter.completed && !isCompleted) {
        return false;
      }
    }

    if (!filter.result.matches(game.gameStatus)) return false;
    if (!_matchesTimeControl(game, filter.timeControl)) return false;
    if (filter.online != GameOnlineFilter.all) {
      if (filter.online == GameOnlineFilter.online && !game.isOnline) {
        return false;
      }
      if (filter.online == GameOnlineFilter.otb && game.isOnline) return false;
    }
    if (!filter.eco.matches(game.eco)) return false;

    final gameAvgElo = smartGameAverageElo(game);
    if (gameAvgElo < filter.minRating || gameAvgElo > filter.maxRating) {
      return false;
    }
    return true;
  }

  bool _matchesTimeControl(GamesTourModel game, GameTimeControlFilter filter) {
    if (filter == GameTimeControlFilter.all) return true;
    final bucket = timeControlBucketFor(game.timeControl);
    if (bucket == null) return true;
    return switch (filter) {
      GameTimeControlFilter.classical => bucket == TimeControlBucket.classical,
      GameTimeControlFilter.rapid => bucket == TimeControlBucket.rapid,
      GameTimeControlFilter.blitz => bucket == TimeControlBucket.blitz,
      GameTimeControlFilter.all => true,
    };
  }

  /// A game of a gated feed opens only with Premium access: the paywall
  /// first, with its watch-an-ad choice. Granted, the tap goes on.
  Future<bool> _guardGameOpen(BuildContext context, GamesTourModel game) async {
    if (!widget.isRepertoire) return ensureSmartEventGameAccess(context);
    if (_locked) {
      if (!await _askPremium(kRepertoireGameTapFeature)) return false;
      if (!context.mounted) return false;
    }
    return ensureEventGameAccess(context, tourId: game.tourId);
  }

  Widget _buildGridGame(
    GamesTourModel game,
    List<GamesTourModel> games,
    GamesScreenModel gamesData,
    LiveGamesBatchKey? liveBatchKey,
    bool allowStockfishFallback, {
    required bool streamEnabled,
    required Map<String, List<String>> replayTargets,
  }) {
    final gameIndex = games.indexWhere((g) => g.gameId == game.gameId);
    final safeIndex = gameIndex < 0 ? 0 : gameIndex;
    return GridGameCardWrapperWidget(
      key: ValueKey('smart_grid_${game.gameId}'),
      game: game,
      orderedGames: games,
      gameIndex: safeIndex,
      pinnedIds: gamesData.pinnedGamedIs,
      liveBatchKey: liveBatchKey,
      allowStockfishFallback: allowStockfishFallback,
      streamEnabled: streamEnabled,
      // Carried for the player-name tap, which opens the score card straight
      // from the card without going through [navigateToChessBoard].
      viewSource: _viewSource,
      onPinToggle: (g) async => await ref
          .read(gamesTourScreenProvider.notifier)
          .togglePinGame(g.gameId, sourceTourId: g.tourId),
      onChangedWithLiveGames: (updatedGames) async {
        final allowed = await _guardGameOpen(context, updatedGames[safeIndex]);
        if (!allowed || !mounted) return;
        ref
            .read(gameCardWrapperProvider)
            .navigateToChessBoard(
              context: context,
              orderedGames: updatedGames,
              gameIndex: safeIndex,
              onReturnFromChessboard: (_) {},
              viewSource: _viewSource,
              listPolicy: widget.isRepertoire
                  ? BoardNavigationListPolicy.preserve
                  : BoardNavigationListPolicy.sourceDefault,
              initialFenCandidatesByGameId: replayTargets,
            );
      },
    );
  }

  /// Group games by day and flatten into header + game rows, honoring the
  /// collapsed state unless [expandAll] (a search's hits). Games arrive
  /// pre-sorted (day desc, pinned, avg Elo). With [gridColumns] > 1 each
  /// section's games are chunked into grid rows.
  List<_GameListRow> _flatRows(List<GamesTourModel> games, int columns) {
    return [
      for (var i = 0; i < games.length; i += columns)
        if (columns == 1)
          _GameListRow.game(games[i], isLastInSection: i + 1 == games.length)
        else
          _GameListRow.grid(
            games.sublist(i, (i + columns).clamp(0, games.length)),
            isLastInSection: i + columns >= games.length,
          ),
    ];
  }

  List<_GameListRow> _buildDayRows(
    List<GamesTourModel> games, {
    int gridColumns = 1,
    bool expandAll = false,
    Map<String, int>? dayCounts,
  }) {
    final gamesByDate = <String, List<GamesTourModel>>{};
    for (final game in games) {
      final dateKey = DateFormat('yyyy-MM-dd').format(_gameDay(game));
      gamesByDate.putIfAbsent(dateKey, () => []).add(game);
    }
    final sortedKeys = gamesByDate.keys.toList();
    if (!widget.isRepertoire || _filter.sorts.isEmpty) {
      sortedKeys.sort((a, b) => b.compareTo(a));
    }

    final rows = <_GameListRow>[];
    for (final dateKey in sortedKeys) {
      final dateGames = gamesByDate[dateKey]!;
      rows.add(
        _GameListRow.header(
          _DateHeaderData(
            dateKey: dateKey,
            gameCount: dayCounts?[dateKey] ?? dateGames.length,
          ),
        ),
      );
      if (!expandAll && _collapsedDates.contains(dateKey)) continue;
      if (gridColumns > 1) {
        for (var i = 0; i < dateGames.length; i += gridColumns) {
          final end = i + gridColumns < dateGames.length
              ? i + gridColumns
              : dateGames.length;
          rows.add(
            _GameListRow.grid(
              dateGames.sublist(i, end),
              isLastInSection: end == dateGames.length,
            ),
          );
        }
        continue;
      }
      for (var i = 0; i < dateGames.length; i++) {
        rows.add(
          _GameListRow.game(
            dateGames[i],
            isLastInSection: i == dateGames.length - 1,
          ),
        );
      }
    }
    return rows;
  }

  DateTime _gameDay(GamesTourModel game) {
    final raw = game.gameDay ?? game.bucketDate ?? DateTime.now();
    return DateTime(raw.year, raw.month, raw.day);
  }

  String _formatDateHeader(String dateKey) {
    final date = DateTime.parse(dateKey);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final gameDate = DateTime(date.year, date.month, date.day);

    if (gameDate == today) {
      return 'Today';
    } else if (gameDate == yesterday) {
      return 'Yesterday';
    } else {
      return DateFormat('EEEE, MMM d').format(date);
    }
  }

  int _compareBySortCriterion(
    GamesTourModel a,
    GamesTourModel b,
    GameSortCriterion criterion,
  ) {
    int comparison;
    switch (criterion.field) {
      case GamebaseSortField.date:
        final ad = a.lastMoveTime ?? a.bucketDate ?? DateTime(0);
        final bd = b.lastMoveTime ?? b.bucketDate ?? DateTime(0);
        comparison = ad.compareTo(bd);
        break;
      case GamebaseSortField.whiteElo:
        comparison = a.whitePlayer.rating.compareTo(b.whitePlayer.rating);
        break;
      case GamebaseSortField.blackElo:
        comparison = a.blackPlayer.rating.compareTo(b.blackPlayer.rating);
        break;
      case GamebaseSortField.avgElo:
        comparison = smartGameAverageElo(a).compareTo(smartGameAverageElo(b));
        break;
    }
    return criterion.direction == GamebaseSortDirection.asc
        ? comparison
        : -comparison;
  }
}

class _DateHeaderData {
  const _DateHeaderData({required this.dateKey, required this.gameCount});

  final String dateKey;
  final int gameCount;
}

class _GameListRow {
  const _GameListRow._({
    this.header,
    this.game,
    this.gridGames,
    this.isLastInSection = false,
  });

  factory _GameListRow.header(_DateHeaderData value) =>
      _GameListRow._(header: value);

  factory _GameListRow.game(
    GamesTourModel value, {
    required bool isLastInSection,
  }) => _GameListRow._(game: value, isLastInSection: isLastInSection);

  factory _GameListRow.grid(
    List<GamesTourModel> value, {
    required bool isLastInSection,
  }) => _GameListRow._(gridGames: value, isLastInSection: isLastInSection);

  final _DateHeaderData? header;
  final GamesTourModel? game;

  /// One grid row of boards (chessBoardGrid mode); null in list modes.
  final List<GamesTourModel>? gridGames;
  final bool isLastInSection;
}

class _EventGameListRow {
  const _EventGameListRow._({
    this.event,
    this.game,
    this.gridGames,
    this.isFirstSection = false,
    this.isLastInSection = false,
  });

  factory _EventGameListRow.event(
    GroupEventCardModel value, {
    required bool isFirstSection,
  }) => _EventGameListRow._(event: value, isFirstSection: isFirstSection);

  factory _EventGameListRow.game(
    GamesTourModel value, {
    required bool isLastInSection,
  }) => _EventGameListRow._(game: value, isLastInSection: isLastInSection);

  factory _EventGameListRow.grid(
    List<GamesTourModel> value, {
    required bool isLastInSection,
  }) => _EventGameListRow._(gridGames: value, isLastInSection: isLastInSection);

  final GroupEventCardModel? event;
  final GamesTourModel? game;
  final List<GamesTourModel>? gridGames;
  final bool isFirstSection;
  final bool isLastInSection;
}

List<_EventGameListRow> _buildEventGameRows(
  SmartAggregateEvent event, {
  required int gridColumns,
}) {
  final groups = groupSmartEventGames(event: event, visibleGames: event.games);
  final rows = <_EventGameListRow>[];
  for (var groupIndex = 0; groupIndex < groups.length; groupIndex++) {
    final group = groups[groupIndex];
    rows.add(
      _EventGameListRow.event(group.event, isFirstSection: groupIndex == 0),
    );
    if (gridColumns > 1) {
      for (var i = 0; i < group.games.length; i += gridColumns) {
        final end = i + gridColumns < group.games.length
            ? i + gridColumns
            : group.games.length;
        rows.add(
          _EventGameListRow.grid(
            group.games.sublist(i, end),
            isLastInSection: end == group.games.length,
          ),
        );
      }
      continue;
    }
    for (var i = 0; i < group.games.length; i++) {
      rows.add(
        _EventGameListRow.game(
          group.games[i],
          isLastInSection: i == group.games.length - 1,
        ),
      );
    }
  }
  return rows;
}

/// A day's section header: the day and its count on a recessed tonal
/// surface, with the fold chevron at its end. No accent bar beside the
/// words and no shadow under it: the surface's own tone sets it apart.
class _DateHeader extends StatelessWidget {
  const _DateHeader({
    required this.dateLabel,
    required this.gameCount,
    required this.isExpanded,
    this.onToggle,
  });

  final String dateLabel;
  final int gameCount;
  final bool isExpanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onToggle,
      borderRadius: BorderRadius.circular(12.br),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 14.sp),
        decoration: BoxDecoration(
          color: context.colors.surfaceRecessed,
          borderRadius: BorderRadius.circular(12.br),
          border: Border.all(
            color: context.colors.textPrimary.withValues(alpha: 0.1),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                '$dateLabel • $gameCount ${gameCount == 1 ? 'game' : 'games'}',
                style: AppTypography.textMdMedium.copyWith(
                  color: context.colors.textPrimary,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (onToggle != null) ...[
              SizedBox(width: 12.w),
              Icon(
                isExpanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                color: context.textInk(0.5),
                size: 20.sp,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Opens one of a smart event's included tournaments.
///
/// SmartEventScreen is mostly reached from My Space shortcuts, where the
/// Events screen is not mounted. Going through
/// the shared tournament navigator avoids spinning up a throwaway Events
/// controller (which would load a whole Events tab just to borrow its tap
/// handler) and surfaces a failed open as a snack. The analytics category
/// follows the tapped event's own state rather than Events' last tab.
Future<void> _openIncludedEvent(
  BuildContext context,
  WidgetRef ref,
  GroupEventCardModel event,
) {
  final category = switch (event.tourEventCategory) {
    TourEventCategory.live ||
    TourEventCategory.ongoing => GroupEventCategory.current,
    TourEventCategory.upcoming => GroupEventCategory.upcoming,
    TourEventCategory.completed => GroupEventCategory.past,
  };
  return openForYouEvent(context, ref, eventId: event.id, category: category);
}

class _SmartIncludedEventCard extends ConsumerWidget {
  const _SmartIncludedEventCard({
    required this.event,
    required this.heroTagSuffix,
  });

  final GroupEventCardModel event;
  final String heroTagSuffix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = EventCard(
      tourEventCardModel: event,
      showHeartIndicator: true,
      favoritePlayersSource: EventFavoritePlayersSource.cacheOnly,
      heroTagSuffix: heroTagSuffix,
      onTap: () => _openIncludedEvent(context, ref, event),
    );

    if (!ResponsiveHelper.isTablet) return card;
    return AspectRatio(
      aspectRatio: ResponsiveHelper.isLandscape ? 1.4 : 1.2,
      child: card,
    );
  }
}

class _AboutTab extends ConsumerStatefulWidget {
  const _AboutTab();

  @override
  ConsumerState<_AboutTab> createState() => _AboutTabState();
}

class _AboutTabState extends ConsumerState<_AboutTab>
    with AutomaticKeepAliveClientMixin, ScrollToTopListenerMixin {
  // Keep-alive so swapping tabs doesn't dispose this page's listener on the
  // autoDispose aggregate provider (which would refetch on every return).
  @override
  bool get wantKeepAlive => true;

  final ScrollController _scrollController = ScrollController();

  @override
  void onScrollToTopRequested() {
    animateScrollControllerToTop(_scrollController);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// Last successfully loaded aggregate. Filter / tier / search changes
  /// re-key the query provider; rendering this while the new fetch is in
  /// flight keeps the included tournaments + stats on screen instead of
  /// flashing a spinner or a false empty state — mirrors the Games tab.
  SmartAggregateEvent? _lastLoadedEvent;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final request = _SmartEventRequestScope.of(context);
    final scope = _SmartTierFilterScope.of(context);
    // Same query key as the Games tab so the included tournaments, stats
    // and live count narrow with the user's filter / tier / search. About
    // is "what's currently in Games, summarized" — never a stale snapshot
    // of the saved aggregate.
    final query = SmartEventGamesQuery(
      request: request.withNeutralEloRange(),
      filter: _mergeTierIntoFilter(scope.filter, scope.tier),
      searchQuery: scope.searchQuery,
    );
    final async = ref.watch(smartAggregateEventRepositoryProvider(query));

    if (async.hasValue) {
      _lastLoadedEvent = async.requireValue;
    }
    final event =
        async.valueOrNull ?? (async.isLoading ? _lastLoadedEvent : null);

    if (event == null) {
      if (async.hasError) {
        return GenericErrorWidget(
          onRetry: () =>
              ref.invalidate(smartAggregateEventRepositoryProvider(query)),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    final hasNarrowingControls = scope.narrowed;
    final emptyMessage = hasNarrowingControls
        ? 'No tournaments match your filters'
        : 'No games right now';
    final opening = request.openingExplanation;
    final dateSpan = TimeUtils.formatDateRange(event.dateStart, event.dateEnd);

    return ListView(
      controller: _scrollController,
      padding: EdgeInsets.fromLTRB(16.sp, 8.sp, 16.sp, 24.sp),
      children: [
        Container(
          padding: EdgeInsets.all(16.sp),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(12.br),
            border: Border.all(
              color: context.colors.accentText.withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (opening != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      opening.codeLabel,
                      key: const ValueKey('smart-opening-scope-code'),
                      style: AppTypography.textSmBold.copyWith(
                        // kDarkBlue is 2.6:1 on paper.
                        color: context.isLightTheme
                            ? context.colors.accentText
                            : kDarkBlue,
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Text(
                        opening.title,
                        key: const ValueKey('smart-opening-scope-title'),
                        style: AppTypography.textSmBold.copyWith(
                          color: context.colors.textPrimary,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8.h),
                Text(
                  opening.scope,
                  key: const ValueKey('smart-opening-scope-summary'),
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.colors.textSecondary,
                    height: 1.4,
                  ),
                ),
                if (opening.moves case final moves?) ...[
                  SizedBox(height: 8.h),
                  Text(
                    'Selected line',
                    style: AppTypography.textXxsMedium.copyWith(
                      color: context.colors.textSecondary,
                    ),
                  ),
                  SizedBox(height: 4.h),
                  Text(
                    moves,
                    key: const ValueKey('smart-opening-moves'),
                    style: AppTypography.textSmMedium.copyWith(
                      color: context.colors.textPrimary,
                      height: 1.4,
                    ),
                  ),
                ],
              ] else
                Text(
                  'Strong games from ongoing broadcasts, gathered in one place.',
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.colors.textPrimary,
                    height: 1.4,
                  ),
                ),
              SizedBox(height: 16.h),
              Wrap(
                spacing: 10.w,
                runSpacing: 10.h,
                children: [
                  _Stat(
                    label: 'Tournaments',
                    value: '${event.tournamentCount}',
                  ),
                  _Stat(label: 'Live games', value: '${event.liveGameCount}'),
                  if (event.avgElo > 0)
                    _Stat(label: 'Avg ELO', value: 'Ø ${event.avgElo}'),
                ],
              ),
              if (dateSpan.isNotEmpty) ...[
                SizedBox(height: 14.h),
                _MetaRow(icon: Icons.calendar_today_rounded, text: dateSpan),
              ],
              if (event.timeControls.isNotEmpty) ...[
                SizedBox(height: 8.h),
                _MetaRow(
                  icon: Icons.timer_outlined,
                  text: event.timeControls.join(' · '),
                ),
              ],
            ],
          ),
        ),
        if (event.events.isEmpty) ...[
          SizedBox(height: 24.h),
          Center(
            child: Text(
              emptyMessage,
              style: AppTypography.textSmRegular.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ] else ...[
          SizedBox(height: 20.h),
          Text(
            'Included tournaments',
            style: AppTypography.textSmBold.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          SizedBox(height: 10.h),
          ...event.events.map(
            (includedEvent) => Padding(
              padding: EdgeInsets.only(bottom: 8.h),
              child: EventCard(
                tourEventCardModel: includedEvent,
                forceCompactLayout: true,
                heroTagSuffix: 'smart_about_${request.scopeId}',
                onTap: () => _openIncludedEvent(context, ref, includedEvent),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: kPrimaryColor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10.br),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: AppTypography.textMdMedium.copyWith(
              color: context.colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            label,
            style: AppTypography.textXxsMedium.copyWith(
              color: context.colors.textPrimaryMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14.sp, color: context.colors.textPrimaryMuted),
        SizedBox(width: 8.w),
        Expanded(
          child: Text(
            text,
            style: AppTypography.textXsMedium.copyWith(
              color: context.colors.textPrimaryMuted,
            ),
          ),
        ),
      ],
    );
  }
}

/// Chronological event sections for the smart collection. Each event card is
/// immediately followed by the games fetched for that exact event ID.
class _EventsTab extends ConsumerStatefulWidget {
  const _EventsTab();

  @override
  ConsumerState<_EventsTab> createState() => _EventsTabState();
}

class _EventsTabState extends ConsumerState<_EventsTab>
    with AutomaticKeepAliveClientMixin, ScrollToTopListenerMixin {
  @override
  bool get wantKeepAlive => true;

  /// The list's controller, moved as a search changes the events
  /// ([_QueryScroll]).
  final _QueryScroll _queryScroll = _QueryScroll();
  ScrollController get _scrollController => _queryScroll.controller;
  SmartAggregateEvent? _lastLoadedEvent;

  /// Whether controls narrowed the last answer, for its empty state while
  /// it stays on screen through the next fetch.
  bool _settledNarrowed = false;

  @override
  void onScrollToTopRequested() {
    animateScrollControllerToTop(_scrollController);
  }

  @override
  void dispose() {
    _queryScroll.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification.metrics.extentAfter <= 420) _requestOlderDays();
    return false;
  }

  void _requestOlderDays() {
    if (!mounted) return;
    final request = _SmartEventRequestScope.of(context);
    final scope = _SmartTierFilterScope.of(context);
    final query = SmartEventGamesQuery(
      request: request.withNeutralEloRange(),
      filter: _mergeTierIntoFilter(scope.filter, scope.tier),
      searchQuery: scope.searchQuery,
    );
    ref.read(smartAggregateEventRepositoryProvider(query).notifier).loadMore();
  }

  Future<bool> _guardGameOpen(BuildContext context, GamesTourModel game) =>
      ensureSmartEventGameAccess(context);

  Widget _buildGridGame({
    required GamesTourModel game,
    required List<GamesTourModel> games,
    required GamesScreenModel gamesData,
    required LiveGamesBatchKey? liveBatchKey,
    required bool streamEnabled,
  }) {
    final gameIndex = games.indexWhere((item) => item.gameId == game.gameId);
    final safeIndex = gameIndex < 0 ? 0 : gameIndex;
    return GridGameCardWrapperWidget(
      key: ValueKey('smart_event_grouped_grid_${game.gameId}'),
      game: game,
      orderedGames: games,
      gameIndex: safeIndex,
      pinnedIds: gamesData.pinnedGamedIs,
      liveBatchKey: liveBatchKey,
      allowStockfishFallback: true,
      streamEnabled: streamEnabled,
      viewSource: ChessboardView.smartEvent,
      onPinToggle: (updated) async => await ref
          .read(gamesTourScreenProvider.notifier)
          .togglePinGame(updated.gameId, sourceTourId: updated.tourId),
      onChangedWithLiveGames: (updatedGames) async {
        final allowed = await _guardGameOpen(context, updatedGames[safeIndex]);
        if (!allowed || !mounted) return;
        ref
            .read(gameCardWrapperProvider)
            .navigateToChessBoard(
              context: context,
              orderedGames: updatedGames,
              gameIndex: safeIndex,
              onReturnFromChessboard: (_) {},
              viewSource: ChessboardView.smartEvent,
            );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final request = _SmartEventRequestScope.of(context);
    final scope = _SmartTierFilterScope.of(context);
    final query = SmartEventGamesQuery(
      request: request.withNeutralEloRange(),
      filter: _mergeTierIntoFilter(scope.filter, scope.tier),
      searchQuery: scope.searchQuery,
    );
    final async = ref.watch(smartAggregateEventRepositoryProvider(query));
    final streamEnabled =
        scope.tabIndex == 2 && (ModalRoute.of(context)?.isCurrent ?? true);

    final current = async.valueOrNull;
    if (current != null) {
      _lastLoadedEvent = current;
      _settledNarrowed = scope.narrowed;
      // Hits start from the top; the list comes back where it was when the
      // words are cleared or the search closes. A previous answer kept on
      // screen meanwhile does not move.
      _queryScroll.show(scope.searchQuery);
    }
    // A re-keyed query in flight: the last answer stays on screen, under
    // [_QueryProgress], until the new one lands.
    final stale = current == null && async.isLoading ? _lastLoadedEvent : null;
    final event = current ?? stale;
    final inset = _listInset();

    Widget content;
    if (event == null) {
      content = async.hasError
          ? GenericErrorWidget(
              key: const ValueKey('smart_events_error'),
              onRetry: () =>
                  ref.invalidate(smartAggregateEventRepositoryProvider(query)),
            )
          : const _GamesShimmerList(key: ValueKey('smart_events_loading'));
    } else {
      // An answer with no games is still this list, as on Games: a search
      // with no hits never swaps the list out, so clearing it puts the list
      // back where the reader left it.
      final games = event.games;
      final gamesData = GamesScreenModel(
        gamesTourModels: games,
        pinnedGamedIs: event.pinnedGameIds,
      );
      final liveBatchKeyByGameId = liveBatchKeysForGames(
        games: games,
        scopePrefix: 'smart_event_events:${request.scopeId}',
      );
      final viewMode = ref.watch(gamesListViewModeProvider);
      final isGrid = viewMode == GamesListViewMode.chessBoardGrid;
      final gridColumns = ResponsiveHelper.columnsForWidth(
        MediaQuery.sizeOf(
              context,
            ).width.clamp(0, ResponsiveHelper.contentMaxWidth) -
            2 * inset,
        minItemWidth: 220,
        spacing: 16.sp,
        minColumns: 2,
        maxColumns: 4,
      );
      final rows = _buildEventGameRows(
        event,
        gridColumns: isGrid ? gridColumns : 1,
      );
      final horizontalPadding = inset;
      final rowCount = games.isEmpty
          ? 1
          : rows.length + (event.hasMore || event.isLoadingMore ? 1 : 0);

      content = NotificationListener<ScrollNotification>(
        key: const ValueKey('smart_events_data'),
        onNotification: _handleScrollNotification,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.contentMaxWidth,
            ),
            child: RefreshIndicator(
              color: context.colors.accentText,
              backgroundColor: context.colors.surface,
              onRefresh: () async {
                ref.invalidate(smartEventResolvedEventsProvider);
                ref.invalidate(smartAggregateEventRepositoryProvider);
              },
              child: ListView.builder(
                key: PageStorageKey<String>(
                  'smart_event_events_${request.scopeId}',
                ),
                controller: _scrollController,
                scrollCacheExtent: kListScrollCacheExtent,
                // Narrowed to nothing, the no-hits line keeps the list's
                // gutter itself ([SearchNoMatches]).
                padding: games.isEmpty
                    ? EdgeInsets.zero
                    : EdgeInsets.fromLTRB(
                        horizontalPadding,
                        8.sp,
                        horizontalPadding,
                        0,
                      ),
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                // Its last row is the list's end ([_ListEnd]).
                itemCount: rowCount + 1,
                itemBuilder: (context, index) {
                  if (index == rowCount) return const _ListEnd();
                  if (games.isEmpty) {
                    if (!_settledNarrowed) {
                      return const _EmptyState(
                        key: ValueKey('smart_events_empty'),
                        message: 'No events right now',
                      );
                    }
                    final words = _queryScroll.shown;
                    return SearchNoMatches(
                      key: const ValueKey('smart_events_empty'),
                      query: words,
                      subject: 'events',
                      onClear: words.isEmpty ? null : scope.onClearSearch,
                    );
                  }
                  if (index >= rows.length) {
                    return _PageSlot(loading: event.isLoadingMore);
                  }

                  final row = rows[index];
                  if (row.event != null) {
                    return Padding(
                      padding: EdgeInsets.only(
                        top: row.isFirstSection ? 0 : 16.h,
                        bottom: 12.h,
                      ),
                      child: _SmartIncludedEventCard(
                        event: row.event!,
                        heroTagSuffix: 'smart_events_${request.scopeId}',
                      ),
                    );
                  }
                  if (row.gridGames != null) {
                    final rowGames = row.gridGames!;
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: row.isLastInSection ? 16.h : 12.h,
                      ),
                      child: Row(
                        children: [
                          for (
                            var column = 0;
                            column < gridColumns;
                            column++
                          ) ...[
                            if (column > 0) SizedBox(width: 12.sp),
                            Expanded(
                              child: column < rowGames.length
                                  ? _buildGridGame(
                                      game: rowGames[column],
                                      games: games,
                                      gamesData: gamesData,
                                      liveBatchKey:
                                          liveBatchKeyByGameId[rowGames[column]
                                              .gameId],
                                      streamEnabled: streamEnabled,
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  final game = row.game!;
                  final gameIndex = games.indexWhere(
                    (item) => item.gameId == game.gameId,
                  );
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: row.isLastInSection ? 16.h : 12.h,
                    ),
                    child: GameCardWrapperWidget(
                      key: ValueKey('smart_event_grouped_${game.gameId}'),
                      game: game,
                      gamesData: gamesData,
                      gameIndex: gameIndex < 0 ? 0 : gameIndex,
                      isChessBoardVisible:
                          viewMode == GamesListViewMode.chessBoard,
                      viewSource: ChessboardView.smartEvent,
                      onReturnFromChessboard: (_) {},
                      liveBatchKey: liveBatchKeyByGameId[game.gameId],
                      allowStockfishFallback: true,
                      streamEnabled: streamEnabled,
                      onBeforeOpen: () => _guardGameOpen(context, game),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
    }
    if (event != null) {
      // Over the answer on screen while the next one loads.
      content = Stack(
        key: content.key,
        fit: StackFit.passthrough,
        children: [
          content,
          _QueryProgress(loading: stale != null),
        ],
      );
    }

    return TickerMode(
      enabled: streamEnabled,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: content,
      ),
    );
  }
}
