import 'package:chessever2/widgets/main_button.dart';
import 'package:chessever2/widgets/paywall/past_game_access.dart';
import 'package:chessever2/widgets/paywall/premium_game_access.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/screens/group_event/providers/countryman_games_tour_screen_provider.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/score_card_screen.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/utils/player_menu_actions.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart';
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_online_ratings.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_player_marks.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/player_form_marks.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/chess_title_utils.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/own_route.dart';
import 'package:chessever2/utils/pgn_clock_utils.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/utils/twic_player_enrichment.dart';
import 'package:chessever2/widgets/atomic_countdown_text.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:chessever2/widgets/consultation_pair_label.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_svg/svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/text_limits.dart';
import 'package:chessever2/widgets/popup_glass.dart';

enum PlayerView { listView, gridView, boardView }

class PlayerFirstRowDetailWidget extends HookConsumerWidget {
  final bool isCurrentPlayer;
  final PlayerView playerView;
  final GamesTourModel gamesTourModel;
  final bool isWhitePlayer;
  final ChessBoardStateNew? chessBoardState;
  final bool isPinned;
  final PlayerProfileDataSource playerProfileDataSource;
  final bool showClock;
  final LiveGamesBatchKey? liveBatchKey;
  final ValueChanged<String>? onEditName;
  final ChessboardView? scoreCardViewSource;
  final List<GamesTourModel> scoreCardGamesContext;

  /// When true, the name is always rendered as "Surname I." (last name + first
  /// initial) instead of the full "Surname, Given" form. Used where space is
  /// tight, e.g. the game-switcher dropdown boards.
  final bool compactName;

  /// Reveals one tenth of a second on the running clock once it drops under
  /// 30s. Only the focused board rows in [chess_board_screen_new] pass this;
  /// game cards, explorer cards, and the switcher's mini boards stay on whole
  /// seconds so the extra digit cannot overflow those tighter chips.
  final bool showSubSecondClock;

  /// Long-press on the name opens the player's focus menu (scorecard,
  /// profile, My Space, share). Null follows the focused-board signal
  /// ([showSubSecondClock] on the board view), so it is on exactly where the
  /// row is the page's own header and off inside board cards, grids and the
  /// switcher, whose card-level long-press is the game menu and must never be
  /// stolen by a name inside it.
  final bool? nameMenu;

  /// Whether a finished game's result label may show. Null (every existing
  /// caller) keeps the usual rules. False keeps the result column's width,
  /// so nothing shifts when it turns on, but leaves it empty: a replay that
  /// has not reached its last move (the Feed) must not print the outcome.
  final bool? revealResult;

  /// Per-ply clock displays of a replay that has no board state (the Feed),
  /// in [ChessBoardStateNew.moveTimes]' own shape. Non-null puts the row in
  /// replay mode: the clock is the one this player had at [replayMoveIndex]
  /// rather than the game's latest snapshot, it never counts down, and the
  /// side to move is the caller's [isCurrentPlayer].
  final List<String>? replayMoveTimes;

  /// The mainline move the replay shows (`-1` for the start position).
  final int replayMoveIndex;

  /// True leaves the event's No Spoilers preference out of this row: the
  /// lookup is skipped, so a finished game keeps its result column from the
  /// first frame and prints its result as it does with No Spoilers off. For a
  /// surface that shows the game's outcome and evaluation itself whatever the
  /// viewer's settings (the Feed). False, every other caller, keeps the usual
  /// rules.
  final bool ignoreNoSpoilers;

  /// Newer than the feed's game where the feed runs late (`LiveRoundRows`).
  /// Laid over the result of the clock watch, never given to it: what goes in
  /// there becomes the shared base game. Cards only, never an open board.
  final LiveRoundRow? liveRoundRow;

  /// Base font size for the title, name, rating, clock and result, in place
  /// of the compact size [playerView] would otherwise pick. Null (every
  /// caller but the Feed) keeps the view's own size. The Feed's rows span
  /// the full board width, so they can carry a reading size instead of a
  /// game card's: the caller owns the row height that fits it.
  final double? fontSizeOverride;

  const PlayerFirstRowDetailWidget({
    super.key,
    required this.playerView,
    required this.isWhitePlayer,
    required this.gamesTourModel,
    this.isCurrentPlayer = false,
    this.chessBoardState,
    this.isPinned = false,
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showClock = true,
    this.liveBatchKey,
    this.onEditName,
    this.scoreCardViewSource,
    this.scoreCardGamesContext = const [],
    this.compactName = false,
    this.showSubSecondClock = false,
    this.nameMenu,
    this.revealResult,
    this.replayMoveTimes,
    this.replayMoveIndex = -1,
    this.ignoreNoSpoilers = false,
    this.fontSizeOverride,
    this.liveRoundRow,
  });

  bool get isReplay => replayMoveTimes != null;

