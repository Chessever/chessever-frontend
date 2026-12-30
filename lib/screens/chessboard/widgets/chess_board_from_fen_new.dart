import 'dart:async';
import 'dart:math' as math;
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/chessboard/provider/live_round_rows.dart';
import 'package:chessever2/screens/chessboard/utils/game_share_utils.dart';
import 'package:chessever2/screens/chessboard/utils/gamebase_preview_game.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new_worker.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_links.dart';
import 'package:chessever2/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/player_first_row_detail_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/share_game_card_overlay.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart'
    show withLiveRoundRow;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/device_graphics_tier.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/pgn_clock_utils.dart';
import 'package:chessever2/utils/pgn_export_utils.dart' show movesOnlyPgn;
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/string_utils.dart';
import 'package:chessever2/widgets/board_like_heart.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const String _kStartFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// Parsed positions by FEN string. A card re-parses its FEN on every build
/// and lists rebuild their cards often; the parse result never changes for a
/// given string (`Setup` is immutable), so it is kept. `null` records a FEN
/// that does not parse.
final Map<String, Setup?> _parsedFens = <String, Setup?>{};

Setup? _tryParseFen(String fen) {
  if (fen.trim().isEmpty) return null;
  if (_parsedFens.containsKey(fen)) return _parsedFens[fen];
  Setup? setup;
  try {
    setup = Setup.parseFen(fen);
  } catch (_) {
    setup = null;
  }
  if (_parsedFens.length >= 1024) _parsedFens.clear();
  return _parsedFens[fen] = setup;
}

String _resolveFen(String? fen) {
  final rawFen = (fen ?? '').trim();
  return _tryParseFen(rawFen) != null ? rawFen : _kStartFen;
}

String? _finalFenFromPgn(String? pgn) {
  return resolveFinalPositionFromPgn(pgn)?.fen;
}

String? _finalFenFromPgnWorker(String pgn) {
  return resolveFinalPositionFromPgn(pgn)?.fen;
}

final _gamebaseFinalFenProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, gameId) async {
      final normalizedGameId = gameId.trim();
      if (normalizedGameId.isEmpty) return null;

      final repo = ref.read(gamebaseRepositoryProvider);
      final gameWithPgn = await repo.getGameWithPgn(normalizedGameId);
      if (gameWithPgn == null) return null;

      final pgn =
          (gameWithPgn.pgn?.trim().isNotEmpty ?? false)
              ? gameWithPgn.pgn!.trim()
              : buildPgnFromGamebaseData(gameWithPgn.data);
      if (pgn == null || pgn.isEmpty) return null;
      final resolvedFen = kIsWeb
          ? _finalFenFromPgn(pgn)
          : await compute(_finalFenFromPgnWorker, pgn);
      if (resolvedFen == null) return null;
      return _tryParseFen(resolvedFen) != null ? resolvedFen : null;
    });

bool _shouldShowEvalBar(WidgetRef ref) {
  final settings = ref.watch(engineSettingsProviderNew).valueOrNull;
  return settings?.shouldShowEngineGaugeInGrid ?? true;
}

bool _hideFinishedSpoilers(WidgetRef ref, GamesTourModel game) {
  if (!game.gameStatus.isFinished) return false;
  // "No spoilers" is an event-level toggle keyed by broadcast tour id, so it
  // only means anything for live broadcast games. Archive sources (gamebase,
  // TWIC, saved analyses) carry an event *name* in tourId, which can never
  // match a stored key — the lookup only bought a sqlite read per distinct
  // event plus a frame where the card hid content it was always going to show.
  if (game.source != GameSource.supabase) return false;
  final spoilerState = ref.watch(eventNoSpoilersProvider(game.tourId));
  return spoilerState.isLoading || spoilerState.enabled;
}

bool _hideEventEvaluation(WidgetRef ref, GamesTourModel game) {
  if (game.source != GameSource.supabase) return false;
  final spoilerState = ref.watch(eventNoSpoilersProvider(game.tourId));
  return shouldHideEventEvaluation(
    isBroadcastGame: true,
    spoilerState: spoilerState,
  );
}

/// Whether board/grid game cards should reserve the side eval bar and mount
/// [EvaluationBarWidgetForGames] on the first frame.
///
/// Finished games (Miniatures / gamebase archive) often arrive without
/// `lastMove`/`fen` until hydration. Gating the bar on [GamesTourModel.hasStarted]
/// inserts it later and reflows board width. Reserve geometry up front when the
/// gauge is allowed; eval text/fill may still resolve asynchronously.
/// Ongoing games still require a started position so upcoming boards stay bar-free.
bool _shouldShowEvalBarForGame(WidgetRef ref, GamesTourModel game) {
  if (!_shouldShowEvalBar(ref)) return false;
  if (_hideEventEvaluation(ref, game)) return false;
  if (game.gameStatus.isFinished) return true;
  return game.hasStarted;
}

/// The engine gauge's lane beside a card's board: 10 on a grid card, 20 on
/// a full board card. Every card that sets a board beside the gauge (a game,
/// or a saved position through [PositionCardBoard]) reserves exactly this,
/// so their boards start and end on the same lines.
double gameCardGaugeLane(PlayerView view) =>
    view == PlayerView.gridView ? 10.w : 20.w;

/// A small board's corners; beside its gauge, which rounds its own side, only
/// the far ones.
Widget _softCorners(Widget board, {required bool besideGauge}) {
  final radius = Radius.circular(kSmallBoardRadius.br);
  return ClipRRect(
    borderRadius: besideGauge
        ? BorderRadius.horizontal(right: radius)
        : BorderRadius.all(radius),
    child: board,
  );
}

/// The full board card's inset in a list: its side margins and the gap
/// under it.
EdgeInsets get gameBoardCardPadding =>
    EdgeInsets.only(left: 24.sp, right: 24.sp, bottom: 8.sp);

/// A grid card's width on a phone: half the screen less the list's margin.
double gameGridCardPhoneWidth(BuildContext context) =>
    (MediaQuery.of(context).size.width / 2) - 24.sp;

/// A position set on a card the way a game card sets its board: the engine
/// gauge in the card's lane (while the viewer shows the gauge on cards) and
/// the board beside it, from the game cards' own widgets and geometry. For a
/// card that holds a position and no players (a saved opening), so it cannot
/// drift from the game cards it sits among.
///
/// [width] is the whole row, lane included. The gauge only reads what is
/// already known about the position (cache and server); it never starts the
/// engine.
class PositionCardBoard extends ConsumerWidget {
  const PositionCardBoard({
    super.key,
    required this.fen,
    required this.lastMove,
    required this.width,
    required this.view,
  });

  final String? fen;
  final Move? lastMove;
  final double width;

