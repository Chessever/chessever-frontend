import 'dart:async';

import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/repository/rankings/rankings_repository.dart';
import 'package:chessever2/screens/favorites/rankings/ranking_filter_controls.dart';
import 'package:chessever2/screens/favorites/rankings/ranking_filters.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/player_profile/utils/player_menu_actions.dart';
import 'package:chessever2/screens/player_profile/widgets/lifted_row_menu.dart';
import 'package:chessever2/screens/rankings/rankings_common.dart';
import 'package:chessever2/screens/search/search_page_sections.dart'
    show toggleSearchPlayerFavorite;
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_limits.dart';
import 'package:chessever2/widgets/figma_player_card.dart';
import 'package:chessever2/widgets/search_no_matches.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Players by FIDE rating: the world's, or [federation]'s. [search] narrows
/// the chosen list, and the matches keep their place in it.
class RankedPlayersView extends ConsumerStatefulWidget {
  const RankedPlayersView({super.key, this.federation, this.search = ''});

  final RankedFederation? federation;
  final String search;

  @override
  ConsumerState<RankedPlayersView> createState() => _RankedPlayersViewState();
}

class _RankedPlayersViewState extends ConsumerState<RankedPlayersView>
    with AutomaticKeepAliveClientMixin {
  RankingFilters _filters = RankingFilters.defaults;
  FeaturedRanking? _featured;

  @override
  bool get wantKeepAlive => true;

  void _choose(VoidCallback change) {
    HapticFeedbackService.selection();
    FocusScope.of(context).unfocus();
    setState(change);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final federation = widget.federation;
    final search = clipSearchText(widget.search);
    final RankingQuery whole = (
      category: federation != null
          ? null
          : _featured?.slug ??
                rankingCategorySlug(_filters.timeControl, _filters.category),
      country: federation?.code,
      list: _filters.timeControl,
      all: _filters.activity == RankingActivity.all,
      search: '',
    );
    // The server looks up nothing shorter.
    final searching = search.characters.length >= 2;
    final RankingQuery query = searching
        ? (
            category: whole.category,
            country: whole.country,
            list: whole.list,
            all: whole.all,
            search: search,
          )
        : whole;
    final provider = rankedPlayersProvider(query);
    final state = ref.watch(provider);
    void read() => unawaited(ref.read(provider.notifier).load());
    final error = state.error;

    return RankingListView(
      listKey: query,
      onRefresh: () async {
        ref.invalidate(provider);
        if (federation != null) ref.invalidate(federationFactsProvider(whole));
        await ref
            .read(provider.notifier)
            .stream
            .firstWhere((state) => !state.loading, orElse: () => state)
            .timeout(const Duration(seconds: 40), onTimeout: () => state);
      },
      // A failed page waits for Retry instead of asking on every scroll.
      onNearEnd:
          state.players.isEmpty || state.nextCursor == null || error != null
          ? null
          : read,
      filters: RankingFilterControls(
        filters: _filters,
        activityInRail: true,
        showCategories: federation == null,
        choices: [
          if (federation == null)
            for (final featured in FeaturedRanking.values)
              (
                label: featured.label,
                selected: featured == _featured,
                onTap: () => _choose(() {
                  _featured = featured;
                  _filters = RankingFilters.defaults.copyWith(
                    activity: _filters.activity,
                  );
                }),
              ),
        ],
        onChanged: (filters) => _choose(() {
          // Active and All split a featured list too; anything else leaves it.
          if (filters.activity == _filters.activity) _featured = null;
          _filters = filters;
        }),
      ),
      slivers: [
        if (federation != null && !searching)
          SliverToBoxAdapter(
            child: _FederationFactsLine(federation: federation, query: whole),
          ),
        SliverList.builder(
          itemCount: state.players.length,
          itemBuilder: (context, index) => _RankedPlayerRow(
            player: state.players[index],
            rank: searching ? state.players[index].listRank : index + 1,
          ),
        ),
        SliverToBoxAdapter(
          child: error != null
              ? error is RankingsRequestException && error.statusCode == 429
                    ? RankingNote(
                        'Too many searches. Try again in a minute.',
                        action: 'Retry',
                        onAction: read,
                      )
                    : RankingNote.error(error, onRetry: read)
              : state.loading || state.nextCursor != null
              ? const RankingSpinner()
              : state.players.isNotEmpty
              ? const SizedBox.shrink()
              : searching
              ? SearchNoMatches(query: search, subject: 'players')
              : const RankingNote('No rated players in this list.'),
        ),
      ],
    );
  }
}

