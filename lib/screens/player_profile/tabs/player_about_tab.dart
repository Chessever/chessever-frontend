import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show showGameShareOverlay;
import 'package:chessever2/repository/gamebase/memorial_player.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/player_profile/tabs/memorial_player_about_tab.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/repository/supabase/player_trophies/player_trophies_provider.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_info_row.dart';
import 'package:chessever2/screens/player_profile/widgets/trophy_shelf/trophy_shelf.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:chessever2/screens/player_profile/player_online_profile_stats.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_known_accounts_provider.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart'
    show PrepPhotoSourceMark;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever2/services/fide_photo_service.dart';
import 'package:chessever2/utils/count_label.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:motor/motor.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/eco_openings.dart';
import 'package:chessever2/utils/number_format_utils.dart';
import 'package:chessever2/utils/png_asset.dart';

import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/string_utils.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_button.dart';
import 'package:chessever2/widgets/fullscreen_image_viewer.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:chessever2/widgets/player_photo_credit.dart';
import 'package:chessever2/widgets/scroll_to_top_bus.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:heroine/heroine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/screens/chessboard/utils/legible_ink.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';

/// Callback for updating game filters in a combinable way.
/// Each parameter is optional - only provided parameters are updated,
/// allowing multiple filters to be combined (e.g., Rapid + Win + specific opening).
typedef PlayerGamesOpenCallback =
    void Function({
      GameTimeControlFilter? timeControl,
      GameColorFilter? color,
      GameEcoFilter? eco,
      GameOnlineFilter? online,
      PlayerResultFilter? playerResultFilter,
      String? searchQuery,
      int? gamesTabCueCount,
    });

/// About tab showing comprehensive player information and analytics
class PlayerAboutTab extends ConsumerStatefulWidget {
  const PlayerAboutTab({
    super.key,
    this.fideId,
    required this.playerName,
    this.title,
    this.federation,
    this.fallbackRating,
    this.dataSource = PlayerProfileDataSource.supabase,
    this.gamebasePlayerId,
    this.memorialSourceIdentity,
    this.onOpenGames,
    this.sourcePicker,
    this.sourceAnalysis,
    this.accountOnly = false,
    this.onlineAccount,
    this.downloadedDatabaseDetails,
    this.combinedSources = false,
    this.hasBiography = false,
    this.biographyResolved = true,
    this.memorialStory = false,
  });

  final int? fideId;
  final String playerName;
  final String? title;
  final String? federation;
  final int? fallbackRating;
  final PlayerProfileDataSource dataSource;
  final String? gamebasePlayerId;
  final String? memorialSourceIdentity;
  final PlayerGamesOpenCallback? onOpenGames;
  final Widget? sourcePicker;
  final Widget? sourceAnalysis;
  final bool accountOnly;
  final PrepAccount? onlineAccount;
  final Widget? downloadedDatabaseDetails;
  final bool combinedSources;

  /// When true the About tab is a biography and the trophies live there.
  final bool hasBiography;

  /// False while the biography request is still loading; the shelf waits so
  /// it never appears here first and then moves to the biography tab.
  final bool biographyResolved;

  /// A Memorial player's About page: the life story under the same header.
  /// Without it the page is their Overview, with the numbers.
  final bool memorialStory;

  @override
  ConsumerState<PlayerAboutTab> createState() => _PlayerAboutTabState();
}