  /// Grid card or full board card: picks the lane.
  final PlayerView view;

  /// The lane the gauge takes on a [view] card, or 0 with the gauge off.
  static double laneOf(WidgetRef ref, PlayerView view) =>
      _shouldShowEvalBar(ref) ? gameCardGaugeLane(view) : 0.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lane = laneOf(ref, view);
    final boardSize = width - lane;
    final plain = GameCardChessboard(
      fen: fen,
      lastMove: lastMove,
      boardSize: boardSize,
      orientation: Side.white,
      showCoordinates: false,
    );
    final board = view == PlayerView.gridView
        ? _softCorners(plain, besideGauge: lane != 0)
        : plain;
    if (lane == 0) return board;
    return Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.rtl,
      children: [
        board,
        EvaluationBarWidgetForGames(
          width: lane,
          height: boardSize,
          fen: fen ?? '',
          playerView: view,
          allowStockfishFallback: false,
          numberHangs: true,
        ),
      ],
    );
  }
}

/// Resolved FEN provider that caches the resolution logic for a game model
@immutable
class _ResolvedFenKey {
  _ResolvedFenKey({
    required this.gameId,
    required this.fen,
    required this.pgn,
    required this.lastMove,
    required this.allowGamebaseFallback,
  }) : pgnHash = pgn?.hashCode ?? 0,
       pgnLength = pgn?.length ?? 0;

  factory _ResolvedFenKey.fromGame(GamesTourModel game) {
    return _ResolvedFenKey(
      gameId: game.gameId,
      fen: game.fen,
      pgn: game.pgn,
      lastMove: game.lastMove,
      allowGamebaseFallback: isGamebasePreviewGame(game),
    );
  }

  final String gameId;
  final String? fen;
  final String? pgn;
  final int pgnHash;
  final int pgnLength;
  final String? lastMove;
  final bool allowGamebaseFallback;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is _ResolvedFenKey &&
            other.gameId == gameId &&
            other.fen == fen &&
            other.pgnHash == pgnHash &&
            other.pgnLength == pgnLength &&
            other.pgn == pgn &&
            other.lastMove == lastMove &&
            other.allowGamebaseFallback == allowGamebaseFallback;
  }

  @override
  int get hashCode {
    return Object.hash(
      gameId,
      fen,
      pgnHash,
      pgnLength,
      lastMove,
      allowGamebaseFallback,
    );
  }
}

final _resolvedFenProvider = Provider.autoDispose
    .family<String, _ResolvedFenKey>((ref, key) {
      // Delay disposal by 3 seconds to prevent thrashing during fast scrolling
      final link = ref.keepAlive();
      final timer = Timer(const Duration(seconds: 3), () {
        link.close();
      });
      ref.onDispose(() => timer.cancel());

      final freshestFen = resolveFreshestGameFen(
        fen: key.fen,
        pgn: key.pgn,
        lastMove: key.lastMove,
      );
      if (freshestFen != null) {
        return freshestFen;
      }

      // Gamebase async fallback
      if (key.allowGamebaseFallback && !pgnHasMoves(key.pgn)) {
        final remoteFen =
            ref.watch(_gamebaseFinalFenProvider(key.gameId)).valueOrNull;
        if (remoteFen != null) return remoteFen;
      }

      return _kStartFen;
    });

/// The PGN a grid/list game's share GIF animates: the first of three tiers
/// (the model's own PGN, then Supabase, then Gamebase for Gamebase games)
/// that parses to moves, or '' when none does.
///
/// Each tier is asked only when the ones before it gave nothing playable:
/// the first PGN that parses is the one used, so fetching the later tiers
/// when the model's PGN already plays was a network wait for nothing. The
/// repositories are read before the first await, so a card that leaves the
/// screen mid-way never reads a disposed ref.
Future<String> _resolveSharePgn(WidgetRef ref, GamesTourModel game) async {
  final games = ref.read(gameRepositoryProvider);
  final gamebase = ref.read(gamebaseRepositoryProvider);
  final tried = <String>{};

  // Parse-and-accept: the PGN counts when it yields at least one move.
  Future<String?> accept(String source, String? pgn) async {
    if (!pgnHasMoves(pgn)) return null;
    final candidate = pgn!.trim();
    // The same text is never parsed twice.
    if (!tried.add(candidate)) return null;
    try {
      final parseResult = await compute(parsePgnWorker, candidate);
      if (parseResult.moveSans.isNotEmpty) {
        debugPrint(
          'GIF share [${game.gameId}]: accepted PGN from $source '
          '(${parseResult.moveSans.length} moves)',
        );
        return candidate;
      }
      debugPrint(
        'GIF share [${game.gameId}]: $source PGN parsed but yielded 0 moves',
      );
    } catch (e) {
      debugPrint('GIF share [${game.gameId}]: $source PGN parse failed: $e');
    }
    return null;
  }

  // Tier 1: game.pgn (already available on the model)
  debugPrint(
    'GIF share [${game.gameId}]: Tier 1 game.pgn '
    '${game.pgn == null ? "null" : "(${game.pgn!.length} chars)"} '
    'hasMoves=${pgnHasMoves(game.pgn)}',
  );
  final local = await accept('game.pgn', game.pgn);
  if (local != null) return local;

  // Tier 2: Supabase getGamePgn
  try {
    final fetched = await games.getGamePgn(game.gameId);
    debugPrint(
      'GIF share [${game.gameId}]: Tier 2 Supabase '
      '${fetched == null ? "null" : "(${fetched.length} chars)"} '
      'hasMoves=${pgnHasMoves(fetched)}',
    );
    final remote = await accept('Supabase', fetched);
    if (remote != null) return remote;
  } catch (e) {
    debugPrint('GIF share [${game.gameId}]: Tier 2 failed: $e');
  }

  // Tier 3: Gamebase getGameWithPgn — only for Gamebase-sourced games
  // Non-Gamebase IDs (e.g. broadcast IDs like mrqvQ9VS) produce HTTP 400.
  if (!isGamebasePreviewGame(game)) {
    debugPrint('GIF share [${game.gameId}]: Tier 3 skipped (not gamebase)');
    return '';
  }
  debugPrint('GIF share [${game.gameId}]: Tier 3 Gamebase attempted');
  try {
    final gameWithPgn = await gamebase.getGameWithPgn(game.gameId);
    if (gameWithPgn != null) {
      final pgn = pgnHasMoves(gameWithPgn.pgn)
          ? gameWithPgn.pgn
          : buildPgnFromGamebaseData(gameWithPgn.data);
      final archived = await accept(
        pgnHasMoves(gameWithPgn.pgn) ? 'Gamebase.pgn' : 'Gamebase.data',
        pgn,
      );
      if (archived != null) return archived;
    }
  } catch (e) {
    debugPrint('GIF share [${game.gameId}]: Tier 3 failed: $e');
  }
  // On total failure the overlay still works; the GIF is unavailable and
  // the share falls back to the static image.
  debugPrint('GIF share [${game.gameId}]: NO MOVES RESOLVED');
  return '';
}

