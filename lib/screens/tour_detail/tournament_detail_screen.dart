import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/services/analytics/tournament_telemetry.dart';
import 'package:chessever2/chat/botvinnik_chat_button.dart';
import 'package:chessever2/chat/chat_api.dart';
import 'package:chessever2/chat/chat_screen.dart';
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/main.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/favorites/widgets/games_list_refetch_line.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:chessever2/screens/inbox/inbox_provider.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/standings/steps/standings_steps_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_scroll_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/match_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/knockout_stage_round_resolver.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_before_start_provider.dart';
import 'package:chessever2/screens/tour_detail/bracket/views/knockout_bracket_screen.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_tour_screen.dart';
import 'package:chessever2/screens/tour_detail/about/event_page_provider.dart'
    show standingsTabSaysPlayersProvider;
import 'package:chessever2/screens/tour_detail/about_tour_screen.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_games_provider.dart'
    show combinedRoundsProvider, combinedRoundsKey;
import 'package:chessever2/screens/tour_detail/combined/combined_games_screen.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_standings.dart'
    show CombinedStandingsView;
import 'package:chessever2/screens/tour_detail/combined/combined_standings_screen.dart';
import 'package:chessever2/screens/tour_detail/games_tour/views/games_tour_screen.dart';
import 'package:chessever2/screens/for_you/for_you_screen.dart'
    show ForYouPageTabs;
import 'package:chessever2/screens/group_event/model/tour_detail_view_model.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/event_page_state.dart';
import 'package:chessever2/screens/tour_detail/provider/event_section_visits.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_tabs.dart';
import 'package:chessever2/utils/share_standings.dart';
import 'package:chessever2/widgets/screenshot_share_nudge.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/tournament_stream_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_app_bar_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/tournament_stream_panel.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/category_dropdown.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_quick_actions.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_bar_lead.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_bottom_bar.dart';
import 'package:chessever2/screens/tour_detail/widgets/tournament_menu_button.dart'
    show eventPageLink, shareEventPage;
import 'package:chessever2/screens/tour_detail/widgets/event_search_placeholder.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/foreground_task_scheduler.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/screen_wrapper.dart';
import 'package:chessever2/widgets/scroll_to_top_bus.dart';
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:chessever2/providers/game_list_live_first_provider.dart'
    show kNoLiveGamesRightNowMessage;
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart'
    show botvinnikTabAvailableProvider;
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/home_top_bar.dart'
    show HomeTopBarMetrics, PageTitle;
import 'package:chessever2/widgets/live_first_capsule.dart';
import 'package:chessever2/widgets/live_glyph.dart';
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Success-path tournament-detail chrome: title/dropdown, search, tab switcher.
/// Widget tests scope writer-attribution assertions to this column so About
/// footer copy cannot satisfy them.
@visibleForTesting
const tournamentDetailSuccessAppBarKey = ValueKey<String>(
  'tournament-detail-success-appbar',
);

class TournamentDetailScreen extends ConsumerStatefulWidget {
  const TournamentDetailScreen({super.key});

  @override
  ConsumerState<TournamentDetailScreen> createState() =>
      _TournamentDetailViewState();
}

