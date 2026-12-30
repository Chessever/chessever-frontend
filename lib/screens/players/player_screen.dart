import 'dart:async';
import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/rounded_search_bar.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/favorite_constants.dart';
import 'package:chessever2/utils/favorite_limit_guard.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'widgets/player_card.dart';
import 'providers/player_providers.dart';

class PlayerListScreen extends ConsumerStatefulWidget {
  const PlayerListScreen({super.key});

  @override
  ConsumerState<PlayerListScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerListScreen> {
  late final TextEditingController _searchController;
  final ScrollController _scrollController = ScrollController();
  final double _scrollThreshold = 200.0;
  Timer? _searchTimer;
  Timer? _searchAnalyticsTimer;
  String _previousSearch = '';

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _searchController.addListener(_onSearchChanged);
    _scrollController.addListener(_onScroll);
    // The list outlives this page; its last search does not.
    Future.microtask(() {
      if (!mounted) return;
      final players = ref.read(playerPaginationProvider.notifier);
      if (players.isSearching) players.setSearchQuery('');
    });
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchTimer?.cancel();
    _searchAnalyticsTimer?.cancel();
    super.dispose();
  }

  void _onSearchChanged() {
    final query = _searchController.text;
    ref.read(playerSearchQueryProvider.notifier).state = query;

    final normalized = query.trim();
    // Selection and focus changes also notify the text controller.
    if (normalized == _previousSearch) return;
    _previousSearch = normalized;
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 300), () {
      ref.read(playerPaginationProvider.notifier).setSearchQuery(normalized);
    });
    _searchAnalyticsTimer?.cancel();
    if (normalized.isEmpty) return;

    _searchAnalyticsTimer = Timer(const Duration(milliseconds: 350), () {
      AnalyticsService.instance.trackEventDetached(
        'Player Search',
        properties: {'query': normalized, 'query_length': normalized.length},
      );
    });
  }

  void _onScroll() {
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;

    if (maxScroll - currentScroll <= _scrollThreshold) {
      ref.read(playerPaginationProvider.notifier).fetchNextPage();
    }
  }

  @override
  Widget build(BuildContext context) {
    inAppMessageRoutes.identify(context, 'rankings');
    ref.watch(playerInitializationProvider);

    // Tablet-specific padding
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 16.sp,
      tablet: 24.sp,
    );

    return Scaffold(
      key: e2eKey(E2eIds.playersRoot),
      backgroundColor: context.colors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.contentMaxWidth,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 16.sp),
                    child: RoundedSearchBar(
                      showProfile: false,
                      controller: _searchController,
                      hintText: 'Search Player',
                      onFilterTap: () {},
                      onProfileTap: () {},
                      textFieldKey: e2eKey(E2eIds.playersSearchField),
                    ),
                  ),

                  Padding(
                    padding: EdgeInsets.only(bottom: 16.sp, top: 8.sp),
                    child: DefaultTextStyle(
                      style: AppTypography.textSmMedium.copyWith(
                        color: context.colors.textPrimary,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(
                              'Player',
                              style: AppTypography.textSmMedium,
                            ),
                          ),
                          Expanded(
                            flex: 1,
                            child: Text(
                              'Elo',
                              style: AppTypography.textSmMedium,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          Expanded(
                            flex: 1,
                            child: Text(
                              'Age',
                              style: AppTypography.textSmMedium,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          SizedBox(width: 30.w),
                        ],
                      ),
                    ),
                  ),

                  Expanded(
                    child: _PlayerList(
                      scrollController: _scrollController,
                      searchController: _searchController,
                    ),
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

class _PlayerList extends ConsumerWidget {
  final ScrollController scrollController;
  final TextEditingController searchController;

  const _PlayerList({
    required this.scrollController,
    required this.searchController,
  });

  Future<void> _handleRefresh(WidgetRef ref) async {
    HapticFeedbackService.medium();
    searchController.clear(); // Clear search on refresh
    await ref.read(playerPaginationProvider.notifier).setSearchQuery('');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playersState = ref.watch(playerPaginationProvider);
    final filteredPlayers = ref.watch(filteredPlayersProvider);
    final notifier = ref.read(playerPaginationProvider.notifier);

    return RefreshIndicator(
      color: context.colors.textPrimary,
      backgroundColor: context.colors.background,
      displacement: 40.0,
      onRefresh: () => _handleRefresh(ref),
      child: playersState.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: context.colors.textPrimary),
        ),
        error: (error, stack) {
          return RefreshIndicator(
            onRefresh: () => _handleRefresh(ref),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.7,
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Error loading players',
                        style: AppTypography.textSmRegular.copyWith(
                          color: context.colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Pull down to retry',
                        style: AppTypography.textXsRegular.copyWith(
                          color: context.colors.textPrimary.withValues(
                            alpha: 0.7,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
        data: (_) {
          if (filteredPlayers.isEmpty) {
            return RefreshIndicator(
              onRefresh: () => _handleRefresh(ref),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * 0.7,
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'No players found',
                          style: AppTypography.textSmRegular.copyWith(
                            color: context.colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Pull down to refresh',
                          style: AppTypography.textXsRegular.copyWith(
                            color: context.colors.textPrimary.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          return ListView.builder(
            controller: scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: filteredPlayers.length + (notifier.hasMore ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= filteredPlayers.length) {
                return Center(
                  child: Padding(
                    padding: EdgeInsets.all(16.0),
                    child: CircularProgressIndicator(
                      color: context.colors.textPrimary,
                    ),
                  ),
                );
              }

              final player = filteredPlayers[index];
              return PlayerCard(
                rank: index + 1,
                playerId: player['fideId'].toString(),
                playerName: '${player['title']} ${player['name']}',
                countryCode: player['fed']?.toString() ?? '',
                elo: player['rating'],
                age: 0,
                isFavorite: player['isFavorite'] ?? false,
                onBeforeToggle: () async {
                  final authOk = await requireFullAuthGuard(context);
                  if (!authOk || !context.mounted) return false;
                  // Check limit if adding (not currently favorite)
                  if (player['isFavorite'] != true) {
                    return await canAddMoreFavorites(context, ref);
                  }
                  return true;
                },
                onFavoriteToggle: () =>
                    _toggleFavorite(context, ref, player['fideId'].toString()),
                index: index,
                isFirst: index == 0,
                isLast: index == filteredPlayers.length - 1,
              );
            },
          );
        },
      ),
    );
  }

  void _toggleFavorite(
    BuildContext context,
    WidgetRef ref,
    String playerId,
  ) async {
    if (!context.mounted) return;
    try {
      final isFavorite = await ref
          .read(playerPaginationProvider.notifier)
          .toggleFavorite(
            playerId,
            starFlow: playerStarNotificationFlow(context),
          );
      if (!context.mounted || isFavorite == null) return;
      ref.read(favoritesVersionProvider.notifier).state++;
    } on FavoriteLimitExceededException {
      // Pre-flight `canAddMoreFavorites` already gates the common path; this
      // catches the race where the server-side count is ahead of local state.
      if (context.mounted) {
        await showPremiumPaywallSheet(
          context: context,
          allowRewarded: false,
          trigger: PaywallTrigger.favorites,
        );
      }
    } catch (e) {
      debugPrint('Error updating Supabase favorites: $e');
      if (context.mounted) showFavoriteFailed(context, e);
    }
  }
}
