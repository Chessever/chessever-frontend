import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/saved_game_edits.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/screens/chessboard/utils/game_share_utils.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever2/screens/library/utils/load_saved_analysis.dart';
import 'package:chessever2/screens/library/widgets/archive_game_actions.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/library/widgets/library_game_card.dart';
import 'package:chessever2/screens/library/widgets/swipe_action_card.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart'
    show withLiveRoundRow;
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/own_route.dart';
import 'package:chessever2/widgets/loading_popup.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/paywall/past_game_access.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class GamebaseSearchGameCard extends ConsumerStatefulWidget {
  const GamebaseSearchGameCard({
    super.key,
    required this.game,
    required this.allGames,
    required this.gameIndex,
    required this.onAdd,
    this.animationIndex = 0,
    this.showRound = true,
    this.showSwipeHint = false,
    // TODO: Re-enable gamebase button when ready
    // this.showGamebaseButton = true,
    this.showGamebaseButton = false,
    this.hideEventInfo = false,
    this.requirePremiumToAdd = true,
    this.playerProfileDataSource = PlayerProfileDataSource.twic,
    this.viewSource = ChessboardView.tour,
    this.navigationListPolicy = BoardNavigationListPolicy.preserve,
    this.onTap,
    this.liveRoundRow,
  });

  final GamesTourModel game;

  /// Newer than [game] where the feed runs late; only drawn.
  final LiveRoundRow? liveRoundRow;
  final List<GamesTourModel> allGames;
  final int gameIndex;
  final VoidCallback onAdd;
  final int animationIndex;
  final bool showRound;

  /// If true, shows a one-time swipe hint animation for this card.
  final bool showSwipeHint;

  /// If true, shows the gamebase (book) button in ChessBoardScreenNew.
  /// Set to false for Countrymen/Favorites context where gamebase is not yet available.
  final bool showGamebaseButton;

  /// If true, hides the event info button in ChessBoardScreenNew.
  /// Set to true for library/position analysis where event info is not relevant.
  final bool hideEventInfo;

  /// When false, swipe-to-add skips the premium paywall (e.g. Miniatures).
  final bool requirePremiumToAdd;

  final PlayerProfileDataSource playerProfileDataSource;

  /// Identifies the collection that owns [allGames]. The board must preserve
  /// that collection instead of replacing it with the tapped game's event.
  final ChessboardView viewSource;
  final BoardNavigationListPolicy navigationListPolicy;

  /// Optional tap callback. If provided, overrides default chessboard navigation.
  final VoidCallback? onTap;

  @override
  ConsumerState<GamebaseSearchGameCard> createState() =>
      _GamebaseSearchGameCardState();
}