class _TournamentDetailViewState extends ConsumerState<TournamentDetailScreen>
    with RouteAware, WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late PageController pageController;
  late final ProviderContainer _container;
  final _detailImpression = TournamentDetailImpression();

  /// The header (title row and tabs) and the floating buttons scroll away
  /// with the list and come back as it scrolls up (X-style).
  late final ScrollChromeController _chrome = ScrollChromeController(
    vsync: this,
  );

  /// The tab's full-page search: the field in the header's place, the same
  /// tab under it, filtered, with nothing else around it. The host runs the
  /// morph, back, focus, the chrome and the query; the tab under it is the
  /// tab itself (same list, cards, grouping and view mode).
  final SearchModeController _search = SearchModeController();

  /// Which example the Games search's hint gives ("Search by opening: Ruy
  /// Lopez"): a different one each time the search opens.
  final math.Random _hintRandom = math.Random();
  late int _hintIndex = _hintRandom.nextInt(eventSearchPlaceholderCount);

  void _onSearchOpen() {
    // Swapped while the field's words are still out of sight (or, with
    // reduced motion, before they are first drawn); a close turned round
    // mid-flight keeps the hint it was showing.
    final t = _search.timeline.value;
    if (t > 0 && t < 1) return;
    setState(() {
      _hintIndex =
          (_hintIndex +
              1 +
              _hintRandom.nextInt(eventSearchPlaceholderCount - 1)) %
          eventSearchPlaceholderCount;
    });
  }

  /// Every keystroke: Standings, Players and Combined filter what they hold
  /// at once.
  void _onSearchChanged(String query) =>
      ref.read(standingsSearchQueryProvider.notifier).state = query;

  /// The settled query: the Games tab of one category searches the event's
  /// games (the list keeps what it shows until the hits land).
  void _onSearchQuery(String query) {
    final games = ref.read(gamesTourScreenProvider.notifier);
    if (query.isEmpty) {
      // Emptied in the field: every game again. A close clears in
      // [_onSearchClose].
      if (_search.isSearching && _searchesEventGames()) games.clearSearch();
      return;
    }
    if (!_searchesEventGames()) return;
    unawaited(games.searchGamesEnhanced(query));
  }

  void _onSearchClose() {
    ref.read(standingsSearchQueryProvider.notifier).state = '';
    final searchedGames =
        ref.read(gamesTourScreenProvider).valueOrNull?.isSearchMode ?? false;
    if (searchedGames || _searchesEventGames()) {
      ref.read(gamesTourScreenProvider.notifier).clearSearch();
    }
  }

  /// The search runs against the event's games: the Games tab of a single
  /// category. Combined filters its own list; the other tabs filter theirs.
  bool _searchesEventGames() =>
      ref.read(selectedTourModeProvider) == TournamentDetailScreenMode.games &&
      !ref.read(combinedCategorySelectedProvider);

  /// The Games list is rebuilt from scratch (a refresh, the category's
  /// identity settling) while its search is open: the hits go with it, so
  /// run the query again once it is back.
  void _researchAfterRebuild(
    GamesTourScreenProvider? previous,
    GamesTourScreenProvider next,
  ) {
    if (previous == null || identical(previous, next)) return;
    final query = _search.query;
    if (query.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _search.query != query || !_searchesEventGames()) return;
      unawaited(
        ref.read(gamesTourScreenProvider.notifier).searchGamesEnhanced(query),
      );
    });
  }

  /// Live first turned on: the live games lead, so the list goes to its top
  /// to show them.
  void _showLiveFirst() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _gamesTopBus.request();
    });
  }

  late final String _scrollScopeId;
  final ScrollToTopBus _scrollToTopBus = ScrollToTopBus();

  /// The Games tab alone (Live first). A reselected tab fires both buses, so
  /// every tab still goes to its top as before.
  final ScrollToTopBus _gamesTopBus = ScrollToTopBus();

  late final TournamentDetailLayoutTracker _layoutTracker =
      TournamentDetailLayoutTracker(
        memory: ref.read(tournamentDetailLayoutMemoryProvider),
      );
  late List<TournamentDetailScreenMode> _renderedModes;
  String? _scheduledReferencedRoundId;
  PageRoute<dynamic>? _route;
  int _navRevision = 0;

  /// Reads the viewer's saved choice for this event, so one left in Combined
  /// opens in Combined again. Nothing is asked on the way in: Combined is
  /// turned on from the category picker or the menu.
  void _restoreCombinedSelection(WidgetRef scopedRef) {
    final groupId = scopedRef.watch(combinedCategoryGroupIdProvider);
    // An event with one category never reads storage for this.
    if (groupId == null ||
        !scopedRef.watch(combinedCategoriesProvider).canCombine) {
      return;
    }
    unawaited(
      scopedRef
          .read(combinedCategoryPrefsProvider.notifier)
          .ensureLoaded(groupId),
    );
  }

  /// Combined changes the Games, Standings and Players tabs. Opened from one
  /// of them it turns that tab Combined in place; opened from About or
  /// Bracket, which it leaves alone, it brings Games forward.
  void _showGamesTab() {
    if (!mounted) return;
    final index = _renderedModes.indexOf(TournamentDetailScreenMode.games);
    if (index < 0 ||
        combinedAppliesToMode(ref.read(selectedTourModeProvider))) {
      return;
    }
    _handleTabSelection(index, _renderedModes);
  }

  void _scheduleReferencedRoundSelection(
    WidgetRef scopedRef,
    String? roundId,
    AsyncValue<GamesAppBarViewModel> roundsAsync,
  ) {
    if (roundId == null ||
        roundId.isEmpty ||
        _scheduledReferencedRoundId == roundId) {
      return;
    }
    final rounds = roundsAsync.valueOrNull;
    if (rounds?.selectedId != roundId || rounds?.userSelectedId != true) return;
    _scheduledReferencedRoundId = roundId;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = scopedRef.read(gamesAppBarProvider).valueOrNull;
      if (current?.selectedId != roundId || current?.userSelectedId != true) {
        _scheduledReferencedRoundId = null;
        return;
      }
      scrollToRoundFromTournamentContext(scopedRef, roundId);
      scopedRef.read(pendingRoundNavigationProvider.notifier).state = null;
      _scheduledReferencedRoundId = null;
    });
  }

  /// The event page [tournamentDetailVisibleProvider] speaks of.
  static _TournamentDetailViewState? _visiblePage;

  /// This page's say in whether live games move. It ends with the route.
  LiveStreamHold? _streaming;

  void _setRouteActive(bool active) {
    final visibility = ref.read(tournamentDetailVisibleProvider.notifier);
    final holds = ref.read(liveStreamHoldsProvider.notifier);
    final route = _route;
    Future.microtask(() {
      if (active) {
        if (!mounted) return;
        _visiblePage = this;
        visibility.state = true;
        if (_streaming == null && route != null) {
          _streaming = holds.hold(streams: true)..until(route);
          unawaited(
            route.completed.whenComplete(() => _leaveSight(visibility)),
          );
        } else {
          _streaming?.resume();
        }
      } else {
        _leaveSight(visibility);
        _streaming?.streams = false;
      }
    });
  }

  /// A link that clears the pages above the first takes this one out without
  /// telling it, so its route's end calls this too.
  void _leaveSight(StateController<bool> visibility) {
    if (_visiblePage != this) return;
    _visiblePage = null;
    if (visibility.mounted) visibility.state = false;
  }

  @override
  void didPush() {
    markGamesTourScrollScopeActive(_scrollScopeId);
    _setRouteActive(true);
    super.didPush();
  }

  @override
  void didPop() {
    EventPageState.reclaimed(this);
    clearGamesTourScrollScopeActive(_scrollScopeId);
    // The page it leaves for keeps its live cards: this one's say ends with
    // its route, and turns nothing off on the way out.
    final visibility = ref.read(tournamentDetailVisibleProvider.notifier);
    Future.microtask(() => _leaveSight(visibility));
    super.didPop();
  }

  @override
  void didPopNext() {
    EventPageState.reclaimed(this);
    markGamesTourScrollScopeActive(_scrollScopeId);
    _setRouteActive(true);
    _returnToOwnSection();
    super.didPopNext();
  }

  /// The event may still be loaded from an earlier visit, on the section it
  /// showed then. Too long ago, or another one asked for: it is read again.
  /// Not while this page is being built, because a page or sheet it covers can
  /// be listening too; the route has not moved into view by then.
  void _openOnRightSection() {
    final eventId = ref.read(selectedBroadcastModelProvider)?.id;
    ref.read(eventSectionVisitsProvider).opened(this, eventId);
    if (eventId == null || !ref.exists(tourDetailScreenProvider)) return;
    Future.microtask(() {
      if (!mounted) return;
      final visits = ref.read(eventSectionVisitsProvider);
      final loaded = ref
          .read(tourDetailScreenProvider)
          .valueOrNull
          ?.aboutTourModel
          .id;
      if (loaded == null || loaded.isEmpty) return;
      if (visits.mayKeep(eventId, loaded)) {
        visits.shown(eventId, loaded);
      } else {
        ref.invalidate(tourDetailScreenProvider);
      }
    });
  }

  /// A game link opened above this page may have loaded its own section.
  void _returnToOwnSection() {
    Future.microtask(() {
      if (!mounted) return;
      final own = ref.read(eventSectionVisitsProvider).sectionOf(this);
      if (own == null || !ref.exists(tourDetailScreenProvider)) return;
      ref
          .read(tourDetailScreenProvider.notifier)
          .showSection(own.eventId, own.tourId);
    });
  }

  @override
  void didPushNext() {
    clearGamesTourScrollScopeActive(_scrollScopeId);
    _setRouteActive(false);
    super.didPushNext();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      if (_route != null) routeObserver.unsubscribe(this);
      _route = route;
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (!mounted) return;

    if (state == AppLifecycleState.resumed) {
      _handleAppResumed();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ForegroundTaskScheduler.cancel('tournament_detail_resume_$hashCode');
      _handleAppPaused();
    } else {
      ForegroundTaskScheduler.cancel('tournament_detail_resume_$hashCode');
    }
  }

  void _handleAppResumed() {
    ForegroundTaskScheduler.schedule(
      key: 'tournament_detail_resume_$hashCode',
      task: () async {
        if (!mounted) return;
        final route = ModalRoute.of(context);
        if (route?.isCurrent != true) return;

        markGamesTourScrollScopeActive(_scrollScopeId);
        debugPrint('🔥 TournamentDetail: App resumed - refreshing games');
        // Re-enable streaming when app comes back to foreground
        _streaming?.streams = true;
        ref.invalidate(gameUpdatesStreamProvider);
        ref.invalidate(liveGameUpdateStreamProvider);
        ref.invalidate(gameUpdatesBatchStreamProvider);

        // Refresh games data while preserving current UI state
        // This avoids showing "no games" during the refresh
        final tourDetailAsync = ref.read(tourDetailScreenProvider);
        final tourDetail = tourDetailAsync.valueOrNull;
        final aboutTourModel = tourDetail?.aboutTourModel;
        if (aboutTourModel != null) {
          // Use refreshGames() instead of invalidate() to preserve current state
          // while fetching fresh data in the background
          final rounds =
              ref.read(gamesAppBarProvider).valueOrNull?.gamesAppBarModels ??
              const <GamesAppBarModel>[];
          final representedTourIds = <String>{
            ...representedTournamentIdsForDisplayRounds(
              rounds: rounds,
              selectedTourId: aboutTourModel.id,
              knownTourIds:
                  tourDetail?.tours.map((tour) => tour.tour.id) ??
                  const <String>[],
            ),
            // The Combined list shows every category, not just the selected
            // one, so all of them catch up after a background spell.
            ...ref.read(combinedLiveTourIdsProvider),
          };
          // Combined also re-reads its round names and start times, so a
          // round published or rescheduled meanwhile lands in place.
          final combinedTourIds = ref.read(combinedLiveTourIdsProvider);
          if (combinedTourIds.isNotEmpty) {
            ref.invalidate(
              combinedRoundsProvider(
                combinedRoundsKey(ref.read(combinedCategoriesProvider).tourIds),
              ),
            );
          }
          await Future.wait(
            representedTourIds.map((tourId) async {
              try {
                await ref
                    .read(gamesTourProvider(tourId).notifier)
                    .refreshGames();
              } catch (e) {
                debugPrint(
                  '🔥 TournamentDetail: Error refreshing tour $tourId on resume: $e',
                );
              }
            }),
          );
        }
      },
    );
  }

  void _handleAppPaused() {
    debugPrint('🔥 TournamentDetail: App paused - stopping streaming');
    clearGamesTourScrollScopeActive(_scrollScopeId);
    // Stop streaming when app goes to background to save resources
    _streaming?.streams = false;
  }

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    EventPageState.opened(this);
    _openOnRightSection();
    WidgetsBinding.instance.addObserver(this);
    final initialMode = ref.read(selectedTourModeProvider);
    _renderedModes = tournamentDetailModesFor(
      provisionalTournamentDetailLayoutForMode(initialMode),
    );
    final initialPage = tournamentDetailPageForMode(
      _renderedModes,
      initialMode,
    );
    pageController = PageController(initialPage: initialPage);
    _scrollScopeId = 'games_scroll_${UniqueKey()}';
    markGamesTourScrollScopeActive(_scrollScopeId);
  }

  /// Clears the page's state here and not in [deactivate]: on Android a
  /// dragged sheet moves every page under it to another place in the tree
  /// (`GestureSyncedPredictiveBackBuilder`), which deactivates a page that
  /// stays open. Its tab, round and search were thrown away under it.
  @override
  void dispose() {
    _container.read(eventSectionVisitsProvider).left(this);
    if (EventPageState.ownedBy(this)) {
      resetEventPageState(_container.invalidate);
    }
    EventPageState.closed(this);
    routeObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    clearGamesTourScrollScopeActive(_scrollScopeId);
    ForegroundTaskScheduler.cancel('tournament_detail_resume_$hashCode');
    pageController.dispose();
    _scrollToTopBus.dispose();
    _gamesTopBus.dispose();
    _search.dispose();
    _chrome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    inAppMessageRoutes.identify(context, 'tournament');
    return ProviderScope(
      overrides: [
        gamesTourScrollScopeProvider.overrideWithValue(_scrollScopeId),
      ],
      child: Consumer(
        builder: (context, scopedRef, _) {
          final selectedTourMode = scopedRef.watch(selectedTourModeProvider);
          final tourSummary = scopedRef.watch(
            tourDetailScreenProvider.select((state) {
              final about = state.valueOrNull?.aboutTourModel;
              return (
                tourId: about?.id,
                tourName: about?.name,
                groupBroadcastId: about?.groupBroadcastId,
              );
            }),
          );
          final pendingRoundId = scopedRef.watch(
            pendingRoundNavigationProvider,
          );
          if (pendingRoundId != null && pendingRoundId.isNotEmpty) {
            final roundsAsync = scopedRef.watch(gamesAppBarProvider);
            _scheduleReferencedRoundSelection(
              scopedRef,
              pendingRoundId,
              roundsAsync,
            );
          }
          final tourId = tourSummary.tourId;
          final previousTourId = _layoutTracker.activeTourId;
          final knockoutDetection = tourId == null || tourId.isEmpty
              ? null
              : scopedRef.watch(
                  knockoutTournamentStateProvider(tourId).select(
                    (state) => (
                      isTeam: state.isTeamEvent,
                      isKnockout: state.isKnockout,
                      isPending: state.isDetectionPending,
                    ),
                  ),
                );
          final resolvedLayout = _layoutTracker.resolve(
            tourId: tourId,
            isTeam: knockoutDetection?.isTeam ?? false,
            isKnockout: knockoutDetection?.isKnockout ?? false,
            isDetectionPending: knockoutDetection?.isPending ?? false,
            unresolvedLayout: provisionalTournamentDetailLayoutForMode(
              selectedTourMode,
            ),
          );
          final hasResolvedTour = _layoutTracker.activeTourId != null;
          final layout = hasResolvedTour
              ? resolvedLayout
              : provisionalTournamentDetailLayoutForMode(selectedTourMode);
          final visibleModes = tournamentDetailModesFor(layout);
          final activeTourChanged =
              tourId != null &&
              tourId.isNotEmpty &&
              previousTourId != _layoutTracker.activeTourId;
          final layoutChanged = !listEquals(_renderedModes, visibleModes);
          if (activeTourChanged || layoutChanged) {
            _renderedModes = visibleModes;
            _alignNavigationToVisibleModes(visibleModes, selectedTourMode);
          }
          final effectiveMode = normalizeTournamentDetailMode(
            visibleModes,
            selectedTourMode,
          );
          final isTeam = layout == TournamentDetailLayout.team;
          final selectedBroadcast = scopedRef.watch(
            selectedBroadcastModelProvider,
          );
          _detailImpression.observe(
            context,
            tournamentId: selectedBroadcast?.id ?? tourSummary.groupBroadcastId,
            tourId: tourSummary.tourId,
            tab: effectiveMode.name,
          );
          final combinedSelected = scopedRef.watch(
            combinedCategorySelectedProvider,
          );
          scopedRef.listen<int>(
            combinedGamesTabRequestProvider,
            (_, __) => _showGamesTab(),
          );
          _restoreCombinedSelection(scopedRef);

          scopedRef.listen<GamesTourScreenProvider>(
            gamesTourScreenProvider.notifier,
            _researchAfterRebuild,
          );
          final gamesTab = effectiveMode == TournamentDetailScreenMode.games;
          final stepsInView =
              effectiveMode == TournamentDetailScreenMode.standings &&
              scopedRef.watch(
                standingsStepsProvider.select((steps) => steps != null),
              );
          final searchLabel = _searchLabel(
            effectiveMode,
            teamStandings: isTeam && !combinedSelected,
          );

          // Back from the search closes it, back to the tab it searched; the
          // host owns that, the morph, the field and the query.
          return SearchModeHost(
            controller: _search,
            chrome: _chrome,
            debounce: const Duration(milliseconds: 200),
            onOpen: _onSearchOpen,
            onChanged: _onSearchChanged,
            onQuery: _onSearchQuery,
            onClose: _onSearchClose,
            child: ScreenWrapper(
              child: Scaffold(
                key: e2eKey(E2eIds.tournamentDetailRoot),
                // Per tab, in the thumb's reach, on one bar ([_EventBar]).
                // Searching, its glass becomes the field.
                floatingActionButtonLocation: const EventBottomBarLocation(),
                floatingActionButton: SlidingFabs(
                  controller: _chrome,
                  child: _EventBar(
                    mode: effectiveMode,
                    gap: EventBottomBar.gapOf(context),
                    inset: MediaQuery.viewPaddingOf(context).bottom,
                    searchLabel: searchLabel,
                    onLiveFirstOn: _showLiveFirst,
                    onStreamOn: _chrome.show,
                    chatContext: ChatScreenContext(
                      screen: 'tournament',
                      eventId: selectedBroadcast?.id,
                      eventName: selectedBroadcast?.name,
                      tournamentId: tourSummary.tourId,
                      tournamentName: tourSummary.tourName,
                    ),
                  ),
                ),
                body: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: ResponsiveHelper.isTablet
                          ? ResponsiveHelper.contentMaxWidth
                          : double.infinity,
                    ),
                    child: Column(
                      children: [
                        // Folds up under the status bar as the list scrolls
                        // down, returns on a quick scroll back or at the top.
                        // Search replaces the header in every loading state.
                        CollapsingChrome(
                          controller: _chrome,
                          statusInset:
                              MediaQuery.viewPaddingOf(context).top + 4.h,
                          // Combined standings pin each category's
                          // header to the list's top, and the steps their
                          // score: never under the clock.
                          foldsInset: !combinedSelected
                              ? !stepsInView
                              : effectiveMode ==
                                        TournamentDetailScreenMode.games ||
                                    effectiveMode ==
                                        TournamentDetailScreenMode.about,
                          child: SearchModeHeaderSlot(
                            header: Consumer(
                              builder: (context, headerRef, _) {
                                final tourDetailAsync = headerRef.watch(
                                  tourDetailScreenProvider,
                                );
                                return tourDetailAsync.when(
                                  data: (data) => _buildSuccessAppBar(
                                    data,
                                    effectiveMode,
                                    visibleModes,
                                    tourId: tourId,
                                  ),
                                  error: (error, stackTrace) =>
                                      _buildErrorAppBar(
                                        error,
                                        effectiveMode,
                                        visibleModes,
                                        tourId: tourId,
                                      ),
                                  loading: () => _buildLoadingAppBar(
                                    selectedBroadcast?.name ?? 'ChessEver',
                                    effectiveMode,
                                    visibleModes,
                                    tourId: tourId,
                                  ),
                                );
                              },
                            ),
                            search: _EventSearchHeader(
                              gamesTab: gamesTab,
                              label: searchLabel,
                              hintIndex: _hintIndex,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ScrollChromeRegion(
                                controller: _chrome,
                                quickRevealOnly: true,
                                // The Bracket is a canvas, not a list.
                                enabled:
                                    effectiveMode !=
                                    TournamentDetailScreenMode.bracket,
                                child: ScrollToTopScope(
                                  bus: _scrollToTopBus,
                                  child: ListenableBuilder(
                                    listenable: _search,
                                    builder: (context, _) => _buildPages(
                                      scopedRef,
                                      effectiveMode: effectiveMode,
                                      visibleModes: visibleModes,
                                      isTeam: isTeam,
                                      combinedSelected: combinedSelected,
                                    ),
                                  ),
                                ),
                              ),
                              // Along the list's top while the Games search
                              // runs, as on every other Games list: the list
                              // keeps what it shows meanwhile.
                              PositionedDirectional(
                                top: 0,
                                start: 0,
                                end: 0,
                                child: _SearchProgress(
                                  search: _search,
                                  active: gamesTab && !combinedSelected,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// The tabs, swiped between while no search is open (a search belongs to
  /// the tab it opened on).
  Widget _buildPages(
    WidgetRef scopedRef, {
    required TournamentDetailScreenMode effectiveMode,
    required List<TournamentDetailScreenMode> visibleModes,
    required bool isTeam,
    required bool combinedSelected,
  }) {
    return PagesAtRest(
      controller: pageController,
      onRest: (index) => _handlePageChanged(index, visibleModes),
      child: PageView.builder(
        controller: pageController,
        physics: _search.pagePhysics(
          effectiveMode == TournamentDetailScreenMode.bracket
              ? const NeverScrollableScrollPhysics()
              : null,
        ),
        itemCount: visibleModes.length,
        onPageChanged: (index) => _handlePageChanged(index, visibleModes),
        itemBuilder: (context, index) {
          if (index >= visibleModes.length) {
            return const SizedBox.shrink();
          }
          switch (visibleModes[index]) {
            case TournamentDetailScreenMode.about:
              return TickerMode(
                enabled: effectiveMode == TournamentDetailScreenMode.about,
                child: AboutTourScreen(
                  onOpenTab: (mode) {
                    final index = visibleModes.indexOf(mode);
                    if (index >= 0) _handleTabSelection(index, visibleModes);
                  },
                ),
              );
            case TournamentDetailScreenMode.games:
              // PageView keeps this tab mounted. Release card hydration, clocks
              // and live listeners while another tab is selected, preserving
              // its scroll/expansion state for the return.
              return TickerMode(
                enabled: effectiveMode == TournamentDetailScreenMode.games,
                // Its own top: Live first takes the Games list there alone.
                child: ScrollToTopScope(
                  bus: _gamesTopBus,
                  // Combined swaps the list, not the tab: every category's
                  // rounds in one place.
                  child: GamesTabWithStream(
                    list: combinedSelected
                        ? const CombinedGamesScreen()
                        : const GamesTourScreen(),
                  ),
                ),
              );
            case TournamentDetailScreenMode.bracket:
              return TickerMode(
                enabled: effectiveMode == TournamentDetailScreenMode.bracket,
                child: const KnockoutBracketScreen(),
              );
            case TournamentDetailScreenMode.standings:
              // Combined swaps the table, not the tab: every category's own
              // standings in one list, team tables for team categories.
              return TickerMode(
                enabled: effectiveMode == TournamentDetailScreenMode.standings,
                child: combinedSelected
                    ? ScreenshotShareNudge(
                        enabled:
                            effectiveMode == TournamentDetailScreenMode.standings,
                        onShare: () =>
                            shareTournamentStandings(
                              context,
                              scopedRef,
                              screenshot: true,
                            ),
                        child: const CombinedStandingsScreen(),
                      )
                    : isTeam
                    // Team events: team table (no standings-image share nudge;
                    // the individual standings the nudge shares now live on the
                    // Players tab).
                    ? const TeamStandingsScreen()
                    : ScreenshotShareNudge(
                        enabled:
                            effectiveMode == TournamentDetailScreenMode.standings,
                        onShare: () =>
                            shareTournamentStandings(
                              context,
                              scopedRef,
                              screenshot: true,
                            ),
                        child: PlayerTourScreen(),
                      ),
              );
            case TournamentDetailScreenMode.players:
              // Individual standings for team events; the share nudge follows
              // them here.
              return TickerMode(
                enabled: effectiveMode == TournamentDetailScreenMode.players,
                child: ScreenshotShareNudge(
                  enabled: effectiveMode == TournamentDetailScreenMode.players,
                  onShare: () => shareTournamentStandings(
                    context,
                    scopedRef,
                    screenshot: true,
                  ),
                  child: combinedSelected
                      ? const CombinedStandingsScreen(
                          view: CombinedStandingsView.players,
                        )
                      : PlayerTourScreen(),
                ),
              );
          }
        },
      ),
    );
  }

  Widget _headerColumn({
    Key? key,
    required Widget topRow,
    required TournamentDetailScreenMode selectedTourMode,
    required List<TournamentDetailScreenMode> visibleModes,
    required String? tourId,
  }) {
    return Column(
      key: key,
      children: [
        topRow,
        SizedBox(height: 8.h),
        _EventTabBar(
          tourId: tourId,
          selectedTourMode: selectedTourMode,
          modes: visibleModes,
          pageController: pageController,
          onChanged: (index) => _handleTabSelection(index, visibleModes),
        ),
        // The success header's gap under its tabs: the slot is the same
        // height whichever state it shows.
        SizedBox(height: 4.h),
      ],
    );
  }

  Widget _buildSuccessAppBar(
    TourDetailViewModel data,
    TournamentDetailScreenMode selectedTourMode,
    List<TournamentDetailScreenMode> visibleModes, {
    required String? tourId,
  }) {
    return _headerColumn(
      key: tournamentDetailSuccessAppBarKey,
      topRow: selectedTourMode == TournamentDetailScreenMode.games
          ? const GamesAppBarWidget()
          : _TourDetailDropDownAppBar(data: data),
      selectedTourMode: selectedTourMode,
      visibleModes: visibleModes,
      tourId: tourId,
    );
  }

  Widget _buildLoadingAppBar(
    String title,
    TournamentDetailScreenMode selectedTourMode,
    List<TournamentDetailScreenMode> visibleModes, {
    required String? tourId,
  }) {
    return _headerColumn(
      topRow: _LoadingAppBarWithTitle(title: title),
      selectedTourMode: selectedTourMode,
      visibleModes: visibleModes,
      tourId: tourId,
    );
  }

  Widget _buildErrorAppBar(
    Object error,
    TournamentDetailScreenMode selectedTourMode,
    List<TournamentDetailScreenMode> visibleModes, {
    required String? tourId,
  }) {
    return _headerColumn(
      topRow: _LoadingAppBarWithTitle(
        title: userFacingError(error),
        loading: false,
      ),
      selectedTourMode: selectedTourMode,
      visibleModes: visibleModes,
      tourId: tourId,
    );
  }

  DateTime? _lastTabTapAt;

  void _handleTabSelection(
    int index,
    List<TournamentDetailScreenMode> visibleModes,
  ) {
    try {
      final selectedMode = tournamentDetailModeForPage(visibleModes, index);
      final currentMode = ref.read(selectedTourModeProvider);
      if (selectedMode == currentMode && !pageController.headsElsewhere(index)) {
        _scrollToTopBus.request();
        _gamesTopBus.request();
        return;
      }
      _lastTabTapAt = DateTime.now();
      Telemetry.screenTab(context, 'event_${selectedMode.name}', method: 'tap');
      // Drop the keyboard when leaving the search-enabled tabs so the field
      // and the keyboard collapse together, instead of the keyboard hovering
      // over About after a swipe.
      FocusScope.of(context).unfocus();
      _chrome.show();
      final rev = ++_navRevision;
      // Schedule the state change to avoid mutating provider state during
      // layout/semantics passes, which can trigger parentDataDirty assertions.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || rev != _navRevision) return;
        ref.read(selectedTourModeProvider.notifier).update((_) => selectedMode);
      });
      // The page moves on the spring the morph and the chrome move on:
      // driven by the spring itself, so a finger or another tab takes over
      // mid-flight, and it jumps with reduced motion.
      unawaited(pageController.springTo(index, context: context));
    } catch (e) {
      debugPrint('Error handling tab selection: $e');
    }
  }

  void _handlePageChanged(
    int index,
    List<TournamentDetailScreenMode> visibleModes,
  ) {
    try {
      // Update the selected mode when page changes (from swiping)
      final nextMode = tournamentDetailModeForPage(visibleModes, index);
      final currentMode = ref.read(selectedTourModeProvider);

      if (currentMode != nextMode) {
        // A tab tap springs the pager through the pages between; only a
        // finger's swipe is logged here.
        final tappedAt = _lastTabTapAt;
        if (tappedAt == null ||
            DateTime.now().difference(tappedAt) >
                const Duration(milliseconds: 900)) {
          Telemetry.screenTab(
            context,
            'event_${nextMode.name}',
            method: 'swipe',
          );
        }
        FocusScope.of(context).unfocus();
        _chrome.show();
        final rev = ++_navRevision;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || rev != _navRevision) return;
          ref.read(selectedTourModeProvider.notifier).update((_) => nextMode);
        });
      }
    } catch (e) {
      debugPrint('Error handling page change: $e');
    }
  }

  void _alignNavigationToVisibleModes(
    List<TournamentDetailScreenMode> visibleModes,
    TournamentDetailScreenMode selectedMode,
  ) {
    final normalizedMode = normalizeTournamentDetailMode(
      visibleModes,
      selectedMode,
    );
    final targetPage = tournamentDetailPageForMode(
      visibleModes,
      normalizedMode,
    );
    final rev = ++_navRevision;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || rev != _navRevision) return;
      if (ref.read(selectedTourModeProvider) != normalizedMode) {
        ref.read(selectedTourModeProvider.notifier).state = normalizedMode;
      }
      if (!pageController.hasClients) return;
      final currentPage =
          pageController.page?.round() ?? pageController.initialPage;
      if (currentPage != targetPage) {
        pageController.jumpToPage(targetPage);
      }
    });
  }
}

/// The tab strip, on its own so that a new name for the table's tab
/// ([standingsTabSaysPlayersProvider]) never rebuilds the whole screen.
class _EventTabBar extends ConsumerWidget {
  const _EventTabBar({
    required this.tourId,
    required this.selectedTourMode,
    required this.modes,
    required this.pageController,
    required this.onChanged,
  });

  final String? tourId;
  final TournamentDetailScreenMode selectedTourMode;
  final List<TournamentDetailScreenMode> modes;
  final PageController pageController;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onlyPlayers = ref.watch(
      standingsTabSaysPlayersProvider(tourId ?? ''),
    );

    // The header and the tabs read as one column: the strip starts at the
    // chevron's point and ends at the ⋮'s outer edge, which mirrors it, and
    // its middle tab sits under the category chip (EventHeaderMetrics).
    final horizontalPadding = EventHeaderMetrics.backInk;
    final options = [
      for (final mode in modes)
        mode == TournamentDetailScreenMode.standings && onlyPlayers
            ? _mappedName[TournamentDetailScreenMode.players]!
            : _mappedName[mode]!,
    ];
    final selectedIndex = modes.indexOf(selectedTourMode);
    final safeIndex = selectedIndex >= 0 ? selectedIndex : 0;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: ForYouPageTabs(
            dotScope: 'event.tab',
            pageController: pageController,
            selectedIndex: safeIndex,
            labels: options,
            onSelected: onChanged,
          ),
        ),
        Divider(height: 1, thickness: 1, color: context.colors.divider),
      ],
    );
  }
}