/// Shows the share overlay for a game from the grid/list view.
///
/// The overlay opens on the tap: everything it shows is on the model. The
/// PGN its GIF export needs ([_resolveSharePgn], which can go to the
/// network) resolves behind it, and the GIF waits for it if it is tapped
/// first.
///
/// [movesOnly] (copy level `moves`, contract section 10): the PGN the
/// overlay hands out is the moves-only one, whichever tier it came from.
Future<void> showGameShareOverlay(
  BuildContext context,
  WidgetRef ref,
  GamesTourModel game, {
  bool movesOnly = false,
}) async {
  final resolvedPgn = _resolveSharePgn(ref, game);
  final pendingPgn =
      movesOnly
          ? resolvedPgn.then((pgn) => pgn.isEmpty ? pgn : movesOnlyPgn(pgn))
          : resolvedPgn;

  // ---------------------------------------------------------------------------
  // Build board settings and open overlay
  // ---------------------------------------------------------------------------
  final boardSettingsAsync = ref.read(boardSettingsProviderNew);
  final boardSettingsNew =
      boardSettingsAsync.valueOrNull ?? const BoardSettingsNew();

  // Get the base color scheme from settings
  final baseColorScheme = boardSettingsNew.colorScheme;

  // Build board settings for the share overlay board
  // We use the theme colors but hide all highlights for clean screenshots
  // Disable animations for instant static frame capture in GIF generation
  final chessboardSettings = ChessboardSettings(
    enableCoordinates: false,
    animationDuration: Duration.zero, // Disable animations for screenshot/GIF
    colorScheme: ChessboardColorScheme(
      lightSquare: baseColorScheme.lightSquare,
      darkSquare: baseColorScheme.darkSquare,
      background: baseColorScheme.background,
      whiteCoordBackground: baseColorScheme.whiteCoordBackground,
      blackCoordBackground: baseColorScheme.blackCoordBackground,
      // Show last-move highlights in screenshots and GIF frames
      lastMove: baseColorScheme.lastMove,
      selected: HighlightDetails(
        solidColor: baseColorScheme.lightSquare.withValues(alpha: 0),
      ),
      validMoves: baseColorScheme.lightSquare.withValues(alpha: 0),
      validPremoves: baseColorScheme.lightSquare.withValues(alpha: 0),
    ),
    // Use piece set from settings
    pieceAssets: boardSettingsNew.pieceAssets,
    borderRadius: const BorderRadius.all(Radius.circular(0)),
    boxShadow: const [],
  );

  // Format tournament and round names. Archive rows keep a written event name
  // in `tourSlug`, so only real slugs get title-cased.
  final tournamentName =
      game.tourSlug?.trim().isNotEmpty == true
          ? StringUtils.titleFromSlugOrName(game.tourSlug!)
          : null;
  final roundInfo =
      game.roundSlug != null
          ? StringUtils.formatRoundLabel(game.roundSlug)
          : null;
  final shareUrl = buildGameShareUrl(game: game);

  final positionFen = _resolveFen(game.fen);
  final lastMove = _uciToMove(game.lastMove ?? '');

  // Games without real clocks store placeholders like "--:--" / "-:--:--".
  // Hide those on the share card instead of painting ugly dashes (mirrors the
  // guard in ChessBoardScreenNew's share path).
  final whiteClock =
      hasUsableClockDisplay(game.whiteTimeDisplay)
          ? game.whiteTimeDisplay
          : null;
  final blackClock =
      hasUsableClockDisplay(game.blackTimeDisplay)
          ? game.blackTimeDisplay
          : null;

  Navigator.of(context).push(
    PageRouteBuilder(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      pageBuilder:
          (context, animation, secondaryAnimation) => ShareGameCardOverlay(
            boardSettings: chessboardSettings,
            positionFen: positionFen,
            lastMove: lastMove,
            pgn: '',
            pendingPgn: pendingPgn,
            // The card shows the position on the model; the moves are only
            // the GIF's, and they come with [pendingPgn].
            moveSans: const [],
            whitePlayerName: game.whitePlayer.name,
            blackPlayerName: game.blackPlayer.name,
            whitePlayerCountry: game.whitePlayer.federation,
            blackPlayerCountry: game.blackPlayer.federation,
            whitePlayerElo: game.whitePlayer.rating.toString(),
            blackPlayerElo: game.blackPlayer.rating.toString(),
            whitePlayerTitle: game.whitePlayer.title,
            blackPlayerTitle: game.blackPlayer.title,
            whitePlayerFideId: game.whitePlayer.fideId,
            blackPlayerFideId: game.blackPlayer.fideId,
            whitePlayerClock: whiteClock,
            blackPlayerClock: blackClock,
            tournamentName: tournamentName,
            roundInfo: roundInfo,
            currentMoveIndex: -1,
            evaluation: null, // No evaluation available from grid view
            mate: 0,
            isFlipped: false,
            gameStatus: game.gameStatus,
            isAtGameEnd:
                game.gameStatus != GameStatus.ongoing &&
                game.gameStatus != GameStatus.unknown,
            onClose: () => Navigator.of(context).pop(),
            shareUrl: shareUrl,
            gameId: game.gameId,
          ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(opacity: animation, child: child);
      },
    ),
  );
}

class ChessBoardFromFENNew extends ConsumerWidget {
  final bool showMenuPreview;

  const ChessBoardFromFENNew({
    super.key,
    this.showMenuPreview = true,
    required this.gamesTourModel,
    required this.onChanged,
    required this.pinnedIds,
    required this.onPinToggle,
    this.fixedBottomSide,
    this.allowStockfishFallback = true,
    this.liveBatchKey,
    this.scoreCardViewSource,
    this.scoreCardGamesContext = const [],
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showPin = true,
    this.menuActions,
    this.liveRoundRow,
  });

  /// Replaces the long-press menu's rows for a host whose game is its own
  /// thing (a saved like). See [GameCard.menuActions].
  final List<LibraryMenuAction> Function(BuildContext context)? menuActions;

  final GamesTourModel gamesTourModel;

  /// Newer than [gamesTourModel] where the feed runs late; only drawn.
  final LiveRoundRow? liveRoundRow;
  final VoidCallback onChanged;
  final List<String> pinnedIds;
  final FutureOr<void> Function(GamesTourModel game) onPinToggle;
  final Side? fixedBottomSide;
  final bool allowStockfishFallback;
  final LiveGamesBatchKey? liveBatchKey;
  final ChessboardView? scoreCardViewSource;
  final List<GamesTourModel> scoreCardGamesContext;
  final PlayerProfileDataSource playerProfileDataSource;

