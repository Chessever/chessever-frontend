import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/chessboard/utils/game_list_snapshot.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/paywall/past_event_access.dart';

class GroupEventGamesCard extends StatelessWidget {
  const GroupEventGamesCard({
    required this.games,
    required this.gamesData,
    required this.onReturnFromChessboard,
    this.liveBatchKeyByGameId = const <String, LiveGamesBatchKey>{},
    this.allowStockfishFallback = true,
    this.streamEnabled = true,
    super.key,
  });

  final List<MatchWithComparison> games;
  final GamesScreenModel gamesData;
  final void Function(int)? onReturnFromChessboard;
  final Map<String, LiveGamesBatchKey> liveBatchKeyByGameId;
  final bool allowStockfishFallback;
  final bool streamEnabled;

  @override
  Widget build(BuildContext buildCxt) {
    // Use the games list from widget data to maintain correct order for group events
    final gameIndexMap = gamesData.gameIndexById;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var index = 0; index < games.length; index++) ...[
          if (index > 0) SizedBox(height: 12.sp),
          GroupEventGameCardTile(
            key: ValueKey('group_event_game_${games[index].game.gameId}'),
            match: games[index],
            gamesData: gamesData,
            gameIndex: gameIndexMap[games[index].game.gameId] ?? -1,
            liveBatchKey: liveBatchKeyByGameId[games[index].game.gameId],
            allowStockfishFallback: allowStockfishFallback,
            streamEnabled: streamEnabled,
            onReturnFromChessboard: onReturnFromChessboard,
          ),
        ],
      ],
    );
  }
}

class GroupEventGameCardTile extends ConsumerWidget {
  const GroupEventGameCardTile({
    required this.match,
    required this.gamesData,
    required this.gameIndex,
    required this.onReturnFromChessboard,
    required this.allowStockfishFallback,
    required this.streamEnabled,
    this.liveBatchKey,
    super.key,
  });

  final MatchWithComparison match;
  final GamesScreenModel gamesData;
  final int gameIndex;
  final void Function(int)? onReturnFromChessboard;
  final bool allowStockfishFallback;
  final bool streamEnabled;
  final LiveGamesBatchKey? liveBatchKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveLiveBatchKey =
        liveBatchKey ??
        liveContextBatchKeyForGame(
          game: match.game,
          contextGames: gamesData.gamesTourModels,
          scopePrefix: 'group_event_games_card',
        );
    final liveGame = watchLiveGame(
      ref,
      match.game,
      batchKey: effectiveLiveBatchKey,
      streamEnabled: streamEnabled,
    );
    final liveRoundRow = watchLiveRoundRow(
      ref,
      liveGame,
      batchKey: effectiveLiveBatchKey,
      streamEnabled: streamEnabled,
    );
    final liveMatch = MatchWithComparison(
      game: liveGame,
      comparison: match.comparison,
    );

    List<GamesTourModel> buildUpdatedGamesList() {
      return GameListSnapshot(
        gamesData.gamesTourModels,
        updates: {
          if (gameIndex >= 0 && gameIndex < gamesData.gamesTourModels.length)
            gameIndex: liveGame,
        },
      );
    }

    return RepaintBoundary(
      child: GameCard(
        // Use actual comparison to maintain team positions.
        matchComparison: liveMatch,
        liveRoundRow: liveRoundRow,
        viewSource: ChessboardView.tour,
        onPinToggle: (game) async {
          await ref
              .read(gamesTourScreenProvider.notifier)
              .togglePinGame(game.gameId, sourceTourId: game.tourId);
        },
        pinnedIds: gamesData.pinnedGamedIs,
        allowStockfishFallback: allowStockfishFallback,
        onTap: () async {
          final allowed = await ensureEventGameAccess(
            context,
            tourId: liveGame.tourId,
          );
          if (!allowed || !context.mounted) return;
          ref
              .read(gameCardWrapperProvider)
              .navigateToChessBoard(
                context: context,
                orderedGames: buildUpdatedGamesList(),
                gameIndex: gameIndex,
                onReturnFromChessboard: onReturnFromChessboard,
                listPolicy: boardNavigationListPolicyForGamesData(gamesData),
              );
        },
      ),
    );
  }
}