class _GamebaseSearchGameCardState
    extends ConsumerState<GamebaseSearchGameCard> {
  bool _opening = false;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final shown = withLiveRoundRow(game, widget.liveRoundRow);
    Widget buildCard({VoidCallback? onLongPress}) => LibraryGameCard(
      game: shown,
      eventName: game.tourSlug ?? game.tourId,
      eco: game.eco, // Only ECO code, never round info
      date: shown.lastMoveTime,
      showRound: widget.showRound,
      viewSource: widget.viewSource,
      onTap:
          widget.onTap ??
          () => _handleGamebaseTap(
            context,
            ref,
            game,
            widget.allGames,
            widget.gameIndex,
          ),
      onLongPress: onLongPress,
    );

    final card = buildCard(
      onLongPress: () => _showActions(context, ref, buildCard),
    );

    final swipeCard = SwipeActionCard(
      dismissKey: ValueKey('add_${game.gameId}'),
      icon: Icons.add_rounded,
      label: 'Add',
      backgroundColor: kGreenColor,
      onAction: () async {
        if (widget.requirePremiumToAdd) {
          final hasPremium = await requirePremiumGuard(context, ref);
          if (!hasPremium) return;
        }

        HapticFeedbackService.medium();
        widget.onAdd();
      },
      // Show swipe hint for the first card only
      showSwipeHint: widget.showSwipeHint,
      swipeHintKey: 'library_add',
      child: card,
    );

    return swipeCard;
  }

  /// Long-press menu for an archive game. Swipe stays the one-gesture "add"
  /// shortcut; this is the fuller set - the same actions the board offers once
  /// the game is open, without having to open it.
  Future<void> _showActions(
    BuildContext context,
    WidgetRef ref,
    Widget Function({VoidCallback? onLongPress}) buildCard,
  ) {
    final game = widget.game;
    // Saving into the library is the metered action, so it keeps the same
    // paywall the swipe-to-add gesture uses.
    Future<bool> gateSave() async {
      if (!widget.requirePremiumToAdd) return true;
      return requirePremiumGuard(context, ref);
    }

    // Share / copy match the board, which never gates them - except for the
    // paid gamebase archive, whose moves are premium content in the first
    // place (opening one of those games already raises the paywall).
    Future<bool> gateContent() async {
      if (!widget.requirePremiumToAdd || !isGamebaseBackedSource(game.source)) {
        return true;
      }
      return requirePremiumGuard(context, ref);
    }

    // Tagged `source: gamebase` for archive rows; Favorites / Countrymen also
    // render live broadcast games through this card, and those must keep
    // opening through their tour.
    final spaceDraft = gameSpaceShortcutDraft(game);

    return showLibraryContextMenu(
      context: context,
      previewBuilder: (_) => buildCard(),
      onPreviewTap: () => _open(context, ref),
      actions: [
        LibraryMenuAction(
          icon: Icons.open_in_new_rounded,
          label: 'Open game',
          onSelected: () => _open(context, ref),
        ),
        LibraryMenuAction(
          icon: Icons.library_add_outlined,
          label: 'Save to library',
          onSelected: () async {
            if (!await gateSave()) return;
            HapticFeedbackService.medium();
            widget.onAdd();
          },
        ),
        LibraryMenuAction(
          icon: Icons.ios_share_rounded,
          label: 'Share game',
          onSelected: () async {
            if (!await gateContent() || !context.mounted) return;
            await shareArchiveGame(context: context, ref: ref, game: game);
          },
        ),
        LibraryMenuAction(
          icon: Icons.copy_rounded,
          label: 'Copy PGN',
          onSelected: () async {
            if (!await gateContent() || !context.mounted) return;
            await copyArchiveGamePgn(context: context, ref: ref, game: game);
          },
        ),
        LibraryMenuAction(
          icon: Icons.content_paste_go_rounded,
          label: 'Copy FEN',
          onSelected: () async {
            if (!await gateContent() || !context.mounted) return;
            await copyArchiveGameFen(context: context, ref: ref, game: game);
          },
        ),
        if (spaceDraft != null)
          spaceMenuAction(context: context, ref: ref, draft: spaceDraft),
      ],
    );
  }

  void _open(BuildContext context, WidgetRef ref) {
    final handler = widget.onTap;
    if (handler != null) {
      handler();
      return;
    }
    _handleGamebaseTap(
      context,
      ref,
      widget.game,
      widget.allGames,
      widget.gameIndex,
    );
  }

  Future<void> _handleGamebaseTap(
    BuildContext context,
    WidgetRef ref,
    GamesTourModel game,
    List<GamesTourModel> allGames,
    int gameIndex,
  ) async {
    if (_opening) return;
    _opening = true;
    try {
      final allowed = await ensurePastGameAccess(context, game: game);
      if (!allowed || !context.mounted) return;

      ref.read(chessboardViewFromProviderNew.notifier).state =
          widget.viewSource;

      final savedAnalysisData = await _resolveSavedAnalysisData(ref, game);
      if (!context.mounted || !isPageOnTop(context)) return;

      // Check if PGN has actual moves (not just headers)
      // Search results only return metadata, so we need to fetch the full game
      final hasMoves = pgnHasMoves(game.pgn);

      if (hasMoves) {
        // Already have PGN with moves, navigate directly
        _navigateToChessboard(
          ref,
          context,
          allGames,
          gameIndex,
          savedAnalysisData: savedAnalysisData,
        );
        return;
      }

      // Show loading indicator while fetching PGN
      if (!context.mounted) return;
      final loading = LoadingPopup.show(context);

      try {
        final gamebaseRepo = ref.read(gamebaseRepositoryProvider);
        final supabaseRepo = ref.read(gameRepositoryProvider);

        debugPrint(
          '[GamebaseSearchGameCard] Fetching PGN for game ID: ${game.gameId}',
        );

        String? pgn;

        // 1. Try Supabase first (for live tournament games)
        try {
          final supabasePgn = await supabaseRepo.getGamePgn(game.gameId);
          if (supabasePgn != null && pgnHasMoves(supabasePgn)) {
            pgn = supabasePgn;
            debugPrint('[GamebaseSearchGameCard] Got PGN from Supabase');
          }
        } catch (e) {
          debugPrint('[GamebaseSearchGameCard] Supabase fetch failed: $e');
        }

        // 2. Try Gamebase API if Supabase didn't have it
        if (pgn == null) {
          final gameWithPgn = await gamebaseRepo.getGameWithPgn(game.gameId);

          if (gameWithPgn != null) {
            debugPrint('[GamebaseSearchGameCard] Gamebase API returned game');
            pgn = selectGamebaseBoardPgn(
              rawPgn: gameWithPgn.pgn,
              data: gameWithPgn.data,
            );
          } else {
            debugPrint('[GamebaseSearchGameCard] Gamebase API returned null');
          }
        }

        if (!loading.close() || !context.mounted) return;

        // Fallback to header-only PGN if we couldn't get moves
        if (pgn == null) {
          debugPrint(
            '[GamebaseSearchGameCard] Falling back to header-only PGN',
          );
          pgn = buildHeaderOnlyPgn(
            whiteName: game.whitePlayer.name,
            blackName: game.blackPlayer.name,
            result: game.gameStatus.displayText,
            event: game.tourSlug?.trim().isNotEmpty == true
                ? game.tourSlug
                : game.tourId,
            eco: game.roundSlug,
            date: game.lastMoveTime,
          );
        }

        final patched = List<GamesTourModel>.from(allGames);
        patched[gameIndex] = game.copyWith(pgn: pgn);
        _navigateToChessboard(
          ref,
          context,
          patched,
          gameIndex,
          savedAnalysisData: savedAnalysisData,
        );
      } catch (e) {
        debugPrint('[GamebaseSearchGameCard] Error fetching PGN: $e');
        if (!loading.close() || !context.mounted) return;

        // Fallback to header-only PGN on error
        final patched = List<GamesTourModel>.from(allGames);
        final eventName = game.tourSlug?.trim().isNotEmpty == true
            ? game.tourSlug
            : game.tourId;
        final pgn = buildHeaderOnlyPgn(
          whiteName: game.whitePlayer.name,
          blackName: game.blackPlayer.name,
          result: game.gameStatus.displayText,
          event: eventName,
          eco: game.roundSlug,
          date: game.lastMoveTime,
        );
        patched[gameIndex] = game.copyWith(pgn: pgn);
        _navigateToChessboard(
          ref,
          context,
          patched,
          gameIndex,
          savedAnalysisData: savedAnalysisData,
        );
      }
    } finally {
      _opening = false;
    }
  }

  Future<SavedAnalysisData?> _resolveSavedAnalysisData(
    WidgetRef ref,
    GamesTourModel game,
  ) async {
    try {
      final repository = ref.read(libraryRepositoryProvider);
      final saved = await repository.getLatestSavedAnalysisBySourceGame(
        sourceGameId: game.gameId,
        sourceTournamentId: game.tourId,
      );
      if (saved == null) return null;
      final [shown] = await ref.read(savedGameEditsProvider).overAll([
        saved,
      ], opened: 0);
      return createSavedAnalysisData(shown);
    } catch (_) {
      return null;
    }
  }

  void _navigateToChessboard(
    WidgetRef ref,
    BuildContext context,
    List<GamesTourModel> games,
    int index, {
    SavedAnalysisData? savedAnalysisData,
  }) {
    if (!context.mounted) return;
    ref
        .read(gameCardWrapperProvider)
        .navigateToChessBoard(
          context: context,
          orderedGames: games,
          gameIndex: index,
          onReturnFromChessboard: (_) {},
          viewSource: widget.viewSource,
          listPolicy: widget.navigationListPolicy,
          hideEventInfo: widget.hideEventInfo,
          playerProfileDataSource: widget.playerProfileDataSource,
          showGamebaseButton: widget.showGamebaseButton,
          disableGamebaseOverlayByDefault: true,
          showClock:
              widget.playerProfileDataSource != PlayerProfileDataSource.twic,
          savedAnalysisData: savedAnalysisData,
        );
  }
}
