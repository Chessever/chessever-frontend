import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart'
    show LibraryMenuAction;
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/own_event_pin.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Wrapper widget for board mode chess boards that subscribes to live updates.
/// Similar to GridGameCardWrapperWidget but for the larger board view.
class BoardGameCardWrapperWidget extends ConsumerWidget {
  final GamesTourModel game;

  /// Callback that receives the live-updated games list for navigation.
  /// The list will have the current game replaced with the live-updated version.
  final void Function(List<GamesTourModel> updatedGames) onChangedWithLiveGames;
  final List<GamesTourModel> orderedGames;
  final int gameIndex;
  final List<String> pinnedIds;
  final void Function(GamesTourModel game)? onPinToggle;
  final bool allowStockfishFallback;
  final bool streamEnabled;
  final LiveGamesBatchKey? liveBatchKey;
  final ChessboardView viewSource;
  final PlayerProfileDataSource playerProfileDataSource;

  /// Whether the long-press menu offers Pin. Off for lists with no tour scope
  /// to pin into (Favorites, Countrymen).
  final bool showPin;

  /// In a list of games from many events: the card wears the pin of its own
  /// event, and Pin pins it there ([OwnEventPin]).
  final bool pinInOwnEvent;
  final List<LibraryMenuAction> Function(BuildContext context)? menuActions;
  final bool showMenuPreview;

  const BoardGameCardWrapperWidget({
    super.key,
    required this.game,
    required this.onChangedWithLiveGames,
    required this.orderedGames,
    required this.gameIndex,
    this.pinnedIds = const [],
    this.onPinToggle,
    this.allowStockfishFallback = true,
    this.streamEnabled = true,
    this.liveBatchKey,
    this.viewSource = ChessboardView.tour,
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showPin = true,
    this.pinInOwnEvent = false,
    this.menuActions,
    this.showMenuPreview = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveLiveBatchKey =
        liveBatchKey ??
        liveContextBatchKeyForGame(
          game: game,
          contextGames: orderedGames,
          scopePrefix: 'mobile_board_context',
        );
    // Watch live game updates for ongoing games
    // Use gameId as the stable key to prevent provider recreation
    final liveGame = watchLiveGamePosition(
      ref,
      game,
      batchKey: effectiveLiveBatchKey,
      streamEnabled: streamEnabled,
    );
    final liveRoundRow = watchLiveRoundRow(
      ref,
      liveGame,
      batchKey: effectiveLiveBatchKey,
      streamEnabled: streamEnabled,
    );
    final effectiveAllowStockfishFallback =
        streamEnabled &&
        allowStockfishFallback &&
        !ref.watch(liveGameCardsPausedProvider) &&
        ref.watch(shouldStreamProvider);

    final ownPin = pinInOwnEvent ? watchOwnEventPin(ref, liveGame) : null;
    final togglePin = onPinToggle ?? ownPin?.toggle;

    // Build updated games list with the live game data
    List<GamesTourModel> getUpdatedGamesList() {
      final games = List<GamesTourModel>.from(orderedGames);
      if (gameIndex >= 0 && gameIndex < games.length) {
        games[gameIndex] = liveGame;
      }
      return games;
    }

    return ChessBoardFromFENNew(
      key: ValueKey('board_game_${liveGame.gameId}'),
      gamesTourModel: liveGame,
      liveRoundRow: liveRoundRow,
      onChanged: () => onChangedWithLiveGames(getUpdatedGamesList()),
      pinnedIds: ownPin?.ids ?? pinnedIds,
      onPinToggle: (game) => togglePin?.call(game),
      allowStockfishFallback: effectiveAllowStockfishFallback,
      liveBatchKey: effectiveLiveBatchKey,
      scoreCardViewSource: viewSource,
      scoreCardGamesContext: getUpdatedGamesList(),
      playerProfileDataSource: playerProfileDataSource,
      showPin: showPin && togglePin != null && (ownPin?.offered ?? true),
      menuActions: menuActions,
      showMenuPreview: showMenuPreview,
    );
  }
}
