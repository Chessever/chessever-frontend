import 'dart:async';

import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/pending_favorite_players_provider.dart';
import 'package:chessever2/repository/local_storage/favorite/favourate_standings_player_services.dart';
import 'package:chessever2/repository/local_storage/onboarding/onboarding_repository.dart';
import 'package:chessever2/screens/players/providers/player_providers.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/onboarding_telemetry.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/services/fide_photo_service.dart';
import 'package:chessever2/utils/favorite_constants.dart';
import 'package:chessever2/utils/favorite_limit_guard.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/dismiss_keyboard.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart'
    show PremiumHeadline, PremiumInk;
import 'package:chessever2/widgets/screen_wrapper.dart';
import 'package:chessever2/widgets/search/search_cancel_button.dart';
import 'package:chessever2/widgets/search/search_clear_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';

final Curve _springCurve = Motion.smoothSpring().toCurve;
final Curve _snappyCurve = Motion.snappySpring().toCurve;

/// Selected fideIds during the onboarding player-selection step.
///
/// Lifted above the [PageView] so the set survives when the page is
/// deactivated while the user swipes to another onboarding step.
final onboardingSelectedFideIdsProvider = StateProvider<Set<String>>(
  (ref) => <String>{},
);

class PlayerSelectionScreen extends HookConsumerWidget {
  const PlayerSelectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ScreenWrapper(
      child: Scaffold(
        key: e2eKey(E2eIds.playerSelectionRoot),
        backgroundColor: context.colors.background,
        body: SafeArea(
          child: PlayerSelectionContent(
            actionLabel: 'Next',
            onComplete: () => _completeOnboarding(context),
          ),
        ),
      ),
    );
  }

  Future<void> _completeOnboarding(BuildContext context) async {
    await markOnboardingComplete(context);
  }
}

class PlayerSelectionContent extends HookConsumerWidget {
  const PlayerSelectionContent({
    required this.actionLabel,
    required this.onComplete,
    this.isCurrentStep = true,
    super.key,
  });

  final String actionLabel;
  final Future<void> Function() onComplete;
  final bool isCurrentStep;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searchController = useTextEditingController();
    final searchFocus = useFocusNode();
    // The keyboard is up: what is left of the page belongs to the list.
    final typing = useListenable(searchFocus).hasFocus;
    final listController = useScrollController();
    final searchQuery = useState('');
    final selectedIds = ref.watch(onboardingSelectedFideIdsProvider);

    final playerState = ref.watch(onboardingPlayerProvider);
    final existingFavorites = ref.watch(favoritePlayersProviderNew);
    final countryState = ref.watch(countryDropdownProvider);

    final players = playerState.valueOrNull ?? [];

    // Get existing favorite fideIds from Supabase (for existing users)
    final existingFavoriteIds = existingFavorites.maybeWhen(
      data: (favs) =>
          favs.map((f) => f.fideId ?? '').where((id) => id.isNotEmpty).toSet(),
      orElse: () => <String>{},
    );
    final countryCode = countryState.value?.countryCode ?? 'US';

    // Debounced search to avoid race conditions with rapid keystrokes
    final debounceTimer = useRef<Timer?>(null);

    useEffect(() {
      void listener() {
        final text = searchController.text;
        if (text == searchQuery.value) return;
        searchQuery.value = text;
        ref.read(playerSearchQueryProvider.notifier).state = text;

        // Cancel any existing debounce timer
        debounceTimer.value?.cancel();

        // Debounce the actual search query - wait 300ms after user stops typing
        debounceTimer.value = Timer(const Duration(milliseconds: 300), () {
          ref.read(onboardingPlayerProvider.notifier).setSearchQuery(text);
        });
      }

      searchController.addListener(listener);
      return () {
        debounceTimer.value?.cancel();
        searchController.removeListener(listener);
      };
    }, [searchController]);

    // setCountry already refreshes the list. Avoid starting two requests
    // during build, and never reuse a previous visit's invisible search.
    final initialized = useRef(false);
    useEffect(() {
      Future.microtask(() async {
        if (!context.mounted) return;
        final notifier = ref.read(onboardingPlayerProvider.notifier);
        if (initialized.value) {
          await notifier.setCountry(countryCode);
        } else {
          initialized.value = true;
          await notifier.loadOnboardingPlayers(countryCode);
        }
      });
      return null;
    }, [countryCode]);

