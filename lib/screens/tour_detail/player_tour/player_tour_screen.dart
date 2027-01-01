import 'package:chessever2/screens/standings/player_standing_section_select.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart';
import 'package:chessever2/screens/standings/steps/standings_steps_provider.dart';
import 'package:chessever2/screens/standings/steps/standings_steps_view.dart';
import 'package:chessever2/screens/tour_detail/about/event_page_provider.dart'
    show standingsAreOnlyPlayersProvider;
import 'package:chessever2/screens/tour_detail/about/results_cover.dart';
import 'package:chessever2/screens/tour_detail/before_start/event_before_start_provider.dart';
import 'package:chessever2/screens/tour_detail/widgets/event_games_list_end.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_player_nav.dart';
import 'package:chessever2/screens/group_event/widget/empty_widget.dart';
import 'package:chessever2/screens/tour_detail/combined/standings_category_scope.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/figma_player_card.dart';
import 'package:chessever2/widgets/scroll_to_top_bus.dart';
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

String _standingsScrollBucket(String query) {
  final normalized = query.toLowerCase().trim();
  return normalized.isEmpty ? 'standings:all' : 'standings:search:$normalized';
}

/// The outer PlayerTourScreen intentionally does NOT watch the search query.
/// Only the inner [_StandingsList] subscribes to it, which keeps the outer
/// page stable across keystrokes and live-round rebuilds.
class PlayerTourScreen extends ConsumerStatefulWidget {
  const PlayerTourScreen({super.key});

  @override
  ConsumerState<PlayerTourScreen> createState() => _PlayerTourScreenState();
}

class _PlayerTourScreenState extends ConsumerState<PlayerTourScreen>
    with AutomaticKeepAliveClientMixin, ScrollToTopListenerMixin {
  late final ScrollController _scrollController;
  late String _scrollBucket;
  final Map<String, double> _scrollOffsets = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void onScrollToTopRequested() {
    animateScrollControllerToTop(_scrollController);
  }

  @override
  void initState() {
    super.initState();
    _scrollBucket = _standingsScrollBucket(
      ref.read(standingsSearchQueryProvider),
    );
    _scrollController = ScrollController()..addListener(_rememberScrollOffset);
  }

  @override
  void dispose() {
    _rememberScrollOffset();
    _scrollController
      ..removeListener(_rememberScrollOffset)
      ..dispose();
    super.dispose();
  }

  void _rememberScrollOffset() {
    if (!_scrollController.hasClients) return;
    _scrollOffsets[_scrollBucket] = _scrollController.offset;
  }

  void _restoreScrollOffset() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      final target = (_scrollOffsets[_scrollBucket] ?? 0)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if ((position.pixels - target).abs() > 0.5) {
        _scrollController.jumpTo(target);
      }
    });
  }

  void _handleSearchQueryChanged(String query) {
    final nextBucket = _standingsScrollBucket(query);
    if (nextBucket == _scrollBucket) return;

    // A search starts among everybody, not only among the favorites or the
    // countrymen the table is down to.
    if (query.trim().isNotEmpty) {
      final tourId = ref
          .read(tourDetailScreenProvider)
          .valueOrNull
          ?.aboutTourModel
          .id;
      if (tourId != null) {
        ref.read(standingsFilterProvider(tourId).notifier).state = null;
      }
    }

    _rememberScrollOffset();
    _scrollBucket = nextBucket;
    _restoreScrollOffset();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<String>(standingsSearchQueryProvider, (_, next) {
      _handleSearchQueryChanged(next);
    });

    final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
    final tourId = detail?.aboutTourModel.id ?? '';
    final tour = detail?.tours
        .where((item) => item.tour.id == tourId)
        .firstOrNull
        ?.tour;
    final sections = tour?.info.playerStandingSections ?? const [];
    // Tablet-specific padding
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 16.sp,
      tablet: 24.sp,
    );

    final standings = Center(
      key: e2eKey(E2eIds.standingsRoot),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ResponsiveHelper.contentMaxWidth),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (sections.isNotEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                child: PlayerStandingSectionSelect(
                  tourId: tourId,
                  sections: sections,
                ),
              ),
            Expanded(
              child: _StandingsList(
                controller: _scrollController,
                gutter: horizontalPadding,
              ),
            ),
          ],
        ),
      ),
    );
    return CoveredResults(child: standings);
  }
}

/// Only this subtree re-runs when the search query changes. The search bar
/// itself is rendered above the tab switcher in TournamentDetailScreen.
class _StandingsList extends ConsumerWidget {
  const _StandingsList({required this.controller, required this.gutter});

  final ScrollController controller;

  /// Beside plain rows. The steps reach the screen's edges.
  final double gutter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = ref.watch(standingsStepsProvider);
    if (steps != null) {
      return StandingsStepsView(
        tourId: steps.tourId,
        table: steps.table,
        isSection: steps.section != null,
        controller: controller,
        query: ref.watch(standingsSearchQueryProvider),
        favorites:
            ref.watch(favoritePlayersProviderNew).valueOrNull ??
            const <FavoritePlayer>[],
        onOpen: (context, player) => openPlayerScoreCard(context, ref, player),
        onMenu: (context, player, {required isFavorite, required lifted}) =>
            _showStandingMenu(
              context,
              ref,
              player: player,
              isFavorite: isFavorite,
              onOpen: () => openPlayerScoreCard(context, ref, player),
              lifted: lifted,
            ),
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: _rows(context, ref),
    );
  }

