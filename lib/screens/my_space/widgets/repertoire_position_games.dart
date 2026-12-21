import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart'
    show GameRepository, gameRepositoryProvider, repertoireRpcsMissingProvider;
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoverySectionHeader;
import 'package:chessever2/screens/gamebase/models/gamebase_game.dart'
    show TimeControl;
import 'package:chessever2/screens/gamebase/widgets/position_games_sheet.dart'
    show mapGamebasePreviewToTourModel, openGamebaseGame;
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/library/widgets/library_game_card.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_premium_gate.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/logger/logger.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/generic_error_widget.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show SearchHeaderMetrics;
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Every game Gamebase holds that reached [fen] and matches [filter], twenty at a
/// time: one saved position's games where the server has no position feed,
/// in the place that feed would stand
/// ([repertoireEntryReadsArchive]).
///
/// The cards, their gaps and their hold menu are the Explorer's games
/// sheet's ([PositionGamesSheet]); a tap opens the board at the position,
/// after the paywall for a reader without Premium ([premiumGated]).
class RepertoirePositionGames extends ConsumerStatefulWidget {
  const RepertoirePositionGames({
    super.key,
    required this.fen,
    required this.filter,
    this.feedMatch,
    this.premiumGated = true,
  });

  final String fen;
  final GameFilter filter;

  /// A Repertoire game is Premium: without access, opening one (a tap, the
  /// lifted card, the menu's Open game) asks first, with the watch-an-ad
  /// choice ([askRepertoireGameAccess]). The list itself stays readable.
  final bool premiumGated;

  /// The position feed's match for this position, when the list stands in
  /// for that feed. A pull to refresh then asks the feed again
  /// ([GameRepository.retryRepertoireRpcs]): once a server answers it,
  /// every Repertoire view that watches [repertoireRpcsMissingProvider]
  /// goes back to the feed.
  final RepertoireMatch? feedMatch;

  @override
  ConsumerState<RepertoirePositionGames> createState() =>
      _RepertoirePositionGamesState();
}

