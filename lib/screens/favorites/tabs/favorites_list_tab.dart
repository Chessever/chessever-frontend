import 'dart:async';

import 'package:chessever2/main.dart' show routeObserver;
import 'package:chessever2/providers/game_list_live_first_provider.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever2/screens/favorites/story/favorite_player_cards.dart';
import 'package:chessever2/screens/favorites/story/favorite_stories_provider.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/screens/favorites/story/favorite_story_wall.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/screens/favorites/favorite_players_provider.dart';
import 'package:chessever2/screens/favorites/widgets/favorite_player_search_suggestion.dart';
import 'package:chessever2/screens/favorites/widgets/no_favorite_players.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/player_profile/utils/player_menu_actions.dart';
import 'package:chessever2/utils/favorite_constants.dart';
import 'package:chessever2/utils/favorite_limit_guard.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/scroll_cache.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/ink_fab.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/scroll_to_top_bus.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';

/// What the page's search asks of the followed players, as typed. The
/// screen's [SearchModeHost] writes it while the search was opened on this
/// tab, and empties it as the search closes; the list narrows on every
/// keystroke, since it only filters the players already on the device.
final favoritesListSearchQueryProvider = StateProvider.autoDispose<String>(
  (ref) => '',
);

class FavoritesListTab extends ConsumerStatefulWidget {
  const FavoritesListTab({
    super.key,
    this.onBrowsePlayers,
    this.waiting = false,
  });

  /// Goes to the Players tab, from the page shown with nobody followed.
  final VoidCallback? onBrowsePlayers;

  /// The screen is still choosing which tab to open on.
  final bool waiting;

  @override
  ConsumerState<FavoritesListTab> createState() => _FavoritesListTabState();
}