    // Initialize selectedIds from existing Supabase favorites (for existing users)
    // We use the sorted string representation as dependency since Set reference
    // equality doesn't work well with hooks - content changes won't trigger re-run.
    // Only seed when the provider is currently empty: the provider persists across
    // PageView swipes, so if the user already toggled during this onboarding
    // session we must not stomp their choices (including deselections).
    final existingFavoriteIdsKey = existingFavoriteIds.toList()..sort();
    useEffect(() {
      if (existingFavoriteIds.isEmpty) return null;
      // useEffect runs synchronously during build, so defer the provider write
      // past the build-lock to avoid "modify a provider while building".
      Future.microtask(() {
        final notifier = ref.read(onboardingSelectedFideIdsProvider.notifier);
        if (notifier.state.isEmpty) {
          notifier.state = {...existingFavoriteIds};
        }
      });
      return null;
    }, [existingFavoriteIdsKey.join(',')]);

    useEffect(() {
      void onScroll() {
        if (!listController.hasClients) return;
        final maxScroll = listController.position.maxScrollExtent;
        final current = listController.position.pixels;

        if (maxScroll - current <= 200) {
          ref.read(onboardingPlayerProvider.notifier).fetchNextPage();
        }
      }

      listController.addListener(onScroll);
      return () => listController.removeListener(onScroll);
    }, [listController]);

    final recommendedResult = _recommendedPlayers(
      players,
      countryCode: countryCode,
    );
    // The clear button: the words go, the cursor stays.
    void clearSearch() {
      searchController.clear();
      HapticFeedback.lightImpact();
      if (!searchFocus.hasFocus) searchFocus.requestFocus();
    }

    // Cancel: the words go and the keyboard with them.
    void cancelSearch() {
      searchController.clear();
      dismissSoftwareKeyboard(focusNode: searchFocus);
    }