  /// Whether the long-press menu offers Pin. Lists with no tour scope to pin
  /// into (Favorites, Countrymen, archive views) drop the item rather than
  /// offering a tap that does nothing.
  final bool showPin;

  bool get isPinned => pinnedIds.contains(gamesTourModel.gameId);

  /// Same menu the Library and Games-tab cards raise, so a long press reads
  /// identically wherever it happens. Replaces a bespoke selective-blur overlay
  /// that dimmed the whole screen around a cut-out of this board.
  ///
  /// [cardContext] is the board card's own box (inside the side padding), and
  /// [preview] rebuilds that card so it lifts in place above the menu.
  void _showContextMenu(
    BuildContext cardContext,
    WidgetRef ref, {
    WidgetBuilder? preview,
  }) {
    final spaceDraft = gameSpaceShortcutDraft(gamesTourModel);
    showLibraryContextMenu(
      context: cardContext,
      previewBuilder: preview,
      onPreviewTap: preview == null ? null : _openFromPreview,
      actions:
          menuActions?.call(cardContext) ??
          [
            if (showPin)
              LibraryMenuAction(
                icon: isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                label: isPinned ? 'Unpin' : 'Pin',
                onSelected: () => onPinToggle(gamesTourModel),
              ),
            // A collection game's PGN leaves only through its collection's
            // board, which knows the reader's copy rules (contract §8, §10).
            if (!gamesTourModel.isCollectionGame)
              LibraryMenuAction(
                icon: Icons.ios_share_rounded,
                label: 'Share',
                onSelected:
                    () =>
                        showGameShareOverlay(cardContext, ref, gamesTourModel),
              ),
            ...headToHeadMenuActions(cardContext, gamesTourModel),
            if (spaceDraft != null)
              spaceMenuAction(
                context: cardContext,
                ref: ref,
                draft: spaceDraft,
              ),
          ],
    );
  }

  void _openFromPreview() {
    HapticFeedbackService.cardTap();
    onChanged();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = withLiveRoundRow(gamesTourModel, liveRoundRow);
    final showEvalBar = _shouldShowEvalBarForGame(ref, shown);
    final sideBarWidth =
        showEvalBar ? gameCardGaugeLane(PlayerView.listView) : 0.w;

    return Padding(
      padding: gameBoardCardPadding,
      child: LayoutBuilder(
        builder: (cardContext, constraints) {
          // Get width AFTER padding is applied
          final availableWidth = constraints.maxWidth;
          // Board size is available width minus the evaluation bar
          final boardSize = availableWidth - sideBarWidth;

          Widget layout({
            required bool allowStockfish,
            bool animateEnding = true,
          }) => _ChessBoardLayout(
            gamesTourModel: gamesTourModel,
            shown: shown,
            liveRoundRow: liveRoundRow,
            lastMove: _uciToMove(shown.lastMove ?? ''),
            sideBarWidth: sideBarWidth,
            boardSize: boardSize,
            isPinned: isPinned,
            showEvalBar: showEvalBar,
            fixedBottomSide: fixedBottomSide,
            allowStockfishFallback: allowStockfish,
            animateEnding: animateEnding,
            liveBatchKey: liveBatchKey,
            scoreCardViewSource: scoreCardViewSource,
            scoreCardGamesContext: scoreCardGamesContext,
            playerProfileDataSource: playerProfileDataSource,
          );

          return GestureDetector(
            onTap: () {
              HapticFeedbackService.cardTap();
              onChanged();
            },
            onLongPress:
                () => _showContextMenu(
                  cardContext,
                  ref,
                  // The lifted copy is a static StaticChessboard + rows, never
                  // an engine client: the list card already owns the eval.
                  // Its game-end marks start at rest so it matches the card.
                  preview: showMenuPreview
                      ? (_) => layout(allowStockfish: false, animateEnding: false)
                      : null,
                ),
            child: layout(allowStockfish: allowStockfishFallback),
          );
        },
      ),
    );
  }
}

class GridChessBoardFromFENNew extends ConsumerWidget {
  const GridChessBoardFromFENNew({
    super.key,
    required this.gamesTourModel,
    required this.onChanged,
    required this.pinnedIds,
    required this.onPinToggle,
    this.fixedBottomSide,
    this.allowStockfishFallback = true,
    this.liveBatchKey,
    this.scoreCardViewSource,
    this.scoreCardGamesContext = const [],
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showPin = true,
    this.menuActions,
    this.liveRoundRow,
  });

  /// Replaces the long-press menu's rows for a host whose game is its own
  /// thing (a saved like). See [GameCard.menuActions].
  final List<LibraryMenuAction> Function(BuildContext context)? menuActions;

  final GamesTourModel gamesTourModel;

  /// Newer than [gamesTourModel] where the feed runs late; only drawn.
  final LiveRoundRow? liveRoundRow;
  final VoidCallback onChanged;
  final List<String> pinnedIds;
  final FutureOr<void> Function(GamesTourModel game) onPinToggle;
  final Side? fixedBottomSide;
  final bool allowStockfishFallback;
  final LiveGamesBatchKey? liveBatchKey;
  final ChessboardView? scoreCardViewSource;
  final List<GamesTourModel> scoreCardGamesContext;
  final PlayerProfileDataSource playerProfileDataSource;

  /// Whether the long-press menu offers Pin. Lists with no tour scope to pin
  /// into (Favorites, Countrymen, archive views) drop the item rather than
  /// offering a tap that does nothing.
  final bool showPin;

  bool get isPinned => pinnedIds.contains(gamesTourModel.gameId);

  /// The one shared long-press menu — see [ChessBoardFromFENNew._showContextMenu].
  void _showContextMenu(
    BuildContext cardContext,
    WidgetRef ref, {
    WidgetBuilder? preview,
  }) {
    final spaceDraft = gameSpaceShortcutDraft(gamesTourModel);
    showLibraryContextMenu(
      context: cardContext,
      previewBuilder: preview,
      onPreviewTap: preview == null ? null : _openFromPreview,
      actions:
          menuActions?.call(cardContext) ??
          [
            if (showPin)
              LibraryMenuAction(
                icon: isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                label: isPinned ? 'Unpin' : 'Pin',
                onSelected: () => onPinToggle(gamesTourModel),
              ),
            // A collection game's PGN leaves only through its collection's
            // board, which knows the reader's copy rules (contract §8, §10).
            if (!gamesTourModel.isCollectionGame)
              LibraryMenuAction(
                icon: Icons.ios_share_rounded,
                label: 'Share',
                onSelected:
                    () =>
                        showGameShareOverlay(cardContext, ref, gamesTourModel),
              ),
            ...headToHeadMenuActions(cardContext, gamesTourModel),
            if (spaceDraft != null)
              spaceMenuAction(
                context: cardContext,
                ref: ref,
                draft: spaceDraft,
              ),
          ],
    );
  }