  bool get _nameMenuEnabled =>
      nameMenu ?? (showSubSecondClock && playerView == PlayerView.boardView);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final baseGameModel = chessBoardState?.game ?? gamesTourModel;
    final scopedClockGame =
        showClock && !isReplay && baseGameModel.gameStatus.isOngoing
        ? watchLiveGameClock(ref, baseGameModel, batchKey: liveBatchKey)
        : null;
    // What a tap hands on; the row is only drawn.
    final feedGameModel = scopedClockGame ?? baseGameModel;
    final effectiveGameModel = withLiveRoundRow(
      feedGameModel,
      chessBoardState == null && !isReplay ? liveRoundRow : null,
    );
    // "No spoilers" is keyed by broadcast tour id. Archive sources (gamebase,
    // TWIC, saved) put an event *name* in tourId, so the lookup never applies —
    // waiting on it only delays result/eval-bar padding and causes layout shift
    // (same short-circuit as board cards in chess_board_from_fen_new). Broadcast
    // games do load it while ongoing because No Spoilers also hides live evals.
    final isArchiveSource = effectiveGameModel.source != GameSource.supabase;
    final needsSpoilerLookup = !isArchiveSource && !ignoreNoSpoilers;
    final spoilerState = needsSpoilerLookup
        ? ref.watch(eventNoSpoilersProvider(effectiveGameModel.tourId))
        : null;
    final hideEventEvaluation =
        spoilerState != null &&
        shouldHideEventEvaluation(
          isBroadcastGame: true,
          spoilerState: spoilerState,
        );
    final spoilersRevealedForGame =
        needsSpoilerLookup && effectiveGameModel.gameStatus.isFinished
        ? ref.watch(
            eventNoSpoilersRevealedGamesProvider.select(
              (gameIds) => gameIds.contains(effectiveGameModel.gameId),
            ),
          )
        : false;
    final revealSpoilers =
        isArchiveSource ||
        ignoreNoSpoilers ||
        !effectiveGameModel.gameStatus.isFinished ||
        spoilersRevealedForGame ||
        (spoilerState != null &&
            !spoilerState.isLoading &&
            !spoilerState.enabled);
    final currentPosition = chessBoardState?.isAnalysisMode == true
        ? chessBoardState?.analysisState.position
        : chessBoardState?.position;
    final effectiveMoveIndex = chessBoardState?.isAnalysisMode == true
        ? chessBoardState!.analysisState.currentMoveIndex
        : chessBoardState?.currentMoveIndex ?? -1;
    final latestMainlineIndex = chessBoardState == null
        ? -1
        : chessBoardState!.moveSans.length - 1;
    final isShowingLivePosition = isReplay
        ? false
        : chessBoardState == null
        ? true
        : isShowingLiveBoardPosition(
            currentFen: currentPosition?.fen,
            liveFen: effectiveGameModel.fen,
            currentMoveIndex: effectiveMoveIndex,
            latestMainlineIndex: latestMainlineIndex,
            isInAnalysisVariation:
                chessBoardState!.analysisState.isInAnalysisVariation,
          );
    final liveActivePlayer = effectiveGameModel.activePlayer;
    final isLiveCurrentPlayer =
        liveActivePlayer != null &&
        ((isWhitePlayer && liveActivePlayer == Side.white) ||
            (!isWhitePlayer && liveActivePlayer == Side.black));
    final visibleIsCurrentPlayer = isShowingLivePosition
        ? isLiveCurrentPlayer
        : isCurrentPlayer;
    final playerCard = useMemoized(() {
      return isWhitePlayer
          ? effectiveGameModel.whitePlayer
          : effectiveGameModel.blackPlayer;
    }, [effectiveGameModel, isWhitePlayer]);
    // A side played by a pair (`tours.info.consultationPairs`). Null for
    // every 1v1 side, which then renders exactly as before.
    final pair = watchConsultationPair(
      ref,
      playerCard,
      effectiveGameModel.tourId,
    );
    // An archive game whose PGN carries title tags already holds the title of
    // the day, and an empty one means untitled then. Today's title from a
    // profile lookup would undo that, so only federation and FIDE id fill.
    final titleFromGame =
        isArchiveSource &&
        (ChessTitleUtils.pgnCarriesTitles(effectiveGameModel.pgn) ||
            ChessTitleUtils.titlesSettled(
              effectiveGameModel.whitePlayer.title,
              effectiveGameModel.blackPlayer.title,
            ));
    // The flame and shield of the event's Games list, and of the board opened
    // from it.
    final lost =
        effectiveGameModel.gameStatus ==
        (isWhitePlayer ? GameStatus.blackWins : GameStatus.whiteWins);
    final form = pair != null || isArchiveSource
        ? null
        : playerView == PlayerView.boardView
        ? watchOpenBoardForm(
            ref,
            tourId: effectiveGameModel.tourId,
            gameId: effectiveGameModel.gameId,
            fideId: playerCard.fideId,
            name: playerCard.name,
            lost: lost,
          )
        : EventPlayerMarks.formOf(
            context,
            gameId: effectiveGameModel.gameId,
            fideId: playerCard.fideId,
            name: playerCard.name,
            lost: lost,
          );
    // Shown only. Everything opened or saved from here keeps the card's own.
    final eventRating = pair != null || isArchiveSource
        ? playerCard.rating
        : playerView == PlayerView.boardView
        ? watchOpenBoardRating(ref, effectiveGameModel, playerCard)
        : watchCardRating(context, ref, effectiveGameModel, playerCard);
    final enrichedPlayerFuture = useMemoized(
      () async {
        // A pair string names no one player: nothing to look up for it.
        if (pair != null) return playerCard;
        final fideId = playerCard.fideId;
        final gamebasePlayerId = playerCard.gamebasePlayerId?.trim();
        final needsEnrichment =
            (playerCard.title.trim().isEmpty && !titleFromGame) ||
            playerCard.countryCode.trim().isEmpty ||
            fideId == null ||
            fideId <= 0;
        if (!needsEnrichment) {
          return playerCard;
        }

        var enrichedCard = playerCard;
        if (fideId != null && fideId > 0) {
          final supabasePlayer = await ref
              .read(chessPlayerRepositoryProvider)
              .getPlayerByFideId(fideId);
          if (supabasePlayer != null) {
            enrichedCard = enrichPlayerCardFromChessPlayers(enrichedCard, {
              fideId: supabasePlayer,
            });
          }
        }

        final stillMissingSurfaceData =
            enrichedCard.title.trim().isEmpty ||
            enrichedCard.countryCode.trim().isEmpty ||
            enrichedCard.fideId == null ||
            enrichedCard.fideId! <= 0;
        if (stillMissingSurfaceData &&
            gamebasePlayerId != null &&
            gamebasePlayerId.isNotEmpty) {
          final gamebasePlayer = await ref
              .read(gamebaseRepositoryProvider)
              .getPlayerById(gamebasePlayerId);
          if (gamebasePlayer != null) {
            final resolvedFideId = int.tryParse(gamebasePlayer.fideId);
            enrichedCard = enrichedCard.copyWith(
              title: enrichedCard.title.trim().isNotEmpty
                  ? enrichedCard.title
                  : ChessTitleUtils.normalize(gamebasePlayer.title),
              countryCode: enrichedCard.countryCode.trim().isNotEmpty
                  ? enrichedCard.countryCode
                  : gamebasePlayer.fed,
              rating: enrichedCard.rating > 0
                  ? enrichedCard.rating
                  : (gamebasePlayer.ratingClassical ??
                        gamebasePlayer.highestRating ??
                        0),
              fideId: (enrichedCard.fideId != null && enrichedCard.fideId! > 0)
                  ? enrichedCard.fideId
                  : (resolvedFideId != null && resolvedFideId > 0)
                  ? resolvedFideId
                  : enrichedCard.fideId,
            );
          }
        }

        final resolvedFideId = enrichedCard.fideId;
        final stillMissingFromSupabase =
            resolvedFideId != null &&
            resolvedFideId > 0 &&
            (enrichedCard.title.trim().isEmpty ||
                enrichedCard.countryCode.trim().isEmpty);
        if (stillMissingFromSupabase) {
          final supabasePlayer = await ref
              .read(chessPlayerRepositoryProvider)
              .getPlayerByFideId(resolvedFideId);
          if (supabasePlayer != null) {
            enrichedCard = enrichPlayerCardFromChessPlayers(enrichedCard, {
              resolvedFideId: supabasePlayer,
            });
          }
        }

        return titleFromGame
            ? enrichedCard.copyWith(title: playerCard.title)
            : enrichedCard;
      },
      [
        titleFromGame,
        playerCard.fideId,
        playerCard.title,
        playerCard.countryCode,
        playerCard.gamebasePlayerId,
        playerCard.name,
        playerCard.rating,
        pair,
      ],
    );
    final enrichedPlayerSnapshot = useFuture(enrichedPlayerFuture);
    final effectivePlayerCard = enrichedPlayerSnapshot.data ?? playerCard;
    // A pair's flag slot holds its first member's flag; the others ride in
    // the name line beside their own names.
    final federationForFlag = pair != null
        ? (consultationMemberFlag(pair.members.first) ?? '')
        : effectivePlayerCard.countryCode.trim();
    final showFlag = FederationFlag.hasVisibleFlag(federationForFlag);

    // Calculate move time from state if available, otherwise use game model's time
    final moveTime = useMemoized(
      () {
        // Historical clock display is tied to the last move made by this player
        // up to the currently navigated mainline ply (placeholders skipped, so a
        // partially-clocked PGN falls back to an earlier real sample). Archived
        // games open at the initial position (move index -1): there the side's
        // earliest PGN clock sample is the initial display.
        var calculatedMoveTime = clockDisplayAtMove(
          replayMoveTimes ?? chessBoardState?.moveTimes ?? const <String>[],
          moveIndex: isReplay ? replayMoveIndex : effectiveMoveIndex,
          isWhitePlayer: isWhitePlayer,
        );

        // Final fallback to a usable game snapshot supplied by the database.
        if (calculatedMoveTime == null) {
          final snapshotTime = isWhitePlayer
              ? effectiveGameModel.whiteTimeDisplay
              : effectiveGameModel.blackTimeDisplay;
          if (hasUsableClockDisplay(snapshotTime)) {
            calculatedMoveTime = snapshotTime;
          }
        }

        return calculatedMoveTime;
      },
      [
        chessBoardState,
        isWhitePlayer,
        effectiveGameModel,
        replayMoveTimes,
        replayMoveIndex,
      ],
    );