class _TourDetailDropDownAppBar extends ConsumerWidget {
  const _TourDetailDropDownAppBar({required this.data});

  final TourDetailViewModel data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (data.tours.isEmpty) {
      return const _LoadingAppBarWithTitle(
        title: 'No tournaments available',
        loading: false,
      );
    }

    // The Games header's row without the board view: the back, the chip
    // and the ⋮ exactly where Games puts them, so switching tabs moves
    // nothing.
    return EventHeaderRow(middle: const CategoryDropdown(), tourData: data);
  }
}

/// The header's title row while the event has no name of its own to show:
/// loading (a stand-in name, shimmering) or failed (what went wrong, read
/// whole). The back sits where every header of the event, and its search,
/// puts it; the words are centred on the screen in the pushed-page title
/// voice ([PageTitle]), as every pushed page names itself.
class _LoadingAppBarWithTitle extends StatelessWidget {
  const _LoadingAppBarWithTitle({required this.title, this.loading = true});

  final String title;

  /// False for the error bar, which must read as text, not a shimmer.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final Widget words = loading
        ? SkeletonWidget(child: PageTitle(title))
        // A failure may need a second line to be read whole.
        : MediaQuery.withClampedTextScaling(
            maxScaleFactor: HomeTopBarMetrics.maxTextScale,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: PageTitle.style(context),
            ),
          );
    // The loaded header's row: the back in place, the words centred on the
    // screen, kept clear of the back on both sides.
    return EventHeaderRow(middle: words, reserveControls: false);
  }
}

