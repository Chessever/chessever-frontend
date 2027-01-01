import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_links.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/chess_progress_bar.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/games_tour_content_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_online_ratings.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_player_marks.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/player_form_marks.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/string_utils_provider.dart';
import 'package:chessever2/widgets/app_button.dart';
import 'package:chessever2/widgets/atomic_countdown_text.dart';
import 'package:chessever2/widgets/backfilled_federation_flag.dart';
import 'package:chessever2/widgets/consultation_pair_label.dart';
import 'package:chessever2/repository/library/library_game_event.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/screens/chessboard/widgets/context_pop_up_menu.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart'
    show withLiveRoundRow;

class GameCard extends ConsumerWidget {
  const GameCard({
    required this.matchComparison,
    required this.onPinToggle,
    required this.pinnedIds,
    required this.onTap,
    this.onShare,
    this.allowStockfishFallback = true,
    this.footerDetail,
    this.finishedFooter,
    this.showPin = true,
    this.menuActions,
    this.showPieceColorMarks = false,
    this.liveRoundRow,
    this.viewSource,
    super.key,
  });

  /// The list the card is in, as the board it opens knows it: says which
  /// rating a chess.com game shows ([watchShownRating]).
  final ChessboardView? viewSource;

  /// Draws a small White/Black square before each player's name. Only
  /// match-play knockout rows turn it on: their players keep one side in
  /// every game, so position no longer tells the colour.
  final bool showPieceColorMarks;

  /// Replaces the long-press menu's rows (Pin, Share, My Space) for a host
  /// whose game is its own thing (a saved like: open the copy, edit, remove).
  final List<LibraryMenuAction> Function(BuildContext context)? menuActions;

  final MatchWithComparison matchComparison;

  /// Newer than the game where the feed runs late; only drawn.
  final LiveRoundRow? liveRoundRow;
  final FutureOr<void> Function(GamesTourModel game) onPinToggle;

  /// Optional metadata line for the footer strip, used by archive lists where
  /// the game never "started" so there is no clock and no last move to show.
  /// Ignored once either of those has something to render.
  final String? footerDetail;

  /// Names a finished game in its strip instead of leaving the final clocks
  /// and a last move there; null keeps the clocks of a finished broadcast.
  final FinishedFooterStyle? finishedFooter;

  /// Whether the long-press menu offers Pin. Archive lists have no pin target,
  /// so they drop the item instead of showing one that does nothing.
  final bool showPin;

  /// Opens the share flow for this game. When null, the long-press Share
  /// action is a no-op (the menu just closes).
  final FutureOr<void> Function(GamesTourModel game)? onShare;
  final List<String> pinnedIds;
  final Function() onTap;
  final bool allowStockfishFallback;

  bool get isPinned => pinnedIds.contains(matchComparison.game.gameId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TappableScale(
      onTap: () {
        HapticFeedbackService.cardTap();
        onTap();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => _showContextMenu(context, ref),
        child: _surface(
          context,
          allowStockfishFallback: allowStockfishFallback,
        ),
      ),
    );
  }

  /// The card as drawn in the list. The long-press menu lifts this same
  /// surface (pin mark, footer and light-theme edge included), so the card in
  /// focus is the card the user pressed rather than a look-alike.
  Widget _surface(
    BuildContext context, {
    required bool allowStockfishFallback,
  }) {
    final body = SizedBox(
      width: double.infinity,
      child: _GameCardContent(
        matchComparison: MatchWithComparison(
          game: withLiveRoundRow(matchComparison.game, liveRoundRow),
          comparison: matchComparison.comparison,
        ),
        allowStockfishFallback: allowStockfishFallback,
        footerDetail: footerDetail,
        finishedFooter: finishedFooter,
        showPieceColorMarks: showPieceColorMarks,
        isPinned: isPinned,
        viewSource: viewSource,
      ),
    );

    // In light theme, lift the card with the same iOS-style treatment as the
    // settings page _SettingCard: faint divider border + soft shadow. The
    // inner sections already round to 12br, so the outer wrapper matches.
    // Dark theme is unchanged — no wrapper. One lift for every row
    // ([GameCardFrame.lift]), so a saved opening's row cannot drift from it.
    return GameCardFrame.lift(context, child: body);
  }

  /// One menu, everywhere. This used to be a bespoke blurred overlay that
  /// scaled the whole card up behind an 18-sigma backdrop blur — a heavier,
  /// visually unrelated treatment to the one the Library cards use. Both now
  /// go through [showLibraryContextMenu], so a long press feels the same
  /// wherever the user does it.
  void _showContextMenu(BuildContext context, WidgetRef ref) {
    final game = matchComparison.game;
    final spaceDraft = gameSpaceShortcutDraft(game);
    showLibraryContextMenu(
      context: context,
      // The lifted copy never starts the engine: the list card already owns
      // any evaluation, and the copy only lives while the menu is open.
      previewBuilder: (previewContext) =>
          _surface(previewContext, allowStockfishFallback: false),
      onPreviewTap: () {
        HapticFeedbackService.cardTap();
        onTap();
      },
      actions:
          menuActions?.call(context) ??
          [
            if (showPin)
              LibraryMenuAction(
                icon: isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                label: isPinned ? 'Unpin' : 'Pin',
                onSelected: () => onPinToggle(game),
              ),
            // A collection game's PGN leaves only through its collection's
            // board, which knows the reader's copy rules (contract §8, §10).
            if (!game.isCollectionGame)
              LibraryMenuAction(
                icon: Icons.ios_share_rounded,
                label: 'Share',
                onSelected: () => onShare?.call(game),
              ),
            ...headToHeadMenuActions(context, game),
            if (spaceDraft != null)
              spaceMenuAction(context: context, ref: ref, draft: spaceDraft),
          ],
    );
  }
}