    // Game-level check: does this game have ANY clock data? Must be stable
    // across move navigation — keying visibility off the currently navigated
    // move made the clock mount/unmount (e.g. before a player's first move),
    // resizing the row and shaking the board. When the game has clocks but the
    // current move doesn't, AtomicCountdownText renders a '--:--' placeholder
    // in the same slot instead.
    final hasClockData =
        (chessBoardState?.moveTimes.any(hasUsableClockDisplay) ?? false) ||
        (replayMoveTimes?.any(hasUsableClockDisplay) ?? false) ||
        hasUsableClockDisplay(moveTime) ||
        (isWhitePlayer
            ? effectiveGameModel.whiteClockSeconds != null ||
                  effectiveGameModel.whiteClockCentiseconds > 0
            : effectiveGameModel.blackClockSeconds != null ||
                  effectiveGameModel.blackClockCentiseconds > 0);

    // Harmonized text styles for consistent visual hierarchy
    final fontOverride = fontSizeOverride;
    final rankStyleBase = playerView == PlayerView.listView
        ? TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: 8.5.f,
            fontWeight: FontWeight.w600,
            color: context.colors.titleAccent,
            height: 1.15,
            letterSpacing: 0,
          )
        : playerView == PlayerView.gridView
        ? TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: 8.f,
            fontWeight: FontWeight.w600,
            color: context.colors.titleAccent,
            height: 1.15,
            letterSpacing: -0.15,
          )
        : AppTypography.textXsMedium.copyWith(
            color: context.colors.titleAccent,
            fontWeight: FontWeight.w700,
            fontSize: 14.f,
            height: 1.2,
          );

    final nameStyleBase = playerView == PlayerView.listView
        ? TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: 8.5.f,
            fontWeight: FontWeight.w500,
            color: context.colors.textPrimary,
            height: 1.15,
            letterSpacing: 0,
          )
        : playerView == PlayerView.gridView
        ? TextStyle(
            fontFamily: AppTypography.fontFamily,
            // A step over the title and rating on a phone. A tablet's scale
            // already sets it larger, over boards as narrow as a phone's.
            fontSize: ResponsiveHelper.isTablet ? 8.f : 10.5.f,
            fontWeight: FontWeight.w600,
            color: context.colors.textPrimary,
            height: 1.15,
            letterSpacing: -0.15,
          )
        : AppTypography.textXsMedium.copyWith(
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 14.f,
            height: 1.2,
          );

    final ratingStyleBase = playerView == PlayerView.listView
        ? TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: 8.5.f,
            fontWeight: FontWeight.w500,
            color: context.colors.textPrimaryMuted,
            height: 1.15,
            letterSpacing: 0,
          )
        : playerView == PlayerView.gridView
        ? TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: 7.5.f,
            fontWeight: FontWeight.w500,
            color: context.colors.textPrimaryMuted,
            height: 1.15,
            letterSpacing: -0.15,
          )
        : AppTypography.textXsMedium.copyWith(
            color: context.colors.textPrimaryMuted,
            fontWeight: FontWeight.w600,
            fontSize: 14.f,
            height: 1.2,
          );

    // Proportional flag sizing for visual consistency
    final flagHeight = fontOverride != null
        ? 12.h
        : playerView == PlayerView.listView
        ? 10.h
        : playerView == PlayerView.gridView
        ? 12.h
        : 12.h;
    final flagWidth = fontOverride != null
        ? 16.w
        : playerView == PlayerView.listView
        ? 12.w
        : playerView == PlayerView.gridView
        ? 16.w
        : 16.w;

    final timeStyleBase = playerView == PlayerView.listView
        ? TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: 8.5.f,
            fontWeight: FontWeight.w500,
            color: visibleIsCurrentPlayer
                ? context.colors.textPrimary
                : context.colors.textPrimaryMuted,
            height: 1.15,
            letterSpacing: 0,
            fontFeatures: const [FontFeature.tabularFigures()],
          )
        : playerView == PlayerView.gridView
        ? TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: 8.f,
            fontWeight: FontWeight.w600,
            color: visibleIsCurrentPlayer
                ? context.colors.textPrimary
                : context.colors.textPrimaryMuted,
            height: 1.15,
            letterSpacing: -0.2,
            fontFeatures: const [FontFeature.tabularFigures()],
          )
        : AppTypography.textXsMedium.copyWith(
            color: visibleIsCurrentPlayer
                ? context.colors.textPrimary
                : context.colors.textPrimaryMuted,
            fontSize: 14.f,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          );

    // A caller that owns the row's height (the Feed) can lift the whole
    // row to a reading size; every part scales together, so the title,
    // name, rating and clock keep their relative weight.
    final rankStyle = fontOverride == null
        ? rankStyleBase
        : rankStyleBase.copyWith(fontSize: fontOverride.f, height: 1.2);
    final nameStyle = fontOverride == null
        ? nameStyleBase
        : nameStyleBase.copyWith(fontSize: fontOverride.f, height: 1.2);
    final ratingStyle = fontOverride == null
        ? ratingStyleBase
        : ratingStyleBase.copyWith(fontSize: fontOverride.f, height: 1.2);
    final timeStyle = fontOverride == null
        ? timeStyleBase
        : timeStyleBase.copyWith(fontSize: fontOverride.f, height: 1.2);

    // Pixel-perfect alignment with board edges
    // Structure: [Container Padding] [EvalBar] [Flag at board LEFT edge] [Name] [Clock at board RIGHT edge] [Container Padding]
    //
    // ListView: Container ALREADY has 24.sp padding, so NO additional margin needed!
    // GridView: No container padding, so we handle margins here
    // BoardView: Container has 16.sp margin, so we add 16.sp here to match

    // Element spacing - between flag and name
    final elementSpacing = playerView == PlayerView.gridView ? 4.w : 8.w;

    // Left/Right margins:
    // ListView: 0 (container already has 24.sp padding via ChessBoardFromFENNew)
    // GridView: 0 (no container padding)
    // BoardView: 16.sp (matches container margin in chess_board_screen_new)
    final boardMargin = playerView == PlayerView.listView
        ? 0.sp
        : // NO margin - container has padding!
          playerView == PlayerView.gridView
        ? 0.sp
        : 16.sp; // BoardView needs margin

    final endPadding = boardMargin; // Right margin matches left margin

    final engineSettings = ref.watch(engineSettingsProviderNew).valueOrNull;
    final engineGaugeWidth = useMemoized(
      () {
        final showGaugeForSurface = playerView == PlayerView.boardView
            ? engineSettings?.shouldShowEngineGaugeOnBoard ?? true
            : engineSettings?.shouldShowEngineGaugeInGrid ?? true;
        // The focused board's computer-analysis toggle gates its gauge. Grid and
        // list cards instead follow their dedicated Grid View preference.
        final showEvalBarInSettings =
            showGaugeForSurface &&
            (playerView != PlayerView.boardView ||
                (engineSettings?.showEngineAnalysis ?? true));

        // We only show the gauge area if:
        // 1. The finished-game result is allowed to be shown
        // 2. The game is ongoing AND started AND gauge is enabled in settings
        final isFinished =
            effectiveGameModel.gameStatus.isFinished && revealSpoilers;
        final effectivelyShowingEvalBar =
            showEvalBarInSettings &&
            !hideEventEvaluation &&
            effectiveGameModel.hasStarted &&
            effectiveGameModel.gameStatus.isOngoing;

        if (isFinished || effectivelyShowingEvalBar) {
          return playerView == PlayerView.gridView ? 10.w : 20.w;
        }
        return 0.0;
      },
      [
        engineSettings,
        effectiveGameModel,
        playerView,
        revealSpoilers,
        hideEventEvaluation,
      ],
    );

    // Clock padding - add small horizontal padding to prevent flickering and provide stability
    final clockPadding = playerView == PlayerView.gridView ? 4.w : 6.w;

    Future<void> openPlayerScoreCard() async {
      // Only the source bound to this card may require payment. The global
      // last-opened board source can be stale after returning to a broadcast.
      final ensureAccess =
          PremiumCollectionPlayerAccess.maybeOf(context) ??
          switch (scoreCardViewSource) {
            // Free while the event runs, like opening the game itself.
            ChessboardView.favorites => (BuildContext context) =>
                ensurePastGameAccess(context, game: effectiveGameModel),
            ChessboardView.countryman => ensureCountrymenGameAccess,
            ChessboardView.smartEvent => ensureSmartEventGameAccess,
            _ => null,
          };
      if (ensureAccess != null && !await ensureAccess(context)) return;
      if (!context.mounted) return;
      final standingsAsync = ref.read(playerTourScreenProvider);

      // Create fallback player model from game data - always has fideId if available
      final fallbackPlayer = PlayerStandingModel(
        countryCode: effectivePlayerCard.countryCode,
        title: effectivePlayerCard.title.isNotEmpty
            ? effectivePlayerCard.title
            : null,
        name: effectivePlayerCard.name,
        score: effectivePlayerCard.rating,
        scoreChange: 0,
        matchScore: null,
        fideId: effectivePlayerCard.fideId,
        gamebasePlayerId: effectivePlayerCard.gamebasePlayerId,
      );

      // Try to find player in tournament standings, otherwise use fallback
      var playerStanding =
          standingsAsync.whenOrNull(
            data: (standings) => standings.firstWhere(
              (player) => player.name == effectivePlayerCard.name,
              orElse: () => fallbackPlayer,
            ),
          ) ??
          fallbackPlayer;

      // If standings player has null fideId but game data has it,
      // use the fideId from game data (playerCard) - this is more reliable
      // since games.players always has fideId from broadcast while tours.players
      // may sometimes be missing it
      if (playerStanding.fideId == null && effectivePlayerCard.fideId != null) {
        playerStanding = playerStanding.copyWith(
          fideId: effectivePlayerCard.fideId,
        );
      }
      if (playerStanding.gamebasePlayerId == null &&
          effectivePlayerCard.gamebasePlayerId != null &&
          effectivePlayerCard.gamebasePlayerId!.isNotEmpty) {
        playerStanding = playerStanding.copyWith(
          gamebasePlayerId: effectivePlayerCard.gamebasePlayerId,
        );
      }

      // Fill missing title/federation from chess_players by FIDE ID.
      if (playerStanding.fideId != null &&
          ((playerStanding.title?.trim().isEmpty ?? true) ||
              playerStanding.countryCode.trim().isEmpty)) {
        try {
          final chessPlayer = await ref
              .read(chessPlayerRepositoryProvider)
              .getPlayerByFideId(playerStanding.fideId!);
          if (chessPlayer != null) {
            playerStanding = playerStanding.copyWith(
              title: (playerStanding.title?.trim().isNotEmpty ?? false)
                  ? playerStanding.title
                  : chessPlayer.title,
              countryCode: playerStanding.countryCode.trim().isNotEmpty
                  ? playerStanding.countryCode
                  : (chessPlayer.country ?? ''),
              score: playerStanding.score > 0
                  ? playerStanding.score
                  : (chessPlayer.rating ?? playerStanding.score),
            );
          }
        } catch (_) {
          // Non-critical: score card can still render with existing values.
        }
      }

      // TWIC/Gamebase route: resolve fideId from gamebasePlayerId if missing.
      // The gamebase search API may not include fideId in preview data, but
      // the player record has it. Resolve it so ScoreCardScreen can fetch
      // ratings per time control and player photo.
      if (playerStanding.fideId == null &&
          playerStanding.gamebasePlayerId != null &&
          playerStanding.gamebasePlayerId!.isNotEmpty) {
        try {
          final gamebaseRepo = ref.read(gamebaseRepositoryProvider);
          final gamebasePlayer = await gamebaseRepo.getPlayerById(
            playerStanding.gamebasePlayerId!,
          );
          if (gamebasePlayer != null) {
            final resolvedFideId = int.tryParse(gamebasePlayer.fideId);
            final normalizedTitle = ChessTitleUtils.normalize(
              gamebasePlayer.title,
            );
            final currentCountry = playerStanding.countryCode.trim();
            final fallbackRating =
                gamebasePlayer.ratingClassical ??
                gamebasePlayer.highestRating ??
                0;

            playerStanding = playerStanding.copyWith(
              fideId: (resolvedFideId != null && resolvedFideId > 0)
                  ? resolvedFideId
                  : playerStanding.fideId,
              title: (playerStanding.title?.trim().isNotEmpty ?? false)
                  ? playerStanding.title
                  : (normalizedTitle.isNotEmpty ? normalizedTitle : null),
              countryCode: currentCountry.isNotEmpty
                  ? currentCountry
                  : gamebasePlayer.fed,
              score: playerStanding.score > 0
                  ? playerStanding.score
                  : fallbackRating,
            );
          }
        } catch (_) {
          // Non-critical: score card will fall back to name-based lookup
        }
      }

      if (!context.mounted || !isPageOnTop(context)) return;

      ref.read(selectedPlayerProvider.notifier).state = playerStanding;

      // Get the current games context based on the chessboard view source
      // This ensures ScoreCardScreen displays games from the correct source
      final view =
          scoreCardViewSource ??
          ref.read(chessboardViewFromProviderNew) ??
          ChessboardView.tour;
      // A player-name tap bypasses the board card's onTap callback, so it must
      // apply the wrapper's source explicitly instead of inheriting whichever
      // source happened to be opened previously.
      ref.read(chessboardViewFromProviderNew.notifier).state = view;
      List<GamesTourModel>? gamesContext;
      bool hasEventContext = false;

      switch (view) {
        case ChessboardView.favScorecard:
        case ChessboardView.playerProfile:
          // For favorites/player profile, show ALL player games (no event context)
          // Clear tournament context to avoid ScoreCardScreen using stale tournament data
          ref.read(selectedBroadcastModelProvider.notifier).state = null;
          gamesContext =
              null; // Let ScoreCardScreen fetch via playerGamesProvider
          hasEventContext = false;
          break;
        case ChessboardView.tour:
        case ChessboardView.smartEvent:
        case ChessboardView.myRepertoire:
          final selectedBroadcast = ref.read(selectedBroadcastModelProvider);
          final hasExplicitGames = scoreCardGamesContext.isNotEmpty;
          final shouldUseOwnedGames =
              playerProfileDataSource == PlayerProfileDataSource.twic ||
              effectiveGameModel.source != GameSource.supabase ||
              view == ChessboardView.smartEvent ||
              view == ChessboardView.myRepertoire ||
              (hasExplicitGames && selectedBroadcast == null);
          if (shouldUseOwnedGames) {
            // Archive/TWIC previews have no authoritative broadcast provider.
            // Prefer the exact list owned by the tapped preview, then fall back
            // to the active board list for older callers.
            ref.read(selectedBroadcastModelProvider.notifier).state = null;
            final allBoardGames = hasExplicitGames
                ? scoreCardGamesContext
                : ref.read(chessBoardAllGamesProvider);
            final currentEvent = effectiveGameModel.tourId;
            if (currentEvent.isNotEmpty && allBoardGames.isNotEmpty) {
              gamesContext = allBoardGames
                  .where((g) => g.tourId == currentEvent)
                  .toList();
            }
            gamesContext = (gamesContext != null && gamesContext.isNotEmpty)
                ? gamesContext
                : [gamesTourModel];
            hasEventContext = true;
          } else if (ref.read(
            combinedOtherCategoryProvider(effectiveGameModel.tourId),
          )) {
            // A Combined game from a category other than the selected one.
            // The tournament providers only know the selected category, so
            // name this game's own: the score card loads that category.
            final allBoardGames = hasExplicitGames
                ? scoreCardGamesContext
                : ref.read(chessBoardAllGamesProvider);
            final categoryGames = allBoardGames
                .where((g) => g.tourId == effectiveGameModel.tourId)
                .toList();
            gamesContext = categoryGames.isNotEmpty
                ? categoryGames
                : [gamesTourModel];
            hasEventContext = true;
          } else {
            // For tournament view, selectedBroadcastModelProvider will be set
            // ScoreCardScreen will use gamesTourScreenProvider directly
            gamesContext = null;
            hasEventContext = true; // Tournament context
          }
          break;
        case ChessboardView.countryman:
          // For countrymen view, filter games by the current game's tournament
          // This ensures ScoreCardScreen shows only games from that specific
          // event. Combined/filtered countrymen surfaces pass their live-patched
          // visible list explicitly; the legacy provider remains a fallback.
          ref.read(selectedBroadcastModelProvider.notifier).state = null;
          final activeBoardGames = ref.read(chessBoardAllGamesProvider);
          var allCountrymanGames = scoreCardGamesContext;
          if (allCountrymanGames.isEmpty) {
            allCountrymanGames = activeBoardGames;
          }
          if (allCountrymanGames.isEmpty) {
            allCountrymanGames =
                ref
                    .read(countrymanGamesTourScreenProvider)
                    .valueOrNull
                    ?.gamesTourModels ??
                [];
          }
          final currentTourIdCountryman = effectiveGameModel.tourId;
          if (currentTourIdCountryman.isNotEmpty) {
            gamesContext = allCountrymanGames
                .where((g) => g.tourId == currentTourIdCountryman)
                .toList();
            hasEventContext = true; // Filtered to specific event
          } else {
            gamesContext = allCountrymanGames;
            hasEventContext = false; // No specific event
          }
          break;
        case ChessboardView.forYou:
        case ChessboardView.favorites:
          // Seed ScoreCardScreen with the already-loaded games for this event.
          // It will still fetch the complete event by tourId, while this list
          // keeps cold-start navigation populated during loading or on failure.
          ref.read(selectedBroadcastModelProvider.notifier).state = null;
          final currentTourId = effectiveGameModel.tourId;
          if (currentTourId.isNotEmpty) {
            final allContextGames = scoreCardGamesContext.isNotEmpty
                ? scoreCardGamesContext
                : ref.read(chessBoardAllGamesProvider);
            final eventGames = allContextGames
                .where((game) => game.tourId == currentTourId)
                .toList();
            gamesContext = eventGames.isNotEmpty
                ? eventGames
                : [feedGameModel];
            hasEventContext = true;
          } else {
            // No tourId - can't determine event context
            gamesContext = null;
            hasEventContext = false;
          }
          break;
      }

      // Fallback: ensure event context is set when we have a valid tourId
      // This handles cases where:
      // - view might not match expected case
      // - gamesContext filter returned empty (e.g., For You only has few games from event)
      if (hasEventContext &&
          (gamesContext == null || gamesContext.isEmpty) &&
          effectiveGameModel.tourId.isNotEmpty) {
        gamesContext = [feedGameModel];
        hasEventContext = true;
      }

      // Set the games context and event context flag for ScoreCardScreen
      ref.read(scoreCardGamesContextProvider.notifier).state = gamesContext;
      ref.read(scoreCardHasEventContextProvider.notifier).state =
          hasEventContext;
      ref.read(scoreCardPlayerProfileDataSourceProvider.notifier).state =
          playerProfileDataSource;

      if (!context.mounted) return;
      Navigator.pushNamed(context, '/scorecard_screen');
    }

    return SizedBox(
      height: playerView == PlayerView.gridView ? 20.h : null,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: boardMargin),
          // Game result score - centered in eval bar width
          SizedBox(
            key: const ValueKey('player-row-evaluation-space'),
            width: engineGaugeWidth,
            child:
                effectiveGameModel.gameStatus.isFinished &&
                    revealSpoilers &&
                    revealResult != false
                ? Center(
                    child: Builder(
                      builder: (context) {
                        final status = effectiveGameModel.gameStatus;
                        final isDraw = status == GameStatus.draw;
                        final isWin =
                            (status == GameStatus.whiteWins && isWhitePlayer) ||
                            (status == GameStatus.blackWins && !isWhitePlayer);
                        final label =
                            boardResultLabelForSide(
                              effectiveGameModel,
                              isWhite: isWhitePlayer,
                            ) ??
                            '';
                        final resultColor = isWin
                            ? context.colors.accentText
                            : isDraw
                            ? context.colors.textPrimaryMuted
                            : context.colors.danger;
                        final scoreFontSize = fontOverride != null
                            ? (fontOverride + 2).f
                            : playerView == PlayerView.listView
                            ? 12.f
                            : playerView == PlayerView.gridView
                            ? 13.f
                            : 15.f;
                        return CappedTextScale(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: scoreFontSize,
                              fontWeight: FontWeight.w500,
                              color: resultColor,
                              height: 1.0,
                              letterSpacing: -0.2,
                            ),
                            strutStyle: const StrutStyle(
                              forceStrutHeight: true,
                              height: 1.0,
                              leading: 0,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        );
                      },
                    ),
                  )
                : null,
          ),
          if (effectiveGameModel.gameStatus.isFinished && revealSpoilers)
            SizedBox(
              width: playerView == PlayerView.gridView
                  ? 4.w
                  : playerView == PlayerView.listView
                  ? 5.w
                  : 6.w,
            ),
          if (showFlag) ...[
            FederationFlag(
              federation: federationForFlag,
              height: flagHeight,
              width: flagWidth,
              borderRadius: BorderRadius.circular(2.br),
            ),
            SizedBox(width: elementSpacing),
          ],
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Reserve space for edit icon if present
                final editIconSpace = onEditName != null ? 4.w + 14.ic : 0.0;
                final markSize = nameStyle.fontSize! * 1.15;
                final marksWidth = form == null
                    ? 0.0
                    : PlayerFormMarks.widthOf(form, markSize);
                final availableWidth =
                    constraints.maxWidth - editIconSpace - marksWidth;

                // Parse name parts - format is "Surname, Given Names"
                final fullName = effectivePlayerCard.name;
                final nameParts = fullName
                    .split(',')
                    .map((e) => e.trim())
                    .toList();
                final surname = nameParts.isNotEmpty
                    ? nameParts[0]
                    : ''; // Part before comma
                final firstName = nameParts.length > 1
                    ? nameParts[1]
                    : ''; // Part after comma

                // Build static parts
                final shownRating = eventRating == playerCard.rating
                    ? effectivePlayerCard.rating
                    : eventRating;
                final fullRating = shownRating > 0 ? ' $shownRating' : '';

                // Compact previews reserve a fixed name height. The board
                // and rows with a font override have room for scaled text.
                final textScaler =
                    playerView == PlayerView.boardView || fontOverride != null
                    ? context.textScaler
                    : TextScaler.noScaling;

                // Which name parts fit is measured once per distinct
                // (name, width, style) and remembered: rows rebuild far more
                // often than any of those change.
                // On a small board the title and the surname come first: the
                // rating gives way before a letter of the surname.
                final small =
                    playerView == PlayerView.gridView && fontOverride == null;
                final title = effectivePlayerCard.title;
                _PlayerNameFit fitWith(String rating) => _fitPlayerName(
                  surname: surname,
                  firstName: firstName,
                  title: title,
                  rating: rating,
                  compactName: compactName,
                  availableWidth: availableWidth,
                  nameStyle: nameStyle,
                  rankStyle: rankStyle,
                  ratingStyle: ratingStyle,
                  textScaler: textScaler,
                );
                final maxNameTapWidth = availableWidth < 0
                    ? 0.0
                    : availableWidth;
                final withRating = fitWith(fullRating);
                final rating = small && withRating.width > maxNameTapWidth
                    ? ''
                    : fullRating;
                final fit = rating == fullRating ? withRating : fitWith(rating);
                // Names keep the row's one fixed size everywhere (never scaled
                // to fit). The fit above already fell back to initials and then
                // to the surname alone; a surname still too wide fades out at
                // its end, and the rating stays beside it while it has room.
                // A pair lists every member in the same styles: full names on
                // the focused board when they fit, "GM Sarin & Ilfeld" on
                // cards, and only the last member fades when even that is too
                // wide.
                final nameWidget = pair != null
                    ? ConsultationPairLine(
                        pair: pair,
                        titleStyle: rankStyle,
                        nameStyle: nameStyle,
                        separatorStyle: nameStyle.copyWith(
                          color: ratingStyle.color,
                        ),
                        preferFull:
                            playerView == PlayerView.boardView && !compactName,
                        inlineFlagsFrom: 1,
                        flagWidth: flagWidth,
                        flagHeight: flagHeight,
                        flagGap: elementSpacing,
                        flagRadius: BorderRadius.circular(2.br),
                        trailing: rating,
                        trailingStyle: ratingStyle,
                        textScaler: textScaler,
                        semanticsSuffix: rating,
                      )
                    : playerNameLabel(
                        titlePrefix: title.isEmpty && small ? '' : '$title ',
                        surname: fit.surname,
                        firstName: fit.firstName,
                        rating: rating,
                        titleStyle: rankStyle,
                        nameStyle: nameStyle,
                        ratingStyle: ratingStyle,
                        textScaler: textScaler,
                        fits: fit.width <= maxNameTapWidth,
                        keepRating:
                            rating.isNotEmpty &&
                            fit.ratingWidth < maxNameTapWidth / 2,
                      );
                // Board-editor and local-analysis names are typed labels
                // ("White"), not people: nothing to open or pin.
                final source = effectiveGameModel.source;
                final canOpenNameMenu =
                    _nameMenuEnabled &&
                    onEditName == null &&
                    effectivePlayerCard.name.trim().isNotEmpty &&
                    source != GameSource.boardEditor &&
                    source != GameSource.localAnalysis;
                // The tap box is the label itself: as wide as the name, never
                // wider than the space beside the clock.
                final tappableName = GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: openPlayerScoreCard,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxNameTapWidth),
                    child: nameWidget,
                  ),
                );
                // The long-press sits on its own layer over the same name-only
                // rect, so the scorecard tap target stays exactly the name and
                // rows with the menu off keep the bare tap detector.
                final nameTarget = canOpenNameMenu
                    ? Builder(
                        builder: (nameContext) => GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onLongPress: () => CardContextMenu.open(
                            nameContext,
                            actions: (menuContext) => playerMenuActions(
                              menuContext,
                              ref,
                              playerName: effectivePlayerCard.name,
                              fideId: effectivePlayerCard.fideId,
                              title: effectivePlayerCard.title.trim().isEmpty
                                  ? null
                                  : effectivePlayerCard.title,
                              federation: effectivePlayerCard.countryCode,
                              rating: effectivePlayerCard.rating > 0
                                  ? effectivePlayerCard.rating
                                  : null,
                              gamebasePlayerId:
                                  effectivePlayerCard.gamebasePlayerId,
                              onOpen: () {
                                if (context.mounted) {
                                  return openPlayerScoreCard();
                                }
                              },
                              openLabel: 'Open scorecard',
                              openIcon: Icons.open_in_new_rounded,
                              // A pair offers each member's own profile, by
                              // that member's FIDE id.
                              extra: pair == null
                                  ? const []
                                  : consultationMemberProfileActions(
                                      menuContext,
                                      pair,
                                    ),
                            ),
                          ),
                          child: tappableName,
                        ),
                      )
                    : tappableName;

                if (onEditName != null) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: tappableName),
                        SizedBox(width: 4.w),
                        GestureDetector(
                          onTap: () => _showEditNameDialog(
                            context,
                            effectivePlayerCard.name,
                            onEditName!,
                          ),
                          child: Icon(
                            Icons.edit,
                            size: 14.ic,
                            color: context.textInk(0.4),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                if (form == null) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: nameTarget,
                  );
                }
                return Row(
                  children: [
                    Flexible(child: nameTarget),
                    PlayerFormMarks(
                      form: form,
                      size: markSize,
                      // Free room after the marks makes them easier to hit.
                      reach: (maxNameTapWidth - fit.width).clamp(0.0, 16.0),
                    ),
                  ],
                );
              },
            ),
          ),
          // A fixed gap between the name and whatever ends the row (the
          // pin, the clock's box), so a long name fades out before it
          // reaches the box instead of running into it.
          if (isPinned || (showClock && hasClockData))
            SizedBox(width: playerView == PlayerView.boardView ? 8.w : 6.w),
          if (isPinned) ...[
            SvgPicture.asset(
              SvgAsset.pin,
              colorFilter: ColorFilter.mode(kpinColor, BlendMode.srcIn),
              height: playerView == PlayerView.gridView ? 12.h : 12.h,
              width: playerView == PlayerView.gridView ? 12.w : 12.w,
            ),
            SizedBox(width: playerView == PlayerView.gridView ? 3.w : 4.w),
          ],
          // Always show clock/time on the right - simplified structure to prevent overflow
          if (showClock && hasClockData)
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: clockPadding,
                vertical: 1.sp,
              ),
              // The clock of the side to move is framed. Raw cyan at 0.4
              // all but vanishes on paper, so light frames it in the
              // accent ink instead.
              decoration: BoxDecoration(
                color: visibleIsCurrentPlayer
                    ? (context.isLightTheme
                          ? context.colors.accentText.withValues(alpha: 0.1)
                          : kPrimaryColor.withValues(alpha: 0.12))
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(
                  playerView == PlayerView.gridView ? 3.br : 4.br,
                ),
                // Border always occupies space (transparent when inactive) so
                // the row's height never changes as the active player flips
                // during move navigation — otherwise the board shifts.
                border: Border.all(
                  color: visibleIsCurrentPlayer
                      ? (context.isLightTheme
                            ? context.colors.accentText.withValues(alpha: 0.75)
                            : kPrimaryColor.withValues(alpha: 0.4))
                      : Colors.transparent,
                  width: 0.7,
                ),
              ),
              child: _PlayerClock(
                isWhitePlayer: isWhitePlayer,
                gamesTourModel: effectiveGameModel,
                chessBoardState: chessBoardState,
                isCurrentPlayer: visibleIsCurrentPlayer,
                timeStyle: timeStyle,
                moveTime: moveTime,
                isReplay: isReplay,
                // Belt-and-suspenders: even if a caller passes the flag on a
                // card/list/grid row, the extra digit is board-view only.
                showSubSecondClock:
                    showSubSecondClock && playerView == PlayerView.boardView,
              ),
            ),
          SizedBox(width: endPadding),
        ],
      ),
    );
  }
}