    final isSearching = searchQuery.value.isNotEmpty;
    final isLoading = playerState.isLoading && players.isEmpty;
    final selectedCount = selectedIds.length;
    final loadFailed = playerState.hasError && players.isEmpty && !isLoading;
    useEffect(() {
      if (!isCurrentStep || !loadFailed) return null;
      var cancelled = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (cancelled ||
            !context.mounted ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        Telemetry.log(TelemetryEvents.onboardingStepFailed, {
          'step': 'players',
          'reason': 'playerLoad',
          'search_active': isSearching,
          'selected_count': selectedCount,
        });
      });
      return () => cancelled = true;
    }, [isCurrentStep, loadFailed]);

    void retryPlayers() {
      final notifier = ref.read(onboardingPlayerProvider.notifier);
      if (notifier.isFetching) return;
      debounceTimer.value?.cancel();
      Telemetry.log(TelemetryEvents.onboardingPlayersRetried, {
        'reason': loadFailed ? 'load_error' : 'empty',
        'search_active': isSearching,
        'selected_count': selectedCount,
      });
      unawaited(notifier.setSearchQuery(searchController.text));
    }

    // Tablet-specific constraints
    final maxWidth = ResponsiveHelper.isTablet ? 600.0 : double.infinity;

    return Container(
      color: context.colors.background,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: LayoutBuilder(
            builder: (context, box) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header section: its own height, scrolling only when a short
                // window or larger text would leave the list no room.
                Flexible(
                  flex: typing ? 1 : 0,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: box.maxHeight * .4),
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20.sp, 12.sp, 20.sp, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PremiumHeadline(
                              'Follow $kFreeFavoriteLimit players',
                              'to get started.',
                              size: 36.f,
                              align: TextAlign.start,
                              color: context.colors.textPrimary,
                              italicColor: context.isLightTheme
                                  ? context.colors.accentText
                                  : PremiumInk.italic,
                            ),
                            SizedBox(height: 12.h),
                            _SelectionCount(selectedCount),
                            SizedBox(height: 16.h),
                            // Search, in X's order: the field (the clear button
                            // in it while it holds words), then Cancel while the
                            // field has the cursor or holds words.
                            Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        12.br,
                                      ),
                                      color: context.colors.surface,
                                    ),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 14.sp,
                                      vertical: 12.sp,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.search,
                                          color: context.textInk(0.5),
                                          size: 20.ic,
                                        ),
                                        SizedBox(width: 10.w),
                                        Expanded(
                                          child: TextField(
                                            key: e2eKey(
                                              E2eIds.playerSelectionSearchField,
                                            ),
                                            controller: searchController,
                                            focusNode: searchFocus,
                                            style: AppTypography.textSmRegular
                                                .copyWith(
                                                  color: context
                                                      .colors
                                                      .textPrimary,
                                                ),
                                            decoration: InputDecoration(
                                              hintText: 'Find any player...',
                                              hintStyle: AppTypography
                                                  .textSmRegular
                                                  .copyWith(
                                                    color: context.textInk(0.4),
                                                  ),
                                              border: InputBorder.none,
                                              isDense: true,
                                              contentPadding: EdgeInsets.zero,
                                            ),
                                          ),
                                        ),
                                        // No taller than the magnifier, so the
                                        // field keeps its height; part of the
                                        // field, so pressing it keeps the
                                        // keyboard up.
                                        SizedBox(
                                          height: 20.ic,
                                          child: SearchClearButton(
                                            controller: searchController,
                                            focusNode: searchFocus,
                                            // The magnifier's tint.
                                            color: context.textInk(0.5),
                                            onTap: clearSearch,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ).animate(),
                                ),
                                // The field's least height (its padding around
                                // the magnifier): Cancel's taller tap never moves
                                // the list.
                                SizedBox(
                                  height: 24.sp + 20.ic,
                                  child: SearchCancelButton(
                                    controller: searchController,
                                    focusNode: searchFocus,
                                    onCancel: cancelSearch,
                                    cancelKey: const ValueKey(
                                      'player_selection_search_cancel',
                                    ),
                                    // The word at the field's own size, as X
                                    // sets it.
                                    textStyle: AppTypography.textSmRegular,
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
                SizedBox(height: 12.h),
                if (!typing && !isSearching && players.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.fromLTRB(20.sp, 4.sp, 20.sp, 4.sp),
                    child: Text(
                      'Popular players',
                      style: AppTypography.textXsMedium.copyWith(
                        color: context.textInk(0.6),
                      ),
                    ),
                  ),
                // Player list
                Expanded(
                  flex: 2,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: isLoading
                        ? Center(
                            child: CircularProgressIndicator(
                              color: context.colors.textPrimary,
                            ),
                          )
                        : Padding(
                            padding: EdgeInsets.symmetric(horizontal: 20.sp),
                            child: _buildPlayerList(
                              context,
                              ref,
                              controller: listController,
                              players: isSearching
                                  ? players
                                  : recommendedResult.players,
                              selectedIds: selectedIds,
                              onToggle: (player) => _toggleFavorite(
                                context,
                                ref,
                                player,
                                isOnboarding: true,
                              ),
                              isSearching: isSearching,
                              loadFailed: loadFailed,
                              retry: retryPlayers,
                              clear: cancelSearch,
                              hasMore: ref
                                  .read(onboardingPlayerProvider.notifier)
                                  .hasMore,
                              isFetchingMore: ref
                                  .read(onboardingPlayerProvider.notifier)
                                  .isFetching,
                            ),
                          ),
                  ),
                ),
                if (!typing && selectedCount == kFreeFavoriteLimit)
                  const _FreeLimitNote(),
                // Bottom action area
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20.sp, 12.sp, 20.sp, 12.sp),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: double.infinity,
                        minHeight: 52.h.clamp(44.0, double.infinity),
                      ),
                      child: ElevatedButton(
                        key: e2eKey(E2eIds.playerSelectionContinueButton),
                        onPressed: selectedCount >= kFreeFavoriteLimit
                            ? () async {
                                HapticFeedback.mediumImpact();
                                await onComplete();
                              }
                            : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: selectedCount >= kFreeFavoriteLimit
                              ? context.colors.textPrimary
                              : context.colors.textPrimary.withValues(
                                  alpha: 0.16,
                                ),
                          foregroundColor: selectedCount >= kFreeFavoriteLimit
                              ? context.colors.textInverse
                              : context.textInk(0.6),
                          elevation: 0,
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          actionLabel,
                          style: AppTypography.textMdMedium,
                        ),
                      ),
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
}