const _mappedName = {
  TournamentDetailScreenMode.about: 'About',
  TournamentDetailScreenMode.games: 'Games',
  TournamentDetailScreenMode.bracket: 'Bracket',
  TournamentDetailScreenMode.standings: 'Standings',
  TournamentDetailScreenMode.players: 'Players',
};

/// What a tab's search looks for, on its button and in its empty field.
String _searchLabel(
  TournamentDetailScreenMode mode, {
  required bool teamStandings,
}) => switch (mode) {
  TournamentDetailScreenMode.games => 'Search games',
  TournamentDetailScreenMode.standings when teamStandings => 'Search teams',
  _ => 'Search players',
};

/// The header while a tab is being searched: the canonical search header (a
/// way back and the field, nothing else), the tab itself filling the page
/// under it as the reader types. Games searches players, openings, ECO,
/// countries, titles and results, so its hint gives one of those as an
/// example; Standings and Players search by name.
class _EventSearchHeader extends ConsumerWidget {
  const _EventSearchHeader({
    required this.gamesTab,
    required this.label,
    required this.hintIndex,
  });

  final bool gamesTab;
  final String label;
  final int hintIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hint = gamesTab
        ? eventSearchPlaceholderForIndex(
            hintIndex,
            countryCode: ref
                .watch(countryDropdownProvider)
                .valueOrNull
                ?.countryCode,
          )
        : label;
    return SearchModeHeader(
      hintText: hint,
      closeKey: const ValueKey('event_search_close'),
    );
  }
}