void _showEditNameDialog(
  BuildContext context,
  String currentName,
  ValueChanged<String> onSave,
) {
  final controller = TextEditingController(text: currentName);
  showAlertModal<void>(
    context: context,
    child: Builder(
      builder: (dialogContext) => PopupGlass(
        width: double.infinity,
        padding: EdgeInsets.all(20.sp),
        borderRadius: BorderRadius.circular(16.br),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Edit Player Name',
              style: AppTypography.textMdBold.copyWith(
                color: dialogContext.colors.textPrimary,
              ),
            ),
            SizedBox(height: 16.h),
            TextField(
              inputFormatters: shortTextOnly,
              controller: controller,
              autofocus: true,
              style: AppTypography.textSmRegular.copyWith(
                color: dialogContext.colors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: 'Player name',
                hintStyle: AppTypography.textSmRegular.copyWith(
                  color: dialogContext.textInk(0.4),
                ),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: dialogContext.colors.textPrimary.withValues(
                      alpha: 0.2,
                    ),
                  ),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: dialogContext.colors.textPrimary.withValues(
                      alpha: 0.7,
                    ),
                  ),
                ),
              ),
              onSubmitted: (value) {
                final trimmed = value.trim();
                if (trimmed.isNotEmpty && trimmed != currentName) {
                  onSave(trimmed);
                }
                Navigator.of(dialogContext).pop();
              },
            ),
            SizedBox(height: 20.h),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: Text(
                      'Cancel',
                      style: AppTypography.textSmMedium.copyWith(
                        color: dialogContext.textInk(0.6),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      final trimmed = controller.text.trim();
                      if (trimmed.isNotEmpty && trimmed != currentName) {
                        onSave(trimmed);
                      }
                      Navigator.of(dialogContext).pop();
                    },
                    style: mainButtonStyle(dialogContext),
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  ).whenComplete(controller.dispose);
}