/// What the federation's list holds: how many players, and its place among
/// the federations.
class _FederationFactsLine extends ConsumerWidget {
  const _FederationFactsLine({required this.federation, required this.query});

  final RankedFederation federation;
  final RankingQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final facts = ref.watch(federationFactsProvider(query)).valueOrNull;
    final number = NumberFormat.decimalPattern('en');
    String count(int? value) => value == null ? '–' : number.format(value);
    final cells = [
      if (federation.rank != null) ('#${federation.rank}', 'World'),
      if (federation.average != null) ('${federation.average}', 'Top 10 avg.'),
      (count(facts?.players), 'Players'),
      (count(facts?.grandmasters), 'GMs'),
      (count(facts?.women), 'Women'),
      (count(facts?.juniors), 'Under 20'),
    ];
    return RankingCard(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 12.h),
        child: Row(
          children: [
            for (final (value, label) in cells)
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      Text(
                        value,
                        style: AppTypography.textSmBold.copyWith(
                          color: context.colors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        label,
                        style: AppTypography.textXsRegular.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RankedPlayerRow extends ConsumerWidget {
  const _RankedPlayerRow({required this.player, required this.rank});

  final RankedPlayer player;
  final int? rank;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = PlayerStandingModel(
      name: player.name,
      countryCode: player.federation,
      title: player.title,
      score: player.rating ?? 0,
      hasRating: player.rating != null,
      scoreChange: 0,
      matchScore: null,
      fideId: player.fideId,
    );
    // A profile and a favorite carry the classical rating, whichever list
    // they come from.
    final identity = shown.copyWith(
      score: player.classical ?? 0,
      hasRating: player.classical != null,
    );
    final isFavorite =
        ref
            .watch(favoritePlayersProviderNew)
            .valueOrNull
            ?.any(
              (favorite) => favoritePlayerMatchesIdentity(
                favorite,
                fideId: '${player.fideId}',
                playerName: player.name,
              ),
            ) ??
        false;
    void open() => unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerProfileScreen(
            fideId: player.fideId,
            playerName: player.name,
            title: player.title,
            federation: player.federation,
            rating: player.classical,
          ),
        ),
      ),
    );
    void toggle() => unawaited(
      toggleSearchPlayerFavorite(
        context,
        ref,
        identity,
        isFavorite: isFavorite,
        analyticsSource: 'rankings',
      ),
    );
    final peak = player.peakRating;
    final period = player.peakPeriod;
    // The rank column holds three digits; a longer one leads the line below.
    final rank = this.rank;
    final inColumn = rank == null || rank < 1000;
    final detail = [
      if (!inColumn) '#${NumberFormat.decimalPattern('en').format(rank)}',
      if (player.birthYear != null) 'Born ${player.birthYear}',
      if (peak != null)
        'Peak $peak${period == null ? '' : ', ${DateFormat('MMM yyyy', 'en_US').format(period)}'}',
    ].join(' · ');
    return LiftedRowMenu(
      onPreviewTap: open,
      actions: (rowContext) => playerStandingMenuActions(
        rowContext,
        ref,
        identity,
        onOpen: open,
        extra: [
          LibraryMenuAction(
            icon: isFavorite
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            label: isFavorite ? 'Remove from favorites' : 'Add to favorites',
            onSelected: toggle,
          ),
        ],
      ),
      child: RankingCard(
        child: FigmaPlayerCard(
          player: shown,
          rank: rank,
          showRank: rank != null && inColumn,
          isFavorite: isFavorite,
          isInactive: player.inactive,
          detail: detail.isEmpty ? null : detail,
          showDivider: false,
          onTap: open,
          onToggleFavorite: toggle,
        ),
      ),
    );
  }
}