  Widget _rows(BuildContext context, WidgetRef ref) {
    return ref
        .watch(playerTourScreenProvider)
        .when(
          // Keep the last-rendered list on screen while the provider
          // re-fires (live rounds tick games in steadily) — prevents a
          // flash-of-skeleton and the rank flicker that showed Mamedyarov as
          // #1 for one frame between #37 emissions.
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
          data: (allRanked) {
            final query = ref.watch(standingsSearchQueryProvider);
            final data = filterStandingsByQuery(allRanked, query);
            final isSearching = query.trim().isNotEmpty;
            final favorites = ref
                .watch(favoritePlayersProviderNew)
                .maybeWhen(
                  data: (players) => players,
                  orElse: () => const <FavoritePlayer>[],
                  skipLoadingOnRefresh: true,
                  skipLoadingOnReload: true,
                );
            // `playerTourScreenProvider.build` synchronously returns `[]`
            // while `tourDetailScreenProvider` is still loading OR has only
            // emitted a transient empty `aboutTourModel.id` (e.g. on a
            // deep-linked cold-start into the Standings tab), which would
            // otherwise paint the empty text for the few hundred ms
            // before the tour detail resolves. Treat that window as still
            // loading and render the skeleton instead.
            final tourDetailAsync = ref.watch(tourDetailScreenProvider);
            final tourDetailReady =
                tourDetailAsync.valueOrNull?.aboutTourModel.id.isNotEmpty ==
                true;
            final standingsHaventResolvedYet =
                data.isEmpty &&
                !isSearching &&
                !tourDetailAsync.hasError &&
                !tourDetailReady;
            if (standingsHaventResolvedYet) {
              return const StandingsLoadingList();
            }
            final scored =
                !ref.watch(standingsAreOnlyPlayersProvider) ||
                anyoneHasScored(allRanked);
            final emptyTitle = data.isNotEmpty
                ? ''
                : isSearching
                ? 'No players found matching your search'
                : watchStandingsEmptyTitle(ref);
            return ListView.builder(
              key: const PageStorageKey<String>('standings_list'),
              controller: controller,
              primary: false,
              padding: EdgeInsets.only(
                top: 8.sp,
                bottom: EventGamesListEnd.tableEnd(context),
              ),
              itemCount: data.isEmpty ? 1 : data.length,
              itemBuilder: (context, index) {
                if (data.isEmpty) {
                  return Padding(
                    padding: EdgeInsets.only(top: 48.h),
                    child: EmptyWidget(title: emptyTitle),
                  );
                }

                return StandingsPlayerRow(
                  player: data[index],
                  favorites: favorites,
                  showScore: scored,
                );
              },
            );
          },
          // Never paint errors as the loading skeleton — that made release-only
          // standings failures look like an infinite shimmer with no Sentry hit.
          error: (e, _) => Padding(
            padding: EdgeInsets.only(top: 48.h),
            child: EmptyWidget(
              title: "Couldn't load standings. Pull away and try again.",
            ),
          ),
          loading: () => const StandingsLoadingList(),
        );
  }
}

/// Whether a table has a point in it: "0" and "0 / 1" are none.
bool anyoneHasScored(Iterable<PlayerStandingModel> players) => players.any(
  (player) =>
      RegExp('[1-9½]').hasMatch((player.matchScore ?? '').split('/').first),
);

/// One player of a standings table: the row and its long-press menu.
///
/// Shared by the selected category's table and by every section of the
/// Combined Standings tab, where the row's own category decides which games
/// its score card loads (see [openPlayerScoreCard]).
class StandingsPlayerRow extends ConsumerWidget {
  const StandingsPlayerRow({
    super.key,
    required this.player,
    required this.favorites,
    this.showScore = true,
  });

  final PlayerStandingModel player;

  /// False before the first result: a column of zeros says nothing.
  final bool showScore;

  /// The reader's followed players, read once by the list.
  final List<FavoritePlayer> favorites;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFav =
        storedFavoriteFor(
          favorites,
          fideId: player.fideId?.toString(),
          name: player.name,
          countryCode: player.countryCode,
        ) !=
        null;
    final pair = _standingConsultationPair(context, ref, player.name);

    // Builder so the long-press menu anchors to this row's own box rather
    // than the list's sliver.
    return Builder(
      key: ValueKey(
        'standing_${player.fideId ?? player.gamebasePlayerId ?? player.name}',
      ),
      builder: (rowContext) {
        void openScorecard() => openPlayerScoreCard(rowContext, ref, player);
        return FigmaPlayerCard(
          player: player,
          rank: player.overallRank,
          isFavorite: isFav,
          showFavoriteButton: false,
          trailing: showScore ? null : const SizedBox.shrink(),
          consultationPair: pair,
          onTap: openScorecard,
          onLongPress: (_) => _showStandingMenu(
            rowContext,
            ref,
            player: player,
            isFavorite: isFav,
            onOpen: openScorecard,
            pair: pair,
          ),
        );
      },
    );
  }
}