/// While the Games search runs: the Games lists' quiet line
/// ([GamesListRefetchLine]) along the top of the list. The list keeps what
/// it shows (every game, or the last hits) until the new hits land, so
/// nothing on the page is wiped or replaced by a spinner.
class _SearchProgress extends ConsumerWidget {
  const _SearchProgress({required this.search, required this.active});

  final SearchModeController search;

  /// The tab in view searches the event's games (one category's Games).
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = active && ref.watch(gamesTourSearchPendingProvider);
    return ListenableBuilder(
      listenable: search,
      builder: (context, _) =>
          GamesListRefetchLine(active: pending && search.isSearching),
    );
  }
}

/// The single-category Games list still shows a search's hits. Closing the
/// search puts back the list the hits replaced in the same frame, or, when
/// there was none, leaves the hits up until the list of every game is
/// rebuilt; Combined drops its search with the query, at once.
bool _listHoldsSearchHits(EventProviderReader read) =>
    !read(combinedCategorySelectedProvider) &&
    read(
      gamesTourScreenProvider.select(
        (screen) => screen.valueOrNull?.isSearchMode ?? false,
      ),
    );

/// The event's bar for the tab in view ([EventBottomBar]).
///
/// Games: five marks. The first goes by the moment ([EventBarLead]): Live
/// first while a game is in play, the event's alerts between rounds, Collapse
/// all once the event is over. Then the event's stream (or, with none yet,
/// the way to add one), No Spoilers, Share, and the search at the end.
/// Standings: Botvinnik, Share and the search. Players: Share and the search.
/// About keeps Botvinnik alone in the corner, where its round strip leaves
/// room for it; Bracket keeps that corner for the canvas's zoom controls.
/// Botvinnik stays on About and Standings only (Trello #1420); everywhere
/// else it has its own tab.
///
/// The bar stands in the middle of the page and the search at its end.
/// Searching, the bar stays: the search page's host flies its glass into the
/// field, and back on close.
class _EventBar extends ConsumerStatefulWidget {
  const _EventBar({
    required this.mode,
    required this.gap,
    required this.inset,
    required this.searchLabel,
    required this.onLiveFirstOn,
    required this.onStreamOn,
    required this.chatContext,
  });