/// The compact game row without a game: its 60.h player strip (a start
/// slot where the first player stands, then an end slot) over its 24.h
/// footer strip, in the row's exact surfaces, radii and light-theme edge.
/// For a thing that sits among game rows and must read as one of them (a
/// saved opening: its name and ECO where a player's name and rating stand,
/// its board at the end, its line where the last move goes).
///
/// [startFlex] widens the start slot over the end one (a row of a game
/// gives each player a third).
class GameCardFrame extends StatelessWidget {
  const GameCardFrame({
    super.key,
    required this.start,
    this.end,
    this.footer,
    this.startFlex = 1,
  });

  final Widget start;
  final Widget? end;
  final Widget? footer;
  final int startFlex;

  /// Names and results on the player strip, which is light in both themes:
  /// paper, or a strong grey in dark mode.
  static Color ink(BuildContext context) =>
      context.isLightTheme ? context.colors.textPrimary : kBlackColor;

  /// Title and rating on that strip.
  static Color detailInk(BuildContext context) => context.isLightTheme
      ? context.colors.textSecondary
      : context.colors.surface;

  /// The name of the player who lost.
  static Color beatenInk(BuildContext context) => context.isLightTheme
      ? context.colors.textPrimaryMuted
      : context.colors.surface;

  /// A player's name on the strip.
  static TextStyle nameStyle(BuildContext context) =>
      AppTypography.textXsMedium.copyWith(color: ink(context));

  /// A player's title and rating under the name.
  static TextStyle detailStyle(BuildContext context) =>
      AppTypography.textXsMedium.copyWith(color: detailInk(context));

  /// The last move in the footer.
  static TextStyle footerStyle(BuildContext context) =>
      AppTypography.textXsMedium.copyWith(color: context.colors.textPrimary);

  /// The player strip's height.
  static double get stripHeight => 60.h;

  /// The footer strip's height.
  static double get footerHeight => 24.h;

  static double _lineHeight(BuildContext context, TextStyle style) =>
      MediaQuery.textScalerOf(context).scale(style.fontSize!) *
      (style.height ?? 1);

  /// The player strip's height at the reader's text size: [stripHeight],
  /// taller when two text lines need it at accessibility sizes. Skeletons
  /// read it too, so a plate stands as tall as the row that replaces it.
  static double stripHeightOf(BuildContext context) => math.max(
    stripHeight,
    _lineHeight(context, nameStyle(context)) * 2 + 16.sp,
  );

  /// The footer strip's height at the reader's text size: [footerHeight],
  /// taller when its one line needs it.
  static double footerHeightOf(BuildContext context) =>
      math.max(footerHeight, _lineHeight(context, footerStyle(context)) + 4.sp);

  /// The row's player strip around [child]: its height, inset, surface,
  /// top corners and, on paper, the divider under it. [GameCard] draws its
  /// players in this very strip.
  static Widget playerStrip(BuildContext context, {required Widget child}) {
    return Container(
      // Two text lines must remain inside the strip at accessibility sizes.
      height: stripHeightOf(context),
      padding: EdgeInsets.symmetric(horizontal: 16.sp),
      decoration: BoxDecoration(
        color: context.isLightTheme
            ? context.colors.surface
            : context.colors.textPrimaryMuted,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(12.br),
          topRight: Radius.circular(12.br),
        ),
        border: context.isLightTheme
            ? Border(
                bottom: BorderSide(
                  color: context.colors.divider.withValues(alpha: 0.6),
                  width: 1,
                ),
              )
            : null,
      ),
      child: child,
    );
  }

  /// The row's footer strip around [child] (clocks and the last move on a
  /// game): its height, inset, surface and bottom corners.
  static Widget footerStrip(BuildContext context, {required Widget child}) {
    return Container(
      height: footerHeightOf(context),
      padding: EdgeInsets.symmetric(horizontal: 16.sp),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(12.br),
          bottomRight: Radius.circular(12.br),
        ),
      ),
      child: child,
    );
  }

  /// The row's lift: on paper a faint divider edge and a tight shadow around
  /// the rounded card; dark stands on its tone, unwrapped.
  static Widget lift(BuildContext context, {required Widget child}) {
    if (!context.isLightTheme) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12.br),
        border: Border.all(
          color: context.colors.divider.withValues(alpha: 0.5),
        ),
        boxShadow: [
          BoxShadow(
            color: context.colors.shadow,
            blurRadius: 10,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final trailing = end;
    return lift(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          playerStrip(
            context,
            child: Row(
              children: [
                Expanded(flex: startFlex, child: start),
                if (trailing != null)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: trailing,
                    ),
                  ),
              ],
            ),
          ),
          footerStrip(
            context,
            child: Center(child: footer ?? const SizedBox.shrink()),
          ),
        ],
      ),
    );
  }
}

class _GameCardContent extends ConsumerWidget {
  const _GameCardContent({
    required this.matchComparison,
    this.showClock = true,
    this.allowStockfishFallback = true,
    this.footerDetail,
    this.finishedFooter,
    this.showPieceColorMarks = false,
    this.isPinned = false,
    this.viewSource,
  });

  final ChessboardView? viewSource;

  final bool isPinned;
  final MatchWithComparison matchComparison;
  final bool showClock;
  final bool allowStockfishFallback;
  final String? footerDetail;
  final FinishedFooterStyle? finishedFooter;
  final bool showPieceColorMarks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      children: [
        _TopSection(
          matchComparison: matchComparison,
          allowStockfishFallback: allowStockfishFallback,
          showPieceColorMarks: showPieceColorMarks,
          viewSource: viewSource,
        ),
        _BottomSection(
          matchComparison: matchComparison,
          showClock: showClock,
          footerDetail: footerDetail,
          finishedFooter: finishedFooter,
          isPinned: isPinned,
        ),
      ],
    );
  }
}

/// Public wrapper for GameCardContent to be used in other screens
class GamesTourGameCardBody extends ConsumerWidget {
  const GamesTourGameCardBody({
    required this.matchComparison,
    this.eventName,
    this.showClock = true,
    this.allowStockfishFallback = true,
    super.key,
  });

