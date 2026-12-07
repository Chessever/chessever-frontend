import 'dart:math' as math;

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/gamebase/widgets/position_games_sheet.dart'
    show mapGamebasePreviewToTourModel, openGamebaseGame;
import 'package:chessever2/screens/library/widgets/library_game_card.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show GameCardChessboard;
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoveryType, discoveryType;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/date_time_provider.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/search/opening_position_preview.dart'
    show openingLineEnd;
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show SearchHeaderMetrics;
import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Repertoire's named-opening feed uses a UTC game-day key, not indexing time.
String _utcDay(DateTime now) => now.toUtc().toIso8601String().split('T').first;

class RepertoirePositionGames extends ConsumerWidget {
  const RepertoirePositionGames({
    super.key,
    required this.position,
    required this.onClear,
  });

  final RepertoirePosition position;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(
      dateTimeProvider.select(
        (value) => _utcDay(value.valueOrNull ?? DateTime.now()),
      ),
    );
    final colors = context.colors;
    final gutter = SearchHeaderMetrics.gutter;
    final end = openingLineEnd(moves: position.moves, fen: position.fen);
    return Column(
      children: [
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(gutter, 0, 0, 12.h),
          child: Row(
            children: [
              if (end.fen case final fen?) ...[
                ExcludeSemantics(
                  child: GameCardChessboard(
                    fen: fen,
                    lastMove: end.lastMove,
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      position.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: discoveryType(context, DiscoveryType.body),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      'Finished today',
                      style: discoveryType(context, DiscoveryType.meta),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.only(
                  end: math.max(
                    0.0,
                    gutter - SearchHeaderMetrics.trailingReach,
                  ),
                ),
                child: IconButton(
                  tooltip: 'Clear position filter',
                  iconSize: 22.sp,
                  color: colors.textPrimary,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onClear,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _DayGames(key: ValueKey(day), day: day, fen: position.fen),
        ),
      ],
    );
  }
}

class _DayGames extends ConsumerStatefulWidget {
  const _DayGames({required super.key, required this.day, required this.fen});

  final String day;
  final String fen;

  @override
  ConsumerState<_DayGames> createState() => _DayGamesState();
}

class _DayGamesState extends ConsumerState<_DayGames> {
  List<GamesTourModel> _games = const [];
  bool _loading = false;
  bool _failed = false;

  /// The server answered but ignored the day: a Gamebase older than the
  /// day filter. Nothing failed; the games simply aren't offered yet.
  bool _unsupported = false;
  bool _retryRefresh = true;
  bool _hasMore = false;
  int _nextPage = 0;

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading) return;
    final page = refresh ? 0 : _nextPage;
    setState(() {
      _loading = true;
      _failed = false;
      _unsupported = false;
    });
    try {
      final result = await ref
          .read(gamebaseRepositoryProvider)
          .getFinishedFenPositionGamesOnDate(
            fen: widget.fen,
            onDate: widget.day,
            pageNumber: page,
          );
      // Older Gamebase versions silently ignore unknown query parameters. Do
      // not render the unscoped archive on a server that hasn't deployed yet.
      if (result.status == 'success' && result.metadata.onDate == null) {
        if (mounted) setState(() => _unsupported = true);
        return;
      }
      if (result.status != 'success' ||
          result.metadata.onDate != widget.day ||
          result.metadata.pageNumber != page ||
          result.metadata.hasMoreValue == null) {
        throw const FormatException('Unconfirmed position-games day');
      }
      final byId = {
        if (!refresh)
          for (final game in _games) game.gameId: game,
      };
      for (final row in result.data) {
        if (row['id'] is! String || (row['id'] as String).isEmpty) continue;
        if (!const {'W', 'B', 'D'}.contains(row['result'])) continue;
        final game = mapGamebasePreviewToTourModel(row);
        byId.putIfAbsent(game.gameId, () => game);
      }
      if (!mounted) return;
      setState(() {
        _games = byId.values.toList(growable: false);
        _hasMore = result.metadata.hasMore;
        _nextPage = page + 1;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
          _retryRefresh = refresh;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _games.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final showFooter = _hasMore || _failed || _unsupported || _games.isEmpty;
    final gutter = SearchHeaderMetrics.gutter;
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 20.h),
        itemCount: _games.length + (showFooter ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _games.length) {
            if (_unsupported) {
              return const _FooterNote(
                'Today’s games for saved positions aren’t available yet.',
              );
            }
            if (_failed) {
              return _FooterNote(
                'Couldn’t load position games. Try again.',
                action: _TryAgainButton(
                  onPressed: () => _load(refresh: _retryRefresh),
                ),
              );
            }
            if (_hasMore) {
              // The next page loads as the list reaches its end.
              if (!_loading) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _hasMore && !_failed) _load();
                });
              }
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 24.h),
                child: Center(
                  child: SizedBox.square(
                    dimension: 20.sp,
                    child: const CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              );
            }
            return const _FooterNote(
              'No finished games reached this position today.',
            );
          }
          final game = _games[index];
          return LibraryGameCard(
            game: game,
            eventName: game.tourSlug,
            eco: game.eco,
            date: game.lastMoveTime,
            onTap: () =>
                openGamebaseGame(context, ref, game, _games, index, widget.fen),
          );
        },
      ),
    );
  }
}

/// The list's last line: a quiet sentence, and the one way forward when
/// there is one.
class _FooterNote extends StatelessWidget {
  const _FooterNote(this.text, {this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 24.h),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: AppTypography.textSmMedium.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
        if (action case final action?) ...[SizedBox(height: 12.h), action],
      ],
    ),
  );
}

/// The solid button Prep's empty tabs use, for the one retry.
class _TryAgainButton extends StatelessWidget {
  const _TryAgainButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: colors.textPrimary,
        foregroundColor: colors.textInverse,
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
        minimumSize: const Size(0, 44),
        elevation: 0,
        textStyle: AppTypography.textSmBold,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.br),
        ),
      ),
      child: const Text('Try again'),
    );
  }
}
