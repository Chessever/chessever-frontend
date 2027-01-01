import 'package:chessever2/services/rewarded_premium/rewarded_ads.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'dart:async';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/repository/gamebase/move_count_queue.dart';
import 'package:chessever2/screens/gamebase/utils/space_position_draft.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/library/widgets/menu_preview_surface.dart';
import 'package:chessever2/utils/figurine_notation.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/scroll_drag_handoff.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_animate/flutter_animate.dart' hide ShimmerEffect;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:intl/intl.dart';

import '../../../theme/app_theme.dart';
import '../../../utils/responsive_helper.dart';
import '../models/models.dart';
import '../providers/explorer_depth_access.dart';
import '../providers/explorer_game_focus_provider.dart';
import '../providers/gamebase_explorer_state.dart';

import 'package:motor/motor.dart';

import '../providers/explorer_games_cache.dart';
import '../providers/explorer_games_prefetch.dart';
import '../providers/gamebase_providers.dart';
import '../utils/explorer_access_depth.dart';
import '../utils/explorer_games_paging.dart';
import '../utils/explorer_move_sort.dart';
import 'explorer_game_card.dart';
import 'position_games_sheet.dart';

/// Header collapse / table height changes (not the games page settle).
const CupertinoMotion _kExplorerSmoothMotion = CupertinoMotion.smooth(
  duration: Duration(milliseconds: 220),
);
final Curve _kExplorerSmoothCurve = _kExplorerSmoothMotion.toCurve;

const int _kMoveColumnFlex = 2;
const int _kResultsColumnFlex = 4;
const int _kGamesColumnFlex = 3;
const int _kLastColumnFlex = 2;
const double _kColumnGap = 4;

/// Height of the Explorer column header. Deliberately shorter than a row:
/// the header carries 11pt labels, not data, and a full 44dp band left a
/// visible gap between the last engine line and the first move.
const double _kHeaderRowHeight = 34;

/// When this many games (or fewer) remain in the explored position, the panel
/// appends an inline games section under the move table (Trello #984).
const int kExplorerInlineGamesLimit = 10;

/// Backend move statistics are answerable from the FEN alone only through 20
/// played plies (`OPENING_EXPLORER_MAX_INDEXED_PLY` / `MV_MAX_PLY` on the
/// fast path). `currentMoveNumber` is `ply + 1`, so above this the aggregate
/// result is no longer authoritative without a move line: an empty answer can
/// mean "not indexed this deep" rather than "no games".
///
/// Production still needs the full UCI line past this boundary even when the
/// server's exact storage goes to 150 plies — FEN-only queries return empty
/// until deep backfill is complete. Never claim "no games" from aggregates
/// alone past this depth.
const int kExplorerIndexedAggregateMoveNumberLimit = 21;

/// First four fields of the standard chess starting position.
const String _kStandardStartingFenFields =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -';

/// Whether [fen] is the standard starting position (counters ignored).
bool _isStandardStartingFen(String fen) {
  final fields = fen.trim().split(RegExp(r'\s+'));
  if (fields.length < 4) return false;
  return fields.take(4).join(' ') == _kStandardStartingFenFields;
}

/// Played plies implied by a 6-field FEN (fullmove + side to move).
///
/// Used when the explorer tree was dropped and `currentMoveNumber` is no
/// longer trustworthy for "are we past the indexed window?" decisions.
int _explorerPliesFromFen(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.length < 6) return 0;
  final turn = parts[1];
  final fullMove = int.tryParse(parts[5]) ?? 1;
  final base = (fullMove - 1) * 2;
  return base + (turn == 'b' ? 1 : 0);
}

/// How long a position must stay on screen before its inline page is asked
/// for and the saved games behind its rows are read from disk.
const Duration _kExplorerGamesWarmSettle = Duration(milliseconds: 120);

/// How long a position must stay on screen before the games behind its '∑'
/// and move rows are warmed from the server.
///
/// Counted from when the position appeared, not from when its table
/// arrived. Stepping through a line a few moves a second (400 ms a move and
/// quicker) never stops this long, so it sends no warm-ups for positions the
/// reader only passes through; stopping to read warms well before a tap. A
/// tap that comes sooner starts its own request on tap-down.
const Duration _kExplorerGamesRowWarmDwell = Duration(milliseconds: 450);

/// How long the position on screen has been up, for the warm-ups above.
enum _PositionUptime {
  /// Just appeared.
  shown,

  /// Up for [_kExplorerGamesWarmSettle].
  settled,

  /// Up for [_kExplorerGamesRowWarmDwell].
  dwelled,
}

/// Whether the aggregate endpoint's silence about [state]'s position can be
/// trusted.
///
/// The endpoint anchors on the ply the FEN *claims* (its fullmove counter), so
/// its answer is only authoritative inside the indexed window. Depth must be
/// read from the board FEN and the explored line, not from `currentMoveNumber`
/// alone: when a line-drop leaves the explorer tree empty that collapses to 1
/// and a deep midgame would be mistaken for the opening.
///
/// A session that starts from an arbitrary FEN (Board Editor, pasted FEN, deep
/// link) is a special case of the same lie — an edited position claims move 1
/// whatever its real depth — so empty aggregates are never authoritative
/// there, at any apparent depth.
bool _isPastIndexedAggregateWindow({
  required GamebaseExplorerState state,
  required int effectiveMoveNumber,
}) {
  final startingFen = state.game?.startingFen.trim() ?? '';
  final startsFromCustomFen =
      startingFen.isNotEmpty && !_isStandardStartingFen(startingFen);
  return startsFromCustomFen ||
      effectiveMoveNumber > kExplorerIndexedAggregateMoveNumberLimit ||
      state.exploredMoves.length >= kExplorerIndexedAggregateMoveNumberLimit ||
      _explorerPliesFromFen(state.currentFen) >=
          kExplorerIndexedAggregateMoveNumberLimit;
}

/// Empty state for the move table.
///
/// What every explorer list says where nobody has played to the board.
const String kNoGamesAtPosition = 'No games reached this position yet';

/// Why the move table could not be read.
@visibleForTesting
class ExplorerErrorNote extends StatelessWidget {
  const ExplorerErrorNote(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    // A small phone has room for the words but not for the space around
    // them: that scrolls out of sight, and the words stay whole.
    child: SingleChildScrollView(
      primary: false,
      padding: EdgeInsets.all(16.sp),
      child: Text(
        message,
        style: TextStyle(color: context.colors.danger, fontSize: 14.f),
        textAlign: TextAlign.center,
      ),
    ),
  );
}

/// Mirrors the desktop explorer's `_ExplorerEmpty`: an icon, a title that
/// states the outcome, and a line explaining what it means, so a deep or rare
/// position does not read as a broken lookup. Collapses to just the text when
/// the panel is short (the swipe panel can be very short in landscape).
@visibleForTesting
class ExplorerEmptyNote extends StatelessWidget {
  const ExplorerEmptyNote({super.key, required this.title, this.message});

  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight = constraints.maxHeight;
        // Thresholds are the content heights at the default text size.
        final growth = context.textGrowth;
        final compact = maxHeight.isFinite && maxHeight < 132 * growth;
        final ultraCompact = maxHeight.isFinite && maxHeight < 76 * growth;

