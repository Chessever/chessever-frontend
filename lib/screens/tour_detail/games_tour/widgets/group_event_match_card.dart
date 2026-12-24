import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/grid_game_card_wrapper_widget.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/group_event_games_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/group_event_match_card_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/match_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_player_nav.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_space_shortcut.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:chessever2/utils/location_service_provider.dart';
import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/widgets/paywall/past_event_access.dart';

class GroupEventMatchCard extends ConsumerWidget {
  final String roundTitle;
  final List<MatchWithComparison> games;
  final GamesScreenModel gamesData;
  final GamesListViewMode gamesListViewMode;
  final void Function(int)? onReturnFromChessboard;
  final Map<String, LiveGamesBatchKey>? liveBatchKeyByGameId;
  final bool allowStockfishFallback;
  final bool streamEnabled;

  const GroupEventMatchCard({
    super.key,
    required this.roundTitle,
    required this.games,
    required this.gamesData,
    required this.gamesListViewMode,
    this.onReturnFromChessboard,
    this.liveBatchKeyByGameId,
    this.allowStockfishFallback = true,
    this.streamEnabled = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // No team names (see [isNamedTeamMatchup]): a blank header would merge
    // separate matches into one score and open a team score card for no team.
    if (!isNamedTeamMatchup(roundTitle)) return _buildGamesList(context, ref);

    final team1Name = roundTitle.split(' vs ').first;
    final country1 = ref
        .read(locationServiceProvider)
        .getValidCountryCodeFromName(team1Name);
    final team2Name = roundTitle.split(' vs ').last;
    final country2 = ref
        .read(locationServiceProvider)
        .getValidCountryCodeFromName(team2Name);

    final matchScore = ref
        .read(groupEventMatchCardProvider)
        .getMatchScore(matchList: games, team: team1Name);
    final team1ScoreStr =
        matchScore.first % 1 == 0
            ? matchScore.first.toStringAsFixed(0)
            : matchScore.first.toStringAsFixed(1);
    final team2ScoreStr =
        matchScore.last % 1 == 0
            ? matchScore.last.toStringAsFixed(0)
            : matchScore.last.toStringAsFixed(1);

    // Decisive match → winner score in primary (brand), loser in red, mirroring
    // the per-game result coloring in the board player rows. Draw stays neutral.
    final lost = context.accentInk(
      context.colors.danger,
      on: context.colors.eventCard,
    );
    final isMatchDraw = matchScore.first == matchScore.last;
    final team1ScoreColor =
        isMatchDraw
            ? context.colors.textPrimary
            : matchScore.first > matchScore.last
            ? context.colors.accentText
            : lost;
    final team2ScoreColor =
        isMatchDraw
            ? context.colors.textPrimary
            : matchScore.last > matchScore.first
            ? context.colors.accentText
            : lost;

    // Use match key from roundTitle (Team1 vs Team2)
    final matchKey = roundTitle;
    final isExpanded = ref.watch(matchExpansionStateProvider(matchKey));

    final radius = Radius.circular(12.br);
    final cardBorderRadius = BorderRadius.circular(12.br);
    final headerBorderRadius =
        isExpanded
            ? BorderRadius.only(topLeft: radius, topRight: radius)
            : cardBorderRadius;

    // One header, two uses: the live row, and the copy that lifts into the
    // focus menu (always fully rounded, since it floats alone there).
    Widget buildHeader(BorderRadius radius) {
      return InkWell(
        onTap: () {
          ref.read(matchExpansionProvider.notifier).toggleMatch(matchKey);
        },
        child: Container(
          height: context.textExtent(60.h),
          padding: EdgeInsets.only(left: 12.sp, right: 12.sp),
          decoration: BoxDecoration(
            color: context.colors.eventCard,
            borderRadius: radius,
            border: Border.all(color: context.colors.eventCardEdge),
          ),
          child: Row(
            children: [
              // Phantom spacer mirroring the trailing expand-icon column so
              // the centre "score VS score" block stays optically centred in
              // the card no matter how long the team names are.
              SizedBox(width: 24.w),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    // Stop header InkWell from toggling expand; push keeps
                    // Games list mounted so scroll position is preserved.
                    openTeamScoreCard(context, ref, team1Name);
                  },
                  child: Row(
                    children: [
                      if (country1.isNotEmpty) ...[
                        CountryFlag.fromCountryCode(
                          country1,
                          theme: ImageTheme(height: 12.h, width: 16.w),
                        ),
                        SizedBox(width: 4.w),
                      ],
                      Expanded(
                        child: Text(
                          team1Name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.textXsMedium.copyWith(
                            color: context.colors.textPrimary,
                          ),
                          textAlign: TextAlign.left,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SizedBox(
                width: 26.w,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    team1ScoreStr,
                    style: AppTypography.textXsMedium.copyWith(
                      color: team1ScoreColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),

              SizedBox(
                width: 32.w,
                child: Center(
                  child: Text(
                    'VS',
                    textAlign: TextAlign.center,
                    style: AppTypography.textXsMedium.copyWith(
                      color: context.colors.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),

              SizedBox(
                width: 26.w,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    team2ScoreStr,
                    style: AppTypography.textXsMedium.copyWith(
                      color: team2ScoreColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),

              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    openTeamScoreCard(context, ref, team2Name);
                  },
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          team2Name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.textXsMedium.copyWith(
                            color: context.colors.textPrimary,
                          ),
                          textAlign: TextAlign.right,
                        ),
                      ),
                      if (country2.isNotEmpty) ...[
                        SizedBox(width: 4.w),
                        CountryFlag.fromCountryCode(
                          country2,
                          theme: ImageTheme(height: 12.h, width: 16.w),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Expand/collapse icon — fixed-width column mirrored by the
              // leading phantom spacer so the score block stays centred.
              SizedBox(
                width: 24.w,
                child: Icon(
                  isExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: context.textInk(0.5),
                  size: 20.sp,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: isExpanded
            ? context.colors.background
            : context.colors.eventCard,
        borderRadius: cardBorderRadius,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Long-press lifts the matchup into the shared focus menu: open
          // either team. The team names keep their own taps.
          Builder(
            builder:
                (headerContext) => GestureDetector(
                  behavior: HitTestBehavior.deferToChild,
                  onLongPress:
                      () => CardContextMenu.open(
                        headerContext,
                        // One row per team: open its scorecard.
                        actions:
                            (menuContext) => [
                              for (final teamName in [team1Name, team2Name])
                                ...teamMenuActions(
                                  context: menuContext,
                                  ref: ref,
                                  teamName: teamName,
                                  onOpen:
                                      () => openTeamScoreCard(
                                        context,
                                        ref,
                                        teamName,
                                      ),
                                  includeShare: false,
                                  nameInLabels: true,
                                ),
                            ],
                        preview: buildHeader(cardBorderRadius),
                      ),
                  child: buildHeader(headerBorderRadius),
                ),
          ),

          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child:
                isExpanded
                    ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          height: 10.h,
                          color: context.colors.background,
                        ),
                        _buildGamesList(context, ref),
                      ],
                    )
                    : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildGamesList(BuildContext context, WidgetRef ref) {
    final liveBatchKeyByGameId =
        this.liveBatchKeyByGameId ??
        buildGroupEventLiveBatchKeys(gamesData.gamesTourModels);

    switch (gamesListViewMode) {
      case GamesListViewMode.gamesCard:
        return GroupEventGamesCard(
          games: games,
          gamesData: gamesData,
          liveBatchKeyByGameId: liveBatchKeyByGameId,
          allowStockfishFallback: allowStockfishFallback,
          streamEnabled: streamEnabled,
          onReturnFromChessboard: onReturnFromChessboard,
        );
      case GamesListViewMode.chessBoardGrid:
        return _buildChessBoardGridView(context, ref, liveBatchKeyByGameId);
      case GamesListViewMode.chessBoard:
        return _buildChessBoardView(context, ref, liveBatchKeyByGameId);
    }
  }

  Widget _buildChessBoardGridView(
    BuildContext context,
    WidgetRef ref,
    Map<String, LiveGamesBatchKey> liveBatchKeyByGameId,
  ) {
    final gameIndexMap = gamesData.gameIndexById;
    final gutter = 9.w;

    return ListView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: (games.length / 2).ceil(), // Each row contains up to 2 games
      itemBuilder: (context, index) {
        final matchWithComparison = games[index * 2];
        final game2 =
            (index * 2 + 1) < games.length ? games[index * 2 + 1] : null;

        return Padding(
          // Each board's score hangs into the gutter on its left.
          padding: EdgeInsets.only(right: gutter, bottom: 12.sp),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SizedBox(width: gutter),
              Expanded(
                child: _buildGridChessBoard(
                  context,
                  ref,
                  matchWithComparison,
                  gameIndexMap[matchWithComparison.game.gameId] ?? -1,
                  liveBatchKeyByGameId,
                ),
              ),
              SizedBox(width: gutter),
              if (game2 != null)
                Expanded(
                  child: _buildGridChessBoard(
                    context,
                    ref,
                    game2,
                    gameIndexMap[game2.game.gameId] ?? -1,
                    liveBatchKeyByGameId,
                  ),
                )
              else
                // Keep the lone card at half-row width; without this the
                // single Expanded stretches it across the whole row.
                const Expanded(child: SizedBox()),
            ],
          ),
        );
      },
    );
  }

  Widget _buildChessBoardView(
    BuildContext context,
    WidgetRef ref,
    Map<String, LiveGamesBatchKey> liveBatchKeyByGameId,
  ) {
    // Use the games list from widget data to maintain correct order for group events
    final fullGamesList = gamesData.gamesTourModels;
    final gameIndexMap = gamesData.gameIndexById;

    return ListView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: games.length,
      itemBuilder: (context, index) {
        final matchWithComparison = games[index];
        final gameIndex = gameIndexMap[matchWithComparison.game.gameId] ?? -1;

        return Padding(
          padding: EdgeInsets.only(bottom: 12.sp),
          child: GameCardWrapperWidget(
            game: matchWithComparison.game,
            liveBatchKey: liveBatchKeyByGameId[matchWithComparison.game.gameId],
            gamesData: GamesScreenModel(
              gamesTourModels: fullGamesList,
              pinnedGamedIs: gamesData.pinnedGamedIs,
            ),
            gameIndex: gameIndex,
            isChessBoardVisible: true,
            navigationListPolicy: boardNavigationListPolicyForGamesData(
              gamesData,
            ),
            fixedBottomSide: teamOneBottomSide(matchWithComparison.comparison),
            allowStockfishFallback: allowStockfishFallback,
            streamEnabled: streamEnabled,
            onBeforeOpen: () => ensureEventGameAccess(
              context,
              tourId: matchWithComparison.game.tourId,
            ),
            onReturnFromChessboard: onReturnFromChessboard,
          ),
        );
      },
    );
  }

  Widget _buildGridChessBoard(
    BuildContext context,
    WidgetRef ref,
    MatchWithComparison matchWithComparison,
    int gameIndex,
    Map<String, LiveGamesBatchKey> liveBatchKeyByGameId,
  ) {
    // Use the games list from widget data to maintain correct order for group events
    final fullGamesList = gamesData.gamesTourModels;

    return GridGameCardWrapperWidget(
      key: ValueKey('game_${matchWithComparison.game.gameId}'),
      game: matchWithComparison.game,
      liveBatchKey: liveBatchKeyByGameId[matchWithComparison.game.gameId],
      orderedGames: fullGamesList,
      gameIndex: gameIndex,
      fixedBottomSide: teamOneBottomSide(matchWithComparison.comparison),
      onChangedWithLiveGames: (updatedGames) async {
        final allowed = await ensureEventGameAccess(
          context,
          tourId: matchWithComparison.game.tourId,
        );
        if (!allowed || !context.mounted) return;
        ref
            .read(gameCardWrapperProvider)
            .navigateToChessBoard(
              context: context,
              orderedGames: updatedGames,
              gameIndex: gameIndex,
              onReturnFromChessboard: onReturnFromChessboard,
              listPolicy: boardNavigationListPolicyForGamesData(gamesData),
            );
      },
      pinnedIds: gamesData.pinnedGamedIs,
      allowStockfishFallback: allowStockfishFallback,
      streamEnabled: streamEnabled,
      onPinToggle:
          (_) async => await ref
              .read(gamesTourScreenProvider.notifier)
              .togglePinGame(
                matchWithComparison.game.gameId,
                sourceTourId: matchWithComparison.game.tourId,
              ),
    );
  }
}

/// gameId -> shared chunked [LiveGamesBatchKey] over the whole event game set.
/// Content-stable (same scope + sorted ids -> equal key), so every match card
/// in the event resolves to the same batched realtime channels instead of
/// opening one channel per card.
Map<String, LiveGamesBatchKey> buildGroupEventLiveBatchKeys(
  List<GamesTourModel> games,
) {
  return liveBatchKeysForGames(games: games, scopePrefix: 'group_event_match');
}
