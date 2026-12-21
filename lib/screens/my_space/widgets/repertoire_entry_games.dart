import 'dart:math' as math;

import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show GameCardChessboard;
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoveryAction, DiscoverySectionHeader, DiscoveryType, discoveryType;
import 'package:chessever2/screens/gamebase/widgets/position_games_sheet.dart'
    show showPositionGamesSheet;
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart'
    show RepertoireSmartEventGames;
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_premium_gate.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_position_games.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show SearchHeaderMetrics;
import 'package:dartchess/dartchess.dart' show Move, Side;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Whether Repertoire feeds are answered by ECO code alone, by a server
/// without the position feed ([GameRepository.repertoireRpcsMissing]). The
/// widget rebuilds when a read finds out either way
/// ([repertoireRpcsMissingProvider]); [filter] and [match] name the feed
/// asking.
bool repertoireFeedIsEcoOnly(
  WidgetRef ref, {
  required GameFilter filter,
  required RepertoireMatch match,
}) => ref.watch(repertoireRpcsMissingProvider);

/// Whether one entry's games are read from Gamebase in place of the feed.
///
/// An entry matched by its position only (a saved position: [historyFen]
/// set, no ECO code to fall back on) would list nothing on a server that
/// answers by ECO code alone ([repertoireFeedIsEcoOnly]), so its games come
/// from Gamebase's own list for that position. An opening keeps the feed,
/// read by its ECO code.
bool repertoireEntryReadsArchive(
  WidgetRef ref, {
  required GameFilter filter,
  required RepertoireMatch match,
  required String? historyFen,
}) {
  if (historyFen == null || match.fallbackEcoCodes.isNotEmpty) return false;
  return repertoireFeedIsEcoOnly(ref, filter: filter, match: match);
}

/// One saved opening's or position's games: the entry named over the list
/// (its board, as its saved card draws it), then the Repertoire feed read
/// for that entry alone, Live first and then by day.
///
/// An entry with a position ([historyFen]) ends in the way to every game
/// Gamebase holds for it, and reads that list itself when the server has no
/// position feed ([repertoireEntryReadsArchive]).
class RepertoireEntryGames extends ConsumerWidget {
  const RepertoireEntryGames({
    super.key,
    required this.title,
    required this.match,
    required this.filter,
    required this.onClose,
    this.onRemove,
    this.caption,
    this.boardFen,
    this.lastMove,
    this.historyFen,
    this.active = true,
    this.premiumGated = true,
  });

  final String title;

  /// Under the title, as on the saved card: "B90 · After 6.Be3".
  final String? caption;

  /// The entry's position and the move that reached it, for the board.
  final String? boardFen;
  final Move? lastMove;

  /// What this entry's games are matched by, never the whole repertoire's.
  final RepertoireMatch match;

  /// The position Gamebase is asked by. Null for an opening matched by ECO
  /// code, which has no position to ask by.
  final String? historyFen;

  /// The reader's view controls, shared with the whole repertoire's feed.
  final GameFilter filter;

  /// False while the view is kept but not seen ([RepertoireSmartEventGames
  /// .active]).
  final bool active;

  /// Every Repertoire game is Premium, an opening's and a position's: without
  /// it the feed is a preview ([RepertoireSmartEventGames.premiumGated]),
  /// and Gamebase's list and its older games ask before a game opens.
  final bool premiumGated;

  /// Leaves the entry: back to the whole repertoire.
  final VoidCallback onClose;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = historyFen;
    final archive = repertoireEntryReadsArchive(
      ref,
      filter: filter,
      match: match,
      historyFen: history,
    );
    return Column(
      children: [
        _EntryStrip(
          title: title,
          caption: caption,
          boardFen: boardFen,
          lastMove: lastMove,
          onClose: onClose,
          onRemove: onRemove,
        ),
        Expanded(
          child: archive
              ? RepertoirePositionGames(
                  key: const ValueKey('repertoire_entry_archive'),
                  fen: history!,
                  filter: filter,
                  premiumGated: premiumGated,
                  // A pull asks the position feed again: answered, this
                  // view goes back to it.
                  feedMatch: match,
                )
              : RepertoireSmartEventGames(
                  key: const ValueKey('repertoire_entry_feed'),
                  filter: filter,
                  match: match,
                  replayFens: [?boardFen],
                  active: active,
                  premiumGated: premiumGated,
                  emptyMessage: history == null
                      ? 'No recent games in this opening yet.'
                      : 'No recent games here yet.',
                  footer: history == null
                      ? null
                      : RepertoireOlderGames(
                          fen: history,
                          premiumGated: premiumGated,
                        ),
                ),
        ),
      ],
    );
  }
}