  void _openFromPreview() {
    HapticFeedbackService.cardTap();
    onChanged();
  }

  /// Player row, board, player row: the grid card as laid out in the list,
  /// and the copy the long-press menu lifts (with the engine off).
  Widget _cardColumn({
    required GamesTourModel shown,
    required double boardSize,
    required double sideBarWidth,
    required bool showEvalBar,
    required Side topSide,
    required Side bottomSide,
    required bool allowStockfish,
    bool animateEnding = true,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _PlayerRow(
          gamesTourModel: gamesTourModel,
          shown: shown,
          liveRoundRow: liveRoundRow,
          isWhitePlayer: topSide == Side.white,
          isCurrentPlayer: shown.activePlayer == topSide,
          isPinned: isPinned,
          playerView: PlayerView.gridView,
          liveBatchKey: liveBatchKey,
          scoreCardViewSource: scoreCardViewSource,
          scoreCardGamesContext: scoreCardGamesContext,
          playerProfileDataSource: playerProfileDataSource,
        ),
        SizedBox(height: 4.h),
        _ChessBoardWithEvaluation(
          gamesTourModel: shown,
          lastMove: _uciToMove(shown.lastMove ?? ''),
          sideBarWidth: sideBarWidth,
          boardSize: boardSize,
          playerView: PlayerView.gridView,
          showEvalBar: showEvalBar,
          showCoordinates: false,
          orientation: bottomSide,
          allowStockfishFallback: allowStockfish,
          animateEnding: animateEnding,
        ),
        SizedBox(height: 4.h),
        _PlayerRow(
          gamesTourModel: gamesTourModel,
          shown: shown,
          liveRoundRow: liveRoundRow,
          isWhitePlayer: bottomSide == Side.white,
          isCurrentPlayer: shown.activePlayer == bottomSide,
          isPinned: false,
          playerView: PlayerView.gridView,
          liveBatchKey: liveBatchKey,
          scoreCardViewSource: scoreCardViewSource,
          scoreCardGamesContext: scoreCardGamesContext,
          playerProfileDataSource: playerProfileDataSource,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = withLiveRoundRow(gamesTourModel, liveRoundRow);
    final showEvalBar = _shouldShowEvalBarForGame(ref, shown);
    final sideBarWidth =
        showEvalBar ? gameCardGaugeLane(PlayerView.gridView) : 0.w;
    final bottomSide = fixedBottomSide ?? Side.white;
    final topSide = _oppositeSide(bottomSide);

    Widget card(
      BuildContext cardContext, {
      required double boardSize,
      double? width,
    }) {
      Widget column({required bool allowStockfish, bool animateEnding = true}) {
        final content = _cardColumn(
          shown: shown,
          boardSize: boardSize,
          sideBarWidth: sideBarWidth,
          showEvalBar: showEvalBar,
          topSide: topSide,
          bottomSide: bottomSide,
          allowStockfish: allowStockfish,
          animateEnding: animateEnding,
        );
        return width == null ? content : SizedBox(width: width, child: content);
      }

      return GestureDetector(
        onTap: () {
          HapticFeedbackService.cardTap();
          onChanged();
        },
        onLongPress:
            () => _showContextMenu(
              cardContext,
              ref,
              preview:
                  (_) => column(allowStockfish: false, animateEnding: false),
            ),
        child: column(allowStockfish: allowStockfishFallback),
      );
    }

    // On phone, use the original fixed calculation for 2-column grid
    // but never wider than the cell it is given: grids with their own gutters
    // (Prep Games on a folded iPhone Duo, landscape safe insets) are narrower
    // than half the window.
    if (ResponsiveHelper.isPhone) {
      return LayoutBuilder(
        builder: (cardContext, constraints) {
          final phoneWidth = gameGridCardPhoneWidth(cardContext);
          final width =
              constraints.hasBoundedWidth
                  ? math.min(phoneWidth, constraints.maxWidth)
                  : phoneWidth;
          return card(
            cardContext,
            boardSize: width - sideBarWidth,
            width: width,
          );
        },
      );
    }

    // On tablet, use LayoutBuilder to adapt to parent constraints
    return LayoutBuilder(
      builder: (cardContext, constraints) {
        final availableWidth = constraints.maxWidth;
        final boardSize = availableWidth - sideBarWidth;
        return card(cardContext, boardSize: boardSize);
      },
    );
  }
}

Move? _uciToMove(String uci) {
  if (uci.length != 4 && uci.length != 5) {
    return null;
  }
  try {
    final from = _square(uci.substring(0, 2));
    final to = _square(uci.substring(2, 4));
    final promo = uci.length == 5 ? Role.fromChar(uci[4]) : null;
    return NormalMove(from: from, to: to, promotion: promo);
  } catch (_) {
    return null;
  }
}

Square _square(String name) => Square.fromName(name);

Side _oppositeSide(Side side) => side == Side.white ? Side.black : Side.white;

({double left, double top}) _orientedSquareOffset(
  Square square,
  double squareSize,
  Side orientation,
) {
  final file = square.file;
  final rank = square.rank;
  if (orientation == Side.black) {
    return (left: (7 - file) * squareSize, top: rank * squareSize);
  }
  return (left: file * squareSize, top: (7 - rank) * squareSize);
}

class _ChessBoardLayout extends ConsumerWidget {
  const _ChessBoardLayout({
    required this.gamesTourModel,
    required this.shown,
    required this.liveRoundRow,
    required this.lastMove,
    required this.sideBarWidth,
    required this.boardSize,
    required this.isPinned,
    required this.showEvalBar,
    required this.fixedBottomSide,
    required this.allowStockfishFallback,
    this.animateEnding = true,
    required this.liveBatchKey,
    required this.scoreCardViewSource,
    required this.scoreCardGamesContext,
    required this.playerProfileDataSource,
  });

  final GamesTourModel gamesTourModel;

  /// [gamesTourModel] with [liveRoundRow].
  final GamesTourModel shown;
  final LiveRoundRow? liveRoundRow;
  final Move? lastMove;
  final double sideBarWidth;
  final double boardSize;
  final bool isPinned;
  final bool showEvalBar;
  final Side? fixedBottomSide;
  final bool allowStockfishFallback;

  /// See [GameCardChessboard.animateEnding].
  final bool animateEnding;
  final LiveGamesBatchKey? liveBatchKey;
  final ChessboardView? scoreCardViewSource;
  final List<GamesTourModel> scoreCardGamesContext;
  final PlayerProfileDataSource playerProfileDataSource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomSide = fixedBottomSide ?? Side.white;
    final topSide = _oppositeSide(bottomSide);

    return Column(
      children: [
        _PlayerRow(
          gamesTourModel: gamesTourModel,
          shown: shown,
          liveRoundRow: liveRoundRow,
          isWhitePlayer: topSide == Side.white,
          isCurrentPlayer: shown.activePlayer == topSide,
          isPinned: isPinned,
          playerView: PlayerView.listView,
          liveBatchKey: liveBatchKey,
          scoreCardViewSource: scoreCardViewSource,
          scoreCardGamesContext: scoreCardGamesContext,
          playerProfileDataSource: playerProfileDataSource,
        ),
        SizedBox(height: 4.h),
        _ChessBoardWithEvaluation(
          gamesTourModel: shown,
          lastMove: lastMove,
          sideBarWidth: sideBarWidth,
          boardSize: boardSize,
          playerView: PlayerView.listView,
          showEvalBar: showEvalBar,
          showCoordinates: false,
          orientation: bottomSide,
          allowStockfishFallback: allowStockfishFallback,
          animateEnding: animateEnding,
        ),
        SizedBox(height: 4.h),
        _PlayerRow(
          gamesTourModel: gamesTourModel,
          shown: shown,
          liveRoundRow: liveRoundRow,
          isWhitePlayer: bottomSide == Side.white,
          isCurrentPlayer: shown.activePlayer == bottomSide,
          isPinned: false,
          playerView: PlayerView.listView,
          liveBatchKey: liveBatchKey,
          scoreCardViewSource: scoreCardViewSource,
          scoreCardGamesContext: scoreCardGamesContext,
          playerProfileDataSource: playerProfileDataSource,
        ),
      ],
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.gamesTourModel,
    required this.shown,
    required this.liveRoundRow,
    required this.isWhitePlayer,
    required this.isCurrentPlayer,
    required this.isPinned,
    required this.playerView,
    this.liveBatchKey,
    this.scoreCardViewSource,
    this.scoreCardGamesContext = const [],
    required this.playerProfileDataSource,
  });

  /// The feed's game: the row stores what it is given as the base game.
  final GamesTourModel gamesTourModel;

  /// [gamesTourModel] with [liveRoundRow].
  final GamesTourModel shown;
  final LiveRoundRow? liveRoundRow;
  final bool isWhitePlayer;
  final bool isCurrentPlayer;
  final bool isPinned;
  final PlayerView playerView;
  final LiveGamesBatchKey? liveBatchKey;
  final ChessboardView? scoreCardViewSource;
  final List<GamesTourModel> scoreCardGamesContext;
  final PlayerProfileDataSource playerProfileDataSource;

  @override
  Widget build(BuildContext context) {
    return PlayerFirstRowDetailWidget(
      gamesTourModel: gamesTourModel,
      liveRoundRow: liveRoundRow,
      isWhitePlayer: isWhitePlayer,
      isCurrentPlayer: isCurrentPlayer,
      playerView: playerView,
      isPinned: isPinned,
      showClock: shown.hasStarted,
      liveBatchKey: liveBatchKey,
      scoreCardViewSource: scoreCardViewSource,
      scoreCardGamesContext: scoreCardGamesContext,
      playerProfileDataSource: playerProfileDataSource,
    );
  }
}

class _ChessBoardWithEvaluation extends ConsumerWidget {
  const _ChessBoardWithEvaluation({
    required this.gamesTourModel,
    required this.lastMove,
    required this.sideBarWidth,
    required this.boardSize,
    required this.playerView,
    required this.showEvalBar,
    required this.orientation,
    this.showCoordinates = true,
    this.allowStockfishFallback = true,
    this.animateEnding = true,
  });