class _PlayerClock extends StatelessWidget {
  const _PlayerClock({
    required this.isWhitePlayer,
    required this.gamesTourModel,
    required this.chessBoardState,
    required this.isCurrentPlayer,
    required this.timeStyle,
    required this.moveTime,
    required this.isReplay,
    required this.showSubSecondClock,
  });

  final bool isWhitePlayer;
  final GamesTourModel gamesTourModel;
  final ChessBoardStateNew? chessBoardState;
  final bool isCurrentPlayer;
  final TextStyle timeStyle;
  final String? moveTime;

  /// The row follows a replay's ply, never the game's latest position.
  final bool isReplay;
  final bool showSubSecondClock;

  @override
  Widget build(BuildContext context) {
    final effectiveGameModel = gamesTourModel;
    final currentPosition = chessBoardState?.isAnalysisMode == true
        ? chessBoardState?.analysisState.position
        : chessBoardState?.position;
    final effectiveMoveIndex = chessBoardState?.isAnalysisMode == true
        ? chessBoardState!.analysisState.currentMoveIndex
        : chessBoardState?.currentMoveIndex ?? -1;
    final latestMainlineIndex = chessBoardState == null
        ? -1
        : chessBoardState!.moveSans.length - 1;
    final isShowingLivePosition = isReplay
        ? false
        : chessBoardState == null
        ? true
        : isShowingLiveBoardPosition(
            currentFen: currentPosition?.fen,
            liveFen: effectiveGameModel.fen,
            currentMoveIndex: effectiveMoveIndex,
            latestMainlineIndex: latestMainlineIndex,
            isInAnalysisVariation:
                chessBoardState!.analysisState.isInAnalysisVariation,
          );

    final liveActivePlayer = effectiveGameModel.activePlayer;
    final isLiveCurrentPlayer =
        liveActivePlayer != null &&
        ((isWhitePlayer && liveActivePlayer == Side.white) ||
            (!isWhitePlayer && liveActivePlayer == Side.black));
    final shouldCountForThisPlayer = isShowingLivePosition
        ? isLiveCurrentPlayer
        : isCurrentPlayer;

    // Determine if this player's clock should be counting down
    // Only countdown for live games when at the latest move and it's this player's turn
    // Never countdown when exploring analysis variations - always show static clock time
    final isClockRunning =
        effectiveGameModel.source == GameSource.supabase &&
        effectiveGameModel.gameStatus.isOngoing &&
        effectiveGameModel.lastMoveTime != null &&
        shouldCountForThisPlayer &&
        isShowingLivePosition &&
        !(chessBoardState?.analysisState.isInAnalysisVariation ??
            false); // Never countdown when exploring analysis variations

    // Use atomic countdown text widget for optimized rebuilds
    // Get the clock values for this player
    // BUSINESS LOGIC:
    // - last_clock_white/black are snapshots when that player's clock STOPPED (when they made their move)
    // - last_move_time is when the previous move was completed (previous player's clock stopped)
    // - If it's this player's turn NOW, count down from their saved clock since last_move_time
    // - If it's NOT this player's turn, show their static saved clock value

    final clockCentiseconds = isWhitePlayer
        ? effectiveGameModel.whiteClockCentiseconds
        : effectiveGameModel.blackClockCentiseconds;
    final liveClockSeconds = isWhitePlayer
        ? effectiveGameModel.whiteClockSeconds
        : effectiveGameModel.blackClockSeconds;

    return AtomicCountdownText(
      // Force a fresh countdown widget when either the reference time or the
      // live clock snapshot changes.
      //
      // The sub-second board clock keeps a stable identity instead: it derives
      // everything from its props each tick, and remounting it on every move
      // would reset the tenths reveal mid-spring — the digit has to be able to
      // animate out when the turn passes to the other row.
      key: showSubSecondClock
          ? ValueKey('board-sub-second-clock-${isWhitePlayer ? 'w' : 'b'}')
          : ValueKey(
              '${effectiveGameModel.lastMoveTime?.millisecondsSinceEpoch ?? 0}:${liveClockSeconds ?? -1}',
            ),
      showSubSecond: showSubSecondClock,
      moveTime: moveTime, // Primary for past moves: PGN-parsed move times (more accurate for historical display)
      clockSeconds:
          // Prefer streamed clock snapshots whenever the board is on the live
          // position. PGN clock tags are only used for historical navigation.
          isShowingLivePosition ? liveClockSeconds : null,
      clockCentiseconds:
          clockCentiseconds, // Fallback source: raw database clock
      lastMoveTime:
          effectiveGameModel.lastMoveTime, // Critical for live countdown timing
      isActive: isClockRunning,
      style: timeStyle,
    );
  }
}