/// Reads through the [ProviderContainer] rather than a [WidgetRef]: the auth
/// change behind these awaits can route away and dispose the calling widget,
/// and a disposed `ref` throws (CHESSEVER-1V1). Inside the try below that
/// also silently skipped `markCompleted`, so onboarding came back next launch.
Future<void> markOnboardingComplete(
  BuildContext context, {
  OnboardingTelemetry? journey,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      if (kDebugMode) {
        debugPrint('[Onboarding] No user session - routing to auth screen');
      }
      if (context.mounted) {
        Navigator.pushReplacementNamed(context, '/auth_screen');
      }
      return;
    }

    try {
      await container
          .read(pendingFavoriteSelectionsProvider.notifier)
          .flushToSupabase();
      if (kDebugMode) {
        debugPrint('[Onboarding] Flushed pending favorites to Supabase');
      }
    } catch (e) {
      journey?.failed(OnboardingFailure.favoritesFlush);
      if (kDebugMode) {
        debugPrint('[Onboarding] Failed to flush pending favorites: $e');
      }
    }

    await container.read(onboardingRepositoryProvider).markCompleted(user.id);
    final favoritePlayers = container.read(favoritePlayersProviderNew);
    final favoriteCount = favoritePlayers.valueOrNull?.length;

    AnalyticsService.instance.trackEventDetached(
      'Onboarding Completed',
      properties: {
        'favorite_player_count': favoriteCount,
        // Guests complete onboarding too — report which kind finished, so the
        // funnel can show whether the guest path is actually retaining people.
        'is_authenticated': user.isAnonymous != true,
        'is_guest': user.isAnonymous == true,
      },
    );
  } catch (e) {
    journey?.failed(OnboardingFailure.markCompleted);
    if (kDebugMode) {
      debugPrint('Failed to mark onboarding complete: $e');
    }
  }

  container.invalidate(onboardingSelectedFideIdsProvider);

  if (context.mounted) {
    // Home alone: replacing only this page left onboarding under Home (Back
    // returned to it). Home also routes a link held while onboarding ran.
    Navigator.pushNamedAndRemoveUntil(context, '/home_screen', (_) => false);
  }
}

class RecommendedPlayersResult {
  RecommendedPlayersResult({
    required this.players,
    required this.hasCountryMatches,
  });

  final List<Map<String, dynamic>> players;
  final bool hasCountryMatches;
}

RecommendedPlayersResult _recommendedPlayers(
  List<Map<String, dynamic>> players, {
  required String countryCode,
}) {
  if (players.isEmpty) {
    return RecommendedPlayersResult(players: [], hasCountryMatches: false);
  }

  final normalizedCode = countryCode.toUpperCase();
  final fromCountry = players
      .where(
        (player) =>
            (player['fed']?.toString().toUpperCase() ?? '') == normalizedCode,
      )
      .toList();

  fromCountry.sort((a, b) => (b['rating'] ?? 0).compareTo(a['rating'] ?? 0));

  final others =
      players
          .where(
            (player) =>
                (player['fed']?.toString().toUpperCase() ?? '') !=
                normalizedCode,
          )
          .toList()
        ..sort((a, b) => (b['rating'] ?? 0).compareTo(a['rating'] ?? 0));

  final hasCountryMatches = fromCountry.isNotEmpty;
  final combined = hasCountryMatches ? [...fromCountry, ...others] : others;

  return RecommendedPlayersResult(
    players: combined, // No limit - allow infinite scroll
    hasCountryMatches: hasCountryMatches,
  );
}