  final GamesTourModel gamesTourModel;
  final Move? lastMove;
  final double sideBarWidth;
  final double boardSize;
  final PlayerView playerView;
  final bool showEvalBar;
  final Side orientation;
  final bool showCoordinates;
  final bool allowStockfishFallback;

  /// See [GameCardChessboard.animateEnding].
  final bool animateEnding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Get effective game status for ended games
    final hideFinishedSpoilers = _hideFinishedSpoilers(ref, gamesTourModel);
    final gameStatus =
        hideFinishedSpoilers ? GameStatus.ongoing : gamesTourModel.gameStatus;
    final resolvedFen = ref.watch(
      _resolvedFenProvider(_ResolvedFenKey.fromGame(gamesTourModel)),
    );

    final board = GameCardChessboard(
      fen: resolvedFen,
      lastMove: lastMove,
      boardSize: boardSize,
      showCoordinates: showCoordinates,
      gameStatus: gameStatus,
      orientation: orientation,
      animateEnding: animateEnding,
    );

    // A small board and its gauge are one picture with soft corners.
    Widget framed(Widget child) => playerView == PlayerView.gridView
        ? _softCorners(child, besideGauge: showEvalBar)
        : child;

    if (!showEvalBar) return framed(board);

    return Row(
      // The gauge paints after the board, which its number touches.
      textDirection: TextDirection.rtl,
      // Spare width stays on the right, so the board keeps its player rows' edge.
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        framed(board),
        EvaluationBarWidgetForGames(
          width: sideBarWidth,
          height: boardSize,
          fen: resolvedFen,
          playerView: playerView,
          numberHangs: true,
          isFlipped: orientation == Side.black,
          // The score the PGN records comes first (the analysis Worker writes
          // `[%eval]` on every move of the games it reports). A card whose
          // PGN is still on its way waits for it before starting the engine.
          allowStockfishFallback:
              allowStockfishFallback && !waitsForCardPgn(ref, gamesTourModel),
          recordedEval: recordedEvalAt(
            pgn: gamesTourModel.pgn,
            fen: resolvedFen,
          ),
        ),
      ],
    );
  }
}

/// Mini board used by grid game cards (and explorer inline cards): last-move
/// highlight, decisive red fallen-king square, draw dove markers.
class GameCardChessboard extends ConsumerWidget {
  const GameCardChessboard({
    super.key,
    required this.fen,
    required this.lastMove,
    required this.boardSize,
    required this.orientation,
    this.showCoordinates = true,
    this.gameStatus,
    this.animateEnding = true,
    this.grounded = true,
    this.shapes = const {},
  });

  final String? fen;
  final Move? lastMove;
  final double boardSize;
  final Side orientation;
  final bool showCoordinates;
  final GameStatus? gameStatus;