typedef _PlayerNameFit = ({
  String surname,
  String firstName,
  double width,
  double ratingWidth,
});

/// One player's label on a single line: [titlePrefix] (the title and its
/// space, as the caller spells it), the name parts and [rating], each in its
/// row's own fixed style. Nothing here ever scales the text: player names keep
/// one size everywhere. Callers pick the name parts first (full name, then the
/// first name as initials, then the surname alone); a label still too wide for
/// its space fades out at its end ([TextOverflow.fade], never an ellipsis).
///
/// [fits] says the whole label was measured to fit: it is then one paragraph,
/// exactly as measured. Otherwise, with [keepRating], the rating sits outside
/// the fade so it stays readable beside a long surname; without it the whole
/// label fades.
Widget playerNameLabel({
  required String titlePrefix,
  required String surname,
  required String firstName,
  required String rating,
  required TextStyle titleStyle,
  required TextStyle nameStyle,
  required TextStyle ratingStyle,
  TextScaler textScaler = TextScaler.noScaling,
  required bool fits,
  required bool keepRating,
}) {
  final nameSpans = <InlineSpan>[
    if (titlePrefix.isNotEmpty) TextSpan(text: titlePrefix, style: titleStyle),
    if (surname.isNotEmpty) TextSpan(text: surname, style: nameStyle),
    if (firstName.isNotEmpty) TextSpan(text: firstName, style: nameStyle),
  ];
  final ratingSpan = TextSpan(text: rating, style: ratingStyle);
  Widget paragraph(List<InlineSpan> spans) => RichText(
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.fade,
    textAlign: TextAlign.left,
    textScaler: textScaler,
    text: TextSpan(style: nameStyle, children: spans),
  );
  if (fits || !keepRating || rating.isEmpty) {
    return paragraph([...nameSpans, if (rating.isNotEmpty) ratingSpan]);
  }
  return Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Flexible(child: paragraph(nameSpans)),
      paragraph([ratingSpan]),
    ],
  );
}