  final TournamentDetailScreenMode mode;

  /// Space under the bar ([EventBottomBar.gapOf]).
  final double gap;

  /// The system's own strip at the screen's foot, which the Scaffold has
  /// taken away inside its button slot.
  final double inset;
  final String searchLabel;

  /// Live first was turned on: the list goes to its top, where the live
  /// games now lead.
  final VoidCallback onLiveFirstOn;

  /// The stream was turned on: it opens under the header, never the clock.
  final VoidCallback onStreamOn;
  final ChatScreenContext chatContext;

  @override
  ConsumerState<_EventBar> createState() => _EventBarState();
}

class _EventBarState extends ConsumerState<_EventBar> {
  /// The first place as it was before a search: what is live among the hits
  /// says nothing of the event.
  ({EventBarLead lead, bool ready})? _lead;

  /// The stream action as it was before a search: search clears the scope, so
  /// holding the last action avoids bar-width jumps while searching.
  TournamentStreamAction? _streamAction;

  /// The bell's change is being saved.
  bool _alertsBusy = false;

  /// A tap, counted: which mark, and whether it is on after it.
  void _log(String button, {bool? on}) => Telemetry.log(
    TelemetryEvents.eventBarButtonTapped,
    {'button': button, 'tab': widget.mode.name, 'is_on': ?on},
  );