/// The entry over its games: board, name and where the line stops, and the
/// way out at the row's end.
class _EntryStrip extends StatelessWidget {
  const _EntryStrip({
    required this.title,
    required this.onClose,
    this.onRemove,
    this.caption,
    this.boardFen,
    this.lastMove,
  });

  final String title;
  final String? caption;
  final String? boardFen;
  final Move? lastMove;
  final VoidCallback onClose;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final gutter = SearchHeaderMetrics.gutter;
    final line = caption;
    return Padding(
      key: const ValueKey('repertoire_entry_strip'),
      padding: EdgeInsetsDirectional.fromSTEB(gutter, 0, 0, 12.h),
      child: Row(
        children: [
          if (boardFen case final fen?) ...[
            ExcludeSemantics(
              child: GameCardChessboard(
                fen: fen,
                lastMove: lastMove,
                boardSize: 44.sp,
                orientation: Side.white,
                showCoordinates: false,
                animateEnding: false,
                grounded: false,
              ),
            ),
            SizedBox(width: 12.w),
          ],
          Expanded(
            child: Semantics(
              container: true,
              header: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: discoveryType(context, DiscoveryType.body),
                  ),
                  if (line != null && line.isNotEmpty) ...[
                    SizedBox(height: 2.h),
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: discoveryType(context, DiscoveryType.meta),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: 4.w,
              end: math.max(0.0, gutter - SearchHeaderMetrics.trailingReach),
            ),
            child: IconButton(
              tooltip: onRemove == null ? 'Close' : 'Remove saved entry',
              iconSize: 22.sp,
              color: context.colors.textPrimary,
              icon: Icon(
                onRemove == null ? Icons.close_rounded : Icons.delete_outline,
              ),
              onPressed: onRemove ?? onClose,
            ),
          ),
        ],
      ),
    );
  }
}

/// Under an entry's last day: the way to every game Gamebase holds for its
/// position, in the Explorer's own games sheet. A section head as Discovery
/// writes one, its action at the row's end. Gated ([premiumGated]), it asks
/// for Premium before the sheet opens: the sheet's games open on the board.
class RepertoireOlderGames extends ConsumerWidget {
  const RepertoireOlderGames({
    super.key,
    required this.fen,
    this.premiumGated = true,
  });

  final String fen;

  /// See [RepertoireEntryGames.premiumGated].
  final bool premiumGated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> open() async {
      if (premiumGated &&
          !await askRepertoireGameAccess(
            context,
            ref,
            kRepertoireOlderGamesFeature,
          )) {
        return;
      }
      if (!context.mounted) return;
      await showPositionGamesSheet(
        context,
        fen: fen,
        title: 'All games',
        useFenEndpoint: true,
      );
    }

    return Padding(
      key: const ValueKey('repertoire_older_games'),
      padding: EdgeInsets.only(top: 4.h, bottom: 8.h),
      child: DiscoverySectionHeader(
        title: 'Older games',
        gutter: 0,
        onTitleTap: open,
        trailing: DiscoveryAction(
          label: 'All games',
          arrow: true,
          semanticsLabel: 'All games that reached this position',
          onTap: open,
        ),
      ),
    );
  }
}

/// Under the whole repertoire's last day when it holds saved positions. The
/// feed reaches a position's games only as far back as the server indexed
/// them; each position's own page ends in every game Gamebase holds for it
/// ([RepertoireOlderGames]). This leads to the saved list, where each
/// position opens. The same head as [RepertoireOlderGames].
class RepertoireUnionOlderGames extends StatelessWidget {
  const RepertoireUnionOlderGames({super.key, required this.onOpenList});

  /// Shows the saved list.
  final VoidCallback onOpenList;

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('repertoire_union_older_games'),
    padding: EdgeInsets.only(top: 4.h, bottom: 8.h),
    child: DiscoverySectionHeader(
      title: 'Older games',
      gutter: 0,
      onTitleTap: onOpenList,
      trailing: DiscoveryAction(
        label: 'Your positions',
        arrow: true,
        semanticsLabel: 'Older games, from each of your saved positions',
        onTap: onOpenList,
      ),
    ),
  );
}