Widget _buildPlayerList(
  BuildContext context,
  WidgetRef ref, {
  required ScrollController controller,
  required List<Map<String, dynamic>> players,
  required Set<String> selectedIds,
  required ValueChanged<Map<String, dynamic>> onToggle,
  required bool isSearching,
  required bool loadFailed,
  required VoidCallback retry,
  required VoidCallback clear,
  required bool hasMore,
  required bool isFetchingMore,
}) {
  if (players.isEmpty) {
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              loadFailed
                  ? 'Could not load players.'
                  : isSearching
                  ? 'No players found'
                  : 'No players available yet.',
              textAlign: TextAlign.center,
              style: AppTypography.textSmRegular.copyWith(
                color: context.textInk(0.6),
              ),
            ),
            if (loadFailed || !isSearching)
              TextButton(onPressed: retry, child: const Text('Try again')),
            if (isSearching)
              TextButton(onPressed: clear, child: const Text('Clear search')),
          ],
        ),
      ),
    );
  }

  return ListView.builder(
    controller: controller,
    padding: EdgeInsets.zero,
    physics: const BouncingScrollPhysics(),
    itemCount: players.length + (hasMore ? 1 : 0),
    itemBuilder: (context, index) {
      // Loading indicator at bottom
      if (index >= players.length) {
        return AnimatedOpacity(
          opacity: isFetchingMore ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 200),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 20.sp),
            child: Center(
              child: SizedBox(
                width: 24.sp,
                height: 24.sp,
                child: CircularProgressIndicator(
                  color: context.textInk(0.6),
                  strokeWidth: 2.5,
                ),
              ),
            ),
          ),
        );
      }

      final player = players[index];
      final fideId = player['fideId']?.toString() ?? '';
      final isSelected = selectedIds.contains(fideId);
      // Only animate first batch, skip animation for loaded items
      final shouldAnimate = index < 15;
      final delay = shouldAnimate ? (index * 18).ms : Duration.zero;

      final tile = _PlayerTile(
        key: ValueKey(fideId),
        player: player,
        isSelected: isSelected,
        onTap: () => onToggle(player),
      );

      return shouldAnimate
          ? tile
                .animate(delay: delay)
                .fadeIn(duration: 300.ms, curve: _springCurve)
                .move(begin: const Offset(0, 8), curve: _springCurve)
          : tile;
    },
  );
}

/// Toggle favorite - must be instant for UI, async ops fire in background
void _toggleFavorite(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic> player, {
  bool isOnboarding = false,
}) {
  final fideId = player['fideId']?.toString();
  if (fideId == null || fideId.isEmpty) return;

  final supabaseUser = Supabase.instance.client.auth.currentUser;
  // Guests persist favorites like anyone else — any session can write its own
  // Supabase rows. Only a sessionless user defers to pending selections.
  final canPersist = supabaseUser != null;

  final currentSelected = ref.read(onboardingSelectedFideIdsProvider);
  final isAdding = !currentSelected.contains(fideId);

  // Non-onboarding flow: check auth first, then toggle
  if (!isOnboarding) {
    requireFullAuthGuard(context).then((allowed) async {
      if (!allowed) return;
      if (!context.mounted) return;

      // Check favorite limit before adding
      if (isAdding) {
        final canAdd = await canAddMoreFavorites(
          context,
          ref,
          isOnboarding: false,
        );
        if (!canAdd) return;
      }

      _performToggle(
        ref,
        player,
        fideId,
        supabaseUser,
        canPersist,
        isOnboarding: false,
      );
    });
    return;
  }

  // Onboarding flow: check limit before adding
  if (isAdding) {
    canAddMoreFavorites(
      context,
      ref,
      isOnboarding: true,
      currentSelectedCount: currentSelected.length,
    ).then((canAdd) {
      if (!canAdd) return;
      _performToggle(
        ref,
        player,
        fideId,
        supabaseUser,
        canPersist,
        isOnboarding: true,
      );
    });
    return;
  }

  // Removing — always allowed
  _performToggle(
    ref,
    player,
    fideId,
    supabaseUser,
    canPersist,
    isOnboarding: true,
  );
}