  /// Arrows and marked squares drawn over the pieces, with the board's own
  /// shape painters (the collection stories pass a move's `[%cal]` and
  /// `[%csl]` here, in the analysis board's colours).
  final Set<Shape> shapes;

  /// Whether the board carries the cards' drop shadow. False sets it flat on
  /// its page (the Today stories, where it is the page's subject, not a card
  /// in a list).
  final bool grounded;

  /// Whether the game-end marks (the loser's king tipping over, the draw
  /// doves) play their one-shot entrance when this board mounts. Pass false
  /// for a copy of a board already on screen, such as the one the long-press
  /// menu lifts: it has to match the card that was pressed, so the marks start
  /// at rest instead of replaying (and a dove never grows from scale 0).
  /// Reduced motion always starts them at rest.
  final bool animateEnding;

  /// Read only when a mark is drawn, so ongoing boards take no MediaQuery
  /// dependency.
  bool _animateMarks(BuildContext context) =>
      animateEnding && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = _buildBoard(context, ref);
    // A host can set a mark on the board's top-left corner (Most Liked's like
    // count), the one corner the coordinates never use.
    final badge = BoardCornerBadge.maybeOf(context);
    if (badge == null) return board;
    final inset = boardSize / 40;
    return SizedBox(
      width: boardSize,
      height: boardSize,
      child: Stack(
        children: [
          board,
          Positioned(top: inset, left: inset, child: badge(boardSize)),
        ],
      ),
    );
  }

  Widget _buildBoard(BuildContext context, WidgetRef ref) {
    final boardSettingsAsync = ref.watch(boardSettingsProviderNew);
    final boardSettings =
        boardSettingsAsync.valueOrNull ?? const BoardSettingsNew();

    // Check if game has ended with a winner or draw
    final isGameEnded = gameStatus?.isFinished ?? false;
    final isWhiteWins = gameStatus == GameStatus.whiteWins;
    final isBlackWins = gameStatus == GameStatus.blackWins;
    final isDraw = gameStatus == GameStatus.draw;

    // Parse FEN to find king positions
    final rawFen = (fen ?? '').trim();
    final setup = _tryParseFen(rawFen);
    String displayFen = setup != null ? rawFen : _kStartFen;
    Square? loserKingSquare;
    Square? whiteKingSquare;
    Square? blackKingSquare;

    if (isGameEnded && setup != null) {
      // Find kings directly from setup board pieces (much faster than Chess.fromSetup)
      for (final (square, piece) in setup.board.pieces) {
        if (piece.role == Role.king) {
          if (piece.color == Side.white) {
            whiteKingSquare = square;
          } else {
            blackKingSquare = square;
          }
        }
      }

      if (isWhiteWins && blackKingSquare != null) {
        loserKingSquare = blackKingSquare;
        displayFen = _removeKingFromFen(displayFen, loserKingSquare, 'k');
      } else if (isBlackWins && whiteKingSquare != null) {
        loserKingSquare = whiteKingSquare;
        displayFen = _removeKingFromFen(displayFen, loserKingSquare, 'K');
      }
    }

    final isLowTier = DeviceGraphicsTier.isLow;
    final chessboard = RepaintBoundary(
      child: Container(
        height: boardSize,
        width: boardSize,
        decoration: BoxDecoration(
          // Light theme: layered drop shadow grounds the board on the
          // light-grey scaffold (Principle 3: shadows over borders). Dark
          // theme keeps the soft kBoardLightGrey shadow. Low-tier Android
          // tightens the blur radius to cut fragment fill-rate during scroll.
          boxShadow:
              !grounded
                  ? null
                  : isLowTier
                  ? [
                    BoxShadow(
                      color:
                          context.isLightTheme
                              ? Colors.black.withValues(alpha: 0.08)
                              : kBoardLightGrey.withValues(alpha: 0.35),
                      blurRadius: context.isLightTheme ? 2 : 3,
                      offset: const Offset(0, 1),
                    ),
                  ]
                  : context.isLightTheme
                  ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 1,
                      offset: const Offset(0, 1),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.10),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ]
                  : [
                    BoxShadow(
                      color: kBoardLightGrey.withValues(alpha: 0.5),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
        ),
        child: AbsorbPointer(
          child: StaticChessboard(
            size: boardSize,
            settings: StaticChessboardSettings(
              enableCoordinates:
                  showCoordinates && boardSettings.showCoordinates,
              // Use theme colors from settings with our custom app colors
              colorScheme: boardSettings.colorScheme,
              // Use piece set from settings
              pieceAssets: boardSettings.pieceAssets,
            ),
            orientation: orientation,
            fen: displayFen,
            lastMove: lastMove,
            shapes: shapes,
          ),
        ),
      ),
    );

    // Add fallen king overlay for wins
    if ((isWhiteWins || isBlackWins) && loserKingSquare != null) {
      final squareSize = boardSize / 8;
      final loserSide = isWhiteWins ? Side.black : Side.white;
      final pieceKind =
          loserSide == Side.white ? PieceKind.whiteKing : PieceKind.blackKing;
      final pieceImage = boardSettings.pieceAssets[pieceKind];

      final loserKingOffset = _orientedSquareOffset(
        loserKingSquare,
        squareSize,
        orientation,
      );

      return SizedBox(
        width: boardSize,
        height: boardSize,
        child: Stack(
          children: [
            chessboard,
            // Red background for loser's king square
            _SquareHighlight(
              left: loserKingOffset.left,
              top: loserKingOffset.top,
              squareSize: squareSize,
              color: const Color(0xCCF53236), // Red with alpha
            ),
            _SmallFallenKingOverlay(
              left: loserKingOffset.left,
              top: loserKingOffset.top,
              squareSize: squareSize,
              pieceImage: pieceImage!,
              animate: _animateMarks(context),
            ),
          ],
        ),
      );
    }

    // Add dove icons for draws
    if (isDraw && whiteKingSquare != null && blackKingSquare != null) {
      final squareSize = boardSize / 8;
      final animateMarks = _animateMarks(context);
      final whiteKingCg = Square.fromName(whiteKingSquare.name);
      final blackKingCg = Square.fromName(blackKingSquare.name);
      final whiteKingOffset = _orientedSquareOffset(
        whiteKingCg,
        squareSize,
        orientation,
      );
      final blackKingOffset = _orientedSquareOffset(
        blackKingCg,
        squareSize,
        orientation,
      );

      return SizedBox(
        width: boardSize,
        height: boardSize,
        child: Stack(
          children: [
            chessboard,
            // Mint/teal background for white king's square
            _SquareHighlight(
              left: whiteKingOffset.left,
              top: whiteKingOffset.top,
              squareSize: squareSize,
              color: const Color(0xCCADE1CD), // Mint green with alpha
            ),
            // Mint/teal background for black king's square
            _SquareHighlight(
              left: blackKingOffset.left,
              top: blackKingOffset.top,
              squareSize: squareSize,
              color: const Color(0xCCADE1CD), // Mint green with alpha
            ),
            _SmallPeaceIcon(
              square: whiteKingCg,
              squareSize: squareSize,
              orientation: orientation,
              delayMs: 0,
              animate: animateMarks,
            ),
            _SmallPeaceIcon(
              square: blackKingCg,
              squareSize: squareSize,
              orientation: orientation,
              delayMs: 100,
              animate: animateMarks,
            ),
          ],
        ),
      );
    }

    return chessboard;
  }

  /// Remove a king from FEN string to hide it when showing fallen king overlay
  static String _removeKingFromFen(String fen, Square square, String kingChar) {
    final parts = fen.split(' ');
    if (parts.isEmpty) return fen;

    final ranks = parts[0].split('/');
    final rankIndex = 7 - square.rank;
    if (rankIndex < 0 || rankIndex >= ranks.length) return fen;

    final rank = ranks[rankIndex];
    final expanded = StringBuffer();
    for (final char in rank.split('')) {
      final digit = int.tryParse(char);
      if (digit != null) {
        expanded.write('1' * digit);
      } else {
        expanded.write(char);
      }
    }

    final fileIndex = square.file;
    final chars = expanded.toString().split('');
    if (fileIndex >= 0 &&
        fileIndex < chars.length &&
        chars[fileIndex] == kingChar) {
      chars[fileIndex] = '1';
    }

    final compressed = StringBuffer();
    int emptyCount = 0;
    for (final char in chars) {
      if (char == '1') {
        emptyCount++;
      } else {
        if (emptyCount > 0) {
          compressed.write(emptyCount);
          emptyCount = 0;
        }
        compressed.write(char);
      }
    }
    if (emptyCount > 0) {
      compressed.write(emptyCount);
    }

    ranks[rankIndex] = compressed.toString();
    parts[0] = ranks.join('/');
    return parts.join(' ');
  }
}