/// The pair a standings row's side stands for (`tours.info.consultationPairs`
/// of the row's category, the selected tour or a sibling tour of the event),
/// or null for every 1v1 row, which then renders exactly as before.
ConsultationPair? _standingConsultationPair(
  BuildContext context,
  WidgetRef ref,
  String sideName,
) {
  ref.watch(consultationPairsRevisionProvider);
  final registry = ConsultationPairRegistry.instance;
  if (!registry.isPairSide(sideName)) return null;
  final detail = ref.read(tourDetailScreenProvider).valueOrNull;
  return registry.lookupInTours([
    StandingsCategoryScope.tourIdOf(context),
    detail?.aboutTourModel.id,
    ...?detail?.tours.map((tour) => tour.tour.id),
  ], sideName);
}

/// Long-press menu for a standings row: open the row, or pin the player (or
/// their Games tab) into My Space.
void _showStandingMenu(
  BuildContext context,
  WidgetRef ref, {
  required PlayerStandingModel player,
  required bool isFavorite,
  required VoidCallback onOpen,
  ConsultationPair? pair,
  WidgetBuilder? lifted,
}) {
  final playerDraft = spacePlayerDraft(
    playerName: player.name,
    fideId: player.fideId,
    title: player.title,
    federation: player.countryCode,
    rating: player.score,
    gamebasePlayerId: player.gamebasePlayerId,
    memorialSourceIdentity: player.memorialSourceIdentity,
    memorialRouteId: player.memorialRouteId,
  );
  final gamesDraft = spacePlayerGamesDraft(
    playerName: player.name,
    fideId: player.fideId,
    title: player.title,
    federation: player.countryCode,
    rating: player.score,
    gamebasePlayerId: player.gamebasePlayerId,
    memorialSourceIdentity: player.memorialSourceIdentity,
    memorialRouteId: player.memorialRouteId,
  );
  showLibraryContextMenu(
    context: context,
    previewBuilder:
        lifted ??
        (_) => FigmaPlayerCard(
          player: player,
          rank: player.overallRank,
          isFavorite: isFavorite,
          showFavoriteButton: false,
          consultationPair: pair,
          onTap: () {},
        ),
    onPreviewTap: onOpen,
    actions: [
      LibraryMenuAction(
        icon: Icons.open_in_new_rounded,
        label: 'Open scorecard',
        onSelected: onOpen,
      ),
      labeledSpaceMenuAction(
        context: context,
        ref: ref,
        draft: playerDraft,
        addLabel: 'Add player to My Space',
        removeLabel: 'Remove player from My Space',
      ),
      labeledSpaceMenuAction(
        context: context,
        ref: ref,
        draft: gamesDraft,
        addLabel: 'Add Games tab to My Space',
        removeLabel: 'Remove Games tab from My Space',
      ),
    ],
  );
}

/// Placeholder rows while a standings table loads.
class StandingsLoadingList extends StatelessWidget {
  const StandingsLoadingList({super.key});

  @override
  Widget build(BuildContext context) {
    final List<PlayerStandingModel> data = [
      PlayerStandingModel(
        countryCode: 'ARM',
        title: 'GM',
        name: 'Aronian, Levon',
        score: 2712,
        scoreChange: -12,
        matchScore: '5.0/9',
      ),
      PlayerStandingModel(
        countryCode: 'AZE',
        title: 'GM',
        name: 'Mamedyarov, Shakhriyar',
        score: 2704,
        scoreChange: 6,
        matchScore: '5.0/9',
      ),
      PlayerStandingModel(
        countryCode: 'USA',
        title: 'GM',
        name: 'Nakamura, Hikaru',
        score: 2698,
        scoreChange: -5,
        matchScore: '4.5/9',
      ),
      PlayerStandingModel(
        countryCode: 'ARM',
        title: 'GM',
        name: 'Nakamura, Hikaru',
        score: 2698,
        scoreChange: -5,
        matchScore: '4.5/9',
      ),
      PlayerStandingModel(
        countryCode: 'ARM',
        title: 'GM',
        name: 'Nakamura, Hikaru',
        score: 2698,
        scoreChange: -5,
        matchScore: '4.5/9',
      ),
      PlayerStandingModel(
        countryCode: 'ARM',
        title: 'GM',
        name: 'Nakamura, Hikaru',
        score: 2698,
        scoreChange: -5,
        matchScore: '4.5/9',
      ),
    ];

    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.only(bottom: EventGamesListEnd.tableEnd(context)),
      itemCount: data.length,
      itemBuilder: (context, index) {
        final player = data[index];
        return SkeletonWidget(
          child: FigmaPlayerCard(
            player: player,
            rank: index + 1,
            showFavoriteButton: false,
            onTap: () {},
          ),
        );
      },
    );
  }
}