/// Performs the actual toggle - all sync, async ops fire in background
void _performToggle(
  WidgetRef ref,
  Map<String, dynamic> player,
  String fideId,
  User? supabaseUser,
  bool canPersist, {
  required bool isOnboarding,
}) {
  // INSTANT UI UPDATE - this is sync, happens immediately
  final notifier = ref.read(onboardingSelectedFideIdsProvider.notifier);
  final updated = Set<String>.from(notifier.state);
  if (updated.contains(fideId)) {
    updated.remove(fideId);
  } else {
    updated.add(fideId);
  }
  notifier.state = updated;
  final isSelected = updated.contains(fideId);

  // Analytics - fire and forget
  AnalyticsService.instance.trackEventDetached(
    'Onboarding Player Toggled',
    properties: {
      'fide_id': fideId,
      'player_name': (player['name'] ?? '').toString().trim(),
      'player_title': player['title']?.toString(),
      'country_code': player['fed']?.toString(),
      'rating': player['rating'],
      'is_selected': isSelected,
      'selected_count': updated.length,
    },
  );

  // Fire off remote/local toggles without blocking
  unawaited(ref.read(onboardingPlayerProvider.notifier).toggleFavorite(fideId));

  // Store in pending favorites provider (sync operation)
  // Note: playerName should NOT include title - title is stored separately in metadata
  ref
      .read(pendingFavoriteSelectionsProvider.notifier)
      .setSelection(
        PendingFavoritePlayer(
          fideId: fideId,
          playerName: (player['name'] ?? '').toString().trim(),
          countryCode: player['fed']?.toString(),
          rating: player['rating'] as int?,
          title: player['title']?.toString(),
          isSelected: isSelected,
        ),
      );

  // Background sync to Supabase - fire and forget
  if (isOnboarding) {
    // ONBOARDING FLOW: Only use pendingFavoriteSelectionsProvider
    // and let flushToSupabase() handle the actual DB write at the end.
    // This prevents double-syncing (which causes duplicate UI issues).
    if (supabaseUser != null && supabaseUser.isAnonymous == true) {
      // User is anonymous - flush pending favorites in background
      unawaited(
        ref.read(pendingFavoriteSelectionsProvider.notifier).flushToSupabase(),
      );
    }
    // For fully authenticated users during onboarding, pending selections
    // will be flushed in markOnboardingComplete() - don't double-sync here
  } else {
    // NON-ONBOARDING FLOW: Sync directly to Supabase for authenticated users
    if (canPersist) {
      unawaited(
        Future(() async {
          try {
            // Note: name should NOT include title - title is stored separately
            final playerModel = PlayerStandingModel(
              name: (player['name'] ?? '').toString().trim(),
              countryCode: player['fed']?.toString() ?? '',
              score: player['rating'] ?? 0,
              scoreChange: 0,
              matchScore: null,
              fideId: int.tryParse(fideId),
              title: player['title']?.toString(),
            );

            await ref
                .read(favoriteStandingsPlayerService)
                .toggleFavorite(playerModel);
            ref.read(favoritesVersionProvider.notifier).state++;
          } catch (e) {
            if (kDebugMode) {
              debugPrint('Failed to sync favorite: $e');
            }
          }
        }),
      );
    } else if (supabaseUser != null) {
      // User is anonymous outside onboarding - flush pending favorites
      unawaited(
        ref.read(pendingFavoriteSelectionsProvider.notifier).flushToSupabase(),
      );
    }
  }
}

class _PlayerTile extends HookWidget {
  const _PlayerTile({
    super.key,
    required this.player,
    required this.isSelected,
    required this.onTap,
  });

  final Map<String, dynamic> player;
  final bool isSelected;
  final VoidCallback onTap;

  String get _playerName {
    final title = (player['title'] ?? '').toString().trim();
    final name = (player['name'] ?? '').toString().trim();
    return [title, name].where((part) => part.isNotEmpty).join(' ');
  }

