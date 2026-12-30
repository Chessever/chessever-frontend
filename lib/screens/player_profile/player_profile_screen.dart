import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/repository/supabase/game/games.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/player_backfill_provider.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';

import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/prep_actions.dart'
    show prepProfileOverflowMenu, prepStarMenuAction;
import 'package:chessever2/screens/my_prep/prep_sources_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/repository/supabase/player_trophies/player_trophies_provider.dart';
import 'package:chessever2/screens/player_profile/tabs/player_about_tab.dart';
import 'package:chessever2/screens/player_profile/widgets/trophy_shelf/trophy_lottie.dart';
import 'package:chessever2/screens/player_profile/utils/player_profile_share_utils.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_share_image_card.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart'
    show prepDetachSource;
import 'package:chessever2/screens/player_profile/widgets/save_to_library_sheet.dart';
import 'package:chessever2/screens/player_profile/tabs/player_biography_tab.dart';
import 'package:chessever2/screens/player_profile/tabs/player_events_tab.dart';
import 'package:chessever2/screens/player_profile/tabs/player_games_tab.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart';
import 'package:chessever2/screens/my_space/widgets/pixel_flame.dart';
import 'package:chessever2/config/feature_flags.dart';
import 'package:chessever2/screens/streaks/models/streak_models.dart';
import 'package:chessever2/screens/streaks/providers/streak_providers.dart';
import 'package:chessever2/screens/streaks/streak_player_screen.dart';
import 'package:chessever2/screens/streaks/widgets/wall_common.dart'
    show wallStreakDraft;
import 'package:chessever2/services/fide_photo_service.dart';
import 'package:chessever2/repository/gamebase/player_biography.dart';
import 'package:chessever2/repository/gamebase/memorial_player.dart';
import 'package:chessever2/repository/gamebase/memorial_tree_scope.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/share_card.dart';
import 'package:chessever2/utils/share_poster.dart';
import 'package:chessever2/utils/number_format_utils.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';

import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/utils/favorite_constants.dart';
import 'package:chessever2/utils/favorite_limit_guard.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/player_name_share_target.dart';
import 'package:chessever2/widgets/screenshot_share_nudge.dart';
import 'package:chessever2/widgets/scroll_to_top_bus.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:chessever2/widgets/page_back_float.dart';
import 'package:chessever2/widgets/scroll_chrome.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:chessever2/screens/gamebase/gamebase_explorer_screen.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever2/screens/favorites/widgets/games_list_refetch_line.dart';
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/widgets/home_top_bar.dart'
    show HomeTopBarMetrics, PageTitle;
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/widgets/quick_list_toggles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Enum for player profile screen tabs. [about] is the page with the ratings,
/// accounts and statistics; [biography] is the life story. Links and shortcuts
/// store these names.
enum PlayerProfileTab { about, games, events, biography }

/// Tab names for display. Beside a biography, which is the About page, the
/// statistics take the name chessever.com gives them.
String playerProfileTabName(
  PlayerProfileTab tab, {
  required bool hasBiography,
}) => switch (tab) {
  PlayerProfileTab.about => hasBiography ? 'Overview' : 'About',
  PlayerProfileTab.games => 'Games',
  PlayerProfileTab.events => 'Events',
  PlayerProfileTab.biography => 'About',
};

/// A Memorial profile opens on the life story. A current player's comes last,
/// so nothing moves when it arrives.
@visibleForTesting
List<PlayerProfileTab> playerProfileTabsFor({
  bool hasBiography = false,
  bool isMemorial = false,
}) => [
  if (isMemorial) PlayerProfileTab.biography,
  PlayerProfileTab.about,
  PlayerProfileTab.games,
  PlayerProfileTab.events,
  if (hasBiography && !isMemorial) PlayerProfileTab.biography,
];

/// The tab a profile opens on. "About" in a link or shortcut means the first
/// page, and so does a life story another profile was left on: a current
/// player's is not there yet when the profile opens.
@visibleForTesting
PlayerProfileTab playerProfileOpeningTab(
  PlayerProfileTab requested, {
  required bool isMemorial,
}) => switch (requested) {
  PlayerProfileTab.about || PlayerProfileTab.biography =>
    isMemorial ? PlayerProfileTab.biography : PlayerProfileTab.about,
  PlayerProfileTab.games || PlayerProfileTab.events => requested,
};

/// Provider for selected tab
final selectedPlayerProfileTabProvider =
    StateProvider.autoDispose<PlayerProfileTab>(
      (ref) => PlayerProfileTab.about,
    );

/// The games filters a shared profile link carries; null leaves that one off.
typedef PlayerGamesLinkFilters = ({
  GameTimeControlFilter? timeControl,
  PlayerResultFilter? result,
  GameColorFilter? color,
  String? eco,
});

/// Player profile screen showing detailed player information
/// with three tabs: About, Games, and Events. A current player with a
/// published biography has four: Overview, Games, Events, and About. A
/// Memorial player has About, Overview, Games, and Events.
class PlayerProfileScreen extends ConsumerStatefulWidget {
  const PlayerProfileScreen({
    super.key,
    this.fideId,
    required this.playerName,
    this.title,
    this.federation,
    this.rating,
    this.gamebasePlayerId,
    this.memorialSourceIdentity,
    this.memorialRouteId,
    this.initialTab,
    this.initialGamesFilters,
    this.initialGamePool,
    this.onlinePrepProfileId,
    this.openPrepTreeInitially = false,
  });

  /// FIDE ID - can be null for players without official FIDE registration
  final int? fideId;
  final String playerName;
  final String? title;
  final String? federation;
  final int? rating;
  final String? gamebasePlayerId;
  final String? memorialSourceIdentity;
  final String? memorialRouteId;

  /// Tab to open on (a My Space "Games" shortcut). Wins over the tab another
  /// mounted profile left in [selectedPlayerProfileTabProvider]. When null the
  /// screen keeps that shared tab, as before.
  final PlayerProfileTab? initialTab;

  /// A shared link's filters for the Games tab, set once on opening behind
  /// the same Premium check as choosing them by hand. Only read when
  /// [initialTab] is Games.
  final PlayerGamesLinkFilters? initialGamesFilters;

  /// Explicit shortcuts may carry a pool; normal entries open the database.
  final String? initialGamePool;

  /// The exact saved workspace for an account without a verified FIDE ID.
  final String? onlinePrepProfileId;
  final bool openPrepTreeInitially;

  /// Create from SearchPlayer model
  factory PlayerProfileScreen.fromSearchPlayer(SearchPlayer player) {
    return PlayerProfileScreen(
      fideId: player.fideId,
      playerName: player.name,
      title: player.title,
      federation: player.fed,
      rating: player.rating,
      gamebasePlayerId: player.gamebasePlayerId,
      memorialSourceIdentity: player.memorialSourceIdentity,
      memorialRouteId: player.memorialRouteId,
    );
  }