  final MatchWithComparison matchComparison;
  final String? eventName;
  final bool showClock;
  final bool allowStockfishFallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Event name header (only shown when eventName is provided)
        if (eventName != null && eventName!.isNotEmpty)
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
            decoration: BoxDecoration(
              color: context.colors.surfaceRecessed,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(12.br),
                topRight: Radius.circular(12.br),
              ),
            ),
            child: Text(
              eventName!,
              style: AppTypography.textXsMedium.copyWith(
                color: context.colors.textPrimary.withValues(alpha: 0.7),
              ),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
            ),
          ),
        // Main card content with adjusted corners
        ClipRRect(
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(
              eventName != null && eventName!.isNotEmpty ? 0 : 12.br,
            ),
            topRight: Radius.circular(
              eventName != null && eventName!.isNotEmpty ? 0 : 12.br,
            ),
            bottomLeft: Radius.circular(12.br),
            bottomRight: Radius.circular(12.br),
          ),
          child: _GameCardContent(
            matchComparison: matchComparison,
            showClock: showClock,
            allowStockfishFallback: allowStockfishFallback,
          ),
        ),
      ],
    );
  }
}

class _TopSection extends ConsumerWidget {
  const _TopSection({
    required this.matchComparison,
    required this.allowStockfishFallback,
    required this.viewSource,
    this.showPieceColorMarks = false,
  });