  @override
  Widget build(BuildContext context) {
    final mode = widget.mode;
    // The Games list's live-game polls (Live first keeps them running from
    // its kept-alive tab) wait while another tab is in front or a board
    // covers the event, whichever tab it was opened from.
    syncEventGamesLiveIdsVisibility(
      context,
      ref,
      gamesInView: mode == TournamentDetailScreenMode.games,
    );
    final List<EventBarAction> actions;
    switch (mode) {
      case TournamentDetailScreenMode.bracket:
        return const SizedBox.shrink();
      case TournamentDetailScreenMode.about:
        return _aboutCorner();
      case TournamentDetailScreenMode.players:
        actions = [_shareStandings()];
      case TournamentDetailScreenMode.standings:
        // The share stands where it does on Games: beside the search.
        actions = [?_botvinnik(), _shareStandings()];
      case TournamentDetailScreenMode.games:
        // Nothing to search before the first pairings.
        if (ref.watch(eventAwaitsGamesProvider)) return const SizedBox.shrink();
        final archive = isVirtualGamebaseId(
          ref.watch(
                tourDetailScreenProvider.select(
                  (detail) => detail.valueOrNull?.aboutTourModel.id,
                ),
              ) ??
              '',
        );
        actions = [
          _leadAction(),
          // Archive games have no stream, no results to hide and no page to
          // share.
          if (!archive) ...[_stream(), _noSpoilers(), ?_share()],
        ];
    }
    return EventBottomBar(
      gap: widget.gap,
      actions: actions,
      searchLabel: widget.searchLabel,
      onSearch: () => _log('search'),
    );
  }