  @override
  ConsumerState<PlayerProfileScreen> createState() =>
      _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends ConsumerState<PlayerProfileScreen>
    with TickerProviderStateMixin {
  late PageController _pageController;
  late AnimationController _favoriteAnimationController;
  late Animation<double> _favoriteScaleAnimation;
  final ScrollToTopBus _scrollToTopBus = ScrollToTopBus();
  late String? _selectedPoolId = widget.initialGamePool;
  bool get _usingPrepPool => _accountOnly || _selectedPoolId != null;
  PrepFilter _prepFilter = const PrepFilter();
  final _prepGamesController = PrepGamesController();

  /// What a downloaded source's Games list is narrowed to, as typed in the
  /// search header: '' the moment the search closes.
  final ValueNotifier<String> _prepQuery = ValueNotifier('');

  void _selectPool(PlayerPrepPool? pool) {
    if (pool?.id == _selectedPoolId) return;
    if (_search.isSearching) _search.close();
    _prepQuery.value = '';
    setState(() {
      _selectedPoolId = pool?.id;
      _prepFilter = const PrepFilter();
    });
  }

  /// My Games: a hold on one of the reader's own accounts detaches it, as
  /// Manage sources does ([prepDetachSource]); a list showing that account
  /// goes back to All.
  Future<void> _detachSource(PlayerPrepPool pool) async {
    final profile = pool.profile;
    final account = pool.account;
    if (profile == null || account == null) return;
    final removed = await prepDetachSource(context, ref, profile, account);
    if (!removed || !mounted) return;
    if (_selectedPoolId == pool.id) _selectPool(null);
  }

  /// The header (name row, tabs and the tab's actions) and the floating
  /// search scroll away with the list and come back as it scrolls up
  /// (X-style).
  late final ScrollChromeController _chrome = ScrollChromeController(
    vsync: this,
  );

  /// The Games tab's search (Trello #1420): the field in the name row's
  /// place, the tabs, the Games actions, the list and its toolbar untouched
  /// under it, narrowed as the reader types. Opened from the floating
  /// search; the host owns the morph, back, focus and the query's life.
  final SearchModeController _search = SearchModeController();

  /// The rotating second word of the search hint ("Search event").
  static const List<String> _searchHintWords = ['event', 'opponent', 'opening'];

  /// Under the name row, above the tabs (and under the search row, which is
  /// padded to it).
  double get _tabsGap => 8.h;

  /// Set while the field closes for a tab change: the words stay with the
  /// list (as they did in 38.17), so the close does not clear them.
  bool _keepingQuery = false;

  /// Hands a settled query to the Games list (TWIC asks the server).
  void _applySearchQuery(String query) => ref
      .read(playerProfileGamesKeyProvider(_gamesKey).notifier)
      .setSearchQuery(query);

  /// The host's query, except the '' of a close that keeps the words.
  void _onSearchQuery(String query) {
    // A downloaded source's list narrows on the phone ([_prepQuery]).
    if (_usingPrepPool) return;
    if (_keepingQuery && query.isEmpty) return;
    _applySearchQuery(query);
  }

  /// The search follows the tab, its words follow the list (38.17): leaving
  /// Games puts the field away and keeps what it searched, so About's
  /// filtered stats still read it and Save to Library still offers the
  /// searched games; back on Games the field comes back with those words,
  /// the keyboard left down. Only this profile's own tab changes count: a
  /// profile route pushed from the hits writes the shared tab too.
  void _searchFollowTab(PlayerProfileTab tab) {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    if (_usingPrepPool) {
      // A downloaded source's search is its Games list's alone.
      if (tab != PlayerProfileTab.games && _search.isSearching) {
        _search.close();
      }
      return;
    }
    if (tab != PlayerProfileTab.games) {
      if (!_search.isSearching) return;
      // What the field holds now, even inside the pause.
      final words = _search.query;
      if (words.isNotEmpty) _applySearchQuery(words);
      _keepingQuery = true;
      try {
        _search.close();
      } finally {
        _keepingQuery = false;
      }
      return;
    }
    if (_search.isSearching) return;
    final kept = ref.read(playerProfileGamesKeyProvider(_gamesKey)).searchQuery;
    if (kept.trim().isEmpty) return;
    _search.open(focus: false);
    _search.text.value = TextEditingValue(
      text: kept,
      selection: TextSelection.collapsed(offset: kept.length),
    );
  }

  /// The Games tab's list, as the tab itself keys it.
  PlayerProfileKey get _gamesKey => PlayerProfileKey(
    fideId: widget.fideId,
    playerName: widget.playerName,
    source: _source,
    gamebasePlayerId: _currentGamebasePlayerId,
    memorialSourceIdentity: widget.memorialSourceIdentity,
  );

  /// Games/events are now sourced exclusively from TWIC. The old
  /// ChessEver/TWIC source selector was removed after the two databases were
  /// merged backend-side, so TWIC is the single source of truth.
  static const _source = PlayerProfileDataSource.twic;
  String? _currentGamebasePlayerId;
  int? _gamesTabCueCount;

  /// Route-local active tab so stacked profiles never desync each other's
  /// tab switcher and PageController.
  late PlayerProfileTab _selectedTab;

  PlayerProfileTab get _currentTab => _selectedTab;

  bool get _isMemorial =>
      widget.memorialSourceIdentity?.trim().isNotEmpty == true;

  /// The FIDE id the live-streak line reads, or null for memorial and id-less
  /// profiles, which are never on a wall, and while streaks are hidden.
  int? get _streakFideId {
    if (!FeatureFlags.streaks) return null;
    final id = widget.fideId;
    return id != null && id > 0 && !_isMemorial ? id : null;
  }

  /// Which slot the live-streak line takes, decided once in [initState] so a
  /// wall that lands after first paint never pushes the tab bar down.
  /// True: the wall was already in memory with this player on it, so the line
  /// sits under the name from the very first frame. False: the wall was still
  /// loading (or the player was not on it), so a line that turns up later
  /// opens beneath the tab switcher, among the header extras. Null: no FIDE
  /// identity, no line.
  bool? _streakLineAboveTabs;

  bool get _accountOnly => widget.onlinePrepProfileId != null;
  bool _openedInitialPrepTree = false;
  bool _promptingPrepGames = false;

  List<PlayerProfileTab> get _availableTabs => _accountOnly
      ? const [PlayerProfileTab.about, PlayerProfileTab.games]
      : playerProfileTabsFor(
          hasBiography: _biography != null,
          isMemorial: _isMemorial,
        );

  /// A current player's published life story, once read. The app carries the
  /// Memorial ones.
  PlayerBiography? _biography;

  /// False while the biography request is still in flight, so the trophy shelf
  /// is not placed on the About tab before we know whether it belongs on the
  /// biography tab.
  bool _biographyResolved = true;

  int _tabIndex(PlayerProfileTab tab) {
    final index = _availableTabs.indexOf(tab);
    return index < 0 ? 0 : index;
  }

  @override
  void initState() {
    super.initState();
    _currentGamebasePlayerId = _normalizePlayerId(widget.gamebasePlayerId);
    _prepGamesController.selection.addListener(_onPrepSelection);
    // Before anything paints: the line may only sit above the tabs when it
    // can be there on the first frame. Reading also warms the wall.
    final streakFideId = _streakFideId;
    if (streakFideId != null) {
      _streakLineAboveTabs = ref
          .read(playerLiveStreaksProvider(streakFideId))
          .isNotEmpty;
    }
    final initialFideId = widget.fideId;
    if (initialFideId != null &&
        initialFideId > 0 &&
        !_accountOnly &&
        !_isMemorial) {
      final initialBiography = ref.read(playerBiographyProvider(initialFideId));
      _biography = initialBiography.valueOrNull;
      _biographyResolved = !initialBiography.isLoading;
    }
    final storedTab = _accountOnly
        ? PlayerProfileTab.about
        : ref.read(selectedPlayerProfileTabProvider);
    final requestedTab = playerProfileOpeningTab(
      widget.initialTab ?? storedTab,
      isMemorial: _isMemorial,
    );
    final askForInitialGames =
        _accountOnly &&
        requestedTab == PlayerProfileTab.games &&
        !hasPrepAccess(ref);
    if (askForInitialGames) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_handleTabSelection(1));
      });
    }
    final initialTab =
        !askForInitialGames && _availableTabs.contains(requestedTab)
        ? requestedTab
        : PlayerProfileTab.about;
    _selectedTab = initialTab;
    if (!_accountOnly && initialTab != storedTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(selectedPlayerProfileTabProvider.notifier).state =
            _selectedTab;
      });
    }
    _pageController = PageController(
      initialPage: _availableTabs.indexOf(initialTab),
    );
    final linked = widget.initialGamesFilters;
    if (linked != null && initialTab == PlayerProfileTab.games) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Every filter is named: the list may be shared with another open
        // profile of this player, and the link's list is exactly its own.
        unawaited(
          _openGames(
            timeControl: linked.timeControl ?? GameTimeControlFilter.all,
            color: linked.color ?? GameColorFilter.all,
            eco: linked.eco == null
                ? GameEcoFilter.all
                : GameEcoFilter.forCode(linked.eco!),
            playerResultFilter: linked.result ?? PlayerResultFilter.all,
            searchQuery: '',
            fromLink: true,
          ),
        );
      });
    }
    // The list may already be searched (another route of the same player
    // shares it): on Games the field comes up with those words.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Telemetry.log(TelemetryEvents.playerProfileViewed, {
          'initial_tab': initialTab.name,
          'profile_kind': _accountOnly
              ? 'account'
              : _isMemorial
              ? 'memorial'
              : (widget.fideId ?? 0) > 0
              ? 'fide'
              : 'other',
        });
      }
      if (mounted) _searchFollowTab(_currentTab);
    });

    _favoriteAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _favoriteScaleAnimation = Tween<double>(begin: 1.0, end: 1.3).animate(
      CurvedAnimation(
        parent: _favoriteAnimationController,
        curve: Curves.easeInOut,
      ),
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    _favoriteAnimationController.dispose();
    _scrollToTopBus.dispose();
    _search.dispose();
    _chrome.dispose();
    _prepGamesController.selection.removeListener(_onPrepSelection);
    _prepGamesController.dispose();
    _prepQuery.dispose();
    super.dispose();
  }

  void _onPrepSelection() {
    if (mounted &&
        _accountOnly &&
        _prepGamesController.selection.value != null) {
      _chrome.show();
    }
  }

  String? _normalizePlayerId(String? raw) {
    final id = raw?.trim();
    return (id == null || id.isEmpty) ? null : id;
  }

  Future<void> _handleTabSelection(int index) async {
    if (index < 0 || index >= _availableTabs.length) return;
    HapticFeedbackService.buttonPress();
    final nextTab = _availableTabs[index];
    final currentTab = _currentTab;
    if (nextTab == currentTab) {
      _scrollToTopBus.request();
      // A downloaded source's list keeps no up arrow of its own.
      if (nextTab == PlayerProfileTab.games) _prepGamesController.scrollToTop();
      return;
    }
    if (_accountOnly &&
        nextTab == PlayerProfileTab.games &&
        !hasPrepAccess(ref)) {
      if (_promptingPrepGames) return;
      _promptingPrepGames = true;
      try {
        if (!await ensurePrepAccess(context, feature: 'prep_games') ||
            !mounted) {
          return;
        }
      } finally {
        _promptingPrepGames = false;
      }
    }
    _tabTappedAt = DateTime.now();
    Telemetry.screenTab(context, 'player_${nextTab.name}', method: 'tap');
    _chrome.show();
    setState(() {
      _selectedTab = nextTab;
      if (nextTab == PlayerProfileTab.games && _gamesTabCueCount != null) {
        _gamesTabCueCount = null;
      }
    });
    if (!_accountOnly) {
      ref.read(selectedPlayerProfileTabProvider.notifier).state = nextTab;
    }
    _searchFollowTab(nextTab);
    _pageController.springTo(index, context: context);
  }

  DateTime? _tabTappedAt;

  void _handlePageChanged(int index) {
    if (index < 0 || index >= _availableTabs.length) return;
    final nextTab = _availableTabs[index];
    final currentTab = _currentTab;
    if (_availableTabs.indexOf(currentTab) != index ||
        _selectedTab != nextTab) {
      // A tap springs the pager through the pages between: not a swipe.
      final tappedAt = _tabTappedAt;
      if (tappedAt == null ||
          DateTime.now().difference(tappedAt) >
              const Duration(milliseconds: 900)) {
        Telemetry.screenTab(context, 'player_${nextTab.name}', method: 'swipe');
      }
      _chrome.show();
      setState(() {
        _selectedTab = nextTab;
        if (nextTab == PlayerProfileTab.games && _gamesTabCueCount != null) {
          _gamesTabCueCount = null;
        }
      });
      if (!_accountOnly) {
        ref.read(selectedPlayerProfileTabProvider.notifier).state = nextTab;
      }
      _searchFollowTab(nextTab);
    } else if (nextTab == PlayerProfileTab.games && _gamesTabCueCount != null) {
      setState(() => _gamesTabCueCount = null);
    }
  }

  /// Update filters in a combinable way.
  ///
  /// Filter logic:
  /// - Single filter is free for all users
  /// - Chaining 2+ filters requires premium subscription
  /// - If a filter property is provided (even if 'all'), it updates that property
  /// - Other filter properties are preserved
  Future<void> _openGames({
    GameTimeControlFilter? timeControl,
    GameColorFilter? color,
    GameEcoFilter? eco,
    GameOnlineFilter? online,
    PlayerResultFilter? playerResultFilter,
    String? searchQuery,
    int? gamesTabCueCount,
    bool fromLink = false,
  }) async {
    final allowed = await requireFullAuthGuard(context);
    if (!allowed) return;

    if (!fromLink) HapticFeedbackService.buttonPress();
    final playerKey = PlayerProfileKey(
      fideId: widget.fideId,
      playerName: widget.playerName,
      source: _source,
      gamebasePlayerId: _currentGamebasePlayerId,
      memorialSourceIdentity: widget.memorialSourceIdentity,
    );
    final currentState = ref.read(playerProfileGamesKeyProvider(playerKey));
    final notifier = ref.read(
      playerProfileGamesKeyProvider(playerKey).notifier,
    );

    // Compute what the resulting filter state would be after this merge
    final newFilter = currentState.filter.copyWith(
      timeControl: timeControl,
      color: color,
      eco: eco,
      online: online,
    );
    final newPlayerResult =
        playerResultFilter ?? currentState.playerResultFilter;
    final newSearchQuery = searchQuery ?? currentState.searchQuery;
    final newActiveCount =
        newFilter.activeFilterCount +
        (newPlayerResult != PlayerResultFilter.all ? 1 : 0) +
        (newSearchQuery.isNotEmpty ? 1 : 0);

    // Paywall: allow 1 filter free, require premium for chaining (2+)
    if (newActiveCount > 1) {
      final isPremium = ref.read(featureAccessStateProvider).isSubscribed;
      if (!isPremium) {
        if (!mounted) return;
        final subscribed = await requirePremiumGuard(context, ref);
        if (!subscribed || !mounted) return;
      }
    }

    if (gamesTabCueCount != null || eco == GameEcoFilter.all) {
      if (!mounted) return;
      setState(() {
        _gamesTabCueCount = gamesTabCueCount != null && gamesTabCueCount > 0
            ? gamesTabCueCount
            : null;
      });
    }

    // Apply the filter
    Telemetry.log(TelemetryEvents.listFilterChanged, {
      'list': 'player_games',
      'filter_key': timeControl != null
          ? 'time_control'
          : color != null
          ? 'color'
          : eco != null
          ? 'opening'
          : online != null
          ? 'online'
          : playerResultFilter != null
          ? 'result'
          : searchQuery != null
          ? 'search'
          : 'filters',
      'active_filters_count': newActiveCount,
      'from_stats': gamesTabCueCount != null,
    });
    notifier.mergeFilter(
      timeControl: timeControl,
      color: color,
      eco: eco,
      online: online,
      playerResultFilter: playerResultFilter,
      searchQuery: searchQuery,
    );
  }

  /// Resolve the gamebase player UUID from constructor or TWIC summary.
  String? _resolveGamebasePlayerId() {
    if (_isMemorial) return null;
    if (_currentGamebasePlayerId != null) return _currentGamebasePlayerId;
    final twicLookupKey = PlayerProfileKey(
      fideId: widget.fideId,
      playerName: widget.playerName,
      source: PlayerProfileDataSource.twic,
      gamebasePlayerId: _currentGamebasePlayerId,
      memorialSourceIdentity: widget.memorialSourceIdentity,
    );
    return ref.read(twicPlayerIdProvider(twicLookupKey)).valueOrNull ??
        ref
            .read(twicProfileSummaryProvider(twicLookupKey))
            .valueOrNull
            ?.gamebasePlayerId;
  }

  PlayerGender _mapSexToGender(String? sex) {
    final normalized = sex?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return PlayerGender.male;
    if (normalized == 'f' || normalized.startsWith('female')) {
      return PlayerGender.female;
    }
    return PlayerGender.male;
  }

  GamebasePlayer _buildExplorerFallbackPlayer(String id) {
    final cached = memorialSourceIdentityFromTreeScope(id) == null
        ? ref.read(playerByIdProvider(id)).valueOrNull
        : null;
    if (cached != null) return cached;

    final activePlayerKey = PlayerProfileKey(
      fideId: widget.fideId,
      playerName: widget.playerName,
      source: _source,
      gamebasePlayerId: _currentGamebasePlayerId,
      memorialSourceIdentity: widget.memorialSourceIdentity,
    );
    final activeProfile = ref
        .read(playerProfileDataKeyProvider(activePlayerKey))
        .valueOrNull;
    final fallbackChessPlayer = _isMemorial
        ? null
        : ref.read(chessPlayerByFideIdProvider(widget.fideId)).valueOrNull;

    final name = (activeProfile?.name.trim().isNotEmpty ?? false)
        ? activeProfile!.name.trim()
        : ((fallbackChessPlayer?.name.trim().isNotEmpty ?? false)
              ? fallbackChessPlayer!.name.trim()
              : widget.playerName);

    final fed = (activeProfile?.federation?.trim().isNotEmpty ?? false)
        ? activeProfile!.federation!.trim()
        : ((widget.federation?.trim().isNotEmpty ?? false)
              ? widget.federation!.trim()
              : (fallbackChessPlayer?.country?.trim() ?? ''));

    final fideId = (activeProfile?.fideId ?? 0) > 0
        ? activeProfile!.fideId.toString()
        : (widget.fideId?.toString() ?? '');

    final title = (activeProfile?.title?.trim().isNotEmpty ?? false)
        ? activeProfile!.title?.trim()
        : ((widget.title?.trim().isNotEmpty ?? false)
              ? widget.title?.trim()
              : fallbackChessPlayer?.title?.trim());

    return GamebasePlayer(
      id: id,
      fideId: fideId,
      name: name,
      gender: _mapSexToGender(activeProfile?.sex),
      fed: fed,
      title: title,
      ratingClassical: activeProfile?.classicalRating ?? widget.rating,
      ratingRapid: activeProfile?.rapidRating,
      ratingBlitz: activeProfile?.blitzRating,
    );
  }

  Future<void> _openExplorer({
    BuildContext? from,
    GamebasePlayerColor? color,
    TimeControl? timeControl,
  }) async {
    final routeContext = from ?? context;
    final hasPremium = await requirePremiumGuard(routeContext, ref);
    if (!hasPremium || !mounted || !routeContext.mounted) return;

    HapticFeedbackService.buttonPress();
    final memorialIdentity = widget.memorialSourceIdentity?.trim();
    final uuid = _resolveGamebasePlayerId();
    final explorerScope =
        uuid ??
        (memorialIdentity != null && memorialIdentity.isNotEmpty
            ? memorialTreeScopeKey(memorialIdentity)
            : null);
    if (explorerScope == null) return;

    final initialPlayer = _buildExplorerFallbackPlayer(explorerScope);
    if (!mounted) return;

    // Build Tree owns its filters independently of the Games tab.
    final explorerFilters = GamebaseFilters(
      playerColor: color,
      timeControls: timeControl == null ? const [] : [timeControl],
    );

    Navigator.of(routeContext).push(
      MaterialPageRoute(
        builder: (_) => GamebaseExplorerScreen.scoped(
          initialPlayer: initialPlayer,
          initialFilters: explorerFilters,
        ),
      ),
    );

    // Warm/update cache in background without blocking navigation.
    if (uuid != null) {
      unawaited(ref.read(playerByIdProvider(uuid).future));
    }
  }

  Future<void> _toggleFavorite() async {
    final allowed = await requireFullAuthGuard(context);
    if (!allowed || !mounted) return;

    // Check if adding (not removing) and enforce limit
    final fideIdStr = widget.fideId?.toString();
    final currentlyFavorited = ref
        .read(favoritePlayersProviderNew)
        .maybeWhen(
          data: (players) => players.any(
            (player) => favoritePlayerMatchesIdentity(
              player,
              fideId: fideIdStr,
              playerName: widget.playerName,
              memorialSourceIdentity: widget.memorialSourceIdentity,
            ),
          ),
          orElse: () => false,
        );
    if (!currentlyFavorited) {
      if (!mounted) return;
      final canAdd = await canAddMoreFavorites(context, ref);
      if (!canAdd || !mounted) return;
    }

    HapticFeedbackService.buttonPress();

    try {
      final isNowFavorite = await ref
          .read(favoritePlayersProviderNew.notifier)
          .toggleFavorite(
            starFlow: playerStarNotificationFlow(context),
            analyticsSource: 'player_profile',
            fideId: widget.fideId?.toString(),
            playerName: widget.playerName,
            countryCode: widget.federation,
            rating: widget.rating,
            title: widget.title,
            gamebasePlayerId: widget.gamebasePlayerId,
            memorialSourceIdentity: widget.memorialSourceIdentity,
            memorialRouteId: widget.memorialRouteId,
          );
      if (isNowFavorite && mounted) {
        _favoriteAnimationController.forward().then(
          (_) => _favoriteAnimationController.reverse(),
        );
      }
    } on FavoriteLimitExceededException {
      if (mounted) {
        await showPremiumPaywallSheet(
          context: context,
          allowRewarded: false,
          trigger: PaywallTrigger.favorites,
        );
      }
    } catch (e) {
      debugPrint('Error toggling favorite: $e');
      if (mounted) {
        showAppSnack(
          context,
          'Failed to update favorite. Please try again.',
          tone: AppSnackTone.danger,
        );
      }
    }
  }

  Future<void> _shareProfile({
    required String effectiveName,
    required String? effectiveTitle,
    required String? effectiveFederation,
  }) async {
    HapticFeedbackService.buttonPress();

    final playerKey = PlayerProfileKey(
      fideId: widget.fideId,
      playerName: widget.playerName,
      source: _source,
      gamebasePlayerId: _currentGamebasePlayerId,
      memorialSourceIdentity: widget.memorialSourceIdentity,
    );

    try {
      final activeProfile = await ref.read(
        playerProfileDataKeyProvider(playerKey).future,
      );
      final memorialIdentity = widget.memorialSourceIdentity?.trim();
      final memorialOverview = memorialIdentity?.isNotEmpty == true
          ? await ref.read(
              memorialPlayerOverviewProvider(memorialIdentity!).future,
            )
          : null;
      final shareName = activeProfile?.name.trim().isNotEmpty == true
          ? activeProfile!.name
          : effectiveName;
      final displayShareName = formatPlayerDisplayName(shareName);
      final shareTitle = activeProfile?.title ?? effectiveTitle;
      final shareFederation =
          activeProfile?.federation ?? effectiveFederation ?? '';
      final shareFideId = (activeProfile?.fideId ?? 0) > 0
          ? activeProfile!.fideId
          : widget.fideId;

      PlayerAnalytics? analytics;
      try {
        analytics = await ref.read(
          twicPlayerStatsProvider(
            TwicPlayerStatsRequest(
              playerKey: playerKey,
              scope: TwicStatsScope.allGames,
            ),
          ).future,
        );
      } catch (_) {}
      if (analytics == null) {
        final allGames = await ref.read(
          playerGamesDataKeyProvider(playerKey).future,
        );
        analytics = PlayerAnalytics.fromGames(allGames, shareFideId, shareName);
      }

      final standardRating = activeProfile?.classicalRating ?? widget.rating;
      final memorialPhotoUrl = memorialPlayerPhotoUrl(
        playerName: shareName,
        sourceIdentity: memorialIdentity,
      );
      final photoFuture = memorialIdentity?.isNotEmpty == true
          ? Future<String?>.value(memorialPhotoUrl)
          : FidePhotoService.getPhotoUrlOrNull(shareFideId?.toString());
      final birthYear = memorialOverview?.player.birthDate?.split('-').first;
      final deathYear = memorialOverview?.player.deathDate?.split('-').first;
      final lifespan =
          birthYear?.isNotEmpty == true && deathYear?.isNotEmpty == true
          ? '$birthYear - $deathYear'
          : null;
      if (!mounted) return;
      final logicalWidth = math.min(MediaQuery.of(context).size.width, 430.0);

      final photo = await loadSharePhoto(context, photoFuture);
      if (!mounted) return;

      final imageBytes = await captureCardPng(
        context,
        width: logicalWidth,
        pixelRatio: 3.0,
        child: PlayerProfileShareImageCard(
          width: logicalWidth,
          // As the source writes it: the comma tells the poster which name is
          // the family name, so "Ding, Liren" stays "Ding Liren".
          playerName: shareName,
          title: shareTitle,
          countryCode: shareFederation,
          photo: photo,
          standardRating: standardRating,
          rapidRating: activeProfile?.rapidRating,
          blitzRating: activeProfile?.blitzRating,
          analytics: analytics,
          // The immutable identity is authoritative. Rich local biography
          // data is optional and must not make a Memorial share card silently
          // fall back to the live-player labels when that asset is missing.
          isMemorial: memorialIdentity?.isNotEmpty == true,
          lifespan: lifespan,
        ),
      );
      if (imageBytes == null) {
        throw StateError('Share card render produced no image');
      }
      if (!mounted) return;

      final tempDir = await getTemporaryDirectory();
      final file = io.File('${tempDir.path}/chessever_player_profile.png');
      await file.writeAsBytes(imageBytes);
      if (!mounted) return;

      final shareUrl = buildPlayerProfileShareUrl(
        shareFideId,
        playerName: displayShareName,
        memorialRouteId:
            widget.memorialRouteId ?? memorialOverview?.player.routeId,
      );
      await showShareImagePreview(
        context,
        imageBytes: imageBytes,
        onShareImage: () async {
          await shareFilesWithText(
            [XFile(file.path, mimeType: 'image/png')],
            text: shareUrl,
            subject: displayShareName,
            sharePositionOrigin: sharePreviewOrigin(),
            telemetryObject: 'player',
          );
        },
        onShareLink: shareUrl == null
            ? null
            : () async {
                final shared = await Share.share(
                  shareUrl,
                  subject: displayShareName,
                  sharePositionOrigin: sharePreviewOrigin(),
                );
                logContentShared(
                  object: 'player',
                  method: 'system_sheet',
                  contentKind: 'link',
                  status: shared.status,
                );
              },
      );
    } catch (error) {
      debugPrint('Failed to share player profile: $error');
      if (!mounted) return;
      showAppSnack(
        context,
        'Failed to share player profile',
        tone: AppSnackTone.danger,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    inAppMessageRoutes.identify(context, 'player');
    final selectedTab = _selectedTab;
    final activePlayerKey = PlayerProfileKey(
      fideId: widget.fideId,
      playerName: widget.playerName,
      source: _source,
      gamebasePlayerId: _currentGamebasePlayerId,
      memorialSourceIdentity: widget.memorialSourceIdentity,
    );
    final activeProfile = _accountOnly
        ? null
        : ref.watch(playerProfileDataKeyProvider(activePlayerKey)).valueOrNull;
    final fallbackChessPlayer = _isMemorial || _accountOnly
        ? null
        : ref.watch(chessPlayerByFideIdProvider(widget.fideId)).valueOrNull;
    final effectiveName = (activeProfile?.name.trim().isNotEmpty ?? false)
        ? activeProfile!.name
        : ((fallbackChessPlayer?.name.trim().isNotEmpty ?? false)
              ? fallbackChessPlayer!.name
              : widget.playerName);
    final effectiveTitle = (activeProfile?.title?.trim().isNotEmpty ?? false)
        ? activeProfile!.title
        : ((widget.title?.trim().isNotEmpty ?? false)
              ? widget.title
              : ((fallbackChessPlayer?.title?.trim().isNotEmpty ?? false)
                    ? fallbackChessPlayer!.title
                    : widget.title));
    final effectiveFederation =
        (activeProfile?.federation?.trim().isNotEmpty ?? false)
        ? activeProfile!.federation
        : ((widget.federation?.trim().isNotEmpty ?? false)
              ? widget.federation
              : ((fallbackChessPlayer?.country?.trim().isNotEmpty ?? false)
                    ? fallbackChessPlayer!.country
                    : widget.federation));
    final twicLookupKey = PlayerProfileKey(
      fideId: widget.fideId,
      playerName: widget.playerName,
      source: PlayerProfileDataSource.twic,
      gamebasePlayerId: _currentGamebasePlayerId,
      memorialSourceIdentity: widget.memorialSourceIdentity,
    );
    // TWIC summary feeds the games-tab total count and the study-opening row.
    final twicSummaryAsync = _accountOnly
        ? null
        : ref.watch(twicProfileSummaryProvider(twicLookupKey));
    final resolvedTreeId =
        _currentGamebasePlayerId ??
        (!_isMemorial && (widget.fideId ?? 0) > 0
            ? ref.watch(twicPlayerIdProvider(twicLookupKey)).valueOrNull
            : null) ??
        twicSummaryAsync?.valueOrNull?.gamebasePlayerId;
    final hasPlayerExplorer =
        resolvedTreeId != null ||
        widget.memorialSourceIdentity?.trim().isNotEmpty == true;

    // Select only this player's favorite membership so starring/favoriting
    // other players does not rebuild the whole profile route.
    final isFavorite = _accountOnly
        ? false
        : ref.watch(
            favoritePlayersProviderNew.select(
              (favoritesAsync) => favoritesAsync.maybeWhen(
                data: (players) {
                  final fideId = widget.fideId?.toString();
                  return players.any(
                    (player) => favoritePlayerMatchesIdentity(
                      player,
                      fideId: fideId,
                      playerName: widget.playerName,
                      memorialSourceIdentity: widget.memorialSourceIdentity,
                    ),
                  );
                },
                orElse: () => false,
              ),
            ),
          );

    final playerKey = PlayerProfileKey(
      fideId: widget.fideId,
      playerName: widget.playerName,
      source: _source,
      gamebasePlayerId: _currentGamebasePlayerId,
      memorialSourceIdentity: widget.memorialSourceIdentity,
    );
    final gamesMeta = _accountOnly
        ? (hasActiveFilters: false, isLoading: false, isEmpty: true)
        : ref.watch(
            playerProfileGamesKeyProvider(playerKey).select(
              (s) => (
                hasActiveFilters: s.hasActiveFilters,
                isLoading: s.isLoading,
                isEmpty: s.allGames.isEmpty,
              ),
            ),
          );
    final hasActiveFilter = gamesMeta.hasActiveFilters;

    final fideId = activePlayerKey.sourceFideId(activeProfile);
    final biographyAsync = fideId == null || _accountOnly || _isMemorial
        ? null
        : ref.watch(playerBiographyProvider(fideId));
    _biography = biographyAsync?.valueOrNull;
    _biographyResolved = biographyAsync == null || !biographyAsync.isLoading;
    if (fideId != null && fideId > 0 && biographyAsync != null) {
      // Read with the profile, so the shelf is there when its tab opens.
      ref.listen(
        playerTrophiesProvider(fideId),
        (_, next) => TrophyLottieCache.warm(next.valueOrNull),
      );
    }
    final onlinePrepId = widget.onlinePrepProfileId;
    final onlinePrep = onlinePrepId == null
        ? null
        : ref.watch(prepProfileProvider(onlinePrepId));
    final sources = onlinePrepId != null
        ? savedOnlinePrepSources(onlinePrep)
        : fideId != null
        ? ref.watch(playerUnifiedSourcesProvider(fideId))
        : null;
    final pools = sources == null
        ? const <PlayerPrepPool>[]
        : playerPrepPools(sources);
    final isMyGames = onlinePrep?.kind == PrepKind.mine;
    final pool =
        pools.where((p) => p.id == _selectedPoolId).firstOrNull ??
        (isMyGames ||
                (_accountOnly &&
                    pools.any((p) => p.account?.source == PrepSource.manual))
            ? pools.where((p) => p.combined).firstOrNull
            : null) ??
        (_accountOnly
            ? pools
                      .where((p) => p.account?.source == PrepSource.chesscom)
                      .firstOrNull ??
                  pools.firstOrNull
            : null);
    final databasePool = sources == null || fideId == null
        ? null
        : playerDatabaseDownloadPool(
            fideId: fideId,
            playerName: effectiveName,
            profile: sources.profile,
            gamebaseId: _resolveGamebasePlayerId(),
          );
    void manageSources(BuildContext from) {
      if (onlinePrepId != null) {
        unawaited(PrepSourcesScreen.open(from, onlinePrepId));
      } else if (fideId != null) {
        unawaited(
          managePlayerProfileSources(
            from,
            ref,
            fideId: fideId,
            playerName: effectiveName,
          ),
        );
      }
    }

    final hasSourcePicker =
        databasePool != null || (_accountOnly && pools.isNotEmpty);
    // Only My Games' sources are the reader's to remove: a player's profile
    // offers no hold.
    final onRemoveSource = isMyGames ? _detachSource : null;
    PlayerProfileSourcePicker buildSourcePicker() => PlayerProfileSourcePicker(
      pools: pools,
      selected: pool,
      onSelect: _selectPool,
      includeDatabase: !_accountOnly,
      addLabel: 'Manage sources',
      onAdd: () => manageSources(context),
      onRemoveSource: onRemoveSource,
    );
    // The About and Events tabs carry it inside their pages; the Games tab's
    // stays pinned over its list.
    final sourcePicker = hasSourcePicker ? buildSourcePicker() : null;
    final gamesSourceBar =
        hasSourcePicker && selectedTab == PlayerProfileTab.games
        ? buildSourcePicker()
        : null;
    final showTree =
        hasPlayerExplorer ||
        pools.any(
          (p) =>
              p.hasIndex || (_accountOnly && p.account?.source.online == true),
        );
    Future<void> openTree() async {
      if (_accountOnly &&
          (!await ensurePrepAccess(context, feature: 'build_tree') ||
              !context.mounted)) {
        return;
      }
      if (sources == null || (fideId == null && onlinePrepId == null)) {
        unawaited(_openExplorer());
        return;
      }
      unawaited(
        openPlayerProfileTrees(
          context,
          fideId: fideId,
          onlinePrepProfileId: onlinePrepId,
          playerName: effectiveName,
          gamebaseId: resolvedTreeId,
          databaseGameCount: twicSummaryAsync?.valueOrNull?.totalGames,
          onManage: manageSources,
          onDatabase: hasPlayerExplorer
              ? (from, color, timeControl) => _openExplorer(
                  from: from,
                  color: color,
                  timeControl: timeControl,
                )
              : null,
        ),
      );
    }

    if (widget.openPrepTreeInitially && showTree && !_openedInitialPrepTree) {
      _openedInitialPrepTree = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(openTree());
      });
    }
    // The whole list's first answer: the loading cards already say so, and
    // the line over them stood there as a lone dash.
    final firstGamesLoad =
        !_accountOnly &&
        gamesMeta.isLoading &&
        gamesMeta.isEmpty &&
        !gamesMeta.hasActiveFilters;
    final gamesLoading =
        !_accountOnly && pool == null && !firstGamesLoad && gamesMeta.isLoading;
    final streakFideId = _streakFideId;

    // The list cleared its search itself (No matching games, Clear Filters):
    // the field follows.
    if (!_accountOnly) {
      ref.listen<String>(
        playerProfileGamesKeyProvider(playerKey).select((s) => s.searchQuery),
        (_, next) {
          if (next.isEmpty &&
              _search.isSearching &&
              _search.text.text.isNotEmpty) {
            _search.text.clear();
          }
        },
      );
    }

    final Widget? gamesPinnedSourceBar = gamesSourceBar == null
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(
              ResponsiveHelper.adaptive(phone: 20.sp, tablet: 32.sp),
              8.h,
              ResponsiveHelper.adaptive(phone: 20.sp, tablet: 32.sp),
              6.h,
            ),
            child: Row(
              // The menu sits level with the strip.
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: gamesSourceBar),
                if (!_accountOnly && pool?.hasIndex == true)
                  SizedBox(
                    height: PrepSourceTabs.compactHeight(context),
                    child: OverflowBox(
                      maxHeight: double.infinity,
                      fit: OverflowBoxFit.deferToChild,
                      child: ValueListenableBuilder<int?>(
                        valueListenable: _prepGamesController.shownCount,
                        builder: (context, shown, child) => Visibility(
                          visible: (shown ?? 0) > 0,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
                          child: child!,
                        ),
                        child: CardMoreButton(
                          vertical: true,
                          color: context.colors.iconPrimary,
                          actions: (_) => prepGamesMenu(_prepGamesController),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
    final Widget? aboutActionRow = showTree
        ? _StudyOpeningPill(onTap: openTree)
        : null;
    final Widget? gamesActionRow = !_accountOnly && pool == null
        ? _buildGamesActionButtons(
            showStudyOpening: showTree,
            onStudyOpening: openTree,
            playerKey: activePlayerKey,
            hasActiveFilter: hasActiveFilter,
            knownTotalCount: twicSummaryAsync?.valueOrNull?.totalGames,
          )
        : (_accountOnly && showTree
              ? _buildStudyOpeningRow(onTap: openTree)
              : null);

    final scaffold = Scaffold(
      key: e2eKey(E2eIds.playerProfileRoot),
      backgroundColor: context.colors.background,
      // Games' search, in the thumb's reach where the search row above the
      // list used to be (Trello #1420). Filters, counted, sit on the list's
      // toolbar at its head and in the search header while searching, and
      // the filter line under the profile's header (back whenever this
      // button is) marks them anywhere in the list: so the button carries
      // no count of its own. Kept while searching: the host hides it and
      // flies the glass back into it as the search closes.
      floatingActionButton: SlidingFabs(
        controller: _chrome,
        // A downloaded source's list searches from it too: the list keeps
        // no search row of its own, and the button counts its filters.
        child:
            selectedTab == PlayerProfileTab.games &&
                (pool == null ||
                    (pool.hasIndex && ref.watch(premiumAccessProvider)))
            ? InkFabStack(
                children: [
                  SearchInkFab(
                    key: e2eKey(E2eIds.playerGamesSearchFab),
                    label: 'Search games',
                    badgeCount: pool == null ? 0 : _prepFilter.activeCount,
                  ),
                ],
              )
            : const SizedBox.shrink(),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: ResponsiveHelper.isTablet
                ? ResponsiveHelper.contentMaxWidth
                : double.infinity,
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Column(
                children: [
                  // The whole header folds up under the status bar as the list
                  // scrolls down and comes back as it scrolls up: name, tabs and
                  // the tab's actions together, so the list gains all of it.
                  CollapsingChrome(
                    controller: _chrome,
                    statusInset: MediaQuery.viewPaddingOf(context).top + 4.h,
                    // The filter line right under it marks the list at any
                    // depth, so it never goes under the clock.
                    foldsInset: pool != null || !hasActiveFilter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The name row and the Games search take turns here,
                        // the chevron holding its spot between them. Only that
                        // row: the tabs and the Games actions (Build Tree,
                        // Save to Library, "Filtered games" for a search) stay
                        // drawn and in reach under the field, as they did
                        // over the 38.17 search row (PM report 2026-11-22).
                        SearchModeHeaderSlot(
                          header: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ValueListenableBuilder(
                                valueListenable: _prepGamesController.selection,
                                builder: (context, selection, _) {
                                  if (_accountOnly &&
                                      selection != null &&
                                      selectedTab == PlayerProfileTab.games) {
                                    return Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal:
                                            SearchHeaderMetrics.leadingInset,
                                      ),
                                      child: _prepGamesController.selectionBar(
                                        selection,
                                      ),
                                    );
                                  }
                                  return _buildAppBar(
                                    context,
                                    isFavorite,
                                    effectiveFederation: effectiveFederation,
                                    effectiveName: effectiveName,
                                    effectiveTitle: effectiveTitle,
                                    hasPlayerExplorer: hasPlayerExplorer,
                                    onlinePrep: onlinePrep,
                                  );
                                },
                              ),

                              // Live streaks, one line under the name, only when
                              // the line was there on the first frame (see
                              // [_streakLineAboveTabs]).
                              if (streakFideId != null &&
                                  _streakLineAboveTabs == true)
                                _ProfileStreakRow(
                                  fideId: streakFideId,
                                  playerName: effectiveName,
                                ),

                              SizedBox(height: _tabsGap),
                            ],
                          ),
                          // Padded to the name row's gap above the tabs, so
                          // the tabs hold still as the two trade places.
                          search: Padding(
                            padding: EdgeInsets.only(
                              bottom: math.max(
                                0.0,
                                _tabsGap - SearchHeaderMetrics.bottomGap,
                              ),
                            ),
                            child: pool != null
                                ? SearchModeHeader(
                                    hintText: 'Search games',
                                    textFieldKey: const ValueKey(
                                      'player_prep_games_search',
                                    ),
                                    closeKey: const ValueKey(
                                      'player_games_search_close',
                                    ),
                                    trailing: [
                                      PrepGamesSearchControls(
                                        filterCount: _prepFilter.activeCount,
                                        games: _prepGamesController,
                                      ),
                                    ],
                                  )
                                : SearchModeHeader(
                                    hintText: 'Search',
                                    rotatingHints: _searchHintWords,
                                    textFieldKey: e2eKey(
                                      E2eIds.playerGamesSearchField,
                                    ),
                                    closeKey: const ValueKey(
                                      'player_games_search_close',
                                    ),
                                    fieldAction: PlayerGamesSearchFilterButton(
                                      playerKey: activePlayerKey,
                                    ),
                                    trailing: [
                                      BoardViewToggleButton(
                                        onTap: () => ref
                                            .read(gamesListViewModeSwitcher)
                                            .toggleViewMode(),
                                      ),
                                    ],
                                  ),
                          ),
                        ),

                        _buildTabSwitcher(selectedTab),

                        // A live streak that arrives after first paint
                        // opens here, under the tabs, so the tab bar never
                        // moves.
                        if (streakFideId != null &&
                            _streakLineAboveTabs == false)
                          _ProfileStreakRow(
                            fideId: streakFideId,
                            playerName: effectiveName,
                            growIn: true,
                          ),
                      ],
                    ),
                  ),

                  // Filter and loading line, right over the list under
                  // either header: where a TWIC query shows it working while
                  // the list it replaces stays on screen.
                  _ProfileIndicatorBar(
                    playerKey: playerKey,
                    watchTwicStats:
                        !_accountOnly &&
                        pool == null &&
                        !firstGamesLoad &&
                        selectedTab == PlayerProfileTab.about,
                    hasActiveFilter: pool == null && hasActiveFilter,
                    isGamesLoading: gamesLoading,
                  ),

                  // Tab content
                  Expanded(
                    child: ScrollChromeRegion(
                      controller: _chrome,
                      child: _buildTabContent(
                        selectedTab: selectedTab,
                        effectiveTitle: effectiveTitle,
                        effectiveFederation: effectiveFederation,
                        sourceFideId: fideId,
                        pool: pool,
                        sourcePicker: sourcePicker,
                        databasePool: databasePool,
                        databaseGameCount:
                            twicSummaryAsync?.valueOrNull?.totalGames,
                        aboutActionRow: aboutActionRow,
                        gamesActionRow: gamesActionRow,
                        gamesPinnedSourceBar: gamesPinnedSourceBar,
                      ),
                    ),
                  ),
                ],
              ),
              // The way back while the header is folded away.
              PageBackFloat(controller: _chrome),
            ],
          ),
        ),
      ),
    );

    // Owns the search’s back too: back closes it before leaving the route.
    final searchHost = SearchModeHost(
      controller: _search,
      chrome: _chrome,
      // TWIC searches on the server: one query per pause, not per key.
      debounce: const Duration(milliseconds: 400),
      onQuery: _onSearchQuery,
      onChanged: (query) {
        if (_usingPrepPool) _prepQuery.value = query;
      },
      // The query goes with the search (not with a tab change, which keeps
      // it); the filters stay, as the list's toolbar says.
      onClose: () {
        _prepQuery.value = '';
        if (!_usingPrepPool && !_keepingQuery) {
          _applySearchQuery('');
        }
      },
      child: scaffold,
    );
    if (_accountOnly) return searchHost;
    return ScreenshotShareNudge(
      onShare: () => _shareProfile(
        effectiveName: effectiveName,
        effectiveTitle: effectiveTitle,
        effectiveFederation: effectiveFederation,
      ),
      child: searchHost,
    );
  }

  Widget _buildAppBar(
    BuildContext context,
    bool isFavorite, {
    required String? effectiveFederation,
    required String effectiveName,
    required String? effectiveTitle,
    required bool hasPlayerExplorer,
    PrepProfile? onlinePrep,
  }) {
    // The back target starts where the search header's does.
    final horizontalPadding = SearchHeaderMetrics.leadingInset;
    // Named as every pushed page is ([PageTitle]): the one title voice, a
    // heading, its words growing no further than the bar's chrome.
    final identity = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (FederationFlag.hasVisibleFlag(effectiveFederation)) ...[
          FederationFlag(
            federation: effectiveFederation!.trim(),
            height: 16.h,
            width: 22.w,
            borderRadius: BorderRadius.circular(2.br),
          ),
          SizedBox(width: 8.w),
        ],
        Flexible(
          child: RichText(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              children: [
                if (effectiveTitle != null && effectiveTitle.trim().isNotEmpty)
                  TextSpan(
                    text: '${effectiveTitle.trim()} ',
                    style: PageTitle.style(
                      context,
                    ).copyWith(color: context.colors.titleAccent),
                  ),
                TextSpan(
                  text: formatPlayerDisplayName(effectiveName),
                  style: PageTitle.style(context),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: Row(
        children: [
          // The way back, glyph for glyph where the search's chevron sits.
          const PageBackButton(),

          // Flag, title, and natural display name. Tapping the identity opens
          // the same share preview as screenshot detection. Unknown
          // federations render no placeholder.
          Expanded(
            child: Center(
              child: onlinePrep?.kind == PrepKind.mine
                  ? Semantics(
                      header: true,
                      child: Text('My Games', style: PageTitle.style(context)),
                    )
                  : _accountOnly
                  ? Semantics(header: true, child: identity)
                  : PlayerNameShareTarget(
                      playerName: effectiveName,
                      onShare: () => _shareProfile(
                        effectiveName: effectiveName,
                        effectiveTitle: effectiveTitle,
                        effectiveFederation: effectiveFederation,
                      ),
                      coachmarkMessage:
                          'Tap the player’s name to share this profile.',
                      // Long-press on the name opens the shared focus menu with
                      // everything about this player: pin the profile, its Games
                      // tab, its tree or its streak into My Space, share, follow.
                      // There is no visible three-dot here: the bar has no free
                      // slot for one, and the detector adds no box, so the bar
                      // lays out exactly as it always has.
                      child: Builder(
                        builder: (nameContext) => GestureDetector(
                          onLongPressStart: (details) => CardContextMenu.open(
                            nameContext,
                            // A screen reader's long-press reports no
                            // position.
                            origin: details.globalPosition == Offset.zero
                                ? null
                                : details.globalPosition,
                            actions: (menuContext) => _profileMenuActions(
                              menuContext,
                              isFavorite: isFavorite,
                              effectiveName: effectiveName,
                              effectiveTitle: effectiveTitle,
                              effectiveFederation: effectiveFederation,
                              hasPlayerExplorer: hasPlayerExplorer,
                            ),
                          ),
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: HomeTopBarMetrics.maxTextScale,
                            child: Semantics(header: true, child: identity),
                          ),
                        ),
                      ),
                    ),
            ),
          ),

          if (_accountOnly && onlinePrep != null)
            CardMoreButton(
              vertical: true,
              color: context.colors.iconPrimary,
              actions: (_) => prepProfileOverflowMenu(
                context,
                ref,
                onlinePrep,
                games: _currentTab == PlayerProfileTab.games
                    ? _prepGamesController
                    : null,
                onSources: () => PrepSourcesScreen.open(context, onlinePrep.id),
                star: prepStarMenuAction(context, onlinePrep),
              ),
            )
          else if (!_accountOnly)
            GestureDetector(
              onTap: _toggleFavorite,
              child: Container(
                width: 38.w,
                height: 44.h,
                padding: EdgeInsets.all(6.sp),
                child: ScaleTransition(
                  scale: _favoriteScaleAnimation,
                  child: SvgWidget(
                    isFavorite
                        ? SvgAsset.favouriteRedIcon
                        : SvgAsset.favouriteIcon2,
                    semanticsLabel: 'Favorite',
                    height: 20.h,
                    width: 20.w,
                    preserveOriginalColors: isFavorite,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// This player's My Space identity (FIDE id, else gamebase id, else name).
  /// Built from constructor data only, so the key never shifts once async
  /// lookups land and "Add" here reads "Remove" on every other surface.
  String get _spaceTargetId => spacePlayerTargetId(
    playerName: widget.playerName,
    fideId: widget.fideId,
    gamebasePlayerId: _normalizePlayerId(widget.gamebasePlayerId),
  );

  /// The menu a long-press on the app bar name opens. The My Space rows are
  /// the ones the old pin button offered (profile, Games tab, opening tree,
  /// streak card), worded for a menu that now also shares and follows.
  List<LibraryMenuAction> _profileMenuActions(
    BuildContext menuContext, {
    required bool isFavorite,
    required String effectiveName,
    required String? effectiveTitle,
    required String? effectiveFederation,
    required bool hasPlayerExplorer,
  }) {
    final shareAndFollow = <LibraryMenuAction>[
      LibraryMenuAction(
        icon: Icons.ios_share_rounded,
        label: 'Share profile',
        onSelected: () => _shareProfile(
          effectiveName: effectiveName,
          effectiveTitle: effectiveTitle,
          effectiveFederation: effectiveFederation,
        ),
      ),
      LibraryMenuAction(
        icon: isFavorite
            ? Icons.favorite_rounded
            : Icons.favorite_border_rounded,
        label: isFavorite ? 'Remove from favorites' : 'Add to favorites',
        onSelected: _toggleFavorite,
      ),
    ];
    final targetId = _spaceTargetId;
    if (targetId.isEmpty) return shareAndFollow;

    SpaceShortcut playerDraft({bool games = false}) {
      final build = games ? spacePlayerGamesDraft : spacePlayerDraft;
      return build(
        playerName: widget.playerName,
        fideId: widget.fideId,
        title: effectiveTitle,
        federation: effectiveFederation,
        rating: widget.rating,
        gamebasePlayerId: _normalizePlayerId(widget.gamebasePlayerId),
        memorialSourceIdentity: widget.memorialSourceIdentity,
        memorialRouteId: widget.memorialRouteId,
      );
    }

    LibraryMenuAction row(SpaceShortcut draft, String noun, IconData icon) {
      final base = spaceMenuAction(
        context: menuContext,
        ref: ref,
        draft: draft,
      );
      final inSpace = ref.read(spaceShortcutExistsProvider(draft.key));
      return LibraryMenuAction(
        icon: icon,
        label: inSpace ? 'Remove $noun from My Space' : 'Add $noun to My Space',
        onSelected: base.onSelected,
        enabled: base.enabled,
        visible: base.visible,
      );
    }

    // The whole tree, in the explorer scope the "Study openings" row opens.
    // Per-ECO trees pinned elsewhere key as `player:eco:color`, so the bare
    // player key never collides with them.
    final explorerScope =
        _resolveGamebasePlayerId() ??
        (_isMemorial
            ? memorialTreeScopeKey(widget.memorialSourceIdentity!.trim())
            : null);
    final profileDraft = playerDraft();
    final treeDraft = hasPlayerExplorer && explorerScope != null
        ? SpaceShortcut.draft(
            kind: SpaceShortcutKind.playerOpenings,
            targetId: targetId,
            title: profileDraft.title,
            subtitle: 'Opening tree',
            params: {
              ...profileDraft.params,
              'gamebasePlayerId': explorerScope,
              'color': 'all',
            },
          )
        : null;

    // The live streak card, opening on the player's hottest class.
    final streakFideId = _isMemorial || !FeatureFlags.streaks
        ? null
        : widget.fideId;
    SpaceShortcut? streakDraft;
    if (streakFideId != null && streakFideId > 0) {
      final hottest = ref
          .read(playerLiveStreaksProvider(streakFideId))
          .firstOrNull;
      final fed = effectiveFederation?.trim();
      final title = effectiveTitle?.trim();
      streakDraft = SpaceShortcut.draft(
        kind: SpaceShortcutKind.streak,
        targetId: streakFideId.toString(),
        title: widget.playerName.trim(),
        subtitle: hottest == null
            ? 'Streak'
            : '${hottest.timeClass.label} streak',
        params: {
          'fideId': streakFideId,
          'playerName': widget.playerName.trim(),
          if (hottest != null) 'timeClass': hottest.timeClass.wire,
          if (title != null && title.isNotEmpty) 'title': title,
          if (fed != null && fed.isNotEmpty) 'fed': fed,
        },
      );
    }

    return [
      row(profileDraft, 'profile', Icons.person_outline_rounded),
      row(playerDraft(games: true), 'Games tab', Icons.grid_view_rounded),
      if (treeDraft != null)
        row(treeDraft, 'opening tree', Icons.account_tree_outlined),
      if (streakDraft != null)
        row(streakDraft, 'streak card', Icons.local_fire_department_outlined),
      ...shareAndFollow,
    ];
  }

  Widget _buildTabSwitcher(PlayerProfileTab selectedTab) {
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 20.sp,
      tablet: 32.sp,
    );

    final tabOptions = _availableTabs
        .map((tab) {
          if (tab == PlayerProfileTab.games &&
              selectedTab != PlayerProfileTab.games &&
              _gamesTabCueCount != null &&
              _gamesTabCueCount! > 0) {
            return 'Games ${formatCompactCount(_gamesTabCueCount!)}';
          }
          return playerProfileTabName(
            tab,
            hasBiography: _isMemorial || _biography != null,
          );
        })
        .toList(growable: false);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: SegmentedSwitcher(
        dotScope: 'player.tab',
        backgroundColor: context.colors.popup,
        selectedBackgroundColor: context.colors.popup,
        options: tabOptions,
        initialSelection: _tabIndex(selectedTab),
        currentSelection: _tabIndex(selectedTab),
        onSelectionChanged: _handleTabSelection,
        notifyOnReselect: true,
        // Keep scroll mode stable across 3-vs-4 tab biography arrival at large
        // text scale so SegmentedSwitcher never swaps layouts post-first-frame.
        isScrollable:
            !_accountOnly && MediaQuery.textScalerOf(context).scale(14) > 18,
        visibleSegments: 3.3,
      ),
    );
  }

  Widget _buildTabContent({
    required PlayerProfileTab selectedTab,
    String? effectiveTitle,
    String? effectiveFederation,
    required int? sourceFideId,
    PlayerPrepPool? pool,
    Widget? sourcePicker,
    PlayerPrepPool? databasePool,
    int? databaseGameCount,
    Widget? aboutActionRow,
    Widget? gamesActionRow,
    Widget? gamesPinnedSourceBar,
  }) {
    Widget? prepBody(
      PlayerPrepPool? active, {
      required bool games,
      bool databaseOnly = false,
    }) {
      if (active == null) return null;
      return PlayerPrepPoolBody(
        key: ValueKey(active.id),
        pool: active,
        filter: _prepFilter,
        onFilterChanged: (filter) => setState(() => _prepFilter = filter),
        fideId: sourceFideId,
        playerName: widget.playerName,
        games: games,
        gamesController: games ? _prepGamesController : null,
        selectionInHeader: _accountOnly && !_search.isSearching,
        search: games ? _prepQuery : null,
        onClearSearch: _search.text.clear,
        databaseDetailsOnly: databaseOnly,
        knownGameCount: databaseGameCount,
      );
    }

    return ScrollToTopScope(
      bus: _scrollToTopBus,
      child: PageView.builder(
        // The tabs stay in reach while searching (as over the 38.17 search
        // row), so the swipe does too: the field follows the tab, the words
        // stay with the list ([_searchFollowTab]).
        controller: _pageController,
        physics: _accountOnly && !ref.watch(premiumAccessProvider)
            ? const NeverScrollableScrollPhysics()
            : null,
        itemCount: _availableTabs.length,
        onPageChanged: _handlePageChanged,
        itemBuilder: (context, index) {
          final tab = _availableTabs[index];
          final Widget page;
          switch (tab) {
            case PlayerProfileTab.about:
              page = PlayerAboutTab(
                fideId: widget.fideId,
                playerName: widget.playerName,
                title: effectiveTitle,
                federation: effectiveFederation,
                fallbackRating: widget.rating,
                dataSource: _source,
                gamebasePlayerId: _currentGamebasePlayerId,
                memorialSourceIdentity: widget.memorialSourceIdentity,
                accountOnly: _accountOnly,
                hasBiography: _biography != null,
                biographyResolved: _biographyResolved,
                onOpenGames: pool == null && !_accountOnly ? _openGames : null,
                sourceAnalysis: prepBody(pool, games: false),
                downloadedDatabaseDetails: pool == null
                    ? prepBody(databasePool, games: false, databaseOnly: true)
                    : null,
                sourcePicker: sourcePicker,
                topActionRow: aboutActionRow,
                onlineAccount:
                    pool?.account ??
                    (pool?.profile?.kind == PrepKind.mine
                        ? pool?.profile?.accounts
                              .where((a) => a.source.online)
                              .firstOrNull
                        : null),
                combinedSources: pool?.combined == true,
              );
            case PlayerProfileTab.games:
              if (_accountOnly && pool == null) {
                page = const SizedBox.shrink();
              } else {
                final prepGames = prepBody(pool, games: true);
                if (prepGames != null) {
                  if (gamesPinnedSourceBar == null && gamesActionRow == null) {
                    page = prepGames;
                  } else {
                    page = Column(
                      children: [
                        if (gamesActionRow != null) gamesActionRow,
                        if (gamesPinnedSourceBar != null) gamesPinnedSourceBar,
                        Expanded(child: prepGames),
                      ],
                    );
                  }
                } else {
                  page = PlayerGamesTab(
                    fideId: widget.fideId,
                    playerName: widget.playerName,
                    dataSource: _source,
                    gamebasePlayerId: _currentGamebasePlayerId,
                    memorialSourceIdentity: widget.memorialSourceIdentity,
                    isActiveTab: selectedTab == PlayerProfileTab.games,
                    pinnedBar: gamesPinnedSourceBar,
                    actionButtons: gamesActionRow,
                  );
                }
              }
            case PlayerProfileTab.events:
              page = PlayerEventsTab(
                pool: pool,
                sourcePicker: sourcePicker,
                fideId: widget.fideId,
                playerName: widget.playerName,
                dataSource: _source,
                gamebasePlayerId: _currentGamebasePlayerId,
                memorialSourceIdentity: widget.memorialSourceIdentity,
              );
            case PlayerProfileTab.biography:
              if (_isMemorial) {
                page = PlayerAboutTab(
                  fideId: widget.fideId,
                  playerName: widget.playerName,
                  title: effectiveTitle,
                  federation: effectiveFederation,
                  fallbackRating: widget.rating,
                  dataSource: _source,
                  gamebasePlayerId: _currentGamebasePlayerId,
                  memorialSourceIdentity: widget.memorialSourceIdentity,
                  onOpenGames: _openGames,
                  memorialStory: true,
                );
              } else {
                final biography = _biography;
                page = biography == null
                    ? const SizedBox.shrink()
                    : PlayerBiographyTab(
                        biography: biography,
                        title: effectiveTitle,
                        fideId: sourceFideId,
                      );
              }
          }
          return TickerMode(enabled: tab == selectedTab, child: page);
        },
      ),
    );
  }

  /// Compact inline row for study opening on the About tab.
  Widget _buildStudyOpeningRow({required VoidCallback onTap}) {
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 20.sp,
      tablet: 32.sp,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        14.h,
        horizontalPadding,
        0,
      ),
      child: _StudyOpeningPill(onTap: onTap),
    );
  }

  /// Full action buttons row for the Games tab (study opening + save to library).
  /// Animates the study opening card in/out with a spring when switching
  /// between TWIC (both cards) and ChessEver (save-to-library only).
  Widget _buildGamesActionButtons({
    required PlayerProfileKey playerKey,
    required bool hasActiveFilter,
    required bool showStudyOpening,
    required VoidCallback onStudyOpening,
    int? knownTotalCount,
  }) {
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 20.sp,
      tablet: 32.sp,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        4.h,
        horizontalPadding,
        2.h,
      ),
      child: SingleMotionBuilder(
        motion: const CupertinoMotion.bouncy(),
        value: showStudyOpening ? 1.0 : 0.0,
        active: !MediaQuery.disableAnimationsOf(context),
        builder: (context, t, _) {
          // t: 1 = both cards visible (TWIC), 0 = only save-to-library.
          // Clamp aggressively — bouncy spring overshoots, and any NaN/inf
          // leaking into Opacity/Transform downstream produces an invalid
          // matrix in the layer tree (manifests on tablet under TWIC).
          final tt = t.isFinite ? t.clamp(0.0, 1.0) : 0.0;
          final buildTreeFlex = (tt * 1000).round();

          return Row(
            children: [
              if (buildTreeFlex > 0) ...[
                Flexible(
                  flex: buildTreeFlex,
                  child: ClipRect(
                    child: Opacity(
                      opacity: tt,
                      child: Transform.scale(
                        scale: 0.92 + 0.08 * tt,
                        alignment: Alignment.centerLeft,
                        child: _ActionCard(
                          icon: Icons.account_tree_outlined,
                          title: 'Build Tree',
                          // The tree keeps filters of its own; the list's
                          // are not carried into it.
                          subtitle: 'Repertoire view',
                          isHighlighted: false,
                          onTap: onStudyOpening,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 12.w * tt),
              ],
              // Save to Library — always present, fills remaining width.
              Flexible(
                flex: 1000,
                child: _ActionCard(
                  icon: Icons.library_add_outlined,
                  title: 'Save to Library',
                  subtitle: hasActiveFilter
                      ? 'Filtered games'
                      : 'Games collection',
                  isHighlighted: hasActiveFilter,
                  onTap: () {
                    showSaveToLibrarySheet(
                      context: context,
                      ref: ref,
                      playerKey: playerKey,
                      knownTotalCount: knownTotalCount,
                      onSelectSpecific: () {
                        _handleTabSelection(
                          _availableTabs.indexOf(PlayerProfileTab.games),
                        );
                        ref
                                .read(
                                  playerGamesSelectionModeProvider(
                                    playerKey,
                                  ).notifier,
                                )
                                .state =
                            true;
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The player's live streaks as one tappable line in the header:
/// "7 classical wins in a row · also 3 in rapid". Opens the streak card on the
/// hottest class. Renders nothing when the player is on no wall.
class _ProfileStreakRow extends ConsumerStatefulWidget {
  const _ProfileStreakRow({
    required this.fideId,
    required this.playerName,
    this.growIn = false,
  });

  final int fideId;
  final String playerName;

  /// Springs the row open when the streaks land after first paint (the slot
  /// under the tab switcher), so the tab content eases down instead of
  /// snapping. The slot above the tabs only ever holds a line that was there
  /// on the first frame, so it never animates.
  final bool growIn;

  @override
  ConsumerState<_ProfileStreakRow> createState() => _ProfileStreakRowState();
}

class _ProfileStreakRowState extends ConsumerState<_ProfileStreakRow> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  void _open(StreakTimeClass timeClass) {
    HapticFeedbackService.light();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StreakPlayerScreen(
          fideId: widget.fideId,
          initialClass: timeClass,
          fallbackName: formatPlayerDisplayName(widget.playerName),
        ),
      ),
    );
  }

  /// Long-press: the line lifts into the shared focus menu, where the streak
  /// card can be opened or pinned on the class the line leads with.
  void _showMenu(StreakRow top) {
    _setPressed(false);
    showLibraryContextMenu(
      context: context,
      previewBuilder: (_) {
        final live = ref.read(playerLiveStreaksProvider(widget.fideId));
        return live.isEmpty
            ? const SizedBox.shrink()
            : _buildLine(context, live);
      },
      onPreviewTap: () => _open(top.timeClass),
      actions: [
        LibraryMenuAction(
          icon: Icons.local_fire_department_outlined,
          label: 'Open streak card',
          onSelected: () {
            if (mounted) _open(top.timeClass);
          },
        ),
        labeledSpaceMenuAction(
          context: context,
          ref: ref,
          draft: wallStreakDraft(top),
          addLabel: 'Add streak card to My Space',
          removeLabel: 'Remove streak card from My Space',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(playerLiveStreaksProvider(widget.fideId));
    final line = live.isEmpty ? null : _buildLine(context, live);
    if (!widget.growIn) return line ?? const SizedBox.shrink();

    return SingleMotionBuilder(
      motion: const CupertinoMotion.snappy(),
      value: line == null ? 0.0 : 1.0,
      active: !MediaQuery.disableAnimationsOf(context),
      builder: (context, t, child) {
        if (child == null || t <= 0) return const SizedBox.shrink();
        // Springs only approach 1; snap the rest so no pixel row is shaved.
        final factor = t >= 0.999 ? 1.0 : t.clamp(0.0, 1.0);
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: factor,
            child: child,
          ),
        );
      },
      child: line,
    );
  }

  Widget _buildLine(BuildContext context, List<StreakRow> live) {
    final top = live.first;
    final lead =
        '${top.currentStreak} ${top.timeClass.label.toLowerCase()} '
        'wins in a row';
    final others = live.skip(1).toList(growable: false);
    final also = others.isEmpty
        ? ''
        : ' · also ${others.map((r) => '${r.currentStreak} in ${r.timeClass.label.toLowerCase()}').join(', ')}';
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 20.sp,
      tablet: 32.sp,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        widget.growIn ? 4.h : 2.h,
        horizontalPadding,
        0,
      ),
      child: Semantics(
        button: true,
        label: '$lead$also. Open streak card',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: () => _open(top.timeClass),
          onLongPress: () => _showMenu(top),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 40.h),
            child: SingleMotionBuilder(
              motion: const CupertinoMotion.snappy(),
              value: _pressed ? 1.0 : 0.0,
              active: !MediaQuery.disableAnimationsOf(context),
              builder: (context, press, child) => Opacity(
                opacity: (1 - 0.4 * press).clamp(0.0, 1.0),
                child: child,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  PixelFlame(streak: top.currentStreak, size: 20.ic),
                  SizedBox(width: 8.w),
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: lead,
                            style: AppTypography.textSmMedium.copyWith(
                              color: context.colors.textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (also.isNotEmpty)
                            TextSpan(
                              text: also,
                              style: AppTypography.textSmRegular.copyWith(
                                color: context.colors.textPrimaryMuted,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18.ic,
                    color: context.textInk(0.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact pill-style button for study opening on the About tab.
class _StudyOpeningPill extends StatefulWidget {
  const _StudyOpeningPill({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_StudyOpeningPill> createState() => _StudyOpeningPillState();
}

class _StudyOpeningPillState extends State<_StudyOpeningPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        HapticFeedbackService.light();
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: SingleMotionBuilder(
        motion: const CupertinoMotion.snappy(),
        value: _pressed ? 1.0 : 0.0,
        active: !MediaQuery.disableAnimationsOf(context),
        builder: (context, pressProgress, _) {
          return Transform.scale(
            scale: 1.0 - 0.02 * pressProgress,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
              decoration: BoxDecoration(
                color: kPrimaryColor.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10.br),
                border: Border.all(
                  color: kPrimaryColor.withValues(alpha: 0.24),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.account_tree_outlined,
                    size: 16.ic,
                    color: context.colors.accentText,
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Text(
                      'Build Tree',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.textSmMedium.copyWith(
                        color: context.colors.textPrimary.withValues(
                          alpha: 0.92,
                        ),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18.ic,
                    color: context.textInk(0.5),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ActionCard extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool isHighlighted;

  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isHighlighted = false,
  });

  @override
  State<_ActionCard> createState() => _ActionCardState();
}

class _ActionCardState extends State<_ActionCard> {
  static const _filterRed = Color(0xFFEF4444);
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        HapticFeedbackService.light();
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: SingleMotionBuilder(
        motion: const CupertinoMotion.snappy(),
        value: _pressed ? 1.0 : 0.0,
        active: !MediaQuery.disableAnimationsOf(context),
        builder: (context, pressProgress, _) {
          return Transform.scale(
            scale: 1.0 - 0.03 * pressProgress,
            child: SingleMotionBuilder(
              motion: const CupertinoMotion.snappy(),
              value: widget.isHighlighted ? 1.0 : 0.0,
              active: !MediaQuery.disableAnimationsOf(context),
              builder: (context, h, _) {
                // Idle: solid dark card. Highlighted: red-tinted.
                final bg = Color.lerp(
                  context.colors.surface,
                  _filterRed.withValues(alpha: 0.10),
                  h,
                )!;
                final iconBg = Color.lerp(
                  context.colors.textPrimary.withValues(alpha: 0.08),
                  _filterRed.withValues(alpha: 0.18),
                  h,
                )!;
                final iconColor = Color.lerp(
                  context.colors.textPrimary.withValues(alpha: 0.85),
                  context.isLightTheme ? context.colors.danger : _filterRed,
                  h,
                )!;
                return Container(
                  height: 62.h * context.textGrowth,
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 8.h,
                  ),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12.br),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return OverflowBox(
                        minWidth: 0,
                        maxWidth: double.infinity,
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: constraints.maxWidth.clamp(
                            160.w,
                            double.infinity,
                          ),
                          child: Row(
                            children: [
                              // Icon badge
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    width: 34.w,
                                    height: 34.h,
                                    decoration: BoxDecoration(
                                      color: iconBg,
                                      borderRadius: BorderRadius.circular(9.br),
                                    ),
                                    child: Icon(
                                      widget.icon,
                                      size: 18.ic,
                                      color: iconColor,
                                    ),
                                  ),
                                  // Red dot badge when highlighted
                                  if (widget.isHighlighted)
                                    Positioned(
                                      right: -3,
                                      top: -3,
                                      child: Container(
                                        width: 9.w,
                                        height: 9.w,
                                        decoration: const BoxDecoration(
                                          color: _filterRed,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              SizedBox(width: 8.w),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      widget.title,
                                      style: AppTypography.textSmBold.copyWith(
                                        color: context.colors.textPrimary,
                                        height: 1.15,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    SizedBox(height: 2.h),
                                    Text(
                                      widget.subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.textXsRegular
                                          .copyWith(
                                            height: 1.15,
                                            color: widget.isHighlighted
                                                ? (context.isLightTheme
                                                      ? context.colors.danger
                                                      : _filterRed.withValues(
                                                          alpha: 0.9,
                                                        ))
                                                : context.textInk(0.5),
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Scoped loading + filter indicator strip so TWIC stats loading state
/// transitions only repaint this 2dp bar instead of rebuilding the whole screen.
class _ProfileIndicatorBar extends ConsumerWidget {
  const _ProfileIndicatorBar({
    required this.playerKey,
    required this.watchTwicStats,
    required this.hasActiveFilter,
    required this.isGamesLoading,
  });

  final PlayerProfileKey playerKey;
  final bool watchTwicStats;
  final bool hasActiveFilter;
  final bool isGamesLoading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var isTwicStatsLoading = false;
    if (watchTwicStats) {
      final allLoading = ref.watch(
        twicPlayerStatsProvider(
          TwicPlayerStatsRequest(
            playerKey: playerKey,
            scope: TwicStatsScope.allGames,
          ),
        ).select((a) => a.isLoading),
      );
      final openingLoading = ref.watch(
        twicPlayerStatsProvider(
          TwicPlayerStatsRequest(
            playerKey: playerKey,
            scope: TwicStatsScope.filteredIgnoringEco,
          ),
        ).select((a) => a.isLoading),
      );
      final filteredLoading = ref.watch(
        twicPlayerStatsProvider(
          TwicPlayerStatsRequest(
            playerKey: playerKey,
            scope: TwicStatsScope.filtered,
          ),
        ).select((a) => a.isLoading),
      );
      isTwicStatsLoading = allLoading || openingLoading || filteredLoading;
    }
    final isTwicLoading = isGamesLoading || isTwicStatsLoading;

    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          height: 2.h,
          child: Stack(
            children: [
              Positioned.fill(
                child: SingleMotionBuilder(
                  motion: const CupertinoMotion.snappy(),
                  value: hasActiveFilter ? 1.0 : 0.0,
                  active: !MediaQuery.disableAnimationsOf(context),
                  builder: (context, barProgress, _) {
                    if (barProgress < 0.01) return const SizedBox.shrink();
                    return Container(
                      height: 2.h * barProgress,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            kPrimaryColor.withValues(alpha: 0.0),
                            kPrimaryColor.withValues(alpha: 0.8 * barProgress),
                            kPrimaryColor.withValues(alpha: 0.8 * barProgress),
                            kPrimaryColor.withValues(alpha: 0.0),
                          ],
                          stops: const [0.0, 0.2, 0.8, 1.0],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Positioned.fill(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: 0,
                  maxHeight: GamesListRefetchLine.thickness,
                  child: GamesListRefetchLine(active: isTwicLoading),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Model for recent opponent data (keeping for backward compatibility)
class RecentOpponent {
  const RecentOpponent({
    required this.name,
    required this.title,
    required this.countryCode,
    required this.rating,
    required this.result,
    required this.playedAsWhite,
    this.fideId,
  });

  final String name;
  final String? title;
  final String countryCode;
  final int rating;
  final double result; // 1.0 = win, 0.5 = draw, 0.0 = loss
  final bool playedAsWhite;
  final String? fideId;
}