class _FavoritesListTabState extends ConsumerState<FavoritesListTab>
    with
        WidgetsBindingObserver,
        RouteAware,
        AutomaticKeepAliveClientMixin,
        ScrollToTopListenerMixin {
  final ScrollController _scrollController = ScrollController();

  /// The live poll rests while another page covers this one.
  final CoveredLiveGamesPoll _livePoll = CoveredLiveGamesPoll();
  bool _covered = false;
  bool _subscribed = false;

  @override
  void onScrollToTopRequested() {
    animateScrollControllerToTop(_scrollController);
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscribed) return;
    final route = ModalRoute.of(context);
    if (route == null) return;
    _subscribed = true;
    routeObserver.subscribe(this, route);
  }

  @override
  void didPushNext() {
    _livePoll.cover(ref, favoriteStoryLivePoll(ref));
    if (mounted) setState(() => _covered = true);
  }

  @override
  void didPopNext() {
    // Back from a board: games may have started or ended meanwhile.
    _livePoll.uncover(ref, favoriteStoryLivePoll(ref), ask: true);
    if (mounted) setState(() => _covered = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Asks only for what is no longer fresh.
    if (state == AppLifecycleState.resumed && mounted) {
      ref.invalidate(favoriteStoriesProvider);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_subscribed) routeObserver.unsubscribe(this);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // The page's search (its floating button) narrows this list; there is
    // no field of its own on the list (Trello #1420).
    final query = ref.watch(favoritesListSearchQueryProvider).trim();

    // The players known so far stay listed through a reload or a failed one.
    final players =
        ref.watch(favoritePlayersNotifierProvider).valueOrNull?.players ??
        const <PlayerStandingModel>[];
    if (players.isEmpty && query.isEmpty) {
      return NoFavoritePlayers(
        title: 'No favorite players selected yet',
        message:
            'Tap the heart on a player’s profile to add them to your favorites.',
        onBrowsePlayers: widget.onBrowsePlayers,
      );
    }

    // No scroll-to-top button (Trello #1420): tapping the tab again already
    // scrolls up.
    return _buildContent(
      players.isEmpty
          ? players
          : ref.watch(filteredFavoritePlayersProvider(query)),
      players,
      query,
    );
  }

  Widget _buildContent(
    List<PlayerStandingModel> filteredPlayers,
    List<PlayerStandingModel> allFavorites,
    String query,
  ) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ResponsiveHelper.contentMaxWidth),
        child: RefreshIndicator(
          onRefresh: () async {
            HapticFeedbackService.medium();
            await Future.wait([
              ref
                  .read(favoritePlayersNotifierProvider.notifier)
                  .refreshFavorites(),
              ref
                  .read(favoriteStoriesProvider.notifier)
                  .refresh()
                  .catchError((Object _) {}),
            ]);
          },
          color: context.colors.textPrimary,
          backgroundColor: context.colors.surface,
          child: CustomScrollView(
            controller: _scrollController,
            scrollCacheExtent: kListScrollCacheExtent,
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              // Content
              _buildPlayersSliver(filteredPlayers, allFavorites, query),

              // The last row ends clear of the floating search button; the
              // room gives way on the search's own timeline while it is open.
              SearchModeListEnd.sliver(
                base: allFavorites.length > kStoryAllBig
                    ? 24.h
                    : MediaQuery.viewPaddingOf(context).bottom,
                buttons: allFavorites.length > kStoryAllBig
                    ? InkFabStack.reach(context)
                    : 0,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlayersSliver(
    List<PlayerStandingModel> players,
    List<PlayerStandingModel> allFavorites,
    String query,
  ) {
    if (players.isEmpty) {
      // A Favorites search only ever matches the few players already
      // followed, so a miss is the clearest signal of who the user wants.
      // Offer them from the global database instead of a dead end.
      return SliverToBoxAdapter(
        child: FavoritePlayerSearchSuggestion(
          query: query,
          favorites: allFavorites,
          surface: FavoritePlayerSearchSurface.favorites,
          onAdd: _addFavoritePlayer,
          onOpenPlayer: _openPlayer,
        ),
      );
    }

    final loaded = ref.watch(favoriteStoriesProvider);
    final stories = loaded.valueOrNull;
    if (widget.waiting || (stories == null && !loaded.hasError)) {
      return SliverToBoxAdapter(
        child: FavoriteStorySkeleton(count: players.length),
      );
    }
    // Nothing could be read: the players are still theirs, and open.
    final all = stories?.stories ?? _withoutGames(allFavorites);
    final shown = [
      for (final story in all)
        if (_standing(story, players) != null) story,
    ];
    return FavoriteStoryWall(
      stories: shown,
      suggestions: query.isEmpty
          ? [
              for (final suggestion
                  in stories?.suggestions ?? const <StorySuggestion>[])
                // Added a moment ago.
                if (!allFavorites.any(
                  (p) => p.fideId == suggestion.player.fideId,
                ))
                  suggestion,
            ]
          : const [],
      liveBatch:
          stories?.liveBatch ??
          LiveGamesBatchKey(scopeId: 'favorites_story', gameIds: const []),
      // Under another page, or beside the tab in view.
      paused:
          _covered ||
          ref.watch(selectedFavoritesModeProvider) !=
              FavoritesScreenMode.favorites,
      allBig: query.isNotEmpty,
      onOpen: (story) => _openStory(story, shown),
      menu: (rowContext, story) => _playerMenuActions(
        rowContext,
        _standing(story, allFavorites) ?? allFavorites.first,
      ),
      onSuggestion: (suggestion) => _openGame(context, [suggestion.via], 0),
      onAdd: (suggestion) => _addFavoritePlayer(
        PlayerStandingModel(
          countryCode: suggestion.player.countryCode,
          title: suggestion.player.title,
          name: suggestion.player.name,
          score: suggestion.rating,
          scoreChange: 0,
          matchScore: null,
          fideId: suggestion.player.fideId,
        ),
        source: 'favorites_suggestion',
      ),
    );
  }

  static List<FavoriteStory> _withoutGames(List<PlayerStandingModel> players) =>
      buildFavoriteStories(
        players: [for (final p in players) storyPlayerOf(p)],
        gamesByPlayer: const {},
        events: const {},
        isLive: (_) => false,
        now: DateTime.now(),
      );

  /// The followed player a story is about; null when not among [players].
  static PlayerStandingModel? _standing(
    FavoriteStory story,
    List<PlayerStandingModel> players,
  ) {
    for (final player in players) {
      final same = story.player.fideId != null
          ? player.fideId == story.player.fideId
          : storyPlayerOf(player).name == story.player.name;
      if (same) return player;
    }
    return null;
  }

  /// A player's card, over the page. Someone without games here (a player of
  /// the past, or a beginner) has a profile instead.
  void _openStory(FavoriteStory story, List<FavoriteStory> shown) {
    final player = _standing(
      story,
      ref.read(favoritePlayersNotifierProvider).valueOrNull?.players ??
          const [],
    );
    if (story.games.isEmpty) {
      if (player != null) _openPlayer(player);
      return;
    }
    FocusScope.of(context).unfocus();
    Navigator.push(
      context,
      favoritePlayerCardsRoute(
        stories: shown,
        first: story,
        liveBatch:
            ref.read(favoriteStoriesProvider).valueOrNull?.liveBatch ??
            LiveGamesBatchKey(scopeId: 'favorites_story', gameIds: const []),
        onOpenGame: _openGame,
        onProfile: (context, story) {
          final player = _playerOf(story);
          if (player != null) _openPlayer(player, from: context);
        },
        onRemove: (context, story) async {
          final player = _playerOf(story);
          if (player == null) return true;
          return await _showDeleteConfirmation(player, from: context) == true;
        },
      ),
    );
  }

  PlayerStandingModel? _playerOf(FavoriteStory story) => _standing(
    story,
    ref.read(favoritePlayersNotifierProvider).valueOrNull?.players ?? const [],
  );

  /// A game of a running event opens for everyone; one of a finished event
  /// asks for Premium, by the app's one rule (`ensurePastGameAccess`, in the
  /// board's own opening).
  Future<void> _openGame(
    BuildContext context,
    List<StoryGame> games,
    int index,
  ) async {
    await ref
        .read(gameCardWrapperProvider)
        .navigateToChessBoard(
          context: context,
          orderedGames: [for (final game in games) game.game],
          gameIndex: index,
          onReturnFromChessboard: (_) {},
          viewSource: ChessboardView.favorites,
        );
  }

  Future<void> _removeFavoritePlayer(PlayerStandingModel player) async {
    final allowed = await requireFullAuthGuard(context);
    if (!allowed) return;

    try {
      await ref
          .read(favoritePlayersProviderNew.notifier)
          .removeFavorite(
            player.name,
            fideId: player.fideId?.toString(),
            memorialSourceIdentity: player.memorialSourceIdentity,
          );
    } catch (error) {
      if (mounted) showFavoriteFailed(context, error);
    }
  }

  /// Adds a player surfaced by the global-search fallback.
  ///
  /// Same gates as every other add: a full account first, then the free-tier
  /// limit. The notifier enforces the limit too, so the paywall still opens if
  /// the count changed between the check and the write.
  Future<void> _addFavoritePlayer(
    PlayerStandingModel player, {
    String source = 'favorites_list',
  }) async {
    final allowed = await requireFullAuthGuard(context);
    if (!allowed || !mounted) return;

    final canAdd = await canAddMoreFavorites(context, ref);
    if (!canAdd || !mounted) return;

    HapticFeedbackService.medium();
    try {
      await ref
          .read(favoritePlayersProviderNew.notifier)
          .setFavorite(
            isFavorited: true,
            analyticsSource: source,
            starFlow: playerStarNotificationFlow(context),
            fideId: player.fideId?.toString(),
            playerName: player.name,
            countryCode: player.countryCode,
            rating: player.score,
            title: player.title,
          );
    } on FavoriteLimitExceededException {
      if (mounted) {
        await showPremiumPaywallSheet(
          context: context,
          allowRewarded: false,
          trigger: PaywallTrigger.favorites,
        );
      }
    } catch (error) {
      if (mounted) {
        showAppSnack(
          context,
          userFacingError(error),
          tone: AppSnackTone.danger,
        );
      }
    }
  }

  /// A player's profile opens for everyone. Only games ask for Premium.
  void _openPlayer(PlayerStandingModel player, {BuildContext? from}) {
    FocusScope.of(context).unfocus();
    Navigator.push(
      from ?? context,
      MaterialPageRoute(
        builder: (context) => PlayerProfileScreen(
          fideId: player.fideId,
          playerName: player.name,
          title: player.title,
          federation: player.countryCode,
          rating: player.score,
          gamebasePlayerId: player.gamebasePlayerId,
          memorialSourceIdentity: player.memorialSourceIdentity,
          memorialRouteId: player.memorialRouteId,
        ),
      ),
    );
  }

  /// The favourite row's menu. The three actions the old popup offered keep
  /// their exact wording and behaviour ("Add to My Space", "Add Games tab to
  /// My Space", "Remove from favorites" behind its confirmation); opening and
  /// sharing the profile join them.
  List<LibraryMenuAction> _playerMenuActions(
    BuildContext rowContext,
    PlayerStandingModel player,
  ) {
    return playerStandingMenuActions(
      rowContext,
      ref,
      player,
      onOpen: () => _openPlayer(player),
      playerAddLabel: 'Add to My Space',
      playerRemoveLabel: 'Remove from My Space',
      extra: [
        LibraryMenuAction(
          icon: Icons.delete_outline,
          label: 'Remove from favorites',
          destructive: true,
          onSelected: () async {
            if (!mounted) return;
            final confirmed = await _showDeleteConfirmation(player);
            if (confirmed == true && mounted) {
              HapticFeedback.mediumImpact();
            }
          },
        ),
      ],
    );
  }

  Future<bool?> _showDeleteConfirmation(
    PlayerStandingModel player, {
    BuildContext? from,
  }) async {
    final confirmed = await showSmoothConfirmDialog(
      context: from ?? context,
      title: 'Remove from favorites?',
      message:
          'Are you sure you want to remove ${storyPlayerOf(player).fullName} from your favorites?',
      confirmText: 'Remove',
      isDangerous: true,
    );
    if (confirmed == true) {
      _removeFavoritePlayer(player);
    }
    return confirmed;
  }
}