  String get _initials {
    final name = (player['name'] ?? '').toString().trim();
    final parts = name.split(', ');
    if (parts.length >= 2) {
      return '${parts[1][0]}${parts[0][0]}'.toUpperCase();
    }
    final words = name.split(' ');
    if (words.length >= 2) {
      return '${words[0][0]}${words[1][0]}'.toUpperCase();
    }
    return name.substring(0, name.length >= 2 ? 2 : name.length).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final isPressed = useState(false);
    final rating = player['rating'] ?? 0;
    final countryCode = player['fed']?.toString() ?? '';
    final fideId = player['fideId']?.toString() ?? '';
    final flagEmoji = CountryUtils.toFlagEmoji(countryCode);

    return GestureDetector(
      onTapDown: (_) => isPressed.value = true,
      onTapUp: (_) {
        isPressed.value = false;
        HapticFeedback.selectionClick();
        onTap();
      },
      onTapCancel: () => isPressed.value = false,
      child: AnimatedScale(
        scale: isPressed.value ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 100),
        curve: _snappyCurve,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 10.sp),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: context.colors.divider)),
          ),
          child: Row(
            children: [
              // Player photo avatar
              _PlayerAvatar(fideId: fideId, initials: _initials, size: 44),
              SizedBox(width: 12.w),
              // Player info with flag emoji
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _playerName,
                      style: AppTypography.textSmMedium.copyWith(
                        color: context.colors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: 2.h),
                    Row(
                      children: [
                        if (flagEmoji.isNotEmpty)
                          Padding(
                            padding: EdgeInsets.only(right: 6.w),
                            child: Text(
                              flagEmoji,
                              style: TextStyle(fontSize: 13.f),
                            ),
                          ),
                        Text(
                          '$rating',
                          style: AppTypography.textXsRegular.copyWith(
                            color: context.textInk(0.6),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: 10.w),
              _FollowPill(following: isSelected),
            ],
          ),
        ),
      ),
    );
  }
}

/// Says what a tap did: "Follow" until it is followed, then "Following".
class _FollowPill extends StatelessWidget {
  const _FollowPill({required this.following});

  final bool following;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ink = following ? colors.accentText : colors.textPrimary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: _snappyCurve,
      constraints: BoxConstraints(minHeight: 34.h.clamp(32, 44)),
      padding: EdgeInsets.symmetric(horizontal: 13.w, vertical: 6.h),
      decoration: ShapeDecoration(
        color: following ? colors.accentText.withValues(alpha: .14) : null,
        shape: StadiumBorder(
          side: BorderSide(
            color: following
                ? colors.accentText
                : colors.textPrimary.withValues(alpha: .32),
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (following) ...[
            Icon(Icons.check_rounded, size: 15.ic, color: ink),
            SizedBox(width: 5.w),
          ],
          Text(
            following ? 'Following' : 'Follow',
            style: AppTypography.textXsMedium.copyWith(color: ink),
          ),
        ],
      ),
    );
  }
}

/// "2 of 3 selected", with a dot filled for each pick.
class _SelectionCount extends StatelessWidget {
  const _SelectionCount(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          for (var i = 0; i < kFreeFavoriteLimit; i++)
            Container(
              width: 8.sp,
              height: 8.sp,
              margin: EdgeInsets.only(right: 5.w),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < count
                    ? colors.accentText
                    : colors.textPrimary.withValues(alpha: .2),
              ),
            ),
          SizedBox(width: 5.w),
          Flexible(
            child: Text(
              // An account that follows more than the free three keeps them.
              count > kFreeFavoriteLimit
                  ? '$count selected'
                  : '$count of $kFreeFavoriteLimit selected',
              style: AppTypography.textSmMedium.copyWith(
                color: colors.accentText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FreeLimitNote extends StatelessWidget {
  const _FreeLimitNote();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20.sp, 10.sp, 20.sp, 0),
    child: Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 14.sp, vertical: 11.sp),
      decoration: BoxDecoration(
        color: context.colors.textPrimary.withValues(alpha: .05),
        borderRadius: BorderRadius.circular(14.br),
        border: Border.all(
          color: context.colors.textPrimary.withValues(alpha: .1),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18.ic,
            color: context.colors.accentText,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              'That’s your $kFreeFavoriteLimit free players. Premium removes '
              'the limit.',
              style: AppTypography.textXsRegular.copyWith(
                color: context.textInk(0.75),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Widget to display player photo with fallback to initials
class _PlayerAvatar extends HookWidget {
  const _PlayerAvatar({
    required this.fideId,
    required this.initials,
    required this.size,
  });

  final String fideId;
  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    final photoUrl = useState<String?>(null);

    useEffect(() {
      photoUrl.value = null;
      if (fideId.isNotEmpty) {
        FidePhotoService.getPhotoUrlOrNull(fideId).then((url) {
          if (url != null) {
            photoUrl.value = url;
          }
        });
      }
      return null;
    }, [fideId]);

    return PlayerInitialsAvatarCompact(
      photoUrl: photoUrl.value,
      initials: initials,
      size: size.w,
      borderRadius: size.w / 2, // Circular
    );
  }
}