class _PlayerAboutTabState extends ConsumerState<PlayerAboutTab>
    with AutomaticKeepAliveClientMixin, ScrollToTopListenerMixin {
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

  GameFilter? _previousFilter;
  double _filterFlashValue = 0.0;

  // Cached TWIC analytics — kept across filter changes so we never show a
  // full-page skeleton when the user adjusts a filter. The thin loading bar
  // in the parent screen already signals the in-flight request.
  PlayerAnalytics? _cachedBaseStats;
  PlayerAnalytics? _cachedOpeningStats;
  PlayerAnalytics? _cachedFilteredStats;

  /// Get the player profile key for provider lookups
  PlayerProfileKey get _playerKey => PlayerProfileKey(
    fideId: widget.fideId,
    playerName: widget.playerName,
    source: widget.dataSource,
    gamebasePlayerId: widget.gamebasePlayerId,
    memorialSourceIdentity: widget.memorialSourceIdentity,
  );

  void _triggerFilterFlash() {
    setState(() => _filterFlashValue = 1.0);
    // Let motor handle the spring back to 0
    Future.delayed(const Duration(milliseconds: 50), () {
      if (mounted) {
        setState(() => _filterFlashValue = 0.0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    // Watch filter state and trigger animation on change
    final gamesState = widget.accountOnly
        ? PlayerProfileGamesState(playerKey: _playerKey)
        : ref.watch(playerProfileGamesKeyProvider(_playerKey));
    final currentFilter = gamesState.filter;
    final hasActiveFilter = currentFilter.hasActiveFilters;

    // Trigger flash animation when any filter changes
    if (_previousFilter != null && _previousFilter != currentFilter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _triggerFilterFlash();
      });
    }
    _previousFilter = currentFilter;

    final profileData = widget.accountOnly
        ? null
        : ref.watch(playerProfileDataKeyProvider(_playerKey)).valueOrNull;
    final sourceFideId = widget.accountOnly
        ? null
        : _playerKey.sourceFideId(profileData);
    final memorialIdentity = widget.memorialSourceIdentity?.trim();
    final memorialOverviewAsync = memorialIdentity?.isNotEmpty == true
        ? ref.watch(memorialPlayerOverviewProvider(memorialIdentity!))
        : null;
    // Only real FIDE players have trophies; account-only and Memorial pages
    // do not.
    final trophyFideId =
        widget.accountOnly ||
            widget.hasBiography ||
            !widget.biographyResolved ||
            memorialIdentity?.isNotEmpty == true
        ? null
        : ((widget.fideId ?? 0) > 0 ? widget.fideId : sourceFideId);
    final databaseAnalysis =
        !widget.accountOnly &&
        widget.sourceAnalysis == null &&
        !widget.memorialStory;
    final canUseTwicStats =
        databaseAnalysis && widget.dataSource == PlayerProfileDataSource.twic;
    // Supabase path still uses prefetched games for analytics; TWIC uses backend stats.
    final gamesAsync = canUseTwicStats || !databaseAnalysis
        ? const AsyncValue<List<GamesTourModel>>.data([])
        : ref.watch(playerGamesDataKeyProvider(_playerKey));
    final twicBaseStatsAsync = canUseTwicStats
        ? ref.watch(
            twicPlayerStatsProvider(
              TwicPlayerStatsRequest(
                playerKey: _playerKey,
                scope: TwicStatsScope.allGames,
              ),
            ),
          )
        : const AsyncValue<PlayerAnalytics?>.data(null);
    final twicOpeningStatsAsync = canUseTwicStats
        ? ref.watch(
            twicPlayerStatsProvider(
              TwicPlayerStatsRequest(
                playerKey: _playerKey,
                scope: TwicStatsScope.filteredIgnoringEco,
              ),
            ),
          )
        : const AsyncValue<PlayerAnalytics?>.data(null);
    final twicFilteredStatsAsync = canUseTwicStats
        ? ref.watch(
            twicPlayerStatsProvider(
              TwicPlayerStatsRequest(
                playerKey: _playerKey,
                scope: TwicStatsScope.filtered,
              ),
            ),
          )
        : const AsyncValue<PlayerAnalytics?>.data(null);

    // Keep caches fresh so filter changes never blank the screen.
    if (canUseTwicStats) {
      final bv = twicBaseStatsAsync.valueOrNull;
      if (bv != null) _cachedBaseStats = bv;
      final ov = twicOpeningStatsAsync.valueOrNull;
      if (ov != null) _cachedOpeningStats = ov;
      final fv = twicFilteredStatsAsync.valueOrNull;
      if (fv != null) _cachedFilteredStats = fv;
    }

    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 20.sp,
      tablet: 32.sp,
    );

    Widget content = RefreshIndicator(
      onRefresh: () async {
        if (widget.accountOnly) {
          final account = widget.onlineAccount;
          if (account?.source == PrepSource.chesscom) {
            ref.invalidate(
              playerChessComStatsProvider(account!.username.toLowerCase()),
            );
          } else if (account?.source == PrepSource.lichess) {
            ref.invalidate(
              playerLichessSummaryProvider(account!.username.toLowerCase()),
            );
          }
          return;
        }
        if (sourceFideId != null) {
          ref.invalidate(prepPlayerAccountsProvider(sourceFideId));
        }
        ref.invalidate(playerProfileDataKeyProvider(_playerKey));
        ref.invalidate(playerGamesDataKeyProvider(_playerKey));
        if ((trophyFideId ?? 0) > 0) {
          ref.invalidate(playerTrophiesProvider(trophyFideId!));
        }
        if (memorialIdentity?.isNotEmpty == true) {
          ref.invalidate(memorialPlayerOverviewProvider(memorialIdentity!));
        }
        if (canUseTwicStats) {
          ref.invalidate(
            twicPlayerStatsProvider(
              TwicPlayerStatsRequest(
                playerKey: _playerKey,
                scope: TwicStatsScope.allGames,
              ),
            ),
          );
          ref.invalidate(
            twicPlayerStatsProvider(
              TwicPlayerStatsRequest(
                playerKey: _playerKey,
                scope: TwicStatsScope.filteredIgnoringEco,
              ),
            ),
          );
          ref.invalidate(
            twicPlayerStatsProvider(
              TwicPlayerStatsRequest(
                playerKey: _playerKey,
                scope: TwicStatsScope.filtered,
              ),
            ),
          );
        }
      },
      color: context.colors.textPrimary,
      backgroundColor: context.colors.surface,
      child: SingleChildScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: 16.h,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Player header with photo and ratings
            _PlayerHeaderSection(
              fideId: widget.fideId,
              playerName: widget.playerName,
              title: widget.title,
              federation: widget.federation,
              profileData: profileData,
              accountOnly: widget.accountOnly,
              fallbackRating: widget.fallbackRating,
              dataSource: widget.dataSource,
              gamebasePlayerId: widget.gamebasePlayerId,
              memorialSourceIdentity: widget.memorialSourceIdentity,
              onOpenGames: widget.onOpenGames,
              onlineAccount: widget.onlineAccount,
              combinedSources: widget.combinedSources,
            ),

            if (widget.sourcePicker case final picker?) ...[
              SizedBox(height: 8.h),
              picker,
              if (databaseAnalysis && sourceFideId != null)
                PlayerAccountLookupStatus(fideId: sourceFideId),
            ],
            if ((trophyFideId ?? 0) > 0)
              PlayerTrophyShelfCard(
                fideId: trophyFideId!,
                padding: EdgeInsets.only(top: 16.h),
              ),
            SizedBox(height: 24.h),

            if (memorialOverviewAsync?.valueOrNull case final overview?
                when !widget.memorialStory &&
                    overview.history?.points.isNotEmpty == true) ...[
              MemorialRatingsCard(overview: overview),
              SizedBox(height: 24.h),
            ],

            if (memorialOverviewAsync != null && widget.memorialStory) ...[
              memorialOverviewAsync.when(
                data: (overview) => overview == null
                    ? const _MemorialKnowledgeState(
                        message: 'Historical profile details are unavailable.',
                      )
                    : MemorialPlayerKnowledge(
                        overview: overview,
                        fallbackName: widget.playerName,
                      ),
                loading: () => const _MemorialKnowledgeState(
                  message: 'Loading historical profile...',
                  loading: true,
                ),
                error: (_, _) => const _MemorialKnowledgeState(
                  message: 'Historical profile details are unavailable.',
                ),
              ),
              SizedBox(height: 24.h),
            ] else
            // Only the selected game pool contributes to this section.
            if (widget.sourceAnalysis case final sourceAnalysis?)
              sourceAnalysis
            else if (canUseTwicStats)
              _buildTwicAnalyticsSection(
                gamesState: gamesState,
                currentFilter: currentFilter,
                hasActiveFilter: hasActiveFilter,
                twicBaseStatsAsync: twicBaseStatsAsync,
                twicOpeningStatsAsync: twicOpeningStatsAsync,
                twicFilteredStatsAsync: twicFilteredStatsAsync,
                cachedBase: _cachedBaseStats,
                cachedOpening: _cachedOpeningStats,
                cachedFiltered: _cachedFilteredStats,
              )
            else
              gamesAsync.when(
                data: (allGames) {
                  if (allGames.isEmpty) {
                    return _withDownloadDetails(_buildNoGamesMessage());
                  }

                  // Base analytics from ALL games (stable list for opening repertoire)
                  final baseAnalyticsRequest = PlayerAnalyticsRequest(
                    fideId: widget.fideId,
                    playerName: widget.playerName,
                    games: allGames,
                  );
                  final baseOpeningAnalytics = ref.watch(
                    playerAnalyticsProvider(baseAnalyticsRequest),
                  );

                  // Filter for opening repertoire: exclude ECO filter (you SELECT from this list)
                  final filterForOpenings = currentFilter.copyWith(
                    eco: GameEcoFilter.all,
                  );
                  final effectiveFilterForOpenings =
                      playerProfileEffectiveFilter(filterForOpenings);
                  final gamesForOpenings =
                      playerProfileHasStructuredFilters(filterForOpenings)
                      ? GameFilterHelper.applyFilter(
                          allGames,
                          effectiveFilterForOpenings,
                        )
                      : allGames;

                  // Filter for other stats: use full filter including ECO
                  final effectiveCurrentFilter = playerProfileEffectiveFilter(
                    currentFilter,
                  );
                  final filteredGames =
                      playerProfileHasStructuredFilters(currentFilter)
                      ? GameFilterHelper.applyFilter(
                          allGames,
                          effectiveCurrentFilter,
                        )
                      : allGames;

                  // Show empty state if no games match filter (but only for non-ECO filters)
                  if (gamesForOpenings.isEmpty &&
                      playerProfileHasStructuredFilters(filterForOpenings)) {
                    return _withDownloadDetails(
                      _buildNoGamesForFilterMessage(filterForOpenings),
                    );
                  }

                  // Analytics for opening repertoire (without ECO filter) - used to determine active openings
                  final openingAnalyticsRequest = PlayerAnalyticsRequest(
                    fideId: widget.fideId,
                    playerName: widget.playerName,
                    games: gamesForOpenings,
                  );
                  final openingAnalytics = ref.watch(
                    playerAnalyticsProvider(openingAnalyticsRequest),
                  );

                  // Analytics for other stats (with full filter)
                  final analyticsRequest = PlayerAnalyticsRequest(
                    fideId: widget.fideId,
                    playerName: widget.playerName,
                    games: filteredGames,
                  );
                  final analytics = ref.watch(
                    playerAnalyticsProvider(analyticsRequest),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Filter active indicator — AnimatedSize prevents scroll jump
                      AnimatedSize(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeInOut,
                        alignment: Alignment.topCenter,
                        clipBehavior: Clip.hardEdge,
                        child: hasActiveFilter
                            ? Padding(
                                padding: EdgeInsets.only(bottom: 16.h),
                                child: _FilterActiveBanner(
                                  filter: currentFilter,
                                  totalGames: allGames.length,
                                  filteredGames: filteredGames.length,
                                  showFormat:
                                      widget.dataSource ==
                                      PlayerProfileDataSource.twic,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),

                      // Overall statistics
                      _OverallStatsSection(
                        resultStats: analytics.resultStats,
                        avgOpponentRating: analytics.avgOpponentRating,
                        currentResultFilter: gamesState.playerResultFilter,
                        onOpenGames: widget.onOpenGames,
                      ),

                      SizedBox(height: 24.h),

                      // Color performance
                      _ColorPerformanceSection(
                        colorStats: analytics.colorStats,
                        currentColorFilter: gamesState.filter.color,
                        onOpenGames: widget.onOpenGames,
                      ),

                      SizedBox(height: 24.h),

                      // Recent form
                      if (analytics.recentForm.isNotEmpty) ...[
                        _RecentFormSection(
                          form: analytics.recentForm,
                          recentGames: _getRecentCompletedGames(
                            filteredGames,
                            widget.fideId,
                            widget.playerName,
                          ),
                          dataSource: widget.dataSource,
                          onOpenGames: widget.onOpenGames,
                        ),
                        SizedBox(height: 24.h),
                      ],

                      // Opening repertoire - base stats for stable list, filtered for active/inactive
                      if (baseOpeningAnalytics.openingStats.isNotEmpty)
                        _OpeningRepertoireSection(
                          baseOpeningStats: baseOpeningAnalytics.openingStats,
                          baseOpeningStatsWhite:
                              baseOpeningAnalytics.openingStatsWhite,
                          baseOpeningStatsBlack:
                              baseOpeningAnalytics.openingStatsBlack,
                          filteredOpeningStats: openingAnalytics.openingStats,
                          filteredOpeningStatsWhite:
                              openingAnalytics.openingStatsWhite,
                          filteredOpeningStatsBlack:
                              openingAnalytics.openingStatsBlack,
                          colorStats: baseOpeningAnalytics.colorStats,
                          hasNonEcoFilters: filterForOpenings.hasActiveFilters,
                          playerKey: _playerKey,
                          onOpenGames: widget.onOpenGames,
                        ),

                      SizedBox(height: 24.h),
                      if (widget.downloadedDatabaseDetails
                          case final details?) ...[
                        details,
                        SizedBox(height: 24.h),
                      ],
                    ],
                  );
                },
                loading: () => _buildLoadingAnalytics(),
                error: (error, _) => _buildErrorMessage(userFacingError(error)),
              ),
          ],
        ),
      ),
    );

    // Cap the width on tablets (contentMaxWidth is unbounded on phones). The
    // wrapper is always present so folding or unfolding an iPhone Duo between
    // phone and tablet widths keeps the same tree, and the list keeps its
    // scroll position instead of remounting at the top.
    content = Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ResponsiveHelper.contentMaxWidth),
        child: SizedBox.expand(child: content),
      ),
    );

    // Wrap with motor-powered filter flash overlay
    return Stack(
      children: [
        // Main content with subtle scale when filter active
        SingleMotionBuilder(
          motion: const CupertinoMotion.smooth(),
          value: hasActiveFilter ? 1.0 : 0.0,
          builder: (context, filterProgress, _) {
            return content;
          },
        ),
        // Filter flash overlay - elegant wave effect
        Positioned.fill(
          child: IgnorePointer(
            child: SingleMotionBuilder(
              motion: const CupertinoMotion.bouncy(),
              value: _filterFlashValue,
              builder: (context, flashValue, _) {
                if (flashValue < 0.01) {
                  return const SizedBox.shrink();
                }

                // Wave effect - flash sweeps down then fades
                final waveProgress = flashValue;
                final opacity = waveProgress * 0.35;

                return ShaderMask(
                  shaderCallback: (bounds) {
                    return LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: 1.0),
                        Colors.white.withValues(alpha: 0.6),
                        Colors.transparent,
                      ],
                      stops: [
                        0.0,
                        0.3 + (waveProgress * 0.2),
                        0.5 + (waveProgress * 0.3),
                      ],
                    ).createShader(bounds);
                  },
                  blendMode: BlendMode.dstIn,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          kPrimaryColor.withValues(alpha: opacity),
                          kPrimaryColor.withValues(alpha: opacity * 0.7),
                          kPrimaryColor.withValues(alpha: opacity * 0.3),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNoGamesMessage() {
    return Container(
      padding: EdgeInsets.all(24.sp),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12.br),
      ),
      child: Column(
        children: [
          Icon(
            Icons.sports_esports_outlined,
            size: 48.ic,
            color: context.textInk(0.4),
          ),
          SizedBox(height: 12.h),
          Text(
            'No games found',
            style: AppTypography.textMdMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          SizedBox(height: 4.h),
          Text(
            'Analytics will appear when games are available',
            style: AppTypography.textSmRegular.copyWith(
              color: context.textInk(0.6),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildNoGamesForFilterMessage(GameFilter filter) {
    const filterRedColor = Color(0xFFEF4444);

    // Build filter description
    final parts = <String>[];
    if (filter.timeControl != GameTimeControlFilter.all) {
      parts.add(filter.timeControl.displayText);
    }
    if (filter.color != GameColorFilter.all) {
      parts.add(filter.color == GameColorFilter.white ? 'White' : 'Black');
    }
    if (!filter.eco.isAll) {
      parts.add(filter.eco.displayText);
    }
    final filterName = parts.isNotEmpty ? parts.join(' + ') : 'matching';

    return Container(
      padding: EdgeInsets.all(24.sp),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12.br),
      ),
      child: Column(
        children: [
          Icon(
            Icons.filter_alt_outlined,
            size: 48.ic,
            color: context.isLightTheme
                ? context.colors.danger
                : filterRedColor.withValues(alpha: 0.6),
          ),
          SizedBox(height: 12.h),
          Text(
            'No $filterName games',
            style: AppTypography.textMdMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          SizedBox(height: 4.h),
          Text(
            'No games match the current filters.\nTap filter cards again to clear them.',
            style: AppTypography.textSmRegular.copyWith(
              color: context.textInk(0.6),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingAnalytics() {
    return Column(
          children: List.generate(
            3,
            (index) => Container(
              margin: EdgeInsets.only(bottom: 16.h),
              height: 120.h,
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(12.br),
              ),
            ),
          ),
        )
        .animate(onPlay: (c) => c.repeat())
        .shimmer(
          duration: 1500.ms,
          color: context.colors.textPrimary.withValues(alpha: 0.1),
        );
  }

  Widget _buildErrorMessage(String error) {
    return Container(
      padding: EdgeInsets.all(24.sp),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12.br),
      ),
      child: Column(
        children: [
          Icon(
            Icons.error_outline,
            size: 48.ic,
            color: context.colors.danger.withValues(alpha: 0.7),
          ),
          SizedBox(height: 12.h),
          Text(
            'Failed to load analytics',
            style: AppTypography.textMdMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
          SizedBox(height: 4.h),
          Text(
            error,
            style: AppTypography.textSmRegular.copyWith(
              color: context.textInk(0.6),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _withDownloadDetails(Widget state) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      state,
      if (widget.downloadedDatabaseDetails case final details?) ...[
        SizedBox(height: 24.h),
        details,
      ],
    ],
  );

  Widget _buildTwicAnalyticsSection({
    required PlayerProfileGamesState gamesState,
    required GameFilter currentFilter,
    required bool hasActiveFilter,
    required AsyncValue<PlayerAnalytics?> twicBaseStatsAsync,
    required AsyncValue<PlayerAnalytics?> twicOpeningStatsAsync,
    required AsyncValue<PlayerAnalytics?> twicFilteredStatsAsync,
    required PlayerAnalytics? cachedBase,
    required PlayerAnalytics? cachedOpening,
    required PlayerAnalytics? cachedFiltered,
  }) {
    // Fall back to the last cached value while a new request is in-flight so
    // we never blank the screen on a filter change. The thin loading bar in
    // the parent already signals the pending request to the user.
    final baseAnalytics = twicBaseStatsAsync.valueOrNull ?? cachedBase;
    final openingAnalytics = twicOpeningStatsAsync.valueOrNull ?? cachedOpening;
    final analytics = twicFilteredStatsAsync.valueOrNull ?? cachedFiltered;

    final anyStatsLoading =
        twicBaseStatsAsync.isLoading ||
        twicOpeningStatsAsync.isLoading ||
        twicFilteredStatsAsync.isLoading;
    final statsError =
        twicBaseStatsAsync.error ??
        twicOpeningStatsAsync.error ??
        twicFilteredStatsAsync.error;

    final allStatsMissing =
        baseAnalytics == null && openingAnalytics == null && analytics == null;
    final allScopesResolvedToValue =
        twicBaseStatsAsync.hasValue &&
        twicOpeningStatsAsync.hasValue &&
        twicFilteredStatsAsync.hasValue;

    // Only show the full skeleton on the very first load (no cached data yet).
    if (anyStatsLoading && allStatsMissing) {
      return _withDownloadDetails(_buildLoadingAnalytics());
    }

    // Prevent "No games found" flicker while scope providers are still resolving.
    if (allStatsMissing && !allScopesResolvedToValue && statsError == null) {
      return _withDownloadDetails(_buildLoadingAnalytics());
    }

    if (statsError != null &&
        baseAnalytics == null &&
        openingAnalytics == null &&
        analytics == null) {
      return _withDownloadDetails(
        _buildErrorMessage(userFacingError(statsError)),
      );
    }

    final base = baseAnalytics ?? analytics ?? openingAnalytics;
    final opening = openingAnalytics ?? analytics ?? baseAnalytics;
    final filtered = analytics ?? openingAnalytics ?? baseAnalytics;

    if (base == null || opening == null || filtered == null) {
      return _withDownloadDetails(_buildNoGamesMessage());
    }

    final filterForOpenings = currentFilter.copyWith(eco: GameEcoFilter.all);
    final filteredGames = gamesState.filteredGames;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          clipBehavior: Clip.hardEdge,
          child: hasActiveFilter
              ? Padding(
                  padding: EdgeInsets.only(bottom: 16.h),
                  child: _FilterActiveBanner(
                    filter: currentFilter,
                    totalGames: base.resultStats.totalGames,
                    filteredGames: filtered.resultStats.totalGames,
                    showFormat: true,
                  ),
                )
              : const SizedBox.shrink(),
        ),
        _OverallStatsSection(
          resultStats: base.resultStats,
          avgOpponentRating: base.avgOpponentRating,
          currentResultFilter: gamesState.playerResultFilter,
          onOpenGames: widget.onOpenGames,
        ),
        SizedBox(height: 24.h),
        _ColorPerformanceSection(
          colorStats: base.colorStats,
          currentColorFilter: gamesState.filter.color,
          onOpenGames: widget.onOpenGames,
        ),
        SizedBox(height: 24.h),
        if (filtered.recentForm.isNotEmpty && filteredGames.isNotEmpty) ...[
          _RecentFormSection(
            form: filtered.recentForm,
            recentGames: _getRecentCompletedGames(
              filteredGames,
              widget.fideId,
              widget.playerName,
            ),
            dataSource: widget.dataSource,
            onOpenGames: widget.onOpenGames,
          ),
          SizedBox(height: 24.h),
        ],
        if (base.openingStats.isNotEmpty)
          _OpeningRepertoireSection(
            baseOpeningStats: base.openingStats,
            baseOpeningStatsWhite: base.openingStatsWhite,
            baseOpeningStatsBlack: base.openingStatsBlack,
            filteredOpeningStats: opening.openingStats,
            filteredOpeningStatsWhite: opening.openingStatsWhite,
            filteredOpeningStatsBlack: opening.openingStatsBlack,
            colorStats: base.colorStats,
            hasNonEcoFilters: filterForOpenings.hasActiveFilters,
            playerKey: _playerKey,
            onOpenGames: widget.onOpenGames,
          ),
        SizedBox(height: 24.h),
        if (widget.downloadedDatabaseDetails case final details?) ...[
          details,
          SizedBox(height: 24.h),
        ],
      ],
    );
  }
}

/// Get the recent completed games for a player (matches the recent form)
List<GamesTourModel> _getRecentCompletedGames(
  List<GamesTourModel> games,
  int? targetFideId,
  String targetPlayerName,
) {
  final normalizedTargetName = _normalizeName(targetPlayerName);
  final completedGames = <GamesTourModel>[];

  for (final game in games) {
    // Determine if target player is in this game
    bool isTargetWhite = game.whitePlayer.fideId == targetFideId;
    bool isTargetBlack = game.blackPlayer.fideId == targetFideId;

    // If fideId matching failed, try name matching
    if (!isTargetWhite && !isTargetBlack) {
      final whiteNameNormalized = _normalizeName(game.whitePlayer.name);
      final blackNameNormalized = _normalizeName(game.blackPlayer.name);
      isTargetWhite = whiteNameNormalized == normalizedTargetName;
      isTargetBlack = blackNameNormalized == normalizedTargetName;
    }

    if (!isTargetWhite && !isTargetBlack) continue;

    // Only include completed games
    final isWhiteWin = game.gameStatus == GameStatus.whiteWins;
    final isBlackWin = game.gameStatus == GameStatus.blackWins;
    final isDraw = game.gameStatus == GameStatus.draw;
    final isCompleted = isWhiteWin || isBlackWin || isDraw;

    if (isCompleted) {
      completedGames.add(game);
      if (completedGames.length >= 10) break;
    }
  }

  return completedGames;
}

/// Normalize player name for comparison
String _normalizeName(String name) {
  final trimmed = name.trim().toLowerCase();
  if (trimmed.contains(',')) {
    final parts = trimmed.split(',');
    if (parts.length >= 2) {
      return '${parts[1].trim()} ${parts[0].trim()}';
    }
  }
  return trimmed;
}

/// Filter active banner showing which time control filter is applied
class _FilterActiveBanner extends StatelessWidget {
  const _FilterActiveBanner({
    required this.filter,
    required this.totalGames,
    required this.filteredGames,
    this.showFormat = true,
  });

  final GameFilter filter;
  final int totalGames;
  final int filteredGames;
  final bool showFormat;

  static const _filterRedColor = Color(0xFFEF4444);

  String _buildFilterDescription() {
    final parts = <String>[];

    if (filter.timeControl != GameTimeControlFilter.all) {
      parts.add(filter.timeControl.displayText);
    }
    if (filter.color != GameColorFilter.all) {
      parts.add(filter.color == GameColorFilter.white ? 'White' : 'Black');
    }
    if (showFormat && filter.online != GameOnlineFilter.all) {
      parts.add(filter.online.displayText);
    }
    if (!filter.eco.isAll) {
      parts.add(filter.eco.displayText);
    }

    if (parts.isEmpty) return 'Filtered games';
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: _filterRedColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10.br),
        border: Border.all(
          color: _filterRedColor.withValues(alpha: 0.4),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 8.w,
            height: 8.w,
            decoration: const BoxDecoration(
              color: _filterRedColor,
              shape: BoxShape.circle,
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              _buildFilterDescription(),
              style: AppTypography.textSmMedium.copyWith(
                color: context.colors.textPrimary,
              ),
            ),
          ),
          Text(
            '$filteredGames of $totalGames',
            style: AppTypography.textXsMedium.copyWith(
              color: context.colors.textPrimary.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _MemorialKnowledgeState extends StatelessWidget {
  const _MemorialKnowledgeState({required this.message, this.loading = false});

  final String message;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading) ...[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 1.5),
            ),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Text(
              message,
              style: AppTypography.textSmRegular.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Player header with photo and rating cards
class _PlayerHeaderSection extends ConsumerStatefulWidget {
  const _PlayerHeaderSection({
    this.fideId,
    required this.playerName,
    this.title,
    this.federation,
    this.profileData,
    this.fallbackRating,
    required this.dataSource,
    this.gamebasePlayerId,
    this.memorialSourceIdentity,
    this.onOpenGames,
    this.onlineAccount,
    this.accountOnly = false,
    this.combinedSources = false,
  });

  final int? fideId;
  final String playerName;
  final String? title;
  final String? federation;
  final PlayerProfileData? profileData;
  final PrepAccount? onlineAccount;
  final bool accountOnly;
  final bool combinedSources;
  final int? fallbackRating;
  final PlayerProfileDataSource dataSource;
  final String? gamebasePlayerId;
  final String? memorialSourceIdentity;
  final PlayerGamesOpenCallback? onOpenGames;

  @override
  ConsumerState<_PlayerHeaderSection> createState() =>
      _PlayerHeaderSectionState();
}

class _PlayerHeaderSectionState extends ConsumerState<_PlayerHeaderSection> {
  Future<String?>? _photoFuture;

  @override
  void initState() {
    super.initState();
    _configurePhotoFuture();
  }

  @override
  void didUpdateWidget(covariant _PlayerHeaderSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fideId != widget.fideId ||
        oldWidget.playerName != widget.playerName ||
        oldWidget.memorialSourceIdentity != widget.memorialSourceIdentity) {
      _configurePhotoFuture();
    }
  }

  void _configurePhotoFuture() {
    final memorialUrl = memorialPlayerPhotoUrl(
      playerName: widget.playerName,
      sourceIdentity: widget.memorialSourceIdentity,
    );
    final fideId = widget.fideId;
    final identity = widget.memorialSourceIdentity?.trim();
    _photoFuture = () async {
      if (fideId == null || fideId <= 0) return memorialUrl;
      // Memorial identities can be synthetic or belong to a reused FIDE ID.
      // Keep their existing image unless the reviewed portrait is for them.
      if (identity != null &&
          identity.isNotEmpty &&
          (identity != '$fideId' ||
              !await PlayerPhotoCredit.hasReviewedPortrait(fideId))) {
        return memorialUrl;
      }
      return await FidePhotoService.getPhotoUrlOrNull('$fideId') ?? memorialUrl;
    }();
  }

  @override
  Widget build(BuildContext context) {
    final initials = getPlayerInitials(widget.playerName);
    final effectiveFederation =
        (widget.profileData?.federation?.trim().isNotEmpty ?? false)
        ? widget.profileData!.federation!.trim()
        : (widget.federation?.trim() ?? '');
    final effectiveTitle =
        (widget.profileData?.title?.trim().isNotEmpty ?? false)
        ? widget.profileData!.title!.trim()
        : (widget.title?.trim() ?? '');

    // Use profile data ratings, fallback to the rating passed from search/navigation
    final classicalRating =
        widget.profileData?.classicalRating ?? widget.fallbackRating;
    final rapidRating = widget.profileData?.rapidRating;
    final blitzRating = widget.profileData?.blitzRating;
    final isMemorial = widget.memorialSourceIdentity?.trim().isNotEmpty == true;
    final displayFideId = (widget.profileData?.fideId ?? 0) > 0
        ? widget.profileData!.fideId
        : widget.fideId;

    // Get current time control filter to show selected state
    final playerKey = PlayerProfileKey(
      fideId: widget.fideId,
      playerName: widget.playerName,
      source: widget.dataSource,
      gamebasePlayerId: widget.gamebasePlayerId,
      memorialSourceIdentity: widget.memorialSourceIdentity,
    );
    final currentTimeControl = widget.accountOnly
        ? GameTimeControlFilter.all
        : ref
              .watch(playerProfileGamesKeyProvider(playerKey))
              .filter
              .timeControl;
    final account = widget.onlineAccount;
    final online = account?.source.online == true;
    final handle = account?.username.toLowerCase();
    final comStats = account?.source == PrepSource.chesscom && handle != null
        ? ref.watch(playerChessComStatsProvider(handle)).valueOrNull
        : null;
    final lichessStats = account?.source == PrepSource.lichess && handle != null
        ? ref.watch(playerLichessSummaryProvider(handle)).valueOrNull
        : null;
    int? onlineRating(String speed) =>
        comStats?[speed]?.rating ??
        lichessStats?[speed]?.rating ??
        account?.ratings[speed];

    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Player avatar
            _buildAvatar(initials, effectiveTitle),

            SizedBox(width: 16.w),

            // Rating cards
            Expanded(
              child: online
                  ? Row(
                      children: [
                        for (final (i, speed) in const [
                          'rapid',
                          'blitz',
                          'bullet',
                        ].indexed) ...[
                          if (i > 0) SizedBox(width: 6.w),
                          Expanded(
                            child: _RatingCard(
                              icon: _PlatformRatingGlyph(
                                source: account!.source,
                                speed: speed,
                              ),
                              label: speedLabel(speed),
                              fitLabel: 'Bullet',
                              rating: onlineRating(speed),
                            ),
                          ),
                        ],
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: _RatingCard(
                            icon: const _ChessEverRatingGlyph(
                              PngAsset.classicalIcon,
                            ),
                            label: isMemorial ? 'Peak classical' : 'Classical',
                            fitLabel: isMemorial
                                ? 'Peak classical'
                                : 'Classical',
                            rating: classicalRating,
                            isSelected:
                                currentTimeControl ==
                                GameTimeControlFilter.classical,
                            onTap: () {
                              // Toggle: if already selected, clear filter; otherwise apply
                              final newTimeControl =
                                  currentTimeControl ==
                                      GameTimeControlFilter.classical
                                  ? GameTimeControlFilter.all
                                  : GameTimeControlFilter.classical;
                              widget.onOpenGames?.call(
                                timeControl: newTimeControl,
                                gamesTabCueCount:
                                    newTimeControl ==
                                        GameTimeControlFilter.classical
                                    ? (widget.profileData?.classicalGames ?? 0)
                                    : 0,
                              );
                            },
                          ),
                        ),
                        SizedBox(width: 6.w),
                        Expanded(
                          child: _RatingCard(
                            icon: const _ChessEverRatingGlyph(
                              PngAsset.rapidIcon,
                            ),
                            label: isMemorial ? 'Peak rapid' : 'Rapid',
                            fitLabel: isMemorial
                                ? 'Peak classical'
                                : 'Classical',
                            rating: rapidRating,
                            isSelected:
                                currentTimeControl ==
                                GameTimeControlFilter.rapid,
                            onTap: () {
                              // Toggle: if already selected, clear filter; otherwise apply
                              final newTimeControl =
                                  currentTimeControl ==
                                      GameTimeControlFilter.rapid
                                  ? GameTimeControlFilter.all
                                  : GameTimeControlFilter.rapid;
                              widget.onOpenGames?.call(
                                timeControl: newTimeControl,
                                gamesTabCueCount:
                                    newTimeControl ==
                                        GameTimeControlFilter.rapid
                                    ? (widget.profileData?.rapidGames ?? 0)
                                    : 0,
                              );
                            },
                          ),
                        ),
                        SizedBox(width: 6.w),
                        Expanded(
                          child: _RatingCard(
                            icon: const _ChessEverRatingGlyph(
                              PngAsset.blitzIcon,
                            ),
                            label: isMemorial ? 'Peak blitz' : 'Blitz',
                            fitLabel: isMemorial
                                ? 'Peak classical'
                                : 'Classical',
                            rating: blitzRating,
                            isSelected:
                                currentTimeControl ==
                                GameTimeControlFilter.blitz,
                            onTap: () {
                              // Toggle: if already selected, clear filter; otherwise apply
                              final newTimeControl =
                                  currentTimeControl ==
                                      GameTimeControlFilter.blitz
                                  ? GameTimeControlFilter.all
                                  : GameTimeControlFilter.blitz;
                              widget.onOpenGames?.call(
                                timeControl: newTimeControl,
                                gamesTabCueCount:
                                    newTimeControl ==
                                        GameTimeControlFilter.blitz
                                    ? (widget.profileData?.blitzGames ?? 0)
                                    : 0,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),

        if (!widget.accountOnly) SizedBox(height: 16.h),

        if (widget.combinedSources && !widget.accountOnly)
          Text(
            'FIDE ratings · not combined',
            style: AppTypography.textXsRegular,
          ),
        if (!widget.accountOnly)
          PlayerProfileInfoRow(
            fideId: displayFideId,
            federation: effectiveFederation,
            isMemorial: isMemorial,
          ),
      ],
    );
  }

  Widget _buildAvatar(String initials, String effectiveTitle) {
    // A Memorial player has this header on two tabs, so each has its own tag.
    final heroTag =
        'player_avatar_profile_${widget.fideId ?? widget.playerName}_'
        '${identityHashCode(this)}';

    return FutureBuilder<String?>(
      future: _photoFuture,
      builder: (context, snapshot) {
        final account = widget.onlineAccount;
        final accountPhoto = widget.accountOnly
            ? account?.avatarUrl?.trim()
            : null;
        final fromAccount = accountPhoto != null && accountPhoto.isNotEmpty;
        final photoUrl = fromAccount ? accountPhoto : snapshot.data;

        return GestureDetector(
          onTap: () {
            showPlayerAvatarFullscreen(
              context: context,
              photoUrl: photoUrl,
              initials: initials,
              heroTag: heroTag,
              title: effectiveTitle.isNotEmpty ? effectiveTitle : null,
            );
          },
          child: Heroine(
            tag: heroTag,
            motion: const CupertinoMotion.smooth(),
            flightShuttleBuilder: const FadeShuttleBuilder(),
            child: PrepPhotoSourceMark(
              // Only a Chess.com account carries a photo of its own; a
              // Lichess account's portrait is the player's FIDE photo.
              source: fromAccount && account?.source == PrepSource.chesscom
                  ? PrepSource.chesscom
                  : null,
              child: PlayerInitialsAvatar(
                photoUrl: photoUrl,
                initials: initials,
                size: 110.w,
                borderRadius: 12.br,
                title: effectiveTitle.isNotEmpty ? effectiveTitle : null,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ChessEverRatingGlyph extends StatelessWidget {
  const _ChessEverRatingGlyph(this.asset);
  final String asset;

  @override
  Widget build(BuildContext context) =>
      Image.asset(TimeControlGlyph.resolve(asset, light: context.isLightTheme));
}

class _PlatformRatingGlyph extends StatelessWidget {
  const _PlatformRatingGlyph({required this.source, required this.speed});
  final PrepSource source;
  final String speed;

  // Original Time Control Icons from Chess.com's public brand resources.
  // Reference the provider-hosted artwork rather than redistributing it.
  static const _chessComIcons = {
    'rapid': 'php5lccpvn3i2019nriIgq.png',
    'blitz': 'phpqv0htr2hnkmra8zZTGt.png',
    'bullet': 'phpn1qmvqpr2fucfKecPRp.png',
  };

  @override
  Widget build(BuildContext context) {
    if (source == PrepSource.chesscom) {
      final file = _chessComIcons[speed];
      if (file == null) return const SizedBox.shrink();
      return Image.network(
        'https://images.chesscomfiles.com/uploads/v1/images_users/tiny_mce/Wind/$file',
        key: ValueKey('rating_glyph_chesscom_$speed'),
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        // Offline ratings remain legible without mismatched ChessEver art.
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return ExcludeSemantics(
      child: SvgPicture.asset(
        'assets/svgs/rating_lichess_$speed.svg',
        key: ValueKey('rating_glyph_lichess_$speed'),
      ),
    );
  }
}

/// Rating card widget with motor animations and selection state
/// Chess-themed: smooth like a piece sliding into position
class _RatingCard extends StatefulWidget {
  const _RatingCard({
    required this.icon,
    required this.label,
    this.fitLabel,
    this.rating,
    this.onTap,
    this.isSelected = false,
  });

  final Widget icon;
  final String label;

  /// The longest label in the row. Every card sizes its label to fit this
  /// one, so the three labels shrink together and keep one size.
  final String? fitLabel;
  final int? rating;
  final VoidCallback? onTap;
  final bool isSelected;

  @override
  State<_RatingCard> createState() => _RatingCardState();
}

class _RatingCardState extends State<_RatingCard> {
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: widget.onTap != null,
      selected: widget.isSelected,
      label: '${widget.label} rating ${widget.rating ?? 'not recorded'}',
      child: SingleMotionBuilder(
        motion: const CupertinoMotion.snappy(),
        value: widget.isSelected ? 1.0 : 0.0,
        builder: (context, selectProgress, _) {
          final bgColor = Color.lerp(
            context.colors.surface,
            context.colors.surfaceRecessed,
            selectProgress,
          )!;
          final borderColor = Color.lerp(
            Colors.transparent,
            context.colors.textPrimary.withValues(alpha: 0.22),
            selectProgress,
          )!;
          final labelColor = Color.lerp(
            context.colors.textPrimaryMuted,
            context.colors.textPrimary,
            selectProgress,
          )!;

          return InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(10.br),
            child: Container(
              // Everything inside is centred, so the side inset only decides
              // how much room the label gets: 3.sp keeps 'Classical' at full
              // size on a 393dp phone while it still clears the rounded edge.
              padding: EdgeInsets.symmetric(horizontal: 3.sp, vertical: 9.sp),
              // A floor, not a fixed height: at 360dp / 1.3x text a pinned
              // height let the column spill over the avatar's title ribbon.
              constraints: BoxConstraints(minHeight: 110.w),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(10.br),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(width: 20.w, height: 20.h, child: widget.icon),
                  SizedBox(height: 5.h),
                  // One line each, shrunk to fit: 'Classical' and a
                  // four-digit rating must never break mid-word. The label
                  // takes the scale the row's longest label needs, so
                  // 'Rapid' and 'Blitz' never sit larger than 'Classical'.
                  LayoutBuilder(
                    builder: (context, box) {
                      final style = AppTypography.textXsMedium.copyWith(
                        color: labelColor,
                        fontSize: 10.sp,
                        height: 1.1,
                      );
                      var scale = 1.0;
                      final reference = widget.fitLabel;
                      if (reference != null && box.maxWidth.isFinite) {
                        final painter = TextPainter(
                          text: TextSpan(text: reference, style: style),
                          textDirection: TextDirection.ltr,
                          textScaler: MediaQuery.textScalerOf(context),
                          maxLines: 1,
                        )..layout();
                        final width = painter.width;
                        painter.dispose();
                        if (width > box.maxWidth && width > 0) {
                          scale = box.maxWidth / width;
                        }
                      }
                      return FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: style.copyWith(
                            fontSize: style.fontSize! * scale,
                          ),
                        ),
                      );
                    },
                  ),
                  SizedBox(height: 4.h),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.rating?.toString() ?? '-',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.textLgBold.copyWith(
                        color: context.colors.textPrimary,
                      ),
                    ),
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

/// Overall statistics for the database pool.
class _OverallStatsSection extends StatelessWidget {
  const _OverallStatsSection({
    required this.resultStats,
    required this.avgOpponentRating,
    required this.currentResultFilter,
    this.onOpenGames,
  });

  final ResultStatistics resultStats;
  final int avgOpponentRating;
  final PlayerResultFilter currentResultFilter;
  final PlayerGamesOpenCallback? onOpenGames;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Overall Performance',
          style: AppTypography.textSmBold.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
        SizedBox(height: 12.h),
        Container(
          padding: EdgeInsets.all(16.sp),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(12.br),
          ),
          child: Column(
            children: [
              // Win/Draw/Loss percentages
              Row(
                children: [
                  _StatBox(
                    label: 'Win Rate',
                    value: '${(resultStats.winRate * 100).toStringAsFixed(1)}%',
                    color: context.colors.successStrong,
                    isSelected: currentResultFilter == PlayerResultFilter.win,
                    onTap: () {
                      // Toggle: if already selected, clear filter; otherwise apply
                      final newFilter =
                          currentResultFilter == PlayerResultFilter.win
                          ? PlayerResultFilter.all
                          : PlayerResultFilter.win;
                      onOpenGames?.call(
                        playerResultFilter: newFilter,
                        gamesTabCueCount: newFilter == PlayerResultFilter.win
                            ? resultStats.wins
                            : 0,
                      );
                    },
                  ),
                  SizedBox(width: 12.w),
                  _StatBox(
                    label: 'Draw Rate',
                    value:
                        '${(resultStats.drawRate * 100).toStringAsFixed(1)}%',
                    color: context.colors.textSecondary,
                    isSelected: currentResultFilter == PlayerResultFilter.draw,
                    onTap: () {
                      // Toggle: if already selected, clear filter; otherwise apply
                      final newFilter =
                          currentResultFilter == PlayerResultFilter.draw
                          ? PlayerResultFilter.all
                          : PlayerResultFilter.draw;
                      onOpenGames?.call(
                        playerResultFilter: newFilter,
                        gamesTabCueCount: newFilter == PlayerResultFilter.draw
                            ? resultStats.draws
                            : 0,
                      );
                    },
                  ),
                  SizedBox(width: 12.w),
                  _StatBox(
                    label: 'Loss Rate',
                    value:
                        '${(resultStats.lossRate * 100).toStringAsFixed(1)}%',
                    color: context.colors.danger,
                    isSelected: currentResultFilter == PlayerResultFilter.loss,
                    onTap: () {
                      // Toggle: if already selected, clear filter; otherwise apply
                      final newFilter =
                          currentResultFilter == PlayerResultFilter.loss
                          ? PlayerResultFilter.all
                          : PlayerResultFilter.loss;
                      onOpenGames?.call(
                        playerResultFilter: newFilter,
                        gamesTabCueCount: newFilter == PlayerResultFilter.loss
                            ? resultStats.losses
                            : 0,
                      );
                    },
                  ),
                ],
              ),

              SizedBox(height: 16.h),

              // Win/Draw/Loss bar
              ClipRRect(
                borderRadius: BorderRadius.circular(4.br),
                child: SizedBox(
                  height: 8.h,
                  child: Row(
                    children: [
                      Expanded(
                        flex: resultStats.wins,
                        child: Container(
                          // Same green as dark; the deeper paper ink keeps
                          // the segment at 3:1 beside the grey draw share.
                          color: context.colors.successStrong,
                        ),
                      ),
                      if (resultStats.draws > 0)
                        Expanded(
                          flex: resultStats.draws,
                          child: Container(color: context.colors.textSecondary),
                        ),
                      if (resultStats.losses > 0)
                        Expanded(
                          flex: resultStats.losses,
                          child: Container(color: context.colors.danger),
                        ),
                    ],
                  ),
                ),
              ),

              SizedBox(height: 16.h),

              // Total games and avg opponent
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${resultStats.totalGames}',
                          style: AppTypography.textLgBold.copyWith(
                            color: context.colors.textPrimary,
                          ),
                        ),
                        Text(
                          'Total Games',
                          style: AppTypography.textXsRegular.copyWith(
                            color: context.textInk(0.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _ResultCountTriplet(resultStats: resultStats),
                  ),
                  if (avgOpponentRating > 0)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '$avgOpponentRating',
                            style: AppTypography.textLgBold.copyWith(
                              color: context.colors.textPrimary,
                            ),
                          ),
                          Text(
                            'Avg. Opponent',
                            style: AppTypography.textXsRegular.copyWith(
                              color: context.textInk(0.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ResultCountTriplet extends StatelessWidget {
  const _ResultCountTriplet({required this.resultStats});

  final ResultStatistics resultStats;

  @override
  Widget build(BuildContext context) {
    // Scale the whole W/D/L unit as ONE so all three counts share a single
    // font size. Per-column Expanded + independent FittedBox previously gave
    // each number its own scale, so 2323 / 828 / 1078 rendered at three
    // different sizes inside this 1/3-width slot. A single FittedBox shrinks
    // the intrinsic row uniformly to fit.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ResultCountColumn(
            value: formatTightStatCount(resultStats.wins),
            label: 'W',
            color: context.colors.successStrong,
          ),
          SizedBox(width: 12.w),
          _ResultCountColumn(
            value: formatTightStatCount(resultStats.draws),
            label: 'D',
            color: context.colors.textSecondary,
          ),
          SizedBox(width: 12.w),
          _ResultCountColumn(
            value: formatTightStatCount(resultStats.losses),
            label: 'L',
            color: context.colors.danger,
          ),
        ],
      ),
    );
  }
}

class _ResultCountColumn extends StatelessWidget {
  const _ResultCountColumn({
    required this.value,
    required this.label,
    required this.color,
  });

  final String value;
  final String label;

  /// Result color (win/draw/loss) matching the ratio bar above; applied to
  /// both the count and the W/D/L letter.
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          style: AppTypography.textSmMedium.copyWith(color: color),
        ),
        Text(label, style: AppTypography.textXsRegular.copyWith(color: color)),
      ],
    );
  }
}

/// Stat box widget with selection state
class _StatBox extends StatefulWidget {
  const _StatBox({
    required this.label,
    required this.value,
    required this.color,
    this.isSelected = false,
    this.onTap,
  });

  final String label;
  final String value;
  final Color color;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  State<_StatBox> createState() => _StatBoxState();
}

class _StatBoxState extends State<_StatBox> {
  double _pressScale = 1.0;

  void _onTapDown(TapDownDetails _) {
    if (widget.onTap != null) {
      setState(() => _pressScale = 0.95);
    }
  }

  void _onTapUp(TapUpDetails _) {
    setState(() => _pressScale = 1.0);
  }

  void _onTapCancel() {
    setState(() => _pressScale = 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTapDown: widget.onTap != null ? _onTapDown : null,
        onTapUp: widget.onTap != null ? _onTapUp : null,
        onTapCancel: widget.onTap != null ? _onTapCancel : null,
        onTap: widget.onTap,
        child: SingleMotionBuilder(
          motion: const CupertinoMotion.snappy(),
          value: _pressScale,
          builder: (context, pressScale, _) {
            return SingleMotionBuilder(
              motion: const CupertinoMotion.bouncy(),
              value: widget.isSelected ? 1.0 : 0.0,
              builder: (context, selectProgress, _) {
                // Interpolate colors based on selection
                final bgColor = Color.lerp(
                  widget.color.withValues(alpha: 0.15),
                  widget.color.withValues(alpha: 0.25),
                  selectProgress,
                )!;
                final borderColor = Color.lerp(
                  Colors.transparent,
                  widget.color,
                  selectProgress,
                )!;

                // Subtle scale bump when selected
                final selectScale = 1.0 + (selectProgress * 0.02);
                final combinedScale = pressScale * selectScale;

                // Border width animates
                final borderWidth = selectProgress * 1.5;

                return Transform.scale(
                  scale: combinedScale,
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 12.h),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(8.br),
                      border: borderWidth > 0
                          ? Border.all(color: borderColor, width: borderWidth)
                          : null,
                      // Subtle glow when selected; paper gets no bloom.
                      boxShadow: selectProgress > 0.5 && !context.isLightTheme
                          ? [
                              BoxShadow(
                                color: widget.color.withValues(
                                  alpha: 0.2 * selectProgress,
                                ),
                                blurRadius: 8 * selectProgress,
                                spreadRadius: 0,
                              ),
                            ]
                          : null,
                    ),
                    child: Column(
                      children: [
                        Text(
                          widget.value,
                          style: AppTypography.textMdBold.copyWith(
                            color: widget.color,
                          ),
                        ),
                        SizedBox(height: 2.h),
                        Text(
                          widget.label,
                          style: AppTypography.textXsRegular.copyWith(
                            color: context.textInk(0.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Color performance section
class _ColorPerformanceSection extends StatelessWidget {
  const _ColorPerformanceSection({
    required this.colorStats,
    required this.currentColorFilter,
    this.onOpenGames,
  });

  final ColorStatistics colorStats;
  final GameColorFilter currentColorFilter;
  final PlayerGamesOpenCallback? onOpenGames;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Performance by Color',
          style: AppTypography.textSmBold.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
        SizedBox(height: 12.h),
        Row(
          children: [
            // White piece stats
            Expanded(
              child: _ColorStatCard(
                color: Colors.white,
                label: 'As White',
                games: colorStats.whiteGames,
                wins: colorStats.whiteWins,
                draws: colorStats.whiteDraws,
                losses: colorStats.whiteLosses,
                score: colorStats.whiteScore,
                isSelected: currentColorFilter == GameColorFilter.white,
                onTap: () {
                  // Toggle: if already selected, clear filter; otherwise apply
                  final newFilter = currentColorFilter == GameColorFilter.white
                      ? GameColorFilter.all
                      : GameColorFilter.white;
                  // Clear opening filter when switching colors to avoid incompatible openings
                  // (e.g., can't have Black openings when filtering for White games)
                  final shouldClearOpening = newFilter != GameColorFilter.all;
                  onOpenGames?.call(
                    color: newFilter,
                    eco: shouldClearOpening ? GameEcoFilter.all : null,
                    gamesTabCueCount: newFilter == GameColorFilter.white
                        ? colorStats.whiteGames
                        : 0,
                  );
                },
              ),
            ),
            SizedBox(width: 12.w),
            // Black piece stats
            Expanded(
              child: _ColorStatCard(
                color: Colors.black,
                label: 'As Black',
                games: colorStats.blackGames,
                wins: colorStats.blackWins,
                draws: colorStats.blackDraws,
                losses: colorStats.blackLosses,
                score: colorStats.blackScore,
                isSelected: currentColorFilter == GameColorFilter.black,
                onTap: () {
                  // Toggle: if already selected, clear filter; otherwise apply
                  final newFilter = currentColorFilter == GameColorFilter.black
                      ? GameColorFilter.all
                      : GameColorFilter.black;
                  // Clear opening filter when switching colors to avoid incompatible openings
                  final shouldClearOpening = newFilter != GameColorFilter.all;
                  onOpenGames?.call(
                    color: newFilter,
                    eco: shouldClearOpening ? GameEcoFilter.all : null,
                    gamesTabCueCount: newFilter == GameColorFilter.black
                        ? colorStats.blackGames
                        : 0,
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Color stat card with selection state
class _ColorStatCard extends StatefulWidget {
  const _ColorStatCard({
    required this.color,
    required this.label,
    required this.games,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.score,
    this.isSelected = false,
    this.onTap,
  });

  final Color color;
  final String label;
  final int games;
  final int wins;
  final int draws;
  final int losses;
  final double score;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  State<_ColorStatCard> createState() => _ColorStatCardState();
}

class _ColorStatCardState extends State<_ColorStatCard> {
  double _pressScale = 1.0;

  void _onTapDown(TapDownDetails _) {
    if (widget.onTap != null) {
      setState(() => _pressScale = 0.96);
    }
  }

  void _onTapUp(TapUpDetails _) {
    setState(() => _pressScale = 1.0);
  }

  void _onTapCancel() {
    setState(() => _pressScale = 1.0);
  }

  @override
  Widget build(BuildContext context) {
    // Determine accent color based on piece color
    final accentColor = context.colors.accentText;

    return GestureDetector(
      onTapDown: widget.onTap != null ? _onTapDown : null,
      onTapUp: widget.onTap != null ? _onTapUp : null,
      onTapCancel: widget.onTap != null ? _onTapCancel : null,
      onTap: widget.onTap,
      child: SingleMotionBuilder(
        motion: const CupertinoMotion.snappy(),
        value: _pressScale,
        builder: (context, pressScale, _) {
          return SingleMotionBuilder(
            motion: const CupertinoMotion.bouncy(),
            value: widget.isSelected ? 1.0 : 0.0,
            builder: (context, selectProgress, _) {
              // Interpolate colors based on selection
              final bgColor = Color.lerp(
                context.colors.surface,
                accentColor.withValues(alpha: 0.12),
                selectProgress,
              )!;

              final defaultBorderColor = context.colors.textPrimary.withValues(
                alpha: 0.08,
              );
              final selectedBorderColor = accentColor;
              final borderColor = Color.lerp(
                defaultBorderColor,
                selectedBorderColor,
                selectProgress,
              )!;

              // Keep layout stable in two-column row while still animating press.
              final combinedScale = pressScale;

              // Border width animates
              final borderWidth = 1.0 + (selectProgress * 1.0);

              return Transform.scale(
                scale: combinedScale,
                child: Container(
                  padding: EdgeInsets.all(16.sp),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(12.br),
                    border: Border.all(color: borderColor, width: borderWidth),
                    // Subtle glow when selected; paper gets no bloom.
                    boxShadow: selectProgress > 0.5 && !context.isLightTheme
                        ? [
                            BoxShadow(
                              color: accentColor.withValues(
                                alpha: 0.15 * selectProgress,
                              ),
                              blurRadius: 10 * selectProgress,
                              spreadRadius: 0,
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 20.w,
                            height: 20.w,
                            decoration: BoxDecoration(
                              color: widget.color,
                              borderRadius: BorderRadius.circular(4.br),
                              border: Border.all(
                                color: Color.lerp(
                                  context.colors.textPrimary.withValues(
                                    alpha: 0.3,
                                  ),
                                  accentColor,
                                  selectProgress,
                                )!,
                                width: 1 + selectProgress,
                              ),
                            ),
                          ),
                          SizedBox(width: 8.w),
                          Expanded(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.textSmMedium.copyWith(
                                color: Color.lerp(
                                  context.colors.textPrimary,
                                  accentColor,
                                  selectProgress * 0.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 12.h),
                      Text(
                        '${(widget.score * 100).toStringAsFixed(1)}%',
                        style: AppTypography.textXlBold.copyWith(
                          color: Color.lerp(
                            context.colors.textPrimary,
                            accentColor,
                            selectProgress * 0.3,
                          ),
                        ),
                      ),
                      Text(
                        'Score',
                        style: AppTypography.textXsRegular.copyWith(
                          color: context.textInk(0.5),
                        ),
                      ),
                      SizedBox(height: 8.h),
                      Wrap(
                        spacing: 10.w,
                        runSpacing: 4.h,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _WLDIndicator(
                            value: widget.wins,
                            type: 'W',
                            compact: true,
                          ),
                          _WLDIndicator(
                            value: widget.draws,
                            type: 'D',
                            compact: true,
                          ),
                          _WLDIndicator(
                            value: widget.losses,
                            type: 'L',
                            compact: true,
                          ),
                        ],
                      ),
                      // Always its own line, so the White and Black cards
                      // share one row structure whatever the counts' widths.
                      SizedBox(height: 4.h),
                      Text(
                        countLabel(widget.games, 'game'),
                        style: AppTypography.textXsRegular.copyWith(
                          color: context.textInk(0.4),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Recent form section with expandable game cards
class _RecentFormSection extends StatefulWidget {
  const _RecentFormSection({
    required this.form,
    required this.recentGames,
    required this.dataSource,
    this.onOpenGames,
  });

  final List<double> form;
  final List<GamesTourModel> recentGames;
  final PlayerProfileDataSource dataSource;
  final PlayerGamesOpenCallback? onOpenGames;

  @override
  State<_RecentFormSection> createState() => _RecentFormSectionState();
}

class _RecentFormSectionState extends State<_RecentFormSection> {
  int? _selectedIndex;

  void _onChipTapped(int index) {
    HapticFeedbackService.buttonPress();
    setState(() {
      if (_selectedIndex == index) {
        // Deselect if same chip tapped
        _selectedIndex = null;
      } else {
        _selectedIndex = index;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Get the selected game if any
    final selectedGame =
        _selectedIndex != null && _selectedIndex! < widget.recentGames.length
        ? widget.recentGames[_selectedIndex!]
        : null;

    // Get event name for the selected game
    final eventName = selectedGame?.tourSlug != null
        ? StringUtils.slugToTitle(selectedGame!.tourSlug!)
        : null;

    final edgePadding = 16.sp;
    final chipSize = 28.w;
    // The chip row owns the card's top and bottom padding, so every chip's
    // tap slot runs the full row height (never under 44dp) while the chips
    // sit exactly where the padded layout put them.
    final rowPadding = ((44.0 - chipSize) / 2)
        .clamp(edgePadding, double.infinity)
        .toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.form.length == 1
              ? 'Recent Form (Last game)'
              : 'Recent Form (Last ${widget.form.length} games)',
          style: AppTypography.textSmBold.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
        SizedBox(height: 12.h),
        Container(
          padding: EdgeInsets.symmetric(horizontal: edgePadding),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(12.br),
          ),
          child: Column(
            children: [
              // W/D/L chips row. Slots are contiguous, so a tap anywhere in
              // the row lands on its nearest chip.
              Row(
                children: List.generate(widget.form.length, (index) {
                  final result = widget.form[index];
                  final isSelected = _selectedIndex == index;

                  Color bgColor;
                  String text;
                  String label;
                  if (result == 1.0) {
                    bgColor = context.colors.successStrong;
                    text = 'W';
                    label = 'Win';
                  } else if (result == 0.5) {
                    bgColor = context.colors.textSecondary;
                    text = 'D';
                    label = 'Draw';
                  } else {
                    bgColor = context.colors.danger;
                    text = 'L';
                    label = 'Loss';
                  }

                  return Expanded(
                    child: _AnimatedFormChip(
                      text: text,
                      semanticLabel: label,
                      bgColor: bgColor,
                      size: chipSize,
                      hitPadding: rowPadding,
                      isSelected: isSelected,
                      isDraw: result == 0.5,
                      onTap: () => _onChipTapped(index),
                    ),
                  );
                }),
              ),

              // Expandable game card section
              _ExpandableGameCard(
                selectedGame: selectedGame,
                selectedIndex: _selectedIndex,
                allRecentGames: widget.recentGames,
                eventName: eventName,
                dataSource: widget.dataSource,
                bottomPadding: edgePadding,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// W/D/L result chip. Selection draws an inset ring in the chip's own label
/// ink; the only motion is the 0.97 press.
class _AnimatedFormChip extends StatefulWidget {
  const _AnimatedFormChip({
    required this.text,
    required this.semanticLabel,
    required this.bgColor,
    required this.size,
    required this.hitPadding,
    required this.isSelected,
    required this.isDraw,
    required this.onTap,
  });

  final String text;
  final String semanticLabel;
  final Color bgColor;

  /// Visual chip edge length.
  final double size;

  /// Vertical tap slop above and below the chip; the slot's width comes from
  /// the parent row.
  final double hitPadding;
  final bool isSelected;
  final bool isDraw;
  final VoidCallback onTap;

  @override
  State<_AnimatedFormChip> createState() => _AnimatedFormChipState();
}

class _AnimatedFormChipState extends State<_AnimatedFormChip> {
  // Inset ring geometry, in logical pixels. A fill margin sits between the
  // chip edge and the ring so the ring only ever touches the chip's own fill.
  static const double _ringInset = 2.5;
  static const double _ringWidth = 1.5;

  double _pressScale = 1.0;

  void _onTapDown(TapDownDetails _) {
    setState(() => _pressScale = 0.97);
  }

  void _onTapUp(TapUpDetails _) {
    setState(() => _pressScale = 1.0);
    widget.onTap();
  }

  void _onTapCancel() {
    setState(() => _pressScale = 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // W/L chips have green/red backgrounds in both themes, so the foreground
    // stays white for contrast. Draw chips sit on a translucent surface and
    // read better in solid black. In light mode the draw fill is the deep
    // secondary ink, so its label flips to white.
    final ink = widget.isDraw && !context.isLightTheme
        ? Colors.black
        : Colors.white;
    // The selection ring reuses the label ink: it clears every fill by >=3:1
    // in both themes, where the page ink on the light-mode fills does not.
    final outerRadius = 6.br;
    final innerRadius = outerRadius - _ringInset > 2.0
        ? outerRadius - _ringInset
        : 2.0;

    return Semantics(
      button: true,
      selected: widget.isSelected,
      label: widget.semanticLabel,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _onTapDown,
        onTapUp: _onTapUp,
        onTapCancel: _onTapCancel,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: widget.hitPadding),
          child: Center(
            child: SingleMotionBuilder(
              motion: reduceMotion
                  ? const Motion.none()
                  : const CupertinoMotion.snappy(),
              value: _pressScale,
              builder: (context, pressScale, child) {
                return Transform.scale(scale: pressScale, child: child);
              },
              child: Container(
                width: widget.size,
                height: widget.size,
                padding: const EdgeInsets.all(_ringInset),
                decoration: BoxDecoration(
                  color: widget.bgColor,
                  borderRadius: BorderRadius.circular(outerRadius),
                ),
                child: SingleMotionBuilder(
                  motion: reduceMotion
                      ? const Motion.none()
                      : const CupertinoMotion.snappy(),
                  value: widget.isSelected ? 1.0 : 0.0,
                  builder: (context, selectProgress, _) {
                    final ringAlpha = selectProgress.clamp(0.0, 1.0);
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(innerRadius),
                        border: ringAlpha > 0.01
                            ? Border.all(
                                color: ink.withValues(alpha: ringAlpha),
                                width: _ringWidth,
                              )
                            : null,
                      ),
                      child: Center(
                        child: Text(
                          widget.text,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          style: AppTypography.textXsBold.copyWith(
                            color: ink,
                            height: 1.0,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Expandable game card with motor-powered height animation
class _ExpandableGameCard extends ConsumerWidget {
  const _ExpandableGameCard({
    required this.selectedGame,
    required this.selectedIndex,
    required this.allRecentGames,
    required this.dataSource,
    this.eventName,
    this.bottomPadding = 0,
  });

  final GamesTourModel? selectedGame;
  final int? selectedIndex;
  final List<GamesTourModel> allRecentGames;
  final PlayerProfileDataSource dataSource;
  final String? eventName;

  /// Space under the hint once expanded. The chip row above already supplies
  /// the gap between the chips and the divider.
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isExpanded = selectedGame != null;

    return SingleMotionBuilder(
      motion: const CupertinoMotion.bouncy(),
      value: isExpanded ? 1.0 : 0.0,
      builder: (context, expandProgress, _) {
        if (expandProgress < 0.01) {
          return const SizedBox.shrink();
        }

        // Calculate animated properties
        final opacity = expandProgress.clamp(0.0, 1.0);
        final scale = 0.9 + (0.1 * expandProgress);

        return Column(
          children: [
            // Divider with animated opacity
            Opacity(
              opacity: opacity,
              child: Container(
                height: 1,
                margin: EdgeInsets.only(bottom: 16.h * expandProgress),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      context.colors.divider.withValues(alpha: 0),
                      context.colors.divider.withValues(alpha: 0.5),
                      context.colors.divider.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),

            // Game card with scale and opacity animation
            Opacity(
              opacity: opacity,
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.topCenter,
                child: selectedGame != null
                    ? _buildTappableGameCard(
                        context,
                        ref,
                        selectedGame!,
                        eventName,
                      )
                    : const SizedBox.shrink(),
              ),
            ),

            // Hint text
            Opacity(
              opacity: opacity * 0.7,
              child: Padding(
                padding: EdgeInsets.only(top: 8.h * expandProgress),
                child: Text(
                  'Tap card to view full game',
                  style: AppTypography.textXsRegular.copyWith(
                    color: context.textInk(0.4),
                  ),
                ),
              ),
            ),

            SizedBox(height: bottomPadding * expandProgress),
          ],
        );
      },
    );
  }

  Widget _buildTappableGameCard(
    BuildContext context,
    WidgetRef ref,
    GamesTourModel game,
    String? eventName,
  ) {
    void openGame() {
      HapticFeedbackService.cardTap();
      // Navigate to chessboard
      ref
          .read(gameCardWrapperProvider)
          .navigateToChessBoard(
            context: context,
            orderedGames: allRecentGames,
            gameIndex: selectedIndex ?? 0,
            onReturnFromChessboard: null,
            viewSource: ChessboardView.playerProfile,
            playerProfileDataSource: dataSource,
            showClock: dataSource != PlayerProfileDataSource.twic,
          );
    }

    // The lifted copy never starts its own engine fallback.
    Widget card({bool preview = false}) => ClipRRect(
      borderRadius: BorderRadius.circular(12.br),
      child: GamesTourGameCardBody(
        matchComparison: MatchWithComparison(
          game: game,
          comparison: MatchComparison.sameOrder,
        ),
        eventName: eventName,
        showClock: false,
        allowStockfishFallback: !preview,
      ),
    );

    return TappableScale(
      scaleDown: 0.98,
      onTap: openGame,
      // Long-press: the same focus menu the Games tab cards open.
      child: Builder(
        builder: (cardContext) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () {
            final spaceDraft = gameSpaceShortcutDraft(game);
            showLibraryContextMenu(
              context: cardContext,
              previewBuilder: (_) => card(preview: true),
              onPreviewTap: openGame,
              actions: [
                LibraryMenuAction(
                  icon: Icons.open_in_new_rounded,
                  label: 'Open game',
                  onSelected: () {
                    if (cardContext.mounted) openGame();
                  },
                ),
                LibraryMenuAction(
                  icon: Icons.ios_share_rounded,
                  label: 'Share',
                  onSelected: () {
                    if (cardContext.mounted) {
                      return showGameShareOverlay(cardContext, ref, game);
                    }
                  },
                ),
                if (spaceDraft != null)
                  spaceMenuAction(
                    context: cardContext,
                    ref: ref,
                    draft: spaceDraft,
                  ),
              ],
            );
          },
          child: card(),
        ),
      ),
    );
  }
}

enum _OpeningRepertoireFilter { all, white, black }

/// Opening repertoire section with selectable opening rows.
/// Uses base stats (from all games) for a stable card list,
/// and filtered stats to determine which openings are active/inactive.
class _OpeningRepertoireSection extends ConsumerStatefulWidget {
  const _OpeningRepertoireSection({
    required this.baseOpeningStats,
    required this.baseOpeningStatsWhite,
    required this.baseOpeningStatsBlack,
    required this.filteredOpeningStats,
    required this.filteredOpeningStatsWhite,
    required this.filteredOpeningStatsBlack,
    required this.colorStats,
    required this.hasNonEcoFilters,
    required this.playerKey,
    this.onOpenGames,
  });

  /// Base stats from ALL games - used for the stable card list
  final List<OpeningStatistic> baseOpeningStats;
  final List<OpeningStatistic> baseOpeningStatsWhite;
  final List<OpeningStatistic> baseOpeningStatsBlack;

  /// Filtered stats (non-ECO filters applied) - used to determine active/inactive
  final List<OpeningStatistic> filteredOpeningStats;
  final List<OpeningStatistic> filteredOpeningStatsWhite;
  final List<OpeningStatistic> filteredOpeningStatsBlack;

  /// True per-colour totals. The opening lists are capped and exclude games
  /// with no ECO tag, so they cannot be summed for the Games-tab cue.
  final ColorStatistics colorStats;

  /// Whether any non-ECO filters are currently active
  final bool hasNonEcoFilters;

  final PlayerProfileKey playerKey;
  final PlayerGamesOpenCallback? onOpenGames;

  @override
  ConsumerState<_OpeningRepertoireSection> createState() =>
      _OpeningRepertoireSectionState();
}

class _OpeningRepertoireSectionState
    extends ConsumerState<_OpeningRepertoireSection> {
  _OpeningRepertoireFilter _localFilter = _OpeningRepertoireFilter.all;
  bool _expanded = false;

  /// Get the effective filter - synced with global color filter
  _OpeningRepertoireFilter get _effectiveFilter {
    final gamesState = ref.watch(
      playerProfileGamesKeyProvider(widget.playerKey),
    );
    final colorFilter = gamesState.filter.color;

    // Sync local filter with global color filter
    if (colorFilter == GameColorFilter.white) {
      return _OpeningRepertoireFilter.white;
    } else if (colorFilter == GameColorFilter.black) {
      return _OpeningRepertoireFilter.black;
    }
    // When global is "all", use local preference
    return _localFilter;
  }

  /// Base openings for stable card list (from all games)
  List<OpeningStatistic> get _baseOpenings {
    switch (_effectiveFilter) {
      case _OpeningRepertoireFilter.white:
        return widget.baseOpeningStatsWhite;
      case _OpeningRepertoireFilter.black:
        return widget.baseOpeningStatsBlack;
      case _OpeningRepertoireFilter.all:
        return widget.baseOpeningStats;
    }
  }

  /// Filtered openings (with non-ECO filters) - used to check active/inactive
  List<OpeningStatistic> get _filteredOpenings {
    switch (_effectiveFilter) {
      case _OpeningRepertoireFilter.white:
        return widget.filteredOpeningStatsWhite;
      case _OpeningRepertoireFilter.black:
        return widget.filteredOpeningStatsBlack;
      case _OpeningRepertoireFilter.all:
        return widget.filteredOpeningStats;
    }
  }

  /// Set of active ECO codes from filtered openings (fast lookup)
  Set<String> get _activeEcoCodes {
    return _filteredOpenings.map((o) => o.eco.toUpperCase()).toSet();
  }

  int _openingCountForFilter(_OpeningRepertoireFilter filter) {
    return switch (filter) {
      _OpeningRepertoireFilter.white => widget.colorStats.whiteGames,
      _OpeningRepertoireFilter.black => widget.colorStats.blackGames,
      _OpeningRepertoireFilter.all =>
        widget.colorStats.whiteGames + widget.colorStats.blackGames,
    };
  }

  /// Check if an opening is active (has games matching current filters)
  bool _isOpeningActive(OpeningStatistic opening) {
    // The NULL-eco bucket has no queryable value behind it, so it can never
    // drive the filter and is never offered as a tappable control.
    if (!opening.isFilterable) return false;
    if (!widget.hasNonEcoFilters) return true;
    return _activeEcoCodes.contains(opening.eco.toUpperCase());
  }

  /// Check if an opening is currently selected based on ECO filter state
  bool _isOpeningSelected(OpeningStatistic opening) {
    final gamesState = ref.watch(
      playerProfileGamesKeyProvider(widget.playerKey),
    );
    final currentEco = gamesState.filter.eco.code;

    if (currentEco != null && currentEco.isNotEmpty) {
      return opening.eco.toUpperCase() == currentEco.toUpperCase();
    }

    return false;
  }

  void _onOpeningTapped(OpeningStatistic opening) {
    // Guarded by _isOpeningActive, but never let a tap reach here and quietly
    // do nothing: passing a null eco means "leave the filter alone", which is
    // exactly what made these rows feel broken.
    if (!opening.isFilterable) return;

    HapticFeedbackService.buttonPress();

    final isCurrentlySelected = _isOpeningSelected(opening);

    if (isCurrentlySelected) {
      // Deselect: clear just the eco filter and remove the Games-tab cue.
      widget.onOpenGames?.call(eco: GameEcoFilter.all, gamesTabCueCount: 0);
    } else {
      // Select: apply the ECO filter only (no searchQuery — ECO is the unique key)
      final eco = opening.eco.trim();

      // Also set matching color filter if selecting from White/Black tab
      GameColorFilter? colorToSet;
      if (_effectiveFilter == _OpeningRepertoireFilter.white) {
        colorToSet = GameColorFilter.white;
      } else if (_effectiveFilter == _OpeningRepertoireFilter.black) {
        colorToSet = GameColorFilter.black;
      }

      widget.onOpenGames?.call(
        eco: GameEcoFilter.forCode(eco),
        color: colorToSet,
        gamesTabCueCount: opening.count,
      );
    }
  }

  /// Long-press menu for a repertoire row: pin this player's tree of the
  /// opening (from the side currently shown), or the opening itself.
  void _showOpeningMenu(
    BuildContext rowContext,
    OpeningStatistic opening, {
    required bool isSelected,
    required bool isActive,
  }) {
    final eco = opening.eco.trim().toUpperCase();
    final name = (opening.openingName?.trim().isNotEmpty ?? false)
        ? opening.openingName!.trim()
        : EcoOpenings.getOpeningName(eco) ?? eco;
    final color = switch (_effectiveFilter) {
      _OpeningRepertoireFilter.white => 'white',
      _OpeningRepertoireFilter.black => 'black',
      _OpeningRepertoireFilter.all => 'all',
    };
    final player = widget.playerKey;

    showLibraryContextMenu(
      context: rowContext,
      previewBuilder: (_) => _OpeningRow(
        opening: opening,
        isSelected: isSelected,
        isActive: isActive,
      ),
      actions: [
        labeledSpaceMenuAction(
          context: rowContext,
          ref: ref,
          draft: spacePlayerOpeningsDraft(
            playerName: player.playerName,
            fideId: player.fideId,
            gamebasePlayerId: player.gamebasePlayerId,
            eco: eco,
            color: color,
            openingName: name,
          ),
          addLabel: 'Add opening tree to My Space',
          removeLabel: 'Remove opening tree from My Space',
        ),
        labeledSpaceMenuAction(
          context: rowContext,
          ref: ref,
          draft: spaceOpeningDraft(
            targetId: eco,
            name: name,
            extraParams: {'ecoCode': eco},
          ),
          addLabel: 'Add opening to My Space',
          removeLabel: 'Remove opening from My Space',
        ),
      ],
    );
  }

  void _onLocalFilterChanged(_OpeningRepertoireFilter newFilter) {
    if (_localFilter == newFilter) return;

    HapticFeedbackService.buttonPress();
    setState(() => _localFilter = newFilter);

    // When user manually switches repertoire tab, also update global color filter
    // and clear any incompatible opening selection
    final gamesState = ref.read(
      playerProfileGamesKeyProvider(widget.playerKey),
    );
    final currentEco = gamesState.filter.eco.code;

    GameColorFilter? newColorFilter;
    bool shouldClearOpening = false;

    if (newFilter == _OpeningRepertoireFilter.white) {
      newColorFilter = GameColorFilter.white;
      // Check if current opening is compatible with White
      if (currentEco != null && currentEco.isNotEmpty) {
        final inWhite = widget.baseOpeningStatsWhite.any(
          (o) => o.eco.toUpperCase() == currentEco.toUpperCase(),
        );
        if (!inWhite) shouldClearOpening = true;
      }
    } else if (newFilter == _OpeningRepertoireFilter.black) {
      newColorFilter = GameColorFilter.black;
      // Check if current opening is compatible with Black
      if (currentEco != null && currentEco.isNotEmpty) {
        final inBlack = widget.baseOpeningStatsBlack.any(
          (o) => o.eco.toUpperCase() == currentEco.toUpperCase(),
        );
        if (!inBlack) shouldClearOpening = true;
      }
    } else {
      // "All" - clear color filter but keep opening
      newColorFilter = GameColorFilter.all;
    }

    widget.onOpenGames?.call(
      color: newColorFilter,
      eco: shouldClearOpening ? GameEcoFilter.all : null,
      gamesTabCueCount: newFilter == _OpeningRepertoireFilter.all
          ? 0
          : _openingCountForFilter(newFilter),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Use base openings for stable list (never disappears)
    final topOpenings = _expanded
        ? _baseOpenings.take(10).toList()
        : const <OpeningStatistic>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          expanded: _expanded,
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(10.br),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 10.h),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Opening Repertoire',
                      style: AppTypography.textSmBold.copyWith(
                        color: context.colors.textPrimary,
                      ),
                    ),
                  ),
                  Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
        ),
        if (_expanded)
          Container(
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(12.br),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Filter chips inside the container
                Padding(
                  padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 8.h),
                  child: Row(
                    children: [
                      _buildFilterChip(_OpeningRepertoireFilter.all, 'All'),
                      SizedBox(width: 8.w),
                      _buildFilterChip(_OpeningRepertoireFilter.white, 'White'),
                      SizedBox(width: 8.w),
                      _buildFilterChip(_OpeningRepertoireFilter.black, 'Black'),
                    ],
                  ),
                ),
                // Divider between chips and list
                Divider(
                  color: context.colors.divider,
                  height: 1,
                  indent: 16.w,
                  endIndent: 16.w,
                ),
                // Repertoire list - always stable, inactive cards dimmed
                if (topOpenings.isEmpty)
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 20.h),
                    child: Text(
                      _effectiveFilter == _OpeningRepertoireFilter.all
                          ? 'No openings found yet'
                          : 'No openings found for this color',
                      style: AppTypography.textSmRegular.copyWith(
                        color: context.textInk(0.6),
                      ),
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: topOpenings.length,
                    separatorBuilder: (_, __) => Divider(
                      color: context.colors.divider,
                      height: 1,
                      indent: 16.w,
                      endIndent: 16.w,
                    ),
                    itemBuilder: (context, index) {
                      final opening = topOpenings[index];
                      final isActive = _isOpeningActive(opening);
                      final isSelected =
                          isActive && _isOpeningSelected(opening);
                      return _OpeningRow(
                        opening: opening,
                        isSelected: isSelected,
                        isActive: isActive,
                        onTap: isActive
                            ? () => _onOpeningTapped(opening)
                            : null,
                        onLongPress: opening.hasRealEcoCode
                            ? (rowContext) => _showOpeningMenu(
                                rowContext,
                                opening,
                                isSelected: isSelected,
                                isActive: isActive,
                              )
                            : null,
                      );
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildFilterChip(_OpeningRepertoireFilter filter, String label) {
    final isSelected = _effectiveFilter == filter;
    final background = isSelected
        ? context.colors.textPrimary.withValues(alpha: 0.12)
        : context.colors.surface;
    final borderColor = isSelected
        ? context.colors.textPrimary.withValues(alpha: 0.6)
        : context.colors.divider.withValues(alpha: 0.6);
    final textColor = isSelected
        ? context.colors.textPrimary
        : context.textInk(0.6);

    return GestureDetector(
      onTap: () => _onLocalFilterChanged(filter),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(16.br),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Text(
          label,
          style: AppTypography.textXsMedium.copyWith(color: textColor),
        ),
      ),
    );
  }
}

/// Opening row widget with motor-powered selection and active/inactive animations
class _OpeningRow extends StatefulWidget {
  const _OpeningRow({
    required this.opening,
    this.isSelected = false,
    this.isActive = true,
    this.onTap,
    this.onLongPress,
  });

  final OpeningStatistic opening;
  final bool isSelected;
  final bool isActive;
  final VoidCallback? onTap;

  /// Receives the row's own context so a context menu can anchor to it.
  final void Function(BuildContext rowContext)? onLongPress;

  @override
  State<_OpeningRow> createState() => _OpeningRowState();
}

class _OpeningRowState extends State<_OpeningRow> {
  double _pressScale = 1.0;

  void _onTapDown(TapDownDetails _) {
    if (widget.onTap != null) {
      setState(() => _pressScale = 0.97);
    }
  }

  void _onTapUp(TapUpDetails _) {
    setState(() => _pressScale = 1.0);
  }

  void _onTapCancel() {
    setState(() => _pressScale = 1.0);
  }

  Color _getEcoColor(String eco) {
    if (eco.isEmpty) return context.colors.surfaceRecessed;
    switch (eco[0].toUpperCase()) {
      case 'A':
        return const Color(0xFF4A90A4);
      case 'B':
        return const Color(0xFF8B4513);
      case 'C':
        return const Color(0xFF6B8E23);
      case 'D':
        return const Color(0xFF8B008B);
      case 'E':
        return const Color(0xFFB8860B);
      default:
        return context.colors.surfaceRecessed;
    }
  }

  Color _getScoreColor(double score) {
    if (score >= 0.6) return context.colors.successStrong;
    if (score >= 0.4) return context.colors.textPrimary;
    return context.colors.danger;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.onTap != null ? _onTapDown : null,
      onTapUp: widget.onTap != null ? _onTapUp : null,
      onTapCancel: widget.onTap != null ? _onTapCancel : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress == null
          ? null
          : () => widget.onLongPress!(context),
      behavior: HitTestBehavior.opaque,
      child: SingleMotionBuilder(
        motion: const CupertinoMotion.snappy(),
        value: _pressScale,
        builder: (context, pressScale, _) {
          return SingleMotionBuilder(
            // Bouncy spring for selection - smooth like a chess piece settling
            motion: const CupertinoMotion.bouncy(),
            value: widget.isSelected ? 1.0 : 0.0,
            builder: (context, selectProgress, _) {
              // Third layer: active/inactive spring transition
              return SingleMotionBuilder(
                motion: const CupertinoMotion.bouncy(),
                value: widget.isActive ? 1.0 : 0.0,
                builder: (context, activeProgress, _) {
                  // Inactive state dims everything smoothly
                  // activeProgress: 1.0 = fully active, 0.0 = fully inactive
                  final inactiveAmount = 1.0 - activeProgress;

                  // Interpolate colors based on selection + active state
                  final bgColor = Color.lerp(
                    Colors.transparent,
                    kPrimaryColor.withValues(alpha: 0.12),
                    selectProgress * activeProgress,
                  )!;

                  // Name color: white when active, dimmed when inactive
                  final activeNameColor = Color.lerp(
                    context.colors.textPrimary,
                    context.colors.accentText,
                    selectProgress * 0.6,
                  )!;
                  final nameColor = Color.lerp(
                    activeNameColor,
                    context.textInk(0.22),
                    inactiveAmount,
                  )!;

                  // ECO badge border for selection
                  final ecoBorderColor = Color.lerp(
                    Colors.transparent,
                    context.colors.accentText,
                    selectProgress * activeProgress,
                  )!;
                  final ecoBorderWidth = selectProgress * activeProgress * 2.0;

                  // ECO badge color desaturates when inactive
                  final baseEcoColor = _getEcoColor(widget.opening.eco);
                  final ecoColor = Color.lerp(
                    baseEcoColor,
                    context.colors.surfaceRecessed.withValues(alpha: 0.5),
                    inactiveAmount * 0.7,
                  )!;

                  // Score color dims when inactive
                  final baseScoreColor = _getScoreColor(widget.opening.score);
                  final activeScoreColor = Color.lerp(
                    baseScoreColor,
                    context.colors.accentText,
                    selectProgress * 0.4,
                  )!;
                  final scoreColor = Color.lerp(
                    activeScoreColor,
                    context.textInk(0.18),
                    inactiveAmount,
                  )!;

                  // Subtle text color for secondary elements
                  final secondaryTextAlpha =
                      0.4 * activeProgress + 0.12 * inactiveAmount;

                  // Scale: subtle selection bump only when active
                  final selectScale =
                      1.0 + (selectProgress * activeProgress * 0.01);
                  final combinedScale = pressScale * selectScale;

                  return Transform.scale(
                    scale: combinedScale,
                    child: Container(
                      decoration: BoxDecoration(
                        color: bgColor,
                        // Left border accent when selected
                        border: selectProgress > 0.1 && activeProgress > 0.5
                            ? Border(
                                left: BorderSide(
                                  color:
                                      (context.isLightTheme
                                              ? context.colors.accentText
                                              : kPrimaryColor)
                                          .withValues(
                                            alpha: selectProgress * 0.8,
                                          ),
                                  width: 3 * selectProgress,
                                ),
                              )
                            : null,
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16.w,
                          vertical: 12.h,
                        ),
                        child: Row(
                          children: [
                            // ECO code badge - desaturates when inactive
                            Container(
                              width: 42.w,
                              padding: EdgeInsets.symmetric(vertical: 4.h),
                              decoration: BoxDecoration(
                                color: ecoColor,
                                borderRadius: BorderRadius.circular(6.br),
                                border: ecoBorderWidth > 0
                                    ? Border.all(
                                        color: ecoBorderColor,
                                        width: ecoBorderWidth,
                                      )
                                    : null,
                                boxShadow:
                                    selectProgress > 0.5 &&
                                        activeProgress > 0.5 &&
                                        !context.isLightTheme
                                    ? [
                                        BoxShadow(
                                          color: kPrimaryColor.withValues(
                                            alpha: 0.3 * selectProgress,
                                          ),
                                          blurRadius: 8 * selectProgress,
                                          spreadRadius: 0,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Text(
                                widget.opening.displayEcoBadge,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                style: AppTypography.textXsBold.copyWith(
                                  // Paper: the saturated ECO fills (saddle,
                                  // plum) sink ink to ~2.5:1, so the label
                                  // takes whichever of ink/white reads.
                                  color: context.isLightTheme
                                      ? Color.lerp(
                                          labelOnFill(context, ecoColor),
                                          context.textInk(0.35),
                                          inactiveAmount,
                                        )
                                      : Color.lerp(
                                          context.colors.textPrimary,
                                          context.colors.textPrimary.withValues(
                                            alpha: 0.35,
                                          ),
                                          inactiveAmount,
                                        ),
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),

                            SizedBox(width: 12.w),

                            // Opening name and stats
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.opening.displayTitle,
                                    style: AppTypography.textSmMedium.copyWith(
                                      color: nameColor,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  SizedBox(height: 4.h),
                                  Wrap(
                                    spacing: 8.w,
                                    runSpacing: 2.h,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      _WLDIndicator(
                                        value: widget.opening.wins,
                                        type: 'W',
                                        compact: true,
                                        dimAmount: inactiveAmount,
                                      ),
                                      _WLDIndicator(
                                        value: widget.opening.draws,
                                        type: 'D',
                                        compact: true,
                                        dimAmount: inactiveAmount,
                                      ),
                                      _WLDIndicator(
                                        value: widget.opening.losses,
                                        type: 'L',
                                        compact: true,
                                        dimAmount: inactiveAmount,
                                      ),
                                      SizedBox(width: 4.w),
                                      Text(
                                        countLabel(
                                          widget.opening.count,
                                          'game',
                                        ),
                                        style: AppTypography.textXsRegular
                                            .copyWith(
                                              color: context.textInk(
                                                secondaryTextAlpha,
                                              ),
                                            ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),

                            // Score percentage
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${(widget.opening.score * 100).toStringAsFixed(0)}%',
                                  style: AppTypography.textSmBold.copyWith(
                                    color: scoreColor,
                                  ),
                                ),
                                Text(
                                  'score',
                                  style: AppTypography.textXsRegular.copyWith(
                                    color: context.textInk(secondaryTextAlpha),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

/// Win/Loss/Draw count set as plain inline text ('25W'), with optional
/// dimming. No tinted chip: the tint dragged the counts under AA in both
/// themes, and the Overall Performance triplet already reads W/D/L as bare
/// coloured type on the card.
class _WLDIndicator extends StatelessWidget {
  const _WLDIndicator({
    required this.value,
    required this.type,
    this.compact = false,
    this.dimAmount = 0.0,
  });

  final int value;
  final String type; // 'W', 'L', or 'D'
  final bool compact;
  final double dimAmount; // 0.0 = fully active, 1.0 = fully dimmed

  @override
  Widget build(BuildContext context) {
    final isLight = context.isLightTheme;
    Color baseTextColor;
    String resultName;

    // Ink straight on the card surface: paper 6.3 / 6.4 / 5.2:1, dark
    // 8.1 / 9.0 / 4.8:1 (W / D / L).
    switch (type) {
      case 'W':
        baseTextColor = isLight
            ? context.colors.successStrong
            : context.colors.success;
        resultName = value == 1 ? 'win' : 'wins';
        break;
      case 'L':
        baseTextColor = context.colors.danger;
        resultName = value == 1 ? 'loss' : 'losses';
        break;
      case 'D':
      default:
        baseTextColor = isLight
            ? context.colors.textSecondary
            : context.colors.textPrimary.withValues(alpha: 0.7);
        resultName = value == 1 ? 'draw' : 'draws';
        break;
    }

    // Dim when inactive
    final textColor = Color.lerp(
      baseTextColor,
      context.textInk(0.2),
      dimAmount,
    )!;

    return Semantics(
      label: '$value $resultName',
      excludeSemantics: true,
      child: Padding(
        // Vertical only: holds the line height the old chip had, so the
        // cards and opening rows keep their exact height.
        padding: EdgeInsets.symmetric(vertical: compact ? 2.h : 4.h),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: value.toString(),
                style:
                    (compact
                            ? AppTypography.textXsBold
                            : AppTypography.textXsMedium)
                        .copyWith(color: textColor),
              ),
              TextSpan(
                text: type,
                style: AppTypography.textXsMedium.copyWith(color: textColor),
              ),
            ],
          ),
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
  }
}