final Map<Object, _PlayerNameFit> _playerNameFits = <Object, _PlayerNameFit>{};
bool _playerNameFitsWatchFonts = false;

/// Decides how much of a player's name fits in [availableWidth] and how wide
/// the result is. `firstName` in the result carries its own separator (", "
/// or " ") so the caller only concatenates.
///
/// The answer depends only on the arguments, so it is cached. A font that
/// finishes loading changes text widths, which clears the cache.
_PlayerNameFit _fitPlayerName({
  required String surname,
  required String firstName,
  required String title,
  required String rating,
  required bool compactName,
  required double availableWidth,
  required TextStyle nameStyle,
  required TextStyle rankStyle,
  required TextStyle ratingStyle,
  required TextScaler textScaler,
}) {
  final key = (
    surname,
    firstName,
    title,
    rating,
    compactName,
    availableWidth,
    nameStyle,
    rankStyle,
    ratingStyle,
    textScaler,
  );
  final cached = _playerNameFits[key];
  if (cached != null) return cached;
  if (!_playerNameFitsWatchFonts) {
    _playerNameFitsWatchFonts = true;
    PaintingBinding.instance.systemFonts.addListener(_playerNameFits.clear);
  }

  final textPainter = TextPainter(
    textDirection: TextDirection.ltr,
    maxLines: 1,
    textScaler: textScaler,
  );

  // Smart truncation: always prioritize showing full surname
  // Only abbreviate/truncate other parts, never reduce surname to initials
  String displaySurname = surname;
  String displayFirstName = firstName.isNotEmpty ? ', $firstName' : '';

  if (compactName && surname.isNotEmpty) {
    // Compact form: "Surname I." — last name + first initial.
    final trimmedFirst = firstName.trim();
    if (trimmedFirst.isNotEmpty) {
      displayFirstName = ' ${trimmedFirst.characters.first.toUpperCase()}.';
    } else {
      // No "Surname, Given" comma: treat "Given ... Surname" by
      // taking the last token as the surname and the first token's
      // initial (e.g. "Magnus Carlsen" -> "Carlsen M.").
      final tokens = surname
          .split(_playerNameWhitespace)
          .where((token) => token.isNotEmpty)
          .toList();
      // "Gukesh D" is as short as it gets: an initial is no surname.
      if (tokens.length > 1 && tokens.last.replaceAll('.', '').length > 1) {
        displaySurname = tokens.last;
        displayFirstName = ' ${tokens.first.characters.first.toUpperCase()}.';
      } else {
        displayFirstName = '';
      }
    }
  } else if (surname.isNotEmpty) {
    // Strategy 1: Try full surname + full first name
    textPainter.text = TextSpan(
      children: [
        TextSpan(text: '$title ', style: rankStyle),
        TextSpan(text: surname, style: nameStyle),
        if (firstName.isNotEmpty)
          TextSpan(text: ', $firstName', style: nameStyle),
        TextSpan(text: rating, style: ratingStyle),
      ],
    );
    textPainter.layout();

    // If doesn't fit, start trimming (but keep full surname!)
    if (textPainter.width > availableWidth && firstName.isNotEmpty) {
      // Strategy 2: Keep full surname + abbreviate first name
      final firstNameParts = firstName.split(' ');
      final abbreviatedFirst = firstNameParts
          .where((part) => part.isNotEmpty)
          .map((part) => '${part.characters.first}.')
          .join(' ');
      displayFirstName = ', $abbreviatedFirst';

      textPainter.text = TextSpan(
        children: [
          TextSpan(text: '$title ', style: rankStyle),
          TextSpan(text: surname, style: nameStyle),
          TextSpan(text: displayFirstName, style: nameStyle),
          TextSpan(text: rating, style: ratingStyle),
        ],
      );
      textPainter.layout();

      // Strategy 3: If still doesn't fit, drop first name entirely
      if (textPainter.width > availableWidth) {
        displayFirstName = '';
      }
    }
  }

  // Always layout the FINAL display text before reading width.
  // compactName / empty-surname paths never entered the measure
  // loop above.
  textPainter.text = TextSpan(
    style: nameStyle,
    children: [
      TextSpan(text: '$title ', style: rankStyle),
      if (displaySurname.isNotEmpty)
        TextSpan(text: displaySurname, style: nameStyle),
      if (displayFirstName.isNotEmpty)
        TextSpan(text: displayFirstName, style: nameStyle),
      TextSpan(text: rating, style: ratingStyle),
    ],
  );
  textPainter.layout();
  final width = textPainter.width;
  textPainter.text = TextSpan(text: rating, style: ratingStyle);
  textPainter.layout();
  final fit = (
    surname: displaySurname,
    firstName: displayFirstName,
    width: width,
    ratingWidth: textPainter.width,
  );
  textPainter.dispose();

  if (_playerNameFits.length >= 2048) _playerNameFits.clear();
  return _playerNameFits[key] = fit;
}

final RegExp _playerNameWhitespace = RegExp(r'\s+');