class _RepertoirePositionGamesState
    extends ConsumerState<RepertoirePositionGames> {
  static const _pageSize = 20;

  /// The rows on screen. Replaced, never edited in place: a tap hands the
  /// list it saw to the board.
  List<GamesTourModel> _games = const [];

  /// Nothing has answered yet: the skeleton stands in for the list.
  bool _firstLoad = true;

  /// The first page is being read (the first time, a retry or a pull):
  /// later pages wait for it.
  bool _readingFirst = false;

  /// The first page failed with nothing to show in its place.
  Object? _firstError;

  bool _loadingMore = false;

  /// A later page failed: the rows stay and the list's last row offers the
  /// page again.
  Object? _pageError;
  bool _hasMore = false;
  int _nextPage = 0;

  /// The position's total, when the server counted it exactly.
  int? _total;

  /// Bumped by every first-page read; an answer for an older one is dropped.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _loadFirst();
  }

  @override
  void didUpdateWidget(covariant RepertoirePositionGames oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fen != widget.fen || oldWidget.filter != widget.filter) {
      _games = const [];
      _hasMore = false;
      _total = null;
      _loadFirst();
    }
  }

  Future<GamebaseSearchQueryResponse> _read(int page) async {
    final filter = widget.filter;
    final sort = filter.sorts.firstOrNull;
    final result = await ref
        .read(gamebaseRepositoryProvider)
        .getFenPositionGames(
          fen: widget.fen,
          timeControl: switch (filter.timeControl) {
            GameTimeControlFilter.all => null,
            GameTimeControlFilter.classical => TimeControl.classical,
            GameTimeControlFilter.rapid => TimeControl.rapid,
            GameTimeControlFilter.blitz => TimeControl.blitz,
          },
          minRating: filter.minRating > GameFilter.defaultMinRating
              ? filter.minRating
              : null,
          maxRating: filter.maxRating < GameFilter.absoluteMaxRating
              ? filter.maxRating
              : null,
          sortBy: sort?.field ?? GamebaseSortField.date,
          sortDirection: sort?.direction ?? GamebaseSortDirection.desc,
          pageNumber: page,
          pageSize: _pageSize,
        );
    if (result.status != 'success') {
      throw const FormatException('Position games were not confirmed');
    }
    return result;
  }

  /// Finished games only. An archive row with no result would draw as a
  /// game in play, which Gamebase never holds.
  static Iterable<GamesTourModel> _rows(
    GamebaseSearchQueryResponse page,
  ) sync* {
    for (final row in page.data) {
      final id = row['id'];
      if (id is! String || id.isEmpty) continue;
      if (!const {'W', 'B', 'D'}.contains(row['result'])) continue;
      yield mapGamebasePreviewToTourModel(row);
    }
  }

  /// The first page. A pull ([fromPull]) leaves the list as it is until the
  /// answer lands, and says a failure in a snack instead of taking the rows
  /// away; the first read and a retry show the skeleton meanwhile.
  Future<void> _loadFirst({bool fromPull = false}) async {
    final generation = ++_generation;
    setState(() {
      _readingFirst = true;
      _firstError = null;
      _pageError = null;
      // A page still on the wire belongs to the rows being replaced; its
      // answer is dropped when it lands.
      _loadingMore = false;
      if (!fromPull) _firstLoad = true;
    });
    try {
      final page = await _read(0);
      if (!mounted || generation != _generation) return;
      final byId = <String, GamesTourModel>{};
      for (final game in _rows(page)) {
        byId.putIfAbsent(game.gameId, () => game);
      }
      setState(() {
        _games = List.unmodifiable(byId.values);
        _hasMore = page.metadata.hasMore && page.data.isNotEmpty;
        _nextPage = 1;
        _total = page.metadata.totalCountIsEstimate
            ? null
            : page.metadata.totalCount;
        _firstLoad = false;
        _readingFirst = false;
      });
    } catch (error, stack) {
      talker.handle(error, stack);
      if (!mounted || generation != _generation) return;
      setState(() {
        _firstLoad = false;
        _readingFirst = false;
        if (!fromPull) _firstError = error;
      });
      if (fromPull) {
        showAppSnack(
          context,
          userFacingError(error, fallback: 'Couldn’t refresh these games.'),
          tone: AppSnackTone.danger,
        );
      }
    }
  }

  /// A pull: the list's first page again, and, beside it, the position feed
  /// asked once more even within its hold ([feedMatch]). Whatever that read
  /// says is the repository's to record; its failure is not this list's.
  Future<void> _pull() async {
    final match = widget.feedMatch;
    if (match == null) return _loadFirst(fromPull: true);
    GameRepository.retryRepertoireRpcs();
    final repository = ref.read(gameRepositoryProvider);
    Future<void> askFeed() async {
      try {
        await repository.getCurrentSmartEventDay(repertoire: match);
      } catch (error, stack) {
        talker.handle(error, stack);
      }
    }

    await Future.wait([_loadFirst(fromPull: true), askFeed()]);
  }

  Future<void> _loadMore() async {
    if (_readingFirst || _loadingMore || !_hasMore) return;
    final generation = _generation;
    final number = _nextPage;
    setState(() {
      _loadingMore = true;
      _pageError = null;
    });
    try {
      final page = await _read(number);
      if (!mounted || generation != _generation) return;
      final byId = {for (final game in _games) game.gameId: game};
      for (final game in _rows(page)) {
        byId.putIfAbsent(game.gameId, () => game);
      }
      setState(() {
        _games = List.unmodifiable(byId.values);
        _hasMore = page.metadata.hasMore && page.data.isNotEmpty;
        _nextPage = number + 1;
        _loadingMore = false;
      });
    } catch (error, stack) {
      talker.handle(error, stack);
      if (!mounted || generation != _generation) return;
      setState(() {
        _pageError = error;
        _loadingMore = false;
      });
    }
  }

  Widget _card(
    GamesTourModel game, {
    VoidCallback? onTap,
    VoidCallback? hold,
  }) => LibraryGameCard(
    game: game,
    eventName: game.tourSlug,
    footerTitle: game.openingName?.trim() ?? '',
    eco: game.eco,
    date: game.lastMoveTime,
    onTap: onTap ?? () {},
    onLongPress: hold,
  );

  /// The Explorer's games sheet's menu for the same card: open it, or pin
  /// it to My Space.
  void _showGameActions(
    BuildContext cardContext,
    GamesTourModel game,
    VoidCallback open,
  ) {
    showLibraryContextMenu(
      context: cardContext,
      previewBuilder: (_) => _card(game),
      onPreviewTap: open,
      actions: _gameActions(cardContext, game, open),
    );
  }

  List<LibraryMenuAction> _gameActions(
    BuildContext context,
    GamesTourModel game,
    VoidCallback open,
  ) {
    final draft = gameSpaceShortcutDraft(game);
    return [
      LibraryMenuAction(
        icon: Icons.open_in_new_rounded,
        label: 'Open game',
        onSelected: open,
      ),
      if (draft != null)
        spaceMenuAction(context: context, ref: ref, draft: draft),
    ];
  }

  Widget _game(
    BuildContext context,
    int at,
    List<GamesTourModel> games,
    GamesListViewMode mode,
  ) {
    final game = games[at];
    Future<void> open() async {
      if (widget.premiumGated &&
          !await askRepertoireGameAccess(
            context,
            ref,
            kRepertoireGameTapFeature,
          )) {
        return;
      }
      if (!context.mounted) return;
      await openGamebaseGame(context, ref, game, games, at, widget.fen);
    }

    if (mode == GamesListViewMode.gamesCard) {
      return Builder(
        builder: (cardContext) => _card(
          game,
          onTap: open,
          hold: () => _showGameActions(cardContext, game, open),
        ),
      );
    }
    // Some Gamebase previews omit the final board; show the queried position
    // instead of the initial board (or starting the wrong game on tap).
    final preview = game.fen == null ? game.copyWith(fen: widget.fen) : game;
    List<LibraryMenuAction> menu(BuildContext context) =>
        _gameActions(context, game, open);
    return mode == GamesListViewMode.chessBoardGrid
        ? GridChessBoardFromFENNew(
            gamesTourModel: preview,
            onChanged: open,
            pinnedIds: const [],
            onPinToggle: (_) {},
            showPin: false,
            allowStockfishFallback: false,
            playerProfileDataSource: PlayerProfileDataSource.twic,
            menuActions: menu,
          )
        : ChessBoardFromFENNew(
            gamesTourModel: preview,
            onChanged: open,
            pinnedIds: const [],
            onPinToggle: (_) {},
            showPin: false,
            allowStockfishFallback: false,
            playerProfileDataSource: PlayerProfileDataSource.twic,
            menuActions: menu,
          );
  }

  @override
  Widget build(BuildContext context) {
    final gutter = SearchHeaderMetrics.gutter;
    final end = 20.h + MediaQuery.viewPaddingOf(context).bottom;
    final padding = EdgeInsets.fromLTRB(gutter, 0, gutter, end);
    final mode = ref.watch(gamesListViewModeProvider);

    if (_firstLoad) return _Skeleton(padding: padding, card: _card);
    if (_firstError case final error? when _games.isEmpty) {
      return GenericErrorWidget(
        key: const ValueKey('repertoire_archive_error'),
        message: userFacingError(error),
        onRetry: _loadFirst,
      );
    }

    final games = _games;
    final colors = context.colors;
    final generation = _generation;
    final gap = 12.w;
    final columns = mode == GamesListViewMode.chessBoardGrid
        ? ResponsiveHelper.columnsForWidth(
            MediaQuery.sizeOf(
                  context,
                ).width.clamp(0, ResponsiveHelper.contentMaxWidth) -
                padding.horizontal,
            minItemWidth: 220,
            spacing: gap,
            minColumns: 2,
            maxColumns: 4,
          )
        : 1;
    final rows = (games.length + columns - 1) ~/ columns;
    // Head, rows, then one last row while there is more to say: the next
    // page loading, a page that failed, or a list with nothing in it.
    final last = games.isEmpty || _hasMore || _pageError != null;
    return RefreshIndicator(
      color: colors.accentText,
      backgroundColor: colors.surface,
      onRefresh: _pull,
      child: ListView.builder(
        key: PageStorageKey((widget.fen, widget.filter, mode)),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: padding,
        itemCount: (games.isEmpty ? 0 : rows + 1) + (last ? 1 : 0),
        itemBuilder: (context, index) {
          if (games.isEmpty) {
            return _Note(
              widget.filter.activeFilterCount > 0
                  ? 'No games match these filters.'
                  : 'No games have reached this position yet.',
            );
          }
          if (index == 0) {
            return Padding(
              padding: EdgeInsets.only(bottom: 4.h),
              child: DiscoverySectionHeader(
                title: 'All games',
                count: _total,
                gutter: 0,
              ),
            );
          }
          if (index - 1 == rows) {
            if (_pageError case final error?) {
              return _Note(
                userFacingError(error, fallback: 'Couldn’t load more games.'),
                onRetry: _loadMore,
              );
            }
            // The next page loads as the list's end comes into reach.
            if (!_loadingMore) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted &&
                    generation == _generation &&
                    _pageError == null) {
                  _loadMore();
                }
              });
            }
            return Padding(
              padding: EdgeInsets.symmetric(vertical: 16.h),
              child: Center(
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            );
          }
          final start = (index - 1) * columns;
          return Padding(
            padding: EdgeInsets.only(bottom: 12.h),
            child: columns == 1
                ? _game(context, start, games, mode)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: gap,
                    children: List.generate(columns, (offset) {
                      final at = start + offset;
                      return Expanded(
                        child: at < games.length
                            ? _game(context, at, games, mode)
                            : const SizedBox.shrink(),
                      );
                    }),
                  ),
          );
        },
      ),
    );
  }
}