        return Center(
          // All the room is for the words when there is hardly any; what
          // larger text still does not fit scrolls.
          child: SingleChildScrollView(
            primary: false,
            padding: EdgeInsets.symmetric(
              horizontal: (compact ? 16 : 24).sp,
              vertical: (ultraCompact ? 0 : (compact ? 10 : 24)).sp,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 360.w),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!ultraCompact) ...[
                    Icon(
                      Icons.menu_book_outlined,
                      size: (compact ? 18 : 24).ic,
                      color: context.colors.textSecondary,
                    ),
                    SizedBox(height: (compact ? 6 : 10).sp),
                  ],
                  Text(
                    title,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.colors.textPrimary,
                      fontSize: (compact ? 12 : 13).f,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  if (message case final message?) ...[
                    SizedBox(height: (compact ? 2 : 4).sp),
                    Text(
                      message,
                      maxLines: compact ? 1 : 3,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.colors.textSecondary,
                        fontSize: (compact ? 10.5 : 11).f,
                        height: 1.2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// What [MoveStatisticsPanel] shows past [kFreeExplorerMaxPly] to a reader
/// without Premium. The button opens the same choice every Premium gate does
/// (watch an ad for temporary Premium, or subscribe), and the panel turns back
/// into the table as soon as access lands.
class _ExplorerDepthLocked extends HookConsumerWidget {
  const _ExplorerDepthLocked({required this.bottomPadding});

  /// Clearance for the board's translucent bottom nav, as the table keeps.
  final double bottomPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final promptOpen = useRef(false);
    final rewarded = RewardedAdsConfig.available;

    Future<void> unlock() async {
      if (promptOpen.value) return;
      promptOpen.value = true;
      try {
        await requirePremiumGuard(
          context,
          ref,
          featureId: 'opening_explorer_depth',
        );
      } finally {
        promptOpen.value = false;
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight = constraints.maxHeight;
        final compact = maxHeight.isFinite && maxHeight < 180;
        final fillHeight =
            maxHeight.isFinite
                ? (maxHeight - bottomPadding).clamp(0.0, maxHeight)
                : 0.0;

        // Scrolls only when the panel is shorter than its content, so the
        // button is never clipped under the bottom nav.
        return SingleChildScrollView(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: fillHeight),
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 24.sp,
                  vertical: (compact ? 10 : 24).sp,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 360.w),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!compact) ...[
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 24.ic,
                          color: context.colors.textSecondary,
                        ),
                        SizedBox(height: 10.sp),
                      ],
                      Text(
                        'Explorer past move 10 is Premium',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.colors.textPrimary,
                          fontSize: 13.f,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                      SizedBox(height: 4.sp),
                      Text(
                        rewarded
                            ? 'Watch an ad or upgrade to see the moves and '
                                'games from here.'
                            : 'Upgrade to see the moves and games from here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.colors.textSecondary,
                          fontSize: 11.f,
                          height: 1.3,
                        ),
                      ),
                      SizedBox(height: (compact ? 8 : 14).sp),
                      FilledButton(
                        key: const ValueKey<String>('explorer_depth_unlock'),
                        onPressed: unlock,
                        style: mainButtonStyle(
                          context,
                          minimumSize: Size(64, 40.sp),
                        ),
                        child: Text(rewarded ? 'Unlock' : 'Upgrade'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Compact Explorer header. The filter sits before the data columns and the
/// selected sort is communicated by color and a quiet underline, not glyphs.
class ExplorerMovesHeader extends StatelessWidget {
  const ExplorerMovesHeader({
    required this.sort,
    required this.onSort,
    this.onFilter,
    required this.hasActiveFilters,
    super.key,
  });

  final ExplorerMoveSort sort;
  final ValueChanged<ExplorerMoveSortField> onSort;
  final VoidCallback? onFilter;
  final bool hasActiveFilters;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          flex: _kMoveColumnFlex,
          child:
              onFilter == null
                  ? const SizedBox(height: _kHeaderRowHeight)
                  : Align(
                    // The move column reads flush left in every row, so the
                    // filter anchors to that same edge instead of floating in
                    // the middle of an otherwise empty column.
                    alignment: Alignment.centerLeft,
                    child: Tooltip(
                      message: 'Explorer filters',
                      child: Semantics(
                        button: true,
                        label: 'Explorer filters',
                        child: IconButton(
                          key: const ValueKey<String>(
                            'opening_explorer_filter_button',
                          ),
                          onPressed: onFilter,
                          padding: EdgeInsets.zero,
                          // Keeps the 34dp tap box while the glyph itself sits
                          // on the column's left edge, level with the move text.
                          alignment: Alignment.centerLeft,
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(
                            minWidth: _kHeaderRowHeight,
                            minHeight: _kHeaderRowHeight,
                          ),
                          icon: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                Icons.tune_rounded,
                                size: 18.ic,
                                color: context.colors.textSecondary,
                              ),
                              if (hasActiveFilters)
                                Positioned(
                                  top: -2,
                                  right: -2,
                                  child: Container(
                                    width: 6.sp,
                                    height: 6.sp,
                                    decoration: BoxDecoration(
                                      color: context.colors.textPrimary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
        ),
        SizedBox(width: _kColumnGap.sp),
        Expanded(
          flex: _kResultsColumnFlex,
          child: _ExplorerSortHeader(
            label:
                sort.field == ExplorerMoveSortField.score
                    ? (sort.resultSide == ExplorerResultSortSide.black
                        ? 'Results B'
                        : 'Results W')
                    : 'Results',
            field: ExplorerMoveSortField.score,
            align: TextAlign.center,
            active: sort.field == ExplorerMoveSortField.score,
            onSort: onSort,
          ),
        ),
        SizedBox(width: _kColumnGap.sp),
        Expanded(
          flex: _kGamesColumnFlex,
          child: _ExplorerSortHeader(
            label: 'Games',
            field: ExplorerMoveSortField.games,
            align: TextAlign.right,
            active: sort.field == ExplorerMoveSortField.games,
            onSort: onSort,
          ),
        ),
        SizedBox(width: _kColumnGap.sp),
        Expanded(
          flex: _kLastColumnFlex,
          child: _ExplorerSortHeader(
            label: 'Last',
            field: ExplorerMoveSortField.last,
            align: TextAlign.right,
            active: sort.field == ExplorerMoveSortField.last,
            onSort: onSort,
          ),
        ),
      ],
    );
  }
}

class _ExplorerSortHeader extends StatelessWidget {
  const _ExplorerSortHeader({
    required this.label,
    required this.field,
    required this.align,
    required this.active,
    required this.onSort,
  });

  final String label;
  final ExplorerMoveSortField field;
  final TextAlign align;
  final bool active;
  final ValueChanged<ExplorerMoveSortField> onSort;

  @override
  Widget build(BuildContext context) {
    final alignment = switch (align) {
      TextAlign.right => Alignment.centerRight,
      TextAlign.center => Alignment.center,
      _ => Alignment.centerLeft,
    };

    return Semantics(
      key: ValueKey<String>('opening_explorer_sort_${field.name}'),
      button: true,
      selected: active,
      label: 'Sort by $label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => onSort(field),
          borderRadius: BorderRadius.circular(6.br),
          child: Container(
            alignment: alignment,
            constraints: const BoxConstraints(minHeight: _kHeaderRowHeight),
            // The underline slot is always reserved (transparent when
            // inactive) so toggling the sort never shifts the label.
            child: IntrinsicWidth(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    label,
                    textAlign: align,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:
                          active
                              ? context.colors.textPrimary
                              : context.colors.textSecondary,
                      fontSize: 11.f,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: 2.sp),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    height: 2,
                    decoration: BoxDecoration(
                      color:
                          active
                              ? context.colors.textPrimary
                              : Colors.transparent,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sync sticky header mode from the games section's position in the list.
///
/// Uses light hysteresis so the Move ↔ Games crossfade does not flicker, but
/// restores chrome as soon as the user scrolls up to the top of the games
/// block (about to re-enter the moves area).
///
/// Must not run during layout/paint: `localToGlobal` reads [RenderBox.size],
/// which asserts when content size changes mid-frame (PV expand, full-line
/// Pin/unpin chrome only — never scrolls the list. Content-space [pageAnchor]
/// keeps the decision stable while PV/header collapse grows the viewport.
void _syncExplorerHeaderMode({
  required GlobalKey gamesSectionKey,
  required ScrollController scrollController,
  required bool currentlyInGames,
  required ValueChanged<bool> setInGames,
  double? pageAnchor,
  bool settleRunningToCard = false,
}) {
  if (!scrollController.hasClients) {
    if (currentlyInGames) setInGames(false);
    return;
  }

  // A settle already springing toward a card has committed to the strip, so
  // the chrome above it starts clearing now rather than once the offset
  // arrives. The engine lines collapse while the card rises into that space,
  // which is one movement; waiting for the land makes it two.
  if (settleRunningToCard) {
    if (!currentlyInGames) setInGames(true);
    return;
  }

  // Skeleton/content replacement can briefly attach both scrollables. Wait
  // for a single, laid-out position instead of reading ScrollController.single.
  final position = scrollController.positions.singleOrNull;
  if (position == null || !position.hasContentDimensions) return;
  if (position.pixels <= position.minScrollExtent + 1.0) {
    if (currentlyInGames) setInGames(false);
    return;
  }

  final gamesContext = gamesSectionKey.currentContext;
  if (gamesContext == null) {
    if (currentlyInGames) setInGames(false);
    return;
  }
  final gamesBox = gamesContext.findRenderObject();
  if (gamesBox is! RenderBox || !gamesBox.hasSize) {
    if (currentlyInGames) setInGames(false);
    return;
  }

  // Prefer content-space (no layout read). Same list as the page grid.
  final double delta;
  if (pageAnchor != null && pageAnchor.isFinite) {
    delta = explorerGamesPinDelta(pixels: position.pixels, anchor: pageAnchor);
  } else {
    return;
  }

  final next = explorerGamesPinDecision(
    delta: delta,
    currentlyInGames: currentlyInGames,
  );
  if (next == currentlyInGames) return;

  // Unpin only on real user scroll — layout growth must never close the loop.
  if (!next && position.userScrollDirection == ScrollDirection.idle) return;

  setInGames(next);
}

/// Content-space offset where the first game card meets the list top.
double? _measureExplorerGamesAnchor(GlobalKey gamesSectionKey) {
  final sectionContext = gamesSectionKey.currentContext;
  if (sectionContext == null) return null;
  final box = sectionContext.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  final viewport = RenderAbstractViewport.maybeOf(box);
  if (viewport == null) return null;
  final offset = viewport.getOffsetToReveal(box, 0).offset;
  return offset.isFinite ? offset : null;
}

/// Panel displaying move statistics for the current position.
/// Shows each possible move with game count and win/draw/loss bar.
///
/// Past the 10th full move ([kFreeExplorerMaxPly]) the whole panel is
/// Premium: a reader without it gets [_ExplorerDepthLocked] instead of the
/// table, its games strip and its games sheets, however the position was
/// reached (stepping through a game, moves played on the board, a set-up or
/// pasted position). The table is not built at all there, so none of its
/// games requests start either.
class MoveStatisticsPanel extends ConsumerWidget {
  const MoveStatisticsPanel({
    super.key,
    this.onMove,
    this.onFilter,
    this.hasActiveFilters = false,
    this.listBottomPadding,
    this.gamesPageHeight,
  });

  /// See [_MoveStatisticsTable.onMove].
  final void Function(String uci)? onMove;

  /// See [_MoveStatisticsTable.onFilter].
  final VoidCallback? onFilter;

  final bool hasActiveFilters;

  /// See [_MoveStatisticsTable.listBottomPadding].
  final double? listBottomPadding;

  /// See [_MoveStatisticsTable.gamesPageHeight].
  final double? gamesPageHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Depth lives partly on the notifier (a set-up position's carried
    // offset), so rebuild on every state change and read it from there.
    ref.watch(gamebaseExplorerProvider);
    final accessPly = ref.read(gamebaseExplorerProvider.notifier).accessPly;
    final locked =
        !ref.watch(explorerDepthUnlockedProvider) &&
        explorerPlyLocked(accessPly);
    if (locked) {
      return _ExplorerDepthLocked(bottomPadding: listBottomPadding ?? 8.sp);
    }
    return _MoveStatisticsTable(
      onMove: onMove,
      onFilter: onFilter,
      hasActiveFilters: hasActiveFilters,
      listBottomPadding: listBottomPadding,
      gamesPageHeight: gamesPageHeight,
    );
  }
}

/// The Explorer table itself, for a position the reader may read.
class _MoveStatisticsTable extends HookConsumerWidget {
  const _MoveStatisticsTable({
    this.onMove,
    this.onFilter,
    this.hasActiveFilters = false,
    this.listBottomPadding,
    this.gamesPageHeight,
  });

  /// Optional handler for move taps. When supplied, taps invoke this callback
  /// instead of advancing the gamebase explorer's internal state — used when
  /// embedding the panel in the chess board screen so taps play on the user's
  /// game rather than diverging into the explorer's standalone exploration.
  final void Function(String uci)? onMove;

  /// Opens the filters for this Explorer panel. It intentionally lives beside
  /// the move columns rather than in the shared Board app bar.
  final VoidCallback? onFilter;

  final bool hasActiveFilters;

  /// Extra scroll padding under the move/games list so the last rows clear a
  /// floating bottom nav (board `extendBody` / translucent bar). When null,
  /// a small default gap is used.
  final double? listBottomPadding;

  /// Height of this panel once the inline games strip has pulled itself up
  /// over the engine lines — i.e. the space between the board's bottom player
  /// row and the bottom of the window.
  ///
  /// Supplying it turns the games strip into a deterministic page strip: each
  /// rest position puts exactly one whole card against the panel's top edge,
  /// right under that player row. Null keeps ordinary list scrolling (the
  /// standalone Gamebase explorer, tablet landscape).
  final double? gamesPageHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(gamebaseExplorerProvider);
    final hasStaleData = state.moveAggregates.isNotEmpty;

    // The Explorer opens in its most useful order: most played first. Tapping
    // another named column switches to that column's single predictable order.
    final sort = useState<ExplorerMoveSort>(
      defaultExplorerMoveSort(ExplorerMoveSortField.games),
    );
    void selectSort(ExplorerMoveSortField field) {
      sort.value = nextExplorerMoveSort(sort.value, field);
    }

    // Collapse the move-column header once inline game cards reach the top.
    // The cards are self-explanatory; keeping another "Games" row wastes the
    // exact vertical space this quick-check mode is meant to recover.
    final scrollController = useScrollController();
    final gamesSectionKey = useMemoized(
      () => GlobalKey(debugLabel: 'explorer_inline_games_section'),
    );
    final headerInGames = useState(false);

    // ── One ListView: moves + games. Settle = motor physics only ───────────
    final navClearance = listBottomPadding ?? 8.sp;
    final pageMetrics =
        gamesPageHeight == null
            ? null
            : resolveExplorerGamesPageMetrics(
              pageHeight: gamesPageHeight!,
              navClearance: navClearance,
              chromeHeight: ExplorerGameCardGeometry.chromeHeight(
                MediaQuery.textScalerOf(context),
              ),
            );
    final snapConfig = useMemoized(() => ExplorerGamesSnapConfig());
    final snapPhysics = useMemoized(
      () => ExplorerGamesSnapPhysics(config: snapConfig),
      [snapConfig],
    );
    final gamesCardCount = useRef(0);

    final evalWindow = useMemoized(
      () => ValueNotifier(const ExplorerGamesEvalWindow.none()),
    );
    useEffect(() => evalWindow.dispose, [evalWindow]);
    final listSettled = useRef(true);
    final fallbackCardHeight = ExplorerGameCardGeometry.cardHeight(
      ExplorerGameCardGeometry.preferredBoardSize,
      MediaQuery.textScalerOf(context),
    );

    void publishEvalWindow(double? anchor) {
      final metrics = pageMetrics;
      final cardHeight = metrics?.cardHeight ?? fallbackCardHeight;
      final pageExtent =
          metrics?.pageExtent ?? cardHeight + ExplorerGameCardGeometry.gap;
      final position = scrollController.positions.singleOrNull;
      // Keep the previous window during a layout handoff. The new list
      // publishes its own metrics once attachment/layout has settled.
      if (position == null || !position.hasContentDimensions) return;
      evalWindow.value = resolveExplorerGamesEvalWindow(
        anchor: anchor,
        pixels: position.pixels,
        viewportHeight: position.viewportDimension,
        pageExtent: pageExtent,
        cardHeight: cardHeight,
        cardCount: gamesCardCount.value,
        settled: listSettled.value,
      );
    }

    /// Measure page grid + pin chrome. Never scrolls. Never schedules a
    /// second settle — [ExplorerGamesSnapPhysics] is the only land path.
    void syncGamesGrid() {
      final metrics = pageMetrics;
      // Prefer live measure; keep previous anchor if measure fails mid-layout
      // (null anchor disables snap physics and free-fling skips card 0).
      final measured = _measureExplorerGamesAnchor(gamesSectionKey);
      final anchor = measured ?? snapConfig.anchor;
      snapConfig.update(
        anchor: metrics == null ? null : anchor,
        pageExtent: metrics?.pageExtent ?? snapConfig.pageExtent,
        pageCount:
            metrics == null
                ? snapConfig.pageCount
                : (gamesCardCount.value > 0
                    ? gamesCardCount.value
                    : snapConfig.pageCount),
      );
      publishEvalWindow(snapConfig.anchor);
    }

    void syncHeaderMode() {
      syncGamesGrid();
      _syncExplorerHeaderMode(
        gamesSectionKey: gamesSectionKey,
        scrollController: scrollController,
        currentlyInGames: headerInGames.value,
        pageAnchor: snapConfig.anchor,
        settleRunningToCard: snapConfig.settleRunningToCard,
        setInGames: (v) {
          if (headerInGames.value == v) return;
          // Chrome only: collapse header + expand over PV. Does not touch
          // scroll offset — the in-flight ballistic keeps its one target.
          headerInGames.value = v;
          final pinned = ref.read(explorerInlineGamesPinnedProvider);
          if (pinned != v) {
            ref.read(explorerInlineGamesPinnedProvider.notifier).state = v;
          }
        },
      );
    }

    void onGamesCardCountChanged(int count) {
      if (gamesCardCount.value == count) return;
      gamesCardCount.value = count;
      syncGamesGrid();
    }

    useEffect(() {
      void onScroll() => syncHeaderMode();
      scrollController.addListener(onScroll);
      syncHeaderMode();
      return () {
        scrollController.removeListener(onScroll);
        Future.microtask(() {
          try {
            ref.read(explorerInlineGamesPinnedProvider.notifier).state = false;
          } catch (_) {}
        });
      };
    }, [scrollController]);

    useEffect(() {
      syncHeaderMode();
      return null;
    }, [state.totalGames, state.isLoading, state.currentFen]);

    useEffect(() {
      syncGamesGrid();
      return null;
    }, [state.currentFen, gamesPageHeight, pageMetrics?.pageExtent]);

    // A new position is a new strip: the reader is entering it again, so the
    // next settle owes them the first card however the last one ended.
    useEffect(() {
      snapConfig.resetPaging();
      return null;
    }, [state.currentFen]);

    final sortedAggregates = applyExplorerMoveSort(
      state.moveAggregates,
      sort.value,
      state.currentFen,
    );

    final explorerNotifier = ref.read(gamebaseExplorerProvider.notifier);
    final effectiveMoveNumber = explorerNotifier.effectiveMoveNumber;
    // True when playing a move from here would step past move 10, the last
    // position [MoveStatisticsPanel] shows without Premium: a move-row tap
    // asks for it first.
    final nextStepCrossesLimit =
        !ref.watch(explorerDepthUnlockedProvider) &&
        explorerNextStepLocked(explorerNotifier.accessPly);

    // The inline page follows the statistics: one question at a time, and
    // none for a position the reader only steps through.
    final startingFen = state.game?.startingFen.trim() ?? '';
    final exactFenSession =
        (startingFen.isNotEmpty && !_isStandardStartingFen(startingFen)) ||
        (state.exploredMoves.isEmpty &&
            _isPastIndexedAggregateWindow(
              state: state,
              effectiveMoveNumber: effectiveMoveNumber,
            ));
    final inlineQuery = GamebasePositionGamesQuery.fromFilters(
      fen: state.currentFen,
      moves: state.exploredMoves,
      filters: state.filters,
      pageSize: 10,
      notationPlies: 20,
      useFenEndpoint: exactFenSession,
    );
    final requestedInlineQuery = useState<GamebasePositionGamesQuery?>(null);
    useEffect(() {
      if (state.isLoading || state.currentFen.trim().isEmpty) return null;
      final timer = Timer(_kExplorerGamesWarmSettle, () {
        // Back on a position whose page is still held from minutes ago: ask
        // again before attaching, so neither the table's layout nor the
        // strip treats that old answer as current.
        refreshExplorerGamesIfStale(ref, inlineQuery);
        requestedInlineQuery.value = inlineQuery;
        ref.read(explorerGamesPrefetchProvider).preload([inlineQuery]);
      });
      return timer.cancel;
    }, [inlineQuery, state.isLoading]);
    final inlinePage =
        requestedInlineQuery.value == inlineQuery
            ? ref.watch(positionGamesProvider(inlineQuery)).valueOrNull
            : null;
    final hasInlinePage =
        inlinePage != null &&
        inlinePage.data.isNotEmpty &&
        !inlinePage.metadata.hasMore &&
        inlinePage.data.length <= kExplorerInlineGamesLimit;

    // Warm the games list behind the visible "Games" chips.
    //
    // The sheet a chip opens reads the same `positionGamesProvider` entry, and
    // that request is slow enough on the backend (player-filtered position
    // lookups run seconds warm and have been measured past 40s cold) that
    // starting it on the tap is what leaves the sheet spinning. Starting it
    // once the reader has stopped on the position turns the usual tap into a
    // cache read.
    //
    // * Saved pages for every row are read from disk once the position has
    //   been up for the inline page's short settle: a local read, no request.
    // * The network warm-up (the '∑' row, then the top rows) waits until the
    //   position has been up for [_kExplorerGamesRowWarmDwell], counted from
    //   when it appeared, so a table that arrives late adds no wait of its
    //   own. Reading through a line a few positions a second never fans out.
    // * Leaving the position, or the panel closing, drops whatever of its
    //   warm-up is still waiting for a slot.
    // * The move line is part of the signature: a transposition onto the
    //   same FEN asks with a different line, so it needs its own warm-up.
    //
    // Timers, not timestamps, so a test's fake clock sees what a phone does.
    final positionUptime = useValueNotifier<_PositionUptime>(
      _PositionUptime.shown,
    );
    useEffect(() {
      positionUptime.value = _PositionUptime.shown;
      final settle = Timer(_kExplorerGamesWarmSettle, () {
        positionUptime.value = _PositionUptime.settled;
      });
      final dwell = Timer(_kExplorerGamesRowWarmDwell, () {
        positionUptime.value = _PositionUptime.dwelled;
      });
      return () {
        settle.cancel();
        dwell.cancel();
      };
    }, [state.currentFen]);
    final prefetchSignature =
        exactFenSession || state.isLoading || sortedAggregates.isEmpty
            ? null
            : explorerGamesPrefetchSignature(
              fen: state.currentFen,
              moves: state.exploredMoves,
              filters: state.filters,
              aggregates: sortedAggregates,
            );
    useEffect(() {
      if (prefetchSignature == null) return null;
      final everyRow = buildExplorerGamesPrefetchQueries(
        fen: state.currentFen,
        moves: state.exploredMoves,
        aggregates: sortedAggregates,
        filters: state.filters,
        rows: sortedAggregates.length,
      );
      // Deep in a game each list costs the server too much to fetch ahead:
      // there it starts with the finger on the chip.
      final network =
          state.exploredMoves.length > 20
              ? const <GamebasePositionGamesQuery>[]
              : kExplorerGamesPrefetchEveryRow
              ? everyRow
              : everyRow
                  .take(1 + kExplorerGamesPrefetchRows)
                  .toList(growable: false);
      var preloaded = false;
      ExplorerGamesPrefetcher? warmedWith;
      void advance() {
        final uptime = positionUptime.value;
        if (!preloaded && uptime.index >= _PositionUptime.settled.index) {
          preloaded = true;
          ref.read(explorerGamesPrefetchProvider).preload(everyRow);
        }
        if (warmedWith == null && uptime == _PositionUptime.dwelled) {
          final prefetcher = ref.read(explorerGamesPrefetchProvider);
          warmedWith = prefetcher;
          prefetcher.warm(network);
        }
      }

      // Never called from here: this runs while the panel builds, and
      // warming reads providers. The uptime timers call it, or this zero
      // timer does when the position has been up long enough already.
      positionUptime.addListener(advance);
      final catchUp = Timer(Duration.zero, advance);
      return () {
        catchUp.cancel();
        positionUptime.removeListener(advance);
        warmedWith?.cancel(network);
      };
    }, [prefetchSignature]);

    // Empty aggregates do NOT always mean the position is unknown. Move
    // statistics can only be computed when the client supplies the move line
    // from the initial position, so past the backend's indexed window they
    // come back empty for a transposition, for a board opened at a FEN, and
    // for every position while its deep FEN aggregate index is unavailable —
    // on positions with hundreds of real games behind them.
    //
    // Those positions are answered by the FEN-keyed endpoint instead, and
    // they render through the *same* inline games strip as everywhere else.
    // Board Editor / pasted-FEN sessions used to get a parallel embedded
    // sheet here with its own header, its own list and different cards; the
    // reader is looking at the same explorer, so they get the same table.
    final fenOnlyGames =
        !state.isLoading &&
        (exactFenSession ||
            (state.moveAggregates.isEmpty &&
                _isPastIndexedAggregateWindow(
                  state: state,
                  effectiveMoveNumber: effectiveMoveNumber,
                )));

    // Mirrors the inline-games condition in `_buildListChildren` — the page
    // grid, the bottom reserve and the physics all hinge on the strip really
    // being there.
    //
    // One position, one games request. The strip can be on screen before the
    // statistics answer (`hasInlinePage`), fed by the move-line endpoint; a
    // deep position's statistics then land empty and `fenOnlyGames` turns
    // true. Following that flag would re-ask the same position through the
    // FEN endpoint under a strip the reader is already walking: the cards
    // reload and the focused card loses the arrows. So the endpoint the strip
    // first showed this position with is kept until the position or the
    // filters change, and the strip stays up while that position reloads.
    final stripMovesKey = GamebasePositionGamesQuery.fromFilters(
      fen: state.currentFen,
      moves: state.exploredMoves,
      filters: state.filters,
    );
    final stripFenKey = GamebasePositionGamesQuery.fromFilters(
      fen: state.currentFen,
      filters: state.filters,
      useFenEndpoint: true,
    );
    final stripEndpoint =
        useRef<({GamebasePositionGamesQuery key, bool useFen})?>(null);
    final heldEndpoint = stripEndpoint.value;
    // A move-line page that turns out empty past the indexed window still
    // hands over to the FEN endpoint: it had nothing to keep on screen.
    final keptEndpoint =
        heldEndpoint != null &&
                heldEndpoint.key ==
                    (heldEndpoint.useFen ? stripFenKey : stripMovesKey) &&
                (heldEndpoint.useFen || hasInlinePage || !fenOnlyGames)
            ? heldEndpoint
            : null;
    final showInlineGames =
        fenOnlyGames ||
        hasInlinePage ||
        (keptEndpoint != null && state.isLoading) ||
        (!state.isLoading &&
            sortedAggregates.isNotEmpty &&
            state.totalGames > 0 &&
            state.totalGames <= kExplorerInlineGamesLimit);
    stripEndpoint.value =
        showInlineGames
            ? keptEndpoint ??
                (
                  key: fenOnlyGames ? stripFenKey : stripMovesKey,
                  useFen: fenOnlyGames,
                )
            : null;
    final gamesUseFenEndpoint = stripEndpoint.value?.useFen ?? fenOnlyGames;
    // The last moves shown stay, dimmed and out of reach, until the next
    // position's are there. The skeleton is for a table with none yet.
    final lastShown = useRef<GamebaseExplorerState?>(null);
    if (!state.isLoading) {
      lastShown.value = state.moveAggregates.isEmpty ? null : state;
    }
    final waiting = state.isLoading && !hasStaleData && !showInlineGames;
    final dimmed = waiting ? lastShown.value : null;
    final showSkeleton = waiting && dimmed == null;
    final pagesGames = showInlineGames && pageMetrics != null;

    final movesHeader = ExplorerMovesHeader(
      key: const ValueKey<String>('explorer_header_moves'),
      sort: sort.value,
      onSort: selectSort,
      onFilter: onFilter,
      hasActiveFilters: hasActiveFilters,
    );

    Widget withMovesHeader(Widget body) {
      return Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 2.sp),
            child: movesHeader,
          ),
          Divider(color: context.colors.divider, height: 1),
          Expanded(child: body),
        ],
      );
    }

    if (state.error != null && !showInlineGames) {
      return withMovesHeader(
        ExplorerErrorNote(state.error!),
      );
    }

    // Inside the indexed window the aggregate answer IS authoritative, so an
    // empty table there really does mean an unseen position. Past it, the
    // FEN-keyed strip below answers instead — see `fenOnlyGames`.
    if (state.moveAggregates.isEmpty &&
        !state.isLoading &&
        !fenOnlyGames &&
        !hasInlinePage) {
      return withMovesHeader(
        hasActiveFilters
            ? const ExplorerEmptyNote(
                title: 'No games match your filters',
                message: 'Change or clear them to see more.',
              )
            : const ExplorerEmptyNote(title: kNoGamesAtPosition),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (state.isLoading)
          LinearProgressIndicator(
            minHeight: 2,
            color: context.colors.textPrimary,
            backgroundColor: Colors.transparent,
          ),
        AnimatedSize(
          duration: _kExplorerSmoothMotion.duration,
          curve: _kExplorerSmoothCurve,
          alignment: Alignment.topCenter,
          child:
              headerInGames.value
                  ? const SizedBox.shrink()
                  : Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.sp,
                          vertical: 2.sp,
                        ),
                        child: movesHeader,
                      ),
                      Divider(color: context.colors.divider, height: 1),
                    ],
                  ),
        ),
        // Move list
        Expanded(
          child: Builder(
            builder: (context) {
              // Clear the bottom nav / home indicator so last move rows and
              // inline game cards are fully scrollable into view. While the
              // strip pages, the reserve is instead whatever puts the *last*
              // card's aligned offset exactly on `maxScrollExtent`, so the
              // final page tops out under the player row like every other one.
              final listPadding = EdgeInsets.only(
                bottom:
                    pagesGames
                        ? explorerGamesListBottomPadding(
                          pageHeight: gamesPageHeight!,
                          pageExtent: pageMetrics.pageExtent,
                          navClearance: navClearance,
                        )
                        : navClearance,
              );
              // Catch every scroll update (including ballistic / edge bounce)
              // so bottom-nav restore isn't missed when flinging up to the
              // top of the games block.
              Widget wrapScroll(Widget child) {
                return NotificationListener<ScrollMetricsNotification>(
                  onNotification: (notification) {
                    if (notification.depth == 0 &&
                        notification.metrics.axis == Axis.vertical) {
                      syncHeaderMode();
                    }
                    return false;
                  },
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      // Cards carry a horizontal chip strip; its scrolling says
                      // nothing about where this list is resting.
                      if (notification.metrics.axis != Axis.vertical) {
                        return false;
                      }
                      // Engine jobs wait for a standstill: a card crossing the
                      // viewport mid-fling would only take the next one's turn.
                      final wasSettled = listSettled.value;
                      if (notification is ScrollStartNotification) {
                        listSettled.value = false;
                        // One gesture, one settle decision — taken when this
                        // gesture ends, from the card the list is resting on now.
                        snapConfig.beginGesture();
                      } else if (notification is ScrollEndNotification) {
                        listSettled.value = true;
                        // The only place a rest is recorded. Everything the
                        // physics decide hangs off it, so it must mean a real
                        // standstill on a real card.
                        snapConfig.endGesture(
                          pixels: notification.metrics.pixels,
                          minScrollExtent: notification.metrics.minScrollExtent,
                          maxScrollExtent: notification.metrics.maxScrollExtent,
                        );
                      }
                      if (listSettled.value != wasSettled) syncHeaderMode();
                      if (notification is ScrollUpdateNotification ||
                          notification is ScrollEndNotification ||
                          notification is OverscrollNotification) {
                        // Pin chrome + page-grid measure only — never re-scroll.
                        syncHeaderMode();
                      }
                      return false;
                    },
                    child: child,
                  ),
                );
              }

              // Under the board's engine lines the list and the lines scroll
              // as one page: a pull-down at the top of the list brings the
              // lines back. Elsewhere the list keeps its own edges.
              final inPage =
                  Scrollable.maybeOf(context, axis: Axis.vertical) != null;
              final ScrollPhysics? physics =
                  inPage
                      ? (pagesGames ? snapPhysics : null)?.applyTo(
                            const LeadingEdgeClampingScrollPhysics(),
                          ) ??
                          const LeadingEdgeClampingScrollPhysics()
                      : (pagesGames ? snapPhysics : null);
              final list = showSkeleton
                  ? Skeletonizer(
                    enabled: true,
                    // Match the app-wide loading shimmer: a low-alpha, inactive
                    // grey sweep (see `chess_board_screen_new.dart` variant cards).
                    effect: ShimmerEffect(
                      baseColor: context.colors.textPrimary.withValues(
                        alpha: 0.05,
                      ),
                      highlightColor: context.colors.textPrimary.withValues(
                        alpha: 0.1,
                      ),
                      duration: const Duration(milliseconds: 1500),
                    ),
                    child: wrapScroll(
                      ListView.separated(
                        controller: scrollController,
                        padding: listPadding,
                        physics: physics,
                        itemCount: 7,
                        separatorBuilder:
                            (_, __) => Divider(
                              color: context.colors.divider,
                              height: 1,
                              indent: 12.sp,
                            ),
                        itemBuilder:
                            (_, index) =>
                                _MoveStatisticsSkeletonRow(seed: index),
                      ),
                    ),
                  )
                  : dimmed != null
                  ? IgnorePointer(
                    child: Opacity(
                      opacity: 0.45,
                      child: wrapScroll(
                        ListView(
                          controller: scrollController,
                          padding: listPadding,
                          physics: physics,
                          children: _buildListChildren(
                            context,
                            ref,
                            dimmed,
                            aggregates: applyExplorerMoveSort(
                              dimmed.moveAggregates,
                              sort.value,
                              dimmed.currentFen,
                            ),
                            nextStepCrossesLimit: false,
                            showInlineGames: false,
                          ),
                        ),
                      ),
                    ),
                  )
                  : wrapScroll(
                    ListView(
                      controller: scrollController,
                      padding: listPadding,
                      physics: physics,
                      children: _buildListChildren(
                        context,
                        ref,
                        state,
                        aggregates: sortedAggregates,
                        nextStepCrossesLimit: nextStepCrossesLimit,
                        gamesSectionKey: gamesSectionKey,
                        showInlineGames: showInlineGames,
                        fenOnlyGames: fenOnlyGames,
                        gamesUseFenEndpoint: gamesUseFenEndpoint,
                        gamesBoardSize: pageMetrics?.boardSize,
                        onGamesCardCountChanged: onGamesCardCountChanged,
                        gamesEvalWindow: evalWindow,
                      ),
                    ),
                  );
              return inPage
                  ? ScrollDragHandoff(leadingEdgeOnly: true, child: list)
                  : list;
            },
          ),
        ),
      ],
    );
  }

  List<Widget> _buildListChildren(
    BuildContext context,
    WidgetRef ref,
    GamebaseExplorerState state, {
    required List<MoveAggregate> aggregates,
    required bool nextStepCrossesLimit,
    required bool showInlineGames,
    bool fenOnlyGames = false,
    bool gamesUseFenEndpoint = false,
    GlobalKey? gamesSectionKey,
    double? gamesBoardSize,
    ValueChanged<int>? onGamesCardCountChanged,
    ValueListenable<ExplorerGamesEvalWindow>? gamesEvalWindow,
  }) {
    Widget divider() =>
        Divider(color: context.colors.divider, height: 1, indent: 12.sp);

    final children = <Widget>[];

    // FEN-only position: there are no move aggregates to tabulate, so the
    // strip *is* the table. No move rows, no '∑' row, and therefore no
    // leading divider above the games — anything else would be a second,
    // different-looking games list, which is exactly what this replaced.
    if (fenOnlyGames) {
      children.add(
        KeyedSubtree(
          key: gamesSectionKey,
          child: ExplorerGamesSection(
            fen: state.currentFen,
            moves: state.exploredMoves,
            filters: state.filters,
            boardSize: gamesBoardSize,
            onCardCountChanged: onGamesCardCountChanged,
            evalWindow: gamesEvalWindow,
            useFenEndpoint: gamesUseFenEndpoint,
            emptyMessage: hasActiveFilters
                ? 'No games match your filters'
                : kNoGamesAtPosition,
          ),
        ),
      );
      return children;
    }

    for (var i = 0; i < aggregates.length; i++) {
      final aggregate = aggregates[i];
      if (i > 0) children.add(divider());
      children.add(
        ExplorerMoveRow(
          aggregate: aggregate,
          currentFen: state.currentFen,
          exploredMoves: state.exploredMoves,
          startingFen: state.game?.startingFen,
          filters: state.filters,
          onTap: () async {
            // A move-row tap always releases a focused game card so the
            // arrows return to the main board instantly (Trello #984).
            ref.read(explorerFocusedGameProvider.notifier).clear();
            if (nextStepCrossesLimit) {
              final unlocked = await requirePremiumGuard(context, ref);
              if (!unlocked || !context.mounted) return;
              // The popup can outlast the position (an ad runs for a while
              // and a live board keeps moving). This row belongs to the
              // position it was tapped in, so play it only if that still
              // stands.
              if (ref.read(gamebaseExplorerProvider).currentFen !=
                  state.currentFen) {
                return;
              }
            }
            ref.read(moveCountQueueProvider).moveChosen();
            if (onMove != null) {
              onMove!(aggregate.uci);
            } else {
              Telemetry.logThrottled(
                'explorer_move',
                const Duration(seconds: 1),
                TelemetryEvents.explorerMovePlayed,
                {'method': 'stats_row'},
              );
              ref
                  .read(gamebaseExplorerProvider.notifier)
                  .makeMove(aggregate.uci);
            }
          },
        ),
      );
    }

    // Lichess-style '∑' totals row — hidden when only one move remains.
    if (aggregates.length > 1) {
      children.add(divider());
      children.add(
        ExplorerMovesSummaryRow(
          aggregates: aggregates,
          currentFen: state.currentFen,
          exploredMoves: state.exploredMoves,
          filters: state.filters,
        ),
      );
    }

    // Inline games section once few enough games remain in this position.
    // Listed for every account the table is shown to; each card asks for
    // Premium when it is opened or walked.
    if (showInlineGames) {
      // No rows above (statistics still loading): no rule to draw under them,
      // and none to drop when the strip becomes the whole table.
      if (children.isNotEmpty) children.add(divider());
      children.add(
        KeyedSubtree(
          key: gamesSectionKey,
          child: ExplorerGamesSection(
            fen: state.currentFen,
            moves: state.exploredMoves,
            filters: state.filters,
            boardSize: gamesBoardSize,
            onCardCountChanged: onGamesCardCountChanged,
            evalWindow: gamesEvalWindow,
            useFenEndpoint: gamesUseFenEndpoint,
          ),
        ),
      );
    }

    return children;
  }
}

/// Totals row summing every move row above it ('∑'): weighted W/D/L bar,
/// aggregate game count, and the most recent last-played date. Mirrors the
/// per-row column geometry so it reads as part of the table.
///
/// Public so the Learn page's live demos show the same row; its build reads
/// nothing but its arguments, and the games chip only fetches when tapped.
class ExplorerMovesSummaryRow extends ConsumerWidget {
  const ExplorerMovesSummaryRow({
    super.key,
    required this.aggregates,
    required this.currentFen,
    required this.exploredMoves,
    required this.filters,
  });

  final List<MoveAggregate> aggregates;
  final String currentFen;
  final List<String> exploredMoves;
  final GamebaseFilters filters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = MoveAggregatesSummary.fromAggregates(aggregates);
    final moveNumberLabel = explorerMoveNumberLabelFromFen(currentFen);

    // The finger landing on the chip starts the sheet's request a beat
    // before the tap opens it.
    void warmGames() => ref
        .read(explorerGamesPrefetchProvider)
        .warmNow(
          explorerGamesTotalsQuery(
            fen: currentFen,
            moves: exploredMoves,
            filters: filters,
          ),
        );

    void openGames() {
      showPositionGamesSheet(
        context,
        fen: currentFen,
        moves: exploredMoves,
        // No per-move UCI: all games that reached this explorer position.
        filters: filters,
        title: 'Games for $moveNumberLabel∑',
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 10.sp),
      child: Row(
        children: [
          Expanded(
            flex: _kMoveColumnFlex,
            child: Row(
              children: [
                Text(
                  moveNumberLabel,
                  style: TextStyle(
                    color: context.colors.textSecondary,
                    fontSize: 12.f,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(width: 4.w),
                Expanded(
                  child: Text(
                    '∑',
                    style: TextStyle(
                      color: context.colors.textPrimary,
                      fontSize: 14.f,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: _kColumnGap.sp),
          Expanded(
            flex: _kResultsColumnFlex,
            child: _StatisticsBar(
              whiteRate: summary.whiteRate,
              drawRate: summary.drawRate,
              blackRate: summary.blackRate,
            ),
          ),
          SizedBox(width: _kColumnGap.sp),
          Expanded(
            flex: _kGamesColumnFlex,
            child: Align(
              alignment: Alignment.centerRight,
              child: Tooltip(
                    message: 'Games',
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTapDown: (_) => warmGames(),
                        onTap: openGames,
                        borderRadius: BorderRadius.circular(20.br),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 8.w,
                            vertical: 4.h,
                          ),
                          decoration: BoxDecoration(
                            color: kPrimaryColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20.br),
                            border: Border.all(
                              color: kPrimaryColor.withValues(alpha: 0.45),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Flexible(
                                child: Text(
                                  summary.formattedTotal,
                                  textAlign: TextAlign.right,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: context.colors.accentText,
                                    fontSize: 12.f,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              SizedBox(width: 4.w),
                              Icon(
                                Icons.list_alt_rounded,
                                color: context.colors.accentText,
                                size: 15.ic,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                  .animate(onPlay: (c) => c.repeat(reverse: true))
                  .scaleXY(
                    begin: 1.0,
                    end: 1.04,
                    duration: 1200.ms,
                    curve: Curves.easeInOut,
                  ),
            ),
          ),
          SizedBox(width: _kColumnGap.sp),
          Expanded(
            flex: _kLastColumnFlex,
            child: Text(
              _formatLastPlayed(summary.lastPlayed),
              textAlign: TextAlign.right,
              style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 12.f,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shimmering skeleton row shown during first load / position change. Mirrors
/// the real [ExplorerMoveRow] column geometry so swapping in live data
/// causes no layout shift; the wrapping [Skeletonizer] paints the grey shimmer
/// over these leaves.
class _MoveStatisticsSkeletonRow extends StatelessWidget {
  const _MoveStatisticsSkeletonRow({required this.seed});

  final int seed;

  @override
  Widget build(BuildContext context) {
    const sans = ['Nf3', 'e4', 'Bb5', 'd4', 'c4', 'Nc3', 'Bc4'];
    const counts = ['1.2M', '430k', '88k', '21k', '9.4k', '3.1k', '740'];

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 10.sp),
      child: Row(
        children: [
          Expanded(
            flex: _kMoveColumnFlex,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '12.',
                    style: TextStyle(fontSize: 12.f, fontWeight: FontWeight.w500),
                  ),
                  SizedBox(width: 4.w),
                  Text(
                    sans[seed % sans.length],
                    style: TextStyle(fontSize: 14.f, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(width: _kColumnGap.sp),
          Expanded(
            flex: _kResultsColumnFlex,
            child: Container(
              height: 14.h,
              decoration: BoxDecoration(
                color: context.colors.textPrimary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16.br),
              ),
            ),
          ),
          SizedBox(width: _kColumnGap.sp),
          Expanded(
            flex: _kGamesColumnFlex,
            child: Text(
              counts[seed % counts.length],
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12.f, fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(width: _kColumnGap.sp),
          Expanded(
            flex: _kLastColumnFlex,
            child: Text(
              '2024',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12.f),
            ),
          ),
        ],
      ),
    );
  }
}

/// Individual row showing move statistics: the move, its W/D/L bar, the
/// games chip and when it was last played.
///
/// Public so the Learn page's live demos show the same row. Its build reads
/// only the board settings (figurines, piece set); the games chip, the
/// long-press menu and [onTap] fetch or navigate only when used.
class ExplorerMoveRow extends ConsumerWidget {
  const ExplorerMoveRow({
    super.key,
    required this.aggregate,
    required this.currentFen,
    required this.exploredMoves,
    required this.filters,
    required this.onTap,
    this.startingFen,
  });

  final MoveAggregate aggregate;
  final String currentFen;
  final List<String> exploredMoves;
  final GamebaseFilters filters;
  final VoidCallback onTap;

  /// Where [exploredMoves] start; a Board Editor setup pins as a bare FEN.
  final String? startingFen;

  /// Long-press: play the move, see its games, or pin the position it leads
  /// to. The row lifts on a plate of the panel surface so it reads over the
  /// menu's veil.
  void _showMenu(
    BuildContext context,
    WidgetRef ref, {
    required String moveLabel,
    required VoidCallback openGames,
  }) {
    final (_, nextFen) = uciToSanAndFen(aggregate.uci, currentFen);
    final player =
        filters.selectedPlayers.length == 1
            ? filters.selectedPlayers.first
            : null;
    final draft =
        nextFen == null
            ? null
            : spacePositionDraft(
              fen: nextFen,
              ucis: [...exploredMoves, aggregate.uci],
              startingFen: startingFen,
              player: player,
            );
    final surface = context.colors.surface;
    showLibraryContextMenu(
      context: context,
      previewBuilder:
          (_) => MenuPreviewSurface(
            color: surface,
            outset: EdgeInsets.zero,
            borderRadius: BorderRadius.circular(10.br),
            child: ExplorerMoveRow(
              aggregate: aggregate,
              currentFen: currentFen,
              exploredMoves: exploredMoves,
              filters: filters,
              startingFen: startingFen,
              onTap: () {},
            ),
          ),
      onPreviewTap: onTap,
      actions: [
        LibraryMenuAction(
          icon: Icons.play_arrow_rounded,
          label: 'Play $moveLabel',
          onSelected: onTap,
        ),
        LibraryMenuAction(
          icon: Icons.list_alt_rounded,
          label: 'Show games',
          onSelected: openGames,
        ),
        if (draft != null)
          labeledSpaceMenuAction(
            context: context,
            ref: ref,
            draft: draft,
            addLabel: 'Add position to My Space',
            removeLabel: 'Remove position from My Space',
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (sanMove, _) = uciToSanAndFen(aggregate.uci, currentFen);
    final moveNumberLabel = explorerMoveNumberLabelFromFen(currentFen);

    final useFigurine = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.useFigurine ?? const BoardSettingsNew().useFigurine,
      ),
    );
    final pieceAssets = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.pieceAssets ?? const BoardSettingsNew().pieceAssets,
      ),
    );

    final moveStyle = TextStyle(
      color: context.colors.textPrimary,
      fontSize: 14.f,
      fontWeight: FontWeight.w500,
    );

    // The finger landing on the chip (or the long-press menu opening) starts
    // the sheet's request a beat before the tap that opens it.
    void warmGames() => ref
        .read(explorerGamesPrefetchProvider)
        .warmNow(
          GamebasePositionGamesQuery.sheetPage(
            fen: currentFen,
            filters: filters,
            moves: exploredMoves,
            uci: aggregate.uci,
          ),
        );

    void openGames() {
      showPositionGamesSheet(
        context,
        fen: currentFen,
        moves: exploredMoves,
        uci: aggregate.uci,
        filters: filters,
        title: 'Games for $moveNumberLabel$sanMove',
      );
    }

    return InkWell(
      onTap: onTap,
      onLongPress: () {
        warmGames();
        _showMenu(
          context,
          ref,
          moveLabel: '$moveNumberLabel$sanMove',
          openGames: openGames,
        );
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 10.sp),
        child: Row(
          children: [
            // Move name
            Expanded(
              flex: _kMoveColumnFlex,
              child: Row(
                children: [
                  Text(
                    moveNumberLabel,
                    style: TextStyle(
                      color: context.colors.textSecondary,
                      fontSize: 12.f,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SizedBox(width: 4.w),
                  Expanded(
                    child:
                        useFigurine
                            ? RichText(
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              text: TextSpan(
                                children: buildFigurineSpans(
                                  text: sanMove,
                                  pieceAssets: pieceAssets,
                                  style: moveStyle,
                                  pieceSize: 16.f,
                                ),
                              ),
                            )
                            : Text(
                              sanMove,
                              style: moveStyle,
                              overflow: TextOverflow.ellipsis,
                            ),
                  ),
                ],
              ),
            ),
            SizedBox(width: _kColumnGap.sp),
            // Statistics bar
            Expanded(
              flex: _kResultsColumnFlex,
              child: _StatisticsBar(
                whiteRate: aggregate.whiteWinRate,
                drawRate: aggregate.drawRate,
                blackRate: aggregate.blackWinRate,
              ),
            ),
            SizedBox(width: _kColumnGap.sp),
            Expanded(
              flex: _kGamesColumnFlex,
              child: Align(
                alignment: Alignment.centerRight,
                child: Tooltip(
                      message: 'Games',
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTapDown: (_) => warmGames(),
                          onTap: openGames,
                          borderRadius: BorderRadius.circular(20.br),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 8.w,
                              vertical: 4.h,
                            ),
                            decoration: BoxDecoration(
                              color: kPrimaryColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(20.br),
                              border: Border.all(
                                color: kPrimaryColor.withValues(alpha: 0.45),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Flexible(
                                  child: Text(
                                    aggregate.formattedTotal,
                                    textAlign: TextAlign.right,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: context.colors.accentText,
                                      fontSize: 12.f,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                SizedBox(width: 4.w),
                                Icon(
                                  Icons.list_alt_rounded,
                                  color: context.colors.accentText,
                                  size: 15.ic,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                    .animate(onPlay: (c) => c.repeat(reverse: true))
                    .scaleXY(
                      begin: 1.0,
                      end: 1.04,
                      duration: 1200.ms,
                      curve: Curves.easeInOut,
                    ),
              ),
            ),
            SizedBox(width: _kColumnGap.sp),
            Expanded(
              flex: _kLastColumnFlex,
              child: Text(
                _formatLastPlayed(aggregate.lastPlayed),
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: context.colors.textSecondary,
                  fontSize: 12.f,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatLastPlayed(DateTime? date) {
  if (date == null) return '—';
  return DateFormat('MMM yyyy').format(date);
}

/// Convert UCI move notation to SAN (Standard Algebraic Notation) for display.
String uciToSan(String uci, String fen) {
  try {
    final position = Chess.fromSetup(Setup.parseFen(fen));

    final from = Square.fromName(uci.substring(0, 2));
    final to = Square.fromName(uci.substring(2, 4));
    Role? promotion;
    if (uci.length > 4) {
      promotion = Role.fromChar(uci[4]);
    }

    final move = NormalMove(from: from, to: to, promotion: promotion);
    final result = position.makeSan(move);
    return result.$2;
  } catch (_) {
    return uci;
  }
}

int _fullMoveNumberFromFen(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.length < 6) return 1;
  return int.tryParse(parts[5]) ?? 1;
}

/// Move-number prefix shown before SAN (and the ∑ summary) in the explorer
/// move table: `12.` when White to move, `12...` when Black to move.
///
/// Public so pure-logic tests can lock the SUM-row / move-row label contract.
String explorerMoveNumberLabelFromFen(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  final isWhite = parts.length < 2 || parts[1] == 'w';
  final fullMove = _fullMoveNumberFromFen(fen);
  return isWhite ? '$fullMove.' : '$fullMove...';
}

/// Like [uciToSan] but also returns the resulting FEN after the move.
/// Returns `(san, resultingFen)`. `resultingFen` is null on parse failure.
(String san, String? resultingFen) uciToSanAndFen(String uci, String fen) {
  try {
    final position = Chess.fromSetup(Setup.parseFen(fen));

    final from = Square.fromName(uci.substring(0, 2));
    final to = Square.fromName(uci.substring(2, 4));
    Role? promotion;
    if (uci.length > 4) {
      promotion = Role.fromChar(uci[4]);
    }

    final move = NormalMove(from: from, to: to, promotion: promotion);
    final result = position.makeSan(move);
    // result.$1 is the new Position, result.$2 is the SAN string
    return (result.$2, result.$1.fen);
  } catch (_) {
    return (uci, null);
  }
}

/// Horizontal bar showing win/draw/loss distribution.
class _StatisticsBar extends StatelessWidget {
  const _StatisticsBar({
    required this.whiteRate,
    required this.drawRate,
    required this.blackRate,
  });

  final double whiteRate;
  final double drawRate;
  final double blackRate;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16.br),
      child: SizedBox(
        height: 16.h,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final segments = _scoreSegments();
            if (segments.isEmpty || constraints.maxWidth <= 0) {
              return const SizedBox.shrink();
            }

            final widths = _scoreSegmentWidths(
              segments,
              constraints.maxWidth,
              minimumLabelWidth: 28.w,
            );

            return Row(
              children: [
                for (var i = 0; i < segments.length; i++)
                  SizedBox(
                    width: widths[i],
                    child: _ScoreSegment(segment: segments[i]),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<_ScoreSegmentData> _scoreSegments() {
    return [
      if (whiteRate > 0)
        _ScoreSegmentData(
          rate: whiteRate,
          label: _formatScorePercent(whiteRate),
          backgroundColor: kMoveStatWhiteColor,
          textColor: kMoveStatBlackColor,
        ),
      if (drawRate > 0)
        _ScoreSegmentData(
          rate: drawRate,
          label: _formatScorePercent(drawRate),
          backgroundColor: kMoveStatDrawColor,
          textColor: kMoveStatWhiteColor,
        ),
      if (blackRate > 0)
        _ScoreSegmentData(
          rate: blackRate,
          label: _formatScorePercent(blackRate),
          backgroundColor: kMoveStatBlackColor,
          textColor: kMoveStatWhiteColor,
        ),
    ];
  }
}

class _ScoreSegment extends StatelessWidget {
  const _ScoreSegment({required this.segment});

  final _ScoreSegmentData segment;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: segment.backgroundColor,
      alignment: Alignment.center,
      padding: EdgeInsets.symmetric(horizontal: 1.w),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          segment.label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: segment.textColor,
            fontSize: 10.f,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ScoreSegmentData {
  const _ScoreSegmentData({
    required this.rate,
    required this.label,
    required this.backgroundColor,
    required this.textColor,
  });

  final double rate;
  final String label;
  final Color backgroundColor;
  final Color textColor;
}

String _formatScorePercent(double rate) =>
    '${(rate * 100).toStringAsFixed(0)}%';

List<double> _scoreSegmentWidths(
  List<_ScoreSegmentData> segments,
  double availableWidth, {
  required double minimumLabelWidth,
}) {
  if (segments.isEmpty || availableWidth <= 0) return const [];

  final safeMinimum = minimumLabelWidth.clamp(
    0.0,
    availableWidth / segments.length,
  );
  final totalRate = segments.fold<double>(
    0,
    (sum, segment) => sum + segment.rate,
  );
  final remainingWidth = availableWidth - (safeMinimum * segments.length);

  if (remainingWidth <= 0 || totalRate <= 0) {
    return List<double>.filled(
      segments.length,
      availableWidth / segments.length,
    );
  }

  final widths = <double>[
    for (final segment in segments)
      safeMinimum + (remainingWidth * (segment.rate / totalRate)),
  ];

  // Remove any sub-pixel drift so the row fills the clipped bar exactly.
  final drift =
      availableWidth - widths.fold<double>(0, (sum, width) => sum + width);
  widths[widths.length - 1] += drift;
  return widths;
}