/// Fallen king overlay for small boards (grid/list views)
class _SmallFallenKingOverlay extends StatefulWidget {
  final double left;
  final double top;
  final double squareSize;
  final ImageProvider pieceImage;

  /// False starts the king already tipped over (no replay).
  final bool animate;

  const _SmallFallenKingOverlay({
    required this.left,
    required this.top,
    required this.squareSize,
    required this.pieceImage,
    this.animate = true,
  });

  @override
  State<_SmallFallenKingOverlay> createState() =>
      _SmallFallenKingOverlayState();
}

class _SmallFallenKingOverlayState extends State<_SmallFallenKingOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _rotationAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
      // At rest the curve lands exactly on its end value: fully tipped.
      value: widget.animate ? 0 : 1,
    );
    _rotationAnimation = Tween<double>(begin: 0, end: -0.785398) // -45 degrees
    .chain(CurveTween(curve: Curves.elasticOut)).animate(_controller);

    if (!widget.animate) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.left,
      top: widget.top,
      child: SizedBox(
        width: widget.squareSize,
        height: widget.squareSize,
        child: Center(
          child: AnimatedBuilder(
            animation: _rotationAnimation,
            builder: (context, child) {
              return Transform.rotate(
                angle: _rotationAnimation.value,
                alignment: Alignment.center,
                child: child,
              );
            },
            child: Image(image: widget.pieceImage, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}

/// Square highlight overlay for game ending effects
class _SquareHighlight extends StatelessWidget {
  final double left;
  final double top;
  final double squareSize;
  final Color color;

  const _SquareHighlight({
    required this.left,
    required this.top,
    required this.squareSize,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: top,
      child: Container(width: squareSize, height: squareSize, color: color),
    );
  }
}

/// Peace icon (dove) overlay for small boards (grid/list views)
class _SmallPeaceIcon extends StatefulWidget {
  final Square square;
  final double squareSize;
  final Side orientation;
  final int delayMs;

  /// False starts the dove at full size (no replay from scale 0).
  final bool animate;

  const _SmallPeaceIcon({
    required this.square,
    required this.squareSize,
    required this.orientation,
    required this.delayMs,
    this.animate = true,
  });

  @override
  State<_SmallPeaceIcon> createState() => _SmallPeaceIconState();
}

class _SmallPeaceIconState extends State<_SmallPeaceIcon>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
      value: widget.animate ? 0 : 1,
    );
    _scaleAnimation = Tween<double>(
      begin: 0,
      end: 1,
    ).chain(CurveTween(curve: Curves.elasticOut)).animate(_controller);

    if (!widget.animate) return;
    Future.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offset = _orientedSquareOffset(
      widget.square,
      widget.squareSize,
      widget.orientation,
    );

    // Scale down for smaller boards
    final containerSize = widget.squareSize * 0.28;

    return Positioned(
      left: offset.left + widget.squareSize - containerSize - 1,
      top: offset.top + 1,
      child: AnimatedBuilder(
        animation: _scaleAnimation,
        builder: (context, child) {
          return Transform.scale(
            scale: _scaleAnimation.value,
            alignment: Alignment.topRight,
            child: child,
          );
        },
        child: Container(
          width: containerSize,
          height: containerSize,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 2,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Center(
            child: CustomPaint(
              size: Size.square(containerSize * 0.68),
              painter: const _MonochromeDovePainter(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp monochrome peace-dove silhouette painted directly on the canvas so
/// drawn board cards avoid the two offscreen `saveLayer`s previously caused by
/// `ColorFiltered` around a dove emoji.
class _MonochromeDovePainter extends CustomPainter {
  const _MonochromeDovePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint =
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.fill
          ..isAntiAlias = true;

    final path =
        Path()
          // Beak tip on the upper right.
          ..moveTo(w * 0.94, h * 0.34)
          ..lineTo(w * 0.80, h * 0.28)
          // Head crown curving down to the neck.
          ..quadraticBezierTo(w * 0.72, h * 0.16, w * 0.62, h * 0.26)
          // Raised rear wing sweeping up and left.
          ..quadraticBezierTo(w * 0.52, h * 0.06, w * 0.24, h * 0.10)
          ..quadraticBezierTo(w * 0.34, h * 0.30, w * 0.44, h * 0.44)
          // Tail fanning out to the lower left.
          ..lineTo(w * 0.08, h * 0.60)
          ..lineTo(w * 0.18, h * 0.74)
          ..lineTo(w * 0.40, h * 0.68)
          // Rounded chest curving back up to the throat and beak.
          ..quadraticBezierTo(w * 0.68, h * 0.82, w * 0.80, h * 0.44)
          ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _MonochromeDovePainter oldDelegate) => false;
}