  final MatchWithComparison matchComparison;
  final bool allowStockfishFallback;
  final ChessboardView? viewSource;
  final bool showPieceColorMarks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderedPlayers = teamOrderedPlayers(matchComparison);
    final player1 = orderedPlayers.teamOne;
    final player2 = orderedPlayers.teamTwo;
    // The left player is White unless the card is flipped.
    final player1IsWhite =
        matchComparison.comparison != MatchComparison.oppositeOrder;
    final status = matchComparison.game.effectiveGameStatus;
    final decisive =
        status == GameStatus.whiteWins || status == GameStatus.blackWins;
    // The winner's name leads a decided game, unless the event hides results.
    final whiteWon = decisive && !_hidesSpoilers(ref, matchComparison.game)
        ? status == GameStatus.whiteWins
        : null;
    PlayerForm? formOf(PlayerCard player, {required bool isWhite}) =>
        EventPlayerMarks.formOf(
          context,
          gameId: matchComparison.game.gameId,
          fideId: player.fideId,
          name: player.name,
          lost:
              status == (isWhite ? GameStatus.blackWins : GameStatus.whiteWins),
        );
    return GameCardFrame.playerStrip(
      context,
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: _GamesRound(
              player: player1,
              rating: watchShownRating(
                context,
                ref,
                matchComparison.game,
                player1,
                view: viewSource,
              ),
              won: whiteWon == null ? null : whiteWon == player1IsWhite,
              form: formOf(player1, isWhite: player1IsWhite),
              tourId: matchComparison.game.tourId,
              pieceColor: showPieceColorMarks
                  ? (player1IsWhite ? Side.white : Side.black)
                  : null,
            ),
          ),
          Expanded(
            flex: 2,
            child: _CenterContent(
              matchWithComparison: matchComparison,
              allowStockfishFallback: allowStockfishFallback,
            ),
          ),
          Expanded(
            flex: 3,
            child: _GamesRound(
              player: player2,
              rating: watchShownRating(
                context,
                ref,
                matchComparison.game,
                player2,
                view: viewSource,
              ),
              won: whiteWon == null ? null : whiteWon != player1IsWhite,
              atEnd: true,
              form: formOf(player2, isWhite: !player1IsWhite),
              tourId: matchComparison.game.tourId,
              pieceColor: showPieceColorMarks
                  ? (player1IsWhite ? Side.black : Side.white)
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether this event hides its results (No Spoilers).
///
/// `.select()` narrows a card's rebuilds to the one derived flag. Only
/// broadcast games consult it: archive sources (gamebase, TWIC, saved) put an
/// event *name* in tourId, which never matches a stored key, so the read only
/// cost a sqlite hit per distinct event and left the result blank for a frame
/// before popping in.
bool _hidesSpoilers(WidgetRef ref, GamesTourModel game) =>
    game.source == GameSource.supabase &&
    ref.watch(
      eventNoSpoilersProvider(
        game.tourId,
      ).select((state) => state.isLoading || state.enabled),
    );

class _CenterContent extends ConsumerWidget {
  const _CenterContent({
    required this.matchWithComparison,
    required this.allowStockfishFallback,
  });

  final MatchWithComparison matchWithComparison;
  final bool allowStockfishFallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveStatus = matchWithComparison.game.effectiveGameStatus;

    // Check if engine gauge is enabled in settings
    final showEngineGauge = ref.watch(
      engineSettingsProviderNew.select(
        (state) => state.valueOrNull?.shouldShowEngineGaugeInGrid ?? true,
      ),
    );

    final hideSpoilers = _hidesSpoilers(ref, matchWithComparison.game);

    // If game is not ongoing, show result text unless this event is spoiler-free.
    if (effectiveStatus != GameStatus.ongoing) {
      if (hideSpoilers && effectiveStatus.isFinished) {
        return const SizedBox.shrink();
      }
      return Center(
        child: StatusText(
          status: _displayTextSupporter(matchWithComparison),
          color: GameCardFrame.ink(context),
        ),
      );
    }

    // If game hasn't started yet, show "VS" instead of eval bar
    if (!matchWithComparison.game.hasStarted) {
      return Center(
        child: StatusText(
          status: 'VS',
          color: GameCardFrame.detailInk(context),
        ),
      );
    }

    // No Spoilers also hides live evaluation. Keep a neutral live-state marker
    // so the card still communicates that moves and clocks are updating.
    if (hideSpoilers) {
      return Center(
        child: StatusText(status: 'LIVE', color: context.colors.accentText),
      );
    }

    // A stored unfinished PGN is a recorded position, not a live broadcast.
    if (!showEngineGauge) {
      return Center(
        child: StatusText(
          status: matchWithComparison.game.source == GameSource.supabase
              ? 'LIVE'
              : '*',
          color: context.colors.accentText,
        ),
      );
    }

    // Show the eval progress bar
    return Center(
      child: matchWithComparison.comparison == MatchComparison.sameOrder
          ? ChessProgressBar(
              gamesTourModel: matchWithComparison.game,
              allowStockfishFallback: allowStockfishFallback,
            )
          : ChessProgressBar.reversedMode(
              gamesTourModel: matchWithComparison.game,
              allowStockfishFallback: allowStockfishFallback,
            ),
    );
  }
}

class _BottomSection extends ConsumerWidget {
  const _BottomSection({
    required this.matchComparison,
    this.showClock = true,
    this.footerDetail,
    this.finishedFooter,
    this.isPinned = false,
  });

  /// Marked in this strip, before its words, where no name can run into it.
  final bool isPinned;
  final MatchWithComparison matchComparison;
  final bool showClock;
  final String? footerDetail;
  final FinishedFooterStyle? finishedFooter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lastMoveNotation = _LastMoveNotation(
      lastMove: matchComparison.game.lastMove,
      fen: matchComparison.game.fen,
      isPinned: isPinned,
    );
    final pin = [
      if (isPinned) ...[const PinMark(), SizedBox(width: 6.w)],
    ];

    final game = matchComparison.game;
    // A finished game's last move is not information by itself: a list that
    // asks for it (finishedFooter) names the event, the opening code and the
    // date it was played instead, the same line the library rows carry, in
    // place of the final clocks. Ongoing games keep their clocks, and cards
    // that pass no style keep the strip they always had.
    final style = finishedFooter;
    final finishedGame =
        game.gameStatus == GameStatus.whiteWins ||
        game.gameStatus == GameStatus.blackWins ||
        game.gameStatus == GameStatus.draw;
    if (style != null && finishedGame) {
      final finished = FinishedGameFooter.maybe(game, style: style);
      if (finished != null) {
        return GameCardFrame.footerStrip(
          context,
          child: Row(
            children: [
              ...pin,
              Expanded(child: finished),
            ],
          ),
        );
      }
      if (style.hideWhenMissing) return const SizedBox.shrink();
    }
    final storedWithoutClocks =
        game.source != GameSource.supabase &&
        game.whiteClockSeconds == null &&
        game.blackClockSeconds == null &&
        game.whiteClockCentiseconds == 0 &&
        game.blackClockCentiseconds == 0;
    // A stored game may have real moves but no recorded clocks. Its move
    // notation remains useful; placeholder timers do not.
    if (!showClock || !game.hasStarted || storedWithoutClocks) {
      final detail = footerDetail?.trim() ?? '';
      final hasNotation =
          formatGameCardLastMoveNotation(
            lastMove: matchComparison.game.lastMove,
            fen: matchComparison.game.fen,
          )?.isNotEmpty ??
          false;
      return GameCardFrame.footerStrip(
        context,
        child: Row(
          children: [
            if (!hasNotation && detail.isNotEmpty) ...[
              ...pin,
              Expanded(
                child: Center(
                  child: Text(
                    detail,
                    style: AppTypography.textXsRegular.copyWith(
                      color: context.colors.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
              ),
            ] else
              Expanded(child: lastMoveNotation),
          ],
        ),
      );
    }

    final desiredClockWidth = _gameCardClockColumnWidth(context);
    Widget clock(Side side, {bool atEnd = false}) => _TimerWidget(
      atEnd: atEnd,
      turn: game.activePlayer == side,
      time: side == Side.white ? game.whiteTimeDisplay : game.blackTimeDisplay,
      gamesTourModel: game,
      isWhitePlayer: side == Side.white,
    );
    final leftSide = matchComparison.comparison == MatchComparison.sameOrder
        ? Side.white
        : Side.black;
    return GameCardFrame.footerStrip(
      context,
      // The two clock columns never take more than the strip: on a narrow
      // card at a large text size each holds half of it, and the last move
      // between them fades. No clock is scaled down.
      child: _FooterClockRow(
        desiredClockWidth: desiredClockWidth,
        textDirection: Directionality.of(context),
        children: [
          clock(leftSide),
          lastMoveNotation,
          clock(leftSide.opposite, atEnd: true),
        ],
      ),
    );
  }
}

/// Lays out `[startClock, middleNotation, endClock]` in a single render pass
/// without a per-card [LayoutBuilder], clamping each clock column to half the
/// available strip width.
class _FooterClockRow extends MultiChildRenderObjectWidget {
  const _FooterClockRow({
    required this.desiredClockWidth,
    required this.textDirection,
    required super.children,
  });

  final double desiredClockWidth;
  final TextDirection textDirection;

  @override
  _RenderFooterClockRow createRenderObject(BuildContext context) =>
      _RenderFooterClockRow(desiredClockWidth, textDirection);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFooterClockRow renderObject,
  ) {
    renderObject
      ..desiredClockWidth = desiredClockWidth
      ..textDirection = textDirection;
  }
}

class _FooterClockParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderFooterClockRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FooterClockParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FooterClockParentData> {
  _RenderFooterClockRow(this._desiredClockWidth, this._textDirection);

  double _desiredClockWidth;
  set desiredClockWidth(double value) {
    if (_desiredClockWidth == value) return;
    _desiredClockWidth = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FooterClockParentData) {
      child.parentData = _FooterClockParentData();
    }
  }

  @override
  void performLayout() {
    final maxWidth = constraints.maxWidth;
    final height = constraints.hasBoundedHeight
        ? constraints.maxHeight
        : constraints.minHeight;
    final clockWidth = math.min(_desiredClockWidth, maxWidth / 2);
    final middleWidth = math.max(0.0, maxWidth - clockWidth * 2);

    final first = firstChild;
    final middle = first == null ? null : childAfter(first);
    final last = middle == null ? null : childAfter(middle);

    final clockConstraints = BoxConstraints.tightFor(
      width: clockWidth,
      height: height,
    );
    final middleConstraints = BoxConstraints.tightFor(
      width: middleWidth,
      height: height,
    );

    final rtl = _textDirection == TextDirection.rtl;
    if (first != null) {
      first.layout(clockConstraints);
      (first.parentData! as _FooterClockParentData).offset = Offset(
        rtl ? clockWidth + middleWidth : 0,
        0,
      );
    }
    if (middle != null) {
      middle.layout(middleConstraints);
      (middle.parentData! as _FooterClockParentData).offset = Offset(
        clockWidth,
        0,
      );
    }
    if (last != null) {
      last.layout(clockConstraints);
      (last.parentData! as _FooterClockParentData).offset = Offset(
        rtl ? 0 : clockWidth + middleWidth,
        0,
      );
    }

    size = constraints.constrain(Size(maxWidth, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// What a finished game's strip leads with.
enum FinishedFooterLeads { event, opening }

/// Ids the app gives games that belong to no event; never printed as one.
const _placeholderEvents = {
  '?',
  'unknown',
  'import_preview',
  'board_editor',
  'opening_explorer',
  'library',
};

/// Which facts a finished game's strip names. A list that already says one of
/// them over the row (Likes names the event, Reports head each day) turns that
/// one off instead of saying it twice.
@immutable
class FinishedFooterStyle {
  const FinishedFooterStyle({
    this.leads = FinishedFooterLeads.event,
    this.showEco = true,
    this.showDate = true,
    this.hideWhenMissing = false,
  });

  final FinishedFooterLeads leads;
  final bool showEco;
  final bool showDate;
  final bool hideWhenMissing;

  /// Everything the row knows: event, opening code, date.
  static const event = FinishedFooterStyle();

  /// The event is already over the row: the opening, and when it was played.
  static const opening = FinishedFooterStyle(
    leads: FinishedFooterLeads.opening,
    showEco: false,
  );

  /// The day heads the group: the event and its code.
  static const eventOnly = FinishedFooterStyle(showDate: false);

  /// Repertoire's list is already grouped by date. Never fall back to final
  /// clocks or move notation if the opening metadata happens to be absent.
  static const repertoire = FinishedFooterStyle(
    leads: FinishedFooterLeads.opening,
    showDate: false,
    hideWhenMissing: true,
  );
}

/// The footer line of a finished game: its time-control mark, where it was
/// played, the opening code and the date — the same line the library rows
/// carry. A stored game's last move alone says nothing about the game, so it
/// is only the fallback when none of this is known.
class FinishedGameFooter extends StatelessWidget {
  const FinishedGameFooter({
    super.key,
    required this.title,
    required this.eco,
    required this.date,
    this.timeControl,
    this.eventName,
  });

  /// The line's one elastic text: the event, or the opening when the event is
  /// already named above the row.
  final String title;
  final String eco;
  final String date;
  final String? timeControl;

  /// The event, for the time-control mark's keyword fallback.
  final String? eventName;

  static bool _known(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return false;
    final lower = text.toLowerCase();
    return lower != '?' && lower != 'unknown';
  }

  static String _formatDate(DateTime? date) {
    if (date == null) return '';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  /// The tournament as a reader can take it: a broadcast slug is spelled out
  /// ("3-0-thursday-december-03-2026-second" becomes "3+0 Thursday December 03
  /// 2026 Second"), a pairing label or an opaque id names nothing and is
  /// dropped rather than printed.
  static String? _eventName(GamesTourModel game) {
    String? name(String? raw, {required bool isId}) {
      final text = raw?.trim() ?? '';
      if (text.isEmpty) return null;
      if (_placeholderEvents.contains(text.toLowerCase())) return null;
      if (looksLikeRoundPairingEvent(text)) return null;
      // A tour id is opaque whenever it looks like one (Lichess ids are 8
      // mixed-case characters). A slug is only dropped when it is clearly an
      // id, so a short name such as "WCC2026" is still printed.
      final opaqueId =
          looksLikeOpaqueLibraryEventId(text) &&
          (isId || (text.length >= 12 && !text.contains(RegExp(r'[-\s]'))));
      if (opaqueId) return null;
      // A broadcast slug that opens with two short numbers starts with its
      // time control ("3-0-thursday-..." is 3+0). Only a leading pair of a
      // spaceless slug: "12-13 March" or "U8-10" are not time controls.
      final prepared = text.contains(' ')
          ? text
          : text.replaceFirstMapped(
              RegExp(r'^(\d{1,2})-(\d{1,2})-'),
              (m) => '${m[1]}+${m[2]}-',
            );
      return humanizeLibrarySlug(prepared);
    }

    return name(game.tourSlug, isId: false) ?? name(game.tourId, isId: true);
  }

  /// Null when the game carries nothing worth a footer line.
  static FinishedGameFooter? maybe(
    GamesTourModel game, {
    FinishedFooterStyle style = FinishedFooterStyle.event,
  }) {
    final event = _eventName(game) ?? '';
    final opening = _known(game.openingName) ? game.openingName!.trim() : '';
    final eco = _known(game.eco) ? game.eco!.trim() : '';
    final title = style.leads == FinishedFooterLeads.opening
        ? (opening.isNotEmpty || style.hideWhenMissing ? opening : event)
        : (event.isNotEmpty ? event : opening);
    final code = style.showEco ? eco : '';
    final date = style.showDate
        ? _formatDate(game.lastMoveTime ?? game.gameDay)
        : '';
    if (title.isEmpty && code.isEmpty && date.isEmpty) return null;
    return FinishedGameFooter(
      title: title,
      eco: code,
      date: date,
      timeControl: game.timeControl,
      eventName: event,
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.textXsRegular.copyWith(
      color: context.colors.textPrimary,
    );
    return Row(
      children: [
        TimeControlGlyph(
          TimeControlGlyph.assetForGame(
            timeControl: timeControl,
            eventName: eventName ?? title,
          ),
          size: 14.sp,
        ),
        SizedBox(width: 4.w),
        Expanded(
          child: Text(
            title,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (eco.isNotEmpty) ...[
          SizedBox(width: 8.w),
          Text(eco, style: style, maxLines: 1),
        ],
        if (date.isNotEmpty) ...[
          SizedBox(width: 8.w),
          Text(date, style: style, maxLines: 1),
        ],
      ],
    );
  }
}

class _GamesRound extends ConsumerWidget {
  const _GamesRound({
    required this.player,
    required this.rating,
    this.tourId,
    this.pieceColor,
    this.won,
    this.atEnd = false,
    this.form,
  });

  /// Why the player wears a flame or a shield after the rating, if they do.
  final PlayerForm? form;

  /// The right-hand player, set against the card's right edge.
  final bool atEnd;

  /// Whether this side won; null while undecided, drawn or hidden.
  final bool? won;

  final PlayerCard player;

  /// Shown beside the title; 0 shows none.
  final int rating;

  /// The game's tour, where a pair side's members are named.
  final String? tourId;

  /// The colour this player has in this game, drawn as a small square before
  /// the name. Null (every list but match play) draws nothing.
  final Side? pieceColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final federationForFlag = player.countryCode.trim().isNotEmpty
        ? player.countryCode
        : player.federation;

    final nameColor = GameCardFrame.ink(context);
    final ratingColor = GameCardFrame.detailInk(context);
    final pair = watchConsultationPair(ref, player, tourId);
    if (pair != null) {
      return _PairRound(
        pair: pair,
        rating: rating,
        nameColor: nameColor,
        metaColor: ratingColor,
        pieceColor: pieceColor,
        won: won,
        atEnd: atEnd,
      );
    }
    final name = Text(
      ref
          .read(stringUtilsProvider)
          .getTrimmedString(
            player.name,
            textScale: MediaQuery.textScalerOf(context).scale(13) / 13,
          ),
      maxLines: 1,
      softWrap: false,
      // Fixed size; a name still too wide fades at its end, never "…".
      overflow: TextOverflow.fade,
      style: AppTypography.textXsMedium.copyWith(
        fontSize: 13.f,
        letterSpacing: 0,
        color: won == false ? GameCardFrame.beatenInk(context) : nameColor,
        fontWeight: won == true ? FontWeight.w700 : null,
      ),
    );
    final meta = Text(
      [
        if (player.title.trim().isNotEmpty) player.title.trim(),
        if (rating > 0) '$rating',
      ].join(' '),
      style: AppTypography.textXsMedium.copyWith(color: ratingColor),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
    );
    final form = this.form;
    final color = pieceColor;
    return Column(
      crossAxisAlignment: atEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (color == null)
          name
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PieceColorMark(side: color, edgeColor: nameColor),
              SizedBox(width: 4.w),
              Flexible(child: name),
            ],
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            BackfilledFederationFlag(
              federation: federationForFlag,
              fideId: player.fideId,
              height: 12.h,
              width: 16.w,
              borderRadius: BorderRadius.circular(2.br),
            ),
            SizedBox(width: 4.w),
            Flexible(
              child: switch (form) {
                null => meta,
                // The rating takes the tap too: the marks alone are small.
                final form => PlayerFormMarks(
                  form: form,
                  size: 13.ic,
                  // This strip is light in both themes.
                  onLight: true,
                  leading: meta,
                ),
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// A pair side (`tours.info.consultationPairs`) in the list card's two
/// lines: one member per line, each with its own flag and title in the
/// styles the single-player lines use, short names so both fit. A pair of
/// three or more keeps the first member alone on the first line. The side's
/// own rating, when it has one, closes the last line.
class _PairRound extends StatelessWidget {
  const _PairRound({
    required this.pair,
    required this.rating,
    required this.nameColor,
    required this.metaColor,
    this.pieceColor,
    this.won,
    this.atEnd = false,
  });

  final ConsultationPair pair;
  final int rating;
  final Color nameColor;
  final Color metaColor;
  final Side? pieceColor;

  /// Drawn as [_GamesRound] draws one player's.
  final bool? won;
  final bool atEnd;

  Widget _line(
    BuildContext context,
    List<ConsultationPairMember> members, {
    String trailing = '',
  }) {
    final nameStyle = AppTypography.textXsMedium.copyWith(
      color: won == false ? GameCardFrame.beatenInk(context) : nameColor,
      fontWeight: won == true ? FontWeight.w700 : null,
    );
    final metaStyle = AppTypography.textXsMedium.copyWith(color: metaColor);
    return ConsultationPairLine(
      pair: ConsultationPair(side: pair.side, members: members),
      titleStyle: metaStyle,
      nameStyle: nameStyle,
      separatorStyle: metaStyle,
      flagWidth: 16.w,
      flagHeight: 12.h,
      flagGap: 4.w,
      flagRadius: BorderRadius.circular(2.br),
      trailing: trailing,
      trailingStyle: metaStyle,
      // The single-player lines are [Text]s: same ambient style and scale.
      inheritDefaultStyle: true,
      textScaler: MediaQuery.textScalerOf(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final first = _line(context, [pair.members.first]);
    final color = pieceColor;
    return Semantics(
      label: [pair.fullLabel, if (rating > 0) '$rating'].join(' '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: atEnd
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (color == null)
            first
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PieceColorMark(side: color, edgeColor: nameColor),
                SizedBox(width: 4.w),
                Flexible(child: first),
              ],
            ),
          _line(
            context,
            pair.members.sublist(1),
            trailing: rating > 0 ? ' $rating' : '',
          ),
        ],
      ),
    );
  }
}

/// A player's colour in one game: a small solid White or Black square. Data,
/// not ornament: in match play a player's side of the card stays fixed, so
/// this is where the colour is read.
class PieceColorMark extends StatelessWidget {
  const PieceColorMark({
    required this.side,
    required this.edgeColor,
    super.key,
  });

  final Side side;

  /// Edges the square (the name's ink), so White holds on a light strip and
  /// Black on a dark one.
  final Color edgeColor;

  @override
  Widget build(BuildContext context) {
    final isWhite = side == Side.white;
    return Semantics(
      label: isWhite ? 'White' : 'Black',
      child: Container(
        width: 9.sp,
        height: 9.sp,
        decoration: BoxDecoration(
          color: isWhite ? Colors.white : Colors.black,
          borderRadius: BorderRadius.circular(2.sp),
          border: Border.all(color: edgeColor.withValues(alpha: 0.55)),
        ),
      ),
    );
  }
}

class StatusText extends StatelessWidget {
  const StatusText({required this.status, this.color = kBlackColor, super.key});

  final String status;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      status,
      textAlign: TextAlign.center,
      style: AppTypography.textXsMedium.copyWith(
        color: color,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _TimerWidget extends StatelessWidget {
  const _TimerWidget({
    required this.turn,
    required this.time,
    required this.gamesTourModel,
    required this.isWhitePlayer,
    required this.atEnd,
  });

  /// The right-hand clock, under the right-hand name's edge.
  final bool atEnd;

  final bool turn;
  final String time;
  final GamesTourModel gamesTourModel;
  final bool isWhitePlayer;

  @override
  Widget build(BuildContext context) {
    final effectiveStatus = gamesTourModel.effectiveGameStatus;
    final isGameFinished = effectiveStatus.isFinished;

    final isClockRunning =
        gamesTourModel.source == GameSource.supabase &&
        !isGameFinished &&
        gamesTourModel.gameStatus.isOngoing &&
        gamesTourModel.lastMoveTime != null &&
        gamesTourModel.activePlayer != null &&
        ((isWhitePlayer && gamesTourModel.activePlayer == Side.white) ||
            (!isWhitePlayer && gamesTourModel.activePlayer == Side.black));
    final shouldHighlightClock = turn && isClockRunning;

    final clockCentiseconds = isWhitePlayer
        ? gamesTourModel.whiteClockCentiseconds
        : gamesTourModel.blackClockCentiseconds;

    final clockSeconds = isWhitePlayer
        ? gamesTourModel.whiteClockSeconds
        : gamesTourModel.blackClockSeconds;

    // No clock was published: the slot stays empty, never "--:--".
    if (clockSeconds == null && clockCentiseconds == 0) {
      return const SizedBox.shrink();
    }

    // The digits stand on their name's edge; the frame of a running clock
    // hangs just outside it.
    return Transform.translate(
      offset: Offset(atEnd ? 6.w : -6.w, 0),
      child: Align(
        alignment: atEnd ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
          decoration: BoxDecoration(
            color: shouldHighlightClock
                ? kPrimaryColor.withValues(alpha: 0.1)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(4.br),
            border: shouldHighlightClock
                ? Border.all(
                    color: context.colors.accentText.withValues(alpha: 0.4),
                    width: 0.7,
                  )
                : null,
          ),
          // Full size always: the column is sized for the widest clock
          // (_gameCardClockColumnWidth), so nothing shrinks to fit. Only when
          // half the strip is narrower than that (a narrow card at a large
          // text size) can a clock run out of room; it is then cut on one
          // line. Never a fade: the pill is a hair lower than the line, and
          // that darkened the foot of every digit.
          child: DefaultTextStyle.merge(
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            child: AtomicCountdownText(
              clockSeconds:
                  clockSeconds, // Primary source: time in seconds from last_clock fields
              clockCentiseconds:
                  clockCentiseconds, // Fallback source: raw database clock
              lastMoveTime: gamesTourModel.lastMoveTime,
              isActive:
                  isClockRunning, // Clock frozen if game is effectively finished
              style: AppTypography.textXsMedium.copyWith(
                color: isGameFinished
                    ? context.colors.textPrimary
                    : (shouldHighlightClock
                          ? context.colors.accentText
                          : context.colors.textPrimaryMuted),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LastMoveNotation extends StatelessWidget {
  const _LastMoveNotation({
    required this.lastMove,
    required this.fen,
    this.isPinned = false,
  });

  final bool isPinned;
  final String? lastMove;
  final String? fen;

  @override
  Widget build(BuildContext context) {
    final displayText = formatGameCardLastMoveNotation(
      lastMove: lastMove,
      fen: fen,
    );

    final move = displayText == null || displayText.isEmpty
        ? null
        : Text(
            displayText,
            style: AppTypography.textXsMedium.copyWith(
              color: context.colors.textPrimary,
            ),
            textAlign: TextAlign.center,
            softWrap: false,
            overflow: TextOverflow.fade,
            maxLines: 1,
          );
    if (!isPinned) {
      return move == null ? const SizedBox.shrink() : Center(child: move);
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const PinMark(),
        if (move != null) ...[SizedBox(width: 5.w), Flexible(child: move)],
      ],
    );
  }
}

final RegExp _uciMovePattern = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');

/// Extracts move number and side from FEN.
/// Returns (moveNumber, wasWhiteMove) or null if parsing fails.
(int, bool)? _moveInfoFromFen(String? fen) {
  if (fen == null || fen.isEmpty) return null;

  try {
    final parts = fen.split(' ');
    if (parts.length < 6) return null;

    final sideToMove = parts[1]; // 'w' or 'b'
    final fullmoveNumber = int.tryParse(parts[5]);

    if (fullmoveNumber == null) return null;

    if (sideToMove == 'b') {
      return (fullmoveNumber, true); // White just moved
    } else {
      return (fullmoveNumber - 1, false); // Black just moved
    }
  } catch (e) {
    return null;
  }
}

/// Converts UCI move (like "b8e8") to SAN notation (like "Re8", "Nf3", etc.).
String? _convertUciToSan(String? lastMove, String? fen) {
  final uci = lastMove?.trim().toLowerCase();
  if (uci == null || uci.isEmpty) {
    return null;
  }

  if (!_uciMovePattern.hasMatch(uci)) return null;

  if (uci.length < 4) return null;

  final fromSquare = uci.substring(0, 2);
  final toSquare = uci.substring(2, 4);
  final promotion = uci.length == 5 ? uci[4] : null;
  final castlingSan = _castlingSan(fromSquare, toSquare);

  if (fen == null || fen.isEmpty) return castlingSan ?? toSquare;

  try {
    final currentSetup = Setup.parseFen(fen);
    final currentPosition = Chess.fromSetup(currentSetup);

    if (castlingSan != null) {
      return _withCheckSuffix(castlingSan, currentPosition);
    }

    final move = Move.parse(uci);
    if (move == null) {
      return toSquare;
    }

    final destSquare = move.to;
    final piece = currentPosition.board.pieceAt(destSquare);

    if (piece == null) {
      return toSquare;
    }

    final pieceSymbol = _pieceSymbol(piece.role);
    final moveStr = StringBuffer();

    if (piece.role != Role.pawn) {
      moveStr.write(pieceSymbol);
    }

    if (piece.role == Role.pawn && fromSquare[0] != toSquare[0]) {
      moveStr.write(fromSquare[0]);
      moveStr.write('x');
    }

    moveStr.write(toSquare);

    if (promotion != null) {
      moveStr.write('=');
      moveStr.write(promotion.toUpperCase());
    }

    if (currentPosition.isCheckmate) {
      moveStr.write('#');
    } else if (currentPosition.isCheck) {
      moveStr.write('+');
    }

    return moveStr.toString();
  } catch (e) {
    return castlingSan ?? toSquare;
  }
}

String? _castlingSan(String fromSquare, String toSquare) {
  final rank = switch (fromSquare) {
    'e1' => '1',
    'e8' => '8',
    _ => null,
  };
  if (rank == null) return null;

  if (toSquare == 'g$rank' || toSquare == 'h$rank') return 'O-O';
  if (toSquare == 'c$rank' || toSquare == 'a$rank') return 'O-O-O';
  return null;
}

String _withCheckSuffix(String san, Position position) {
  if (position.isCheckmate) return '$san#';
  if (position.isCheck) return '$san+';
  return san;
}

String _pieceSymbol(Role role) {
  switch (role) {
    case Role.king:
      return 'K';
    case Role.queen:
      return 'Q';
    case Role.rook:
      return 'R';
    case Role.bishop:
      return 'B';
    case Role.knight:
      return 'N';
    case Role.pawn:
      return '';
  }
}

String _formatMoveWithNumber(String move, String? fen) {
  final moveInfo = _moveInfoFromFen(fen);
  if (moveInfo == null) return move;

  final (moveNumber, wasWhiteMove) = moveInfo;
  if (moveNumber <= 0) return move;

  if (wasWhiteMove) {
    return '$moveNumber.$move';
  } else {
    return '$moveNumber...$move';
  }
}

// Bounded memo cache. The displayed notation is a PURE function of
// (lastMove, fen), so we cache it to keep the expensive FEN parse
// (Setup.parseFen + Chess.fromSetup) off the scroll path.
final Map<String, String?> _lastMoveNotationCache = <String, String?>{};
const int _lastMoveNotationCacheCap = 4096;

String? formatGameCardLastMoveNotation({
  required String? lastMove,
  required String? fen,
}) {
  final cacheKey = '${lastMove ?? ''}|${fen ?? ''}';
  final cached = _lastMoveNotationCache[cacheKey];
  if (cached != null || _lastMoveNotationCache.containsKey(cacheKey)) {
    return cached;
  }

  final moveNotation = _convertUciToSan(lastMove, fen) ?? lastMove;
  final String? result = (moveNotation == null || moveNotation.isEmpty)
      ? null
      : _formatMoveWithNumber(moveNotation, fen);

  // Cheap FIFO eviction keeps the cache bounded across long live sessions.
  if (_lastMoveNotationCache.length >= _lastMoveNotationCacheCap) {
    _lastMoveNotationCache.remove(_lastMoveNotationCache.keys.first);
  }
  _lastMoveNotationCache[cacheKey] = result;
  return result;
}

String _displayTextSupporter(MatchWithComparison game) {
  final effectiveStatus = game.game.effectiveGameStatus;

  if (game.comparison == MatchComparison.sameOrder) {
    switch (effectiveStatus) {
      case GameStatus.whiteWins:
        return '1–0';
      case GameStatus.blackWins:
        return '0–1';
      case GameStatus.draw:
        return '½–½';
      case GameStatus.ongoing:
        return '*';
      case GameStatus.unknown:
        return '';
    }
  } else {
    switch (effectiveStatus) {
      case GameStatus.whiteWins:
        return '0–1';
      case GameStatus.blackWins:
        return '1–0';
      case GameStatus.draw:
        return '½–½';
      case GameStatus.ongoing:
        return '*';
      case GameStatus.unknown:
        return '';
    }
  }
}

/// Motor-powered popup wrapper for smooth spring animations

final Map<double, double> _clockColumnWidths = <double, double>{};
const int _clockColumnWidthsCap = 16;
bool _clockColumnWidthsWatchFonts = false;

/// Width of both clock columns on a game card: the widest clock it can show
/// ("h:mm:ss" in the widest digit) at the reader's text size, plus the box's
/// padding and border, and never under the original 60.w. Both columns share
/// it, so the last move stays centred and no clock is scaled down or clipped.
/// [_BottomSection] caps it at half the strip, so the two always fit; only a
/// clock wider than that half (a narrow card at a large text size) fades.
double _gameCardClockColumnWidth(BuildContext context) {
  final style = AppTypography.textXsMedium;
  final scaler = MediaQuery.textScalerOf(context);
  final fontSize = scaler.scale(style.fontSize ?? 12);
  if (!_clockColumnWidthsWatchFonts) {
    // A font that finishes loading changes the measured width.
    _clockColumnWidthsWatchFonts = true;
    PaintingBinding.instance.systemFonts.addListener(_clockColumnWidths.clear);
  }
  var textWidth = _clockColumnWidths[fontSize];
  if (textWidth == null) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      maxLines: 1,
      textScaler: scaler,
    );
    var widest = 0.0;
    for (var digit = 0; digit <= 9; digit++) {
      painter.text = TextSpan(
        text: '$digit:$digit$digit:$digit$digit',
        style: style,
      );
      painter.layout();
      if (painter.width > widest) widest = painter.width;
    }
    painter.dispose();
    if (_clockColumnWidths.length >= _clockColumnWidthsCap) {
      _clockColumnWidths.remove(_clockColumnWidths.keys.first);
    }
    _clockColumnWidths[fontSize] = textWidth = widest;
  }
  // _TimerWidget pads 6.w a side and may draw a 0.7 border.
  return math.max(60.w, textWidth.ceilToDouble() + 12.w + 2);
}