/// The list before its first answer: the cards themselves as bones, at the
/// list's own padding and gaps, so the games land where the bones stood.
class _Skeleton extends StatelessWidget {
  const _Skeleton({required this.padding, required this.card});

  final EdgeInsets padding;
  final Widget Function(GamesTourModel game) card;

  static final _bone = mapGamebasePreviewToTourModel(const {
    'id': 'repertoire-archive-bone',
    'white': 'Player name',
    'black': 'Player name',
    'whiteElo': 2600,
    'blackElo': 2600,
    'result': 'D',
    'eco': 'B90',
    'event': 'Tournament name',
    'date': '2026-01-01',
  });

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ListView(
      key: const ValueKey('repertoire_archive_loading'),
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      children: [
        // The section head itself, unseen: its row is held at the head's
        // own height at any text size, so the first card does not move.
        Padding(
          padding: EdgeInsets.only(bottom: 4.h),
          child: const Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: DiscoverySectionHeader(title: 'All games', gutter: 0),
          ),
        ),
        for (var i = 0; i < 8; i++)
          Padding(
            padding: EdgeInsets.only(bottom: 12.h),
            child: SkeletonWidget(ignoreContainers: true, child: card(_bone)),
          ),
      ],
    ),
  );
}

/// One quiet line as the list's last row, with the way on when there is one.
class _Note extends StatelessWidget {
  const _Note(this.text, {this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(8.w, 20.h, 8.w, 12.h),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppTypography.textSmMedium.copyWith(
              color: colors.textSecondary,
            ),
          ),
          if (onRetry case final retry?)
            TextButton(
              onPressed: retry,
              style: TextButton.styleFrom(
                foregroundColor: colors.accentText,
                minimumSize: const Size(64, 44),
                textStyle: AppTypography.textSmBold,
              ),
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}