  Widget _aboutCorner() {
    if (!ref.watch(botvinnikTabAvailableProvider)) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.bottomRight,
      heightFactor: 1,
      child: Padding(
        padding: EdgeInsets.only(
          right: kFloatingActionButtonMargin,
          bottom: kFloatingActionButtonMargin + widget.inset,
        ),
        child: BotvinnikChatButton(
          screenContext: widget.chatContext,
          iconOnly: true,
        ),
      ),
    );
  }

  EventBarAction _leadAction() {
    final holdsHits = _listHoldsSearchHits(ref.watch);
    final current = ref.watch(eventBarLeadProvider);
    final (:lead, :ready) = holdsHits
        ? _lead ?? (lead: current.lead, ready: false)
        : _lead = current;
    switch (lead) {
      case EventBarLead.live:
        final on = ref.watch(eventGamesLiveFirstProvider);
        return EventBarAction(
          id: 'live_first',
          // The server's live count joins the words once it arrives.
          label: LiveFirstCapsule.semanticsLabelFor(
            on: on,
            liveCount: ref.watch(eventGamesLiveCountProvider),
          ),
          on: on,
          haptic: HapticFeedbackService.toggle,
          glyph: (color, size) => LiveGlyph(
            size: size + 1,
            dotColor: context.colors.accentText,
            waveColor: color,
          ),
          onTap: ready ? _pressLiveFirst : null,
        );
      case EventBarLead.alerts:
        final event = ref.watch(selectedBroadcastModelProvider);
        final on = event != null && watchEventAlertsOn(ref, event);
        return EventBarAction(
          id: 'alerts',
          label: on ? 'Turn off event alerts' : 'Alert me when rounds start',
          on: on,
          haptic: HapticFeedbackService.toggle,
          glyph: (color, size) => Icon(
            on
                ? Icons.notifications_active_rounded
                : Icons.notifications_none_rounded,
            color: color,
            size: size + 2,
          ),
          onTap: event == null
              ? null
              : () => unawaited(_pressAlerts(event, on: on)),
        );
      case EventBarLead.rounds:
        final sections = ref.watch(eventGamesSectionsProvider);
        // Watched, so the mark turns as the last round folds.
        ref
          ..watch(roundExpansionProvider)
          ..watch(matchExpansionProvider);
        final folded = eventGamesSectionsCollapsed(ref.read, sections);
        return EventBarAction(
          id: 'rounds',
          // Its mark and its words turn over; it is no mode that stays on.
          label: folded ? kExpandAllRoundsLabel : kCollapseAllRoundsLabel,
          glyph: (color, size) => Icon(
            folded ? Icons.unfold_more_rounded : Icons.unfold_less_rounded,
            color: color,
            size: size + 5,
          ),
          onTap: sections.isEmpty || !ready
              ? null
              : () {
                  toggleEventGamesSections(ref.read);
                  _log('rounds', on: !folded);
                },
        );
    }
  }

  void _pressLiveFirst() {
    final press = pressEventGamesLiveFirst(ref.read);
    switch (press) {
      case EventLiveFirstPress.nothingLive:
        showAppSnack(context, kNoLiveGamesRightNowMessage);
      case EventLiveFirstPress.turnedOn:
        widget.onLiveFirstOn();
        showAppSnack(context, 'Live games first');
      case EventLiveFirstPress.turnedOff:
        showAppSnack(context, 'Usual order');
    }
    _log('live_first', on: press == EventLiveFirstPress.turnedOn);
  }

  Future<void> _pressAlerts(GroupBroadcast event, {required bool on}) async {
    if (_alertsBusy) return;
    _alertsBusy = true;
    _log('alerts', on: !on);
    try {
      await toggleEventAlerts(context, ref, event, on: on);
    } finally {
      _alertsBusy = false;
    }
  }

  /// Always there: faint until it is known whether the event has a stream, so
  /// the bar never grows under a thumb on its way to it.
  EventBarAction _stream() {
    final holdsHits = _listHoldsSearchHits(ref.watch);
    final scope = ref.watch(gamesTourScrollScopeProvider);
    final current = ref.watch(tournamentStreamActionProvider(scope));
    final action = holdsHits
        ? (_streamAction ?? current)
        : (_streamAction = current);
    if (action == null) {
      return EventBarAction(
        id: 'stream',
        label: 'Watch stream',
        glyph: (color, size) =>
            Icon(Icons.videocam_outlined, color: color, size: size + 4),
        onTap: null,
      );
    }
    final on = action == TournamentStreamAction.add
        ? null
        : action == TournamentStreamAction.hide;
    return EventBarAction(
      id: 'stream',
      label: switch (action) {
        TournamentStreamAction.watch => 'Watch stream',
        TournamentStreamAction.hide => 'Hide stream',
        TournamentStreamAction.add => 'Add stream',
      },
      on: on,
      haptic: HapticFeedbackService.selection,
      // Lit while it plays, so the camera is whole: a crossed-out one on a
      // blue ground reads as off.
      glyph: (color, size) => Icon(
        switch (action) {
          TournamentStreamAction.watch => Icons.videocam_outlined,
          TournamentStreamAction.hide => Icons.videocam_rounded,
          TournamentStreamAction.add => Icons.video_call_outlined,
        },
        color: color,
        size: size + 4,
      ),
      onTap: () {
        final stream = ref.read(tournamentStreamProvider(scope).notifier);
        _log('${action.name}_stream');
        switch (action) {
          case TournamentStreamAction.watch:
            widget.onStreamOn();
            stream.open();
          case TournamentStreamAction.hide:
            stream.close();
          case TournamentStreamAction.add:
            final round = ref
                .read(tournamentStreamScopeProvider)
                ?.rounds
                .firstOrNull;
            if (round == null) return;
            unawaited(addTournamentStream(context, ref, round));
        }
      },
    );
  }

  EventBarAction _noSpoilers() {
    final on = ref.watch(eventGamesNoSpoilersProvider);
    return EventBarAction(
      id: 'no_spoilers',
      label: on ? 'Show results' : 'No Spoilers: hide results',
      on: on,
      haptic: HapticFeedbackService.toggle,
      glyph: (color, size) => Icon(
        on ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        color: color,
        size: size + 1,
      ),
      onTap: () {
        final hidden = toggleEventGamesNoSpoilers(ref.read);
        showAppSnack(context, hidden ? 'Results hidden' : 'Results shown');
        _log('no_spoilers', on: hidden);
      },
    );
  }

  EventBarAction? _share() {
    final about = ref.watch(
      tourDetailScreenProvider.select(
        (detail) => detail.valueOrNull?.aboutTourModel,
      ),
    );
    if (about == null || eventPageLink(about) == null) return null;
    return EventBarAction(
      id: 'share',
      label: 'Share event',
      glyph: (color, size) =>
          Icon(Icons.ios_share_rounded, color: color, size: size - 1),
      onTapFrom: (mark) {
        shareEventPage(mark, about);
        _log('share');
      },
    );
  }

  EventBarAction _shareStandings() => EventBarAction(
    id: 'share',
    label: 'Share standings',
    glyph: (color, size) =>
        Icon(Icons.ios_share_rounded, color: color, size: size - 1),
    onTapFrom: (mark) {
      _log('share');
      unawaited(shareTournamentStandings(context, ref, button: mark));
    },
  );

  EventBarAction? _botvinnik() {
    if (!ref.watch(botvinnikTabAvailableProvider)) return null;
    return EventBarAction(
      id: 'botvinnik',
      label: BotvinnikChatButton.label,
      badgeCount: ref.watch(inboxUnreadCountProvider),
      glyph: (color, size) => SvgWidget(
        SvgAsset.botvinnikNavIcon,
        height: size + 2,
        width: size + 2,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      ),
      onTap: () {
        _log('botvinnik');
        ChatScreen.show(context, screenContext: widget.chatContext);
      },
    );
  }
}
